# -*- coding: utf-8 -*-
"""Coffre de Karapps : chiffre et déchiffre la liste privée avec le mot de passe maître.

Format (identique à la page web, qui utilise WebCrypto) :
  PBKDF2-SHA256 (600 000 tours, sel de 16 octets) -> clé AES-256
  AES-256-GCM (nonce de 12 octets) sur le JSON en UTF-8.
Le mot de passe n'est jamais enregistré. « Se souvenir sur ce PC » garde la clé
dérivée, protégée par Windows (DPAPI) : seule ta session Windows peut la relire.
"""
import base64
import ctypes
import ctypes.wintypes
import hashlib
import json
import os

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

TOURS = 600_000
DOSSIER_LOCAL = os.path.join(os.environ.get("LOCALAPPDATA", os.path.expanduser("~")), "Karapps")
FICHIER_CLE = os.path.join(DOSSIER_LOCAL, "cle-memorisee.bin")


class MauvaisMotDePasse(Exception):
    pass


def _b64(octets):
    return base64.b64encode(octets).decode("ascii")


def deriver_cle(mot_de_passe, sel, tours=TOURS):
    return hashlib.pbkdf2_hmac("sha256", mot_de_passe.encode("utf-8"), sel, tours, dklen=32)


def chiffrer(donnees, mot_de_passe):
    sel, nonce = os.urandom(16), os.urandom(12)
    cle = deriver_cle(mot_de_passe, sel)
    texte = json.dumps(donnees, ensure_ascii=False).encode("utf-8")
    return {"format": "karapps-coffre-1", "kdf": "PBKDF2-SHA256", "tours": TOURS,
            "sel": _b64(sel), "nonce": _b64(nonce),
            "donnees": _b64(AESGCM(cle).encrypt(nonce, texte, None))}


def ouvrir_avec_cle(coffre, cle):
    try:
        texte = AESGCM(cle).decrypt(base64.b64decode(coffre["nonce"]),
                                    base64.b64decode(coffre["donnees"]), None)
    except InvalidTag:
        raise MauvaisMotDePasse()
    return json.loads(texte.decode("utf-8"))


def ouvrir(coffre, mot_de_passe):
    """Renvoie (données, clé) ou lève MauvaisMotDePasse."""
    cle = deriver_cle(mot_de_passe, base64.b64decode(coffre["sel"]), coffre.get("tours", TOURS))
    return ouvrir_avec_cle(coffre, cle), cle


# ------------------------------------------------ « se souvenir sur ce PC » (DPAPI)
class _Blob(ctypes.Structure):
    _fields_ = [("cbData", ctypes.wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]


def _dpapi(octets, proteger):
    entree = _Blob(len(octets), ctypes.cast(ctypes.create_string_buffer(octets, len(octets)),
                                            ctypes.POINTER(ctypes.c_char)))
    sortie = _Blob()
    fonction = ctypes.windll.crypt32.CryptProtectData if proteger else ctypes.windll.crypt32.CryptUnprotectData
    if not fonction(ctypes.byref(entree), None, None, None, None, 0x01, ctypes.byref(sortie)):
        raise OSError("Protection Windows indisponible")
    try:
        return ctypes.string_at(sortie.pbData, sortie.cbData)
    finally:
        ctypes.windll.kernel32.LocalFree(sortie.pbData)


def memoriser_cle(cle, sel_b64):
    os.makedirs(DOSSIER_LOCAL, exist_ok=True)
    with open(FICHIER_CLE, "wb") as f:
        f.write(_dpapi(json.dumps({"sel": sel_b64, "cle": _b64(cle)}).encode(), True))


def cle_memorisee(sel_b64):
    """Clé gardée sur ce PC, si elle correspond au coffre actuel (sinon None)."""
    try:
        with open(FICHIER_CLE, "rb") as f:
            infos = json.loads(_dpapi(f.read(), False))
        if infos.get("sel") == sel_b64:
            return base64.b64decode(infos["cle"])
    except (OSError, ValueError, KeyError):
        pass
    return None


def oublier_cle():
    try:
        os.remove(FICHIER_CLE)
    except OSError:
        pass
