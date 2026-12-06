# -*- coding: utf-8 -*-
"""Enlève voix — sépare la voix et la musique d'une chanson (fichier ou lien) avec Demucs."""
import os
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
# Sans console (pythonw), les messages techniques de PyTorch et yt-dlp n'ont nulle part où aller.
if sys.stdout is None:
    sys.stdout = open(os.devnull, "w", encoding="utf-8")
if sys.stderr is None:
    sys.stderr = open(os.devnull, "w", encoding="utf-8")
import separation  # noqa: E402

VERSION = "1.1"
TYPES = [("Musique ou vidéo", "*.mp3 *.wav *.flac *.m4a *.aac *.ogg *.opus *.wma *.mp4 *.mkv *.mov "
                              "*.avi *.webm *.m4v *.wmv *.flv"),
         ("Tous les fichiers", "*.*")]


class Appli(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Enlève voix")
        self.geometry("700x540")
        self.minsize(560, 440)
        self.arret = threading.Event()
        self.en_cours = False

        cadre = ttk.Frame(self, padding=12)
        cadre.pack(fill="both", expand=True)

        ttk.Label(cadre, text="Musique ou vidéo à traiter : un fichier du PC, ou un lien "
                              "(YouTube, TikTok, Facebook…)").pack(anchor="w")
        ligne = ttk.Frame(cadre)
        ligne.pack(fill="x", pady=(2, 10))
        self.entree = tk.StringVar()
        champ = ttk.Entry(ligne, textvariable=self.entree)
        champ.pack(side="left", fill="x", expand=True)
        champ.focus()
        ttk.Button(ligne, text="Choisir un fichier…", command=self.choisir_fichier).pack(side="left", padx=(6, 0))
        ttk.Button(ligne, text="Coller un lien", command=self.coller).pack(side="left", padx=(6, 0))

        ttk.Label(cadre, text="Ce que je veux :").pack(anchor="w")
        self.garder = tk.StringVar(value="les2")
        choix = ttk.Frame(cadre)
        choix.pack(fill="x", pady=(2, 8))
        for texte, valeur in (("La musique sans voix + la voix seule", "les2"),
                              ("La musique sans voix", "musique"),
                              ("La voix seule", "voix")):
            ttk.Radiobutton(choix, text=texte, value=valeur, variable=self.garder).pack(side="left", padx=(0, 16))
        ttk.Radiobutton(cadre, text="Un kit BeatLab : sons découpés (kicks, snares, hats, basses, boucles) "
                        "+ le rythme, à importer dans BeatLab", value="kit",
                        variable=self.garder).pack(anchor="w", pady=(0, 8))
        self.garder.trace_add("write", lambda *a: self.bouton.configure(
            text="Créer le kit" if self.garder.get() == "kit" else "Enlever la voix"))

        options = ttk.Frame(cadre)
        options.pack(fill="x", pady=(0, 8))
        ttk.Label(options, text="Format :").pack(side="left")
        self.format = tk.StringVar(value="mp3")
        ttk.Radiobutton(options, text="MP3", value="mp3", variable=self.format).pack(side="left", padx=(6, 0))
        ttk.Radiobutton(options, text="WAV (qualité studio)", value="wav",
                        variable=self.format).pack(side="left", padx=(10, 24))
        ttk.Label(options, text="Qualité :").pack(side="left")
        self.qualite = tk.StringVar(value="normale")
        ttk.Radiobutton(options, text="Normale", value="normale",
                        variable=self.qualite).pack(side="left", padx=(6, 0))
        ttk.Radiobutton(options, text="Meilleure (4 fois plus lent)", value="meilleure",
                        variable=self.qualite).pack(side="left", padx=(10, 0))

        self.video = tk.BooleanVar(value=True)
        ttk.Checkbutton(cadre, text="Si c'est une vidéo du PC : créer aussi la vidéo MP4 sans voix",
                        variable=self.video).pack(anchor="w", pady=(0, 8))

        ttk.Label(cadre, text="Dossier d'enregistrement :").pack(anchor="w")
        ligne2 = ttk.Frame(cadre)
        ligne2.pack(fill="x", pady=(2, 10))
        self.dossier = tk.StringVar(value=separation.DOSSIER_RESULTATS)
        ttk.Entry(ligne2, textvariable=self.dossier).pack(side="left", fill="x", expand=True)
        ttk.Button(ligne2, text="Choisir…", command=self.choisir_dossier).pack(side="left", padx=(6, 0))

        boutons = ttk.Frame(cadre)
        boutons.pack(fill="x", pady=(0, 8))
        self.bouton = ttk.Button(boutons, text="Enlever la voix", command=self.lancer)
        self.bouton.pack(side="left")
        self.bouton_arret = ttk.Button(boutons, text="Arrêter", command=self.arreter, state="disabled")
        self.bouton_arret.pack(side="left", padx=(6, 0))
        ttk.Button(boutons, text="Ouvrir le dossier", command=self.ouvrir_dossier).pack(side="left", padx=(6, 0))

        self.barre = ttk.Progressbar(cadre, maximum=100)
        self.barre.pack(fill="x")
        self.etat = ttk.Label(cadre, text="Prêt.")
        self.etat.pack(anchor="w", pady=(4, 6))

        self.journal = tk.Text(cadre, height=8, wrap="word", state="disabled")
        self.journal.pack(fill="both", expand=True)

        ttk.Label(cadre, foreground="#868e96",
                  text="Enlève voix %s — une chanson de 4 minutes prend environ 1 min 30 avec la "
                       "carte graphique." % VERSION).pack(anchor="w", pady=(6, 0))

        if not separation.trouver_ffmpeg():
            self.ecrire("Attention : ffmpeg est introuvable. Relancer installer.bat.")
        self.protocol("WM_DELETE_WINDOW", self.fermer)

    # --- Actions de l'interface ---
    def choisir_fichier(self):
        f = filedialog.askopenfilename(title="Choisir une musique ou une vidéo", filetypes=TYPES)
        if f:
            self.entree.set(os.path.normpath(f))

    def coller(self):
        try:
            self.entree.set(self.clipboard_get().strip())
        except tk.TclError:
            pass

    def choisir_dossier(self):
        d = filedialog.askdirectory(initialdir=self.dossier.get())
        if d:
            self.dossier.set(os.path.normpath(d))

    def ouvrir_dossier(self):
        os.makedirs(self.dossier.get(), exist_ok=True)
        os.startfile(self.dossier.get())

    def ecrire(self, texte):
        def _ajout():
            self.journal.configure(state="normal")
            self.journal.insert("end", texte + "\n")
            self.journal.see("end")
            self.journal.configure(state="disabled")
        self.after(0, _ajout)

    def signaler(self, texte, pourcent=None):
        def _maj():
            self.etat.configure(text=texte)
            if pourcent is not None:
                self.barre["value"] = pourcent
        self.after(0, _maj)

    def arreter(self):
        self.arret.set()
        self.signaler("Arrêt demandé…")

    def fermer(self):
        if self.en_cours and not messagebox.askyesno("Enlève voix", "Un traitement est en cours. Quitter quand même ?"):
            return
        self.arret.set()
        self.destroy()

    # --- Traitement ---
    def lancer(self):
        entree = self.entree.get().strip().strip('"')
        if not entree:
            messagebox.showwarning("Rien à traiter", "Choisis d'abord un fichier, ou colle un lien.")
            return
        if not entree.lower().startswith("http") and not os.path.isfile(entree):
            messagebox.showwarning("Fichier introuvable", "Ce fichier n'existe pas :\n" + entree)
            return
        self.arret.clear()
        self.en_cours = True
        self.bouton.configure(state="disabled")
        self.bouton_arret.configure(state="normal")
        self.barre["value"] = 0
        self.ecrire("▶ " + entree)
        threading.Thread(target=self.traiter, args=(entree,), daemon=True).start()

    def traiter(self, entree):
        try:
            fichiers = separation.traiter(entree, self.dossier.get(), self.garder.get(), self.format.get(),
                                          self.qualite.get(), self.video.get(), self.signaler, self.arret)
            for f in fichiers:
                self.ecrire("✔ Créé : " + os.path.basename(f))
            self.ecrire("✔ Fichiers enregistrés dans : " + self.dossier.get())
            if self.garder.get() == "kit":
                self.ecrire("Le kit (.zip) contient les sons en WAV et le rythme : il s'ouvre dans BeatLab "
                            "(« Importer un kit »), ou se décompresse pour utiliser les sons ailleurs.")
        except separation.Annule:
            self.signaler("Arrêté.", 0)
            self.ecrire("Traitement arrêté.")
        except Exception as e:  # noqa: BLE001
            self.signaler("Échec.", 0)
            self.ecrire("Erreur : " + str(e))
        finally:
            self.en_cours = False
            self.after(0, lambda: (self.bouton.configure(state="normal"),
                                   self.bouton_arret.configure(state="disabled")))


if __name__ == "__main__":
    Appli().mainloop()
