@echo off
title Kit de testes victory (lote)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0rodar-lote.ps1" %*
pause
