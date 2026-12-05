@echo off
echo Mise a jour de yt-dlp (pour les liens) et de Demucs...
"%~dp0env\Scripts\python.exe" -m pip install -U "yt-dlp[default,curl-cffi]" demucs
pause
