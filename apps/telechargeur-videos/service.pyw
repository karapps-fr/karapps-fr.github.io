"""Service local de l'extension Chrome « Téléchargeur de vidéos ».

Il tourne en arrière-plan (sans fenêtre) sur http://127.0.0.1:47800 et n'accepte que les
demandes venant d'une extension Chrome : les sites web ne peuvent pas s'en servir.
"""
import json
import os
import socket
import sys
import tempfile
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import moteur  # noqa: E402

PORT = 47800
VERSION = "1.0"
travaux = {}            # identifiant -> état d'un téléchargement
verrou = threading.Lock()
file_attente = ThreadPoolExecutor(max_workers=2)
JOURNAL = os.path.join(moteur.DOSSIER_APPLI, "service.log")


def noter(texte):
    try:
        with open(JOURNAL, "a", encoding="utf-8") as f:
            f.write(time.strftime("%d/%m %H:%M:%S ") + texte + "\n")
    except OSError:
        pass


def fichier_cookies(cookies):
    """Écrit les cookies envoyés par l'extension (y compris en navigation privée) dans un fichier
    temporaire au format Netscape, que yt-dlp sait lire. Le fichier est effacé après usage."""
    if not cookies:
        return None
    f = tempfile.NamedTemporaryFile("w", delete=False, suffix=".txt", encoding="utf-8", newline="\n")
    f.write("# Netscape HTTP Cookie File\n")
    for c in cookies:
        domaine = c.get("domain", "")
        if not domaine or "name" not in c:
            continue
        hote_seul = c.get("hostOnly", False)
        if not hote_seul and not domaine.startswith("."):
            domaine = "." + domaine
        f.write("\t".join([
            domaine,
            "FALSE" if hote_seul else "TRUE",
            c.get("path", "/"),
            "TRUE" if c.get("secure") else "FALSE",
            str(int(c.get("expirationDate") or time.time() + 86400)),
            c["name"],
            c.get("value", ""),
        ]) + "\n")
    f.close()
    return f.name


def effacer(chemin):
    if chemin:
        try:
            os.remove(chemin)
        except OSError:
            pass


def detecter(liens, cookies):
    """Analyse en parallèle les liens trouvés sur la page et garde ceux qui contiennent une vidéo."""
    chemin = fichier_cookies(cookies)
    try:
        with ThreadPoolExecutor(max_workers=4) as groupe:
            resultats = list(groupe.map(lambda l: moteur.analyser(l, chemin), liens[:12]))
    finally:
        effacer(chemin)
    videos, vus = [], set()
    for r in resultats:
        if r and r["lien"] not in vus:
            vus.add(r["lien"])
            videos.append(r)
    return videos


def lancer_travail(lien, titre, choix, cookies, flux=False, referer=None):
    ident = uuid.uuid4().hex[:10]
    with verrou:
        travaux[ident] = {"id": ident, "titre": titre or lien, "choix": choix, "etat": "en attente",
                          "pourcent": 0, "message": "En attente…", "debut": time.time()}

    def maj(**champs):
        with verrou:
            travaux[ident].update(champs)

    def progression(d):
        if d["status"] == "downloading":
            total = d.get("total_bytes") or d.get("total_bytes_estimate") or 0
            fait = d.get("downloaded_bytes", 0)
            pct = fait * 100 / total if total else 0
            maj(etat="en cours", pourcent=round(pct), message=f"Téléchargement… {pct:.0f} % ({fait / 1e6:.1f} Mo)")
        elif d["status"] == "finished":
            maj(message="Conversion…")
        elif d["status"] == "mp3":
            maj(message="Création du MP3…")

    def travail():
        chemin = fichier_cookies(cookies)
        maj(etat="en cours", message="Préparation…")
        try:
            infos, fichiers = moteur.telecharger(
                lien, choix, cookiefile=chemin, progression=progression,
                nom=titre if flux else None, referer=referer)
            maj(etat="terminé", pourcent=100, titre=infos.get("title") or titre,
                message="Terminé : " + ", ".join(os.path.basename(f) for f in fichiers),
                fichiers=fichiers)
        except Exception as e:  # noqa: BLE001
            noter(f"Échec {lien} : {e}")
            maj(etat="échec", message=moteur.message_erreur(e) or str(e)[:300])
        finally:
            effacer(chemin)

    file_attente.submit(travail)
    return ident


class Gestionnaire(BaseHTTPRequestHandler):
    def log_message(self, *args):  # pas de journal console (pas de fenêtre)
        pass

    def repondre(self, code, donnees):
        corps = json.dumps(donnees, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corps)))
        origine = self.headers.get("Origin", "")
        if origine.startswith("chrome-extension://"):
            self.send_header("Access-Control-Allow-Origin", origine)
        self.end_headers()
        self.wfile.write(corps)

    def do_OPTIONS(self):
        origine = self.headers.get("Origin", "")
        self.send_response(204 if origine.startswith("chrome-extension://") else 403)
        if origine.startswith("chrome-extension://"):
            self.send_header("Access-Control-Allow-Origin", origine)
            self.send_header("Access-Control-Allow-Methods", "POST")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
            self.send_header("Access-Control-Allow-Private-Network", "true")
        self.end_headers()

    def do_GET(self):
        self.repondre(403, {"erreur": "interdit"})

    def do_POST(self):
        # Sécurité : seules les extensions Chrome peuvent piloter le service.
        if not self.headers.get("Origin", "").startswith("chrome-extension://"):
            self.repondre(403, {"erreur": "interdit"})
            return
        try:
            taille = int(self.headers.get("Content-Length", 0))
            demande = json.loads(self.rfile.read(taille) or b"{}")
        except (ValueError, json.JSONDecodeError):
            self.repondre(400, {"erreur": "demande illisible"})
            return
        chemin = self.path.rstrip("/")
        try:
            if chemin == "/ping":
                self.repondre(200, {"ok": True, "version": VERSION})
            elif chemin == "/detecter":
                liens = [l for l in demande.get("liens", []) if isinstance(l, str) and l.startswith("http")]
                self.repondre(200, {"videos": detecter(liens, demande.get("cookies"))})
            elif chemin == "/telecharger":
                choix = demande.get("choix", "les2")
                if choix not in ("les2", "mp4", "mp3") or not str(demande.get("lien", "")).startswith("http"):
                    self.repondre(400, {"erreur": "demande incorrecte"})
                    return
                referer = demande.get("referer")
                ident = lancer_travail(demande["lien"], demande.get("titre"), choix, demande.get("cookies"),
                                       flux=bool(demande.get("flux")),
                                       referer=referer if isinstance(referer, str) and referer.startswith("http") else None)
                self.repondre(200, {"id": ident})
            elif chemin == "/travaux":
                with verrou:
                    liste = sorted(travaux.values(), key=lambda t: t["debut"], reverse=True)[:10]
                    liste = [dict(t) for t in liste]
                self.repondre(200, {"travaux": liste})
            elif chemin == "/ouvrir":
                os.makedirs(moteur.DOSSIER_DEFAUT, exist_ok=True)
                os.startfile(moteur.DOSSIER_DEFAUT)
                self.repondre(200, {"ok": True})
            else:
                self.repondre(404, {"erreur": "inconnu"})
        except Exception as e:  # noqa: BLE001
            noter(f"Erreur {chemin} : {e}")
            self.repondre(500, {"erreur": str(e)[:300]})


class Serveur(ThreadingHTTPServer):
    """Un seul service à la fois : sous Windows, on réserve le port en exclusivité."""
    allow_reuse_address = False
    daemon_threads = True

    def server_bind(self):
        if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()


def main():
    try:
        serveur = Serveur(("127.0.0.1", PORT), Gestionnaire)
    except OSError:
        return  # déjà lancé
    noter("Service démarré")
    serveur.serve_forever()


if __name__ == "__main__":
    main()
