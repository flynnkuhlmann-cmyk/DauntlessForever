TrialShield 1.0 (Dauntless 1.14.7, UE4SS mod)
=============================================

In a trial you start with your shield already stacked, so Galvanized works right away. On the start platform you
get the full shield of each of these that you wear, and it is topped up again when the fight starts:

  Skarn's Defiance (lantern)   600
  Frostwulf weapon unique      600   (or less, see settings.txt)
  Conservation cell            500
  Bastion omnicell             500

Gear you do not wear gives nothing. Nothing to press: the lantern is there the moment you land, the cell and
weapon effects about 3 seconds later. Every source stays at its normal limit, so using the lantern, the cell or
the weapon on the platform gives no extra shield. All four worn: 2200.

SETTINGS
  settings.txt:  start_shield = 1350, 1475, 1600 or 1700
  That is Skarn lantern + Conservation cell + 2, 3, 4 or all Frostwulf geysers. Bastion adds its 500 on top.
  Change it, save, and the next trial uses it.

INSTALL
  1. Launcher, 1.14.7, Mods page: "Get UE4SS" (once), Modded mode On,
     and "Also run mods on my servers" On (the server copy decides your shield).
  2. Unzip so this folder sits in ...\ue4ss\Mods\ :
       ...\ue4ss\Mods\TrialShield\Scripts\main.lua
       ...\ue4ss\Mods\TrialShield\trialshield.dll
       ...\ue4ss\Mods\TrialShield\settings.txt
       ...\ue4ss\Mods\TrialShield\enabled.txt
  3. If ...\ue4ss\Mods\mods.txt exists, add the line:   TrialShield : 1
  4. Start a trial. UE4SS.log shows one [TrialShield] line per grant, e.g.
       trial state 1 -> 2 (server-8781): ...: Skarn lantern, Conservation cell; not worn (yet): Bastion [...]

NOTES
  - Works only on the Dauntless 1.14.7 game from the launcher; on any other version it does nothing.
  - In a group on your server, every player gets the start shield for the gear they wear.
  - Shields last 25 s (Conservation 60 s), as in the game. A long wait on the platform lets them run out; the
    fight-start top-up fills them again.

TURN IT OFF: set  TrialShield : 0  in mods.txt (or delete enabled.txt if there is no mods.txt).

Source of trialshield.dll: native\trialshield.cpp (build line at its top). Licence: AGPL-3.0-only, like the
Dauntless Forever loader it takes its game layouts from.
