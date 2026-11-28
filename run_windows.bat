@echo off
cd /d "%~dp0"

if not exist ".venv" (
    echo Creating Python virtual environment...
    py -3 -m venv .venv 2>nul || python -m venv .venv
)

.venv\Scripts\python.exe -c "import bleak, bless" >nul 2>&1
if errorlevel 1 (
    echo Installing Bluetooth LE dependencies (bleak, bless)...
    .venv\Scripts\pip.exe install --upgrade pip
    .venv\Scripts\pip.exe install -r requirements.txt
)

.venv\Scripts\python.exe ble_app.py %*
