@echo off
rem Usage: run-ws-listener.cmd 4289-R1
set RES=%1
if "%RES%"=="" set RES=4289-R1
for /f "delims=" %%t in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\make-token.ps1" -User alice -Role user') do set WS_TOKEN=%%t
cd /d %~dp0tools\ws-client
dotnet run -- listen %RES%
