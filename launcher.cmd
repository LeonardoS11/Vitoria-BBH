@echo off
rem Abre o launcher do GTA VI (victory) sem deixar janela de console aberta.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0launcher.ps1"
