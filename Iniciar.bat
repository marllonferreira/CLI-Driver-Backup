@echo off
title Iniciando CLI Driver Backup...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Unblock-File -Path '%~dp0driver-backup.ps1' -ErrorAction SilentlyContinue"
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0driver-backup.ps1"
