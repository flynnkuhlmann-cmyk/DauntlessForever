@echo off
title Heroic Escalation mod for Dauntless 1.14.7
rem Opens the settings page. Uses the launcher's own Node.js (its path is in the 1.14.7 config.json).
rem If 1.14.7 is not found by itself, drag its server files folder onto this file.
set "NODE="
set "DF_PKG=%~1"
for /f "usebackq delims=" %%n in (`powershell -NoProfile -Command "foreach ($f in { $env:DF_PKG }, { Join-Path $env:LOCALAPPDATA 'DauntlessOffline\versions\1.14.7' }, { Join-Path $env:LOCALAPPDATA 'DauntlessForever\versions\1.14.7' }) { try { $n = (Get-Content -LiteralPath (Join-Path (& $f) 'config.json') -Raw -ErrorAction Stop | ConvertFrom-Json).Node; if ($n -and (Test-Path -LiteralPath $n)) { $n; break } } catch { } }"`) do set "NODE=%%n"
if not defined NODE set "NODE=node"
if "%~1"=="" ("%NODE%" "%~dp0picker.cjs") else ("%NODE%" "%~dp0picker.cjs" "%~1")
echo.
pause
