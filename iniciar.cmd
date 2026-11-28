@echo off
title Kit de testes victory
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0worker.ps1" %*
pause
