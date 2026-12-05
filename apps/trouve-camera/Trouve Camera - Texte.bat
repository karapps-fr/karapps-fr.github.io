@echo off
title Trouve Camera
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
  if not errorlevel 1 exit /b
  echo   Droits administrateur refuses : la recherche continue quand meme.
)
cls
echo.
echo   TROUVE CAMERA
echo   -------------
echo   1 = Recherche rapide (environ 20 secondes)
echo   2 = Recherche + ecoute 3 minutes (debrancher puis rebrancher la camera)
echo.
choice /c 12 /n /m "  Ton choix (1 ou 2) : "
set MODE=
if errorlevel 2 set MODE=-Ecoute
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0TrouveCamera.ps1" %MODE%
echo.
pause
