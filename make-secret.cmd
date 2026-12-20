@echo off
if not exist "%~dp0secrets" mkdir "%~dp0secrets"
powershell -NoProfile -Command "$b = New-Object byte[] 48; [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b) | Set-Content -NoNewline -Path '%~dp0secrets\jwt-key.txt'"
echo Created secrets\jwt-key.txt (it is ignored by Git, never commit it).
