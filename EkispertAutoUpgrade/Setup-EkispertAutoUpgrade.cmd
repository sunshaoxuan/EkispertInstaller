@echo off
setlocal
if /I "%~1"=="-LinuxOnly" goto linuxonly
if not "%~1"=="" goto full
pwsh.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0windows\setup\Select-SetupMode.ps1"
goto finish
:full
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\setup\Install-EkispertAutoUpgrade.ps1" -SettingFile "%~dp0EkispertAutoUpgrade.config.json" %*
goto finish
:linuxonly
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\linux-only\Install-LinuxOnly.ps1" -SettingFile "%~dp0EkispertAutoUpgrade.config.json" %*
:finish
set "EXITCODE=%ERRORLEVEL%"
endlocal & exit /b %EXITCODE%
