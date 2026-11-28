@echo off
title Jogar online - victory (teste)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0worker.ps1" -Jogar -Online %*
pause
