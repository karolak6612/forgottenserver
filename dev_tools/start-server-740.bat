@echo off
title The Forgotten Server (portable tree)
cd /d "%~dp0..\game\tfs_server"
if not exist tfs.exe (
    echo The portable tree is not built yet. Run dev_tools\deploy.ps1 first.
    pause
    exit /b 1
)
echo Starting The Forgotten Server from the portable tree...
tfs.exe --offline
if errorlevel 1 (
    echo.
    echo Server exited with error code %errorlevel%.
    pause
)
