"""Mon Coffre : gestionnaire de mots de passe, compatible KeePass."""
import json
import os
import shutil
import time
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

import presse_papiers
from coffre import Coffre, generer

TITRE = "Mon Coffre"
DOSSIER = os.path.join(os.environ["LOCALAPPDATA"], "MonCoffre")
REGLAGES = os.path.join(DOSSIER, "reglages.json")  # ne contient aucun secret
SAUVEGARDES = os.path.join(os.path.expanduser("~"), "Documents", "Mon Coffre - sauvegardes")
VERROU_APRES = 5 * 60  # secondes sans activité
EFFACER_APRES = 20     # secondes


def lire_chemin():
    try:
        with open(REGLAGES, encoding="utf-8") as f:
            return json.load(f)["coffre"]
    except (OSError, ValueError, KeyError):
        return ""


def noter_chemin(chemin):
    os.makedirs(DOSSIER, exist_ok=True)
    with open(REGLAGES, "w", encoding="utf-8") as f:
        json.dump({"coffre": chemin}, f)


class Application(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title(TITRE)
        self.geometry("900x560")
        self.minsize(760, 480)
        self.coffre = None
        self.courant = None      # uuid de l'entrée affichée
        self.copie = None        # numéro du presse-papiers à effacer
        self.activite = time.monotonic()
        self.cadre = None
        for evenement in ("<Key>", "<Button>", "<Motion>"):
            self.bind_all(evenement, self._bouge, add="+")
        self.protocol("WM_DELETE_WINDOW", self.quitter)
        self.ecran_ouverture()
        self.after(1000, self.surveiller)

    def _bouge(self, _=None):
        self.activite = time.monotonic()

    def _nouveau_cadre(self):
        if self.cadre:
            self.cadre.destroy()
        self.cadre = ttk.Frame(self, padding=16)
        self.cadre.pack(fill="both", expand=True)
        return self.cadre

    # ---------- ouverture ----------
    def ecran_ouverture(self):
        c = self._nouveau_cadre()
        boite = ttk.Frame(c)
        boite.place(relx=0.5, rely=0.45, anchor="center")
        ttk.Label(boite, text="🔒 " + TITRE, font=("Segoe UI", 20)).pack(pady=(0, 16))
        self.chemin = tk.StringVar(value=lire_chemin())
        ttk.Label(boite, text="Fichier du coffre :").pack(anchor="w")
        ttk.Entry(boite, textvariable=self.chemin, width=60, state="readonly").pack()
        ligne = ttk.Frame(boite)
        ligne.pack(pady=4)
        ttk.Button(ligne, text="Ouvrir un autre coffre…", command=self.choisir).pack(side="left", padx=4)
        ttk.Button(ligne, text="Créer un nouveau coffre…", command=self.creer).pack(side="left", padx=4)
        ttk.Label(boite, text="Mot de passe maître :").pack(anchor="w", pady=(16, 0))
        self.saisie = ttk.Entry(boite, show="•", width=40)
        self.saisie.pack()
        self.saisie.bind("<Return>", lambda _: self.ouvrir())
        self.saisie.focus_set()
        ttk.Button(boite, text="Déverrouiller", command=self.ouvrir).pack(pady=12)

    def choisir(self):
        chemin = filedialog.askopenfilename(title="Ouvrir un coffre", filetypes=[("Coffre KeePass", "*.kdbx")])
        if chemin:
            self.chemin.set(chemin)
            self.saisie.focus_set()

    def ouvrir(self):
        chemin, mdp = self.chemin.get(), self.saisie.get()
        if not os.path.isfile(chemin):
            messagebox.showwarning(TITRE, "Choisis d'abord un coffre (ou crée-en un).\n\n"
                                   "Si le fichier a disparu, les copies sont dans :\n" + SAUVEGARDES)
            return
        try:
            self.config(cursor="watch")
            self.update()
            self.coffre = Coffre(chemin, mdp, SAUVEGARDES)
        except Exception as erreur:
            messagebox.showerror(TITRE, "Impossible d'ouvrir : mot de passe incorrect ou fichier abîmé.\n\n"
                                 "(%s)" % type(erreur).__name__)
            return
        finally:
            self.config(cursor="")
        noter_chemin(chemin)
        self.ecran_principal()

    def creer(self):
        messagebox.showinfo(TITRE, "Pour le retrouver sur ton téléphone, enregistre le coffre dans ton "
                            "dossier Google Drive.")
        chemin = filedialog.asksaveasfilename(title="Créer un coffre", defaultextension=".kdbx",
                                              initialfile="MonCoffre.kdbx",
                                              filetypes=[("Coffre KeePass", "*.kdbx")],
                                              confirmoverwrite=False)
        if not chemin:
            return
        mdp = self.demander_nouveau_mdp()
        if not mdp:
            return
        try:
            self.coffre = Coffre.creer(chemin, mdp, SAUVEGARDES)
        except Exception as erreur:
            messagebox.showerror(TITRE, str(erreur))
            return
        noter_chemin(chemin)
        messagebox.showinfo(TITRE, "Coffre créé.\n\nÉcris MAINTENANT ton mot de passe maître sur papier et "
                            "range la feuille en lieu sûr. Personne ne peut le retrouver.")
        self.ecran_principal()

    def demander_nouveau_mdp(self):
        fen = tk.Toplevel(self)
        fen.title("Mot de passe maître")
        fen.transient(self)
        fen.resizable(False, False)
        cadre = ttk.Frame(fen, padding=16)
        cadre.pack()
        ttk.Label(cadre, text="Au moins 12 caractères. 5 mots au hasard, c'est très bien.").pack()
        un, deux = ttk.Entry(cadre, show="•", width=40), ttk.Entry(cadre, show="•", width=40)
        ttk.Label(cadre, text="Mot de passe maître :").pack(anchor="w", pady=(8, 0))
        un.pack()
        ttk.Label(cadre, text="Encore une fois :").pack(anchor="w", pady=(8, 0))
        deux.pack()
        resultat = []

        def valider(_=None):
            if len(un.get()) < 12:
                messagebox.showwarning(TITRE, "Trop court : 12 caractères minimum.", parent=fen)
            elif un.get() != deux.get():
                messagebox.showwarning(TITRE, "Les deux saisies sont différentes.", parent=fen)
            else:
                resultat.append(un.get())
                fen.destroy()
        ttk.Button(cadre, text="Valider", command=valider).pack(pady=(12, 0))
        deux.bind("<Return>", valider)
        un.focus_set()
        fen.grab_set()
        self.wait_window(fen)
        return resultat[0] if resultat else None

    # ---------- écran principal ----------
    def ecran_principal(self):
        c = self._nouveau_cadre()
        barre = ttk.Frame(c)
        barre.pack(fill="x")
        ttk.Label(barre, text="Rechercher :").pack(side="left")
        self.recherche = tk.StringVar()
        self.recherche.trace_add("write", lambda *_: self.remplir())
        ttk.Entry(barre, textvariable=self.recherche, width=30).pack(side="left", padx=6)
        ttk.Button(barre, text="Verrouiller", command=self.verrouiller).pack(side="right")
        ttk.Button(barre, text="Copie de secours…", command=self.copie_secours).pack(side="right", padx=4)
        ttk.Button(barre, text="Changer le mot de passe maître…", command=self.changer_maitre).pack(side="right")

        corps = ttk.Frame(c)
        corps.pack(fill="both", expand=True, pady=(10, 0))
        gauche = ttk.Frame(corps)
        gauche.pack(side="left", fill="y")
        self.liste = ttk.Treeview(gauche, show="tree", selectmode="browse")
        self.liste.column("#0", width=260)
        self.liste.pack(fill="y", expand=True)
        self.liste.bind("<<TreeviewSelect>>", lambda _: self.afficher())
        ttk.Button(gauche, text="+ Nouvelle entrée", command=self.nouvelle).pack(fill="x", pady=(6, 0))

        fiche = ttk.Frame(corps, padding=(16, 0))
        fiche.pack(side="left", fill="both", expand=True)
        fiche.columnconfigure(1, weight=1)
        self.champs = {}
        for rang, (cle, libelle) in enumerate((("titre", "Titre"), ("identifiant", "Identifiant"),
                                               ("mdp", "Mot de passe"), ("url", "Adresse web"))):
            ttk.Label(fiche, text=libelle).grid(row=rang, column=0, sticky="w", pady=4, padx=(0, 8))
            champ = ttk.Entry(fiche, show="•" if cle == "mdp" else "")
            champ.grid(row=rang, column=1, sticky="ew")
            self.champs[cle] = champ
        ttk.Button(fiche, text="Copier", command=lambda: self.copier("identifiant")).grid(row=1, column=2, padx=4)
        ttk.Button(fiche, text="Copier", command=lambda: self.copier("mdp")).grid(row=2, column=2, padx=4)
        ttk.Button(fiche, text="Voir", command=self.voir).grid(row=2, column=3)
        ttk.Button(fiche, text="Générer", command=self.generer).grid(row=2, column=4, padx=4)
        ttk.Label(fiche, text="Notes").grid(row=4, column=0, sticky="nw", pady=4)
        self.notes = tk.Text(fiche, height=8, wrap="word", font=("Segoe UI", 10))
        self.notes.grid(row=4, column=1, columnspan=4, sticky="nsew")
        fiche.rowconfigure(4, weight=1)
        bas = ttk.Frame(fiche)
        bas.grid(row=5, column=1, columnspan=4, sticky="e", pady=(8, 0))
        ttk.Button(bas, text="Mettre à la corbeille", command=self.jeter).pack(side="left", padx=4)
        ttk.Button(bas, text="Enregistrer", command=self.enregistrer).pack(side="left")
        self.etat = ttk.Label(c, text="Sauvegardes automatiques : " + SAUVEGARDES, foreground="#555")
        self.etat.pack(anchor="w", pady=(8, 0))
        self.vider()
        self.remplir()

    def valeurs(self):
        v = [self.champs[k].get() for k in ("titre", "identifiant", "mdp", "url")]
        return v + [self.notes.get("1.0", "end-1c")]

    def poser(self, valeurs):
        for cle, valeur in zip(("titre", "identifiant", "mdp", "url"), valeurs):
            self.champs[cle].delete(0, "end")
            self.champs[cle].insert(0, valeur or "")
        self.champs["mdp"].config(show="•")
        self.notes.delete("1.0", "end")
        self.notes.insert("1.0", valeurs[4] or "")
        self.origine = self.valeurs()

    def vider(self):
        self.courant = None
        self.poser([""] * 5)

    def abandon_accepte(self):
        if self.valeurs() == self.origine:
            return True
        return messagebox.askyesno(TITRE, "Les changements non enregistrés seront perdus. Continuer ?")

    def remplir(self):
        self.liste.delete(*self.liste.get_children())
        self.uuids = {}
        for e in self.coffre.entrees(self.recherche.get()):
            ident = str(e.uuid)
            self.uuids[ident] = e.uuid
            self.liste.insert("", "end", iid=ident, text=e.title or "(sans titre)")
        if self.courant and str(self.courant) in self.uuids:
            self.liste.selection_set(str(self.courant))

    def afficher(self):
        choix = self.liste.selection()
        if not choix or self.uuids[choix[0]] == self.courant:
            return
        if not self.abandon_accepte():
            if self.courant and str(self.courant) in self.uuids:
                self.liste.selection_set(str(self.courant))
            else:
                self.liste.selection_remove(choix[0])
            return
        e = self.coffre.entree(self.uuids[choix[0]])
        self.courant = e.uuid
        self.poser([e.title, e.username, e.password, e.url, e.notes])

    def nouvelle(self):
        if self.abandon_accepte():
            self.liste.selection_remove(self.liste.selection())
            self.vider()
            self.champs["titre"].focus_set()

    def enregistrer(self):
        titre, identifiant, mdp, url, notes = self.valeurs()
        if not titre.strip():
            messagebox.showwarning(TITRE, "Donne un titre à l'entrée.")
            return
        try:
            self.courant = self.coffre.enregistrer(self.courant, titre, identifiant, mdp, url, notes)
        except Exception as erreur:
            messagebox.showerror(TITRE, "NON enregistré : %s" % erreur)
            return
        self.origine = self.valeurs()
        self.remplir()
        self.etat.config(text="Enregistré et sauvegardé à " + time.strftime("%H:%M:%S"))

    def jeter(self):
        if not self.courant or not messagebox.askyesno(TITRE, "Mettre cette entrée à la corbeille du coffre ?"):
            return
        try:
            self.coffre.jeter(self.courant)
        except Exception as erreur:
            messagebox.showerror(TITRE, "Rien n'a été changé : %s" % erreur)
            return
        self.vider()
        self.remplir()

    def voir(self):
        champ = self.champs["mdp"]
        champ.config(show="" if champ.cget("show") else "•")

    def generer(self):
        champ = self.champs["mdp"]
        if champ.get() and not messagebox.askyesno(TITRE, "Remplacer le mot de passe affiché ?"):
            return
        champ.delete(0, "end")
        champ.insert(0, generer())

    def copier(self, cle):
        texte = self.champs[cle].get()
        if not texte:
            return
        try:
            self.copie = presse_papiers.copier(self, texte)
        except OSError as erreur:
            messagebox.showwarning(TITRE, str(erreur))
            return
        numero = self.copie
        self.after(EFFACER_APRES * 1000, lambda: presse_papiers.effacer(self, numero))
        self.etat.config(text="Copié. Effacé du presse-papiers dans %d secondes." % EFFACER_APRES)

    def copie_secours(self):
        cible = filedialog.asksaveasfilename(title="Copie de secours (clé USB, autre disque…)",
                                             defaultextension=".kdbx",
                                             initialfile="MonCoffre_secours_%s.kdbx" % time.strftime("%Y-%m-%d"),
                                             filetypes=[("Coffre KeePass", "*.kdbx")])
        if not cible:
            return
        try:
            self.coffre.rafraichir()
            shutil.copy2(self.coffre.chemin, cible)
        except Exception as erreur:
            messagebox.showerror(TITRE, "Copie impossible : %s" % erreur)
            return
        messagebox.showinfo(TITRE, "Copie chiffrée faite. Elle s'ouvre avec ton mot de passe maître actuel.")

    def changer_maitre(self):
        mdp = self.demander_nouveau_mdp()
        if not mdp:
            return
        try:
            self.coffre.changer_mot_de_passe(mdp)
        except Exception as erreur:
            messagebox.showerror(TITRE, "Mot de passe inchangé : %s" % erreur)
            return
        messagebox.showinfo(TITRE, "Changé. Mets à jour ta feuille papier.\n"
                            "Les anciennes sauvegardes gardent l'ancien mot de passe.")

    # ---------- sécurité ----------
    def verrouiller(self):
        if self.copie:
            presse_papiers.effacer(self, self.copie)
        for fenetre in self.winfo_children():
            if isinstance(fenetre, tk.Toplevel):
                fenetre.destroy()
        self.coffre = None
        self.courant = None
        self.ecran_ouverture()

    def surveiller(self):
        self.after(1000, self.surveiller)
        if not self.coffre:
            return
        if time.monotonic() - self.activite > VERROU_APRES:
            self.verrouiller()
            return
        try:
            # Recharge les changements venus du téléphone, sauf si une saisie est en cours.
            if self.valeurs() == self.origine and self.coffre.rafraichir():
                e = self.coffre.entree(self.courant) if self.courant else None
                if e is None:
                    self.vider()
                else:
                    self.poser([e.title, e.username, e.password, e.url, e.notes])
                self.remplir()
                self.etat.config(text="Coffre mis à jour depuis un autre appareil.")
        except Exception:
            self.etat.config(text="Fichier du coffre momentanément illisible (synchronisation en cours ?).")

    def quitter(self):
        if self.coffre and not self.abandon_accepte():
            return
        if self.copie:
            presse_papiers.effacer(self, self.copie)
        self.destroy()


if __name__ == "__main__":
    Application().mainloop()
