// SPDX-License-Identifier: AGPL-3.0-only
// SlayerBot: reads what the mod sees, asks the brain what to do, sends it to input.ps1. Started by start-bot.bat.
//   node bot.js [folder with slayerbot.json]
'use strict';
const fs = require('fs'), path = require('path'), { spawn } = require('child_process');
const { Brain } = require('./brain');
const { resolveKeys } = require('./keys');
const L = process.env.LOCALAPPDATA || '.';
const dir = process.argv[2] || process.env.DF_METER_DIR
  || [path.join(L, 'DauntlessForever', 'versions', '1.6.2', 'data', 'meter')].find((d) => fs.existsSync(d))
  || path.join(L, 'DauntlessOffline');
const stateFile = path.join(dir, 'slayerbot.json'), keyFile = path.join(dir, 'slayerbot-keys.json');
const STALE_MS = 700;
const read = (f) => { try { return JSON.parse(fs.readFileSync(f, 'utf8').replace(/^\uFEFF/, '')); } catch { return null; } };   // half-written: try again next time
const say = (t) => console.log(t);

let config;
try { config = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'bot-config.json'), 'utf8').replace(/^\uFEFF/, '')); }
catch (e) { say('Could not read bot-config.json: ' + e.message); process.exit(1); }

say(`SlayerBot. Watching ${dir}`);
const input = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'input.ps1')], { stdio: ['pipe', 'pipe', 'inherit'] });
input.on('error', (e) => { say('Could not start input.ps1: ' + e.message); process.exit(1); });
input.on('exit', () => { say('Bot stopped.'); process.exit(0); });
input.stdin.on('error', () => {});

let on = false, brain = null, keys = null, seq = null, seenAt = 0, mode = '';
const show = (m) => { if (m !== mode) { mode = m; say('  ' + m); } };
const send = (codes, dx, dy) => input.stdin.write(`${codes.join(',') || '-'} ${dx} ${dy}\n`);

function setup() {
  let r;
  try { r = resolveKeys(config.keys, read(keyFile)); } catch (e) { say(e.message); input.stdin.end(); return false; }
  keys = r.keys;
  say('Keys: ' + Object.entries(r.from).map(([a, k]) => `${a}=${k}`).join(', '));
  if (r.missing.length) say(`No key known for: ${r.missing.join(', ')}. The bot plays without them; set them under "keys" in bot-config.json.`);
  brain = new Brain(config, new Set(Object.keys(keys)));
  return true;
}

let buf = '';
input.stdout.on('data', (d) => {
  buf += d;
  let i;
  while ((i = buf.indexOf('\n')) >= 0) {
    const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1);
    if (line === 'ready') say('Ready. Go to a behemoth, then press F9 in the game. F9 = on/off, F10 = quit.');
    if (line === 'on') { on = setup(); mode = ''; if (on) say('Bot ON'); }
    if (line === 'off') { on = false; say('Bot OFF'); }
  }
});

setInterval(() => {
  if (!on) return;
  const now = Date.now(), s = read(stateFile);
  if (s && s.seq !== seq) {
    seq = s.seq; seenAt = now;
    const a = brain.step(s, now);
    show(a.mode);
    send(a.hold.map((k) => keys[k]), a.dx, a.dy);
  } else if (now - seenAt > STALE_MS) {
    show('no news from the mod (loading, or the mod is off)');
    send([], 0, 0);
  }
}, 25);
