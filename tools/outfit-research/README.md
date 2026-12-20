# Outfit research tools (1.14.7)

Scripts used for `docs/outfit-research-1147.md`. Python 3.10+. `to_blend.py` and `render.py` need Blender as a
Python module (`pip install bpy`).

| Script | What it does |
|---|---|
| `names.py` | Name map and imports of a cooked package |
| `dt.py` | Decodes a cooked DataTable (e.g. `armour_cosmetic_catalog`) to JSON |
| `skm.py` | Reads a cooked SkeletalMesh: skeleton, bind pose, materials, LOD0 positions, normals, UVs, skin weights |
| `to_blend.py` | Builds a `.blend`: the player skeleton as an armature and each mesh skinned to it |
| `render.py` | Front and side preview renders, optionally in a test pose |

## Getting the game files

No game files are kept in this repository. Pull single files from Epic's CDN with the tools in
`resources/versions/1.14.7/package/source/QuestDialogue1147-R2-source.zip` (see its `BUILD.md`):

1. `python tools/inspect_paks.py <pak names>` to read the indexes (all `Archon_*` paks for a full search)
2. `python tools/pak_entries.py <path fragments>`, e.g. `CharacterProps/armour/elven/` `Character/Player/player_female/`

In `pak_entries.py`, raise the header read from 4096 bytes to 262144 (`min(4096,...)` → `min(262144,...)`):
big meshes and textures have more compression blocks than fit in 4 KB.

## Example

```
python to_blend.py <assets>/Archon/Content elven_female.blend \
    Character/Player/player_female/female_basic_skin_00 CharacterProps/armour/elven/armour_female_elven_chest_00
python render.py elven_female.blend elven pose
```

## Known limits

- LOD0 only, inlined LODs only (all armour and body meshes checked so far are)
- `female_basic_head_00` doesn't read yet (different layout); the outfit doesn't need it
- Coordinates: UE (x, y, z) cm becomes Blender (x, -y, z) m, triangles reversed. Each bone keeps its exact UE bind pose in
  the custom property `ue_local`, for the way back
