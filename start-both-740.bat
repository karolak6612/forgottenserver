@echo off
cd /d "%~dp0"
echo ========================================================
echo Launching The Forgotten Server (7.40) and OTClient...
echo ========================================================
echo.
echo 1. Launching server in a new console window...
start "The Forgotten Server (7.40)" cmd /k "cd /d "%~dp0game_server" && build\RelWithDebInfo\tfs.exe --offline --config=config-legacy-740.lua"

echo 2. Waiting 3 seconds for server to initialize...
ping -n 4 127.0.0.1 >nul

echo 3. Launching OTClient...
cd /d "%~dp0game_client"
start "" otclient.exe --asset-version=740

echo.
echo ========================================================
echo Both launched! Check your taskbar / desktop.
echo ========================================================
ping -n 3 127.0.0.1 >nul
