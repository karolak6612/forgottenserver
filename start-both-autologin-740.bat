@echo off
cd /d "%~dp0"
echo ========================================================
echo Launching Server and Auto-logging in with OTClient...
echo ========================================================
echo.
echo 1. Launching server in a new console window...
start "The Forgotten Server (7.40)" cmd /k "cd /d ""%~dp0game_server"" && build\RelWithDebInfo\tfs.exe --offline --config=config-legacy-740.lua"

echo 2. Waiting 3 seconds for server to initialize...
ping -n 4 127.0.0.1 >nul

echo 3. Launching OTClient with --autologin...
cd /d "%~dp0game_client"
start "" otclient.exe --autologin --asset-version=740

echo.
echo ========================================================
echo Done! In-game character should load automatically.
echo ========================================================
ping -n 3 127.0.0.1 >nul
