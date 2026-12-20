# Outfit research: how 1.14.7 wires an armour cosmetic

Step 3 of `docs/custom-outfit-mod-1147.md`. Everything here was read from the real 1.14.7 files
(CL 647472), pulled per file from Epic's CDN with the QuestDialogue1147 tools. Nothing was guessed
unless marked **(not checked)**.

Tools used, kept in `tools/outfit-research/`:
- `names.py`: lists a cooked package's names and imports
- `dt.py`: decodes a cooked DataTable to JSON. It decoded all 455 outfit rows with no errors.

---

## 1. The chain, in one picture

```
catalog id (e.g. AR_1P_ELVEN_CHEST)
  -> row in /Game/Gameplay/Backend/Catalogs/Gear_Catalogs/armour_cosmetic_catalog
       (PlayFabCatalogDataTable, row struct PlayFabArmorCatalogTableData)
       ArmourMeshes { Feminine: SkeletalMesh, Masculine: SkeletalMesh }   <- direct soft paths
       ArmourCutmasks { per body type: texture that hides body skin under the armour }
       HasLightSkirtPhysics / HasHeavySkirtPhysics, HideHair, ...
       GenericItemData.Icon / LargeIcon / CustomIcon                       <- inventory icons
  -> SkeletalMesh (e.g. /Game/CharacterProps/armour/elven/armour_female_elven_chest_00)
       skeleton: /Game/Character/Player/player_skeleton
       materials: MaterialInstanceConstant(s) next to the mesh
  -> MaterialInstanceConstant (e.g. armour_elven_chest_00_mi)
       parent: /Game/CharacterProps/_shared/armour_opal_mi (the shared armour material)
       textures: <name>_c (colour), _n (normal), _msro (metal/spec/rough/occlusion), _dmk (dye mask)
```

There is **no** separate data asset or blueprint per outfit: the catalog row points straight at the
meshes. That is the simplest possible case for modding.

## 2. The catalog table

- 455 rows: 151 helmets, 117 chests, 95 arms, 92 legs.
- `ItemClass` is one of two shared blueprints: `armour_part_base_bp` (306 rows) or
  `armour_part_helm_bp` (149 rows). A new row reuses one of them, so no new blueprint is needed.
- `CustomFunction` (optional) adds effects like glowing eyes. Leave it empty.
- Fields worth setting on a new row: `ArmourSlot`, `ArmourMeshes`, `ArmourCutmasks`,
  `HasLightSkirtPhysics`, `HasTabard`, `HideHair`/`HideBrows`, `bCosmeticOnly = true`,
  `bCanBeTransmogTarget = true`, `Tags = [Armour, Chest, transmog, owned]`, `GenericItemData` (icons,
  rarity, `Kind = Armour_Chest`), `DisplayName`/`Description`, the three default dyes.
- `ArmourHidingInteractions` lists how this piece shrinks or hides parts of specific other pieces
  (sleeves inside gloves, etc). A new piece can start with none.
- `DisplayName` and `Description` are text entries read from the game's text tables **(not decoded
  yet)**. A new row will need its own text; the QuestDialogue1147 tools show how to add some.

## 3. Skirts: already solved by the game

- The chest piece carries the skirt. 37 chest rows (and one helm) set `HasLightSkirtPhysics` (11)
  or `HasHeavySkirtPhysics` (26), for example `AR_1P_ELVEN_CHEST` (light) and `AR_CULTIST_CHEST`
  (heavy).
- `player_skeleton` has **48 skirt bones**: `skirt_l_01_00` ... `skirt_l_04_05` and the same on the
  right (4 chains per side, 6 bones each).
- `/Game/Character/Player/skirt_phat` is a shared physics asset for exactly those bones.

So a skirt only needs to be skinned to the `skirt_*` bones, with the flag set in the row. No
physics work of our own.

## 4. Body types

Every row has one mesh per body type (`ECharacterBodyType::Feminine` / `Masculine`). Both use the
same `player_skeleton`. The female base body is
`/Game/Character/Player/player_female/female_basic_skin_00`. That's what to model the outfit on.
A mod that only cares about one body type can point both entries at the same mesh **(not checked
in game)**.

## 5. Materials

Armour material instances are children of `/Game/CharacterProps/_shared/armour_opal_mi`. The dye
system is part of that material (parameters `Dye Mask`, `Use Dye Color`, `Secondary Dye Map Row`,
`Tertiary Dye Map Row`, plus `armour_dye_map`). A new piece made as a child of the same parent gets
the game's lighting and dye support. In the Unreal editor that parent has to exist as a stand-in
asset at the same path.

## 6. Conflicts with the shipped mods

None. Read from the paks in `resources/versions/1.14.7/package/bin`, no shipped pak contains
`armour_cosmetic_catalog`, any armour mesh, or `player_skeleton`. KombatKing's
`zzzzzzzz_Equipment1147_P.pak` overrides `weapon_dp_gameplay_catalog`, a table of the same kind,
which shows the game accepts a modded catalog table from a pak.

The shipped paks use pak version 8 (and two use version 3). The game's own paks are version 11.

## 7. Getting the item in solo

No backend work is needed for testing:
- The launcher's **Inventory** page (`tools/items.js addcosmetic`) can give any cosmetic listed in
  `tools/catalog-1147.json`, which has 599 `AR_` entries (e.g. `AR_1P_ELVEN_CHEST`, stored as a
  stack of 1).
- For a **new** id, add it to your local `tools/catalog-1147.json` and `tools/gear-1147.json`, then
  use the same page. **(Not checked)** whether the local backend refuses ids the game's catalog
  doesn't know. It shouldn't matter once the modded catalog has the row.

## 8. What this means for the plan

| Plan step | Result |
|---|---|
| Milestone A (swap the look of an existing item) | Confirmed simple: replace the two `SkeletalMesh` packages a row points to. Best base: **`AR_1P_ELVEN_CHEST`**, a light-skirt chest with both body types. |
| Milestone C (new item) | Also simple: add one row to `armour_cosmetic_catalog` that points at new meshes. No blueprint, no data asset. The table has no conflicting mod. |
| Skirt physics | Free: skin to `skirt_*` bones, set `HasLightSkirtPhysics`. |
| Dyes | Possible by using `armour_opal_mi` as the material parent. |
| Still needs the Unreal editor | Cooking the skeletal mesh (and textures). Everything else (table row, material instance, pak) can likely be done with scripts. |

## 9. Next steps

1. Export `player_skeleton`, `female_basic_skin_00` and `armour_female_elven_chest_00` to Blender
   (needs a skeletal-mesh decoder: FModel on Windows, or a script here).
2. Build a first test chest on that skeleton, skirt included.
3. Cook it in UE 4.26.2 over the Elven chest's path, pack as v8 and try it in solo (milestone A).
