ShieldWatch (Dauntless 1.14.7, UE4SS Lua mod) - TEST BUILD, LOG ONLY
====================================================================

Changes nothing in the game. It writes down how shields work in a trial (which effects give them, their stack
limits, how much shield you have), so "full shield stacks at the start of a trial" can be built next.
Not part of the launcher's bundled mods: you put it in by hand.

INSTALL
  1. Launcher, 1.14.7, Mods page: "Get UE4SS" (once), then Modded mode: On,
     and "Also run mods on my servers": On   <- needed: the server copy is the one that decides shields.
  2. "Open the mods folder" and copy this whole ShieldWatch folder into it
     (so you get ...\ue4ss\Mods\ShieldWatch\Scripts\main.lua).
  3. Back on the Mods page, switch ShieldWatch on.

THE TEST RUN (one trial, solo is fine)
  Wear: the Conservation cell, a Frostwulf weapon, Skarn's Defiance lantern, and the Skarn weapon unique if you
  have it. In the game window, F8 writes a MARK line into the log: press it right before each step.
    1. In Ramsgate: stand still a few seconds.
    2. Start the trial. On the start platform, BEFORE using anything: wait 5 s.
    3. On the platform: F8, use the lantern (Frostwulf geyser + Skarn lantern), walk through the geyser.
       F8, use it again once it is back. F8, sprint and stop (Conservation).
    4. Drop down and fight normally for a minute or two, using the lantern whenever it is up,
       until the shield stops going up.
    5. Finish or leave the trial.
  Write down roughly what you did and what the shield number showed (e.g. "600 after the 5th geyser").

WHAT TO SEND
  From the 1.14.7 package folder (the launcher's server files), the logs folder:
    shieldwatch-game.log
    shieldwatch-server-<number>.log   (one per server copy; send all of them)
  If they are not there, look in ...\ue4ss\Mods\ShieldWatch\ instead.
  Also useful: ...\ue4ss\UE4SS.log (lines starting [ShieldWatch], in case the mod could not start).

TURN IT OFF afterwards on the Mods page (it writes a line for every effect change).
