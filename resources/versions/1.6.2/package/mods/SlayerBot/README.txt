SlayerBot - an AI that plays Dauntless 1.6.2 for you (experimental)
====================================================================

It fights: turns to the nearest behemoth, runs to it, attacks in combos, dodges when it is charged or hit, goes
around obstacles, and drinks a flask when low. You still pick the hunt, travel and loot yourself. 

LEARNING
  Chasing, healing and emergency dodges are fixed rules. Up close it learns by trial and error: it tries moves
  (attacks, dodges, stepping back, waiting), and scores each one: damage dealt minus damage taken. Early on it
  experiments a lot and will look clumsy. It remembers per weapon, in learned.json in this folder. Delete that
  file to start over; copy it to keep a backup. "learn": false in bot-config.json = fixed combo instead.
  Learn solo: it would take credit for a friend's damage. It cannot see WHICH attack a behemoth is doing.

Tested against a pretend fight only. Not yet tried in the real game, so expect to adjust bot-config.json.

START
  1. Launcher > Mods > 1.6.2: turn mods on, get UE4SS, tick "Slayer Bot".
     (Not in the list? Copy this whole SlayerBot folder into ...\Archon\Binaries\Win64\ue4ss\Mods first.)
  2. Press Play and get into a hunt.
  3. Run start-bot.bat in this folder (...\ue4ss\Mods\SlayerBot). Leave its window open.
  4. Click back into the game and press F9.
  F9 = bot on / off        F10 = quit the bot
  It lets go of every key when you press F9 or F10, or alt-tab.

KEYS
  The bot reads your key bindings from the game and prints them when you press F9. If it says "No key known for:
  dodge" (or flask, ...), or one is wrong, look it up in the game's controls menu and set it in bot-config.json,
  for example   "flask": "Q"   Names: A-Z, One, Two, SpaceBar, LeftShift, LeftControl, LeftMouseButton, F1.
  Press F9 off, close the bot, and start it again after a change.

SETTINGS (bot-config.json)
  combo         (only with learning off) what to press in a fight: press (light, heavy, special), ms held, wait before the next one.
                Change this for your weapon. The default suits melee weapons.
  attackRange   how close to get, in centimetres. Swings in the air = lower it. Ranged weapon = try 1200.
  healBelow     drink below this much health (0.45 = 45%).
  invertY       true if your mouse is inverted.
  explore       true = run around when no behemoth is in sight. Off by default, so it stands still in Ramsgate.

IT DOES NOT WORK?
  "no news from the mod"   the mod is not running: check that mods are on, and look for [SlayerBot] in UE4SS.log.
  "no behemoth in sight"   get closer, or turn explore on.
  Nothing is pressed       if the game runs as administrator, start-bot.bat must too.

Use it in your own solo games. Please keep it out of games with other people unless they agree.

AGPL-3.0-only. No network, nothing is installed. Test: node --test bot\brain.test.js bot\learner.test.js

SAY THANKS (separate from the bot)
  Run say-thanks.bat, then press F11 in the game: it says "Thank you. You have a big heart" in chat.
  Change the text in say-thanks.bat. If chat does not open with Enter in your game, add its key code at the end of
  the powershell line, for example  -ChatKey 84  for T.
