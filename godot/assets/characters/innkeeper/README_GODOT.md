# Innkeeper — Godot 4.x runtime scene

Install these **three source files** (not the synthetic fixture) into
`godot/assets/characters/innkeeper/`:

- `Innkeeper.tscn`
- `innkeeper.gd`
- `validate_innkeeper.gd`

Place the four actual Blender-exported models beside them, exact cases:

- `Innkeeper.glb` (LOD0 60–90k triangles)
- `Innkeeper_LOD1.glb` (LOD1 30–40k triangles)
- `Innkeeper_LOD2.glb` (LOD2 12–18k triangles)
- `Innkeeper_LOD3.glb` (LOD3 4–6k triangles)

All GLBs require one Skeleton3D and one AnimationPlayer after import, identical
canonical humanoid bone names and the 11 named clips. Model units and origin
are inherited from the GLB: no scaling is done by the wrapper. The scene
is not intended to import Blender shader nodes; use standard glTF PBR textures.

### Integration
```gdscript
var npc = preload("res://assets/characters/innkeeper/Innkeeper.tscn").instantiate()
add_child(npc)
npc.global_position = Vector3(3.0, 0.0, 5.0)
npc.play_clip(&"Talk")              # transition to one of 11 states
npc.play_clip(&"Walk", true)         # restart clip
npc.set_lod(1)                      # explicit level switch
npc.use_distance_lod = true         # optional camera distance selection
npc.set_skin_scattering(0.25)       # Forward+ only; compatibility uses original PBR
var map_ = npc.get_humanoid_bone_map()  # BoneMap using SkeletonProfileHumanoid
var rig = npc.get_character_skeleton()
```

The AnimationTree state machine is built at ready-time from imported animation
resources (no external generated clip paths). Idle_Breathing is the default.
React, Turn_Left/Right, Pour_Drink and Serve_Drink return to Idle_Breathing at
completion. Talk, Walk, Idle, Sit and Clean_Mug loop. For additional gameplay
actions, the caller should provide prop attachments and triggers. Clips in each
LOD need matching durations and poses; the wrapper preserves normalized phase.
Only one visual subtree is in the viewport at a time: LOD scenes are imported
and swapped, not rendered simultaneously. Optional distance LOD uses 8/17/32 m
thresholds with 1.5 m hysteresis. First use of a lower resource can incur load
time; benchmark on actual hardware. Existing game code that caches Skeleton3D
references must connect `visual_changed(lod, skeleton)`, or leave automatic LOD
off. Do not have old procedural animation and this AnimationTree drive the same
bones simultaneously.

`get_mesh_slots()` returns imported MeshInstance names. Garment visibility may
be changed via `set_garment_visible(slot, shown)`; names should stay identical
across LOD files. `replace_garment_mesh(slot, mesh, skin)` accepts compatible
authored replacement mesh/skin for the same skeleton; call per LOD on
`visual_changed` if changing clothing at runtime. Named face shapes from the
GLB are available via `get_expression_names()` and `set_expression(name, value)`.
Manual expression values are restored after LOD swaps; animation tracks that
address the same shape can overwrite them, by design. This is not an automatic
speech-to-viseme system.

### Checks
From the Godot project directory (use your actual engine executable):

```sh
godot --headless --editor --path . --import --quit
godot --headless --path . --script res://assets/characters/innkeeper/validate_innkeeper.gd
```

The strict validator inventories all standard materials and PBR textures,
checks triangle targets per LOD, complete humanoid mapping, Jaw, LOD0 blend
shapes, floor/height, max four normalized influences, all clip names and actual
bone pose changes (except static Idle), finite sampled skin deformation, state
transitions, one visual subtree and phase continuity, distance selection and
hysteresis. Numerical sampling is a regression check only: inspect actual face,
cloth and hands in Blender/Godot at multiple poses before claiming high quality.

The separate `fixture/` directory is synthetic test data only. It has tiny box
meshes and a five-bone test skeleton, not a human model. It verified controller,
glTF import, 11 playable clip names, crossfades, one-shots, sampled skinning,
and four LOD swaps in Godot 4.8 headless on Dec 22. The `-- --fixture` flag bypasses
art-specific strict checks; never use it for the actual character handoff.
Forward+ visual quality, SSS appearance and real GPU performance cannot be
demonstrated by a headless dummy renderer.
