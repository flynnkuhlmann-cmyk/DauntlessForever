# Trials mod (Dauntless 1.14.7)

- **Pick the behemoth** of the Normal and the Dauntless Trial: any of 87, not only the 22 of the Trials rotation.
- **Pick the modifiers:** keep this week's, or choose up to four, with or without self-revives.

Confirmed in a running game: the mod works and loads the picked behemoth. Known: with Agarus, the behemoth picture in the
top right stayed empty (cause not found yet; the game's own data for it looks complete).

## Use

1. Keep this whole folder together and double-click `TRIALS.bat`. A page opens in your browser.
2. If the page says "Keep my server files" is off, press **Turn it on**. While it is off, the launcher takes the mod out
   again every time it starts.
3. Choose, press **Save**. The first time, close the game and press Play again.
4. Start this week's Trial, on the difficulty you made choices for.

Later changes count from the next Trial, without a restart. **Remove mod** on the page, or `UNINSTALL.bat` (close the game
first), takes everything out again. Do that before running the launcher's set-up or repair for 1.14.7.

**Last Trial** on the page says whether the hunt server loaded your choices. **Make a report** writes `TRIALS REPORT.txt`
into this folder (your Windows user name is cut out).

## Good to know

- The Trials screen in Ramsgate still shows this week's behemoth and modifiers.
- It works for Trials your own PC hosts, for everyone in them. Infinite and other people's hosts are not affected.
- A behemoth picked here wins over the launcher's "Trial boss" Game Rule.
- Behemoths outside the "Trials" tab were never made for this arena. Escalation bosses are the most likely to misbehave.
- Some modifiers need a certain kind of behemoth and do nothing with others. "Extra behemoths" are unfinished in the game.
- During a Trial there is a `zzzzzzzzzzzzzzzz_Trials1147_..._P.pak` in the game's `Archon\Content\Paks`. It goes away two
  minutes after the hunt or when the game closes. If one is ever left, the next Play or `UNINSTALL.bat` takes it out.

## How it works

`picker.cjs` copies `files/` to `data\trials1147` in the 1.14.7 server files and adds two lines to
`backend\recorder-1147.js`. When a Trial starts, `trials1147.js` changes the behemoth (`MonsterClass`) in the hunt server's
address and writes a small pak with that Trial's behemoth and modifiers to the game's `Archon\Content\Paks`. No file of the
game is changed. The Heroic Escalation mod works the same way with files of its own; both can be installed.

`files/tables.bin` holds the two unmodified 1.14.7 tables the paks are made from (`arena_hard_matchmaker_hunts_new`,
`arena_elite_matchmaker_hunts_new`). `files/catalog.json` holds names and texts read from the game; `icons/` holds the
behemoth pictures of the settings page. All of these belong to the game's owners. The code is AGPL-3.0-only, like the rest
of Dauntless Forever.
