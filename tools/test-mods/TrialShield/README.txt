TrialShield (Dauntless 1.14.7, UE4SS Lua mod + trialshield.dll) - TEST BUILD
============================================================================

In a trial you get the full shield of Skarn's Defiance (600), the Frostwulf weapon unique (600), the
Conservation cell (500) and Bastion (500) as soon as you are on the start platform, and it is topped up again when
the fight starts.
Each source stays at its normal limit: using the lantern, cell or weapon on the platform gives no extra shield.
Bastion's 500 only when you have the Bastion omnicell equipped. Total at the start: 2200 with Bastion, 1700 without.
No keys to press.

INSTALL
  1. Launcher, 1.14.7, Mods page: Modded mode On, and "Also run mods on my servers" On.
  2. Put the files in the mods folder like this (replace the old main.lua):
       ...\ue4ss\Mods\TrialShield\Scripts\main.lua
       ...\ue4ss\Mods\TrialShield\trialshield.dll
       ...\ue4ss\Mods\TrialShield\enabled.txt
  3. Start a trial. UE4SS.log shows lines starting with [TrialShield].

trialshield.dll is built from native\trialshield.cpp (build line at the top of that file).
Do not run it together with ShieldWatch v10: that test mod's shield hooks crashed the game mid-trial (Dec 17).

TURN IT OFF: delete TrialShield\enabled.txt.
