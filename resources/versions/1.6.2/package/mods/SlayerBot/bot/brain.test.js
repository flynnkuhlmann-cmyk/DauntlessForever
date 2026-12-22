// SPDX-License-Identifier: AGPL-3.0-only
// node --test brain.test.js   A tiny pretend fight: no game needed.
'use strict';
const test = require('node:test'), assert = require('node:assert');
const { Brain, norm } = require('./brain');
const { resolveKeys, VK } = require('./keys');
const { Learner } = require('./learner');
const cfg = require('../bot-config.json');
const ALL = new Set(['forward', 'back', 'left', 'right', 'dodge', 'sprint', 'jump', 'light', 'heavy', 'special', 'flask']);

function fight({ sens = 0.05, lag = 1, start = [6000, 3000], charge = false, ms = 60000, wall = null, learner = null } = {}) {
  const b = new Brain(cfg, ALL, learner);
  const me = { x: 0, y: 0, z: 0, yaw: 0, hp: 1000, max: 1000 }, boss = { id: 'b', x: start[0], y: start[1], z: 0, yaw: 0, hp: 3000, max: 3000 };
  const view = { yaw: 120, pitch: 20 }, seen = [], log = { modes: new Set(), hits: 0, dodges: 0, drinks: 0, reached: null };
  let was = new Set(), quake = 0;
  for (let t = 0; t < ms && boss.hp > 0 && me.hp > 0; t += 100) {
    seen.push(JSON.parse(JSON.stringify({ me, view, behemoths: [boss] })));
    const a = b.step(seen[Math.max(0, seen.length - 1 - lag)], t), h = new Set(a.hold);
    log.modes.add(a.mode);
    view.yaw = norm(view.yaw + a.dx * sens); view.pitch -= a.dy * sens;
    const v = h.has('sprint') ? 75 : 50, r = view.yaw * Math.PI / 180;
    const f = (h.has('forward') ? 1 : 0) - (h.has('back') ? 1 : 0), s = (h.has('right') ? 1 : 0) - (h.has('left') ? 1 : 0);
    const nx = me.x + v * (f * Math.cos(r) - s * Math.sin(r)), ny = me.y + v * (f * Math.sin(r) + s * Math.cos(r));
    if (!wall || !wall(nx, ny)) { me.x = nx; me.y = ny; }
    const d = Math.hypot(boss.x - me.x, boss.y - me.y);
    const off = Math.abs(norm(Math.atan2(boss.y - me.y, boss.x - me.x) * 180 / Math.PI - view.yaw));
    if (d < 500 && log.reached === null) log.reached = t;
    const press = (k) => h.has(k) && !was.has(k);
    if (press('dodge')) { log.dodges++; quake = t + 500; }
    if (press('flask')) { log.drinks++; me.hp = Math.min(1000, me.hp + 500); }
    if ((press('light') || press('heavy')) && d < 600 && off < 45) { boss.hp -= 50; log.hits++; }
    if (charge && t % 4000 >= 3000 && d > 150) { boss.x += (me.x - boss.x) / d * 150; boss.y += (me.y - boss.y) / d * 150; }
    if (charge && t % 4000 === 3800 && d < 400 && t > quake) me.hp -= 200;
    was = h;
  }
  return { ...log, boss, me, degPerPx: b.degPerPx };
}

for (const sens of [0.01, 0.05, 0.2]) for (const lag of [0, 1, 2]) {
  test(`finds and beats a behemoth (sensitivity ${sens}, ${lag * 100} ms behind)`, () => {
    const r = fight({ sens, lag });
    assert.ok(r.boss.hp <= 0, JSON.stringify(r));
  });
}
test('survives a charging behemoth: dodges, and still wins', () => {
  const r = fight({ charge: true });
  assert.ok(r.boss.hp <= 0 && r.me.hp > 0 && r.dodges > 0, JSON.stringify(r));
});
test('still wins while learning, from zero experience', () => {
  let n = 0;
  for (let i = 0; i < 20; i++) if (fight({ charge: true, ms: 120000, learner: new Learner(null) }).boss.hp <= 0) n++;
  assert.ok(n >= 16, `${n} of 20`);
});
test('gets around a wall', () => {
  const r = fight({ start: [6000, 0], wall: (x, y) => x > 2000 && x < 2300 && Math.abs(y) < 250 });
  assert.ok(r.boss.hp <= 0, JSON.stringify(r));
});
const S = (o = {}) => ({ me: { x: 0, y: 0, z: 0, hp: 1000, max: 1000, ...o.me }, view: { yaw: 0, pitch: -8 }, behemoths: o.b || [{ id: 'b', x: 300, y: 0, z: 0, hp: 9, max: 9 }] });
test('drinks when low', () => {
  const b = new Brain(cfg, ALL), out = [];
  for (let t = 0; t < 1000; t += 100) out.push(...b.step(S({ me: { hp: 200 } }), t).hold);
  assert.ok(out.includes('flask'));
});
test('never holds anything when down, in town, or without news', () => {
  const b = new Brain(cfg, ALL);
  for (const s of [null, { me: null, view: null, behemoths: [] }, S({ me: { hp: 0 } }), S({ b: [] }), S({ b: [{ id: 'x', x: 9, y: 9, z: 0, hp: 0, max: 9 }] })])
    assert.deepEqual(b.step(s, 0).hold, []);
});
test('works when health cannot be read', () => {
  assert.deepEqual(new Brain(cfg, ALL).step(S({ me: { hp: null, max: null }, b: [{ id: 'b', x: 300, y: 0, z: 0, hp: null, max: null }] }), 5000).hold, ['light']);
});
test('keys: own setting, then the game, then default', () => {
  const g = [{ name: 'Dodge', key: 'LeftControl', scale: null }, { name: 'Primary Attack', key: 'Gamepad_X', scale: null },
    { name: 'Primary Attack', key: 'LeftMouseButton', scale: null }, { name: 'MoveForward', key: 'E', scale: 1 }, { name: 'MoveForward', key: 'D', scale: -1 }];
  const r = resolveKeys({ flask: 'Q', light: null }, g);
  assert.deepEqual([r.keys.dodge, r.keys.light, r.keys.forward, r.keys.back, r.keys.flask, r.keys.left], [VK.LeftControl, 1, VK.E, VK.D, VK.Q, VK.A]);
  assert.ok(r.missing.includes('sprint'));
  assert.throws(() => resolveKeys({ dodge: 'Spacebarr' }, []));
});
