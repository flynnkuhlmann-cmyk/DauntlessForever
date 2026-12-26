// Dauntless Forever - Heroic Escalation mod for Dauntless 1.14.7
// Licence: AGPL-3.0-only. Keep this notice: the licence requires it.
// heroic1147.js - what runs inside the local backend. Called when the game asks for a hunt (one line in
// recorder-1147.js, put there by picker.cjs):
//   1. a queue for any Heroic Escalation goes to the heroic that was picked;
//   2. a small pak with the picked amps and behemoths is put in the game's Paks folder, where the hunt server that
//      starts next loads it;
//   3. it goes away again after the hunt, and a queue for another escalation or the Gauntlet does not get it.
// Settings: config.json beside this file, read again on every queue. Never in Forever / Infinite worlds.
'use strict';
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto');
const { spawn } = require('child_process');
const HERE = __dirname;
const CONFIG = path.join(HERE, 'config.json');
const MOUNT = '../../../Archon/Content/';
const SPECS = 'Gameplay/escalation_mode_specs', BUFFS = 'gamemodes/escalation/base_blueprints/escalation_buffs';
const ROUND_BEHEMOTHS = [1, 2, 1, 2, 1], ROUND_MODIFIERS = [1, 0, 2, 1, 0];   // what the game itself rolls per round
const RULES = 'gamemodes/escalation/relic_conditions/', RULE = 'has_little_buddies_rc';
const STATIONS = 4, SLOTS_PER_STATION = 3, MIN_AMPS = 8;                       // an amp station after rounds 1-4, three amps each
const catalog = JSON.parse(fs.readFileSync(path.join(HERE, 'catalog.json'), 'utf8'));
const heroicOf = (id) => catalog.heroics.find((h) => h.id === id);
const has = (o, k) => typeof k === 'string' && Object.prototype.hasOwnProperty.call(o, k);

// ---------------------------------------------------------------- settings
const emptyRound = () => ({ behemoths: ['', ''], modifiers: ['random', 'random'] });
function defaults() { return { enabled: true, heroic: 'Mint', rounds: [0, 1, 2, 3, 4].map(emptyRound), amps: { rounds: Array.from({ length: STATIONS }, () => ['', '', '']), bans: [], bestRank: false } }; }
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
  // Settings of the first version were one ordered list ("picks"): three per round, in that order.
  const old = list(a.picks), plan = Array.isArray(a.rounds) ? a.rounds : d.amps.rounds.map((_, i) => old.slice(i * SLOTS_PER_STATION, (i + 1) * SLOTS_PER_STATION));
  d.amps.rounds = d.amps.rounds.map((slots, i) => {
    const r = Array.isArray(plan[i]) ? plan[i] : [], seen = new Set();
    return slots.map((_, k) => (has(catalog.amps, r[k]) && !seen.has(r[k]) ? (seen.add(r[k]), r[k]) : ''));
  });
  d.amps.bans = list(a.bans).filter((k) => !d.amps.rounds.flat().includes(k));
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
  // The game writes a round's behemoths down for its round screens only when the round's first entry is not a fixed
  // encounter (it takes every fixed one for the boss). So rounds 1-4 get a first entry of the rolled kind that no
  // threat level can reach: the game skips it, fights the fixed one behind it, and still shows the icons.
  const bossEntry = t.each(rounds[4], 'PossibleEncounters')[0];
  const unreachable = () => {
    const b = Buffer.from(t.b.subarray(bossEntry.at, bossEntry.end)), put = (g, v) => v.copy(b, g.at - bossEntry.at);
    put(t.get(t.each(bossEntry, 'ConditionsRequired')[0], 'MinChallengeLevelRequired'), int(100000));
    put(t.get(t.into(bossEntry, 'Encounter'), 'EncounterType'), t.id('EEncounterType::ProcedurallyGeneratedEncounter'));
    return b;
  };
  rolled.forEach((r, i) => {
    if (!r) return;
    const level = Math.floor((56 + 6 * i) / r.behemoths.length);     // the game sets the real level from the threat level
    const els = [...r.behemoths.map((k) => entry(k, 'Behemoth', level, catalog.behemoths[k].complexity)),
      ...r.modifiers.map((k) => entry(k, 'Modifier', catalog.modifiers[k].level, catalog.modifiers[k].complexity))];
    const list = t.each(rounds[i], 'PossibleEncounters');
    if (i < 4) { t.edit(list.tag.at, list.tag.at + 4, int(list.length + 1)); t.edit(list.head.at, list.head.at, unreachable(), list[0].up); }
    for (const pe of list) {
      const enc = t.into(pe, 'Encounter'), ty = t.get(enc, 'EncounterType');
      t.edit(ty.at, ty.end, t.id('EEncounterType::FixedEncounter'));
      t.fill(t.into(enc, 'Fixed_Encounter'), 'EncounterContent', els);
    }
  });
}

// ---------------------------------------------------------------- drop rules
// A drop rule is a small blueprint class with one function, Evaluate. Ours is made from the game's has_little_buddies_rc
// ("holds amp X": it reads the player's amp choices): same start, then a test on how many amps were taken so far.
// 0 taken = the station after round 1, and so on. mask: bit 0 = after round 1 ... bit 3 = after round 4.
function ruleScript(old, mask) {
  const LEN = old.subarray(351, 434), LESS = old.subarray(434, 492), IFNOT = old.subarray(492, 514), RESULT = old.subarray(870, 889);
  const parts = [Buffer.from(old.subarray(0, 434))], at = (b, i, v) => { b.writeUInt32LE(v, i); return b; };
  let mem = 286;                                                             // jumps count in-memory bytes: a name path is 8 there, 16 on disk
  const add = (b, size) => { parts.push(b); mem += size; };
  const less = (n) => Buffer.concat([LESS.subarray(0, 18), LESS.subarray(18, 23), LEN.subarray(17, 34), Buffer.from([0x1d]), int(n), LESS.subarray(57)]);
  const LESS_SIZE = 34, STEP = LESS_SIZE + 14 + 11 + 5, end = 286 + STATIONS * STEP;
  for (let n = 0; n < STATIONS; n++) {
    const next = mem + STEP, yes = Buffer.from(RESULT); yes[18] = mask & (1 << n) ? 0x27 : 0x28;
    add(less(n + 1), LESS_SIZE); add(at(Buffer.from(IFNOT), 1, next), 14); add(yes, 11); add(Buffer.concat([Buffer.from([0x06]), int(end + 11)]), 5);
  }
  const no = Buffer.from(RESULT); no[18] = 0x28; add(no, 11);
  at(parts[0], 1, mem);                                                      // where a failed cast goes: straight to the return
  add(old.subarray(1036, 1055), 11);
  return { mem, script: Buffer.concat(parts) };
}
function makeRule(file, mask) {
  const f = tables(), ua = f[RULES + RULE + '.uasset'], ue = f[RULES + RULE + '.uexp'], name = file.split('/').pop();
  const SCRIPT = 726, s = ruleScript(ue.subarray(SCRIPT + 8, SCRIPT + 8 + 1055), mask);
  const exp = Buffer.concat([ue.subarray(0, SCRIPT), int(s.mem), int(s.script.length), s.script, ue.subarray(SCRIPT + 8 + 1055)]), dx = exp.length - ue.length;
  const names = []; let p = ua.readUInt32LE(45); const from = p;
  for (let i = 0, n = ua.readUInt32LE(41); i < n; i++) {
    const l = ua.readInt32LE(p), old = ua.toString('latin1', p + 4, p + 3 + l), to = old.replace(RULE, name);
    names.push(old === to ? ua.subarray(p, p + 8 + l) : Buffer.concat([int(to.length + 1), Buffer.from(to + '\0', 'latin1'), int(0)])); p += 8 + l;
  }
  const list = Buffer.concat(names), d = list.length - (p - from), out = Buffer.concat([ua.subarray(0, from), list, ua.subarray(p)]);
  for (const o of OFFSETS) { const v = out.readUInt32LE(o); if (v >= p) out.writeUInt32LE(v + d, o); }
  out.writeUInt32LE(out.length, 24);
  for (let i = 0, e = out.readUInt32LE(61); i < out.readUInt32LE(57); i++, e += 104) {
    if (!i) out.writeBigInt64LE(out.readBigInt64LE(e + 28) + BigInt(dx), e + 28);
    out.writeBigInt64LE(out.readBigInt64LE(e + 36) + BigInt(d + (i ? dx : 0)), e + 36);
  }
  out.writeBigInt64LE(BigInt(out.length + exp.length - 4), 169);
  return [[RULES + name + '.uasset', out], [RULES + name + '.uexp', exp]];
}

// ---------------------------------------------------------------- amps
// The game offers amps whose tags hold the heroic's season tag, drawn by weight without repeats. Planned amps get that
// tag, no unlock, a weight that dwarfs the rest, and a drop rule that is true only at their stations; bans lose the tag;
// the others stay as they are.
// The rule's class has to be one the table already loads, so rules used only by amps this heroic never offers are
// replaced by ours (same path and name). Returns { left: amps for the open slots, files: the rules for the pak }.
function planOf(amps) { const m = new Map(); amps.rounds.forEach((r, i) => r.forEach((k) => { if (k) m.set(k, (m.get(k) || 0) | (1 << i)); })); return m; }
function patchBuffs(t, h, amps) {
  const plan = planOf(amps), masks = [...new Set(plan.values())], ruleOf = new Map(), files = [], busy = new Set();
  const spare = [];
  const tagsOf = (row) => { const a = t.get(row, 'Tags').at, out = []; for (let i = 0, n = t.b.readUInt32LE(a); i < n; i++) out.push(t.name(a + 4 + 8 * i)); return out; };
  const setTags = (row, list) => { const g = t.get(row, 'Tags'), n = int(list.length); t.edit(g.at, g.end, Buffer.concat([n, ...list.map((x) => t.id(x))]), [g.sizeAt]); };
  const best = (row) => { const r = t.each(row, 'RankedTuning'); if (r.length > 1) t.fill(row, 'RankedTuning', [t.b.subarray(r[r.length - 1].at, r[r.length - 1].end)]); };
  let left = 0;
  const done = new Set(), rule = (row) => t.b.readInt32LE(t.get(row, 'DropConditionClass').at);
  if (masks.length) {
    for (const row of t.rows.values()) if (tagsOf(row).includes(h.tag)) busy.add(rule(row));
    for (const row of t.rows.values()) { const c = rule(row); if (c < 0 && !busy.has(c) && !spare.includes(c) && !/lantern_base/.test(t.importPath(c))) spare.push(c); }   // that one is a parent of others
    if (spare.length < masks.length) throw new Error('not enough drop rules for this amp plan');
    masks.forEach((m, i) => { const at = t.importPath(spare[i]); ruleOf.set(m, spare[i]); files.push(...makeRule(at, m)); });
  }
  const out = (key) => { for (const id of catalog.amps[key].rows) { const row = t.rows.get(id), g = tagsOf(row); done.add(id); if (g.includes(h.tag)) setTags(row, g.filter((x) => x !== h.tag)); } };
  plan.forEach((mask, key) => {
    const ids = catalog.amps[key].rows;
    const mag = (id) => { const r = t.each(t.rows.get(id), 'RankedTuning'); return t.b.readFloatLE(t.get(r[r.length - 1], 'Magnitude').at); };
    const own = ids.filter((id) => tagsOf(t.rows.get(id)).includes(h.tag)), from = own.length ? own : ids;
    const id = from.reduce((a, b) => (mag(b) > mag(a) ? b : a));     // this heroic's own version, else the strongest
    out(key);
    const row = t.rows.get(id), g = tagsOf(row), e = t.edits.findIndex((x) => x.at === t.get(row, 'Tags').at);
    if (e >= 0) t.edits.splice(e, 1); else setTags(row, [...g, h.tag]);
    t.edit(t.get(row, 'UnlockedByDefault').flagAt, t.get(row, 'UnlockedByDefault').flagAt + 1, Buffer.from([1]));
    const c = t.get(row, 'DropConditionClass'); t.edit(c.at, c.end, int(ruleOf.get(mask)));
    const w = t.get(row, 'DropWeight'); t.edit(w.at, w.end, flt(1e6));
    if (amps.bestRank) best(row);
  });
  amps.bans.forEach(out);
  for (const [id, row] of t.rows) if (!done.has(id) && tagsOf(row).includes(h.tag)) { left++; if (amps.bestRank) best(row); }
  return { left, files };
}
// How many amps the heroic could still offer: too few and a run could end up with an empty choice.
function checkAmps(cfg) {
  if (!cfg.amps.bans.length) return '';
  if (cfg.amps.rounds.every((r) => r.every(Boolean))) return '';
  for (const h of cfg.heroic ? [heroicOf(cfg.heroic)] : catalog.heroics) {
    const f = tables(), n = patchBuffs(new Table(f[BUFFS + '.uasset'], f[BUFFS + '.uexp']), h, cfg.amps).left;
    if (n < MIN_AMPS) return `Only ${n} amps would be left for the random slots in the ${h.element} heroic. Leave at least ${MIN_AMPS}, or a run can end up with nothing to choose from.`;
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
  if (planOf(a).size || a.bans.length || a.bestRank) { const t = new Table(f[BUFFS + '.uasset'], f[BUFFS + '.uexp']); const p = patchBuffs(t, h, a), o = t.bytes(); files.push([BUFFS + '.uasset', o.ua], [BUFFS + '.uexp', o.ue], ...p.files); }
  return { files, rolled };
}

// ---------------------------------------------------------------- into the game's Paks folder
// The hunt servers only load paks from there (a pak in their private Saved\Paks is ignored). A running server or game
// keeps the paks it started with open, so a file is never changed: each one gets a higher number, and the highest
// number wins. "Off" paks hold the game's own files and cover an older pak that is still open.
const OURS = /^z{16}_HeroicEscalation(Off)?1147_(\d+)_P\.pak$/;
const pakName = (n, off) => `zzzzzzzzzzzzzzzz_HeroicEscalation${off ? 'Off' : ''}1147_${n}_P.pak`;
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
      if (v) { e.loaded = v; note(e); console.log('Heroic Escalation mod: hunt server loaded the pak: ' + v); return; }
    }
    if (--tries > 0) setTimeout(look, every).unref(); else note(e);
  };
  setTimeout(look, every).unref();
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
    if (asked || /Escalation|Gauntlet/i.test(id + ' ' + b.gameType)) {
      following++; const e = { at: new Date().toISOString(), asked: id.slice(0, 120), skipped: asked ? 'the mod is switched off' : 'not a Heroic Escalation' };
      try { place(root, []); } catch (x) { e.error = x.message; } note(e);
    }
    return null;
  }
  const h = heroicOf(cfg.heroic) || asked;
  if (h !== asked) { b.hunts = [h.hunt]; b.playerHuntId = h.player; if (b.gameArgs) b.gameArgs = ''; }
  const key = h.id + JSON.stringify(cfg), again = now && now.key === key, r = build(cfg, h);
  const e = { at: new Date().toISOString(), asked: asked.element, got: h.element, rounds: r.rolled.map((x) => (x ? x.behemoths : [])), amps: planOf(cfg.amps).size, loaded: '' };
  let p = null; const before = now; try { p = place(root, r.files, key); } catch (x) { e.error = x.message; note(e); console.log('Heroic Escalation mod: ' + x.message); return h; }
  if (again && p === before) return h;                                         // the same hunt, already on its way
  e.pak = p ? p.name : ''; note(e); if (r.files.length) follow(root, e);
  const say = r.rolled.map((x, i) => x && `round ${i + 1}: ${x.behemoths.concat(x.modifiers).join(' + ')}`).filter(Boolean);
  console.log(`Heroic Escalation mod: ${h.element} heroic${h !== asked ? ` (asked for ${asked.element})` : ''}; ${say.join('; ') || 'behemoths as rolled by the game'}; ${e.amps} planned amps, ${cfg.amps.bans.length} banned`);
  return h;
}
if (require.main === module) {
  const [mode, root, n, pid] = process.argv.slice(2);
  if (mode === '--tidy-start') spawn(process.execPath, [__filename, '--tidy', root, n, pid], { detached: true, stdio: 'ignore', windowsHide: true, env: process.env }).unref();
  else if (mode === '--tidy') tidy(root, Number(n), Number(pid));
}
module.exports = { join, history, follow, pakVerdict, readLog, engineLogs, load, save, clean, defaults, build, checkAmps, place, start, sweep, tidy, mine, paksDir, makePak, pakName, tables, Table, catalog, ROUND_BEHEMOTHS, ROUND_MODIFIERS, CONFIG };
