# Plan: a custom outfit mod for Dauntless 1.14.7

Goal: a new, original armour set (helm, chest, arms, legs) that a Slayer can own, wear as a
transmog and buy in Stylist2k's shop, on solo, Host Mode and Infinite.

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
   to fit Dauntless's look (stylised, readable silhouette), and it ships to every Infinite player,
   so keep it within the game's age rating.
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
5. Test in solo: grant the items to a test Slayer through the backend (step 7) and check the
   inventory, the transmog screen, the equipped look and the character screen.

---

## 7. Milestone D: getting it to players

**Backend (1.14.7 package):**
- Add the set to Stylist2k's shelf in `backend/eventstore1147-data.json` (`skuPrefix: stylist2k_`,
  priced in `CURRENCY_NOTES`), as a bundle (`items`) or one offer per piece.
- Add a picture row for its SKU to `UI/Store/StoreItemsTable`, inside the existing
  `zzzzzzzzzzzzzzzz_EventStore1147_P.pak` source, not as a second copy of the table.
- Add the pieces to `items.json` so the launcher's Inventory page names them.

**Package and launcher:**
- Put the pak in `resources/versions/1.14.7/package/bin/`.
- Add it to `$GamePaks` in `tools/common.ps1` with its SHA256 and a `What` line, like the other paks.
- Add `source/<OutfitName>1147-R1-source.zip`: the Blender files, the UE project with its stand-ins,
  the build/pack script and a `BUILD.md`. The package is AGPL-3.0, so the source has to ship.
  Do not put extracted original game assets in the zip beyond what the build strictly needs. Follow
  `QuestDialogue1147`, which fetches the originals from Epic's CDN instead.
- Run `tools/pack-version.ps1` and publish as usual.

**Infinite:** every client that can see another player wearing the set needs the pak, so it has to be
in the package everyone installs, not an optional mod. **(find out)** what a client without the pak
shows: a missing mesh or a crash. Decide the rollout from that, for example by requiring the new
package version before Infinite lets a player in.

---

## 8. Testing checklist

- [ ] Solo: buy from Stylist2k, equip each piece, transmog onto other armour, both body types
- [ ] Every armour animation that stretches the mesh: sprint, dodge, each weapon's heavy attacks, emotes, swimming/gliding if present
- [ ] Ramsgate camera close-ups, the character screen, the store tile and inventory icons
- [ ] Dyes (if supported) or that the dye screen at least doesn't break
- [ ] Host Mode with two PCs: each player sees the other's set
- [ ] Infinite: town and a hunt hosted on another player's PC
- [ ] Mixed with every other shipped pak: no table conflicts, quest text still correct, Rams store still correct
- [ ] Clean install through set-up, and `UNINSTALL (restore the game folder).bat` removes it

---

## 9. Risks

| Risk | What happens | Fallback |
|---|---|---|
| The armour system needs data the mod can't add (hard-coded lists, server-side validation) | No new ids | Ship as a replacement look of an existing, rarely seen cosmetic (milestone A route) |
| The game's parent material can't be stubbed | No dye support, slightly different shading | Own material, add dyes later |
| Skirt/cloth physics can't be reused | Stiff or clipping skirt | Skin to leg bones, shorter cloth panels |
| Two paks override the same table | Whichever loads last wins, the other mod breaks | Merge into one pak's source (step 6.4) |
| Players without the pak see a broken mesh or crash | Infinite problems | Ship in the main package only, gate Infinite on package version |

---

## 10. Rough effort

| Part | Estimate |
|---|---|
| Research (step 3) | 1 to 2 evenings |
| Milestone A, pipeline proof | 2 to 4 evenings |
| Art, one set, both body types | 2 to 6 weeks for one 3D artist |
| New ids, tables, localisation | 2 to 4 evenings |
| Backend, package, testing | 2 to 3 evenings |

The art is most of the work. The rest is mostly working out the game's data once, and later sets
can reuse it.
