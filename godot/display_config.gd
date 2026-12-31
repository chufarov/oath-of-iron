extends RefCounted
## Shared display settings. Compatibility is the safe project default:
## an advanced renderer is started only after an explicit user choice.
const SETTINGS_PATH := "user://display.cfg"
const QUALITY_NAMES := ["Низкий", "Средний", "Высокий", "Ультра"]
const COMPATIBILITY := "gl_compatibility"
const FORWARD_PLUS := "forward_plus"
const WINDOW_SIZES := [Vector2i(1280,720),Vector2i(1366,768),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160)]
static func load_window_size()->Vector2i:
	var cfg:=ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var value:Variant=cfg.get_value("display","window_size",WINDOW_SIZES[0])
	return value if value is Vector2i and value in WINDOW_SIZES else WINDOW_SIZES[0]

static func set_window_size(wanted:Vector2i)->void:
	if wanted not in WINDOW_SIZES:return
	var cfg:=ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("display","window_size",wanted)
	cfg.save(SETTINGS_PATH)
	if DisplayServer.get_name()!="headless":
		var tree:=Engine.get_main_loop() as SceneTree
		if tree and tree.root.mode==Window.MODE_WINDOWED:
			tree.root.size=wanted


static func load_quality() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	return clampi(int(cfg.get_value("graphics", "quality", 1)), 0, 3)

static func save_quality(level: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("graphics", "quality", clampi(level, 0, 3))
	cfg.save(SETTINGS_PATH)

static func load_fullscreen() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	return bool(cfg.get_value("display", "fullscreen", true))

static func set_fullscreen(enabled: bool, persist := true) -> bool:
	# Editor/headless smoke runs must not touch the display service.
	if DisplayServer.get_name() != "headless":
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			tree.root.mode = Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
			if not enabled:tree.root.set_deferred("size",load_window_size())
	if persist:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS_PATH)
		cfg.set_value("display", "fullscreen", enabled)
		cfg.save(SETTINGS_PATH)
	return enabled

static func toggle_fullscreen() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return load_fullscreen()
	return set_fullscreen(tree.root.mode != Window.MODE_FULLSCREEN and tree.root.mode != Window.MODE_EXCLUSIVE_FULLSCREEN)

static func is_advanced_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == FORWARD_PLUS

static func active_renderer() -> String:
	return RenderingServer.get_current_rendering_method()

static func renderer_label(method: String) -> String:
	return "Forward+ (современный GPU)" if method == FORWARD_PLUS else "Compatibility (слабый ПК)"

# These options are command-line settings, not live renderer switches.
# Keep the normal .exe launch in Compatibility so a failed Vulkan start
# can always be retried from the same executable.
static func launch_renderer(method: String, probe_token: String) -> int:
	if method != COMPATIBILITY and method != FORWARD_PLUS:
		return -1
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--rendering-method", method])
	# Let Godot choose the platform-compatible GL driver (including ANGLE fallback).
	if method == FORWARD_PLUS:
		args.append_array(["--rendering-driver", "vulkan"])
	args.append_array(["--", "--renderer-probe=" + probe_token, "--renderer-wanted=" + method])
	return OS.create_process(OS.get_executable_path(), args)

static func probe_path(token: String) -> String:
	# The token consists only of numeric PID and monotonic ticks.
	var parts := token.split("-")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return ""
	return "user://renderer-ready-" + token + ".txt"

## Last renderer confirmed by ordinary play. This is only a benchmark
## preference: startup keeps Compatibility as its safe recovery default.
static func load_benchmark_renderer()->String:
	var cfg:=ConfigFile.new();cfg.load(SETTINGS_PATH)
	var method:=str(cfg.get_value("display","benchmark_renderer",COMPATIBILITY))
	return method if method in [COMPATIBILITY,FORWARD_PLUS] else COMPATIBILITY

static func save_benchmark_renderer(method:String)->void:
	if method not in [COMPATIBILITY,FORWARD_PLUS]:return
	var cfg:=ConfigFile.new();cfg.load(SETTINGS_PATH)
	cfg.set_value("display","benchmark_renderer",method);cfg.save(SETTINGS_PATH)
