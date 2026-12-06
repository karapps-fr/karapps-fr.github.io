# -*- coding: utf-8 -*-
"""Petit tuto : ajouter le bouton « Téléchargeur de vidéos » dans Chrome (une seule fois par PC).

Chrome interdit d'installer une extension tout seul : ce guide ouvre les bonnes pages et
le bon dossier, puis vérifie lui-même que le bouton est bien ajouté.
Lancé à la fin de installer.bat (avec --auto : rien ne s'affiche si le bouton est déjà là).
"""
import glob
import os
import subprocess
import sys
import tkinter as tk
import winreg
from tkinter import ttk

DOSSIER = os.path.dirname(os.path.abspath(__file__))
EXTENSION = os.path.join(DOSSIER, "extension")
ID_EXTENSION = "abfhfnjejdmaepjkaeclogkahgnfhnce"  # fixé par la clé « key » du manifest
DONNEES_CHROME = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Google", "Chrome", "User Data")


def trouver_chrome():
    for racine in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
        try:
            with winreg.OpenKey(racine, r"Software\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe") as cle:
                chemin = winreg.QueryValue(cle, None)
                if chemin and os.path.isfile(chemin):
                    return chemin
        except OSError:
            pass
    for base in (os.environ.get("PROGRAMFILES", ""), os.environ.get("PROGRAMFILES(X86)", ""),
                 os.environ.get("LOCALAPPDATA", "")):
        chemin = os.path.join(base, "Google", "Chrome", "Application", "chrome.exe")
        if os.path.isfile(chemin):
            return chemin
    return None


def bouton_installe():
    """Vrai si l'extension apparaît dans un profil Chrome."""
    for fichier in glob.glob(os.path.join(DONNEES_CHROME, "*", "Secure Preferences")) + \
            glob.glob(os.path.join(DONNEES_CHROME, "*", "Preferences")):
        try:
            with open(fichier, encoding="utf-8", errors="ignore") as f:
                if ID_EXTENSION in f.read():
                    return True
        except OSError:
            pass
    return False


ETAPES = [
    ("Ajoutons le bouton dans Chrome",
     "Le Téléchargeur de vidéos a un bouton dans Chrome : sur la page d'une vidéo, un clic "
     "et elle est téléchargée.\n\nChrome ne permet pas de l'ajouter tout seul : il faut "
     "le faire une fois, en 3 petites étapes (moins d'une minute).\n\nCliquez sur « Ouvrir "
     "Chrome » : la page des extensions s'ouvre.", "Ouvrir Chrome"),
    ("Étape 1 sur 3 : le mode développeur",
     "Dans la page « Extensions » de Chrome, tout en haut à droite, activez l'interrupteur "
     "« Mode développeur ».\n\nTrois boutons apparaissent alors en haut à gauche de la page.",
     "C'est fait"),
    ("Étape 2 sur 3 : ajouter le bouton",
     "Cliquez sur « Montrer le dossier » : une fenêtre s'ouvre avec le dossier « extension » "
     "déjà sélectionné.\n\nAttrapez ce dossier avec la souris et glissez-le dans la page "
     "« Extensions » de Chrome, puis lâchez-le.\n\n(Autre façon : dans Chrome, « Charger "
     "l'extension non empaquetée », puis choisir ce dossier.)\n\nLe guide voit tout seul "
     "quand c'est réussi.", "Montrer le dossier"),
    ("Étape 3 sur 3 : épingler le bouton",
     "✔ Le bouton est ajouté !\n\nPour le garder visible : cliquez sur la pièce de puzzle "
     "à droite de la barre d'adresse de Chrome, puis sur la punaise à côté de "
     "« Téléchargeur de vidéos ».\n\nPour la navigation privée (facultatif) : cliquez sur "
     "« Détails » sous le bouton dans la page Extensions, puis activez « Autoriser en mode "
     "navigation privée ».", "Terminé"),
]


class Guide(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Bouton Chrome — Téléchargeur de vidéos")
        self.geometry("520x380")
        self.resizable(False, False)
        self.attributes("-topmost", True)
        self.chrome = trouver_chrome()
        cadre = ttk.Frame(self, padding=20)
        cadre.pack(fill="both", expand=True)
        self.titre = ttk.Label(cadre, font=("Segoe UI", 14, "bold"))
        self.titre.pack(anchor="w")
        self.texte = ttk.Label(cadre, wraplength=470, justify="left", font=("Segoe UI", 10))
        self.texte.pack(anchor="w", pady=(12, 0), fill="both", expand=True)
        self.etat = ttk.Label(cadre, foreground="#2b8a3e", font=("Segoe UI", 10, "bold"))
        self.etat.pack(anchor="w", pady=(6, 6))
        bas = ttk.Frame(cadre)
        bas.pack(fill="x")
        ttk.Button(bas, text="Plus tard", command=self.destroy).pack(side="left")
        self.suivant = ttk.Button(bas, command=self.action)
        self.suivant.pack(side="right")
        self.passer = ttk.Button(bas, text="C'est fait", command=self.etape_suivante)
        self.etape = 0
        self.afficher()

    def afficher(self):
        titre, texte, bouton = ETAPES[self.etape]
        if self.etape == 0 and not self.chrome:
            texte = ("Google Chrome n'est pas installé sur ce PC. Installez-le, puis relancez ce guide "
                     "(« guide-bouton-chrome.bat » dans le dossier du logiciel).")
            bouton = "Fermer"
        self.titre.configure(text=titre)
        self.texte.configure(text=texte)
        self.suivant.configure(text=bouton)
        self.passer.pack_forget()
        if self.etape == 2:
            self.passer.pack(side="right", padx=(0, 8))
            self.etat.configure(text="En attente du bouton…", foreground="#868e96")
            self.surveiller()
        else:
            self.etat.configure(text="")

    def ouvrir_chrome(self, adresse):
        subprocess.Popen([self.chrome, adresse])

    def action(self):
        if self.etape == 0:
            if not self.chrome:
                return self.destroy()
            self.ouvrir_chrome("chrome://extensions")
            self.clipboard_clear()
            self.clipboard_append("chrome://extensions")
        elif self.etape == 2:
            subprocess.Popen(["explorer", "/select,", EXTENSION])
            return
        elif self.etape == 3:
            return self.destroy()
        self.etape_suivante()

    def etape_suivante(self):
        if self.etape == 2 and not bouton_installe():
            self.etat.configure(text="Chrome n'a pas encore enregistré le bouton : patientez quelques "
                                     "secondes ou réessayez de glisser le dossier.", foreground="#c92a2a")
            return
        self.etape = min(self.etape + 1, len(ETAPES) - 1)
        self.afficher()

    def surveiller(self):
        if self.etape != 2:
            return
        if bouton_installe():
            self.etape = 3
            self.afficher()
            self.lift()
            return
        self.after(1500, self.surveiller)


if __name__ == "__main__":
    if "--auto" in sys.argv and (bouton_installe() or not trouver_chrome()):
        sys.exit(0)
    Guide().mainloop()
