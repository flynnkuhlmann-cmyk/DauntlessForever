@echo off
rem Press F11 in the game to say the message below in chat. Change the text between the quotes.
title Say thanks
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0say-thanks.ps1" -Message "Thank you. You have a big heart"
pause
