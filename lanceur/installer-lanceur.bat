@echo off
chcp 65001 >nul
rem Prepare le lanceur Karapps : Python 3.12 + environnement avec "cryptography" (pour le coffre).
echo === Karapps : preparation du lanceur ===
set "PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if not exist "%PY%" for /f "delims=" %%i in ('py -3.12 -c "import sys;print(sys.executable)" 2^>nul') do set "PY=%%i"
if not exist "%PY%" (
  echo Installation de Python 3.12...
  winget install --id Python.Python.3.12 -e --scope user --silent --accept-package-agreements --accept-source-agreements
  set "PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
)
if not exist "%~dp0env\Scripts\python.exe" "%PY%" -m venv "%~dp0env"
"%~dp0env\Scripts\python.exe" -m pip install -q -U pip cryptography
echo Lanceur pret.
if /i not "%~1"=="auto" pause
