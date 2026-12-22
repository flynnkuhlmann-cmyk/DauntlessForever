// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const test = require('node:test'), assert = require('node:assert');
const { Brain } = require('./brain'), { Learner } = require('./learner');
const cfg = require('../bot-config.json');
const ALL = new Set(['forward', 'back', 'left', 'right', 'dodge', 'light', 'heavy', 'special']);
const rng = (a) => () => { a = (a + 0x6D2B79F5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };

// A standing fight, one minute. dmg = what each button does; punish = heavy gets you hit back.
function minute(learner, { dmg, punish = 0, weapon = 1 }) {
  const b = new Brain(cfg, ALL, learner);
  let hp = 1e6, me = 1000, was = [], dealt = 0, taken = 0;
  for (let t = 0; t < 60000; t += 100) {
    const h = b.step({ weapon, me: { x: 0, y: 0, z: 0, hp: me, max: 1000 }, view: { yaw: 0, pitch: -8 }, behemoths: [{ id: 'b', x: 300, y: 0, z: 0, yaw: 180, hp, max: 1e6 }] }, t).hold;
    for (const k of h) if (!was.includes(k) && dmg[k]) { hp -= dmg[k]; dealt += dmg[k]; if (k === 'heavy') { me -= punish; taken += punish; } }
    me = Math.min(1000, me + 10); was = h;
  }
  return { dealt, taken };
}
const avg = (f, n) => { let s = 0; for (let i = 0; i < n; i++) s += f(); return s / n; };

test('gets better with practice, on several random runs', () => {
  for (let seed = 1; seed <= 8; seed++) {
    const l = new Learner(null, rng(seed)), w = { dmg: { light: 20, heavy: 30, special: 120 } };
    const first = minute(l, w).dealt;
    for (let i = 0; i < 20; i++) minute(l, w);
    const later = avg(() => minute(l, w).dealt, 5), fixed = minute(null, w).dealt;
    assert.ok(later > first * 1.2 && later > fixed * 1.5, `seed ${seed}: first ${first}, later ${later}, fixed combo ${fixed}`);
  }
});
test('stops using a move that gets it hurt', () => {
  for (let seed = 1; seed <= 8; seed++) {
    const l = new Learner(null, rng(seed)), w = { dmg: { light: 20, heavy: 40, special: 10 }, punish: 100 };
    for (let i = 0; i < 20; i++) minute(l, w);
    const taken = avg(() => minute(l, w).taken, 5), fixed = minute(null, w).taken;
    assert.ok(taken < fixed * 0.5, `seed ${seed}: ${taken} vs fixed combo ${fixed}`);
  }
});
test('remembers after a restart, separately per weapon', () => {
  const l = new Learner(null, rng(1));
  minute(l, { dmg: { light: 20 }, weapon: 3 });
  const again = new Learner(JSON.parse(JSON.stringify(l.data)));
  assert.deepEqual(again.data, l.data);
  assert.deepEqual(Object.keys(again.data.tables), ['3']);
  assert.ok(again.table(3).moves > 50);
  assert.deepEqual(new Learner('rubbish').data.tables, {});
});
test('dying counts against the last move', () => {
  const l = new Learner(null, () => 0.99), b = new Brain(cfg, ALL, l);
  const s = (hp) => ({ weapon: 1, me: { x: 0, y: 0, z: 0, hp, max: 1000 }, view: { yaw: 0, pitch: -8 }, behemoths: [{ id: 'b', x: 300, y: 0, z: 0, yaw: 180, hp: 9, max: 9 }] });
  b.step(s(1000), 0); b.step(s(0), 100);
  assert.ok(Object.values(Object.values(l.table(1).q)[0]).some((c) => c[0] < -5));
});
