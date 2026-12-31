"""Cœur de Mon Coffre : fichier au format KeePass (.kdbx), sauvegardes, générateur.

Le chiffrement est celui de la bibliothèque pykeepass : rien n'est chiffré « maison ».
"""
import hashlib
import os
import secrets
import shutil
import string
import time

from pykeepass import PyKeePass, create_database

GARDER = 60  # nombre de sauvegardes datées conservées
SYMBOLES = "!@#$%&*+-=?_"


def generer(longueur=20, symboles=True):
    familles = [string.ascii_lowercase, string.ascii_uppercase, string.digits]
    if symboles:
        familles.append(SYMBOLES)
    tous = "".join(familles)
    while True:
        mdp = "".join(secrets.choice(tous) for _ in range(longueur))
        if all(any(c in f for c in mdp) for f in familles):
            return mdp


def empreinte(chemin):
    with open(chemin, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def sauvegarder_copie(chemin, dossier, garder=GARDER):
    """Copie datée du coffre (toujours chiffrée). Les plus anciennes sont retirées."""
    os.makedirs(dossier, exist_ok=True)
    base = os.path.splitext(os.path.basename(chemin))[0]
    cible = os.path.join(dossier, "%s_%s_%03d.kdbx" % (
        base, time.strftime("%Y%m%d-%H%M%S"), time.time_ns() // 1_000_000 % 1000))
    shutil.copy2(chemin, cible)
    copies = sorted(f for f in os.listdir(dossier)
                    if f.startswith(base + "_") and f.endswith(".kdbx"))
    for vieux in copies[:-garder]:
        os.remove(os.path.join(dossier, vieux))
    return cible


class Coffre:
    def __init__(self, chemin, mot_de_passe, dossier_sauvegardes):
        self.chemin = chemin
        self.mdp = mot_de_passe
        self.sauvegardes = dossier_sauvegardes
        self._charger()
        sauvegarder_copie(self.chemin, self.sauvegardes)

    @classmethod
    def creer(cls, chemin, mot_de_passe, dossier_sauvegardes):
        if os.path.exists(chemin):
            raise FileExistsError("Un fichier existe déjà à cet endroit : je ne l'écrase pas.")
        create_database(chemin, password=mot_de_passe)
        return cls(chemin, mot_de_passe, dossier_sauvegardes)

    def _charger(self):
        self.kp = PyKeePass(self.chemin, password=self.mdp)
        self.vu = empreinte(self.chemin)

    def rafraichir(self):
        """Recharge si le fichier a changé (modif depuis le téléphone). Renvoie True dans ce cas."""
        if empreinte(self.chemin) == self.vu:
            return False
        self._charger()
        sauvegarder_copie(self.chemin, self.sauvegardes)
        return True

    def _modifier(self, action):
        # On repart toujours de la dernière version du fichier, pour ne rien écraser.
        self.rafraichir()
        temporaire = self.chemin + ".tmp"
        try:
            resultat = action(self.kp)
            self.kp.save(temporaire)
            PyKeePass(temporaire, password=self.mdp)  # relecture avant de remplacer
            os.replace(temporaire, self.chemin)
        except BaseException:
            if os.path.exists(temporaire):
                os.remove(temporaire)
            self._charger()  # annule la modification gardée en mémoire
            raise
        self.vu = empreinte(self.chemin)
        sauvegarder_copie(self.chemin, self.sauvegardes)
        return resultat

    def entrees(self, recherche=""):
        corbeille = self.kp.recyclebin_group
        jetees = {e.uuid for e in corbeille.entries} if corbeille is not None else set()
        texte = recherche.strip().lower()
        liste = [e for e in self.kp.entries
                 if e.uuid not in jetees
                 and texte in " ".join(filter(None, (e.title, e.username, e.url, e.notes))).lower()]
        return sorted(liste, key=lambda e: (e.title or "").lower())

    def entree(self, uuid):
        return self.kp.find_entries(uuid=uuid, first=True)

    def enregistrer(self, uuid, titre, identifiant, mdp, url, notes):
        """uuid=None crée une entrée. Renvoie l'uuid."""
        def action(kp):
            e = kp.find_entries(uuid=uuid, first=True) if uuid else None
            if e is None:
                e = kp.add_entry(kp.root_group, titre, identifiant, mdp,
                                 url=url, notes=notes, force_creation=True)
            else:
                e.save_history()  # l'ancien mot de passe reste dans l'historique
                e.title, e.username, e.password = titre, identifiant, mdp
                e.url, e.notes = url, notes
                e.touch(modify=True)
            return e.uuid
        return self._modifier(action)

    def jeter(self, uuid):
        """Met à la corbeille du coffre (récupérable avec KeePass)."""
        def action(kp):
            e = kp.find_entries(uuid=uuid, first=True)
            if e is not None:
                kp.trash_entry(e)
        self._modifier(action)

    def changer_mot_de_passe(self, nouveau):
        ancien = self.mdp

        def action(kp):
            kp.password = nouveau
            self.mdp = nouveau
        try:
            self._modifier(action)
        except BaseException:
            self.mdp = ancien
            self._charger()
            raise
