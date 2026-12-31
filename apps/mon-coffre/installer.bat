@echo off
rem Avec "auto" (installeur Karapps), aucune pause a la fin.
cd /d "%~dp0"
set "PY=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if not exist "%PY%" winget install --id Python.Python.3.12 -e --scope user --silent --accept-package-agreements --accept-source-agreements
if not exist "%PY%" for /f "delims=" %%i in ('py -3 -c "import sys;print(sys.executable)" 2^>nul') do set "PY=%%i"
if not exist "%PY%" goto erreur
"%PY%" -m venv env || goto erreur
env\Scripts\python.exe -m pip install -r requirements.txt || goto erreur
echo Installation terminee.
exit /b 0
:erreur
echo L'installation a echoue.
if /i not "%~1"=="auto" pause
exit /b 1
