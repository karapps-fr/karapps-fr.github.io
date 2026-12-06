# -*- coding: utf-8 -*-
"""Karapps : le lanceur de toutes les applis de Jérôme, verrouillé par mot de passe maître.

Depuis la 2.1 l'interface est la page « interface.html » (la même que le site), affichée dans une
fenêtre d'application Edge. Ce programme est un petit serveur local (127.0.0.1) qui fait le travail
que la page ne peut pas faire : lire le registre, lancer et installer les applis, ouvrir le coffre.

- Les applis publiques viennent du catalogue en ligne (karapps-fr.github.io/catalogue.json).
- Les applis privées sont dans le coffre chiffré (coffre.json), lisible seulement avec le mot de passe.
- Sécurité : le serveur n'écoute que 127.0.0.1, vérifie l'en-tête Host et exige un jeton secret tiré
  au hasard à chaque démarrage (une page web étrangère ne peut donc rien lui demander).
"""
import ctypes
import http.server
import json
import os
import secrets
import socketserver
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import webbrowser
import winreg

DOSSIER = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, DOSSIER)
import coffre  # noqa: E402

VERSION = "2.1"
SITE = "https://karapps-fr.github.io"
TELECHARGEMENTS = "https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/"
RACINE = os.path.dirname(DOSSIER)  # dossier choisi à l'installation (ex. C:\Karapps)
CACHE = coffre.DOSSIER_LOCAL
CHEMINS_PERSO = os.path.join(DOSSIER, "chemins.json")  # facultatif : emplacements forcés (PC de développement)
PORT = 47812
ADRESSE = "http://127.0.0.1:%d/" % PORT
PROFIL_FENETRE = os.path.join(CACHE, "fenetre")
JETON = secrets.token_urlsafe(24)
SANS_FENETRE = getattr(subprocess, "CREATE_NO_WINDOW", 0)


# ------------------------------------------------------------------ données
def telecharger_json(nom):
    """Lit un fichier JSON du site ; garde une copie pour fonctionner sans internet."""
    os.makedirs(CACHE, exist_ok=True)
    copie = os.path.join(CACHE, nom)
    try:
        with urllib.request.urlopen(SITE + "/" + nom + "?t=" + str(time.time()), timeout=6) as r:
            donnees = json.loads(r.read().decode("utf-8"))
        with open(copie, "w", encoding="utf-8") as f:
            json.dump(donnees, f, ensure_ascii=False)
        return donnees, True
    except (OSError, ValueError):
        for chemin in (copie, os.path.join(DOSSIER, nom)):
            try:
                with open(chemin, encoding="utf-8") as f:
                    return json.load(f), False
            except (OSError, ValueError):
                continue
    return None, False


def version_tuple(texte):
    try:
        return tuple(int(x) for x in str(texte).split("."))
    except ValueError:
        return (0,)


def lire_registre(appid):
    """Emplacement et version d'une appli installée par Inno Setup (ou None)."""
    cle = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\%s_is1" % appid
    for base in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
        for vue in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
            try:
                with winreg.OpenKey(base, cle, 0, winreg.KEY_READ | vue) as k:
                    dossier = winreg.QueryValueEx(k, "InstallLocation")[0]
                    try:
                        version = winreg.QueryValueEx(k, "DisplayVersion")[0]
                    except OSError:
                        version = None
                    return dossier.rstrip("\\"), version
            except OSError:
                continue
    return None


def chemins_perso():
    try:
        with open(CHEMINS_PERSO, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def etat_appli(appli):
    """Renvoie (dossier ou None, version installée ou None, commande de lancement ou None)."""
    lancer = appli.get("lancer", {})
    perso = chemins_perso().get(appli["id"])
    if appli.get("genre") == "windows-externe":
        infos = lire_registre(appli.get("inno_appid", ""))
        chemin = os.path.expandvars(lancer.get("chemin", ""))
        if perso:
            chemin = perso
        if os.path.exists(chemin):
            return os.path.dirname(chemin), infos[1] if infos else None, [chemin]
        return None, None, None
    infos = lire_registre("Karapps." + appli["id"])
    dossier, version = (perso, None) if perso else (infos if infos else (os.path.join(RACINE, appli["id"]), None))
    if not os.path.isdir(dossier):
        return None, None, None
    if "programme" in lancer:
        programme = os.path.join(dossier, lancer["programme"])
        if not os.path.exists(programme):
            return None, None, None
        return dossier, version, [programme, os.path.join(dossier, lancer.get("arguments", ""))]
    fichier = os.path.join(dossier, lancer.get("fichier", ""))
    return (dossier, version, ["@", fichier]) if os.path.exists(fichier) else (None, None, None)


def lancer_commande(commande, dossier):
    if commande[0] == "@":
        os.startfile(commande[1])
    else:
        subprocess.Popen([a for a in commande if a], cwd=dossier, creationflags=subprocess.DETACHED_PROCESS)


# ------------------------------------------------------------------ état du lanceur
class Lanceur:
    def __init__(self):
        self.verrou = threading.Lock()
        self.catalogue = self.coffre = None
        self.en_ligne = False
        self.prive = None  # None = verrouillé
        self.message = ""
        self.installations = set()
        self.pret = threading.Event()
        threading.Thread(target=self.charger, daemon=True).start()

    def charger(self):
        self.catalogue, self.en_ligne = telecharger_json("catalogue.json")
        self.coffre, _ = telecharger_json("coffre.json")
        if self.coffre and self.prive is None:
            cle = coffre.cle_memorisee(self.coffre["sel"])
            if cle:
                try:
                    self.prive = coffre.ouvrir_avec_cle(self.coffre, cle).get("applis", [])
                except coffre.MauvaisMotDePasse:
                    coffre.oublier_cle()
        self.pret.set()

    def publiques(self):
        return (self.catalogue or {}).get("applis", [])

    def trouver(self, cle):
        genre, _, ident = cle.partition(":")
        if genre == "p":
            return next((a for a in self.publiques() if a["id"] == ident), None), False
        if genre == "x" and self.prive is not None and ident.isdigit() and int(ident) < len(self.prive):
            return self.prive[int(ident)], True
        return None, False

    def etat(self):
        self.pret.wait(15)
        if self.prive is None:
            return {"verrouille": True, "version": VERSION, "message": self.message}
        publiques = []
        for a in self.publiques():
            genre = a.get("genre", "web")
            carte = {"cle": "p:" + a["id"], "nom": a["nom"], "description": a.get("description", ""),
                     "icone": a.get("icone"), "couleur": a.get("couleur"), "version": a.get("version"),
                     "genre": genre, "taille": a.get("taille"), "partage": "%s/%s/" % (SITE, a["id"])}
            if genre in ("windows", "windows-externe"):
                dossier, version, commande = etat_appli(a)
                carte.update(installable=True, dossier=bool(dossier), version_installee=version)
                if a["id"] in self.installations:
                    carte["action"] = "installation"
                elif not commande:
                    carte["action"] = "installer"
                elif version and version_tuple(version) < version_tuple(a.get("version", "0")):
                    carte["action"] = "maj"
                else:
                    carte["action"] = "ouvrir"
            else:
                carte["action"] = "ouvrir"
            publiques.append(carte)
        prive = []
        for i, a in enumerate(self.prive):
            type_ = a.get("type", "web")
            existe = type_ == "web" or os.path.exists(a.get("cible", ""))
            prive.append({"cle": "x:%d" % i, "nom": a.get("nom", "?"), "description": a.get("description", ""),
                          "icone": a.get("icone"), "couleur": a.get("couleur"), "prive": True,
                          "adresse": a.get("cible", "") if type_ == "web" else None,
                          "action": "ouvrir" if existe else "introuvable"})
        return {"verrouille": False, "version": VERSION, "hors_ligne": not self.en_ligne,
                "publiques": publiques, "prive": prive}

    def deverrouiller(self, mdp, memoriser):
        self.pret.wait(15)
        if not self.coffre:
            raise ValueError("Coffre introuvable : vérifie la connexion internet.")
        donnees, cle = coffre.ouvrir(self.coffre, mdp)
        if memoriser:
            coffre.memoriser_cle(cle, self.coffre["sel"])
        self.prive = donnees.get("applis", [])
        self.message = ""

    def verrouiller(self):
        coffre.oublier_cle()
        self.prive = None
        self.message = "Karapps est verrouillé sur ce PC."

    def ouvrir(self, cle):
        appli, est_prive = self.trouver(cle)
        if not appli:
            raise ValueError("Appli inconnue.")
        if not est_prive:
            if appli.get("genre") == "web":
                webbrowser.open("%s/%s/app.html" % (SITE, appli["id"]))
                return
            dossier, _, commande = etat_appli(appli)
            if not commande:
                raise ValueError("« %s » n'est pas installé sur ce PC." % appli["nom"])
            lancer_commande(commande, dossier)
            return
        type_ = appli.get("type", "web")
        if type_ == "web":
            webbrowser.open(appli.get("cible", ""))
        elif type_ == "programme":
            subprocess.Popen('"%s" %s' % (appli["cible"], appli.get("arguments", "")),
                             cwd=appli.get("dossier") or os.path.dirname(appli["cible"]))
        else:
            os.startfile(appli.get("cible", ""))

    def dossier(self, cle):
        appli, est_prive = self.trouver(cle)
        if appli and not est_prive:
            dossier = etat_appli(appli)[0]
            if dossier:
                os.startfile(dossier)
                return
        raise ValueError("Dossier introuvable.")

    def installer(self, cle):
        appli, est_prive = self.trouver(cle)
        if not appli or est_prive or appli.get("genre") not in ("windows", "windows-externe"):
            raise ValueError("Cette appli ne s'installe pas.")
        if appli["id"] in self.installations:
            return
        self.installations.add(appli["id"])
        dossier_actuel = etat_appli(appli)[0]

        def travail():
            nom_fichier = appli["id"] + "-installation.exe"
            chemin = os.path.join(tempfile.gettempdir(), nom_fichier)
            try:
                urllib.request.urlretrieve(TELECHARGEMENTS + nom_fichier, chemin)
                arguments = []
                if appli.get("genre") == "windows":
                    cible = dossier_actuel or os.path.join(RACINE, appli["id"])
                    arguments = ["/SILENT", "/SUPPRESSMSGBOXES", "/DIR=" + cible]
                subprocess.call([chemin] + arguments)
            except OSError as e:
                ctypes.windll.user32.MessageBoxW(None, "Installation impossible de « %s » :\n%s" % (appli["nom"], e),
                                                 "Karapps", 0x10)
            finally:
                self.installations.discard(appli["id"])
        threading.Thread(target=travail, daemon=True).start()

    def actualiser(self):
        self.pret.clear()
        catalogue, en_ligne = telecharger_json("catalogue.json")
        if catalogue:
            self.catalogue, self.en_ligne = catalogue, en_ligne
        self.pret.set()


LANCEUR = None
derniere_vie = time.time()


# ------------------------------------------------------------------ serveur local
class Gestion(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def envoyer(self, code, corps, type_="application/json; charset=utf-8"):
        if not isinstance(corps, bytes):
            corps = json.dumps(corps, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", type_)
        self.send_header("Content-Length", str(len(corps)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.end_headers()
        self.wfile.write(corps)

    def autorise(self):
        if self.headers.get("Host") != "127.0.0.1:%d" % PORT:
            return False
        return secrets.compare_digest(self.headers.get("X-Karapps", ""), JETON)

    def do_GET(self):
        global derniere_vie
        chemin = self.path.split("?")[0]
        if self.headers.get("Host") != "127.0.0.1:%d" % PORT:
            return self.envoyer(403, {"erreur": "interdit"})
        if chemin == "/":
            with open(os.path.join(DOSSIER, "interface.html"), encoding="utf-8") as f:
                page = f.read().replace("__JETON__", JETON)
            return self.envoyer(200, page.encode("utf-8"), "text/html; charset=utf-8")
        if chemin == "/api/vie":
            derniere_vie = time.time()
            return self.envoyer(200, b"karapps", "text/plain")
        if chemin == "/api/etat":
            if not self.autorise():
                return self.envoyer(403, {"erreur": "interdit"})
            derniere_vie = time.time()
            return self.envoyer(200, LANCEUR.etat())
        self.envoyer(404, {"erreur": "introuvable"})

    def do_POST(self):
        if not self.autorise():
            return self.envoyer(403, {"erreur": "interdit"})
        taille = int(self.headers.get("Content-Length") or 0)
        try:
            corps = json.loads(self.rfile.read(taille) or b"{}")
        except ValueError:
            corps = {}
        action = self.path.split("?")[0].replace("/api/", "")
        try:
            if action == "deverrouiller":
                LANCEUR.deverrouiller(corps.get("mdp", ""), bool(corps.get("memoriser")))
            elif action == "verrouiller":
                LANCEUR.verrouiller()
            elif action == "ouvrir":
                LANCEUR.ouvrir(corps.get("cle", ""))
            elif action == "dossier":
                LANCEUR.dossier(corps.get("cle", ""))
            elif action == "installer":
                LANCEUR.installer(corps.get("cle", ""))
            elif action == "actualiser":
                LANCEUR.actualiser()
            elif action == "site":
                webbrowser.open(SITE)
            else:
                return self.envoyer(404, {"erreur": "introuvable"})
        except coffre.MauvaisMotDePasse:
            return self.envoyer(400, {"erreur": "Mot de passe incorrect."})
        except (ValueError, OSError) as e:
            return self.envoyer(400, {"erreur": str(e)})
        self.envoyer(200, {"ok": True})


class Serveur(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


def navigateur():
    candidats = [
        os.path.expandvars(r"%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"),
        os.path.expandvars(r"%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"),
        os.path.expandvars(r"%ProgramFiles%\Google\Chrome\Application\chrome.exe"),
        os.path.expandvars(r"%LOCALAPPDATA%\Google\Chrome\Application\chrome.exe"),
    ]
    return next((c for c in candidats if os.path.isfile(c)), None)


def ouvrir_fenetre():
    exe = navigateur()
    if not exe:
        webbrowser.open(ADRESSE)
        return None
    os.makedirs(PROFIL_FENETRE, exist_ok=True)
    return subprocess.Popen([exe, "--app=" + ADRESSE, "--user-data-dir=" + PROFIL_FENETRE, "--no-first-run",
                             "--no-default-browser-check", "--window-size=1180,760"])


def deja_lance():
    try:
        return urllib.request.urlopen(ADRESSE + "api/vie", timeout=2).read() == b"karapps"
    except Exception:
        return False


def main():
    global LANCEUR, derniere_vie
    try:
        serveur = Serveur(("127.0.0.1", PORT), Gestion)
    except OSError:
        if deja_lance():
            ouvrir_fenetre()
        else:
            ctypes.windll.user32.MessageBoxW(None, "Le port %d est déjà utilisé : Karapps ne peut pas démarrer." % PORT,
                                             "Karapps", 0x10)
        return
    LANCEUR = Lanceur()
    threading.Thread(target=serveur.serve_forever, daemon=True).start()
    fenetre = ouvrir_fenetre()
    debut = time.time()
    derniere_vie = time.time() + 60
    while True:
        time.sleep(2)
        if fenetre is not None and fenetre.poll() is not None:
            if time.time() - debut < 15:
                fenetre = None  # Edge a confié la fenêtre à une instance déjà ouverte : on suit le signal de vie
            else:
                break
        if fenetre is None and time.time() - derniere_vie > 150:
            break
    serveur.shutdown()


if __name__ == "__main__":
    main()
