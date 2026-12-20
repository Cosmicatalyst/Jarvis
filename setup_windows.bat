@echo off
title J.A.R.V.I.S. 2.0 Windows Setup
color 0B
echo ========================================================
echo   Setting up J.A.R.V.I.S. 2.0 for Windows 10/11...
echo ========================================================

python --version >nul 2>&1
if %errorlevel% neq 0 (
    echo [ERROR] Python is not installed or not in PATH!
    echo Tip: Double-click Install-JARVIS-Windows.bat instead — it installs Python automatically!
    pause
    exit /b 1
)

if not exist venv (
    echo [1/3] Creating Python virtual environment...
    python -m venv venv
)

echo [2/3] Installing Python packages (timeout-proof mode)...
call venv\Scripts\pip.exe install --upgrade pip --default-timeout=120 --retries 5
call venv\Scripts\pip.exe install -r requirements-windows.txt --default-timeout=120 --retries 5

echo [3/3] Opening J.A.R.V.I.S. Setup Wizard...
venv\Scripts\python.exe installer_gui.py
