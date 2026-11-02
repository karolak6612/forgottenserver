@echo off
title The Forgotten Server (7.40 Legacy Profile)
cd /d "%~dp0game_server"
echo Starting The Forgotten Server (7.40 profile, SQLite offline mode)...
build\RelWithDebInfo\tfs.exe --offline --config=config-legacy-740.lua
if errorlevel 1 (
    echo.
    echo Server exited with error code %errorlevel%.
    pause
)
