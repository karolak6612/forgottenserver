@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat"
if errorlevel 1 exit /b %errorlevel%
cd /d "%~dp0..\game_server"
cmake --build --preset offline --config RelWithDebInfo
exit /b %errorlevel%
