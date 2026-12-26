# Heroic Escalation mod (Dauntless 1.14.7)

- **Pick the heroic:** queue for any Heroic Escalation and land in Shock, Blaze, Umbral, Terra, Frost or Radiant.
- **Pick the behemoths:** one in rounds 1 and 3, two in rounds 2 and 4 (as in the game), the modifiers they share, and the boss of the last round.
- **Pick the amps:** set what the station after each round offers. Fill all three slots, or one and leave the rest random. Any season's amps; ban others; always the best rank.

Confirmed in a running game: the heroic, the behemoths and the amps. Not yet: the behemoth icons of rounds 1-4 on the
results screen (empty before; fixed from how the game's code fills them).

## Use

1. Keep this whole folder together and double-click `HEROIC ESCALATION.bat`. A page opens in your browser.
2. If the page says "Keep my server files" is off, press **Turn it on**. It is the switch in the launcher's Settings.
   While it is off, the launcher takes the mod out again every time it starts.
3. Choose, press **Save**. The first time, close the game and press Play again.
4. Queue for whichever Heroic Escalation the game offers.

Later changes count from the next heroic you queue for, without a restart. **Remove mod** on the page, or `UNINSTALL.bat`
(close the game first), takes everything out again.
Do that before running the launcher's set-up or repair for 1.14.7. Turn "Keep my server files" off when you want
launcher updates again, then press Save here once more.

## Did it work?

Open the page again after a hunt. **Last hunt** says whether the hunt server loaded your behemoths and amps, and a
yellow box says when the launcher took the mod out. **Make a report** writes `HEROIC REPORT.txt` into this folder
(your Windows user name is cut out).

## Good to know

- During a hunt there is a `zzzzzzzzzzzzzzzz_HeroicEscalation1147_..._P.pak` in the game's `Archon\Content\Paks`. It goes
  away two minutes after the hunt or when the game closes. If one is ever left, the next Play or `UNINSTALL.bat` takes it out.
- It works for hunts your own PC hosts, for everyone in them. Infinite and other people's hosts are not affected.
- Easy and Hard escalations stay as they were.
- The boss round still needs threat level 80.
- Escalation bosses in rounds 1-4, or in another heroic's arena, are allowed but the game never does that itself.
- Amps that need something (a lantern, a squad, another amp) are offered without it, but may then do nothing.
- A station is counted by how many amps you took before it. Skip one, and the next offers what the skipped one would have.
- An amp in one of your slots shows up only there, not in random slots elsewhere. Most amps can be taken once, so one
  you already hold is replaced by a random one.
- If you unlocked a fourth choice, it is always random.

## How it works

`picker.cjs` copies `files/` to `data\heroic1147` in the 1.14.7 server files and adds two lines to
`backend\recorder-1147.js`. On a heroic queue, `heroic1147.js` changes the requested hunt and writes a small pak to the
game's `Archon\Content\Paks`, the only place the hunt servers load paks from. No file of the game is changed. Open paks
cannot be replaced, so each hunt gets a higher number, and the highest wins. When an older one is still open and the next
escalation is not a modded one, an "Off" pak with the game's own tables covers it.

`files/tables.bin` holds two unmodified 1.14.7 data tables (`escalation_mode_specs`, `escalation_buffs`) and the amps' drop rules
that the paks are made from. Planned amps get a drop rule (made from `has_little_buddies_rc`) that reads how many amps the player
has taken; it replaces rules used only by amps the chosen heroic never offers. `files/catalog.json` holds names and texts read from the game; `icons/` holds the behemoth pictures of the
settings page. All of these belong to the game's owners. The code is
AGPL-3.0-only, like the rest of Dauntless Forever.
