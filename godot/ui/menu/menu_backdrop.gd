extends SubViewportContainer
## Menu-only miniature set built from the existing low-detail architectural
## GLBs. No World, game controller, NPC, terrain, or synchronous world preload.
const ARCHITECTURE: Array[String] = [
	"res://assets/architecture/Inn_LOD1.glb",
	"res://assets/architecture/Cottage_LOD1.glb",
]
const STONE_PATH := "res://assets/environment/terrain/textures/stone-color.jpg"
var ground_pending := false
var animate_camera := true
var view: SubViewport
var stage: Node3D
var camera: Camera3D
var sun: DirectionalLight3D
var ground: MeshInstance3D
var ready_for_view := false
var failed := false
var quality := 1
var next_model := 0
var requested_path := ""
var elapsed := 0.0
var draw_tick := 0.0
var models_loaded := 0
var art_nodes: Array[Node3D] = []
signal background_ready(ok: bool)

func setup(level: int, motion_enabled:=true) -> void:
	animate_camera = motion_enabled
	quality = clampi(level,0,3)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	# Rendering less than 1/2 physical width/height on old GPUs protects
	# navigation responsiveness. This viewport is completely independent.
	stretch_shrink = 2 if quality <= 1 else 1
	# Even high settings have no MSAA, GI, SSAO, SSR or volumetric fog.
	view = SubViewport.new()
	view.name = "MenuViewport"
	view.own_world_3d = true
	view.disable_3d = false
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.transparent_bg = false
	add_child(view)
	stage = Node3D.new()
	stage.name = "ValdenburgMenuSet"
	view.add_child(stage)
	_build_stage()
	_request_next()
	set_process(true)

func _build_stage() -> void:
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#171d21")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a3acb0")
	env.ambient_light_energy = .66
	# Very soft atmospheric depth, not a full weather system.
	env.fog_enabled = true
	env.fog_light_color = Color("#303638")
	env.fog_density = .014
	environment.environment = env
	stage.add_child(environment)
	sun = DirectionalLight3D.new()
	sun.name = "LateAfternoonSun"
	sun.rotation_degrees = Vector3(-37,-28,0)
	sun.light_color = Color("#f0c394")
	sun.light_energy = 1.15
	sun.shadow_enabled = quality >= 2
	sun.directional_shadow_max_distance = 23.0
	stage.add_child(sun)
	# Empty background set has deliberately modest ground geometry.
	# Its stone photograph is the same existing light facade image; no new
	# texture or world asset is loaded synchronously in the interactive call.
	var plane := PlaneMesh.new()
	plane.size = Vector2(64,54)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#aaa39a") if ResourceLoader.exists(STONE_PATH) else Color("#66625c")
	mat.roughness = .91
	mat.uv1_scale = Vector3(15,13,1)
	plane.material = mat
	ground = MeshInstance3D.new()
	ground.name = "GroundStage"
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(ground)
	ground.position.y = -.025
	camera = Camera3D.new()
	camera.name = "MenuCamera"
	camera.fov = 46.0
	camera.near = .15
	camera.far = 70.0
	stage.add_child(camera)
	camera.current = true
	_pose_camera(0.0)

func _request_next() -> void:
	if next_model >= ARCHITECTURE.size():
		if models_loaded > 0:
			_finish(true)
		else:
			_finish(false)
		return
	requested_path = ARCHITECTURE[next_model]
	if not ResourceLoader.exists(requested_path,"PackedScene"):
		next_model += 1
		_request_next()
		return
	var err := ResourceLoader.load_threaded_request(requested_path,"PackedScene",false)
	if err != OK and ResourceLoader.load_threaded_get_status(requested_path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		next_model += 1
		_request_next()

func _take_loaded() -> void:
	var packed := ResourceLoader.load_threaded_get(requested_path) as PackedScene
	if packed != null:
		var obj := packed.instantiate() as Node3D
		if obj != null:
			stage.add_child(obj)
			if next_model == 0:
				obj.position = Vector3(1.0,0.0,0.0)
				obj.rotation.y = -.05
			else:
				obj.position = Vector3(-6.9,0.0,1.35)
				obj.rotation.y = .10
			# The low source GLBs are instanced directly, not the architecture
			# wrapper that would eagerly instantiate both high and low LOD.
			for n in obj.find_children("*","MeshInstance3D",true,false):
				var mesh := n as MeshInstance3D
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mesh.lod_bias = .65
			art_nodes.append(obj)
			models_loaded += 1
	next_model += 1
	requested_path = ""
	_request_next()

func _finish(ok: bool) -> void:
	ready_for_view = ok
	failed = not ok
	requested_path = ""
	if ok:
		_pose_camera(0.0)
		if ResourceLoader.exists(STONE_PATH,"Texture2D"):
			ground_pending = ResourceLoader.load_threaded_request(STONE_PATH,"Texture2D",false) == OK
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		set_process(false)
	background_ready.emit(ok)

func _pose_camera(phase: float) -> void:
	if not is_instance_valid(camera):
		return
	# Slow orbit/dolly with no abrupt camera cut or simulated camera shake.
	camera.position = Vector3(4.6+.48*sin(phase*.16),2.40+.10*sin(phase*.12),-15.35+.32*cos(phase*.13))
	camera.look_at(Vector3(-.25+.16*sin(phase*.11),4.3,.15),Vector3.UP)

func _process(delta: float) -> void:
	if failed:
		return
	if not ready_for_view:
		if requested_path.is_empty():
			return
		var state := ResourceLoader.load_threaded_get_status(requested_path)
		if state == ResourceLoader.THREAD_LOAD_LOADED:
			_take_loaded()
		elif state == ResourceLoader.THREAD_LOAD_FAILED or state == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			next_model += 1
			requested_path = ""
			_request_next()
		return
	if ground_pending:
		var ground_state := ResourceLoader.load_threaded_get_status(STONE_PATH)
		if ground_state == ResourceLoader.THREAD_LOAD_LOADED:
			var tex := ResourceLoader.load_threaded_get(STONE_PATH) as Texture2D
			var mat := ground.mesh.material as StandardMaterial3D
			if tex != null and mat != null:
				mat.albedo_texture = tex
			ground_pending = false
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
		elif ground_state == ResourceLoader.THREAD_LOAD_FAILED or ground_state == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ground_pending = false
	if not is_visible_in_tree() or not is_instance_valid(view) or not animate_camera:
		return
	draw_tick += delta
	var interval := 1.0/15.0 if quality <= 1 else 1.0/24.0
	if draw_tick < interval:
		return
	elapsed += draw_tick
	draw_tick = 0.0
	_pose_camera(elapsed)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func request_redraw() -> void:
	if is_instance_valid(view):
		view.render_target_update_mode = SubViewport.UPDATE_ONCE

func release() -> void:
	# A pending ResourceLoader request cannot be cancelled in Godot 4;
	# never request another resource after the menu leaves, and immediately
	# disable its renderer. The pending low GLB is independent of main.tscn.
	set_process(false)
	if not requested_path.is_empty() and ResourceLoader.load_threaded_get_status(requested_path) == ResourceLoader.THREAD_LOAD_LOADED:
		ResourceLoader.load_threaded_get(requested_path)
	if ground_pending and ResourceLoader.load_threaded_get_status(STONE_PATH) == ResourceLoader.THREAD_LOAD_LOADED:
		ResourceLoader.load_threaded_get(STONE_PATH)
	if is_instance_valid(view):
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hide()
	queue_free()
