"""Moteur commun : téléchargement (yt-dlp), création du MP3, détection des vidéos d'une page.
Utilisé par le logiciel (telechargeur.pyw) et par le service de l'extension Chrome (service.pyw)."""
import glob
import os
import shutil
import subprocess

import yt_dlp

DOSSIER_APPLI = os.path.dirname(os.path.abspath(__file__))
DOSSIER_DEFAUT = os.path.join(DOSSIER_APPLI, "Téléchargements")
SANS_FENETRE = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def trouver_ffmpeg():
    """Dossier de ffmpeg : PATH, sinon dossier d'installation winget."""
    chemin = shutil.which("ffmpeg")
    if chemin:
        return os.path.dirname(chemin)
    base = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Microsoft", "WinGet", "Packages")
    trouves = glob.glob(os.path.join(base, "Gyan.FFmpeg*", "*", "bin", "ffmpeg.exe"))
    return os.path.dirname(trouves[0]) if trouves else None


def trouver_deno():
    """Moteur JavaScript Deno (nécessaire à YouTube)."""
    chemin = shutil.which("deno")
    if chemin:
        return chemin
    base = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Microsoft", "WinGet", "Packages")
    trouves = glob.glob(os.path.join(base, "DenoLand.Deno*", "deno.exe"))
    return trouves[0] if trouves else None


class JournalMuet:
    def debug(self, msg): pass
    def info(self, msg): pass
    def warning(self, msg): pass
    def error(self, msg): pass


def options_communes(cookiefile=None, navigateur=None, journal=None):
    options = {
        "noplaylist": True,
        "windowsfilenames": True,
        "socket_timeout": 20,
        "logger": journal or JournalMuet(),
    }
    ffmpeg = trouver_ffmpeg()
    if ffmpeg:
        options["ffmpeg_location"] = ffmpeg
    deno = trouver_deno()
    if deno:
        options["js_runtimes"] = {"deno": {"path": deno}}
    if cookiefile:
        options["cookiefile"] = cookiefile
    elif navigateur:
        # Lit les cookies du navigateur, uniquement sur ce PC.
        options["cookiesfrombrowser"] = (navigateur.lower(),)
    return options


def creer_mp3(video):
    """Fabrique le MP3 à partir d'une vidéo (la vidéo est conservée). Renvoie le chemin du MP3."""
    dossier_ffmpeg = trouver_ffmpeg()
    ffmpeg = os.path.join(dossier_ffmpeg, "ffmpeg.exe") if dossier_ffmpeg else "ffmpeg"
    mp3 = os.path.splitext(video)[0] + ".mp3"
    resultat = subprocess.run(
        [ffmpeg, "-y", "-loglevel", "error", "-i", video, "-vn", "-c:a", "libmp3lame", "-b:a", "320k", mp3],
        capture_output=True, text=True, creationflags=SANS_FENETRE,
    )
    if resultat.returncode != 0:
        raise RuntimeError("création du MP3 impossible : " + resultat.stderr.strip())
    return mp3


def telecharger(lien, choix="les2", dossier=DOSSIER_DEFAUT, cookiefile=None, navigateur=None,
                progression=None, journal=None, nom=None, referer=None):
    """choix : « les2 » (MP4 + MP3), « mp4 » ou « mp3 ». Renvoie (infos, liste des fichiers créés).
    nom : nom de fichier imposé (pour un flux brut, dont le titre serait « master » ou « index »).
    referer : page d'origine, que certains serveurs vidéo exigent."""
    os.makedirs(dossier, exist_ok=True)
    options = options_communes(cookiefile, navigateur, journal)
    if nom:
        nom = yt_dlp.utils.sanitize_filename(nom, restricted=False)[:150].replace("%", "%%")
        options["outtmpl"] = os.path.join(dossier, nom + ".%(ext)s")
    else:
        options["outtmpl"] = os.path.join(dossier, "%(title).150B.%(ext)s")
    if referer:
        options["http_headers"] = {"Referer": referer}
    if progression:
        options["progress_hooks"] = [progression]
    if choix == "mp3":
        options["format"] = "bestaudio/best"
        options["postprocessors"] = [
            {"key": "FFmpegExtractAudio", "preferredcodec": "mp3", "preferredquality": "320"}]
    else:
        options["format"] = "bestvideo[ext=mp4]+bestaudio[ext=m4a]/bestvideo+bestaudio/best"
        options["merge_output_format"] = "mp4"
        # Si la vidéo n'est pas déjà en MP4, on la convertit.
        options["postprocessors"] = [{"key": "FFmpegVideoConvertor", "preferedformat": "mp4"}]
    with yt_dlp.YoutubeDL(options) as ydl:
        infos = ydl.extract_info(lien, download=True)
    fichiers = [d.get("filepath") for d in infos.get("requested_downloads", []) if d.get("filepath")]
    fichiers = [f for f in fichiers if os.path.exists(f)]
    if choix == "les2" and fichiers:
        if progression:
            progression({"status": "mp3"})
        fichiers.append(creer_mp3(fichiers[0]))
    return infos, fichiers


def analyser(lien, cookiefile=None):
    """Regarde si un lien contient une vidéo téléchargeable, sans rien télécharger.
    Renvoie un dictionnaire (titre, miniature, durée, site, lien) ou None."""
    options = options_communes(cookiefile)
    options["skip_download"] = True
    try:
        with yt_dlp.YoutubeDL(options) as ydl:
            infos = ydl.extract_info(lien, download=False, process=False)
    except Exception:  # noqa: BLE001 — lien sans vidéo, site non géré…
        return None
    if not infos or infos.get("_type") == "playlist":
        return None
    if infos.get("_type") in ("url", "url_transparent"):
        lien_video = infos.get("url") or lien
    else:
        lien_video = infos.get("webpage_url") or lien
    miniature = infos.get("thumbnail")
    if not miniature and infos.get("thumbnails"):
        miniature = infos["thumbnails"][-1].get("url")
    return {
        "lien": lien_video,
        "titre": infos.get("title") or lien_video,
        "miniature": miniature,
        "duree": infos.get("duration"),
        "site": infos.get("extractor_key") or infos.get("ie_key") or "",
    }


def message_erreur(erreur):
    """Traduit les erreurs courantes en conseil simple."""
    texte = str(erreur).lower()
    if "logged-in" in texte or "cookies" in texte or "login" in texte or "sign in" in texte:
        return "Ce site demande d'être connecté : connecte-toi sur le site, puis relance."
    if "unsupported url" in texte:
        return "Ce site n'est pas pris en charge, ou le lien n'est pas celui d'une vidéo."
    if "no video formats" in texte or "redirection detected" in texte:
        return ("Le site ne donne pas la vidéo directement : lance la lecture de la vidéo quelques secondes, "
                "rouvre le bouton et choisis la ligne « Flux du lecteur ».")
    if "drm" in texte:
        return "Cette vidéo est protégée contre la copie : impossible de la télécharger."
    if "geo" in texte and "restrict" in texte or "not available in your country" in texte:
        return "Cette vidéo n'est pas disponible dans ton pays."
    return None
