# Molten cell: fixed landing spot (1.14.7)

The Molten cell's hearts normally land at a random point in the half circle behind the Slayer. With this pak every
heart has its own fixed spot, relative to the way the Slayer faces when the cell triggers:

| Hearts | Where they land |
|---|---|
| 1 | 3 m straight behind |
| 2 | 3 m behind; the same, 2.25 m to the right |
| 3 | 3 m behind; the same, 1.5 m to the right; the same, 3 m to the right |

They are kept apart on purpose: on one spot, a single step would pick all of them up and waste the extra ones.
Cooldown, number of hearts and the buff are unchanged.

## Install

1. Close the game and any server copy.
2. Copy `zzzzzzzzzzzzzzzz_MoltenFixedSpot1147_P.pak` into `Archon\Content\Paks` in the 1.14.7 game folder.

To remove it, delete that file. The launcher does not manage this pak.

The PC that runs the hunt decides where hearts land, so in someone else's hunt (and in Infinite) the host needs it.

## Status

Checked offline by running the game's own decompiled placement code on the patched file. Not yet tested in the game.

## Changing the spot

Edit `DISTANCE`, `ANGLE` and `SPREAD` at the top of `build.py` (`ANGLE = 0.0` is in front) and run it on the original
game files it lists. They are not included here.

Only `ce_molten_hearts_buff` is overridden: its "Target Modifiers" default is filled in, and it asks for one target
with N projectiles instead of N random targets.
