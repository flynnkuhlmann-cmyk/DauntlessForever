// SPDX-License-Identifier: AGPL-3.0-only
// SlayerBot's decisions. No files, no keys: step(state, now) takes what the mod saw and returns
//   { hold: [action, ...], dx, dy, mode }   actions held right now, and how far to move the mouse
// so it can be tested without the game (test\brain.test.js).
'use strict';
const norm = (a) => { a = (a + 180) % 360; return (a < 0 ? a + 360 : a) - 180; };
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

const DEFAULTS = {
  attackRange: 450, sprintRange: 1500, healBelow: 0.45, flaskCooldownMs: 6000, invertY: false, explore: false,
  chargeSpeed: 900, chargeRange: 1600, dodgeCooldownMs: 900,
  combo: [{ press: 'light', ms: 80, wait: 420 }],
};

class Brain {
  constructor(config, available) {
    this.c = { ...DEFAULTS, ...config };
    this.can = (a) => !available || available.has(a);
    this.degPerPx = 0.08;               // mouse sensitivity: a first guess, learned while turning
    this.reset();
  }
  reset() {
    this.prev = null; this.target = null; this.busy = null;
    this.combo = 0; this.nextHit = 0; this.lastDodge = -1e9; this.lastFlask = -1e9;
    this.cal = { px: 0, deg: 0 }; this.still = null; this.side = 1; this.tries = 0; this.lastStuck = -1e9;
  }

  // Compare how far the camera turned with how far the mouse was moved
  learn(view) {
    if (this.prev && this.prev.view) {
      this.cal.deg += norm(view.yaw - this.prev.view.yaw);
      this.cal.px += this.prev.dx;
      if (Math.abs(this.cal.px) > 250) {
        const k = this.cal.deg / this.cal.px;
        if (k > 0.002 && k < 2) this.degPerPx += (k - this.degPerPx) * 0.5;
        this.cal = { px: 0, deg: 0 };
      }
    }
  }

  // Do one thing for ms (a dodge, a drink), then carry on
  start(mode, hold, ms, now) { this.busy = { mode, hold, until: now + ms }; }

  pick(s) {
    const alive = s.behemoths.filter((b) => b.hp === null || b.hp > 0);
    const old = alive.find((b) => b.id === this.target);
    const near = alive.sort((a, b) => dist(a, s.me) - dist(b, s.me))[0];
    // stay on the same behemoth unless another one is much closer
    const t = old && near && dist(near, s.me) > dist(old, s.me) * 0.5 ? old : near;
    this.target = t ? t.id : null;
    return t || null;
  }

  step(s, now) {
    const idle = (mode) => { this.prev = null; this.busy = null; return { hold: [], dx: 0, dy: 0, mode }; };
    if (!s || !s.me || !s.view) return idle('waiting for the game');
    if (s.me.hp !== null && s.me.hp <= 0) return idle('down');
    this.learn(s.view);

    const c = this.c, me = s.me, t = this.pick(s), p = this.prev;
    const dt = p ? Math.max(now - p.now, 1) / 1000 : 0;
    const finish = (mode, hold, wantYaw) => {
      let dx = 0, dy = 0;
      if (wantYaw !== null) {
        const err = norm(wantYaw - s.view.yaw);
        if (Math.abs(err) > 2) dx = Math.round(clamp(err * 0.4 / this.degPerPx, -600, 600));
      }
      if (s.view.pitch !== null) {
        const err = norm(-8 - s.view.pitch);        // look slightly down
        if (Math.abs(err) > 6) dy = Math.round(clamp(-err * 0.2 / this.degPerPx, -150, 150)) * (c.invertY ? -1 : 1);
      }
      this.prev = { now, view: s.view, me, dx, target: t };
      return { hold: hold.filter(this.can), dx, dy, mode };
    };
    if (!t) {
      if (!c.explore) { this.busy = null; return finish('no behemoth in sight', [], null); }
      if ((this.busy && now < this.busy.until) || this.unstick(me, now)) return finish(this.busy.mode, this.busy.hold, s.view.yaw + 20);
      return finish('exploring', ['forward'], null);
    }

    const d = dist(t, me), yaw = Math.atan2(t.y - me.y, t.x - me.x) * 180 / Math.PI;
    const off = Math.abs(norm(yaw - s.view.yaw));
    const same = p && p.target && p.target.id === t.id ? p.target : null;
    const hurt = p && me.hp !== null && p.me.hp !== null && me.max && p.me.hp - me.hp > me.max * 0.03;
    // how fast the behemoth itself moves towards where I stand (my own running does not count)
    const closing = same && dt < 0.6 ? (dist(same, me) - d) / dt : 0;

    // 1. get out of the way
    const danger = hurt || (closing > c.chargeSpeed && d < c.chargeRange);
    const drinking = this.busy && this.busy.mode === 'healing';
    if (danger && !drinking && this.can('dodge') && now - this.lastDodge > c.dodgeCooldownMs) {
      this.lastDodge = now; this.side = -this.side;
      this.nextHit = now + 500;
      this.start('dodging', [this.side > 0 ? 'right' : 'left', 'dodge'], 150, now);
    }
    if (this.busy && now < this.busy.until) return finish(this.busy.mode, this.busy.hold, yaw);
    this.busy = null;

    // 2. drink when low (move away first if it is close)
    const low = me.hp !== null && me.max && me.hp / me.max < c.healBelow;
    if (low && this.can('flask') && now - this.lastFlask > c.flaskCooldownMs) {
      if (d < c.attackRange * 2 && now - this.lastDodge > c.dodgeCooldownMs && this.can('dodge')) {
        this.lastDodge = now;
        this.start('backing off', ['back', 'dodge'], 150, now);
        return finish('backing off', this.busy.hold, yaw);
      }
      this.lastFlask = now; this.nextHit = now + 1800;
      this.start('healing', ['flask'], 150, now);
      return finish('healing', this.busy.hold, yaw);
    }

    // 3. run to it
    if (d > c.attackRange) {
      this.combo = 0;
      const hold = off < 50 ? ['forward'] : [];
      if (hold.length && d > c.sprintRange) hold.push('sprint');
      if (!hold.length) this.still = null;
      else if (this.unstick(me, now)) return finish(this.busy.mode, this.busy.hold, yaw);
      return finish('chasing', hold, yaw);
    }

    // 4. hit it
    this.still = null;
    if (off < 35 && now >= this.nextHit && c.combo.length) {
      const h = c.combo[this.combo++ % c.combo.length];
      this.nextHit = now + h.ms + h.wait;
      this.start('attacking', [h.press], h.ms, now);
      return finish('attacking', this.busy.hold, yaw);
    }
    return finish('attacking', [], yaw);
  }

  // Running but not moving: jump and go sideways. Each try in a row goes the other way, for twice as long.
  unstick(me, now) {
    const w = this.still;
    if (!w || dist(w, me) > 120) { this.still = { x: me.x, y: me.y, since: now }; return false; }
    if (now - w.since < 1000) return false;
    this.still = null;
    this.tries = now - this.lastStuck < 8000 ? Math.min(this.tries + 1, 4) : 0;
    this.side = -this.side;
    const ms = 700 * 2 ** this.tries;
    this.lastStuck = now + ms;
    this.start('going around something', [this.side > 0 ? 'right' : 'left', 'jump'], ms, now);
    return true;
  }
}
module.exports = { Brain, norm };
