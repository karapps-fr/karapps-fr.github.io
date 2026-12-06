# -*- coding: utf-8 -*-
"""Petit programme lancé par Chrome (« native messaging ») quand le bouton ne trouve pas le service.

Il démarre service.pyw en dehors de Chrome, attend qu'il réponde, puis renvoie {"ok": true}.
Enregistré dans Chrome et Edge par enregistrer_chrome.py (appelé par installer.bat).
"""
import json
import os
import socket
import struct
import subprocess
import sys
import time

DOSSIER = os.path.dirname(os.path.abspath(__file__))
PORT = 47800


def lire_message():
    taille = sys.stdin.buffer.read(4)
    if len(taille) < 4:
        return None
    return json.loads(sys.stdin.buffer.read(struct.unpack("<I", taille)[0]) or b"{}")


def envoyer(donnees):
    brut = json.dumps(donnees).encode("utf-8")
    sys.stdout.buffer.write(struct.pack("<I", len(brut)) + brut)
    sys.stdout.buffer.flush()


def service_repond():
    try:
        with socket.create_connection(("127.0.0.1", PORT), timeout=0.5):
            return True
    except OSError:
        return False


def lancer_service():
    pythonw = os.path.join(DOSSIER, "env", "Scripts", "pythonw.exe")
    commande = [pythonw, os.path.join(DOSSIER, "service.pyw")]
    # Chrome range ce programme dans un « job » qui tue ses enfants à la fermeture :
    # le service doit en sortir, sinon il s'arrêterait aussitôt.
    drapeaux = 0x00000008 | 0x00000200 | 0x01000000  # DETACHED, NEW_PROCESS_GROUP, BREAKAWAY_FROM_JOB
    try:
        subprocess.Popen(commande, cwd=DOSSIER, creationflags=drapeaux, close_fds=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return
    except OSError:
        pass
    # Sortie du job refusée : on fait créer le processus par Windows (WMI), hors de Chrome.
    ligne = subprocess.list2cmdline(commande).replace("'", "''")
    subprocess.run(["powershell", "-NoProfile", "-Command",
                    "Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments "
                    "@{CommandLine='%s'; CurrentDirectory='%s'}" % (ligne, DOSSIER.replace("'", "''"))],
                   creationflags=0x08000000, stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    lire_message()
    if not service_repond():
        lancer_service()
        for _ in range(40):
            if service_repond():
                break
            time.sleep(0.25)
    envoyer({"ok": service_repond()})


if __name__ == "__main__":
    main()
