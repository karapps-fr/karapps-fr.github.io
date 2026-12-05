@echo off
echo Mise a jour du moteur de telechargement...
"%~dp0env\Scripts\python.exe" -m pip install -U "yt-dlp[default,curl-cffi]"
pause
