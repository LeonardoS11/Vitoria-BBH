@echo off
title Kit de testes victory (uma tarefa)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0worker.ps1" -UmaTarefa -Agora %*
pause
