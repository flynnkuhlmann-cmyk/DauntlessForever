// Dauntless Forever - Trials mod for Dauntless 1.14.7
// Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
// trials1147.js - what runs inside the local backend. Called when the game asks for a hunt (one line in
// recorder-1147.js, put there by picker.cjs):
//   1. the hunt server is told to load the behemoth that was picked for this difficulty;
//   2. a small pak with this Trial's behemoth and modifiers is put in the game's Paks folder, where the hunt server
//      that starts next loads it;
//   3. it goes away again after the hunt, and a Trial without choices does not get it.
// Settings: config.json beside this file, read again on every queue. Never in Forever / Infinite worlds.
'use strict';
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto');
const { spawn } = require('child_process');
const HERE = __dirname;
const CONFIG = path.join(HERE, 'config.json');
const MOUNT = '../../../Archon/Content/';
const TIERS = ['Hard', 'Elite'], TIER_NAME = { Hard: 'Normal', Elite: 'Dauntless' };   // the game's files / the game's screens
const tableOf = (tier) => `_shared/blueprints/data_generators/arena/arena_${tier.toLowerCase()}_matchmaker_hunts_new`;
const SLOTS = 4, NO_REVIVE = 'HM_ZERO_SELF_REVIVE';
const catalog = JSON.parse(fs.readFileSync(path.join(HERE, 'catalog.json'), 'utf8'));
const has = (o, k) => typeof k === 'string' && Object.prototype.hasOwnProperty.call(o, k);

// ---------------------------------------------------------------- settings
// behemoth '' = the one the game offers; own false = the Trial's own modifiers
const tierDefaults = (tier) => ({ behemoth: '', own: false, modifiers: Array(SLOTS).fill(''), noRevive: tier === 'Elite' });
function defaults() { return { enabled: true, Hard: tierDefaults('Hard'), Elite: tierDefaults('Elite') }; }
// Anything unknown falls back to the game's own behaviour, so a damaged file can never stop a hunt.
function clean(c) {
  const d = defaults(); if (!c || typeof c !== 'object') return d;
  d.enabled = c.enabled !== false;
  for (const tier of TIERS) {
    const t = c[tier], o = d[tier]; if (!t || typeof t !== 'object') continue;
    if (has(catalog.behemoths, t.behemoth)) o.behemoth = t.behemoth;
    o.own = t.own === true; if (typeof t.noRevive === 'boolean') o.noRevive = t.noRevive;
    const seen = new Set(), l = Array.isArray(t.modifiers) ? t.modifiers : [];
    o.modifiers = o.modifiers.map((_, i) => (has(catalog.modifiers, l[i]) && !seen.has(l[i]) ? (seen.add(l[i]), l[i]) : ''));
  }
  return d;
}
function load() { try { return clean(JSON.parse(fs.readFileSync(CONFIG, 'utf8').replace(/^\uFEFF/, ''))); } catch { return Object.assign(defaults(), { enabled: false }); } }
const touched = (t) => !!t.behemoth || t.own;
const modifiersOf = (t) => [...(t.noRevive ? [NO_REVIVE] : []), ...t.modifiers.filter(Boolean)];

// ---------------------------------------------------------------- cooked data tables (UE 4.2x, .uasset + .uexp)
function tables() {
  const b = zlib.inflateSync(fs.readFileSync(path.join(HERE, 'tables.bin'))), out = {};
  for (let p = 0; p < b.length;) {
    const nl = b.readUInt16LE(p), dl = b.readUInt32LE(p + 2); p += 6;
    out[b.toString('latin1', p, p + nl)] = Buffer.from(b.subarray(p + nl, p + nl + dl)); p += nl + dl;
  }
  return out;
}
// Header fields that point behind the name list: gatherable text, exports, imports, depends, soft packages,
// searchable names, thumbnails, asset registry, world tile info, preload dependencies.
const OFFSETS = [53, 61, 69, 73, 81, 85, 89, 165, 177, 189];
class Table {
  constructor(ua, ue) {
    this.ua = ua; this.b = ue; this.edits = []; this.names = []; this.added = [];
    if (ua.readUInt32LE(0) !== 0x9E2A83C1 || ua.readUInt32LE(24) !== ua.length || ua.readUInt32LE(57) !== 1) throw new Error('unexpected table header');
    let at = ua.readUInt32LE(45);
    for (let i = 0, n = ua.readUInt32LE(41); i < n; i++) {
      const l = ua.readInt32LE(at); at += 4;
      this.names.push(l < 0 ? ua.toString('utf16le', at, at - 2 * l - 2) : ua.toString('latin1', at, at + l - 1)); at += Math.abs(l) * (l < 0 ? 2 : 1) + 4;
    }
    this.namesEnd = at;
    let o = 0; for (;;) { const t = this.tag(o); o = t.end; if (t.name === 'None') break; }
    o += 4; this.rows = new Map();
    for (let i = 0, n = ue.readUInt32LE(o), q = (o += 4); i < n; i++) { const name = this.name(o); q = this.props(o + 8); this.rows.set(name, q); o = q.end; }
    if (o !== ue.length - 4) throw new Error('table not read to the end');
  }
  name(o) { const n = this.b.readUInt32LE(o + 4), s = this.names[this.b.readUInt32LE(o)]; if (s === undefined) throw new Error('bad name index'); return n ? s + '_' + (n - 1) : s; }
  // '/Game/.../x' of an imported class
  importPath(i) {
    const at = (n) => this.ua.readUInt32LE(69) + (-n - 1) * 28, o = at(this.ua.readInt32LE(at(i) + 16));
    return this.names[this.ua.readUInt32LE(o + 20)];
  }
  // Bytes of a name in the table; a new one is added to the asset's name list.
  id(s) {
    let i = this.names.findIndex((x) => x.toLowerCase() === s.toLowerCase());
    if (i < 0) { i = this.names.push(s) - 1; this.added.push(s); }
    const r = Buffer.alloc(8); r.writeUInt32LE(i, 0); return r;
  }
  tag(o) {
    const start = o, name = this.name(o); o += 8; if (name === 'None') return { name, start, end: o };
    const type = this.name(o); o += 8; const size = this.b.readUInt32LE(o), sizeAt = o; o += 8;
    let struct = '', inner = '', flagAt = 0;
    if (type === 'StructProperty') { struct = this.name(o); o += 24; }
    else if (['ArrayProperty', 'SetProperty', 'ByteProperty', 'EnumProperty'].includes(type)) { inner = this.name(o); o += 8; }
    else if (type === 'MapProperty') o += 16;
    else if (type === 'BoolProperty') { flagAt = o; o += 1; }
    if (this.b[o]) o += 16; o += 1;
    return { name, type, struct, inner, flagAt, sizeAt, start, at: o, end: o + size };
  }
  // { at, end, <property>: tag }; up = the size fields of everything around it
  props(o, up = []) {
    const f = new Map(), at = o;
    for (;;) { const t = this.tag(o); o = t.end; if (t.name === 'None') return { at, end: o, f, up }; f.set(t.name, t); }
  }
  get(p, name) { const t = p.f.get(name); if (!t) throw new Error('no ' + name + ' in the table'); return t; }
  into(p, name) { const t = this.get(p, name); return this.props(t.at, [...p.up, t.sizeAt]); }
  each(p, name) {
    const t = this.get(p, name), n = this.b.readUInt32LE(t.at), it = this.tag(t.at + 4), up = [...p.up, t.sizeAt, it.sizeAt], out = [];
    for (let i = 0, o = it.at; i < n; i++) { const e = this.props(o, up); out.push(e); o = e.end; }
    return Object.assign(out, { tag: t, head: it });
  }
  edit(at, end, data, up = []) { this.edits.push({ at, end, data, up }); }
  // A struct array gets new contents (whole elements, already in bytes).
  fill(p, name, els) {
    const a = this.each(p, name), body = Buffer.concat(els), n = Buffer.alloc(4); n.writeUInt32LE(els.length);
    this.edit(a.tag.at, a.tag.at + 4, n);
    this.edit(a.head.at, a.tag.end, body, [...p.up, a.tag.sizeAt, a.head.sizeAt]);
  }
  bytes() {
    const b = Buffer.from(this.b);
    for (const e of this.edits) for (const s of e.up) b.writeUInt32LE(b.readUInt32LE(s) + e.data.length - (e.end - e.at), s);
    const parts = []; let at = 0;
    for (const e of [...this.edits].sort((x, y) => x.at - y.at)) { if (e.at < at) throw new Error('overlapping edits'); parts.push(b.subarray(at, e.at), e.data); at = e.end; }
    parts.push(b.subarray(at)); const ue = Buffer.concat(parts);
    const extra = Buffer.concat(this.added.map((s) => { const r = Buffer.alloc(4 + s.length + 1 + 4); r.writeInt32LE(s.length + 1, 0); r.write(s, 4, 'latin1'); return r; }));
    const ua = Buffer.concat([this.ua.subarray(0, this.namesEnd), extra, this.ua.subarray(this.namesEnd)]), d = extra.length;
    const names = this.names.length; ua.writeUInt32LE(names, 41); ua.writeUInt32LE(names, 117); ua.writeUInt32LE(ua.length, 24);
    for (const o of OFFSETS) { const v = ua.readUInt32LE(o); if (v >= this.namesEnd) ua.writeUInt32LE(v + d, o); }
    const ex = ua.readUInt32LE(61);
    ua.writeBigInt64LE(BigInt(ue.length - 4), ex + 28); ua.writeBigInt64LE(BigInt(ua.length), ex + 36);
    ua.writeBigInt64LE(BigInt(ua.length + ue.length - 4), 169);
    return { ua, ue };
  }
}
const int = (v) => { const b = Buffer.alloc(4); b.writeInt32LE(v); return b; };

// ---------------------------------------------------------------- the pak (version 8, unsigned, stored)
function makePak(files) {
  const str = (s) => { const b = Buffer.from(s + '\0', 'latin1'); return Buffer.concat([int(b.length), b]); };
  const sha = (d) => crypto.createHash('sha1').update(d).digest();
  const parts = [], rows = []; let off = 0;
  for (const [name, data] of files) {
    const r = (o) => { const b = Buffer.alloc(53); b.writeBigUInt64LE(BigInt(o), 0); b.writeBigUInt64LE(BigInt(data.length), 8); b.writeBigUInt64LE(BigInt(data.length), 16); sha(data).copy(b, 28); return b; };
    parts.push(r(0), data); rows.push(str(name), r(off)); off += 53 + data.length;
  }
  const idx = Buffer.concat([str(MOUNT), int(files.length), ...rows]), foot = Buffer.alloc(221);
  foot.writeUInt32LE(0x5A6F12E1, 17); foot.writeUInt32LE(8, 21); foot.writeBigUInt64LE(BigInt(off), 25); foot.writeBigUInt64LE(BigInt(idx.length), 33); sha(idx).copy(foot, 41); foot.write('Zlib', 61, 'latin1');
  return Buffer.concat([...parts, idx, foot]);
}
// The files for one Trial (id = its row, such as Arena_MatchmakerHunt_Hard_New_001) with the choices for its difficulty.
const TRIAL = /^Arena_MatchmakerHunt_(Hard|Elite)_New_\d{3}$/;
function build(cfg, id) {
  const m = TRIAL.exec(id), c = m && cfg[m[1]]; if (!c || !touched(c)) return [];
  const f = tables(), n = tableOf(m[1]), t = new Table(f[n + '.uasset'], f[n + '.uexp']), row = t.rows.get(id); if (!row) throw new Error('no ' + id);
  if (c.behemoth) {
    const b = t.into(row, 'SpecificBehemoth'), name = t.get(b, 'BehemothName'), asset = t.get(b, 'BehemothAsset'), s = Buffer.from(c.behemoth + '\0', 'latin1');
    t.edit(name.at, name.end, Buffer.concat([int(s.length), s]), [...b.up, name.sizeAt]);
    t.edit(asset.at, asset.at + 8, t.id(catalog.behemoths[c.behemoth].asset));
  }
  if (c.own) { const g = t.get(row, 'Modifiers'), l = modifiersOf(c); t.edit(g.at, g.end, Buffer.concat([int(l.length), ...l.map((x) => t.id(x))]), [...row.up, g.sizeAt]); }
  const o = t.bytes(); return [[n + '.uasset', o.ua], [n + '.uexp', o.ue]];
}

// ---------------------------------------------------------------- into the game's Paks folder
// The hunt servers only load paks from there (a pak in their private Saved\Paks is ignored). A running server or game
// keeps the paks it started with open, so a file is never changed: each one gets a higher number, and the highest
// number wins. "Off" paks hold the game's own files and cover an older pak that is still open.
const OURS = /^z{16}_Trials(Off)?1147_(\d+)_P\.pak$/;
const pakName = (n, off) => `zzzzzzzzzzzzzzzz_Trials${off ? 'Off' : ''}1147_${n}_P.pak`;
const TIDY = path.join(HERE, 'tidy.json');
function paksDir(root) {
  let g = ''; try { g = JSON.parse(fs.readFileSync(path.join(root, 'config.json'), 'utf8').replace(/^\uFEFF/, '')).GameDir; } catch { }
  const d = g && path.join(g, 'Archon', 'Content', 'Paks'); if (!d || !fs.existsSync(d)) throw new Error('the game folder was not found (GameDir in config.json)');
  return d;
}
const mine = (dir) => fs.readdirSync(dir).map((name) => ({ name, m: OURS.exec(name) })).filter((x) => x.m).map((x) => ({ name: x.name, off: !!x.m[1], n: Number(x.m[2]) })).sort((a, b) => a.n - b.n);
// Takes our paks up to number max out; returns how many could not go yet because a game or server has them open.
function sweep(root, max = Infinity) {
  let left = 0; const dir = paksDir(root);
  for (const x of mine(dir)) if (x.n <= max) try { fs.rmSync(path.join(dir, x.name), { force: true }); } catch { left++; }
  return left;
}
const originals = () => Object.entries(tables());
let last = 100, now = null;
// files: what the next hunt server should load on top of the game, [] = nothing. key: the same queue again within a
// minute (a party, a retry) keeps the file, because a server may be starting with it right now.
function place(root, files, key = '') {
  const dir = paksDir(root), old = mine(dir), top = old[old.length - 1];
  if (key && now && now.key === key && Date.now() - now.at < 60000 && top && top.name === now.name) return now;
  if (!files.length && (!top || top.off)) return null;
  const all = new Map(old.length ? originals() : []); for (const [n, d] of files) all.set(n, d);
  const n = last = Math.max(last, top ? top.n : 0) + 1, name = pakName(n, !files.length), f = path.join(dir, name);
  try { fs.writeFileSync(f + '.tmp', makePak([...all])); fs.renameSync(f + '.tmp', f); } catch (e) { fs.rmSync(f + '.tmp', { force: true }); throw new Error('the game\'s Paks folder cannot be written: ' + e.code); }
  now = { key, at: Date.now(), name, n }; tidyLater(root, n); return now;
}
// A small helper of its own takes the paks out again: two minutes after the last hunt, or once the game is closed. It
// is started through a second process, so closing the game's processes does not take it along.
function tidyLater(root, n) {
  fs.writeFileSync(TIDY, String(n));
  spawn(process.execPath, [__filename, '--tidy-start', root, String(n), String(process.pid)], { detached: true, stdio: 'ignore', windowsHide: true, env: { ...process.env, ELECTRON_RUN_AS_NODE: '1' } }).on('error', () => { }).unref();
}
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; } };
function tidy(root, n, pid, every = 3000, quiet = 120000) {
  let since = Date.now();
  const look = () => {
    let newest = ''; try { newest = fs.readFileSync(TIDY, 'utf8'); } catch { }
    if (newest && Number(newest) > n) return;                                 // a later hunt's helper does it all
    const up = alive(pid);
    if (up && ['wanted.json', 'server_hunt.json'].some((f) => fs.existsSync(path.join(root, 'data', f)))) since = Date.now();
    if (!up || Date.now() - since >= quiet) { try { if (!sweep(root, n)) return; } catch { return; } }
    setTimeout(look, every);
  };
  look();
}
// The backend starts before the game and its servers: whatever a crash left behind goes now.
function start(root) { try { if (!forever()) sweep(root); } catch { } }

// ---------------------------------------------------------------- what happened (last-hunts.json, shown on the page)
const HISTORY = path.join(HERE, 'last-hunts.json');
function history() { try { const l = JSON.parse(fs.readFileSync(HISTORY, 'utf8')); return Array.isArray(l) ? l : []; } catch { return []; } }
function note(e) {
  try { const l = history().filter((x) => x.at !== e.at); l.push(e); fs.writeFileSync(HISTORY + '.tmp', JSON.stringify(l.slice(-5), null, 1)); fs.renameSync(HISTORY + '.tmp', HISTORY); } catch { }
}
const engineLogs = (root) => { const d = path.join(root, 'logs'); try { return fs.readdirSync(d).filter((n) => /^place\d+_engine\.log$/.test(n)).map((n) => path.join(d, n)); } catch { return []; } };
const sizeOf = (f) => { try { return fs.statSync(f).size; } catch { return 0; } };
// The game writes its log as plain text or UTF-16, depending on how it is started. Paks are named at the very start.
function readLog(f, max = 4e6) {
  let h; try { h = fs.openSync(f, 'r'); const b = Buffer.alloc(max), n = fs.readSync(h, b, 0, max, 0), t = b.subarray(0, n); return t.toString(t.subarray(0, 400).includes(0) ? 'utf16le' : 'utf8'); }
  catch { return ''; } finally { if (h !== undefined) fs.closeSync(h); }
}
// What a hunt server's log says about our pak: 'yes', 'failed', 'no' (it names paks, not ours), '' (it says nothing yet)
function pakVerdict(text, pak) {
  const all = text.split(/\r?\n/), ours = all.filter((l) => l.includes(pak));
  if (ours.some((l) => /fail|corrupt|unable|invalid|error/i.test(l))) return 'failed';
  if (ours.some((l) => /Mounting pak file|Mounted Pak file/i.test(l))) return 'yes';
  return all.some((l) => /Mounting pak file/i.test(l)) && all.length > 300 ? 'no' : '';
}
// Follows the hunt server that starts for this queue and records whether it loaded the pak.
let following = 0;
function follow(root, e, every = 3000, tries = 120) {
  const mine = ++following, before = new Map(engineLogs(root).map((f) => [f, sizeOf(f)]));
  const look = () => {
    if (mine !== following) return;
    for (const f of engineLogs(root)) {
      if (before.has(f)) { if (sizeOf(f) >= before.get(f)) continue; before.delete(f); }   // an older server's log
      e.server = path.basename(f); const v = pakVerdict(readLog(f), e.pak);
      if (v) { e.loaded = v; note(e); console.log('Trials mod: hunt server loaded the pak: ' + v); return; }
    }
    if (--tries > 0) setTimeout(look, every).unref(); else note(e);
  };
  setTimeout(look, every).unref();
}

const forever = () => process.env.DF_VER === 'forever' || /[\\/]versions[\\/]forever[\\/]/i.test(HERE);
// b: the game's own request (POST /candidate/join). dest: where the backend sends it; its address is changed here.
function join(b, root, dest) {
  if (forever() || !b || b.gameType !== 'TRIALS' || !dest || dest.city || !dest.url) return null;
  const id = (/\?HuntID=(\w+)/.exec(dest.url) || [])[1] || '', m = TRIAL.exec(id), cfg = load(), c = m && cfg[m[1]];
  const e = { at: new Date().toISOString(), tier: m ? TIER_NAME[m[1]] : '', trial: id };
  if (!cfg.enabled || !c || !touched(c)) {
    following++; e.skipped = !cfg.enabled ? 'the mod is switched off' : c ? 'nothing is chosen for this difficulty' : 'an unknown Trial';
    try { place(root, []); } catch (x) { e.error = x.message; } note(e); return null;
  }
  const key = id + JSON.stringify(c), before = now;
  Object.assign(e, { behemoth: c.behemoth, modifiers: c.own ? modifiersOf(c) : null, loaded: '' });
  if (c.behemoth) dest.url = dest.url.replace(/\?MonsterClass=[^?]*/, '?MonsterClass=' + catalog.behemoths[c.behemoth].asset);
  // The game ignores this option. It tells the backend that a Trial with other choices is another place, so a retry never
  // lands on a server that was started with the old ones.
  dest.url += '?TrialsMod=' + crypto.createHash('sha1').update(key).digest('hex').slice(0, 8);
  let p; try { p = place(root, build(cfg, id), key); } catch (x) { e.error = x.message; note(e); console.log('Trials mod: ' + x.message); return c; }
  if (p === before) return c;                                                  // the same Trial, already on its way
  e.pak = p.name; note(e); follow(root, e);
  console.log(`Trials mod: ${e.tier} Trial ${id}: ${c.behemoth || 'its own behemoth'}; ${c.own ? modifiersOf(c).join(' + ') || 'no modifiers' : 'its own modifiers'}`);
  return c;
}
if (require.main === module) {
  const [mode, root, n, pid] = process.argv.slice(2);
  if (mode === '--tidy-start') spawn(process.execPath, [__filename, '--tidy', root, n, pid], { detached: true, stdio: 'ignore', windowsHide: true, env: process.env }).unref();
  else if (mode === '--tidy') tidy(root, Number(n), Number(pid));
}
module.exports = { join, history, follow, pakVerdict, readLog, engineLogs, load, clean, defaults, build, place, start, sweep, tidy, mine, paksDir, makePak, pakName, tables, tableOf, Table, catalog, modifiersOf, TIERS, TIER_NAME, SLOTS, CONFIG };
