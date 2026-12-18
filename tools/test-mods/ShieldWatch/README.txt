ShieldWatch v11 (Dauntless 1.14.7, UE4SS Lua mod) - TEST BUILD, LOG ONLY
========================================================================

Changes nothing in the game. Writes every shield the game gives into UE4SS.log (lines starting with [ShieldWatch]):
the amount, its source tag and its limit, and how much was really added. v11 is only the shield hooks; the parts of
v10 that crashed the game mid-trial are gone. No keys to press.

INSTALL
  1. Launcher, 1.14.7, Mods page: Modded mode On, and "Also run mods on my servers" On.
  2. Replace ...\ue4ss\Mods\ShieldWatch\Scripts\main.lua with this one.
  3. Switch it on: in ...\ue4ss\Mods\mods.txt set the line to   ShieldWatch : 1

THE TEST RUN
  Wear Bastion (and your usual shield build), play a trial, and send ...\ue4ss\UE4SS.log afterwards.

TURN IT OFF afterwards: in mods.txt set   ShieldWatch : 0
