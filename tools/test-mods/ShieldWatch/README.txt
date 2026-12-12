ShieldWatch (Dauntless 1.14.7, UE4SS Lua mod) - TEST BUILD, LOG ONLY
====================================================================

Changes nothing in the game. It writes down how shields work in a trial (which effects give them, their stack
limits, how much shield you have), so "full shield stacks at the start of a trial" can be built next.
Not part of the launcher's bundled mods: you put it in by hand. No keys to press.

INSTALL
  1. Launcher, 1.14.7, Mods page: "Get UE4SS" (once), then Modded mode: On,
     and "Also run mods on my servers": On   <- needed: the server copy is the one that decides shields.
  2. "Open the mods folder" and copy this whole ShieldWatch folder into it
     (so you get ...\ue4ss\Mods\ShieldWatch\Scripts\main.lua).
  3. Back on the Mods page, switch ShieldWatch on.

THE TEST RUN (one trial, solo is fine)
  Wear the Conservation cell, Skarn's Defiance (lantern) and a Frostwulf weapon (its unique effect).
  Then just play one trial as you normally would when stacking shield for Galvanized:
  use the lantern on the start platform and keep stacking in the fight until the shield stops going up.

WHAT TO SEND
  From the 1.14.7 package folder (the launcher's server files), the logs folder:
    shieldwatch-game.log
    shieldwatch-server-<number>.log   (send all of them)
  If they are not there, look in ...\ue4ss\Mods\ShieldWatch\ instead.
  If neither has them: ...\ue4ss\UE4SS.log.

TURN IT OFF afterwards on the Mods page (it writes a line for every effect change).
