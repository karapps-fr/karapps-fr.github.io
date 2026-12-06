# -*- coding: utf-8 -*-
"""Autorise le bouton Chrome / Edge à démarrer tout seul le service (« native messaging »).

Écrit hote_chrome.json et hote_chrome.bat dans le dossier du logiciel, puis les déclare
à Chrome et à Edge (registre de l'utilisateur, sans droits administrateur).
Appelé par installer.bat ; sans danger si on le relance.
"""
import json
import os
import winreg

DOSSIER = os.path.dirname(os.path.abspath(__file__))
NOM = "fr.karapps.telechargeur"
ID_EXTENSION = "abfhfnjejdmaepjkaeclogkahgnfhnce"  # fixé par la clé « key » du manifest

bat = os.path.join(DOSSIER, "hote_chrome.bat")
with open(bat, "w", encoding="ascii", newline="\r\n") as f:
    f.write('@echo off\n"%~dp0env\\Scripts\\python.exe" "%~dp0hote_chrome.py"\n')

fiche = os.path.join(DOSSIER, "hote_chrome.json")
with open(fiche, "w", encoding="utf-8") as f:
    json.dump({"name": NOM, "description": "Démarre le service du Téléchargeur de vidéos",
               "path": bat, "type": "stdio",
               "allowed_origins": ["chrome-extension://%s/" % ID_EXTENSION]}, f, ensure_ascii=False, indent=2)

for navigateur in (r"Google\Chrome", r"Microsoft\Edge"):
    cle = winreg.CreateKey(winreg.HKEY_CURRENT_USER, r"Software\%s\NativeMessagingHosts\%s" % (navigateur, NOM))
    winreg.SetValueEx(cle, "", 0, winreg.REG_SZ, fiche)
    winreg.CloseKey(cle)
print("Bouton Chrome autorisé à démarrer le service.")
