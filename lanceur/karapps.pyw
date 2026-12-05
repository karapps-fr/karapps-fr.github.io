# -*- coding: utf-8 -*-
"""Karapps : le lanceur de toutes les applis de Jérôme, verrouillé par mot de passe maître.

- Les applis publiques viennent du catalogue en ligne (karapps-fr.github.io/catalogue.json).
- Les applis privées sont dans le coffre chiffré (coffre.json), lisible seulement avec le mot de passe.
- Une appli Windows absente du PC propose « Installer » ; une appli plus ancienne que le
  catalogue propose « Mettre à jour ».
"""
import json
import math
import os
import subprocess
import sys
import tempfile
import threading
import urllib.request
import webbrowser
import winreg
import tkinter as tk
from tkinter import messagebox, ttk

DOSSIER = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, DOSSIER)
import coffre  # noqa: E402

VERSION = "2.0.1"
SITE = "https://karapps-fr.github.io"
TELECHARGEMENTS = "https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/"
RACINE = os.path.dirname(DOSSIER)  # dossier choisi à l'installation (ex. C:\Karapps)
CACHE = coffre.DOSSIER_LOCAL
FICHIER_ICONE = os.path.join(DOSSIER, "karapps.ico")
CHEMINS_PERSO = os.path.join(DOSSIER, "chemins.json")  # facultatif : emplacements forcés (PC de développement)

FOND, TUILE, TUILE_SURVOL = "#f1f3f5", "#ffffff", "#e7f5ff"
TEXTE, TEXTE_DOUX, ROUGE, VERT = "#212529", "#868e96", "#c92a2a", "#2b8a3e"
COLONNES = 3
SANS_FENETRE = getattr(subprocess, "CREATE_NO_WINDOW", 0)


# ------------------------------------------------------------------ données
def telecharger_json(nom):
    """Lit un fichier JSON du site ; garde une copie pour fonctionner sans internet."""
    os.makedirs(CACHE, exist_ok=True)
    copie = os.path.join(CACHE, nom)
    try:
        with urllib.request.urlopen(SITE + "/" + nom + "?t=" + str(os.getpid()), timeout=6) as r:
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
        subprocess.Popen([a for a in commande if a], cwd=dossier,
                         creationflags=subprocess.DETACHED_PROCESS)


# ------------------------------------------------------------------ dessin
def rectangle_arrondi(canvas, x1, y1, x2, y2, r, **options):
    points = [x1 + r, y1, x2 - r, y1, x2, y1, x2, y1 + r, x2, y2 - r, x2, y2,
              x2 - r, y2, x1 + r, y2, x1, y2, x1, y2 - r, x1, y1 + r, x1, y1]
    return canvas.create_polygon(points, smooth=True, **options)


def dessiner_icone(canvas, appli, taille, images, grise=False):
    icone = appli.get("icone", "") or appli.get("nom", "?")[:2]
    if icone.lower().endswith(".png") and os.path.exists(icone):
        try:
            image = tk.PhotoImage(file=icone)
            image = image.subsample(max(1, math.ceil(max(image.width(), image.height()) / taille)))
            images.append(image)
            canvas.create_image(taille // 2, taille // 2, image=image)
            return
        except tk.TclError:
            icone = appli.get("nom", "?")[:2]
    rectangle_arrondi(canvas, 2, 2, taille - 2, taille - 2, 14,
                      fill="#adb5bd" if grise else appli.get("couleur", "#495057"), outline="")
    canvas.create_text(taille // 2, taille // 2, text=icone[:2], fill="white",
                       font=("Segoe UI", 18 if len(icone) > 1 else 22, "bold"))


# ------------------------------------------------------------------ fenêtre
class Karapps(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Karapps")
        self.configure(bg=FOND)
        self.minsize(860, 460)
        if os.path.exists(FICHIER_ICONE):
            try:
                self.iconbitmap(FICHIER_ICONE)
            except tk.TclError:
                pass
        self.images, self.prive, self.catalogue, self.coffre = [], [], None, None
        self.zone = tk.Frame(self, bg=FOND)
        self.zone.pack(fill="both", expand=True)
        self.after(50, self.demarrer)

    def vider(self):
        for enfant in self.zone.winfo_children():
            enfant.destroy()

    # ---------------------------------------------- verrou
    def demarrer(self):
        self.catalogue, en_ligne = telecharger_json("catalogue.json")
        self.coffre, _ = telecharger_json("coffre.json")
        self.en_ligne = en_ligne
        if self.coffre:
            cle = coffre.cle_memorisee(self.coffre["sel"])
            if cle:
                try:
                    self.prive = coffre.ouvrir_avec_cle(self.coffre, cle).get("applis", [])
                    self.afficher_applis()
                    return
                except coffre.MauvaisMotDePasse:
                    coffre.oublier_cle()
        self.ecran_verrou()

    def ecran_verrou(self, message=""):
        self.vider()
        self.geometry("520x380")
        cadre = tk.Frame(self.zone, bg=FOND)
        cadre.place(relx=0.5, rely=0.45, anchor="center")
        logo = tk.Canvas(cadre, width=72, height=72, bg=FOND, highlightthickness=0)
        dessiner_icone(logo, {"icone": "K", "couleur": "#1c7ed6"}, 72, self.images)
        logo.pack(pady=(0, 10))
        tk.Label(cadre, text="Karapps", bg=FOND, fg=TEXTE, font=("Segoe UI", 20, "bold")).pack()
        tk.Label(cadre, text="Mot de passe maître", bg=FOND, fg=TEXTE_DOUX,
                 font=("Segoe UI", 10)).pack(pady=(10, 4))
        champ = ttk.Entry(cadre, show="•", width=30, font=("Segoe UI", 11))
        champ.pack()
        champ.focus()
        memoriser = tk.BooleanVar(value=True)
        ttk.Checkbutton(cadre, text="Se souvenir sur ce PC (protégé par ta session Windows)",
                        variable=memoriser).pack(pady=(8, 0))
        info = tk.Label(cadre, text=message, bg=FOND, fg=ROUGE, font=("Segoe UI", 9))
        info.pack(pady=(6, 0))
        bouton = ttk.Button(cadre, text="Déverrouiller")
        bouton.pack(pady=(8, 0))

        def valider(_=None):
            if not self.coffre:
                info.config(text="Coffre introuvable : vérifie la connexion internet.")
                return
            bouton.config(state="disabled")
            info.config(text="Vérification…", fg=TEXTE_DOUX)
            mot = champ.get()

            def verifier():
                try:
                    donnees, cle = coffre.ouvrir(self.coffre, mot)
                except coffre.MauvaisMotDePasse:
                    self.after(0, lambda: self.ecran_verrou("Mot de passe incorrect."))
                    return
                if memoriser.get():
                    coffre.memoriser_cle(cle, self.coffre["sel"])
                self.prive = donnees.get("applis", [])
                self.after(0, self.afficher_applis)
            threading.Thread(target=verifier, daemon=True).start()

        champ.bind("<Return>", valider)
        bouton.config(command=valider)

    def verrouiller(self):
        coffre.oublier_cle()
        self.prive = []
        self.ecran_verrou("Karapps est verrouillé sur ce PC.")

    # ---------------------------------------------- tuiles
    def afficher_applis(self):
        self.vider()
        self.images = []
        toile = tk.Canvas(self.zone, bg=FOND, highlightthickness=0)
        barre = tk.Scrollbar(self.zone, orient="vertical", command=toile.yview)
        toile.configure(yscrollcommand=barre.set)
        bas = tk.Frame(self.zone, bg=FOND)
        bas.pack(fill="x", side="bottom", padx=16, pady=(4, 10))
        barre.pack(side="right", fill="y")
        toile.pack(side="left", fill="both", expand=True)
        contenu = tk.Frame(toile, bg=FOND)
        toile.create_window((0, 0), window=contenu, anchor="nw")
        contenu.bind("<Configure>", lambda e: toile.configure(scrollregion=toile.bbox("all")))
        self.bind_all("<MouseWheel>", lambda e: toile.yview_scroll(int(-e.delta / 120), "units"))

        self.message = tk.Label(bas, text="", bg=FOND, fg=TEXTE_DOUX, font=("Segoe UI", 9), anchor="w")
        self.message.pack(side="left", fill="x", expand=True)
        for texte, action in (("Verrouiller", self.verrouiller),
                              ("Site Karapps", lambda: webbrowser.open(SITE)),
                              ("Actualiser", self.actualiser)):
            tk.Button(bas, text=texte, command=action, relief="flat", bg="#dee2e6",
                      activebackground="#ced4da", font=("Segoe UI", 9), padx=10, pady=3).pack(side="right", padx=(6, 0))

        groupes = [("Mes applis", (self.catalogue or {}).get("applis", [])), ("Privé", self.prive)]
        ligne = 0
        for nom, applis in groupes:
            if not applis:
                continue
            tk.Label(contenu, text=nom, bg=FOND, fg=TEXTE, font=("Segoe UI", 13, "bold"),
                     anchor="w").grid(row=ligne, column=0, columnspan=COLONNES, sticky="w", padx=16, pady=(14, 4))
            ligne += 1
            for i, appli in enumerate(applis):
                self.creer_tuile(contenu, appli).grid(row=ligne + i // COLONNES, column=i % COLONNES,
                                                      padx=8, pady=6, sticky="nsew")
            ligne += math.ceil(len(applis) / COLONNES)
        if not self.catalogue:
            tk.Label(contenu, text="Catalogue introuvable : vérifie la connexion internet puis « Actualiser ».",
                     bg=FOND, fg=ROUGE).grid(row=ligne, column=0, columnspan=COLONNES, padx=16, pady=10)
        self.ecrire("Karapps %s%s — clic : ouvrir ou installer · clic droit : plus d'options."
                    % (VERSION, "" if self.en_ligne else " (hors ligne : dernière liste connue)"))
        self.update_idletasks()
        largeur = contenu.winfo_reqwidth() + 30
        hauteur = min(contenu.winfo_reqheight() + 60, self.winfo_screenheight() - 120)
        self.geometry("%dx%d" % (max(largeur, 860), max(hauteur, 460)))

    def actualiser(self):
        self.catalogue, self.en_ligne = telecharger_json("catalogue.json")
        self.afficher_applis()

    def ecrire(self, texte):
        self.message.config(text=texte)

    def creer_tuile(self, parent, appli):
        genre = appli.get("genre") or appli.get("type", "web")
        dossier, version, commande = (None, None, None)
        etat, couleur_etat = appli.get("description", ""), TEXTE_DOUX
        if genre in ("windows", "windows-externe"):
            dossier, version, commande = etat_appli(appli)
            if not commande:
                etat, couleur_etat = "Pas installé sur ce PC — clic pour installer", ROUGE
            elif version and version_tuple(version) < version_tuple(appli.get("version", "0")):
                etat, couleur_etat = "Mise à jour %s disponible (clic droit)" % appli["version"], VERT
        elif genre in ("fichier", "programme") and not os.path.exists(appli.get("cible", "")):
            etat, couleur_etat = "Introuvable sur ce PC", ROUGE

        tuile = tk.Frame(parent, bg=TUILE, width=270, height=90, cursor="hand2",
                         highlightbackground="#dee2e6", highlightthickness=1)
        tuile.grid_propagate(False)
        icone = tk.Canvas(tuile, width=56, height=56, bg=TUILE, highlightthickness=0)
        dessiner_icone(icone, appli, 56, self.images, grise=(couleur_etat == ROUGE))
        icone.grid(row=0, column=0, rowspan=2, padx=(12, 10), pady=14)
        nom = tk.Label(tuile, text=appli.get("nom", "?"), bg=TUILE, fg=TEXTE,
                       font=("Segoe UI", 11, "bold"), anchor="w")
        nom.grid(row=0, column=1, sticky="sw", pady=(12, 0))
        detail = tk.Label(tuile, text=etat, bg=TUILE, fg=couleur_etat, font=("Segoe UI", 8),
                          anchor="nw", justify="left", wraplength=180)
        detail.grid(row=1, column=1, sticky="nw")
        elements = (tuile, icone, nom, detail)

        def ouvrir(_=None):
            if genre in ("windows", "windows-externe"):
                if commande:
                    self.ecrire("Ouverture de « %s »…" % appli["nom"])
                    try:
                        lancer_commande(commande, dossier)
                    except OSError as e:
                        messagebox.showerror("Karapps", "Impossible d'ouvrir « %s ».\n\n%s" % (appli["nom"], e))
                else:
                    self.installer(appli)
            elif genre == "web" and "id" in appli:
                webbrowser.open("%s/%s/app.html" % (SITE, appli["id"]))
            elif genre == "web":
                webbrowser.open(appli.get("cible", ""))
            elif genre == "programme":
                subprocess.Popen('"%s" %s' % (appli["cible"], appli.get("arguments", "")),
                                 cwd=appli.get("dossier") or os.path.dirname(appli["cible"]))
            else:
                try:
                    os.startfile(appli.get("cible", ""))
                except OSError as e:
                    messagebox.showerror("Karapps", str(e))

        def menu(evenement):
            m = tk.Menu(self, tearoff=0)
            m.add_command(label="Ouvrir", command=ouvrir)
            if genre in ("windows", "windows-externe"):
                m.add_command(label="Mettre à jour / réinstaller" if commande else "Installer",
                              command=lambda: self.installer(appli, dossier))
                if dossier:
                    m.add_command(label="Ouvrir le dossier de l'appli", command=lambda: os.startfile(dossier))
            if "id" in appli:
                lien = "%s/%s/" % (SITE, appli["id"])
                m.add_command(label="Copier le lien de partage", command=lambda: (
                    self.clipboard_clear(), self.clipboard_append(lien),
                    self.ecrire("Lien copié : " + lien)))
            elif genre == "web":
                m.add_command(label="Copier l'adresse", command=lambda: (
                    self.clipboard_clear(), self.clipboard_append(appli.get("cible", "")),
                    self.ecrire("Adresse copiée.")))
            m.tk_popup(evenement.x_root, evenement.y_root)

        for e in elements:
            e.bind("<Enter>", lambda _e: [x.configure(bg=TUILE_SURVOL) for x in elements])
            e.bind("<Leave>", lambda _e: [x.configure(bg=TUILE) for x in elements])
            e.bind("<Button-1>", ouvrir)
            e.bind("<Button-3>", menu)
        return tuile

    # ---------------------------------------------- installation
    def installer(self, appli, dossier_actuel=None):
        question = "Installer « %s » sur ce PC ?\n\nTaille : %s.\nL'installeur va être téléchargé depuis GitHub." % (
            appli["nom"], appli.get("taille", "?"))
        if dossier_actuel:
            question = "Mettre à jour « %s » (version %s) ?" % (appli["nom"], appli.get("version"))
        if not messagebox.askyesno("Karapps", question):
            return
        nom_fichier = appli["id"] + "-installation.exe"
        self.ecrire("Téléchargement de l'installeur de « %s »…" % appli["nom"])

        def travail():
            chemin = os.path.join(tempfile.gettempdir(), nom_fichier)
            try:
                urllib.request.urlretrieve(TELECHARGEMENTS + nom_fichier, chemin)
            except OSError as e:
                self.after(0, lambda: messagebox.showerror("Karapps", "Téléchargement impossible :\n%s" % e))
                return
            arguments = []
            if appli.get("genre") == "windows":
                cible = dossier_actuel or os.path.join(RACINE, appli["id"])
                arguments = ["/SILENT", "/SUPPRESSMSGBOXES", "/DIR=" + cible]
            self.after(0, lambda: self.ecrire("Installation de « %s » en cours…" % appli["nom"]))
            subprocess.call([chemin] + arguments)
            self.after(0, self.afficher_applis)
        threading.Thread(target=travail, daemon=True).start()


if __name__ == "__main__":
    Karapps().mainloop()
