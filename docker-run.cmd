@echo off
rem Stop the local Service A and B first (ports 5001 and 5002 must be free).
cd /d %~dp0
if not exist secrets\jwt-key.txt call make-secret.cmd
set /p JWTKEY=<secrets\jwt-key.txt
docker network create scm-4289-net 2>nul
docker rm -f credits-service rental-service 2>nul
docker run -d --name credits-service --network scm-4289-net -p 5002:5002 scm-4289/credits-service:1.0.0
docker run -d --name rental-service --network scm-4289-net -p 5001:5001 -e Services__B__Url=http://credits-service:5002 -e "Jwt__Key=%JWTKEY%" scm-4289/rental-service:1.0.0
echo Waiting for the containers to start...
timeout /t 8 /nobreak >nul
docker ps
