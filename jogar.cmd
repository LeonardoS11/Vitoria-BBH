@echo off
title Jogar - victory (teste)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0worker.ps1" -Jogar %*
pause
