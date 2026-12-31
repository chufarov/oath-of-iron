extends Node3D
## Economy-only static interior art. Both authored path variants keep the
## complete room envelope; never remove a room holder, collider, fixture,
## NPC, state, or an active art before its replacement is complete.
## Near detail is independent of the graphics quality setting (no RAM-forced
## near downgrade). Normal-profile callers keep the original monolithic GLB.
const HIGH_ENTER := 13.0
const HIGH_EXIT := 17.0
const PREFETCH_MARGIN := 5.0
const RETRY_MS := 2500

var active_visual: Node3D
var active_low := true
var ready_ok := false
var high_path := ""
var low_path := ""
var room_kind := ""
var quality_level := 2
var _budget: Node
var _target_low := true
var _lease := 0
var _pending_path := ""
var _pending_low := true
var _prefetch_path := ""
var _retry_at := 0
var _last_distance := -1.0
var _initialized := false
var swaps := 0
var failures := 0
var canceled := 0
var prefetches := 0

func configure(manager: Node, kind: String, high: String, low: String, level: int) -> bool:
	if is_inside_tree() or not is_instance_valid(manager):
		return false
	if kind not in ["cottage", "merchant"]:
		return false
	if not ResourceLoader.exists(high, "PackedScene") or not ResourceLoader.exists(low, "PackedScene"):
		return false
	_budget = manager
	room_kind = kind
	high_path = high
	low_path = low
	quality_level = clampi(level, 0, 3)
	_initialized = true
	return true

func _ready() -> void:
	set_process(false)
	if not _initialized:
		return
	# A complete low proxy is available before room registration. Only this
	# initial small essential art loads synchronously during world construction.
	var fallback := ResourceLoader.load(low_path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
	if fallback == null:
		return
	var visual := fallback.instantiate() as Node3D
	fallback = null
	if not _valid_art(visual):
		if is_instance_valid(visual):
			visual.free()
		return
	_apply_visual_quality(visual)
	add_child(visual)
	active_visual = visual
	active_low = true
	ready_ok = true
	set_meta("static_room_stream", true)
	_budget.resource_failed.connect(_resource_failed)

func _exit_tree() -> void:
	_cancel_pending()
	_clear_prefetch()
	if is_instance_valid(_budget):
		if _budget.resource_failed.is_connected(_resource_failed):
			_budget.resource_failed.disconnect(_resource_failed)
		_budget.discard_idle(high_path)
		_budget.discard_idle(low_path)

func _valid_art(visual: Node3D) -> bool:
	if not is_instance_valid(visual):
		return false
	if visual is CollisionObject3D or not visual.find_children("*", "CollisionObject3D", true, false).is_empty():
		return false
	return visual is MeshInstance3D or not visual.find_children("*", "MeshInstance3D", true, false).is_empty()

func _apply_visual_quality(visual: Node3D) -> void:
	if not is_instance_valid(visual):
		return
	var meshes: Array[Node] = visual.find_children("*", "MeshInstance3D", true, false)
	if visual is MeshInstance3D:
		meshes.push_front(visual)
	for n in meshes:
		var mi := n as MeshInstance3D
		if room_kind == "cottage":
			mi.visibility_range_end = 0.0
			mi.visibility_range_end_margin = 0.0
			mi.lod_bias = [.45, .75, 1., 1.3][quality_level]
		else:
			mi.visibility_range_end = 0.0
			mi.visibility_range_end_margin = 0.0
			mi.lod_bias = [.46, .75, 1., 1.3][quality_level]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func apply_quality(level: int) -> void:
	quality_level = clampi(level, 0, 3)
	_apply_visual_quality(active_visual)

func _path(low: bool) -> String:
	return low_path if low else high_path

func _cancel_pending() -> void:
	if is_instance_valid(_budget):_budget.cancel_visual_install(self)
	if _lease != 0 and is_instance_valid(_budget):
		_budget.release(_lease)
		_budget.discard_idle(_pending_path)
		canceled += 1
	_lease = 0
	_pending_path = ""

func _clear_prefetch() -> void:
	if not _prefetch_path.is_empty() and is_instance_valid(_budget):
		_budget.discard_idle(_prefetch_path)
	_prefetch_path = ""

func update_camera(eye: Vector3) -> void:
	if not eye.is_finite() or not ready_ok:
		return
	update_distance(eye.distance_to(global_position + Vector3.UP * 1.5))

func update_distance(distance: float) -> void:
	if not ready_ok or not is_instance_valid(_budget) or not is_finite(distance):
		return
	if _lease != 0:_budget.prioritize(_lease,distance)
	if not _prefetch_path.is_empty() and not _budget.has_pending_or_cached(_prefetch_path):_prefetch_path=""
	var prior := _target_low
	_target_low = distance > (HIGH_ENTER if _target_low else HIGH_EXIT)
	if prior != _target_low:
		_retry_at = 0
		if _lease != 0 and _pending_low != _target_low:
			_cancel_pending()
	if active_low != _target_low:
		if not _prefetch_path.is_empty() and _prefetch_path != _path(_target_low):
			_clear_prefetch()
		if Time.get_ticks_msec() >= _retry_at:
			set_process(true)
	else:
		var approaching := _last_distance >= 0.0 and distance < _last_distance - .01
		var leaving := _last_distance >= 0.0 and distance > _last_distance + .01
		var predict := (_target_low and approaching and distance <= HIGH_ENTER + PREFETCH_MARGIN) or (not _target_low and leaving and distance >= HIGH_EXIT - PREFETCH_MARGIN)
		if predict and _budget.speculative_allowed() and _prefetch_path.is_empty():
			var path := _path(not _target_low)
			if _budget.prefetch(path, "PackedScene", distance):
				_prefetch_path = path
				prefetches += 1
		elif not _budget.speculative_allowed() or not predict:
			_clear_prefetch()
		set_process(false)
	_last_distance = distance

func _start() -> void:
	_pending_low = _target_low
	_pending_path = _path(_pending_low)
	_lease = _budget.acquire(_pending_path, "static-room:" + room_kind, "PackedScene", _last_distance)
	if _lease == 0:
		_pending_path = ""
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		set_process(false)
	elif _prefetch_path == _pending_path:
		_prefetch_path = ""

func _resource_failed(path: String, _code: int) -> void:
	if path == _prefetch_path:
		_prefetch_path = ""
	if path != _pending_path:
		return
	_cancel_pending()
	failures += 1
	_retry_at = Time.get_ticks_msec() + RETRY_MS
	set_process(false)

func _process(_delta: float) -> void:
	if not ready_ok or not is_instance_valid(_budget) or not is_instance_valid(active_visual):
		set_process(false)
		return
	if Time.get_ticks_msec() < _retry_at:
		set_process(false)
		return
	if _lease == 0:
		if active_low == _target_low:
			set_process(false)
			return
		_start()
		return
	if _pending_low != _target_low:
		_cancel_pending()
		return
	# Share the architecture main-thread grant across interiors too.
	if not _budget.request_visual_install(self,_lease,_last_distance):return
	var start_usec:=Time.get_ticks_usec()
	var packed := _budget.resource_for(_lease) as PackedScene
	if packed == null:
		_budget.report_visual_install(Time.get_ticks_usec()-start_usec,false)
		return # Shared manager performs threaded_get only after successful load.
	var visual := packed.instantiate() as Node3D
	packed = null
	_budget.release(_lease)
	_budget.discard_idle(_pending_path)
	_lease = 0
	_pending_path = ""
	if not _valid_art(visual):
		if is_instance_valid(visual):
			visual.free()
		_budget.report_visual_install(Time.get_ticks_usec()-start_usec,false)
		failures += 1
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		set_process(false)
		return
	_apply_visual_quality(visual)
	var old := active_visual
	visual.visible = false
	add_child(visual)
	visual.visible = true
	active_visual = visual
	active_low = _pending_low
	# Stable parent keeps room visibility, world transform and any independent
	# occluder. Retire only former scene art; there is never a blank frame.
	old.visible = false
	remove_child(old)
	old.queue_free()
	_budget.report_visual_install(Time.get_ticks_usec()-start_usec,true)
	swaps += 1
	set_process(false)

func stats() -> Dictionary:
	return {
		"ready": ready_ok, "room": room_kind, "active_low": active_low,
		"target_low": _target_low, "high_resident": ready_ok and not active_low,
		"low_resident": ready_ok and active_low, "swaps": swaps, "failed": failures,
		"canceled": canceled, "prefetches": prefetches, "pending": _pending_path,
		"prefetch": _prefetch_path, "lease": _lease != 0
	}
