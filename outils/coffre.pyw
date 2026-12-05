# -*- coding: utf-8 -*-
"""Karapps — créer ou modifier le coffre privé (à lancer sur le PC de développement).

Lit prive/prive.json (jamais envoyé sur GitHub), le chiffre avec le mot de passe maître
et écrit docs/coffre.json (envoyé sur GitHub, illisible sans le mot de passe).
Le mot de passe n'est enregistré nulle part : s'il est oublié, il suffit d'en choisir
un nouveau ici (la liste en clair reste sur ce PC).
"""
import json
import os
import sys
import tkinter as tk
from tkinter import messagebox, ttk

RACINE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(RACINE, "lanceur"))
import coffre  # noqa: E402

PRIVE = os.path.join(RACINE, "prive", "prive.json")
SORTIE = os.path.join(RACINE, "docs", "coffre.json")


class Fenetre(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Karapps — mot de passe maître")
        self.geometry("460x300")
        self.resizable(False, False)
        cadre = ttk.Frame(self, padding=18)
        cadre.pack(fill="both", expand=True)
        ttk.Label(cadre, text="Choisis le mot de passe maître de Karapps.",
                  font=("Segoe UI", 11, "bold")).pack(anchor="w")
        ttk.Label(cadre, wraplength=420, foreground="#868e96",
                  text="Au moins 12 caractères. Il protège tes liens privés sur le site et dans le "
                       "lanceur. Il n'est enregistré nulle part : retiens-le (ou note-le dans un "
                       "gestionnaire de mots de passe).").pack(anchor="w", pady=(4, 12))
        ttk.Label(cadre, text="Mot de passe :").pack(anchor="w")
        self.mdp1 = ttk.Entry(cadre, show="•", width=40)
        self.mdp1.pack(anchor="w", pady=(0, 8))
        self.mdp1.focus()
        ttk.Label(cadre, text="Encore une fois :").pack(anchor="w")
        self.mdp2 = ttk.Entry(cadre, show="•", width=40)
        self.mdp2.pack(anchor="w")
        self.mdp2.bind("<Return>", self.valider)
        ttk.Button(cadre, text="Chiffrer le coffre", command=self.valider).pack(anchor="w", pady=(14, 0))

    def valider(self, _=None):
        a, b = self.mdp1.get(), self.mdp2.get()
        if len(a) < 12:
            messagebox.showwarning("Karapps", "Le mot de passe doit faire au moins 12 caractères.")
            return
        if a != b:
            messagebox.showwarning("Karapps", "Les deux mots de passe sont différents.")
            return
        with open(PRIVE, encoding="utf-8") as f:
            donnees = json.load(f)
        resultat = coffre.chiffrer(donnees, a)
        donnees_relues, _ = coffre.ouvrir(resultat, a)  # vérification
        assert donnees_relues == donnees
        os.makedirs(os.path.dirname(SORTIE), exist_ok=True)
        with open(SORTIE, "w", encoding="utf-8") as f:
            json.dump(resultat, f, indent=1)
        coffre.oublier_cle()
        messagebox.showinfo("Karapps", "Coffre chiffré (%d applis privées).\n\nIl sera envoyé sur GitHub "
                                       "à la prochaine publication." % len(donnees.get("applis", [])))
        self.destroy()


if __name__ == "__main__":
    Fenetre().mainloop()
