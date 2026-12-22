@echo off
rem Runs the automatic test suites and saves labelled logs in evidence\logs.
rem Service A and Service B must be running. For the gRPC failure test see tests\grpc-failure.ps1.
set ROOT=%~dp0
if not exist "%ROOT%evidence\logs" mkdir "%ROOT%evidence\logs"

echo ===== REST CRUD, business rule, capacity =====
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%tests\smoke.ps1" > "%ROOT%evidence\logs\01-rest-smoke.log" 2>&1
type "%ROOT%evidence\logs\01-rest-smoke.log"

echo ===== JWT and roles =====
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%tests\security.ps1" > "%ROOT%evidence\logs\02-security.log" 2>&1
type "%ROOT%evidence\logs\02-security.log"

echo ===== SOAP =====
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%tests\soap.ps1" > "%ROOT%evidence\logs\03-soap.log" 2>&1
type "%ROOT%evidence\logs\03-soap.log"

echo ===== WebSocket =====
call "%ROOT%run-ws-selftest.cmd" > "%ROOT%evidence\logs\04-websocket.log" 2>&1
type "%ROOT%evidence\logs\04-websocket.log"

echo.
findstr /C:"CHECK(S) FAILED" "%ROOT%evidence\logs\*.log" >nul && (echo SOME TESTS FAILED) || (echo ALL TEST SUITES PASSED)
echo Logs are saved in evidence\logs
