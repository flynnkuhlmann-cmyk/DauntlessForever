// Dauntless Forever - Heroic Escalation mod for Dauntless 1.14.7
// Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
// picker.cjs - the settings page (a small web page on this PC only) and the installer.
//   node picker.cjs [package folder]            opens the page
//   node picker.cjs --remove [package folder]   takes everything out again
'use strict';
const fs = require('fs'), path = require('path'), http = require('http'), crypto = require('crypto');
const { spawn } = require('child_process');
const FILES = path.join(__dirname, 'files');
const MOD_FILES = ['heroic1147.js', 'catalog.json', 'tables.bin'];
const HEROIC = require(path.join(FILES, 'heroic1147.js'));
const MARK = 'HEROIC-ESCALATION-1147';
const ANCHOR = /^([ \t]*)const dest = destinationFor\(b\);/gm;
const HOOK = `try { require(path.join(ROOT, 'data', 'heroic1147', 'heroic1147.js')).join(b, ROOT); } catch (e) { console.log('Heroic Escalation mod: ' + e.message); }   // ${MARK}`;

const recorderOf = (root) => path.join(root, 'backend', 'recorder-1147.js');
const modDir = (root) => path.join(root, 'data', 'heroic1147');
const isPackage = (d) => { try { return fs.statSync(recorderOf(d)).isFile(); } catch { return false; } };
function findPackage(arg) {
  if (arg) { const d = path.resolve(arg); if (isPackage(d)) return d; throw new Error('No Dauntless 1.14.7 server files in ' + d); }
  const bases = [process.env.DL_DATA_DIR];
  if (process.env.LOCALAPPDATA) bases.push(path.join(process.env.LOCALAPPDATA, 'DauntlessOffline'), path.join(process.env.LOCALAPPDATA, 'DauntlessForever'));
  for (const b of bases) if (b && isPackage(path.join(b, 'versions', '1.14.7'))) return path.join(b, 'versions', '1.14.7');
  throw new Error('Dauntless 1.14.7 was not found. Start the launcher once and install 1.14.7, or drag its server files folder onto the .bat file.');
}
function writeSafe(f, data) { fs.writeFileSync(f + '.tmp', data); fs.renameSync(f + '.tmp', f); }
const same = (a, b) => { try { return fs.readFileSync(a).equals(fs.readFileSync(b)); } catch { return false; } };
function hooked(root) { return fs.readFileSync(recorderOf(root), 'utf8').includes(MARK); }
// Puts the mod's files and its one backend line in place. Returns true when the running backend must be restarted.
function install(root) {
  const f = recorderOf(root), t = fs.readFileSync(f, 'utf8'); let changed = false;
  if (!t.includes(MARK)) {
    const n = (t.match(ANCHOR) || []).length;
    if (n !== 1) throw new Error('This version of the server files is not known to the mod (backend\\recorder-1147.js looks different). Nothing was changed.');
    writeSafe(f, t.replace(ANCHOR, (line, pad) => `${pad}${HOOK}${t.includes('\r\n') ? '\r\n' : '\n'}${line}`)); changed = true;
  }
  fs.mkdirSync(modDir(root), { recursive: true });
  for (const n of MOD_FILES) { const s = path.join(FILES, n), d = path.join(modDir(root), n); if (!same(s, d)) { writeSafe(d, fs.readFileSync(s)); changed = true; } }
  return changed;
}
function remove(root) {
  const f = recorderOf(root), t = fs.readFileSync(f, 'utf8');
  if (t.includes(MARK)) writeSafe(f, t.split(/(?<=\n)/).filter((l) => !l.includes(MARK)).join(''));
  const busy = HEROIC.SLOTS.filter((s) => { try { fs.rmSync(HEROIC.pakFile(root, s), { force: true }); return false; } catch { return true; } });
  fs.rmSync(modDir(root), { recursive: true, force: true });
  if (busy.length) throw new Error('A hunt server is still running and holds one mod file. Close the game, then remove the mod again.');
}
const configOf = (root) => path.join(modDir(root), 'config.json');
function readConfig(root) { try { return HEROIC.clean(JSON.parse(fs.readFileSync(configOf(root), 'utf8'))); } catch { return HEROIC.defaults(); } }
function backendRunning(root) {
  try { const pid = parseInt(fs.readFileSync(path.join(root, 'data', 'recorder.pid'), 'utf8').replace(/^\uFEFF/, ''), 10); if (!(pid > 0)) return false; process.kill(pid, 0); return true; }
  catch (e) { return e.code === 'EPERM'; }
}
// "Keep my server files" (launcher Settings, for modders): without it the launcher puts its own recorder back.
function keepsFiles(root) { try { return !!JSON.parse(fs.readFileSync(path.join(root, '..', '..', 'launcher.json'), 'utf8').replace(/^\uFEFF/, '')).keepServerFiles; } catch { return null; } }
let needRestart = false;
function status(root) {
  const running = backendRunning(root); if (!running) needRestart = false;
  return { root, installed: hooked(root) && fs.existsSync(configOf(root)), running, needRestart, keeps: keepsFiles(root) };
}
function apply(root, raw) {
  const cfg = HEROIC.clean(raw), bad = HEROIC.checkAmps(cfg); if (bad) throw new Error(bad);
  for (const h of cfg.heroic ? HEROIC.catalog.heroics.filter((x) => x.id === cfg.heroic) : HEROIC.catalog.heroics) HEROIC.build(cfg, h);   // everything must build before anything is written
  const changed = install(root); if (changed && backendRunning(root)) needRestart = true;
  writeSafe(configOf(root), JSON.stringify(cfg, null, 1));
  return cfg;
}

function serve(root) {
  const key = crypto.randomBytes(16).toString('hex');
  const page = fs.readFileSync(path.join(__dirname, 'page.html'), 'utf8');
  const { catalog, ROUND_BEHEMOTHS, ROUND_MODIFIERS } = HEROIC;
  const srv = http.createServer((q, s) => {
    const json = (code, o) => { s.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }); s.end(JSON.stringify(o)); };
    const u = new URL(q.url, 'http://127.0.0.1');
    if (q.headers.host !== `127.0.0.1:${srv.address().port}` || u.searchParams.get('key') !== key) return json(403, { error: 'Open this page from the .bat file.' });
    if (q.method === 'GET' && u.pathname === '/') { s.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }); return s.end(page); }
    const icon = /^\/icons\/([a-z-]+\.webp)$/.exec(u.pathname);
    if (q.method === 'GET' && icon) return fs.readFile(path.join(__dirname, 'icons', icon[1]), (e, d) => { if (e) return json(404, { error: 'not found' }); s.writeHead(200, { 'Content-Type': 'image/webp', 'Cache-Control': 'private, max-age=86400' }); s.end(d); });
    const run = (body) => {
      try {
        if (u.pathname === '/state') return json(200, { catalog, ROUND_BEHEMOTHS, ROUND_MODIFIERS, config: readConfig(root), defaults: HEROIC.defaults(), status: status(root) });
        if (q.method === 'POST' && u.pathname === '/apply') { const config = apply(root, JSON.parse(body)); return json(200, { config, status: status(root) }); }
        if (q.method === 'POST' && u.pathname === '/remove') { remove(root); return json(200, { status: status(root) }); }
        json(404, { error: 'not found' });
      } catch (e) { json(400, { error: e.message }); }
    };
    let body = ''; q.setEncoding('utf8'); q.on('data', (d) => { body += d; if (body.length > 200000) q.destroy(); }); q.on('end', () => run(body));
  });
  srv.listen(0, '127.0.0.1', () => {
    const url = `http://127.0.0.1:${srv.address().port}/?key=${key}`;
    console.log('Heroic Escalation mod for Dauntless 1.14.7\n\nServer files: ' + root + '\nThe settings page: ' + url + '\n\nKeep this window open while you use the page. Close it when you are done; the mod stays in place.');
    if (process.platform === 'win32') spawn('rundll32.exe', ['url.dll,FileProtocolHandler', url], { stdio: 'ignore', detached: true }).unref();
  });
  return srv;
}
if (require.main === module) {
  const args = process.argv.slice(2), rm = args.includes('--remove');
  try { const root = findPackage(args.find((a) => !a.startsWith('--'))); if (rm) { remove(root); console.log('The Heroic Escalation mod was removed from ' + root); } else serve(root); }
  catch (e) { console.error(e.message); process.exitCode = 1; }
}
module.exports = { install, remove, apply, status, readConfig, findPackage, serve, MARK };
