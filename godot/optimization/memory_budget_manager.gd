extends Node

class_name MemoryBudgetManager
## Observes host memory pressure; owns only explicitly requested resource refs.
## No scene nodes are freed, hidden, instantiated, or modified by this manager.
## All public queue/lease/cache methods run on the main thread.
signal pressure_changed(previous: int, current: int)
signal resource_ready(path: String)
signal resource_failed(path: String, error_code: int)
signal cache_reference_released(path: String)
signal resource_load_started(path: String, speculative: bool)

enum Pressure { NORMAL, WARNING, PRESSURE, CRITICAL }
enum Profile { AUTO, CONSTRAINED, BALANCED, GENEROUS }
const MIB: int = 1024 * 1024
const PROFILE_PATH := "user://memory_budget.cfg"

@export var sample_interval: float = 2.0
@export var escalation_samples: int = 2
@export var recovery_samples: int = 3
@export var recover_margin_ratio: float = 0.25
@export var recover_margin_min_bytes: int = 32 * MIB
@export var profile: Profile = Profile.AUTO
@export var read_saved_profile: bool = true
@export var log_samples: bool = false
## Optional explicit entry cap. This is a count, not a byte/RAM estimate.
@export var normal_cache_cap_override: int = -1
## Global bound on queued paths, to avoid a runaway prefetch queue.
@export var max_queued_paths: int = 64

var pressure: int = Pressure.NORMAL
var _physical_bytes: Variant = null
var _available_bytes: Variant = null # OS allocatable/commit availability, may include existing swap
var _physical_available_bytes: Variant = null # separately measured physical availability where supported
var _pressure_bytes: Variant = null
var _pressure_source := "unknown"
var _free_bytes: Variant = null
var _rss_bytes: Variant = null
var _static_bytes: Variant = null
var _render_bytes: Variant = null
var _render_texture_bytes: Variant = null
var _render_buffer_bytes: Variant = null
var _sample_valid := false
var _sample_age := 0.0
var _idle_trim_age := 0.0
var _up_target := -1
var _up_count := 0
var _down_count := 0
var _thresholds: Dictionary = {}
var _entries: Dictionary = {} # path -> resource (one owned ref), last-used serial
var _handles: Dictionary = {} # opaque token -> path/owner/kind
var _queued: Dictionary = {} # path -> kind/sequence/type
var _inflight: Dictionary = {}
var _discard_when_idle: Dictionary = {}
var _serial := 0
var _token_seq := 0
var _requests_started := 0
var _requests_completed := 0
var _requests_failed := 0
var _get_after_loaded := 0
var _failed_terminal_collected := 0
var _released_cache_refs := 0
var _skipped_external_refs := 0
# A separate admission step for main-thread visual instantiation, not another
# loader/cache. Weak owner identity and existing resource lease only.
var _visual_requests: Dictionary = {}
var _visual_grant_owner := 0
var _visual_grant_token := 0
var _visual_scheduled_frame := -1
var _visual_consumed_frame := -1
var _visual_admissions := 0
var _visual_completed := 0
var _visual_failed := 0
var _visual_queue_peak := 0
var _visual_install_us_total := 0
var _visual_install_us_max := 0
var _visual_install_frame_peak := 0
var _visual_installs_this_frame := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if read_saved_profile:
		load_profile()
	log_samples = log_samples or "--memory-telemetry" in OS.get_cmdline_user_args()
	sample_live()

func _process(delta: float) -> void:
	_sample_age += maxf(delta, 0.0)
	if _sample_age >= maxf(sample_interval, 0.25):
		_sample_age = 0.0
		sample_live()
	# Poll only while actual threaded work exists. Idle cache entries with live
	# external refs do not need an eviction scan at the render frequency.
	if not _inflight.is_empty() or not _queued.is_empty():
		pump()
	elif not _discard_when_idle.is_empty() or _entries.size() > cache_target():
		_idle_trim_age += maxf(delta, 0.0)
		if _idle_trim_age >= 0.25:
			_idle_trim_age = 0.0
			trim_cache()
	else:
		_idle_trim_age = 0.0
	if not _visual_requests.is_empty():_schedule_visual_install()

func _exit_tree() -> void:
	# No new load is started during teardown. Collect only terminal requests,
	# even on failure, to release user-thread tokens. Bound shutdown waiting;
	# never add this delay to the gameplay path.
	set_process(false)
	_visual_requests.clear()
	_visual_grant_owner=0;_visual_grant_token=0
	_queued.clear()
	var deadline:=Time.get_ticks_msec()+2000
	while not _inflight.is_empty():
		for path in _inflight.keys():
			var status:=ResourceLoader.load_threaded_get_status(path)
			if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
			if status in [ResourceLoader.THREAD_LOAD_LOADED,ResourceLoader.THREAD_LOAD_FAILED]:
				var _terminal=ResourceLoader.load_threaded_get(path)
			_inflight.erase(path)
		if _inflight.is_empty() or Time.get_ticks_msec()>=deadline:break
		OS.delay_msec(2)
	if not _inflight.is_empty():push_warning("MemoryBudget: shutdown left %d requests still in progress"%_inflight.size())
	_handles.clear()
	_entries.clear()
	_discard_when_idle.clear()


func _main_thread() -> bool:
	return Thread.is_main_thread()

func _known_bytes(value: Variant) -> Variant:
	if value is int and value >= 0:
		return value
	if value is float and is_finite(value) and value >= 0.0:
		return int(value)
	return null

func _monitor_bytes(monitor: int) -> Variant:
	var v := float(Performance.get_monitor(monitor))
	# Some monitors report zero on unsupported renderer/export. Do not invent 0 B usage.
	return int(v) if is_finite(v) and v > 0.0 else null

func _linux_kib_field(file_path: String, field: String) -> Variant:
	if OS.get_name() != "Linux":
		return null
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return null
	while not file.eof_reached():
		var line := file.get_line()
		if line.begins_with(field+":"):
			var parts := line.substr(field.length()+1).strip_edges().split(" ", false)
			if not parts.is_empty() and parts[0].is_valid_int() and int(parts[0]) >= 0:
				return int(parts[0]) * 1024
			return null
	return null

func sample_live() -> void:
	if not _main_thread(): return
	var info := OS.get_memory_info()
	_rss_bytes = _linux_kib_field("/proc/self/status", "VmRSS")
	info["physical_available"] = _linux_kib_field("/proc/meminfo", "MemAvailable")
	_static_bytes = _monitor_bytes(Performance.MEMORY_STATIC)
	# Video memory is a distinct rendering monitor; it is not additional process RSS.
	_render_bytes = _monitor_bytes(Performance.RENDER_VIDEO_MEM_USED)
	_render_texture_bytes = _monitor_bytes(Performance.RENDER_TEXTURE_MEM_USED)
	_render_buffer_bytes = _monitor_bytes(Performance.RENDER_BUFFER_MEM_USED)
	ingest_host_sample(info)
	if log_samples:
		print("MEMORY_BUDGET ", JSON.stringify(snapshot()))

## Public deterministic test/integration input. Raw OS host memory plus optional
## independently measured physical_available; OS.available is NOT physical available.
## No synthetic values are used by sample_live. Unknown available does not imply pressure.
func ingest_host_sample(info: Dictionary) -> void:
	if not _main_thread(): return
	_physical_bytes = _known_bytes(info.get("physical"))
	_available_bytes = _known_bytes(info.get("available"))
	_free_bytes = _known_bytes(info.get("free"))
	_physical_available_bytes = _known_bytes(info.get("physical_available"))
	_pressure_bytes = null
	_pressure_source = "unknown"
	if _physical_bytes != null and int(_physical_bytes) > 0:
		if _physical_available_bytes != null and int(_physical_available_bytes) <= int(_physical_bytes):
			_pressure_bytes = _physical_available_bytes
			_pressure_source = "physical_available (Linux MemAvailable in live sampler)"
		elif _free_bytes != null and int(_free_bytes) <= int(_physical_bytes):
			_pressure_bytes = _free_bytes
			_pressure_source = "OS free physical (conservative lower bound)"
	_sample_valid = _pressure_bytes != null
	if not _sample_valid:
		_thresholds.clear()
		_up_count = 0
		_up_target = -1
		_down_count = 0
		return # hold last pressure level; suspend speculative requests
	_thresholds = thresholds_for(int(_physical_bytes), _pressure_source.begins_with("OS free"))
	var available := int(_pressure_bytes)
	var target := Pressure.NORMAL
	if available <= int(_thresholds.critical): target = Pressure.CRITICAL
	elif available <= int(_thresholds.pressure): target = Pressure.PRESSURE
	elif available <= int(_thresholds.warning): target = Pressure.WARNING
	if target > pressure:
		_down_count = 0
		if target == Pressure.CRITICAL:
			_set_pressure(target) # immediate emergency, no averaging
			return
		if _up_target != target:
			_up_target = target
			_up_count = 1
		else:
			_up_count += 1
		if _up_count >= maxi(escalation_samples, 1):
			_set_pressure(target)
	elif target < pressure:
		_up_count = 0
		_up_target = -1
		var enter: int = [0, int(_thresholds.warning), int(_thresholds.pressure), int(_thresholds.critical)][pressure]
		var margin := maxi(int(float(enter) * maxf(recover_margin_ratio, 0.0)), maxi(recover_margin_min_bytes, 0))
		if available > enter + margin:
			_down_count += 1
			if _down_count >= maxi(recovery_samples, 1):
				_set_pressure(pressure - 1) # one level per recovery interval
		else:
			_down_count = 0
	else:
		_up_count = 0
		_up_target = -1
		_down_count = 0

static func thresholds_for(physical: int, free_lower_bound: bool = false) -> Dictionary:
	# Both ratios and capped reserves: a 128GB system must not be forced into
	# pressure merely because its percentage is small, and a 4GB system needs headroom.
	# On extremely small/virtual memory reports use ratios, keep ordering strict.
	# Free-only lower-bound policy uses lower reserves to avoid mistaking easily
	# reclaimable filesystem/cache pages for sustained pressure.
	var warning := mini(physical / 3, clampi(int(float(physical) * (0.08 if free_lower_bound else 0.18)), (128 if free_lower_bound else 384) * MIB, (1024 if free_lower_bound else 2048) * MIB))
	var press := mini(warning - 1, clampi(int(float(physical) * (0.04 if free_lower_bound else 0.10)), (64 if free_lower_bound else 192) * MIB, (512 if free_lower_bound else 1024) * MIB))
	var crit := mini(press - 1, clampi(int(float(physical) * (0.02 if free_lower_bound else 0.05)), (32 if free_lower_bound else 96) * MIB, (256 if free_lower_bound else 512) * MIB))
	return {"warning": maxi(0, warning), "pressure": maxi(0, press), "critical": maxi(0, crit)}

func _set_pressure(next: int) -> void:
	if next == pressure:
		return
	var before := pressure
	pressure = next
	_up_target = -1
	_up_count = 0
	_down_count = 0
	pressure_changed.emit(before, pressure)
	trim_cache()

func profile_name(value: int = -1) -> String:
	var p := int(profile) if value < 0 else value
	return ["AUTO", "CONSTRAINED", "BALANCED", "GENEROUS"][clampi(p, 0, 3)]

func set_memory_profile(value: int) -> bool:
	if not _main_thread() or value < 0 or value > 3:
		return false
	profile = value as Profile
	trim_cache()
	return true

func load_profile(path: String = PROFILE_PATH) -> Error:
	var cfg := ConfigFile.new()
	var result := cfg.load(path)
	if result != OK:
		return result
	var p: Variant = cfg.get_value("memory", "profile", Profile.AUTO)
	if p is int and p >= 0 and p <= 3:
		set_memory_profile(p)
		return OK
	return ERR_INVALID_DATA

func save_profile(path: String = PROFILE_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("memory", "profile", int(profile))
	return cfg.save(path)

func _effective_profile() -> int:
	if profile != Profile.AUTO:
		return profile
	if _physical_bytes == null or int(_physical_bytes) <= 6 * 1024 * MIB:
		return Profile.CONSTRAINED
	if int(_physical_bytes) <= 12 * 1024 * MIB:
		return Profile.BALANCED
	return Profile.GENEROUS

func cache_target() -> int:
	var cap: int = normal_cache_cap_override if normal_cache_cap_override >= 0 else [4, 4, 8, 16][_effective_profile()]
	match pressure:
		Pressure.WARNING: return cap / 2
		Pressure.PRESSURE: return cap / 4
		Pressure.CRITICAL: return 0
	return cap

func inflight_limit() -> int:
	if pressure != Pressure.NORMAL or not _sample_valid:
		return 1
	return 1 if _effective_profile() == Profile.CONSTRAINED else 2

func speculative_allowed() -> bool:
	return _sample_valid and pressure == Pressure.NORMAL

func _path(path: String) -> String:
	if not path.begins_with("res://") or path.contains(".."):
		return ""
	return path.simplify_path()

func _touch(path: String) -> void:
	_serial += 1
	_entries[path]["last"] = _serial

func _has_handle(path: String) -> bool:
	for h in _handles.values():
		if h.path == path:
			return true
	return false

## Acquire a required lease *before* resource loading; protects delivery under CRITICAL.
## Returns opaque token, 0 on invalid path or full required queue.
func acquire(path: String, owner: String, type_hint: String = "", distance: float = INF) -> int:
	return _acquire(path, owner, "lease", type_hint, distance)

## A pin is a long-lived lease for invariant/always-present data. Release explicitly.
func pin(path: String, owner: String, type_hint: String = "") -> int:
	return _acquire(path, owner, "pin", type_hint, INF)

func _acquire(raw_path: String, owner: String, kind: String, type_hint: String, distance: float) -> int:
	if not _main_thread():
		return 0
	var path := _path(raw_path)
	if path.is_empty() or owner.is_empty() or not ResourceLoader.exists(path, type_hint):
		return 0
	_token_seq += 1
	var token := _token_seq
	_handles[token] = {"path": path, "owner": owner, "kind": kind, "distance": _valid_distance(distance)}
	if not _enqueue(path, false, type_hint, distance):
		_handles.erase(token)
		return 0
	return token

func prefetch(raw_path: String, type_hint: String = "", distance: float = INF) -> bool:
	if not _main_thread():
		return false
	var path := _path(raw_path)
	if path.is_empty() or not ResourceLoader.exists(path, type_hint):
		return false
	return _enqueue(path, true, type_hint, distance)

func _valid_distance(value: float) -> float:
	return maxf(value,0.0) if is_finite(value) else INF

# Existing lease can move during a queued load. Required path priority is the
# nearest current live lease; generic/pinned resources default to FIFO (INF).
func prioritize(token: int, distance: float) -> void:
	if not _main_thread() or not _handles.has(token): return
	_handles[token]["distance"] = _valid_distance(distance)

func _enqueue(path: String, speculative: bool, type_hint: String, distance: float) -> bool:
	_discard_when_idle.erase(path)
	if _entries.has(path):
		_touch(path)
		return true
	if _inflight.has(path):
		if not speculative: _inflight[path]["speculative"] = false
		return true
	if _queued.has(path):
		if not speculative: _queued[path]["speculative"] = false
		_queued[path]["distance"] = minf(float(_queued[path].get("distance",INF)),_valid_distance(distance))
		return true
	if _queued.size() >= maxi(max_queued_paths, 1):
		if speculative: return false
		# Prioritize real player demand by removing the oldest still-unstarted prefetch.
		var oldest := ""
		var seq := 9223372036854775807
		for p in _queued:
			if _queued[p].speculative and int(_queued[p].seq) < seq:
				seq = int(_queued[p].seq)
				oldest = p
		if oldest.is_empty(): return false
		_queued.erase(oldest)
	_serial += 1
	_queued[path] = {"speculative": speculative, "type": type_hint, "seq": _serial, "distance": _valid_distance(distance)}
	return true

func resource_for(token: int) -> Resource:
	if not _main_thread() or not _handles.has(token):
		return null
	var path: String = _handles[token].path
	if not _entries.has(path):
		return null
	_touch(path)
	return _entries[path].resource as Resource

func release(token: int) -> bool:
	if not _main_thread() or not _handles.has(token):
		return false
	var path: String = _handles[token].path
	_handles.erase(token)
	if _queued.has(path) and not _has_handle(path) and not _queued[path].speculative:
		# No active requester for a not-yet-started required job.
		_queued.erase(path)
	return true

## Drop a still-queued prefetch; inflight requests cannot be cancelled by Godot.
## Mark completed/idle cache ref for release even below normal target.
func discard_idle(raw_path: String) -> void:
	if not _main_thread(): return
	var path := _path(raw_path)
	if path.is_empty() or _has_handle(path): return
	if _queued.has(path) and _queued[path].speculative:
		_queued.erase(path)
	if _entries.has(path) or _inflight.has(path):
		_discard_when_idle[path] = true

func is_cached(raw_path: String) -> bool:
	return _entries.has(_path(raw_path))

func has_pending_or_cached(raw_path: String) -> bool:
	var path := _path(raw_path)
	return _entries.has(path) or _queued.has(path) or _inflight.has(path)

## Architecture requests admission only when its required lease is already loaded.
## A previous-frame request is selected nearest-first; exact frame consumed guard
## also handles manual pumps/process order. No PackedScene retrieved before grant.
func request_visual_install(owner: Node, token: int, distance: float) -> bool:
	if not _main_thread() or not is_instance_valid(owner) or not _handles.has(token):
		return false
	var path: String = _handles[token].path
	if not _entries.has(path):
		return false
	var key := owner.get_instance_id()
	var frame := Engine.get_process_frames()
	if _visual_grant_owner == key and _visual_grant_token == token and _visual_consumed_frame != frame:
		_visual_consumed_frame = frame
		_visual_installs_this_frame = 1
		_visual_install_frame_peak = maxi(_visual_install_frame_peak,_visual_installs_this_frame)
		_visual_grant_owner = 0
		_visual_grant_token = 0
		_visual_requests.erase(key)
		_visual_admissions += 1
		return true
	if not _visual_requests.has(key):
		_serial += 1
		_visual_requests[key] = {"owner": weakref(owner), "token": token, "distance": _valid_distance(distance), "seq": _serial}
	else:
		_visual_requests[key]["token"] = token
		_visual_requests[key]["distance"] = _valid_distance(distance)
	_visual_queue_peak = maxi(_visual_queue_peak,_visual_requests.size())
	return false

func cancel_visual_install(owner: Node) -> void:
	if not _main_thread() or not is_instance_valid(owner): return
	var key := owner.get_instance_id()
	_visual_requests.erase(key)
	if _visual_grant_owner==key:
		_visual_grant_owner=0;_visual_grant_token=0

func report_visual_install(elapsed_usec: int, success: bool) -> void:
	if not _main_thread(): return
	if success:_visual_completed+=1
	else:_visual_failed+=1
	var us:=maxi(elapsed_usec,0)
	_visual_install_us_total+=us
	_visual_install_us_max=maxi(_visual_install_us_max,us)

func _schedule_visual_install() -> void:
	var frame := Engine.get_process_frames()
	if _visual_scheduled_frame==frame:return
	_visual_scheduled_frame=frame
	if _visual_consumed_frame==frame:return
	_visual_grant_owner=0;_visual_grant_token=0
	var best_distance:=INF
	var best_seq:=9223372036854775807
	for key in _visual_requests.keys():
		var row: Dictionary = _visual_requests[key]
		var owner: Object = row.owner.get_ref()
		var token:=int(row.token)
		if not is_instance_valid(owner) or not _handles.has(token):
			_visual_requests.erase(key);continue
		if not _entries.has(_handles[token].path):
			_visual_requests.erase(key);continue
		var distance:=float(row.distance)
		if _visual_grant_owner==0 or distance<best_distance or (distance==best_distance and int(row.seq)<best_seq):
			_visual_grant_owner=int(key)
			_visual_grant_token=token
			best_distance=distance;best_seq=int(row.seq)

func _select_next() -> String:
	var best := ""
	var best_priority := 2
	var best_distance := INF
	var best_seq := 9223372036854775807
	for path in _queued:
		var job: Dictionary = _queued[path]
		var priority := 1 if bool(job.speculative) else 0
		if priority == 1 and not speculative_allowed():
			continue
		var distance:=float(job.get("distance",INF))
		if priority==0:
			# Actual current lease distances override stale speculative estimates.
			distance=INF
			for handle in _handles.values():
				if handle.path==path:distance=minf(distance,float(handle.get("distance",INF)))
		if priority < best_priority or (priority == best_priority and (distance<best_distance or (distance==best_distance and int(job.seq)<best_seq))):
			best = path
			best_priority = priority
			best_distance = distance
			best_seq = int(job.seq)
	return best

## Main-thread pump: poll, take only finished requests, then start bounded jobs.
func pump() -> void:
	if not _main_thread(): return
	if _inflight.is_empty() and _queued.is_empty() and _discard_when_idle.is_empty() and _entries.size() <= cache_target():
		if not _visual_requests.is_empty():_schedule_visual_install()
		return
	for path in _inflight.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			# Never call load_threaded_get before LOADED, avoiding blocking the frame.
			_get_after_loaded += 1
			var r := ResourceLoader.load_threaded_get(path)
			var job: Dictionary = _inflight[path]
			_inflight.erase(path)
			if r == null:
				_requests_failed += 1
				resource_failed.emit(path, ERR_CANT_ACQUIRE_RESOURCE)
			else:
				_requests_completed += 1
				# An in-flight prefetch cannot be cancelled by Godot. After pressure rises
				# finish safely and only keep it if there is an actual active requester.
				if _has_handle(path) or not job.speculative or speculative_allowed():
					_serial += 1
					_entries[path] = {"resource": r, "last": _serial}
					resource_ready.emit(path)
		else:
			if status == ResourceLoader.THREAD_LOAD_FAILED:
				# 4.8 source: user token RC decremented by get; terminal FAILED
				# is complete, unlike IN_PROGRESS. Collect null to release our token.
				# Never collect a nonterminal or missing token.
				ResourceLoader.load_threaded_get(path)
				_failed_terminal_collected += 1
			_inflight.erase(path)
			_requests_failed += 1
			resource_failed.emit(path, ERR_CANT_ACQUIRE_RESOURCE)
	while _inflight.size() < inflight_limit():
		var path := _select_next()
		if path.is_empty(): break
		var job: Dictionary = _queued[path]
		_queued.erase(path)
		# Reuse an existing engine resource identity, never replace shared active resources.
		var err := ResourceLoader.load_threaded_request(path, String(job.type), false, ResourceLoader.CACHE_MODE_REUSE)
		if err == OK:
			_inflight[path] = job
			_requests_started += 1
			resource_load_started.emit(path,bool(job.speculative))
		else:
			_requests_failed += 1
			resource_failed.emit(path, err)
	trim_cache()
	if not _visual_requests.is_empty():_schedule_visual_install()

func _can_release_cache_ref(path: String) -> bool:
	if _has_handle(path): return false
	var entry: Dictionary = _entries[path]
	var resource: Resource = entry.resource
	if resource == null: return true
	# One cache reference plus this local temporary. Any additional refs (node property,
	# external holder, engine worker) conservatively block eviction. It is an extra guard,
	# not proof of process RAM reclamation; never free()/take_over_path()/replace datasets.
	if resource.get_reference_count() > 2:
		_skipped_external_refs += 1
		return false
	return true

## Evicts only this manager's idle references, oldest first; no manual GC/RAM trimming.
func trim_cache() -> int:
	if not _main_thread(): return 0
	var removed := 0
	for path in _discard_when_idle.keys():
		if _inflight.has(path): continue
		if not _entries.has(path):
			_discard_when_idle.erase(path)
			continue
		if _can_release_cache_ref(path):
			_entries.erase(path)
			_discard_when_idle.erase(path)
			removed += 1
			_released_cache_refs += 1
			cache_reference_released.emit(path)
	var target := cache_target()
	while _entries.size() > target:
		var oldest := ""
		var seq := 9223372036854775807
		for path in _entries:
			if int(_entries[path].last) < seq and _can_release_cache_ref(path):
				oldest = path
				seq = int(_entries[path].last)
		if oldest.is_empty():
			break # live refs/leases take precedence over the count cap
		_entries.erase(oldest)
		removed += 1
		_released_cache_refs += 1
		cache_reference_released.emit(oldest)
	return removed

func snapshot() -> Dictionary:
	var lease_count := 0
	var pin_count := 0
	for h in _handles.values():
		if h.kind == "pin": pin_count += 1
		else: lease_count += 1
	return {
		"profile": profile_name(), "effective_profile": profile_name(_effective_profile()),
		"pressure": ["NORMAL", "WARNING", "PRESSURE", "CRITICAL"][pressure],
		"pressure_measurement_known": _sample_valid, "pressure_basis_bytes": _pressure_bytes, "pressure_basis_source": _pressure_source,
		"host_physical_bytes": _physical_bytes, "host_os_allocatable_bytes": _available_bytes,
		"host_physical_available_bytes": _physical_available_bytes, "host_free_physical_bytes": _free_bytes,
		"process_resident_bytes": _rss_bytes, "process_resident_source": "Linux VmRSS" if _rss_bytes != null else "unknown",
		"engine_static_allocated_bytes": _static_bytes, "render_video_bytes": _render_bytes,
		"render_texture_bytes": _render_texture_bytes, "render_buffer_bytes": _render_buffer_bytes,
		"thresholds_bytes": _thresholds.duplicate(), "cache_entries": _entries.size(),
		"cache_target_entries": cache_target(), "lease_count": lease_count, "pin_count": pin_count,
		"queued_paths": _queued.size(), "inflight_paths": _inflight.size(),
		"inflight_limit": inflight_limit(), "speculative_allowed": speculative_allowed(),
		"requests_started": _requests_started, "requests_completed": _requests_completed,
		"requests_failed": _requests_failed, "gets_after_loaded": _get_after_loaded, "failed_terminal_collected": _failed_terminal_collected,
		"cache_refs_released": _released_cache_refs, "eviction_external_ref_skips": _skipped_external_refs,
		"visual_admission_queue": _visual_requests.size(), "visual_admission_queue_peak": _visual_queue_peak,
		"visual_admissions": _visual_admissions, "visual_installs_completed": _visual_completed,
		"visual_installs_failed": _visual_failed, "visual_install_us_total": _visual_install_us_total,
		"visual_install_us_max": _visual_install_us_max, "visual_install_frame_peak": _visual_install_frame_peak
	}

