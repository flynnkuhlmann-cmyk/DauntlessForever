# SPDX-License-Identifier: AGPL-3.0-only
# Finds Node.js (the one Dauntless Forever already uses) and starts the bot.
$node = $null
$root = Join-Path $env:LOCALAPPDATA 'DauntlessForever\versions\1.6.2'
try { $node = (Get-Content -LiteralPath (Join-Path $root 'config.json') -Raw -ErrorAction Stop | ConvertFrom-Json).Node } catch {}
if (-not $node -or -not (Test-Path -LiteralPath $node)) {
    $c = Get-Command node.exe -ErrorAction SilentlyContinue
    if ($c) { $node = $c.Source } else { $node = $null }
}
if (-not $node) { Write-Host 'Node.js was not found. Press Play on 1.6.2 once in the launcher, or install it from nodejs.org.' -ForegroundColor Yellow; exit 1 }
& $node (Join-Path $PSScriptRoot 'bot.js')
