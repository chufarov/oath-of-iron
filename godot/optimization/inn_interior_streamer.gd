extends Node
## Economy mode only: the four existing authored, state-free inn art parts.
## A single pending lease and at most one main-thread swap in a frame.
## No collision, fixture, NPC, room-holder or save state is owned here.
## The current complete visual remains until its equivalent authored LOD is ready.

const ROOT_PATH := "res://assets/interiors/inn/"
const RETRY_MS := 2500
const PREFETCH_DISTANCE := 3.0
const SAFE_PARTS := ["InnStructure", "InnFurniture", "InnHearth", "InnVessels"]
var _budget: Node
var _rows: Array[Dictionary] = []
var _target_low := false
var _target_known := false
var _lease := 0
var _pending_index := -1
var _pending_path := ""
var _pending_low := false
var _prefetch_path := ""
var _retry_at := 0
var _last_distance := -1.0
var _ready_to_stream := false
var swaps := 0
var failed := 0
var canceled := 0
var prefetches := 0
var max_pending_leases := 0

func configure(manager: Node, rows: Array[Dictionary]) -> bool:
	if is_inside_tree() or not is_instance_valid(manager) or rows.is_empty():
		return false
	# Restrict replacement to reviewed immutable source art. Any new/changed
	# component stays on the old synchronous LOD path rather than guessing.
	var seen := {}
	for row in rows:
		if bool(row.get("high_only", false)):
			continue
		var key := String(row.get("path", ""))
		if not key in SAFE_PARTS or seen.has(key):
			return false
		seen[key] = true
		if not is_instance_valid(row.get("holder")) or not is_instance_valid(row.get("visual")):
			return false
		if not ResourceLoader.exists(_path(row, false), "PackedScene") or not ResourceLoader.exists(_path(row, true), "PackedScene"):
			return false
		_rows.append(row)
	if _rows.size() != SAFE_PARTS.size():
		return false
	_budget = manager
	_target_low = bool(_rows[0].low)
	_target_known = true
	_ready_to_stream = true
	return true

func _ready() -> void:
	set_process(false)
	if _ready_to_stream and is_instance_valid(_budget):
		_budget.resource_failed.connect(_resource_failed)

func _exit_tree() -> void:
	_cancel_pending()
	_clear_prefetch()
	if is_instance_valid(_budget) and _budget.resource_failed.is_connected(_resource_failed):
		_budget.resource_failed.disconnect(_resource_failed)
	_rows.clear()

func _path(row: Dictionary, low: bool) -> String:
	return ROOT_PATH + String(row.path) + ("_LOD1" if low else "") + ".glb"

func _clear_prefetch() -> void:
	if not _prefetch_path.is_empty() and is_instance_valid(_budget):
		_budget.discard_idle(_prefetch_path)
	_prefetch_path = ""

func _cancel_pending() -> void:
	if is_instance_valid(_budget):_budget.cancel_visual_install(self)
	if _lease != 0 and is_instance_valid(_budget):
		_budget.release(_lease)
		_budget.discard_idle(_pending_path)
		canceled += 1
	_lease = 0
	_pending_index = -1
	_pending_path = ""

func _mismatch() -> int:
	for i in _rows.size():
		var row := _rows[i]
		if is_instance_valid(row.get("holder")) and is_instance_valid(row.get("visual")) and bool(row.low) != _target_low:
			return i
	return -1

## Same original thresholds: quality 0/1 always reduced; for 2/3 upgrade
## inside 12 m and retain higher detail until beyond 15 m. Logical group
## intent prevents distinct parts becoming stuck in mixed hysteresis states.
func update_distance(distance: float, quality: int) -> void:
	if not _ready_to_stream or not is_instance_valid(_budget) or not is_finite(distance):
		return
	if _lease != 0:_budget.prioritize(_lease,distance)
	if not _prefetch_path.is_empty() and not _budget.has_pending_or_cached(_prefetch_path):_prefetch_path=""
	var prior := _target_low
	_target_low = quality <= 1 or distance > (12.0 if _target_low else 15.0)
	var changed := _target_known and prior != _target_low
	_target_known = true
	if changed:
		_retry_at = 0
		if _lease != 0 and _pending_low != _target_low:
			_cancel_pending()
	var index := _mismatch()
	if index >= 0:
		# Existing speculative load for exactly this replacement is promoted by
		# acquire; other speculation is discarded, never double-requested.
		if not _prefetch_path.is_empty() and _prefetch_path != _path(_rows[index], _target_low):
			_clear_prefetch()
		if Time.get_ticks_msec() >= _retry_at:
			set_process(true)
	else:
		# Only one speculative asset, only while approaching the threshold,
		# and only when the global memory manager explicitly permits it.
		var approaching := _last_distance >= 0.0 and distance < _last_distance - .01
		var leaving := _last_distance >= 0.0 and distance > _last_distance + .01
		var predict := quality > 1 and ((_target_low and approaching and distance <= 12.0 + PREFETCH_DISTANCE) or (not _target_low and leaving and distance >= 15.0 - PREFETCH_DISTANCE))
		if predict and _budget.speculative_allowed() and _prefetch_path.is_empty():
			var path := _path(_rows[0], not _target_low)
			if _budget.prefetch(path, "PackedScene", distance):
				_prefetch_path = path
				prefetches += 1
		elif not _budget.speculative_allowed() or not predict:
			_clear_prefetch()
		set_process(false)
	_last_distance = distance

# A live graphics settings change must use the last actual camera distance,
# not the world's initial spawn position. No unnecessary near/high request.
func update_quality(quality: int) -> void:
	if _last_distance >= 0.0:
		update_distance(_last_distance, quality)

func _start(index: int) -> void:
	_pending_index = index
	_pending_low = _target_low
	_pending_path = _path(_rows[index], _pending_low)
	_lease = _budget.acquire(_pending_path, "inn-art:" + String(_rows[index].path), "PackedScene", _last_distance)
	if _lease == 0:
		_pending_index = -1
		_pending_path = ""
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		set_process(false)
		return
	max_pending_leases = maxi(max_pending_leases, 1)
	if _prefetch_path == _pending_path:
		# Active lease now protects the job.
		_prefetch_path = ""

func _resource_failed(path: String, _error_code: int) -> void:
	if _prefetch_path == path:
		_prefetch_path = ""
	if _pending_path != path:
		return
	_cancel_pending()
	failed += 1
	_retry_at = Time.get_ticks_msec() + RETRY_MS
	set_process(false)

func _process(_delta: float) -> void:
	if not _ready_to_stream or not is_instance_valid(_budget):
		set_process(false)
		return
	if Time.get_ticks_msec() < _retry_at:
		set_process(false)
		return
	if _lease == 0:
		var index := _mismatch()
		if index < 0:
			set_process(false)
			return
		_start(index)
		return
	if _pending_low != _target_low or _pending_index < 0 or _pending_index >= _rows.size():
		_cancel_pending()
		return
	var row := _rows[_pending_index]
	if not is_instance_valid(row.get("holder")) or not is_instance_valid(row.get("visual")):
		_cancel_pending()
		set_process(false)
		return
	# Share the architecture main-thread grant across interiors too.
	if not _budget.request_visual_install(self,_lease,_last_distance):return
	var start_usec:=Time.get_ticks_usec()
	var packed := _budget.resource_for(_lease) as PackedScene
	if packed == null:
		_budget.report_visual_install(Time.get_ticks_usec()-start_usec,false)
		return # only the shared memory manager calls threaded_get after LOADED
	var visual := packed.instantiate() as Node3D
	packed = null
	_budget.release(_lease)
	_budget.discard_idle(_pending_path)
	_lease = 0
	_pending_index = -1
	_pending_path = ""
	if not is_instance_valid(visual):
		_budget.report_visual_install(Time.get_ticks_usec()-start_usec,false)
		failed += 1
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		set_process(false)
		return
	# Guards against accidentally changing this path to a non-visual scene.
	if visual.find_children("*", "MeshInstance3D", true, false).is_empty() or not visual.find_children("*", "CollisionObject3D", true, false).is_empty():
		visual.free()
		_budget.report_visual_install(Time.get_ticks_usec()-start_usec,false)
		failed += 1
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		set_process(false)
		return
	var holder := row.holder as Node3D
	var previous := row.visual as Node3D
	visual.visible = false
	holder.add_child(visual)
	# Fully assembled source visual first; then retire old visual in the same
	# call. Holder's inherited visibility and occluder stay untouched.
	visual.visible = true
	row.visual = visual
	row.low = _pending_low
	previous.visible = false
	holder.remove_child(previous)
	previous.queue_free()
	_budget.report_visual_install(Time.get_ticks_usec()-start_usec,true)
	swaps += 1
	if _mismatch() < 0:
		set_process(false)

func stats() -> Dictionary:
	var matched := 0
	for row in _rows:
		if bool(row.low) == _target_low:
			matched += 1
	return {
		"swaps": swaps, "failed": failed, "canceled": canceled,
		"prefetches": prefetches, "max_pending_leases": max_pending_leases,
		"pending": _pending_path, "prefetch": _prefetch_path,
		"target_low": _target_low, "parts": _rows.size(),
		"matched_parts": matched
	}
