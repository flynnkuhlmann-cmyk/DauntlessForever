# Plan: a custom outfit mod for Dauntless 1.14.7

Goal: a new, original armour set (helm, chest, arms, legs) that a Slayer can wear in **solo play**
on 1.14.7. Host Mode and Infinite are out of scope: nobody else has to see it, so the mod only has
to live on your own PC.

Status: plan only. Steps marked **(find out)** are things nobody has checked yet for 1.14.7. Each
one can change the later steps.

---

## 1. What we already know about 1.14.7

Taken from the package (`resources/versions/1.14.7/package`) and its sources:

| Fact | Where it comes from |
|---|---|
| Build CL 647472, **Unreal Engine 4.26.2** | `source/Loader1147-*-source.zip`, `d1147.cpp` header |
| Game project name **Archon**, paks in `Archon\Content\Paks` | `tools/setup.ps1` |
| The game loads extra unsigned `*_P.pak` files from that folder | the ten paks in `tools/common.ps1` (`$GamePaks`) |
| Mod paks must be **pak version 8** (221-byte footer). Version 9 (FrozenIndex) is rejected | `source/QuestDialogue1147-R2-source.zip`, `BUILD.md` |
| Game paks use Oodle compression. The index can be read without an AES key | `tools/pak_entries.py`, `inspect_paks.py` in the same zip |
| Original game data can be pulled per file from Epic's CDN by manifest | same `BUILD.md` |
| UE4SS can be loaded into the game with `-dfmods` (launcher Mods page) | `Loader1147-Mods-source.zip`, `BUILD.md` |
| Cosmetic armour is an inventory item whose catalog id starts with `AR_` (for example `AR_FROSTFALL_CHEST_01`) | `backend/eventstore1147-data.json`, `items.json` |
| The backend already sells items and unlocks through data files (Stylist2k shelf, `season_store` tag) | `backend/eventstore1147.js` |
| Store tiles get their picture from a row in `UI/Store/StoreItemsTable`, already overridden by `zzzzzzzzzzzzzzzz_EventStore1147_P.pak` | `tools/common.ps1` comments |

So the route is the same one the existing mods use: **cooked assets in a `_P.pak`, plus data rows,
plus a backend entry**. No new loader code is needed unless step 3 turns up a surprise.

---

## 2. Tools

| Tool | Used for |
|---|---|
| **FModel** (CUE4Parse), set to UE 4.26 | Browsing the game paks, exporting meshes, skeletons, textures and DataTables |
| **Blender** + the PSK/PSA import add-on (or UEFormat) | Importing the Slayer body and skeleton, modelling the outfit, skinning |
| **Unreal Engine 4.26.2** (Epic launcher), project named `Archon` | Importing the mesh, building materials, cooking for Windows |
| **repak** (trumank/repak) | Packing the cooked files as pak version **V8B** (UnrealPak 4.26 writes v11, which this game may not accept) |
| **UAssetGUI** / UAssetAPI | Editing cooked DataTables and data assets without the game's source project |
| **UE4SS** (already supported by the loader) | Looking at live objects in game: class names, which mesh a Slayer is wearing, dumping object paths |
| Existing repo tools | `tools/pack-version.ps1`, `tools/update-dll.ps1` (as a pattern), the source zips |

---

## 3. Research (do this first, about 1 to 2 evenings)

Everything after this depends on how Dauntless wires an armour item to its meshes.

1. **(find out)** Open the 1.14.7 paks in FModel. Search for an existing cosmetic set, such as
   `FROSTFALL` or the Trials armour, and follow the chain:
   catalog id `AR_FROSTFALL_CHEST_01` → item/armour DataTable row → data asset → skeletal mesh(es) → materials.
   Write down every asset type and path in that chain.
2. **(find out)** Is there one mesh per body type (male/female) per piece? Do pieces hide body
   parts (a "body mask" or hide-bones list)? How are the seams between pieces handled?
3. **(find out)** Which DataTables hold armour, and are any of them **already overridden** by the
   shipped paks (`zzzz_Mega1147_*`, `zzzzzzzz_Equipment1147_P.pak`)? A pak replaces a whole
   asset, so two mods touching the same table must be merged into one file.
4. **(find out)** How dyes work: the material parameter names and the dye slots. Not needed for
   the first version, but it decides how to build the materials.
5. **(find out)** Does the transmog screen list any `AR_` item the player owns, or does it read a
   separate list?
6. In game with UE4SS: wear the reference set, inspect the Slayer's skeletal mesh components, and
   check the paths found in step 1.

Output of this step: a short note (`docs/outfit-research-1147.md`) with the asset chain and the
tables involved.

---

## 4. Milestone A: replace the look of one existing item (proof of pipeline)

Smallest possible test, with no new ids or tables.

1. Export the Slayer skeleton and one existing chest mesh (both body types) from FModel to Blender.
2. Make a simple test chest piece on that skeleton, with the **same bone names and hierarchy**.
3. In UE 4.26.2, create stand-in ("dummy") assets at the **same paths** as the game's skeleton
   (and parent material, if reused), so the cooked mesh points at the game's own copies.
4. Import the test mesh over the path of the chosen existing chest mesh, cook for Windows.
5. Pack only the cooked mesh (and its textures/materials) with `repak pack --version V8B`. Name it
   `zzzzzzzzzzzzzzzz_OutfitTest1147_P.pak` and copy it to `Archon\Content\Paks`.
6. Start solo (`2 - PLAY.bat`), equip that chest, and check that the new mesh shows, follows the
   animations and does not crash.

If this works, the whole asset route works. If the game rejects the pak or crashes, fix it here
before making any real art.

---

## 5. Milestone B: the real outfit art

1. **Design:** an original set. Don't copy another game's outfit, name or artwork. It also needs
   to fit Dauntless's look (stylised, readable silhouette).
2. **Model** helm, chest, arms and legs on the Slayer body in Blender, for **both body types**.
   Match the game's polygon budget for a cosmetic set (compare against the reference set's LODs).
3. **Skin** to the Slayer skeleton. Loose parts (skirt, cloth flaps) either get skinned to leg and
   pelvis bones, or use the same physics/cloth setup the game's own skirts use **(find out)**.
4. **LODs:** at least as many as the reference set has.
5. **Textures and materials:** the simplest route is to make material instances of the game's armour
   parent material, so lighting and dyes behave like the real sets. If that parent can't be
   stubbed, use a plain own material first (no dyes).
6. **Icons:** a square inventory icon per piece and a store picture, at the same sizes as the game's.

---

## 6. Milestone C: a new item, not a replacement

1. Pick new catalog ids that can't clash with real ones, for example
   `AR_DF_<SETNAME>_HELM`, `_CHEST`, `_ARMS`, `_LEGS`.
2. Add rows for them to the armour DataTable(s) and data assets found in step 3, pointing at the
   new meshes under a new folder (for example `/Game/DFMods/Outfits/<SetName>/`).
3. Add the display names to the localisation. The Quest Dialogue mod shows how to write a `.locres`
   the game accepts (legacy Compact version 1).
4. If a table is already overridden by a shipped pak, add the rows **in that pak's source** and
   rebuild it, rather than shipping a second copy of the table.
5. Test in solo: grant the items to a test Slayer through Stylist2k's shop (step 7) and check the
   inventory, the transmog screen, the equipped look and the character screen.

---

## 7. Milestone D: install it on your own PC

Solo needs none of the package work: no hash in `tools/common.ps1`, no `pack-version.ps1`, no
release. (The AGPL source rule only matters if you give the mod to other people.)

1. Copy your pak into the game's `Archon\Content\Paks` folder. Set-up and play don't delete
   unknown paks, so it stays there.
2. Name it so it loads **after** the shipped paks: start it with more `z`s than they have, e.g.
   `zzzzzzzzzzzzzzzzz_MyOutfit1147_P.pak` (17 `z`s).
3. Getting the item:
   - **Replacement route (milestone A only):** nothing to do. Wear the existing cosmetic you replaced.
   - **New item route (milestone C):** add an offer for the pieces to Stylist2k's shelf in your
     installed copy of `backend/eventstore1147-data.json` (`stylist2k_` shelf, priced in
     `CURRENCY_NOTES`), then buy it in town. The shop tile will have no picture, which is fine
     solo. Keep a copy of your edit: **(find out)** whether a launcher update of the 1.14.7 files
     overwrites it.
4. Back up your solo save first (launcher: Back up my saves).
5. To remove the mod, delete the pak. If you used a new item ID, that item may then show as
   broken in your inventory **(find out)**.

---

## 8. Testing checklist

- [ ] Equip each piece on both body types, and transmog it onto other armour
- [ ] Animations that stretch the mesh: sprint, dodge, each weapon's heavy attacks, emotes
- [ ] Ramsgate camera close-ups and the character screen
- [ ] The dye screen doesn't break (or dyes work, if supported)
- [ ] Quest text and the Rams store still work with your pak installed (no table conflicts)
- [ ] A full hunt with no crash

---

## 9. Risks

| Risk | What happens | Fallback |
|---|---|---|
| The armour system needs data the mod can't add | No new IDs | Stay on the replacement route: replace the look of a cosmetic you don't use |
| The game's parent material can't be stubbed | No dye support, slightly different shading | Own material, add dyes later |
| Skirt/cloth physics can't be reused | Stiff or clipping skirt | Skin to leg bones, shorter cloth panels |
| Your pak overrides a table a shipped pak also overrides | One of the two breaks | Rebuild that shipped pak from its source with your rows added |

---

## 10. Recommended route for solo

1. Research (step 3): 1 to 2 evenings
2. Milestone A, swapping the look of an existing cosmetic you own: 2 to 4 evenings
3. Milestone B, the real art: 2 to 6 weeks for one 3D artist

**Stop there.** Replacing an existing cosmetic's look needs no new IDs, no table edits and no
backend changes, and solo you never see the original anyway. Only do milestone C if you want the
outfit as a separate item next to the one it replaces.
