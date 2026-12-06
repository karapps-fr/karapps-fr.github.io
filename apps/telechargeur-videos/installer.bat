@echo off
chcp 65001 >nul
echo === Installation du Telechargeur de videos ===
echo.
echo 1/4 - Installation de Python, ffmpeg et Deno (via winget)...
winget install --id Python.Python.3.12 -e --scope user --silent --accept-package-agreements --accept-source-agreements
winget install --id Gyan.FFmpeg -e --silent --accept-package-agreements --accept-source-agreements
winget install --id DenoLand.Deno -e --silent --accept-package-agreements --accept-source-agreements
echo.
echo 2/4 - Creation de l'environnement Python...
set "PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if not exist "%PY%" for /f "delims=" %%i in ('py -3.12 -c "import sys;print(sys.executable)" 2^>nul') do set "PY=%%i"
if not exist "%~dp0env\Scripts\python.exe" "%PY%" -m venv "%~dp0env"
echo.
echo 3/4 - Installation de yt-dlp...
"%~dp0env\Scripts\python.exe" -m pip install -q -U pip "yt-dlp[default,curl-cffi]"
echo.
echo 4/4 - Creation du raccourci sur le Bureau...
rem Avec "auto" (installeur Karapps), c'est l'installeur qui cree les raccourcis.
if /i not "%~1"=="auto" powershell -NoProfile -Command "$b=[Environment]::GetFolderPath('Desktop'); $s=(New-Object -ComObject WScript.Shell).CreateShortcut(\"$b\Téléchargeur de vidéos.lnk\"); $s.TargetPath='%~dp0env\Scripts\pythonw.exe'; $s.Arguments='\"%~dp0telechargeur.pyw\"'; $s.WorkingDirectory='%~dp0'; $s.IconLocation=\"$env:SystemRoot\System32\shell32.dll,116\"; $s.Save()"
echo.
echo Lancement du service du bouton Chrome...
"%~dp0env\Scripts\python.exe" "%~dp0enregistrer_chrome.py"
start "" "%~dp0env\Scripts\pythonw.exe" "%~dp0service.pyw"
rem Petit guide pour ajouter le bouton dans Chrome (ne s'affiche pas s'il y est deja).
start "" "%~dp0env\Scripts\pythonw.exe" "%~dp0guide_chrome.pyw" --auto
echo.
echo Installation terminee.
echo  - Logiciel : raccourci "Telechargeur de videos" sur le Bureau.
echo  - Bouton Chrome : un petit guide s'ouvre (pour le revoir : guide-bouton-chrome.bat).
echo  - Pour lancer le service du bouton avec Windows : demarrage-automatique.bat
if /i not "%~1"=="auto" pause
