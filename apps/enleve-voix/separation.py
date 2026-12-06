# -*- coding: utf-8 -*-
"""Moteur de l'appli « Enlève voix » : sépare la voix et la musique avec Demucs.

Utilisable sans fenêtre pour les tests :
    python separation.py "chemin\\musique.mp3"
    python separation.py "https://www.youtube.com/watch?v=..."
"""
import glob
import os
import shutil
import subprocess
import sys
import tempfile

DOSSIER = os.path.dirname(os.path.abspath(__file__))
DOSSIER_RESULTATS = os.path.join(DOSSIER, "Résultats")
# Les modèles Demucs (~80 Mo chacun) sont rangés dans le dossier de l'appli.
os.environ.setdefault("TORCH_HOME", os.path.join(DOSSIER, "modeles"))
os.environ.setdefault("HF_HOME", os.path.join(DOSSIER, "modeles", "huggingface"))
os.environ.setdefault("HF_HUB_DISABLE_SYMLINKS_WARNING", "1")
os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")

TAUX = 44100
SANS_FENETRE = getattr(subprocess, "CREATE_NO_WINDOW", 0)
EXTENSIONS_VIDEO = (".mp4", ".mkv", ".mov", ".avi", ".webm", ".m4v", ".wmv", ".flv")

QUALITES = {
    "normale": "htdemucs",      # rapide
    "meilleure": "htdemucs_ft",  # environ 4 fois plus lent, un peu plus propre
}


class Annule(Exception):
    """L'utilisateur a demandé l'arrêt."""


def trouver_ffmpeg():
    chemin = shutil.which("ffmpeg")
    if chemin:
        return chemin
    motif = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Microsoft", "WinGet",
                         "Packages", "Gyan.FFmpeg*", "*", "bin", "ffmpeg.exe")
    trouves = glob.glob(motif)
    return trouves[0] if trouves else None


def nom_propre(texte):
    interdit = '<>:"/\\|?*'
    texte = "".join("_" if c in interdit or ord(c) < 32 else c for c in texte).strip(" .")
    return texte[:150] or "musique"


# ------------------------------------------------------------------ entrée
def telecharger_son(lien, dossier, signaler):
    """Télécharge le son d'un lien (YouTube, TikTok…) avec yt-dlp. Renvoie (fichier, titre)."""
    import yt_dlp

    def suivi(d):
        if d.get("status") == "downloading":
            total = d.get("total_bytes") or d.get("total_bytes_estimate") or 0
            if total:
                signaler("Téléchargement du son… %d %%" % (d.get("downloaded_bytes", 0) * 100 / total),
                         d.get("downloaded_bytes", 0) * 10 / total)

    options = {"format": "bestaudio/best", "outtmpl": os.path.join(dossier, "source.%(ext)s"),
               "noplaylist": True, "quiet": True, "no_warnings": True, "noprogress": True,
               "progress_hooks": [suivi]}
    with yt_dlp.YoutubeDL(options) as ydl:
        infos = ydl.extract_info(lien, download=True)
        fichier = ydl.prepare_filename(infos)
    return fichier, infos.get("title") or "musique"


def lire_audio(ffmpeg, fichier):
    """Décode n'importe quel fichier audio ou vidéo en stéréo 44,1 kHz (tableau numpy 2 × N)."""
    import numpy as np
    commande = [ffmpeg, "-v", "error", "-i", fichier, "-map", "0:a:0", "-f", "f32le",
                "-ac", "2", "-ar", str(TAUX), "-"]
    resultat = subprocess.run(commande, capture_output=True, creationflags=SANS_FENETRE)
    if resultat.returncode != 0 or not resultat.stdout:
        raise RuntimeError("Impossible de lire le son de ce fichier.\n"
                           + resultat.stderr.decode("utf-8", "replace")[-400:])
    return np.frombuffer(resultat.stdout, dtype=np.float32).reshape(-1, 2).T.copy()


def ecrire_audio(ffmpeg, son, fichier, format_sortie):
    """Enregistre un tableau 2 × N en MP3 (320 kbit/s) ou en WAV (24 bits)."""
    import numpy as np
    donnees = np.ascontiguousarray(np.clip(son, -1, 1).T, dtype=np.float32).tobytes()
    codage = ["-c:a", "libmp3lame", "-b:a", "320k"] if format_sortie == "mp3" else ["-c:a", "pcm_s24le"]
    commande = [ffmpeg, "-v", "error", "-y", "-f", "f32le", "-ar", str(TAUX), "-ac", "2",
                "-i", "-"] + codage + [fichier]
    resultat = subprocess.run(commande, input=donnees, capture_output=True, creationflags=SANS_FENETRE)
    if resultat.returncode != 0:
        raise RuntimeError("Impossible d'enregistrer " + os.path.basename(fichier) + ".\n"
                           + resultat.stderr.decode("utf-8", "replace")[-400:])


def video_sans_voix(ffmpeg, video, son_wav, fichier):
    """Remet l'image de la vidéo d'origine avec la musique sans voix."""
    commande = [ffmpeg, "-v", "error", "-y", "-i", video, "-i", son_wav, "-map", "0:v:0",
                "-map", "1:a:0", "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-shortest", fichier]
    resultat = subprocess.run(commande, capture_output=True, creationflags=SANS_FENETRE)
    if resultat.returncode != 0:
        raise RuntimeError("Impossible de créer la vidéo sans voix.\n"
                           + resultat.stderr.decode("utf-8", "replace")[-400:])


# ------------------------------------------------------------------ séparation
def separer(son, qualite, signaler, arret, debut=10, fin=90):
    """Sépare le son. Renvoie (musique_sans_voix, voix, nom_du_processeur)."""
    pistes, nom = separer_pistes(son, qualite, signaler, arret, debut, fin)
    voix = pistes["vocals"]
    musique = sum(p for n, p in pistes.items() if n != "vocals")
    return musique, voix, nom


def separer_pistes(son, qualite, signaler, arret, debut=10, fin=90):
    """Sépare le son en 4 pistes. Renvoie ({« drums », « bass », « other », « vocals »}, processeur)."""
    import torch
    from demucs import apply as demucs_apply
    from demucs.pretrained import get_model

    signaler("Chargement du modèle Demucs (la première fois : téléchargement d'environ 80 Mo)…", debut)
    modele = get_model(QUALITES.get(qualite, "htdemucs"))
    modele.eval()

    # Suivre l'avancement : Demucs utilise tqdm, on le remplace par un suivi maison.
    class Suivi:
        def __init__(self, elements, **options):
            self.elements = list(elements)

        def __iter__(self):
            total = max(1, len(self.elements))
            for n, element in enumerate(self.elements):
                if arret.is_set():
                    raise Annule()
                pct = debut + (fin - debut) * n / total
                signaler("Séparation de la voix… %d %%" % (n * 100 / total), pct)
                yield element

    class FauxTqdm:
        tqdm = Suivi

    demucs_apply.tqdm = FauxTqdm

    onde = torch.from_numpy(son)
    reference = onde.mean(0)
    moyenne, ecart = reference.mean(), reference.std() + 1e-8
    onde = (onde - moyenne) / ecart

    def calculer(appareil):
        with torch.no_grad():
            return demucs_apply.apply_model(modele, onde[None], device=appareil, shifts=1,
                                            split=True, overlap=0.25, progress=True)[0]

    appareil = "cuda" if torch.cuda.is_available() else "cpu"
    nom = torch.cuda.get_device_name(0) if appareil == "cuda" else "processeur"
    try:
        sources = calculer(appareil)
    except torch.cuda.OutOfMemoryError:
        torch.cuda.empty_cache()
        signaler("Mémoire de la carte graphique insuffisante : calcul sur le processeur (plus lent)…", debut)
        nom = "processeur"
        sources = calculer("cpu")
    sources = (sources * ecart + moyenne).cpu().numpy()
    return {n: sources[i] for i, n in enumerate(modele.sources)}, nom


# ------------------------------------------------------------------ tout enchaîner
def traiter(entree, dossier_sortie=DOSSIER_RESULTATS, garder="les2", format_sortie="mp3",
            qualite="normale", faire_video=True, signaler=None, arret=None):
    """Traite un fichier ou un lien. Renvoie la liste des fichiers créés.

    garder : « musique » (sans voix), « voix » (voix seule), « les2 », ou « kit » (kit BeatLab :
    samples découpés + rythme, voir kit_beatlab.py).
    """
    import threading
    signaler = signaler or (lambda texte, pct=None: print(texte))
    arret = arret or threading.Event()
    ffmpeg = trouver_ffmpeg()
    if not ffmpeg:
        raise RuntimeError("ffmpeg est introuvable : relancer installer.bat.")
    os.makedirs(dossier_sortie, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="enleve_voix_") as temporaire:
        if entree.lower().startswith("http"):
            fichier, titre = telecharger_son(entree, temporaire, signaler)
            video = None
        else:
            if not os.path.isfile(entree):
                raise RuntimeError("Fichier introuvable : " + entree)
            fichier, titre = entree, os.path.splitext(os.path.basename(entree))[0]
            video = entree if entree.lower().endswith(EXTENSIONS_VIDEO) else None
        titre = nom_propre(titre)

        signaler("Lecture du son…", 10)
        son = lire_audio(ffmpeg, fichier)
        if garder == "kit":
            import kit_beatlab
            pistes, processeur = separer_pistes(son, qualite, signaler, arret, 10, 75)
            chemin, resume = kit_beatlab.creer_kit(pistes, titre, dossier_sortie, signaler, arret)
            details = ", ".join("%d %s" % (n, c) for c, n in resume["par_categorie"].items())
            signaler("Kit créé : %d sons (%s), tempo %s BPM (calcul : %s)."
                     % (resume["samples"], details, resume["bpm"], processeur), 100)
            return [chemin]
        musique, voix, processeur = separer(son, qualite, signaler, arret)

        signaler("Enregistrement des fichiers…", 92)
        crees = []
        if garder in ("musique", "les2"):
            chemin = os.path.join(dossier_sortie, "%s (sans voix).%s" % (titre, format_sortie))
            ecrire_audio(ffmpeg, musique, chemin, format_sortie)
            crees.append(chemin)
        if garder in ("voix", "les2"):
            chemin = os.path.join(dossier_sortie, "%s (voix seule).%s" % (titre, format_sortie))
            ecrire_audio(ffmpeg, voix, chemin, format_sortie)
            crees.append(chemin)
        if video and faire_video and garder in ("musique", "les2"):
            signaler("Création de la vidéo sans voix…", 96)
            son_wav = os.path.join(temporaire, "sans_voix.wav")
            ecrire_audio(ffmpeg, musique, son_wav, "wav")
            chemin = os.path.join(dossier_sortie, "%s (sans voix).mp4" % titre)
            video_sans_voix(ffmpeg, video, son_wav, chemin)
            crees.append(chemin)

    signaler("Terminé (calcul fait sur : %s)." % processeur, 100)
    return crees


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    for f in traiter(sys.argv[1], qualite=sys.argv[2] if len(sys.argv) > 2 else "normale",
                     signaler=lambda t, p=None: print(("%3d %% " % p if p is not None else "      ") + t,
                                                      flush=True)):
        print("Créé :", f)
