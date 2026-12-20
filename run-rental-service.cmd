@echo off
if not exist "%~dp0secrets\jwt-key.txt" call "%~dp0make-secret.cmd"
set /p Jwt__Key=<"%~dp0secrets\jwt-key.txt"
cd /d %~dp0rental-service
dotnet run
