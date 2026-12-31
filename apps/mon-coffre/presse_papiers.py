"""Copie un secret sans qu'il entre dans l'historique Windows (Win+V) ni le presse-papiers cloud."""
import ctypes
from ctypes import wintypes

CF_UNICODETEXT = 13
GMEM_MOVEABLE = 0x0002

user32 = ctypes.WinDLL("user32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
kernel32.GlobalAlloc.argtypes = [wintypes.UINT, ctypes.c_size_t]
kernel32.GlobalAlloc.restype = wintypes.HGLOBAL
kernel32.GlobalLock.argtypes = [wintypes.HGLOBAL]
kernel32.GlobalLock.restype = ctypes.c_void_p
kernel32.GlobalUnlock.argtypes = [wintypes.HGLOBAL]
user32.OpenClipboard.argtypes = [wintypes.HWND]
user32.SetClipboardData.argtypes = [wintypes.UINT, wintypes.HANDLE]
user32.SetClipboardData.restype = wintypes.HANDLE
user32.RegisterClipboardFormatW.argtypes = [wintypes.LPCWSTR]
user32.GetClipboardSequenceNumber.restype = wintypes.DWORD


def _poser(format_, octets):
    bloc = kernel32.GlobalAlloc(GMEM_MOVEABLE, len(octets))
    adresse = kernel32.GlobalLock(bloc)
    ctypes.memmove(adresse, octets, len(octets))
    kernel32.GlobalUnlock(bloc)
    if not user32.SetClipboardData(format_, bloc):
        raise ctypes.WinError(ctypes.get_last_error())


def copier(fenetre, texte):
    """Renvoie un numéro à redonner à effacer()."""
    if not user32.OpenClipboard(fenetre.winfo_id()):
        raise OSError("Presse-papiers occupé, réessaie.")
    try:
        user32.EmptyClipboard()
        zero = (0).to_bytes(4, "little")
        for nom in ("ExcludeClipboardContentFromMonitorProcessing",
                    "CanIncludeInClipboardHistory", "CanUploadToCloudClipboard"):
            _poser(user32.RegisterClipboardFormatW(nom), zero)
        _poser(CF_UNICODETEXT, (texte + "\0").encode("utf-16-le"))
    finally:
        user32.CloseClipboard()
    return user32.GetClipboardSequenceNumber()


def effacer(fenetre, numero):
    """Vide le presse-papiers seulement s'il contient encore ce qu'on y a mis."""
    if user32.GetClipboardSequenceNumber() != numero:
        return
    if user32.OpenClipboard(fenetre.winfo_id()):
        user32.EmptyClipboard()
        user32.CloseClipboard()
