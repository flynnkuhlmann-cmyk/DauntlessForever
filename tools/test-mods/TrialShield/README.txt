TrialShield (Dauntless 1.14.7, UE4SS Lua mod + trialshield.dll) - TEST BUILD
============================================================================

In a trial you get the full shield of each shield source you wear, as soon as you are on the start platform, and it
is topped up again when the fight starts:
  Skarn's Defiance (lantern) 600, Frostwulf weapon unique 600, Conservation cell 500, Bastion omnicell 500.
Gear you do not wear gives nothing. Each source stays at its normal limit: using the lantern, cell or weapon on the
platform gives no extra shield. All four worn: 2200. No keys to press.

START SHIELD
  settings.txt (next to trialshield.dll): start_shield = 1350, 1475, 1600 or 1700 (Skarn lantern + Conservation
  cell + 2, 3, 4 or all Frostwulf geysers). Bastion adds its own 500 on top. Read at every trial.

PORTABLE
  The TrialShield folder works wherever the ue4ss\Mods folder is (it finds its own files). It needs the 1.14.7
  game from the launcher with UE4SS, and does nothing on any other game exe.

INSTALL
  1. Launcher, 1.14.7, Mods page: Modded mode On, and "Also run mods on my servers" On.
  2. Put the files in the mods folder like this (replace the old main.lua):
       ...\ue4ss\Mods\TrialShield\Scripts\main.lua
       ...\ue4ss\Mods\TrialShield\trialshield.dll
       ...\ue4ss\Mods\TrialShield\settings.txt
       ...\ue4ss\Mods\TrialShield\enabled.txt
  3. Start a trial. UE4SS.log shows lines starting with [TrialShield].

trialshield.dll is built from native\trialshield.cpp (build line at the top of that file).
Do not run it together with ShieldWatch v10: that test mod's shield hooks crashed the game mid-trial (Dec 17).

TURN IT OFF: delete TrialShield\enabled.txt.
