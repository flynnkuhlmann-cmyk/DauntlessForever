@echo off
rem Starts SlayerBot. Start the game first (launcher: 1.6.2, Mods on, Slayer Bot ticked), then this.
title SlayerBot
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bot\start.ps1"
pause
