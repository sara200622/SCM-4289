@echo off
cd /d %~dp0
docker build -f credits-service/Dockerfile -t scm-4289/credits-service:1.0.0 . || goto :fail
docker build -f rental-service/Dockerfile -t scm-4289/rental-service:1.0.0 . || goto :fail
docker images scm-4289/*
exit /b 0
:fail
echo BUILD FAILED
exit /b 1
