@echo off
echo ========================================================
echo Launching the portable server and auto-logging in...
echo ========================================================
echo.
if not exist "%~dp0..\game\otclient.exe" (
    echo The portable tree is not built yet. Run dev_tools\deploy.ps1 first.
    pause
    exit /b 1
)

echo 1. Launching the server in a new console window...
start "The Forgotten Server" cmd /k "cd /d "%~dp0..\game\tfs_server" && tfs.exe --offline"

echo 2. Waiting 3 seconds for the server to initialise...
ping -n 4 127.0.0.1 >nul

echo 3. Launching OTClient with --autologin...
cd /d "%~dp0..\bin"
start "" otclient.exe --autologin --asset-version=740

echo.
echo ========================================================
echo Done. The character should load automatically.
echo ========================================================
ping -n 3 127.0.0.1 >nul
