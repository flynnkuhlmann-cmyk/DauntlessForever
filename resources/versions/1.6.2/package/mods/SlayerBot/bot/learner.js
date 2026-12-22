// SPDX-License-Identifier: AGPL-3.0-only
// SlayerBot's memory: learns by trial and error (tabular Q-learning) which move pays off in which situation.
// Score of a move = damage dealt - damage taken until the next move. One table per weapon, saved to learned.json.
'use strict';
const MOVES = ['light', 'heavy', 'special', 'dodge-left', 'dodge-right', 'back', 'wait'];
const RATE = 0.1, FUTURE = 0.7, HURT = 20;    // HURT: losing all your health counts like 20 good hits

class Learner {
  constructor(saved, random = Math.random) {
    const ok = saved && saved.v === 1 && saved.tables && typeof saved.tables === 'object';
    this.data = ok ? saved : { v: 1, tables: {} };
    this.random = random;
    this.last = null;
  }
  table(weapon) {
    const t = this.data.tables;
    return t[weapon] || (t[weapon] = { moves: 0, hit: 0, q: {} });
  }
  // [value, times tried] of a move. Unknown moves start near zero, plain attacks a little ahead.
  cell(t, s, m) {
    const row = t.q[s] || (t.q[s] = {});
    return row[m] || (row[m] = [m === 'light' ? 0.5 : m === 'heavy' ? 0.4 : 0, 0]);
  }
  best(t, s, moves) { return moves.reduce((a, b) => (this.cell(t, s, b)[0] > this.cell(t, s, a)[0] ? b : a)); }

  // Every update: add up each health drop as it happens, so healing in between cannot hide the damage
  watch(target, bossHp, hp) {
    const l = this.last;
    if (!l || l.target !== target || bossHp === null || hp === null) return;
    l.dealt += Math.max(0, l.bossHp - bossHp); l.taken += Math.max(0, l.hp - hp);
    l.bossHp = bossHp; l.hp = hp;
  }

  // Score the previous move, then choose the next one. o = { weapon, situation, target, bossHp, hp (0..1) }
  choose(o, moves, now) {
    const t = this.table(o.weapon), l = this.last;
    const best = this.best(t, o.situation, moves);
    if (l && l.weapon === o.weapon && l.target === o.target && now - l.now < 4000) this.score(this.cell(t, o.situation, best)[0]);
    const tried = moves.reduce((n, m) => n + this.cell(t, o.situation, m)[1], 0);
    const curious = 0.04 + 0.3 / (1 + tried / 40);      // tries new things often at first, rarely later
    const move = this.random() < curious ? moves[Math.floor(this.random() * moves.length)] : this.best(t, o.situation, moves);
    this.last = { ...o, move, now, dealt: 0, taken: 0 };
    return move;
  }
  score(next) {
    const l = this.last; if (!l) return;
    const t = this.table(l.weapon), { dealt, taken } = l;
    if (dealt > 0) t.hit = t.hit ? t.hit + (dealt - t.hit) * 0.02 : dealt;     // a typical hit counts as 1
    const reward = (t.hit ? Math.min(dealt / t.hit, 5) : 0) - taken * HURT;
    const c = this.cell(t, l.situation, l.move);
    c[1]++; t.moves++;
    c[0] = Math.round((c[0] + (reward + FUTURE * next - c[0]) * Math.max(RATE, 1 / (c[1] + 1))) * 1e4) / 1e4;
    this.last = null;
  }
}
module.exports = { Learner, MOVES };
