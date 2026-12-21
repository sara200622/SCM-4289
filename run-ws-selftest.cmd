@echo off
for /f "delims=" %%t in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\make-token.ps1" -User admin1 -Role admin') do set WS_TOKEN=%%t
cd /d %~dp0tools\ws-client
dotnet run -- selftest
