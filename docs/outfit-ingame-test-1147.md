# In-game test: Duskwrap v2 as the Elven chest (1.14.7, solo)

One pak, `zzzzzzzzzzzzzzzzz_DuskwrapTest1147_P.pak` (not in this repository: it holds edited game files; rebuild it
with the steps below). It does two things:

1. Replaces the **female** Elven chest mesh (`AR_1P_ELVEN_CHEST`) with the Duskwrap v2 chest piece: halter top,
   collar, low hip skirt with hip band, hem trim, beads and front panel. Male Slayers still get the real Elven chest.
2. Edits that one row of `armour_cosmetic_catalog`: the female cutmask becomes `/Game/_shared/textures/white` (hide no
   skin: the outfit leaves the midriff bare) and the default dyes become near-black / gold / dark teal.

The bracers and ankle wraps aren't in this test; only the chest piece is.

## Install

1. Back up your solo save (launcher: Back up my saves).
2. Copy the pak into `<game folder>\Archon\Content\Paks` (next to the other `zzzz..._P.pak` files).
3. In the launcher's Inventory page, give your Slayer **AR_1P_ELVEN_CHEST** (Elven chest) if you don't have it.
4. Play solo (1.14.7) with a female Slayer and wear the Elven chest, or transmog it onto your chest armour.

To remove it, delete the pak.

## What to check

- Does the game start, and does the chest show at all? (If the game crashes at start or when the chest is shown:
  delete the pak and send `Archon\Saved\Logs\*.log`.)
- Midriff and legs: skin shows, no holes (cutmask change).
- Run, dodge, sprint, attack: does the skirt swing, and how much does it clip through the legs?
- Colours: top and skirt dark, bands gold, collar/beads/panel teal. The dye station should recolour all three groups.

## How it was built (all in `tools/outfit-research/`)

| Step | Script |
|---|---|
| Body + Elven chest to Blender | `to_blend.py` |
| Outfit | `make_outfit.py` |
| Outfit to game-space arrays; each material → a flat spot of the Elven textures inside one dye channel | `dump_mesh.py` + `uvmap_elven.json` |
| Cooked mesh from the Elven chest as a template (all 4 LODs = the new mesh, bounds and header sizes updated) | `build_skm.py` (layout: `skm_layout.py`) |
| Catalog row edit (same-size FName swaps) | `patch_catalog.py` |
| Pak, version 8, uncompressed (rebuilds the shipped Stylist pak byte for byte) | `pak_v8.py` |

Checks done before shipping: the new mesh reads back with `skm.py`/`skm_layout.py` (4 LODs, every byte accounted for,
weights sum to 1), renders correctly from the cooked file (`render_game.py`), and the catalog decodes with only
`AR_1P_ELVEN_CHEST` changed. Not checked: the game itself. That's what this test is for.
