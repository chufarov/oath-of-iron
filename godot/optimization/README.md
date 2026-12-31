# Conservative static occlusion (version 25 candidate)

Version pinned to game source 51535c3df305ab1a0599dfa79a7c7b59dc1627de.
The optimization does not modify visible geometry, shadows, gameplay, render
resolution, LOD settings, materials or physics.

## Integration
Copy conservative_occlusion.gd into the Godot source. Call
`const ConservativeOcclusion = preload("res://.../conservative_occlusion.gd")`
then `ConservativeOcclusion.install(world)` once after staged world construction
completes. This returns the number of inserted box volumes, zero on repeat.
Native viewport occlusion is independently opt-in via
rendering/occlusion_culling/use_occlusion_culling (or viewport property);
run identical baseline/A/B scenes, including open door/window views. Leave
disabled if there is any visual or frame-time regression. No mesh/lighting
changes are performed by this module.

- 19 thin rectangular proxies under the InnStructure holder, filling only actual
  interior lime plaster (both current LODs). They inherit room visibility from
  existing interior runtime; LOD replacement affects only the visual child.
- 20 proxies under MerchantRoomArt, in original room-local coordinates, including
  explicit split boundaries around window/display/door openings. They inherit
  existing art visibility and its root rotation.
- Up to 10 additional strictly smaller boxes directly beneath matched visible,
  opaque, unrotated source BoxMeshes (four closed legacy houses, five warehouse
  walls and one roof). Explicit geometry and material guard; no matching
  collider-only, hidden legacy or imported shells. All dimensions reduced by
  12 cm, i.e. 6 cm clearance on each face.
- No cottage proxy: its room material is not a continuous wall shell.
- No dynamic door/shutter, window pane, actors, furniture or terrain proxies.

ArrayOccluder3D contains 8 vertices and 36 indices per box, grouped separately
for each interior, otherwise per verified source box. It uses no rendering
material and creates no collision. The actual engine conservatively tests
whether visible geometry's AABB can be fully hidden by these proxies; no
manual visibility testing is introduced. Occlusion cannot be assumed to lower
shadow draw calls, so compare VISIBLE/SHADOW/CANVAS separately as well as total.

## Proof
Current source assets are checked in geometry-proof.log. Each box's 21x21
projected ray sample grid (including edges/corners) has a near-side and far-side
enclosing opaque plaster triangle; this tests the actual GLB arrays, not
collision sizes. In total 25,578/25,578 grid tests passed, with 8,379 for each
InnStructure LOD and 8,820 for MerchantRoom. SHA-256 values pin the exact binaries.
A finite sample is not a formal proof for arbitrary altered geometry. Rerun the
check and review all door/window angles visually whenever the art changes.
No available baseline timing is claimed as an optimization achievement.

Reproduce from this directory:
1. `cp conservative_occlusion.gd smoke/`
2. `godot --headless --path smoke --script res://dump_boxes.gd | grep '^{"inn"' > verified_boxes.json`
3. `python verify_glb.py /path/to/godot/project` (requires NumPy)
4. `godot --headless --path smoke --script res://test.gd`
Headless smoke exercises grouping, mesh array lengths, repeat installation,
opaque source matching and inherited visibility. Actual rendered A/B is
separate and required before enable-by-default.
