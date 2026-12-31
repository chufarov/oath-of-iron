extends RefCounted
## Persistent user's independent graphics and memory choices. Old display.cfg
## quality remains authoritative for all preexisting rendering systems.
const DisplayConfig=preload("res://display_config.gd")
const BENCH_SNAPSHOT_PREFIX:="--bench-snapshot="
const PATH:="user://performance.cfg"
const TARGETS:=[0,30,40,45,60,75,90,120,144]
const PROFILES:=["auto","low_memory","low","medium","high","ultra","cinematic","custom"]
const NAMES:={"auto":"Автоматический","low_memory":"Экономичный","low":"Низкий","medium":"Средний","high":"Высокий","ultra":"Ультра","cinematic":"Кинематографический","custom":"Пользовательский"}
const LEVELS:={"low_memory":0,"low":0,"medium":1,"high":2,"ultra":3,"cinematic":3}
var profile:="custom"
var selected_level:=1
var memory_policy:="auto"
var room_streaming:=false
var fps_limit:=0
var vsync:=true
var target_fps:=30
var auto_note:=""

func load_values(level:int,path:=PATH)->void:
	var cfg:=ConfigFile.new();cfg.load(path)
	selected_level=clampi(level,0,3)
	var selected:String=str(cfg.get_value("graphics","profile","custom"))
	if selected in PROFILES and int(cfg.get_value("graphics","selected_level",selected_level))==selected_level:profile=selected
	else:profile="custom"
	memory_policy=str(cfg.get_value("memory","policy","auto"))
	if memory_policy not in ["auto","economy","normal"]:memory_policy="auto"
	room_streaming=bool(cfg.get_value("memory","experimental_room_streaming",false))
	fps_limit=int(cfg.get_value("display","fps_limit",0))
	if fps_limit not in TARGETS:fps_limit=0
	vsync=bool(cfg.get_value("display","vsync",true))
	target_fps=int(cfg.get_value("benchmark","target",30))
	if target_fps not in TARGETS or target_fps==0:target_fps=30

func save_values(path:=PATH)->bool:
	var cfg:=ConfigFile.new();cfg.load(path)
	cfg.set_value("graphics","profile",profile);cfg.set_value("graphics","selected_level",selected_level)
	cfg.set_value("memory","policy",memory_policy)
	cfg.set_value("memory","experimental_room_streaming",room_streaming)
	cfg.set_value("display","fps_limit",fps_limit);cfg.set_value("display","vsync",vsync)
	cfg.set_value("benchmark","target",target_fps)
	return cfg.save(path)==OK

func effective_memory()->String:
	if memory_policy!="auto":return memory_policy
	# Auto budgets the resource queue from measured host memory, but do not
	# enable streaming LODs based only on RAM. The first paired full-world
	# headless runs saved allocator bytes but not process RSS; opt in until
	# the actual hardware test confirms streaming is the preferable policy.
	return "normal"

func memory_label()->String:
	return ("Авто · " if memory_policy=="auto" else "")+("Экономия RAM" if effective_memory()=="economy" else "Обычная память")

func choose_profile(id:String)->int:
	if id not in PROFILES:return selected_level
	profile=id
	if id=="low_memory":memory_policy="economy"
	if LEVELS.has(id):selected_level=int(LEVELS[id])
	elif id=="auto":selected_level=recommendation(selected_level)
	return selected_level

func set_custom_level(level:int)->void:
	profile="custom";selected_level=clampi(level,0,3)

func cycle_memory()->void:
	var choices:=["auto","economy","normal"]
	memory_policy=choices[(choices.find(memory_policy)+1)%choices.size()]
	if profile=="low_memory" and memory_policy!="economy":profile="custom"

func apply_display()->void:
	Engine.max_fps=fps_limit
	if DisplayServer.get_name()!="headless":DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)

# Read prior benchmark reports only from this game's local user directory;
# compare renderer/hardware, require actual graphics and sufficient frame count.
# No automatic guess from RAM alone, no extrapolated frame rate.
func recommendation(fallback:int)->int:
	auto_note="Нет сопоставимого аппаратного теста. Оставлено текущее качество; выполните тест."
	var dir:=DirAccess.open("user://benchmarks")
	if dir==null:return fallback
	var names:=dir.get_directories();names.sort();names.reverse()
	var best:=-1;var fastest:=-1;var fastest_ms:=INF
	var gpu:=RenderingServer.get_video_adapter_name()
	if DisplayServer.get_name()=="headless" or gpu.is_empty() or gpu.to_lower().contains("llvmpipe") or gpu.to_lower().contains("swiftshader") or gpu.to_lower().contains("software") or gpu.to_lower().contains("warp") or gpu.to_lower().contains("lavapipe") or gpu.to_lower().contains("basic render"):return fallback
	var paths:PackedStringArray=[]
	for name_ in names.slice(0,20):
		var folder:="user://benchmarks/"+name_
		paths.append(folder+"/summary.json")
		paths.append(folder+"/normal/summary.json")
		paths.append(folder+"/economy/summary.json")
	for path in paths:
		if not FileAccess.file_exists(path):continue
		var report:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
		if not report is Dictionary or not report.get("metadata") is Dictionary or not report.get("scenarios") is Array:continue
		var m:Dictionary=report.metadata
		if m.get("mode")!="graphical" or not bool(m.get("native_game_physics",false)) or int(m.get("frames_per_view",0))<100:continue
		# An individual capped/custom/Cinematic run is useful to the player,
		# but is not a comparable standard-profile throughput sample.
		if m.get("display_policy")!="uncapped benchmark" or bool(m.get("cinematic",false)) or bool(m.get("occlusion",false)):continue
		if not m.get("graphics_controls",{}) is Dictionary or not m.get("graphics_controls",{}).is_empty():continue
		if memory_policy!="auto" and m.get("memory_policy")!=memory_policy:continue
		if memory_policy=="auto" and m.get("memory_policy")!="normal":continue
		if str(m.get("gpu",""))!=gpu or str(m.get("renderer",""))!=RenderingServer.get_current_rendering_method() or str(m.get("cpu_name",""))!=OS.get_processor_name():continue
		var viewport:=str((Engine.get_main_loop() as SceneTree).root.get_visible_rect().size)
		if str(m.get("viewport",""))!=viewport:continue
		var q:=int(m.get("quality",-1))
		if q<0 or q>3 or report.scenarios.size()<6:continue
		var worst:=0.;var valid:=true
		for sample in report.scenarios:
			if not sample is Dictionary or not bool(sample.get("valid_view",false)) or not bool(sample.get("zone_matches",false)) or not bool(sample.get("placement_matches",false)) or float(sample.get("wall_p95_ms",0.))<=0.:valid=false;break
			worst=maxf(worst,float(sample.wall_p95_ms))
		if not valid:continue
		if worst<fastest_ms:fastest_ms=worst;fastest=q
		if worst<=1000./float(target_fps):best=maxi(best,q)
	if best>=0:
		auto_note="Выбрано среди реально измеренных профилей по p95 кадров для цели %d FPS."%target_fps
		return best
	if fastest>=0:
		auto_note="Ни один измеренный профиль не достиг цели; выбран самый быстрый проверенный вариант."
		return fastest
	return fallback

## Immutable command-line snapshot. No ConfigFile writes: the chosen
## profile, memory policy and display mode are applied before city creation.
func benchmark_snapshot(level:int,renderer:String,size:Vector2i,fullscreen:bool,respect_display:=true,graphics_controls:Dictionary={})->Dictionary:
	var q:=clampi(level,0,3)
	return {"version":1,"quality":q,"profile":profile if selected_level==q else "custom","memory_policy":memory_policy,"room_streaming":room_streaming,"fps_limit":fps_limit,"vsync":vsync,"target_fps":target_fps,"renderer":renderer,"width":clampi(size.x,320,7680),"height":clampi(size.y,200,4320),"fullscreen":fullscreen,"respect_display":respect_display,"graphics_controls":graphics_controls.duplicate(true)}

static func snapshot_requested(args:PackedStringArray)->bool:
	for a in args:
		if a.begins_with(BENCH_SNAPSHOT_PREFIX):return true
	return false

static func snapshot_from_args(args:PackedStringArray)->Dictionary:
	for a in args:
		if not a.begins_with(BENCH_SNAPSHOT_PREFIX):continue
		var token:=a.trim_prefix(BENCH_SNAPSHOT_PREFIX)
		if token.length()>4096:return {}
		var decoded:Variant=JSON.parse_string(Marshalls.base64_to_utf8(token))
		return validate_snapshot(decoded)
	return {}

static func validate_snapshot(raw:Variant)->Dictionary:
	if not raw is Dictionary:return {}
	if not raw.get("version") is int and not raw.get("version") is float:return {}
	if float(raw.version)!=1.:return {}
	if not raw.get("quality") is float and not raw.get("quality") is int:return {}
	var q:=int(raw.quality)
	if float(raw.quality)!=float(q) or q<0 or q>3:return {}
	var p:=str(raw.get("profile",""))
	if p not in PROFILES:return {}
	if LEVELS.has(p) and int(LEVELS[p])!=q:return {}
	var memory:=str(raw.get("memory_policy",""))
	if memory not in ["auto","normal","economy"]:return {}
	var method:=str(raw.get("renderer",""))
	if method not in ["gl_compatibility","forward_plus","mobile"]:return {}
	for key in ["width","height","fps_limit","target_fps"]:
		if not raw.get(key) is int and not raw.get(key) is float:return {}
		if float(raw[key])!=float(int(raw[key])):return {}
	var width:=int(raw.width);var height:=int(raw.height)
	if width<320 or width>7680 or height<200 or height>4320:return {}
	var cap:=int(raw.fps_limit);var target:=int(raw.target_fps)
	if cap not in TARGETS or target not in TARGETS or target==0:return {}
	for key in ["vsync","fullscreen","respect_display"]:
		if not raw.get(key) is bool:return {}
	if not raw.get("room_streaming",false) is bool:return {}
	var custom:Variant=raw.get("graphics_controls",{})
	if not custom is Dictionary:return {}
	var limits:Dictionary={"shadows":3,"lighting":3,"reflections":3,"vegetation":3,"distance":3,"msaa":2,"particles":2,"secondary":1,"anisotropy":4}
	var normalized:Dictionary={}
	for key in custom:
		if not limits.has(key):return {}
		var value:Variant=custom[key]
		if not value is int and not value is float:return {}
		var v:=int(value)
		if float(v)!=float(value) or v< -1 or v>int(limits[key]):return {}
		if v>=0:normalized[key]=v
	return {"version":1,"quality":q,"profile":p,"memory_policy":memory,"room_streaming":bool(raw.get("room_streaming",false)),"fps_limit":cap,"vsync":raw.vsync,"target_fps":target,"renderer":method,"width":width,"height":height,"fullscreen":raw.fullscreen,"respect_display":raw.respect_display,"graphics_controls":normalized}

func apply_benchmark_snapshot(snapshot:Dictionary)->void:
	selected_level=int(snapshot.quality)
	profile=str(snapshot.profile)
	memory_policy=str(snapshot.memory_policy)
	room_streaming=bool(snapshot.get("room_streaming",false))
	fps_limit=int(snapshot.fps_limit)
	vsync=bool(snapshot.vsync)
	target_fps=int(snapshot.target_fps)

static func selected_benchmark_snapshot(level:int,renderer:="",size:=Vector2i.ZERO,fullscreen:Variant=null)->Dictionary:
	var settings=load("res://optimization/performance_settings.gd").new()
	settings.load_values(DisplayConfig.load_quality())
	var method:=renderer if not renderer.is_empty() else RenderingServer.get_current_rendering_method()
	if method not in ["gl_compatibility","forward_plus","mobile"]:method="gl_compatibility"
	var window_size:=size
	if window_size==Vector2i.ZERO:
		window_size=DisplayServer.window_get_size() if DisplayServer.get_name()!="headless" else DisplayConfig.load_window_size()
	if window_size.x<320 or window_size.y<200:window_size=DisplayConfig.load_window_size()
	var full:bool=DisplayConfig.load_fullscreen() if fullscreen==null else bool(fullscreen)
	var custom:Dictionary={}
	if ResourceLoader.exists("res://optimization/graphics_controls.gd"):
		var controls=load("res://optimization/graphics_controls.gd").new()
		controls.load_values()
		custom=controls.snapshot()
	return settings.benchmark_snapshot(level,method,window_size,full,true,custom)

static func benchmark_process_args(snapshot:Dictionary,compare:=false,extra:PackedStringArray=[])->PackedStringArray:
	var checked:=validate_snapshot(snapshot)
	if checked.is_empty():return PackedStringArray()
	var args:=PackedStringArray()
	if OS.has_feature("editor"):args.append_array(["--path",ProjectSettings.globalize_path("res://")])
	if DisplayServer.get_name()=="headless":args.append("--headless")
	else:
		args.append_array(["--rendering-method",str(checked.renderer),"--resolution","%dx%d"%[checked.width,checked.height]])
		args.append("--fullscreen" if checked.fullscreen and not compare else "--windowed")
	args.append_array(["--","--benchmark-compare" if compare else "--benchmark",BENCH_SNAPSHOT_PREFIX+Marshalls.utf8_to_base64(JSON.stringify(checked))])
	args.append_array(extra)
	return args

static func launch_benchmark(level:int,snapshot:Dictionary={},compare:=false)->int:
	if DisplayServer.get_name()=="headless":return -1
	var checked:=selected_benchmark_snapshot(level) if snapshot.is_empty() else validate_snapshot(snapshot)
	if checked.is_empty():return -1
	var args:=benchmark_process_args(checked,compare)
	return OS.create_process(OS.get_executable_path(),args) if not args.is_empty() else -1

