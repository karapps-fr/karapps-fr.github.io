@echo off
chcp 65001 >nul
echo === Installation de Enleve voix ===
echo.
echo 1/5 - Installation de Python et ffmpeg (via winget)...
winget install --id Python.Python.3.12 -e --scope user --silent --accept-package-agreements --accept-source-agreements
winget install --id Gyan.FFmpeg -e --silent --accept-package-agreements --accept-source-agreements
echo.
echo 2/5 - Creation de l'environnement Python...
set "PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if not exist "%PY%" for /f "delims=" %%i in ('py -3.12 -c "import sys;print(sys.executable)" 2^>nul') do set "PY=%%i"
if not exist "%~dp0env\Scripts\python.exe" "%PY%" -m venv "%~dp0env"
"%~dp0env\Scripts\python.exe" -m pip install -q -U pip
echo.
echo 3/5 - Installation de PyTorch (environ 3 Go, compter 5 a 15 minutes)...
set PIP_NO_CACHE_DIR=1
where nvidia-smi >nul 2>&1
if errorlevel 1 (
  echo     Pas de carte graphique NVIDIA : version pour le processeur.
  "%~dp0env\Scripts\python.exe" -m pip install torch==2.7.1 torchaudio==2.7.1 --index-url https://download.pytorch.org/whl/cpu
) else (
  echo     Carte graphique NVIDIA trouvee : version CUDA.
  "%~dp0env\Scripts\python.exe" -m pip install torch==2.7.1 torchaudio==2.7.1 --index-url https://download.pytorch.org/whl/cu126
)
echo.
echo 4/5 - Installation de Demucs et yt-dlp...
"%~dp0env\Scripts\python.exe" -m pip install -U demucs soundfile "yt-dlp[default,curl-cffi]"
echo.
echo 5/5 - Creation du raccourci sur le Bureau...
rem Avec "auto" (installeur Karapps), c'est l'installeur qui cree les raccourcis.
if /i not "%~1"=="auto" powershell -NoProfile -Command "$b=[Environment]::GetFolderPath('Desktop'); $s=(New-Object -ComObject WScript.Shell).CreateShortcut($b + '\Enl' + [char]0xE8 + 've voix.lnk'); $s.TargetPath='%~dp0env\Scripts\pythonw.exe'; $s.Arguments='\"%~dp0enleve_voix.pyw\"'; $s.WorkingDirectory='%~dp0'; $s.IconLocation=$env:SystemRoot + '\System32\shell32.dll,168'; $s.Save()"
echo.
echo Installation terminee : raccourci "Enleve voix" sur le Bureau.
echo Le modele Demucs (environ 80 Mo) se telecharge au premier usage.
if /i not "%~1"=="auto" pause
