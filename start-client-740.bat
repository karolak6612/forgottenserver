@echo off
title OTClient (7.40 Assets)
cd /d "%~dp0game_client"
echo Starting OTClient with 7.40 assets...
start "" bin\otclient.exe --asset-version=740
