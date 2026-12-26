// Dauntless Forever - Heroic Escalation mod for Dauntless 1.14.7
// Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
// heroic1147.js - what runs inside the local backend. Called when the game asks for a hunt (one line in
// recorder-1147.js, put there by picker.cjs):
//   1. a queue for any Heroic Escalation goes to the heroic that was picked;
//   2. a small pak with the picked amps and behemoths is put in the private home of the local hunt servers
//      (srvhome2..8\...\Saved\Paks). The game folder, the player's own game and the city server never see it;
//   3. a queue for another escalation or the Gauntlet takes that pak away again.
// Settings: config.json beside this file, read again on every queue. Never in Forever / Infinite worlds.
'use strict';
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto');
const HERE = __dirname;
const CONFIG = path.join(HERE, 'config.json');
const PAK = 'zzzzzzzzzzzzzzzz_HeroicEscalation1147_99_P.pak';
const SLOTS = [2, 3, 4, 5, 6, 7, 8];           // hunt servers: UDP 8781-8787 = srvhome2-8 (server-1147.ps1)
const MOUNT = '../../../Archon/Content/';
const SPECS = 'Gameplay/escalation_mode_specs', BUFFS = 'gamemodes/escalation/base_blueprints/escalation_buffs';
const ROUND_BEHEMOTHS = [1, 2, 1, 2, 1], ROUND_MODIFIERS = [1, 0, 2, 1, 0];   // what the game itself rolls per round
const MAX_PICKS = 12, MIN_AMPS = 8;
const catalog = JSON.parse(fs.readFileSync(path.join(HERE, 'catalog.json'), 'utf8'));
const heroicOf = (id) => catalog.heroics.find((h) => h.id === id);
const has = (o, k) => typeof k === 'string' && Object.prototype.hasOwnProperty.call(o, k);

// ---------------------------------------------------------------- settings
const emptyRound = () => ({ behemoths: ['', ''], modifiers: ['random', 'random'] });
function defaults() { return { enabled: true, heroic: 'Mint', rounds: [0, 1, 2, 3, 4].map(emptyRound), amps: { picks: [], bans: [], bestRank: false } }; }
// Anything unknown falls back to the game's own behaviour, so a damaged file can never stop a hunt.
function clean(c) {
  const d = defaults(); if (!c || typeof c !== 'object') return d;
  d.enabled = c.enabled !== false;
  if (c.heroic === '' || heroicOf(c.heroic)) d.heroic = c.heroic;          // '' = whichever heroic the game offers
  for (let i = 0; i < 5; i++) {
    const r = Array.isArray(c.rounds) && c.rounds[i]; if (!r || typeof r !== 'object') continue;
    for (let k = 0; k < 2; k++) {
      const b = Array.isArray(r.behemoths) ? r.behemoths[k] : '', m = Array.isArray(r.modifiers) ? r.modifiers[k] : 'random';
      d.rounds[i].behemoths[k] = b === 'random' || has(catalog.behemoths, b) ? b : '';
      d.rounds[i].modifiers[k] = m === '' || has(catalog.modifiers, m) ? m : 'random';
    }
    if (!d.rounds[i].behemoths[0] && d.rounds[i].behemoths[1]) d.rounds[i].behemoths = [d.rounds[i].behemoths[1], ''];
    if (ROUND_BEHEMOTHS[i] < 2) d.rounds[i].behemoths[1] = '';              // only rounds 2 and 4 have two, as in the game
  }
  const list = (a) => [...new Set(Array.isArray(a) ? a.filter((k) => has(catalog.amps, k)) : [])];
  const a = c.amps && typeof c.amps === 'object' ? c.amps : {};
  d.amps.picks = list(a.picks).slice(0, MAX_PICKS);
  d.amps.bans = list(a.bans).filter((k) => !d.amps.picks.includes(k));
  d.amps.bestRank = !!a.bestRank;
  return d;
}
function load() { try { return clean(JSON.parse(fs.readFileSync(CONFIG, 'utf8').replace(/^\uFEFF/, ''))); } catch { return Object.assign(defaults(), { enabled: false }); } }
function save(c) { const v = clean(c); fs.writeFileSync(CONFIG + '.tmp', JSON.stringify(v, null, 1)); fs.renameSync(CONFIG + '.tmp', CONFIG); return v; }

// ---------------------------------------------------------------- cooked data tables (UE 4.2x, .uasset + .uexp)
function tables() {
  const b = zlib.inflateSync(fs.readFileSync(path.join(HERE, 'tables.bin'))), out = {};
  for (let p = 0; p < b.length;) {
    const nl = b.readUInt16LE(p), dl = b.readUInt32LE(p + 2); p += 6;
    out[b.toString('latin1', p, p + nl)] = Buffer.from(b.subarray(p + nl, p + nl + dl)); p += nl + dl;
  }
  return out;
}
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
    // offsets of everything behind the name list: gatherable text, exports, imports, depends, soft packages,
    // searchable names, thumbnails, asset registry, world tile info, preload dependencies
    for (const o of [53, 61, 69, 73, 81, 85, 89, 165, 177, 189]) { const v = ua.readUInt32LE(o); if (v >= this.namesEnd) ua.writeUInt32LE(v + d, o); }
    const ex = ua.readUInt32LE(61);
    ua.writeBigInt64LE(BigInt(ue.length - 4), ex + 28); ua.writeBigInt64LE(BigInt(ua.length), ex + 36);
    ua.writeBigInt64LE(BigInt(ua.length + ue.length - 4), 169);
    return { ua, ue };
  }
}
const int = (v) => { const b = Buffer.alloc(4); b.writeInt32LE(v); return b; };
const flt = (v) => { const b = Buffer.alloc(4); b.writeFloatLE(v); return b; };

// ---------------------------------------------------------------- behemoths
const pick = (list, used) => { const free = list.filter((x) => !used.includes(x)), l = free.length ? free : list; return l[crypto.randomInt(l.length)]; };
// What a round will hold, or null = the game rolls it as always.
function rollRound(h, r, i) {
  const want = r.behemoths.filter(Boolean); if (!want.length) return null;
  const fixed = want.filter((x) => x !== 'random'), beh = [], mods = [];
  for (const w of want) beh.push(w === 'random' ? pick(i === 4 ? catalog.heroics.map((x) => x.boss) : h.behemoths, [...fixed, ...beh]) : w);
  const chosen = r.modifiers.filter((m) => m && m !== 'random');
  r.modifiers.forEach((m, k) => {
    if (m === 'random') { if (k < ROUND_MODIFIERS[i]) mods.push(pick(h.modifiers, [...chosen, ...mods])); }
    else if (m && !mods.includes(m)) mods.push(m);
  });
  return { behemoths: beh, modifiers: mods };
}
function patchSpecs(t, h, rolled) {
  const row = t.rows.get(h.spec); if (!row) throw new Error('no ' + h.spec);
  const rounds = t.each(row, 'RoundStructures');
  const boss = t.each(t.into(t.into(t.each(rounds[4], 'PossibleEncounters')[0], 'Encounter'), 'Fixed_Encounter'), 'EncounterContent')[0];
  // one entry of an encounter: the boss round's own entry with other values
  const entry = (name, type, level, complexity) => {
    const b = Buffer.from(t.b.subarray(boss.at, boss.end));
    const put = (f, v) => v.copy(b, t.get(boss, f).at - boss.at);
    put('ContentName', t.id(name)); put('ContentType', t.id('EEncounterDifficultyOptionType::' + type));
    put('BaseGeneratorLevel', int(level)); put('ScaledChallengeLevel', int(level)); put('ComplexityScore', flt(complexity));
    return b;
  };
  rolled.forEach((r, i) => {
    if (!r) return;
    const level = Math.floor((56 + 6 * i) / r.behemoths.length);     // the game sets the real level from the threat level
    const els = [...r.behemoths.map((k) => entry(k, 'Behemoth', level, catalog.behemoths[k].complexity)),
      ...r.modifiers.map((k) => entry(k, 'Modifier', catalog.modifiers[k].level, catalog.modifiers[k].complexity))];
    for (const pe of t.each(rounds[i], 'PossibleEncounters')) {
      const enc = t.into(pe, 'Encounter'), ty = t.get(enc, 'EncounterType');
      t.edit(ty.at, ty.end, t.id('EEncounterType::FixedEncounter'));
      t.fill(t.into(enc, 'Fixed_Encounter'), 'EncounterContent', els);
    }
  });
}

// ---------------------------------------------------------------- amps
// The game offers amps whose tags hold the heroic's season tag, drawn by weight without repeats. Picks get that tag, no
// unlock or drop condition and a weight that dwarfs the rest (in order); bans lose the tag; the others stay as they are.
function patchBuffs(t, h, amps) {
  const tagsOf = (row) => { const a = t.get(row, 'Tags').at, out = []; for (let i = 0, n = t.b.readUInt32LE(a); i < n; i++) out.push(t.name(a + 4 + 8 * i)); return out; };
  const setTags = (row, list) => { const g = t.get(row, 'Tags'), n = int(list.length); t.edit(g.at, g.end, Buffer.concat([n, ...list.map((x) => t.id(x))]), [g.sizeAt]); };
  const best = (row) => { const r = t.each(row, 'RankedTuning'); if (r.length > 1) t.fill(row, 'RankedTuning', [t.b.subarray(r[r.length - 1].at, r[r.length - 1].end)]); };
  let left = 0;
  const done = new Set();
  const out = (key) => { for (const id of catalog.amps[key].rows) { const row = t.rows.get(id), g = tagsOf(row); done.add(id); if (g.includes(h.tag)) setTags(row, g.filter((x) => x !== h.tag)); } };
  amps.picks.forEach((key, i) => {
    const ids = catalog.amps[key].rows;
    const mag = (id) => { const r = t.each(t.rows.get(id), 'RankedTuning'); return t.b.readFloatLE(t.get(r[r.length - 1], 'Magnitude').at); };
    const own = ids.filter((id) => tagsOf(t.rows.get(id)).includes(h.tag)), from = own.length ? own : ids;
    const id = from.reduce((a, b) => (mag(b) > mag(a) ? b : a));     // this heroic's own version, else the strongest
    out(key); left++;
    const row = t.rows.get(id), g = tagsOf(row), e = t.edits.findIndex((x) => x.at === t.get(row, 'Tags').at);
    if (e >= 0) t.edits.splice(e, 1); else setTags(row, [...g, h.tag]);
    t.edit(t.get(row, 'UnlockedByDefault').flagAt, t.get(row, 'UnlockedByDefault').flagAt + 1, Buffer.from([1]));
    const c = t.get(row, 'DropConditionClass'); t.edit(c.at, c.end, int(0));
    const w = t.get(row, 'DropWeight'); t.edit(w.at, w.end, flt(Math.pow(1000, amps.picks.length - i)));
    if (amps.bestRank) best(row);
  });
  amps.bans.forEach(out);
  for (const [id, row] of t.rows) if (!done.has(id) && tagsOf(row).includes(h.tag)) { left++; if (amps.bestRank) best(row); }
  return left;
}
// How many amps the heroic could still offer: too few and a run could end up with an empty choice.
function checkAmps(cfg) {
  if (!cfg.amps.bans.length) return '';
  for (const h of cfg.heroic ? [heroicOf(cfg.heroic)] : catalog.heroics) {
    const f = tables(), n = patchBuffs(new Table(f[BUFFS + '.uasset'], f[BUFFS + '.uexp']), h, cfg.amps);
    if (n < MIN_AMPS) return `Only ${n} amps would be left for the ${h.element} heroic. Leave at least ${MIN_AMPS}, or a run can end up with nothing to choose from.`;
  }
  return '';
}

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
function build(cfg, h) {
  const f = tables(), files = [], rolled = cfg.rounds.map((r, i) => rollRound(h, r, i));
  if (rolled.some(Boolean)) { const t = new Table(f[SPECS + '.uasset'], f[SPECS + '.uexp']); patchSpecs(t, h, rolled); const o = t.bytes(); files.push([SPECS + '.uasset', o.ua], [SPECS + '.uexp', o.ue]); }
  const a = cfg.amps;
  if (a.picks.length || a.bans.length || a.bestRank) { const t = new Table(f[BUFFS + '.uasset'], f[BUFFS + '.uexp']); patchBuffs(t, h, a); const o = t.bytes(); files.push([BUFFS + '.uasset', o.ua], [BUFFS + '.uexp', o.ue]); }
  return { pak: files.length ? makePak(files) : null, rolled };
}

// ---------------------------------------------------------------- into the hunt servers' private homes
const pakFile = (root, slot) => path.join(root, 'srvhome' + slot, 'AppData', 'Local', 'Archon', 'Saved', 'Paks', PAK);
let round = 0;
// A slot whose old server is still closing holds its file open: keep trying for a minute (a newer call ends that).
function place(root, pak) {
  const mine = ++round, one = (slot) => {
    const f = pakFile(root, slot);
    try {
      if (!pak) { fs.rmSync(f, { force: true }); return true; }
      fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f + '.tmp', pak); fs.renameSync(f + '.tmp', f); return true;
    } catch { return false; }
  };
  let busy = SLOTS.filter((s) => !one(s)); const until = Date.now() + 60000;
  const again = () => { if (mine !== round || !busy.length) return; busy = busy.filter((s) => !one(s)); if (busy.length && Date.now() < until) setTimeout(again, 200).unref(); };
  if (busy.length) setTimeout(again, 200).unref();
  return busy;
}

const HEROIC = /^CR19_(?:Matchmaker|Player)Hunt_Escalation_([A-Za-z]+)_heroic$/i;
const forever = () => process.env.DF_VER === 'forever' || /[\\/]versions[\\/]forever[\\/]/i.test(HERE);
// b: the game's own request (POST /candidate/join); changed in place before the backend picks the map.
function join(b, root) {
  if (forever() || !b || b.gameMode === 'CITY') return null;
  const cfg = load(), id = Array.isArray(b.hunts) && b.hunts.length ? String(b.hunts[0]) : String(b.playerHuntId || ''), m = HEROIC.exec(id);
  const asked = m && catalog.heroics.find((x) => x.id.toLowerCase() === m[1].toLowerCase());
  if (!cfg.enabled || !asked) {
    // Only escalations and the Gauntlet read these tables. Everything else (a party member following along, say)
    // leaves the pak alone: a hunt server may be starting with it right now.
    if (asked || /Escalation|Gauntlet/i.test(id + ' ' + b.gameType)) place(root, null);
    return null;
  }
  const h = heroicOf(cfg.heroic) || asked;
  if (h !== asked) { b.hunts = [h.hunt]; b.playerHuntId = h.player; if (b.gameArgs) b.gameArgs = ''; }
  const r = build(cfg, h); place(root, r.pak);
  const say = r.rolled.map((x, i) => x && `round ${i + 1}: ${x.behemoths.concat(x.modifiers).join(' + ')}`).filter(Boolean);
  console.log(`Heroic Escalation mod: ${h.element} heroic${h !== asked ? ` (asked for ${asked.element})` : ''}; ${say.join('; ') || 'behemoths as rolled by the game'}; ${cfg.amps.picks.length} picked amps, ${cfg.amps.bans.length} banned`);
  return h;
}
module.exports = { join, load, save, clean, defaults, build, checkAmps, place, tables, Table, catalog, pakFile, PAK, SLOTS, ROUND_BEHEMOTHS, ROUND_MODIFIERS, MAX_PICKS, CONFIG };
