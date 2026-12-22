// SPDX-License-Identifier: AGPL-3.0-only
// Which key does what: bot-config.json first, then the game's own bindings (slayerbot-keys.json), then a safe default.
'use strict';
// Unreal key name -> Windows virtual key code. LMB / RMB / ... are 1-6, as in Windows.
const VK = {
  LeftMouseButton: 1, RightMouseButton: 2, MiddleMouseButton: 4, ThumbMouseButton: 5, ThumbMouseButton2: 6,
  BackSpace: 8, Tab: 9, Enter: 13, CapsLock: 20, Escape: 27, SpaceBar: 32, Left: 37, Up: 38, Right: 39, Down: 40,
  LeftShift: 160, RightShift: 161, LeftControl: 162, RightControl: 163, LeftAlt: 164, RightAlt: 165,
  Semicolon: 186, Equals: 187, Comma: 188, Hyphen: 189, Period: 190, Slash: 191, Tilde: 192,
  LeftBracket: 219, Backslash: 220, RightBracket: 221, Apostrophe: 222,
};
for (let i = 0; i < 26; i++) VK[String.fromCharCode(65 + i)] = 65 + i;
['Zero', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'].forEach((n, i) => { VK[n] = 48 + i; });
for (let i = 1; i <= 12; i++) VK['F' + i] = 111 + i;

// "Dodge", "Primary Attack" and "Special Action" are the game's own action names; the rest are matched by wording.
const ACTIONS = {
  dodge: [/^dodge$/i], sprint: [/^sprint/i], jump: [/^jump/i],
  light: [/^primary ?attack$/i], heavy: [/^secondary ?attack$/i, /^heavy ?attack$/i], special: [/^special ?action$/i],
  flask: [/flask/i, /potion/i, /^heal/i],
};
const AXES = { forward: [/forward/i, 1], back: [/forward/i, -1], right: [/right/i, 1], left: [/right/i, -1] };
const FALLBACK = { forward: 'W', back: 'S', left: 'A', right: 'D', light: 'LeftMouseButton', heavy: 'RightMouseButton' };

function resolveKeys(own, bindings) {
  const keys = {}, from = {};
  const list = (bindings || []).filter((b) => VK[b.key]);
  const set = (a, key, why) => { if (!keys[a] && VK[key]) { keys[a] = VK[key]; from[a] = `${key} (${why})`; } };
  for (const [a, k] of Object.entries(own || {})) {
    if (k && !VK[k]) throw new Error(`bot-config.json: "${k}" is not a key name for "${a}". Examples: Q, SpaceBar, LeftShift, One, RightMouseButton`);
    if (k) set(a, k, 'your setting');
  }
  for (const [a, res] of Object.entries(ACTIONS)) for (const re of res) for (const b of list) if (b.scale === null && re.test(b.name)) set(a, b.key, 'game');
  for (const [a, [re, sign]] of Object.entries(AXES)) for (const b of list) if (/move/i.test(b.name) && re.test(b.name) && b.scale * sign > 0) set(a, b.key, 'game');
  for (const [a, k] of Object.entries(FALLBACK)) set(a, k, 'default');
  const missing = [...Object.keys(ACTIONS), ...Object.keys(AXES)].filter((a) => !keys[a]);
  return { keys, from, missing };
}
module.exports = { resolveKeys, VK };
