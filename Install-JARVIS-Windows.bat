@echo off
title J.A.R.V.I.S. 2.0 — One-Click Windows 10/11 Installer
color 0B
echo.
echo  ================================================================
echo     J.A.R.V.I.S. 2.0  -  Custom Windows 10/11 Downloader
echo  ================================================================
echo.
echo  Launching automated installer... (No Git or manual setup needed!)
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; irm 'https://raw.githubusercontent.com/Cosmicatalyst/Jarvis/main/install_windows.ps1' | iex"
if %errorlevel% neq 0 (
    echo.
    echo  [!] Something interrupted the installer. Check your internet and try again!
    pause
)
