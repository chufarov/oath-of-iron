extends Node3D
## Optional economy implementation for authored LOD-paired architectural visual roots.
## Always keep the authored LOD1 visible until a complete high node is ready.
## Static bodies, props and gameplay are attached by existing LandmarkRuntime,
## independently of these visual children. Never remove parent/collision nodes.
signal high_visual_ready
signal high_visual_released
signal high_visual_failed
@export var quality_level: int = 2
@export var release_delay_seconds: float = 1.5
@export var prefetch_margin: float = 6.0
@export var building_type: StringName
var visual: Node3D
var low_visual: Node3D
var meshes: Array[MeshInstance3D] = []
var low_meshes: Array[MeshInstance3D] = []
var low_active := true
var distance_multiplier := 1.0
var _shared_residency := false
var _shared_path_key := ""
var _low_seed: PackedScene
# Path/manager-scoped counts only; no strong Resource references in this registry.
static var _shared_prefetch_owners: Dictionary = {}
var high_path := ""
var low_path := ""
var low_ready := false
var high_failures := 0
var _budget: Node
var _want_high := false
var _high_lease := 0
var _release_remaining := -1.0
var _retry_remaining := 0.0
var _prefetch_armed := false
var _last_distance := INF
var _prefetch_exit_margin := 2.0

## Call before attaching this root. Path-based, no PackedScene refs on the root.
func configure(manager: Node, high: String, low: String, level: int, shared_residency := false, low_seed: PackedScene = null) -> bool:
	if is_inside_tree() or not is_instance_valid(manager):
		return false
	if not ResourceLoader.exists(high, "PackedScene") or not ResourceLoader.exists(low, "PackedScene"):
		return false
	_budget = manager
	high_path = high
	low_path = low
	quality_level = clampi(level,0,3)
	_shared_residency = shared_residency
	_shared_path_key = str(manager.get_instance_id())+":"+high
	_low_seed = low_seed
	return true

func _ready() -> void:
	# Synchronous low baseline only. This small authored fallback is required before
	# LandmarkRuntime may accept the new art root. Never hide it during async load.
	var packed := _low_seed
	_low_seed = null
	if packed == null:
		packed = ResourceLoader.load(low_path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
	if packed == null: return
	low_visual = packed.instantiate() as Node3D
	packed = null
	if not is_instance_valid(low_visual): return
	low_visual.name = "LOD1Resident"
	add_child(low_visual)
	_collect(low_visual, low_meshes)
	low_ready = not low_meshes.is_empty()
	low_visual.visible = true
	low_active = true
	if is_instance_valid(_budget):
		_budget.resource_failed.connect(_on_resource_failed)
	_apply_lod_bias()
	set_process(false)

func _exit_tree() -> void:
	_disarm_prefetch()
	if is_instance_valid(_budget):
		_budget.cancel_visual_install(self)
		if _budget.resource_failed.is_connected(_on_resource_failed):
			_budget.resource_failed.disconnect(_on_resource_failed)
		if _high_lease != 0:
			_budget.release(_high_lease)
		_discard_if_unowned()
	_high_lease = 0

func _collect(node: Node3D, result: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		result.append(node as MeshInstance3D)
	for child in node.find_children("*", "MeshInstance3D", true, false):
		result.append(child as MeshInstance3D)
	for mi in result:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 0.0
		if mi.mesh == null: continue
		for surface in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(surface) as StandardMaterial3D
			if mat != null and mat.resource_name == "glass":
				mat.metallic_specular = .175

func _apply_lod_bias() -> void:
	for mi in meshes + low_meshes:
		mi.lod_bias = [0.42, 0.72, 1.0, 1.35][quality_level]

func apply_quality(level: int) -> void:
	quality_level = clampi(level,0,3)
	_apply_lod_bias()
	if quality_level == 0:
		set_low(true)

func _show_low() -> void:
	if not low_ready or not is_instance_valid(low_visual):
		return
	# Make low visible first. Only then hide high (atomic within one main-thread call).
	low_visual.visible = true
	if is_instance_valid(visual):
		visual.visible = false
	low_active = true

func _show_high() -> void:
	if not low_ready or not is_instance_valid(visual) or meshes.is_empty():
		_show_low()
		return
	visual.visible = true
	low_visual.visible = false
	low_active = false

func set_low(show_low: bool) -> void:
	if not low_ready: return
	_want_high = not show_low and quality_level > 0
	if _want_high:
		_release_remaining = -1.0
		if is_instance_valid(visual):
			if low_active:_show_high()
			set_process(false)
		else:
			if not low_active:_show_low()
			_request_required_high()
			set_process(true)
	else:
		if is_instance_valid(_budget):_budget.cancel_visual_install(self)
		if not low_active:_show_low()
		if _high_lease != 0 and not is_instance_valid(visual):
			_budget.release(_high_lease)
			_high_lease = 0
			_discard_if_unowned()
		if is_instance_valid(visual) and _release_remaining < 0.0:
			_release_remaining = maxf(release_delay_seconds,0.0)
		set_process(is_instance_valid(visual))

## LandmarkRuntime supplies its existing graphics distance threshold independently
## of MemoryBudget profile. Approaching prefetch is speculative; actual near demand
## becomes a required lease even when memory is under pressure.
func _shared_key() -> String:
	return _shared_path_key

func _arm_prefetch() -> void:
	if _prefetch_armed: return
	_prefetch_armed = true
	if _shared_residency:
		var key := _shared_key()
		_shared_prefetch_owners[key] = int(_shared_prefetch_owners.get(key,0))+1

func _disarm_prefetch() -> void:
	if not _prefetch_armed: return
	_prefetch_armed = false
	if _shared_residency:
		var key := _shared_key()
		var count := int(_shared_prefetch_owners.get(key,0))-1
		if count<=0:_shared_prefetch_owners.erase(key)
		else:_shared_prefetch_owners[key]=count

func _discard_if_unowned() -> void:
	if not is_instance_valid(_budget): return
	if _shared_residency and int(_shared_prefetch_owners.get(_shared_key(),0))>0:return
	# Manager also protects existing shared leases; only its own idle refs are released.
	_budget.discard_idle(high_path)

# Same original BuildingArt thresholds and cinematic multiplier for ordinary architecture.
func update_distance(eye: Vector3) -> void:
	var threshold: float = [0.,19.,27.,35.][quality_level]*distance_multiplier
	update_economy_distance(eye,threshold,2.0)

func update_economy_distance(eye: Vector3, threshold: float, hysteresis := 1.5) -> void:
	if not low_ready: return
	var distance := global_position.distance_to(eye)
	# Intended speculative direction: first observation may prefetch, subsequent
	# observations must approach (>10 cm over the existing distance update).
	var approaching := not is_finite(_last_distance) or distance < _last_distance-.10
	_last_distance=distance
	if _high_lease!=0 and is_instance_valid(_budget):_budget.prioritize(_high_lease,distance)
	var near := quality_level > 0 and distance <= threshold + (hysteresis if _want_high else -hysteresis)
	var outer_radius := threshold + maxf(prefetch_margin, 1.5)
	var outer := quality_level > 0 and distance <= outer_radius
	var keep_outer := quality_level > 0 and distance <= outer_radius + _prefetch_exit_margin
	# A queued speculative may have been dropped by the bounded cache/queue or
	# pressure. Do not retain a stale owner flag after the real request vanished.
	if _prefetch_armed and is_instance_valid(_budget) and not _budget.has_pending_or_cached(high_path):_disarm_prefetch()
	if outer and approaching and not near and not is_instance_valid(visual) and not _prefetch_armed and is_instance_valid(_budget) and _budget.speculative_allowed():
		if _budget.prefetch(high_path, "PackedScene", distance):_arm_prefetch()
	elif not keep_outer:
		var was_armed := _prefetch_armed
		_disarm_prefetch()
		# A distant copy must not cancel another copy's near prefetch of the same path.
		if was_armed or not _shared_residency:_discard_if_unowned()
	set_low(not near)
	if near and _high_lease != 0:_disarm_prefetch()

func _request_required_high() -> void:
	if _high_lease != 0 or _retry_remaining > 0.0 or not is_instance_valid(_budget):
		return
	_high_lease = _budget.acquire(high_path, "landmark:"+str(building_type), "PackedScene", _last_distance)
	if _high_lease == 0:
		_retry_remaining = 2.0

func _on_resource_failed(path: String, _error_code: int) -> void:
	if path != high_path or (_high_lease == 0 and not _prefetch_armed): return
	if is_instance_valid(_budget):_budget.cancel_visual_install(self)
	if _high_lease != 0 and is_instance_valid(_budget):
		_budget.release(_high_lease)
	_high_lease = 0
	_retry_remaining = 3.0
	_disarm_prefetch()
	high_failures += 1
	_show_low()
	high_visual_failed.emit()

func _process(delta: float) -> void:
	if not low_ready or not is_instance_valid(_budget): return
	_retry_remaining = maxf(0.0, _retry_remaining - delta)
	if _want_high:
		if not is_instance_valid(visual):
			_request_required_high()
			if _high_lease != 0 and _budget.request_visual_install(self,_high_lease,_last_distance):
				# Admission is shared across all architecture art roots; one actual
				# costly high instantiate per frame, even when a shared load completes.
				var start:=Time.get_ticks_usec()
				var packed := _budget.resource_for(_high_lease) as PackedScene
				if packed != null:
					var new_high := packed.instantiate() as Node3D
					# Unique buildings release the PackedScene after instantiation. Repeated
					# modules keep a shared path lease while a high instance is resident:
					# later instances then reuse the identical Mesh/resources, not a reload.
					packed = null
					_disarm_prefetch()
					if not _shared_residency:
						_budget.release(_high_lease)
						_high_lease = 0
						_discard_if_unowned()
					if not is_instance_valid(new_high):
						_budget.report_visual_install(Time.get_ticks_usec()-start,false)
						_release_failed_lease()
						_retry_remaining = 3.0
						high_failures += 1
						return
					new_high.name = "LOD0OnDemand"
					new_high.visible = false
					add_child(new_high)
					meshes.clear()
					_collect(new_high, meshes)
					if meshes.is_empty():
						_budget.report_visual_install(Time.get_ticks_usec()-start,false)
						new_high.queue_free()
						_release_failed_lease()
						_retry_remaining = 3.0
						high_failures += 1
						return
					visual = new_high
					_apply_lod_bias()
					_show_high()
					_budget.report_visual_install(Time.get_ticks_usec()-start,true)
					high_visual_ready.emit()
					set_process(false)
				else:
					_budget.report_visual_install(Time.get_ticks_usec()-start,false)
					_release_failed_lease()
					_retry_remaining=2.0
	else:
		# Economy never drops the visible low state. Only remove the hidden high child.
		if is_instance_valid(visual) and _release_remaining >= 0.0:
			_release_remaining -= maxf(delta,0.0)
			if _budget.pressure >= 2 or _release_remaining <= 0.0:
				_release_high()
				set_process(false)

func _release_failed_lease() -> void:
	if is_instance_valid(_budget):_budget.cancel_visual_install(self)
	if _high_lease != 0 and is_instance_valid(_budget):
		_budget.release(_high_lease)
		_high_lease = 0
		_discard_if_unowned()

func _release_high() -> void:
	if not low_ready or not is_instance_valid(low_visual):
		return
	_show_low()
	if is_instance_valid(visual):
		visual.queue_free()
		visual = null
		meshes.clear()
		high_visual_released.emit()
	_release_remaining = -1.0
	_release_failed_lease()
	_discard_if_unowned()

func triangle_count(reduced := false) -> int:
	var total := 0
	for mi in low_meshes if reduced else meshes:
		if mi.mesh == null: continue
		for s in range(mi.mesh.get_surface_count()):
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays[Mesh.ARRAY_INDEX]!=null and not arrays[Mesh.ARRAY_INDEX].is_empty():
				total += int(arrays[Mesh.ARRAY_INDEX].size()/3)
			else:
				total += int(arrays[Mesh.ARRAY_VERTEX].size()/3)
	return total

func economy_stats() -> Dictionary:
	return {"low_ready": low_ready, "low_visible": low_ready and is_instance_valid(low_visual) and low_visual.visible,
		"high_resident": is_instance_valid(visual), "high_visible": is_instance_valid(visual) and visual.visible,
		"high_triangles_resident": triangle_count(false), "low_triangles": triangle_count(true),
		"high_failures": high_failures, "requested_high": _want_high,
		"shared_resident_lease": _shared_residency and _high_lease != 0}
