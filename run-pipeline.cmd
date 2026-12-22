@echo off
cd /d %~dp0
powershell -NoProfile -ExecutionPolicy Bypass -File ci\pipeline.ps1
