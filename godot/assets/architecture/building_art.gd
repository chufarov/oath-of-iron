extends Node3D
## Static imported architectural mesh, with a second explicit mesh budget
## where authored. Native screen-coverage LOD selects within each budget.
@export var model: PackedScene
@export var low_model: PackedScene
@export var building_type: StringName
var visual: Node3D
var low_visual: Node3D
var meshes: Array[MeshInstance3D] = []
var low_meshes: Array[MeshInstance3D] = []
var quality_level := 2
var distance_multiplier:=1.0
var low_active := false

func _ready() -> void:
	if model:
		visual = model.instantiate() as Node3D
		add_child(visual)
		collect_meshes(visual, meshes)
	if low_model:
		low_visual = low_model.instantiate() as Node3D
		add_child(low_visual)
		collect_meshes(low_visual, low_meshes)
	apply_quality(quality_level)

func collect_meshes(root: Node3D, result: Array[MeshInstance3D]) -> void:
	if root is MeshInstance3D:
		result.append(root)
	for child in root.find_children("*", "MeshInstance3D", true, false):
		result.append(child as MeshInstance3D)
	for mi in result:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 0.0
		# Glass is deliberately rough dark leadlight in this period, not mirror chrome.
		for surface in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(surface) as StandardMaterial3D
			if mat != null and mat.resource_name == "glass":
				mat.metallic_specular = .175

func set_low(show_low: bool) -> void:
	low_active = show_low and is_instance_valid(low_visual)
	if is_instance_valid(visual) and visual.visible==low_active: visual.visible = not low_active
	if is_instance_valid(low_visual) and low_visual.visible!=low_active: low_visual.visible = low_active

func apply_quality(level: int) -> void:
	quality_level = clampi(level,0,3)
	for mi in meshes + low_meshes:
		mi.lod_bias = [0.42,0.72,1.0,1.35][quality_level]
	set_low(quality_level==0)

func update_distance(eye: Vector3) -> void:
	if not is_instance_valid(low_visual): return
	var distance := global_position.distance_to(eye)
	var threshold: float = [0.,19.,27.,35.][quality_level]*distance_multiplier
	set_low(quality_level==0 or distance>threshold+(-2. if low_active else 2.))

func triangle_count(reduced := false) -> int:
	var total := 0
	for mi in low_meshes if reduced else meshes:
		for s in range(mi.mesh.get_surface_count()):
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays[Mesh.ARRAY_INDEX]!=null and not arrays[Mesh.ARRAY_INDEX].is_empty():
				total += int(arrays[Mesh.ARRAY_INDEX].size()/3)
			else:
				total += int(arrays[Mesh.ARRAY_VERTEX].size()/3)
	return total
