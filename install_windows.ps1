# J.A.R.V.I.S. 2.0 — One-Click Custom Installer for Windows 10/11
# Usage:  irm https://raw.githubusercontent.com/Cosmicatalyst/Jarvis/main/install_windows.ps1 | iex
$ErrorActionPreference = "Stop"

# Critical for Windows 10 PowerShell 5.1 (defaults to TLS 1.0 which GitHub blocks!)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Clear-Host
Write-Host ""
Write-Host "  ================================================================" -ForegroundColor Cyan
Write-Host "     J.A.R.V.I.S. 2.0  |  Custom Windows 10/11 Installer" -ForegroundColor White
Write-Host "     Glowing Orb HUD + Voxa Dictation + Double-Clap Wake" -ForegroundColor DarkCyan
Write-Host "  ================================================================" -ForegroundColor Cyan
Write-Host ""

$InstallDir = Join-Path $env:LOCALAPPDATA "JARVIS"
$BackupDir  = Join-Path $env:TEMP "jarvis_backup_$(Get-Random)"
$ZipPath    = Join-Path $env:TEMP "jarvis_latest.zip"
$ExtractDir = Join-Path $env:TEMP "jarvis_extract_$(Get-Random)"

function Find-StablePython {
    # Prefer stable Python 3.12 / 3.11 / 3.13 / 3.10 where prebuilt wheels (pygame, numpy, Pillow) work cleanly.
    # Avoids bleeding-edge 3.14/3.15 alpha/preview installs that break venv pip or lack wheels!
    $candidates = @(
        "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe",
        "$env:ProgramFiles\Python312\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python311\python.exe",
        "$env:ProgramFiles\Python311\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python313\python.exe",
        "$env:ProgramFiles\Python313\python.exe",
        "$env:LOCALAPPDATA\Programs\Python\Python310\python.exe",
        "python"
    )
    foreach ($cmd in $candidates) {
        if ($cmd -ne "python" -and -not (Test-Path $cmd)) { continue }
        try {
            $ver = & $cmd --version 2>$null
            if ($LASTEXITCODE -eq 0 -and $ver -match "Python 3\.1[0-3]\.") {
                # Verify venv + ensurepip + tkinter all work on this Python
                & $cmd -c "import venv, ensurepip, tkinter" 2>$null
                if ($LASTEXITCODE -eq 0) {
                    return $cmd
                }
            }
        } catch {}
    }
    return $null
}

# 1. Ensure stable Python 3.10-3.13 is available (auto-installs Python 3.12.8 side-by-side if missing or if only 3.14/3.15 exists!)
Write-Host "[1/5] Checking for compatible Python (3.10 - 3.13)..." -ForegroundColor Cyan
$PythonExe = Find-StablePython
if (-not $PythonExe) {
    Write-Host "      No compatible Python 3.10-3.13 found (3.14/3.15 breaks pygame/pip wheels)." -ForegroundColor Yellow
    Write-Host "      Downloading official Python 3.12.8 installer (safe side-by-side install)..." -ForegroundColor Yellow
    $PySetup = Join-Path $env:TEMP "python-3.12.8-amd64.exe"
    Invoke-WebRequest -Uri "https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe" -OutFile $PySetup -UseBasicParsing -TimeoutSec 120
    Write-Host "      Installing Python 3.12.8 silently (takes ~30 seconds)..." -ForegroundColor Yellow
    Start-Process -FilePath $PySetup -ArgumentList "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0 Include_pip=1 Include_tcltk=1" -Wait
    Remove-Item $PySetup -Force -ErrorAction SilentlyContinue
    $PythonExe = Find-StablePython
    if (-not $PythonExe) {
        $fallbackPy = "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
        if (Test-Path $fallbackPy) { $PythonExe = $fallbackPy }
    }
    if (-not $PythonExe) {
        Write-Host "[ERROR] Could not locate Python 3.12 after install. Please reboot or install Python 3.12 from python.org." -ForegroundColor Red
        Read-Host "Press Enter to exit"
        exit 1
    }
}
Write-Host "      Using: $(& $PythonExe --version) ($PythonExe)" -ForegroundColor Green

# 2. Backup existing user config/memories if reinstalling
$PreserveFiles = @(".env", "jarvis_prefs.json", "jarvis_history.json", "jarvis_memory.json", "jarvis_notes.txt")
if (Test-Path $InstallDir) {
    Write-Host "[2/5] Backing up your existing keys & memories..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    foreach ($f in $PreserveFiles) {
        $src = Join-Path $InstallDir $f
        if (Test-Path $src) { Copy-Item $src (Join-Path $BackupDir $f) -Force }
    }
} else {
    Write-Host "[2/5] Preparing install folder: $InstallDir" -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

# Stop any running Jarvis instance before overwriting files
Get-Process pythonw, python -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "*JARVIS*" } | Stop-Process -Force -ErrorAction SilentlyContinue

# 3. Download latest J.A.R.V.I.S. from GitHub (with automatic retries so slow internet never times out!)
Write-Host "[3/5] Downloading latest J.A.R.V.I.S. from GitHub..." -ForegroundColor Cyan
$RepoZipUrl = "https://github.com/Cosmicatalyst/Jarvis/archive/refs/heads/main.zip"
$Downloaded = $false
for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
        Invoke-WebRequest -Uri $RepoZipUrl -OutFile $ZipPath -UseBasicParsing -TimeoutSec 60
        $Downloaded = $true
        break
    } catch {
        Write-Host "      Attempt $attempt failed, retrying in 2s..." -ForegroundColor Yellow
        Start-Sleep -Seconds 2
    }
}
if (-not $Downloaded) {
    Write-Host "[ERROR] Could not download from GitHub. Check your internet connection." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit 1
}

Expand-Archive -Path $ZipPath -DestinationPath $ExtractDir -Force
$UnpackedRoot = Get-ChildItem -Path $ExtractDir -Directory | Select-Object -First 1
Copy-Item -Path (Join-Path $UnpackedRoot.FullName "*") -Destination $InstallDir -Recurse -Force
Remove-Item $ZipPath, $ExtractDir -Recurse -Force -ErrorAction SilentlyContinue

# Restore backed-up keys & memories
if (Test-Path $BackupDir) {
    foreach ($f in $PreserveFiles) {
        $bak = Join-Path $BackupDir $f
        if (Test-Path $bak) { Copy-Item $bak (Join-Path $InstallDir $f) -Force }
    }
    Remove-Item $BackupDir -Recurse -Force -ErrorAction SilentlyContinue
}

# 4. Create clean isolated venv (rebuilds automatically if old venv is broken or missing pip!)
Write-Host "[4/5] Installing J.A.R.V.I.S. packages (timeout-proof mode)..." -ForegroundColor Cyan
$VenvDir = Join-Path $InstallDir "venv"
$VenvPy  = Join-Path $VenvDir "Scripts\python.exe"

$NeedFreshVenv = $false
if (-not (Test-Path $VenvPy)) {
    $NeedFreshVenv = $true
} else {
    $venvVer = & $VenvPy --version 2>$null
    if ($LASTEXITCODE -ne 0 -or $venvVer -notmatch "Python 3\.1[0-3]\.") {
        $NeedFreshVenv = $true
    } else {
        & $VenvPy -m pip --version 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { $NeedFreshVenv = $true }
    }
}

if ($NeedFreshVenv) {
    if (Test-Path $VenvDir) {
        Write-Host "      Cleaning old/incompatible virtual environment..." -ForegroundColor Yellow
        Remove-Item $VenvDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    & $PythonExe -m venv $VenvDir
}

# Guarantee pip exists inside venv before installing
& $VenvPy -m pip --version 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    & $VenvPy -m ensurepip --upgrade
}

& $VenvPy -m pip install --upgrade pip --default-timeout=120 --retries 5 --quiet
& $VenvPy -m pip install -r (Join-Path $InstallDir "requirements-windows.txt") --prefer-binary --default-timeout=120 --retries 5

# Create a handy 1-click Update-JARVIS.bat inside the install folder
@"
@echo off
title Updating J.A.R.V.I.S....
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; irm https://raw.githubusercontent.com/Cosmicatalyst/Jarvis/main/install_windows.ps1 | iex"
"@ | Set-Content -Path (Join-Path $InstallDir "Update-JARVIS.bat") -Encoding ASCII

# 5. Launch the Custom GUI Setup Wizard!
Write-Host "[5/5] Opening J.A.R.V.I.S. Setup Wizard..." -ForegroundColor Green
Write-Host ""
& $VenvPy (Join-Path $InstallDir "installer_gui.py")
Write-Host "Done! J.A.R.V.I.S. is installed at $InstallDir" -ForegroundColor Green
