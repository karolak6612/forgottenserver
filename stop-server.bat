@echo off
echo Stopping TFS and OTClient...
taskkill /F /IM tfs.exe 2>nul
taskkill /F /IM otclient.exe 2>nul
echo All server and client processes stopped.
ping -n 2 127.0.0.1 >nul
