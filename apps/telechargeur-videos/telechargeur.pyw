"""Téléchargeur de vidéos — récupère la vidéo (MP4) et/ou le son (MP3) depuis YouTube, Facebook, TikTok, Instagram, Vimeo, Dailymotion, X et plus de 1 800 sites."""
import os
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import moteur  # noqa: E402

DOSSIER_DEFAUT = moteur.DOSSIER_DEFAUT
class Journal:
    """Redirige les messages de yt-dlp vers la fenêtre."""

    def __init__(self, appli):
        self.appli = appli

    def debug(self, msg):
        if not msg.startswith("[debug]") and "[download]" not in msg:
            self.appli.ecrire(msg)

    def info(self, msg):
        self.appli.ecrire(msg)

    def warning(self, msg):
        self.appli.ecrire("Attention : " + msg)

    def error(self, msg):
        self.appli.ecrire("Erreur : " + msg)


class Appli(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Téléchargeur de vidéos")
        self.geometry("700x520")
        self.minsize(520, 400)
        self.ffmpeg = moteur.trouver_ffmpeg()
        os.makedirs(DOSSIER_DEFAUT, exist_ok=True)

        cadre = ttk.Frame(self, padding=12)
        cadre.pack(fill="both", expand=True)

        ttk.Label(cadre, text="Lien de la vidéo (YouTube, Facebook, TikTok, Instagram, Vimeo, Dailymotion, X…) :").pack(anchor="w")
        ligne = ttk.Frame(cadre)
        ligne.pack(fill="x", pady=(2, 10))
        self.lien = tk.StringVar()
        champ = ttk.Entry(ligne, textvariable=self.lien)
        champ.pack(side="left", fill="x", expand=True)
        champ.focus()
        ttk.Button(ligne, text="Coller", command=self.coller).pack(side="left", padx=(6, 0))

        ttk.Label(cadre, text="Format :").pack(anchor="w")
        self.format = tk.StringVar(value="les2")
        choix = ttk.Frame(cadre)
        choix.pack(fill="x", pady=(2, 10))
        ttk.Radiobutton(choix, text="Vidéo MP4 + MP3", value="les2",
                        variable=self.format).pack(side="left")
        ttk.Radiobutton(choix, text="Vidéo MP4 seule", value="mp4",
                        variable=self.format).pack(side="left", padx=(16, 0))
        ttk.Radiobutton(choix, text="MP3 seul", value="mp3",
                        variable=self.format).pack(side="left", padx=(16, 0))

        ttk.Label(cadre, text="Dossier d'enregistrement :").pack(anchor="w")
        ligne2 = ttk.Frame(cadre)
        ligne2.pack(fill="x", pady=(2, 10))
        self.dossier = tk.StringVar(value=DOSSIER_DEFAUT)
        ttk.Entry(ligne2, textvariable=self.dossier).pack(side="left", fill="x", expand=True)
        ttk.Button(ligne2, text="Choisir…", command=self.choisir_dossier).pack(side="left", padx=(6, 0))

        ligne3 = ttk.Frame(cadre)
        ligne3.pack(fill="x", pady=(0, 10))
        ttk.Label(ligne3, text="Site qui demande d'être connecté : utiliser ma connexion de").pack(side="left")
        self.navigateur = tk.StringVar(value="Aucun")
        ttk.Combobox(ligne3, textvariable=self.navigateur, state="readonly", width=10,
                     values=["Aucun", "Firefox", "Chrome", "Edge"]).pack(side="left", padx=(6, 0))

        boutons = ttk.Frame(cadre)
        boutons.pack(fill="x", pady=(0, 8))
        self.bouton = ttk.Button(boutons, text="Télécharger", command=self.lancer)
        self.bouton.pack(side="left")
        ttk.Button(boutons, text="Ouvrir le dossier", command=self.ouvrir_dossier).pack(side="left", padx=(6, 0))

        self.barre = ttk.Progressbar(cadre, maximum=100)
        self.barre.pack(fill="x")
        self.etat = ttk.Label(cadre, text="Prêt.")
        self.etat.pack(anchor="w", pady=(4, 6))

        self.journal = tk.Text(cadre, height=10, wrap="word", state="disabled")
        self.journal.pack(fill="both", expand=True)

        if not self.ffmpeg:
            self.ecrire("Attention : ffmpeg est introuvable, la conversion en MP3/MP4 ne marchera pas.")

    # --- Actions de l'interface ---
    def coller(self):
        try:
            self.lien.set(self.clipboard_get().strip())
        except tk.TclError:
            pass

    def choisir_dossier(self):
        d = filedialog.askdirectory(initialdir=self.dossier.get())
        if d:
            self.dossier.set(d)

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

    def statut(self, texte, pourcent=None):
        def _maj():
            self.etat.configure(text=texte)
            if pourcent is not None:
                self.barre["value"] = pourcent
        self.after(0, _maj)

    # --- Téléchargement ---
    def lancer(self):
        lien = self.lien.get().strip()
        if not lien.startswith("http"):
            messagebox.showwarning("Lien manquant", "Colle d'abord le lien d'une vidéo.")
            return
        self.bouton.configure(state="disabled")
        self.barre["value"] = 0
        threading.Thread(target=self.telecharger, args=(lien,), daemon=True).start()

    def progression(self, d):
        if d["status"] == "downloading":
            total = d.get("total_bytes") or d.get("total_bytes_estimate") or 0
            fait = d.get("downloaded_bytes", 0)
            pct = fait * 100 / total if total else 0
            self.statut(f"Téléchargement… {pct:.0f} %  ({fait / 1e6:.1f} Mo)", pct)
        elif d["status"] == "finished":
            self.statut("Conversion en cours…", 100)
        elif d["status"] == "mp3":
            self.statut("Création du MP3…", 100)

    def telecharger(self, lien):
        dossier = self.dossier.get()
        navigateur = self.navigateur.get()
        try:
            self.statut("Recherche de la vidéo…", 0)
            infos, fichiers = moteur.telecharger(
                lien, self.format.get(), dossier,
                navigateur=None if navigateur == "Aucun" else navigateur,
                progression=self.progression, journal=Journal(self))
            for f in fichiers:
                self.ecrire("✔ Créé : " + os.path.basename(f))
            self.statut(f"Terminé : {infos.get('title', 'fichier')}", 100)
            self.ecrire("✔ Fichiers enregistrés dans : " + dossier)
        except Exception as e:  # noqa: BLE001
            self.statut("Échec du téléchargement.", 0)
            self.ecrire("Erreur : " + str(e))
            conseil = moteur.message_erreur(e)
            if conseil:
                self.ecrire("➜ " + conseil + " (Choisis ton navigateur dans la liste « utiliser ma connexion de ».)"
                            if "connecté" in conseil else "➜ " + conseil)
        finally:
            self.after(0, lambda: self.bouton.configure(state="normal"))


if __name__ == "__main__":
    Appli().mainloop()
