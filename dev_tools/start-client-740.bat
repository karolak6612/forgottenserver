@echo off
title OTClient (7.40 assets)
cd /d "%~dp0..\bin"
if not exist otclient.exe (
    echo The portable tree is not built yet. Run dev_tools\deploy.ps1 first.
    pause
    exit /b 1
)
echo Starting OTClient with 7.40 assets...
start "" otclient.exe --asset-version=740
