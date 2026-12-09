@echo off
start "" /wait "%~dp0bin\parla.exe" --register-webxdc
if errorlevel 1 (
    echo Could not register Parla for Webxdc files.
) else (
    echo Parla is available in Open with for .xdc files.
)
pause
