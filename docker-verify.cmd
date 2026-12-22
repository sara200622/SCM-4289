@echo off
rem Checks the interservice communication between the two containers and saves a log.
cd /d %~dp0
if not exist evidence\logs mkdir evidence\logs
set LOG=evidence\logs\05-docker-containers.log
echo ===== docker ps ===== > %LOG%
docker ps >> %LOG% 2>&1
echo ===== REST/gRPC test against the containers ===== >> %LOG%
powershell -NoProfile -ExecutionPolicy Bypass -File tests\smoke.ps1 >> %LOG% 2>&1
echo ===== container logs ===== >> %LOG%
docker logs --tail 15 credits-service >> %LOG% 2>&1
docker logs --tail 15 rental-service >> %LOG% 2>&1
type %LOG%
