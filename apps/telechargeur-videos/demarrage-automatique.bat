@echo off
chcp 65001 >nul
echo Lancement automatique du service du bouton Chrome au demarrage de Windows.
echo.
echo  1 = Activer
echo  2 = Desactiver
choice /c 12 /n /m "Ton choix (1 ou 2) : "
if errorlevel 2 goto desactiver
powershell -NoProfile -Command "$d=[Environment]::GetFolderPath('Startup'); $s=(New-Object -ComObject WScript.Shell).CreateShortcut(\"$d\Service Téléchargeur de vidéos.lnk\"); $s.TargetPath='%~dp0env\Scripts\pythonw.exe'; $s.Arguments='\"%~dp0service.pyw\"'; $s.WorkingDirectory='%~dp0'; $s.Save()"
start "" "%~dp0env\Scripts\pythonw.exe" "%~dp0service.pyw"
echo Active : le service demarrera avec Windows (et il est lance maintenant).
goto fin
:desactiver
powershell -NoProfile -Command "Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Startup')) 'Service Téléchargeur de vidéos.lnk') -ErrorAction SilentlyContinue"
echo Desactive : il faudra lancer demarrer-service.bat avant d'utiliser le bouton Chrome.
:fin
pause
