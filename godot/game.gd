extends Node3D
const World = preload("res://world.gd")
const Story = preload("res://story.gd")
const DisplayConfig := preload("res://display_config.gd")
const PerfSettings=preload("res://optimization/performance_settings.gd")
const PerfOverlay=preload("res://optimization/performance_overlay.gd")
const MemoryManager=preload("res://optimization/memory_budget_manager.gd")
const AudioShutdown=preload("res://optimization/audio_shutdown.gd")
var _audio_shutdown_started:=false
var _audio_shutdown_done:=false
var _audio_shutdown_report:Dictionary={}
var _scene_exit_requested:=false
var _owns_quit_policy:=false
var _previous_auto_accept_quit:=true
var perf_settings:=PerfSettings.new()
const GraphicsControls=preload("res://optimization/graphics_controls.gd")
var graphics_controls:=GraphicsControls.new()
var perf_overlay:CanvasLayer
var memory_manager:Node
var effective_memory:="normal"
var benchmark_snapshot:Dictionary={}
const MotionDynamics := preload("res://movement_dynamics.gd")
const PlayerSettings:=preload("res://player_camera/player_settings.gd")
var controls:=PlayerSettings.new()
var camera_rig
var camera_ready:=false
var _camera_mask:=false
var _key_capture:=""
var _camera_demo:=false
const Interaction=preload("res://interaction/interaction_manager.gd")
const Inspection=preload("res://interaction/inspection_view.gd")
var interactions:=Interaction.new()
var inspection:Control
var _interaction_demo:=false
var _interaction_demo_stage:=0
var _interaction_demo_clock:=0.0
var _physics_drop_demo:=false
var _physics_drop_speed:=0.

var _npc_demo:=false
var _npc_demo_clock:=0.0
var _npc_demo_stage:=0
var _npc_debug:Label
var _npc_debug_clock:=0.0
var _camera_demo_clock:=0.0
var _camera_manual_capture:=false
const Iron:=preload("res://ui/core/iron_theme.gd")
const UIPrefs:=preload("res://ui/core/ui_preferences.gd")
const Compass:=preload("res://ui/core/compass.gd")
const Notices:=preload("res://ui/core/ui_notices.gd")
const ProgressSave:=preload("res://ui/core/progress_save.gd")
const DialogueSession:=preload("res://dialogue/dialogue_session.gd")
var cinematic=DialogueSession.new()
var dialogue_history:Array[Dictionary]=[]
var dialogue_demo:=false
var dialogue_demo_clock:=0.0
var dialogue_demo_stage:=0
var dialogue_demo_wait:=0.0
var locomotion := MotionDynamics.new()
const SurfacePhysics=preload("res://physics/surface_physics.gd")
const ContactMonitor=preload("res://physics/contact_monitor.gd")
var surface_physics:=SurfacePhysics.new()
var contact_monitor:=ContactMonitor.new()
const SecondaryMotion=preload("res://physics/secondary_motion.gd")
var secondary_motion:=SecondaryMotion.new()
const CharacterRagdoll=preload("res://physics/character_ragdoll.gd")
var physics_ragdoll:CharacterRagdoll
var _physics_demo:=false
var _physics_demo_time:=0.
var _physics_demo_peak:=0.
var _physics_demo_fallen:=false
var _physics_demo_started:=false
var _physics_demo_sample:=0.
var _physics_demo_ui:Label
const HeroScene := preload("res://assets/characters/hero/Hero.tscn")

var city := World.new()
var tale := Story.new()
const InkCampaign=preload("res://contracts/ink_campaign.gd")
var campaign:=InkCampaign.new()
const TrainingDuel=preload("res://combat/duel_controller.gd")
var duel:=TrainingDuel.new()
var hero := CharacterBody3D.new()
var camera := Camera3D.new()
var ui := CanvasLayer.new()
var pane := PanelContainer.new()
var ui_root:Control
var dialog_content:BoxContainer
var hud:Control
var menu_scrim:ColorRect
var speaker:Label
var compass:Control
var notices:VBoxContainer
var prefs:=UIPrefs.new()
var ui_kind:="dialogue"
var session_seconds:=0.0
var recorded_seconds:=0.0
var inventory_panel:Control
var explorer_panel:Control
var last_objective:=""
var ui_shot:Image
var pad_used:=false
var ui_fade:Tween
var prompt: Label
var goal: Label
var text: Label
var title: Label
var opts: VBoxContainer
var chapter: Label
var last_prompt := ""
var third := true
var focus: Node3D
var promise := false
var yaw := 0.0
var pitch := -0.02
var opened := false
var quality := 1
var gait := 0.0
var crouch_amount := 0.0
var crouched := false
const QUALITY_NAMES := DisplayConfig.QUALITY_NAMES
var light_weather := 0.0
var light_hour_index := 2
const LIGHT_HOURS := [5.5, 8.0, 13.0, 17.4, 18.45, 0.0]
const LIGHT_HOUR_NAMES := ["Рассвет", "Утро", "Полдень", "Вечер", "Закат", "Ночь"]
var hero_model: Node3D
var hero_controller: Node3D
var loading := true
var motion_testing := false
var interior_walk_capture := false
var interior_walk_clock := 0.0
var motion_clock := 0.0
var motion_phase := -1
var motion_max_speed := 0.0
var motion_checks: Dictionary = {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-") or arg=="--benchmark":_camera_manual_capture=true
	prefs.load_values()
	var migrated:=controls.load_values(_control_settings_path())
	controls.install_actions()
	if migrated==ERR_FILE_NOT_FOUND:
		if prefs.interact_key==controls.get_key("inspect"):controls.set_key("inspect",KEY_G)
		controls.set_key("interact",prefs.interact_key)
		# Do not create a new real profile in an automated QA/test.
	prefs.interact_key=controls.get_key("interact")
	var audio_cfg:=ConfigFile.new()
	if audio_cfg.load("user://audio.cfg")==OK:
		AudioServer.set_bus_volume_db(0,linear_to_db(maxf(float(audio_cfg.get_value("sound","master",1.0)),.0001)))
	var started := Time.get_ticks_msec()
	print("[startup] game scene ready")
	var loading_ui: CanvasLayer
	if DisplayServer.get_name() != "headless":
		loading_ui=CanvasLayer.new()
		loading_ui.layer=20
		add_child(loading_ui)
		var backdrop := ColorRect.new()
		backdrop.color=Iron.BG
		loading_ui.add_child(backdrop)
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var caption := Iron.label(32,Iron.BRASS,true)
		caption.text="КЛЯТВА ЖЕЛЕЗА\nПодготовка Вальденбурга…"
		caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		backdrop.add_child(caption)
		caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await get_tree().process_frame
		await get_tree().process_frame
	load_quality()
	perf_settings.load_values(quality)
	graphics_controls.load_values()
	var bench_args:=OS.get_cmdline_user_args()
	if "--benchmark" in bench_args:
		benchmark_snapshot=PerfSettings.snapshot_from_args(bench_args)
		graphics_controls.replace_snapshot(benchmark_snapshot.get("graphics_controls",{}))
		if PerfSettings.snapshot_requested(bench_args) and benchmark_snapshot.is_empty():
			printerr("BENCH_ERROR invalid settings snapshot");get_tree().quit(2);return
		if not benchmark_snapshot.is_empty():
			if DisplayServer.get_name()!="headless" and RenderingServer.get_current_rendering_method()!=str(benchmark_snapshot.renderer):
				printerr("BENCH_ERROR requested renderer did not start");get_tree().quit(2);return
			perf_settings.apply_benchmark_snapshot(benchmark_snapshot)
			quality=int(benchmark_snapshot.quality)
		else:
			# Preserve CLI compatibility, but apply legacy quality before the city is built.
			for arg in bench_args:
				if arg.begins_with("--bench-quality="):
					var level:=clampi(int(arg.trim_prefix("--bench-quality=")),0,3)
					if level!=quality:perf_settings.set_custom_level(level)
					quality=level
	effective_memory=perf_settings.effective_memory()
	# Reproducible diagnostics can choose a memory policy without modifying settings.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--memory-profile=") and arg.trim_prefix("--memory-profile=") in ["economy","normal"]:effective_memory=arg.trim_prefix("--memory-profile=")
	memory_manager=MemoryManager.new()
	memory_manager.name="MemoryBudget"
	memory_manager.read_saved_profile=false
	memory_manager.profile=MemoryManager.Profile.CONSTRAINED if effective_memory=="economy" else (MemoryManager.Profile.AUTO if perf_settings.memory_policy=="auto" else MemoryManager.Profile.BALANCED)
	add_child(memory_manager)
	city.economy_visuals=effective_memory=="economy";city.memory_manager=memory_manager
	city.economy_room_visuals=city.economy_visuals and (perf_settings.room_streaming or "--experimental-room-streaming" in bench_args or "--bench-soak-gameplay" in bench_args)
	add_child(city)
	city.folk.qa_legacy_citizens="--capture-npc-before" in OS.get_cmdline_user_args()
	city.qa_legacy_environment="--capture-environment-before" in OS.get_cmdline_user_args()
	city.qa_legacy_fortifications="--capture-fortifications-before" in OS.get_cmdline_user_args()
	city.qa_no_landmarks="--capture-landmarks-before" in OS.get_cmdline_user_args()
	city.qa_legacy_interiors="--capture-interiors-before" in OS.get_cmdline_user_args() or "--capture-environment" in OS.get_cmdline_user_args() or "--capture-environment-before" in OS.get_cmdline_user_args()
	await city.assemble(quality, is_instance_valid(loading_ui))
	city.apply_cinematic_detail(perf_settings.profile=="cinematic")
	if not "--benchmark" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":perf_settings.apply_display()
	# Experimental native culling is opt-in until paired graphical proof.
	if "--bench-occlusion" in OS.get_cmdline_user_args() or "--enable-occlusion" in OS.get_cmdline_user_args():
		var count:int=load("res://optimization/conservative_occlusion.gd").install(city)
		get_viewport().use_occlusion_culling=count>0
		print("OCCLUSION_PROXY_COUNT ",count)
	print("[startup] city assembled: ", Time.get_ticks_msec() - started, " ms")
	add_child(hero)
	hero.position=city.first
	hero.collision_mask=3
	var c := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius=.32
	shape.height=1.70
	c.shape=shape
	c.position.y=.87
	hero.add_child(c)
	locomotion.configure_body(hero)
	# Authoritative movement/collision stays on the existing CharacterBody3D.
	# HeroScene renders its rig only; it creates no second collision body.
	if ResourceLoader.exists("res://assets/characters/hero/Hero.glb", "PackedScene"):
		hero_controller=HeroScene.instantiate() as Node3D
		# Start directly in selected profile; avoid constructing LOD0 then discarding it.
		hero_controller.initial_lod=2 if quality==0 else (1 if quality==1 else 0)
		add_child(hero_controller)
		if hero_controller.get_current_lod()>=0:
			hero_model=hero_controller
			hero_model.position=hero.position
			hero_controller.set_first_person(not third)
			hero_controller.bind_movement_body(hero,quality)
			_apply_hero_quality()
			_load_appearance()
		else:
			hero_controller.queue_free()
			hero_controller=null
	# Keep a reversible fallback for an incomplete/missing import.
	if not is_instance_valid(hero_controller):
		push_warning("Hero GLB unavailable; legacy placeholder remains")
		hero_model=city.figure(Vector3.ZERO,"59645e","46372f","b5896d",0)
		var phantom := hero_model.get_child(hero_model.get_child_count()-1) as StaticBody3D
		phantom.collision_layer=0
		phantom.collision_mask=0
		hero_model.visible=third
	add_child(camera)
	camera.current=true
	camera.fov=72
	camera.near=.08
	camera_rig=load("res://player_camera/camera_rig.gd").new()
	camera_rig.setup(self,controls)
	camera_ready=true
	_camera_mask=not third
	add_child(ui)
	make_ui()
	interactions.setup(self)
	campaign.setup(self)
	duel.setup(self)
	if is_instance_valid(hero_controller):secondary_motion.setup(hero_controller,hero)
	graphics_controls.apply(self)
	inspection=Inspection.new()
	ui_root.add_child(inspection)
	inspection.close_requested.connect(_close_inspection)
	if "--npc-debug" in OS.get_cmdline_user_args():
		if "--npc-fast-time" in OS.get_cmdline_user_args():city.light_director.day_length_minutes=3.0
		_npc_debug=Label.new()
		_npc_debug.position=Vector2(12,82)
		_npc_debug.add_theme_font_size_override("font_size",13)
		_npc_debug.add_theme_color_override("font_color",Color("#E8E2D4"))
		_npc_debug.add_theme_color_override("font_shadow_color",Color.BLACK)
		_npc_debug.add_theme_constant_override("shadow_offset_x",1)
		_npc_debug.add_theme_constant_override("shadow_offset_y",2)
		_npc_debug.mouse_filter=Control.MOUSE_FILTER_IGNORE
		ui.add_child(_npc_debug)
	update_view()
	loading=false
	_previous_auto_accept_quit=get_tree().auto_accept_quit
	get_tree().auto_accept_quit=false
	_owns_quit_policy=true
	if not "--benchmark" in OS.get_cmdline_user_args():
		perf_overlay=PerfOverlay.new()
		perf_overlay.status_provider=_performance_status
		add_child(perf_overlay)
	print("[startup] playable: ", Time.get_ticks_msec() - started, " ms")
	if is_instance_valid(loading_ui): loading_ui.queue_free()
	if "--benchmark" in OS.get_cmdline_user_args():
		var bench=load("res://tools/performance_benchmark.gd").new()
		await bench.run(self,started)
	elif OS.has_feature("editor") and ("--record-physics-ragdoll" in OS.get_cmdline_user_args() or "--smoke-ragdoll-city" in OS.get_cmdline_user_args()):
		call_deferred("_begin_physics_demo")
	elif "--smoke-perf-ui" in OS.get_cmdline_user_args():
		call_deferred("smoke_performance_ui")
	elif "--capture-performance-ui" in OS.get_cmdline_user_args():
		call_deferred("capture_performance_ui")
	elif "--smoke-landmarks" in OS.get_cmdline_user_args():
		call_deferred("smoke_landmarks")
	elif "--capture-landmarks" in OS.get_cmdline_user_args() or "--capture-landmarks-before" in OS.get_cmdline_user_args():
		call_deferred("capture_landmarks")
	elif "--smoke-residences" in OS.get_cmdline_user_args():
		call_deferred("smoke_residences")
	elif "--smoke-fortifications" in OS.get_cmdline_user_args():
		call_deferred("smoke_fortifications")
	elif "--capture-fortifications" in OS.get_cmdline_user_args() or "--capture-fortifications-before" in OS.get_cmdline_user_args():
		call_deferred("capture_fortifications")
	elif "--smoke-duel" in OS.get_cmdline_user_args() or "--record-duel" in OS.get_cmdline_user_args():
		call_deferred("smoke_duel")
	elif "--smoke-contract-fight" in OS.get_cmdline_user_args():
		call_deferred("smoke_contract_fight")
	elif "--smoke-contract-escort" in OS.get_cmdline_user_args():
		call_deferred("smoke_contract_escort")
	elif "--smoke-contract" in OS.get_cmdline_user_args() or "--record-contract" in OS.get_cmdline_user_args():
		call_deferred("smoke_contract")
	elif "--smoke-physics" in OS.get_cmdline_user_args():
		call_deferred("smoke_physics")
	elif "--smoke-interaction" in OS.get_cmdline_user_args():
		call_deferred("smoke_interaction")
	elif "--record-physics-drop" in OS.get_cmdline_user_args() or "--smoke-physics-drop" in OS.get_cmdline_user_args():
		_physics_drop_demo=true
		call_deferred("_begin_interaction_demo")
	elif "--record-interaction" in OS.get_cmdline_user_args() or "--smoke-interaction-demo" in OS.get_cmdline_user_args():
		call_deferred("_begin_interaction_demo")
	elif "--smoke-npc" in OS.get_cmdline_user_args():
		call_deferred("smoke_npc_save")
	elif "--capture-npc-work" in OS.get_cmdline_user_args():
		call_deferred("capture_npc_work")
	elif "--record-npc" in OS.get_cmdline_user_args() or "--smoke-npc-demo" in OS.get_cmdline_user_args():
		call_deferred("_begin_npc_demo")
	elif "--smoke-controls" in OS.get_cmdline_user_args():
		call_deferred("smoke_controls")
	elif "--record-camera" in OS.get_cmdline_user_args() or "--smoke-camera-demo" in OS.get_cmdline_user_args():
		call_deferred("_begin_camera_demo")
	elif "--capture-dialogue" in OS.get_cmdline_user_args():
		call_deferred("capture_cinematic_dialogue")
	elif "--record-dialogue" in OS.get_cmdline_user_args() or "--smoke-dialogue-demo" in OS.get_cmdline_user_args():
		call_deferred("_begin_dialogue_demo")
	elif "--smoke-dialogue" in OS.get_cmdline_user_args():
		call_deferred("smoke_dialogue")
	elif "--record-interior-walk" in OS.get_cmdline_user_args():
		call_deferred("begin_interior_walk_record")
	elif "--capture-interiors" in OS.get_cmdline_user_args() or "--capture-interiors-before" in OS.get_cmdline_user_args():
		call_deferred("capture_interiors")
	elif "--capture-environment" in OS.get_cmdline_user_args() or "--capture-environment-before" in OS.get_cmdline_user_args():
		call_deferred("capture_environment")
	elif "--capture-npcs" in OS.get_cmdline_user_args() or "--capture-npc-before" in OS.get_cmdline_user_args():
		call_deferred("capture_citizens")
	elif "--smoke-motion" in OS.get_cmdline_user_args():
		call_deferred("begin_motion_test")
	elif "--capture-architecture" in OS.get_cmdline_user_args():
		call_deferred("capture_architecture")
	elif "--capture-hero" in OS.get_cmdline_user_args():
		call_deferred("capture_hero")
	elif "--capture-lighting" in OS.get_cmdline_user_args():
		call_deferred("capture_lighting")
	elif "--capture-preview" in OS.get_cmdline_user_args():
		call_deferred("capture_preview")
	elif "--capture-ui" in OS.get_cmdline_user_args():
		call_deferred("capture_ui")
	elif "--smoke-ui" in OS.get_cmdline_user_args():
		call_deferred("smoke_ui")
	elif "--smoke" in OS.get_cmdline_user_args() or "--smoke-deal" in OS.get_cmdline_user_args():
		call_deferred("smoke")
	elif get_tree().root.has_meta("restore_journey") and bool(get_tree().root.get_meta("restore_journey")):
		get_tree().root.remove_meta("restore_journey")
		if not load_journey():
			dialogue("Вальденбург","ДОЛГ ТРАКТИРЩИКА","Сохранение недоступно. Начните новое странствие.",[["Войти в таверну",resume]], null, false)
	else:
		dialogue("Вальденбург","ДОЛГ ТРАКТИРЩИКА","Дождь стих. Из общего зала доносится стук кружек, но за столами непривычно тихо. Трактирщик Герд ждёт у стойки.",[["Войти в таверну",resume]], null, false)

# Dedicated graphical CI mode, never used on ordinary launches.
# Captures from actual gameplay camera at 1.68m, neutral midday setting.
# Deterministic headless test of the same CharacterBody3D movement
# function used in play. Scripted keyboard intent only; no pose playback
# or moving the mesh with a made-up trajectory.
func begin_motion_test() -> void:
	if not is_instance_valid(hero_controller):
		get_tree().quit(2)
		return
	opened=false
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero.position=Vector3(-.6,.02,.7)
	hero.velocity=Vector3.ZERO
	yaw=0.
	pitch=-.04
	hero_model.position=hero.position
	hero_model.rotation.y=0.
	locomotion.reset(0.)
	hero_controller.reset_contacts()
	# Lightweight *environment* for reproducible capture on Mesa software,
	# but keep the protagonist's Medium authored mesh and Full foot locks.
	city.apply_quality(0)
	hero_controller.set_lod(1)
	hero_controller.set_motion_quality(2)
	_set_camera_mode(true)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(0.0,true)
	motion_clock=0.
	motion_testing=true

func step_motion_test(dt:float)->void:
	motion_clock+=dt
	var t:=motion_clock
	var phase:=0
	var axes:=Vector2.ZERO
	var sprint:=false
	var slow:=false
	var low:=false
	var caption:="Ожидание"
	var view_offset:=Vector3(3.2,1.05,1.4)
	if t>=.5 and t<2.1:
		phase=1;axes=Vector2(0,-1);slow=true;caption="Медленный шаг • сбоку"
	elif t>=2.1 and t<3.35:
		phase=2;axes=Vector2(0,-1);caption="Разгон • бег";view_offset=Vector3(2.9,1.1,1.8)
	elif t>=3.35 and t<4.2:
		phase=3;axes=Vector2(0,-1);sprint=true;caption="Спринт • сзади";view_offset=Vector3(0,1.15,3.8)
	elif t>=4.2 and t<5.2:
		phase=4;caption="Торможение • сзади";view_offset=Vector3(0,1.15,3.8)
	elif t>=5.2 and t<6.65:
		phase=5;axes=Vector2(0,1);caption="Шаг назад • спереди";view_offset=Vector3(.65,1.1,-3.3)
	elif t>=6.65 and t<8.05:
		phase=6;axes=Vector2(1,0);caption="Приставной шаг • спереди";view_offset=Vector3(.55,1.12,-3.5)
	elif t>=8.05 and t<9.0:
		phase=7;axes=Vector2(-1,-1);caption="Смена направления • по диагонали";view_offset=Vector3(-2.8,1.15,2.4)
	elif t>=9.0 and t<10.5:
		phase=8;axes=Vector2(0,1);low=true;caption="Приседание • движение назад";view_offset=Vector3(2.6,.85,-2.5)
	elif t>=10.5 and t<11.7:
		phase=9;low=true;axes=Vector2(-1,0);caption="Пригнувшись • боком";view_offset=Vector3(2.8,.85,1.4)
	elif t>=11.7 and t<13.2:
		phase=10;yaw=lerp_angle(yaw,1.15,1.0-exp(-5.0*dt));caption="Поворот на месте";view_offset=Vector3(3.,1.15,2.2)
	elif t>=13.2 and t<15.2:
		phase=11;axes=Vector2(0,-1);slow=true;pitch=-.46;caption="Первое лицо • шаг"
	elif t>=15.2:
		phase=12;caption="Остановка • первое лицо"
	if phase!=motion_phase:
		motion_phase=phase
		_set_camera_mode(phase<11)
	_move_player(axes,sprint,low,slow,dt)
	motion_max_speed=maxf(motion_max_speed,locomotion.actual_planar_speed)
	var ss:float=locomotion.actual_planar_speed
	var local:Vector2=hero_controller.get_directional_blend()
	var ik:=hero_controller.get_grounding_modifier() as SkeletonModifier3D
	if phase==1 and ss>.70 and ss<1.0:motion_checks["slow"]=true
	if phase==2 and ss>2.8:motion_checks["run"]=true
	if phase==3 and ss>4.1:motion_checks["sprint"]=true
	if phase==4 and ss<.08:motion_checks["stop"]=true
	if phase==5 and local.y<-.50:motion_checks["back"]=true
	if phase==6 and local.x>.65:motion_checks["strafe"]=true
	if phase==7 and local.x<-.30 and local.y>1.0:motion_checks["diagonal"]=true
	if phase==8 and crouched and local.y<-.4:motion_checks["crouch_back"]=true
	if phase==9 and crouched and local.x<-.35:motion_checks["crouch_strafe"]=true
	if phase==10 and absf(hero_model.rotation.y)>.50:motion_checks["turn"]=true
	if phase==11 and not third and hero_controller.is_first_person():motion_checks["first_person"]=true
	if is_instance_valid(ik) and ik.solved_count>0:motion_checks["ground_ik"]=true
	if not third:
		update_view()
	else:
		var target_pos:=hero.position+Vector3.UP*(.83 if crouched else .94)
		var desired:=hero.position+view_offset
		var hit:=cast(target_pos,desired)
		camera.position=desired if hit.is_empty() else (hit.position as Vector3).move_toward(target_pos,.24)
		camera.fov=65.0
		camera.look_at(target_pos)
	city.tick_lighting(dt,camera.global_position)
	city.tick_life(dt,hero.position,focus,camera.global_position,locomotion.actual_planar_speed if not opened else 0.,hero.get_rid())
	for actor in [city.ger,city.vendor,city.rup,city.watch]:
		if actor.visible:
			var attention:bool=turn(actor,dt)
			city.animate_npc_pose(actor,0.0,false,dt,camera.global_position,attention)
	if t>=16.0:
		var ok:=motion_checks.size()==12
		print("MOTION_RUNTIME_CHECK: ",motion_checks," max_speed=",motion_max_speed," passed=",ok)
		get_tree().quit(0 if ok else 5)

# Current in-game actors, not Blender renders. CI-only capture with the
# same street lighting and actor camera positions for old/new QA.
func capture_citizens()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	var before:bool=city.folk.qa_legacy_citizens
	var director=city.light_director
	director.advance_clock=false
	director.set_time(13.0,true)
	director.set_weather(.35,true)
	# Keep background geometry and shadows reasonable under software GL;
	# selected actor always uses his/her high mesh in the close framing.
	city.apply_quality(1)
	var actors:=[["collector",city.rup],["marta",city.vendor],["guard",city.watch]]
	for entry in city.locals:
		actors.append([String(entry.key),entry.actor])
	city.watch.show()
	for record in actors:
		var actor:=record[1] as Node3D
		actor.rotation.y=0.0
		if actor.has_meta("innkeeper_controller"):
			var controller:=actor.get_meta("innkeeper_controller") as Node3D
			controller.use_distance_lod=false
			controller.set_lod(0)
			controller.play_clip(&"Idle_Breathing",true)
		var head:=actor.get_meta("head") as Node3D
		var point:=head.global_position
		var target_pos:=actor.position+Vector3.UP*(point.y-actor.position.y)*.60
		camera.position=actor.position+Vector3(.68,1.52,-2.62)
		camera.fov=52.0
		camera.look_at(target_pos)
		for j in range(5):
			city.tick_lighting(.17,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var img:=get_viewport().get_texture().get_image()
		var path:="res://npc-"+("before-" if before else "after-")+String(record[0])+".png"
		if img==null or img.is_empty() or img.save_png(path)!=OK:
			get_tree().quit(3)
			return
		print("NPC_CAPTURE_OK: ",path," size=",img.get_size()," renderer=",RenderingServer.get_video_adapter_name())
		if actor.has_meta("innkeeper_controller"):
			controller_restore_after_capture(actor)
	get_tree().quit(0)

func controller_restore_after_capture(actor:Node3D)->void:
	var art:=actor.get_meta("innkeeper_controller") as Node3D
	art.set_lod(art.minimum_lod)
	art.use_distance_lod=true

func capture_architecture() -> void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	var director = city.light_director
	director.advance_clock=false
	director.set_time(13.0,true)
	director.set_weather(0.0,true)
	var shots := [
		["cottage",Vector3(-.8,1.68,-2.5),Vector3(-5.95,2.95,.3),2],
		["merchant",Vector3(-1.9,1.68,-8.4),Vector3(6.1,4.7,-5.9),2],
		["inn",Vector3(3.0,1.68,-8.9),Vector3(0,3.55,3.1),2],
		["inn-interior",Vector3(.4,1.68,9.7),Vector3(-2.75,.98,7.6),2],
		["street",Vector3(-.5,1.68,1.4),Vector3(4.0,2.75,-9.6),2],
		["street-low",Vector3(-.5,1.68,1.4),Vector3(4.0,2.75,-9.6),0]]
	print("ARCH_RENDERER: ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_video_adapter_name())
	for shot in shots:
		city.apply_quality(shot[3])
		camera.position=shot[1]
		camera.fov=75.
		camera.look_at(shot[2])
		for i in range(6):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var samples: Array[float]=[]
		for i in range(6):
			var before:=Time.get_ticks_usec()
			city.tick_lighting(1.0/60.0,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			samples.append(float(Time.get_ticks_usec()-before)/1000.)
		samples.sort()
		var mean:=0.0
		for ms in samples: mean+=ms
		mean/=float(samples.size())
		var img:=get_viewport().get_texture().get_image()
		if img==null or img.is_empty(): 
			get_tree().quit(3)
			return
		var path:="res://architecture-preview-"+str(shot[0])+".png"
		if img.save_png(path)!=OK:
			get_tree().quit(4)
			return
		print("ARCH_CAPTURE_OK: ",path," size=",img.get_size()," mean_ms=",snappedf(mean,.01)," max_ms=",snappedf(samples.back(),.01)," engine_video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)," draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	get_tree().quit(0)

func capture_preview() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("Capture requires a graphical display")
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	city.apply_quality(1)
	var shots := [
		["facades",Vector3(1.7,1.7,-.3),Vector3(-4.8,2.4,-5.7)],
		["facades-east",Vector3(-2.2,1.85,-8.6),Vector3(5.5,2.75,-5.4)],
		["tavern",Vector3(.4,1.68,9.7),Vector3(-2.75,.98,7.6)],
		["gerd",Vector3(2.42,1.32,3.62),Vector3(2.75,1.12,5.51)],
		["ruprecht",Vector3(.87,1.35,-17.05),Vector3(2.02,1.12,-15.73)]]
	for shot in shots:
		if shot[0]=="gerd" and city.ger.has_meta("innkeeper_controller"):
			var inn := city.ger.get_meta("innkeeper_controller") as Node3D
			inn.use_distance_lod=false
			inn.set_lod(0)
			inn.play_clip(&"Idle_Breathing",true)
		camera.position=shot[1]
		camera.look_at(shot[2])
		city.tick_lighting(0.5,camera.global_position)
		# Allow noise textures, shader compilation, and view to settle.
		for frame in range(24):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img==null or img.is_empty():
			push_error("Empty viewport capture")
			get_tree().quit(3)
			return
		var path := "res://preview-"+str(shot[0])+".png"
		if img.save_png(path)!=OK:
			push_error("Unable to save "+path)
			get_tree().quit(4)
			return
		print("CAPTURE_OK: ",path," ",img.get_size())
	get_tree().quit(0)

# Controlled visual validation, with actual frame wall timings and renderer resource counters.
# Software rendering numbers are diagnostic only, never recommendations for user hardware.
func capture_lighting() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("Lighting capture requires a graphical display")
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	var director = city.light_director
	director.advance_clock=false
	var chosen_quality := 3 if "--ultra-lighting" in OS.get_cmdline_user_args() else 2
	city.apply_quality(chosen_quality)
	var advanced := DisplayConfig.is_advanced_renderer()
	var exterior_pos := Vector3(1.7,1.7,-.3)
	var exterior_target := Vector3(-4.8,2.4,-5.7)
	var tavern_pos := Vector3(.4,1.68,9.7)
	var tavern_target := Vector3(-2.75,.98,7.6)
	var shots := [
		["sunny",13.0,0.0,exterior_pos,exterior_target,72.0],
		["overcast",13.0,1.0,exterior_pos,exterior_target,72.0],
		["sunset",18.45,0.15,exterior_pos,exterior_target,72.0],
		["night",0.0,0.0,exterior_pos,exterior_target,72.0],
		["tavern-day",13.0,0.0,tavern_pos,tavern_target,72.0],
		["tavern-night",0.0,0.0,tavern_pos,tavern_target,72.0],
		["face",13.0,0.0,Vector3(2.42,1.58,4.35),Vector3(2.75,1.55,5.51),55.0]]
	if "--forward-smoke-lighting" in OS.get_cmdline_user_args():
		# A software Vulkan diagnostic covers two representative locations, not a hardware benchmark.
		shots=[shots[0],shots[4]]
	if "--aspect-smoke-lighting" in OS.get_cmdline_user_args():
		shots=[["aspect-smoke",13.0,0.0,exterior_pos,exterior_target,72.0]]
	print("LIGHTING_RENDERER: ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_video_adapter_name()," preset=",chosen_quality)
	for shot in shots:
		director.set_time(shot[1],true)
		director.set_weather(shot[2],true)
		camera.position=shot[3]
		camera.fov=shot[5]
		camera.look_at(shot[4])
		if shot[0]=="face" and city.ger.has_meta("innkeeper_controller"):
			var inn := city.ger.get_meta("innkeeper_controller") as Node3D
			inn.use_distance_lod=false
			inn.set_lod(0)
			inn.play_clip(&"Idle_Breathing",true)
		# Adapt exposure/zone and light visibility before sampling.
		for frame in range(8):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var samples: Array[float]=[]
		for frame in range(8):
			var before := Time.get_ticks_usec()
			city.tick_lighting(1.0/60.0,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			samples.append(float(Time.get_ticks_usec()-before)/1000.0)
		samples.sort()
		var mean:=0.0
		for ms in samples: mean+=ms
		mean/=float(samples.size())
		var img := get_viewport().get_texture().get_image()
		if img==null or img.is_empty():
			push_error("Lighting capture empty: "+str(shot[0]))
			get_tree().quit(3)
			return
		var path:="res://lighting-preview-"+str(shot[0])+".png"
		if img.save_png(path)!=OK:
			get_tree().quit(4)
			return
		print("LIGHTING_CAPTURE_OK: ",path," size=",img.get_size()," mean_wall_ms=",snappedf(mean,.01)," p95_wall_ms=",snappedf(samples.back(),.01)," engine_video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)," draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	get_tree().quit(0)

# Actual viewport captures for the authored hero, no synthetic screenshots.
# Run directly: godot --path godot res://main.tscn -- --capture-hero
func capture_hero() -> void:
	if DisplayServer.get_name()=="headless" or not is_instance_valid(hero_controller):
		push_error("Hero capture needs actual GLB and a graphical display")
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	city.apply_quality(2)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(0.0,true)
	hero.position=Vector3(0,.035,-2.5)
	hero_model.position=hero.position
	hero_model.rotation.y=0.0
	hero_controller.set_lod(0)
	var tree:=hero_controller.get_node("AnimationTree") as AnimationTree
	tree.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var base:=hero.position
	var shots:=[
		["third",Vector3(0,2.1,3.4),Vector3(0,1.2,-4.0),72.0,&"Idle",.45],
		["front",Vector3(0,1.1,-3.0),Vector3(0,.92,0),45.0,&"Idle",.45],
		["side",Vector3(2.9,1.1,-.12),Vector3(0,.92,0),45.0,&"Idle",.45],
		["back",Vector3(0,1.1,3.0),Vector3(0,.92,0),45.0,&"Idle",.45],
		["face",Vector3(.06,1.68,-.9),Vector3(0,1.63,0),48.0,&"Idle",.45],
		["eyes",Vector3(0,1.65,-.49),Vector3(0,1.65,-.12),35.0,&"Idle",.45],
		["hands",Vector3(.7,1.23,-1.12),Vector3(0,.96,0),56.0,&"Interact",.4],
		["gloved",Vector3(.7,1.23,-1.12),Vector3(0,.96,0),56.0,&"Interact",.4],
		["walking",Vector3(2.4,1.25,-2.0),Vector3(0,.95,0),48.0,&"Walk",.35],
		["crouch",Vector3(2.4,1.05,-2.0),Vector3(0,.75,0),48.0,&"Crouch",.5]]
	for shot in shots:
		hero_controller.set_first_person(false)
		hero_controller.set_gloves(shot[0]=="gloved")
		hero_controller.play_clip(shot[4],true)
		tree.advance(0.0)
		tree.advance(shot[5])
		camera.position=base+shot[1]
		camera.fov=shot[3]
		camera.look_at(base+shot[2])
		if shot[0] in ["hands","gloved"]:
			var skel:=hero_controller.get_character_skeleton() as Skeleton3D
			skel.force_update_all_bone_transforms()
			var hand_id:=skel.find_bone("RightMiddleProximal")
			if hand_id>=0:
				var point:=skel.to_global(skel.get_bone_global_pose(hand_id).origin)
				camera.position=point+Vector3(-.18,.16,-.51)
				camera.fov=38.0
				camera.look_at(point)
		if not await _save_hero_capture(str(shot[0])): return
	# Real first-person body: head color disabled, same torso/arms and rig.
	hero_controller.set_gloves(false)
	yaw=0.0
	pitch=-.76
	_set_camera_mode(false)
	hero_controller.play_clip(&"Interact",true)
	tree.advance(0.0)
	tree.advance(.4)
	camera.fov=72
	update_view()
	if not await _save_hero_capture("first"): return
	# Comparable low-profile whole scene diagnostic at the same third-person view.
	hero_controller.set_first_person(false)
	hero_controller.set_lod(2)
	city.apply_quality(0)
	var tree_low:=hero_controller.get_node("AnimationTree") as AnimationTree
	tree_low.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	hero_controller.play_clip(&"Idle",true)
	tree_low.advance(.45)
	camera.position=base+shots[0][1]
	camera.fov=shots[0][3]
	camera.look_at(base+shots[0][2])
	if not await _save_hero_capture("low_profile"): return
	get_tree().quit(0)

func _save_hero_capture(label: String) -> bool:
	for frame in range(8):
		city.tick_lighting(.14,camera.global_position)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	# Six actual graphical frame wall samples. Software renderer is useful
	# for regression comparison only, not a user-PC FPS guarantee.
	var samples:Array[float]=[]
	for frame in range(6):
		var before:=Time.get_ticks_usec()
		city.tick_lighting(1.0/60.0,camera.global_position)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		samples.append(float(Time.get_ticks_usec()-before)/1000.0)
	samples.sort()
	var mean:=0.0
	for ms in samples:mean+=ms
	mean/=float(samples.size())
	var img:=get_viewport().get_texture().get_image()
	var path:="res://hero-preview-"+label+".png"
	if img==null or img.is_empty() or img.save_png(path)!=OK:
		push_error("Unable to capture actual hero viewport: "+label)
		get_tree().quit(3)
		return false
	# Conservative projected box of visible character meshes, not a substitute
	# for checking the actual PNG/pose. Full-body angles should keep it inside
	# the viewport; first-person/face/hand shots intentionally crop.
	var screen_min:=Vector2(INF,INF)
	var screen_max:=Vector2(-INF,-INF)
	var behind:=0
	var projected:=0
	for item in hero_controller.get_mesh_slots().values():
		var mi:=item as MeshInstance3D
		if not mi.visible or mi.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or mi.mesh==null:continue
		var box:=mi.mesh.get_aabb()
		for i in range(8):
			var world_point:=mi.to_global(box.get_endpoint(i))
			if camera.is_position_behind(world_point):
				behind+=1
				continue
			var screen:=camera.unproject_position(world_point)
			screen_min=screen_min.min(screen)
			screen_max=screen_max.max(screen)
			projected+=1
	var vp:=get_viewport()
	var draws:=vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var objects:=vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
	print("HERO_CAPTURE_OK: ",path," size=",img.get_size()," mean_wall_ms=",snappedf(mean,.01)," p95_wall_ms=",snappedf(samples.back(),.01)," viewport_draw_calls=",draws," viewport_objects=",objects," engine_video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)," engine_texture_bytes=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)," renderer=",RenderingServer.get_current_rendering_method()," adapter=",RenderingServer.get_video_adapter_name()," conservative_projected_bounds=",screen_min,"..",screen_max," projected_corners=",projected," behind_corners=",behind)
	return true

func font_label(size:int,color:String)->Label:
	return Iron.label(size,Color(color))

func _overlay_label(size:int,color:Color)->Label:
	var n:=Iron.label(size,color)
	n.mouse_filter=Control.MOUSE_FILTER_IGNORE
	n.add_theme_color_override("font_outline_color",Color("#111210"))
	n.add_theme_constant_override("outline_size",4)
	return n

func make_ui()->void:
	ui_root=Control.new()
	ui_root.name="IronInterface"
	ui_root.theme=Iron.build()
	ui_root.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.add_child(ui_root)
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud=Control.new()
	hud.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chapter=_overlay_label(13,Iron.BRASS)
	chapter.set_position(Vector2(30,26))
	hud.add_child(chapter)
	goal=_overlay_label(17,Iron.TEXT)
	goal.position=Vector2(30,47)
	goal.custom_minimum_size.x=310
	goal.size.x=420
	goal.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	hud.add_child(goal)
	compass=Compass.new()
	compass.mouse_filter=Control.MOUSE_FILTER_IGNORE
	hud.add_child(compass)
	compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass.offset_left=-156
	compass.offset_right=156
	compass.offset_top=17
	compass.offset_bottom=62
	prompt=_overlay_label(19,Iron.TEXT)
	hud.add_child(prompt)
	prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt.offset_top=-79
	prompt.offset_bottom=-39
	prompt.offset_left=-390
	prompt.offset_right=390
	prompt.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	prompt.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notices=Notices.new()
	notices.reduced_motion=prefs.reduced_motion
	hud.add_child(notices)
	notices.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	notices.offset_left=-322
	notices.offset_right=-24
	notices.offset_top=28
	notices.offset_bottom=104
	menu_scrim=ColorRect.new()
	menu_scrim.color=Color("#111210b8")
	ui_root.add_child(menu_scrim)
	menu_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_scrim.hide()
	ui_root.add_child(pane)
	pane.clip_contents=true
	var column:=VBoxContainer.new()
	column.add_theme_constant_override("separation",7)
	pane.add_child(column)
	speaker=Iron.label(13,Iron.BRASS)
	column.add_child(speaker)
	title=Iron.label(30,Iron.TEXT,true)
	title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	column.add_child(title)
	var rule:=Iron.line()
	column.add_child(rule)
	var scroll:=ScrollContainer.new()
	scroll.name="DialogScroll"
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus=true
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	dialog_content=BoxContainer.new()
	dialog_content.vertical=true
	dialog_content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	dialog_content.add_theme_constant_override("separation",16)
	scroll.add_child(dialog_content)
	text=Iron.label(20,Iron.TEXT)
	text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	text.size_flags_stretch_ratio=1.45
	dialog_content.add_child(text)
	opts=VBoxContainer.new()
	opts.add_theme_constant_override("separation",3)
	opts.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	opts.size_flags_stretch_ratio=1.0
	dialog_content.add_child(opts)
	pane.hide()
	cinematic.setup(self,ui_root)
	ui_root.resized.connect(_layout_dialogue)
	apply_ui_prefs()
	update_goal()

func apply_ui_prefs()->void:
	get_window().content_scale_size=Vector2i(roundi(1280.0/prefs.scale),roundi(720.0/prefs.scale))
	hud.visible=prefs.show_hud and not opened
	compass.visible=prefs.show_compass
	goal.visible=prefs.show_objective
	chapter.visible=prefs.show_objective
	notices.reduced_motion=prefs.reduced_motion
	_layout_dialogue()

func _layout_dialogue()->void:
	if not is_instance_valid(ui_root):return
	var screen:=ui_root.size
	var menu:=ui_kind=="menu"
	# Bottom-centre cinematic subtitles vs left-hand full-screen pause.
	var split:=not menu and screen.x>=1020.0
	dialog_content.vertical=not split
	opts.custom_minimum_size.x=290.0 if split else 0.0
	var width:=minf(screen.x-60.0,590.0 if menu else 1120.0)
	var lines:=maxi(1,ceili(float(text.text.length())/maxf(22.,width/10.)))
	var desired:=90.0+float(lines)*28.0+float(opts.get_child_count())*39.0
	var height:=minf(screen.y-60.0,screen.y*.82 if menu else minf(screen.y*.37,maxf(180.0,desired)))
	pane.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pane.position=Vector2(40, (screen.y-height)*.5) if menu else Vector2((screen.x-width)*.5,screen.y-height-24)
	pane.size=Vector2(width,height)
	pane.set_deferred("size",Vector2(width,height))
	var plate:=Iron.flat(Color("#22231f").lerp(Iron.BG,.25) if menu else Color(0.067,0.071,0.063,prefs.subtitle_opacity),Color.TRANSPARENT,0,22.0)
	plate.border_width_top=1
	plate.border_color=Iron.BRASS
	pane.add_theme_stylebox_override("panel",plate)
	text.add_theme_font_size_override("font_size",19 if menu else prefs.subtitle_size)
	title.add_theme_font_size_override("font_size",34 if menu else 24)

func update_goal()->void:
	var current:String=tale.objective()
	var ink_goal:=campaign.objective()
	if not ink_goal.is_empty():current=ink_goal
	if promise and tale.result.is_empty():current="Отнесите Герду обещание Рупрехта"
	goal.text=current
	chapter.text="ВАЛЬДЕНБУРГ  /  ЧЕРНИЛА И КРОВЬ" if tale.lead_started else "ВАЛЬДЕНБУРГ  /  ПРОЛОГ"
	if not ink_goal.is_empty():chapter.text="ВАЛЬДЕНБУРГ  /  ЦЕНА ЧЕРНИЛ"
	if not last_objective.is_empty() and current!=last_objective:
		notices.announce(current,"ЛЕТОПИСЬ  /  ОБНОВЛЕНО")
	last_objective=current

func _objective_bearing()->float:
	var target_pos:Vector3
	var ink_target:=campaign.bearing_target()
	if is_instance_valid(ink_target):target_pos=ink_target.global_position
	elif not tale.witness_choice.is_empty():return INF
	elif tale.letter_read or not tale.result.is_empty() and not tale.lead_started:target_pos=city.vendor.global_position
	elif tale.lead_started:target_pos=city.lead_letter.global_position
	elif promise or tale.ledger or tale.route.is_empty():target_pos=city.ger.global_position
	elif tale.route=="proof":target_pos=city.ledger.global_position
	else:target_pos=city.rup.global_position
	var offset:=target_pos-hero.global_position
	if offset.length_squared()<.04:return INF
	return wrapf(rad_to_deg(atan2(offset.x,-offset.z)),0.,360.)

func _open_ui(actor:Node3D=null)->void:
	if interactions.ready and interactions.motion_locked():interactions.interrupt()
	if city.life.ready and is_instance_valid(actor):city.life.suspend_work(actor)
	opened=true
	hero.velocity=Vector3.ZERO
	locomotion.reset(hero_model.rotation.y)
	if is_instance_valid(hero_controller):hero_controller.reset_contacts()
	focus=actor
	if is_instance_valid(hero_controller):
		hero_controller.update_locomotion(0.0,0.1)
		hero_controller.clear_action()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	hud.hide()

func dialogue(who:String,heading:String,body:String,choices:Array,actor:Node3D=null,title_case:=true)->void:
	if is_instance_valid(actor):
		_open_ui(actor)
		pane.hide()
		menu_scrim.hide()
		# Routine street questions retain the actual gameplay camera. Story
		# contracts and named conversations use the collision-tested director.
		var use_camera:=heading!="РЫНОЧНЫЕ СЛУХИ" and heading!="РЫНОЧНЫЙ РЯД" and heading!="ДЕЛО В ПРОТОКОЛЕ"
		cinematic.start(actor,who,heading,body,choices,use_camera)
		return
	if cinematic.active:
		cinematic.end()
		_set_camera_mode(third)
	_open_ui(actor)
	ui_kind="menu" if who=="Пауза" else "dialogue"
	menu_scrim.visible=ui_kind=="menu"
	speaker.text=who.to_upper() if title_case else "ЛЕТОПИСЬ"
	title.text=heading
	text.text=body
	for button in opts.get_children():
		opts.remove_child(button)
		button.queue_free()
	for choice in choices:
		var b:=Iron.button(choice[0],choice[1])
		b.add_theme_font_size_override("font_size",18)
		b.custom_minimum_size.y=34
		opts.add_child(b)
	_layout_dialogue()
	pane.show()
	if ui_fade and ui_fade.is_running():ui_fade.kill()
	pane.modulate.a=1.0 if prefs.reduced_motion else 0.0
	if not prefs.reduced_motion:
		ui_fade=pane.create_tween()
		ui_fade.tween_property(pane,"modulate:a",1.0,.22)
	var scroll:=pane.find_child("DialogScroll",true,false) as ScrollContainer
	if scroll:scroll.set_deferred("scroll_vertical",0)
	if opts.get_child_count()>0:(opts.get_child(0) as Button).grab_focus()

func resume()->void:
	if is_instance_valid(inspection) and inspection.is_open():inspection.end()
	if interactions.ready and interactions.container_open:interactions.interrupt()
	if cinematic.active:
		var had_camera:bool=cinematic.has_camera
		var ending_pose:=camera.global_transform
		var ending_fov:=camera.fov
		cinematic.end()
		_set_camera_mode(third)
		if had_camera and camera_ready:camera_rig.restore_from(ending_pose,ending_fov)
	opened=false
	locomotion.reset(hero_model.rotation.y)
	hero.velocity=Vector3.ZERO
	focus=null
	if is_instance_valid(hero_controller):hero_controller.clear_action()
	pane.hide()
	menu_scrim.hide()
	hud.visible=prefs.show_hud
	last_prompt=""
	Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	update_goal()

func record_dialogue_choice(who:String,heading:String,label:String)->void:
	dialogue_history.append({"speaker":who,"node":heading,"choice":label})
	# Only committed actual outcomes; opening/cancelling a conversation has no effect.
	if city.life.ready and is_instance_valid(focus):
		var tone:float=float({"Передать книгу Герду":.85,"Попробую договориться":.3,"Передать письмо, не называя Марту":.7,"Приложить к письму показания Марты":.1,"Найду книгу":.3}.get(label,0.0))
		city.life.committed(focus,heading,label,tone)
	if dialogue_history.size()>200:dialogue_history.pop_front()

func load_quality() -> void:
	quality=DisplayConfig.load_quality()

func set_quality() -> void:
	quality=(quality+1)%QUALITY_NAMES.size()
	perf_settings.set_custom_level(quality)
	_apply_graphics()
	pause_game()

func _apply_hero_quality() -> void:
	if not is_instance_valid(hero_controller): return
	hero_controller.set_motion_quality(quality)
	# The rebuilt hero uses a higher close budget; keep lighter rigs for low/medium.
	var wanted:=2 if quality==0 else (1 if quality==1 else 0)
	if not hero_controller.set_lod(wanted):
		hero_controller.set_lod(0)

func _set_camera_mode(value:bool,smooth:=false)->void:
	third=value
	if smooth and camera_ready:
		camera_rig.set_perspective(value)
		_apply_camera_mask()
		return
	if is_instance_valid(hero_controller):
		hero_model.show()
		hero_controller.set_first_person(not third)
		_camera_mask=not third
		if not third:hero_model.rotation.y=yaw
	else:hero_model.visible=third
	if camera_ready:camera_rig.reset()
	update_view()

func _apply_camera_mask()->void:
	if not camera_ready:return
	var fp:bool=camera_rig.wants_first_person_mask()
	if is_instance_valid(hero_controller):
		if fp!=_camera_mask or fp!=hero_controller.is_first_person():
			hero_controller.set_first_person(fp)
			_camera_mask=fp
		hero_model.show()
	else:hero_model.visible=not fp

func _control_settings_path()->String:
	for arg in OS.get_cmdline_user_args():
		if arg in ["--smoke-ui","--smoke-controls","--record-camera","--smoke-camera-demo","--smoke-interaction","--record-interaction","--smoke-interaction-demo","--smoke-physics","--record-physics-ragdoll","--smoke-ragdoll-city"]:return "user://qa-player-controls.cfg"
	return PlayerSettings.PATH

func _save_controls()->void:
	controls.save_values(_control_settings_path())
	prefs.interact_key=controls.get_key("interact")
	last_prompt=""

func switch_fullscreen() -> void:
	DisplayConfig.toggle_fullscreen()
	pause_game()

func next_light_hour() -> void:
	light_hour_index=(light_hour_index+1)%LIGHT_HOURS.size()
	city.light_director.set_time(LIGHT_HOURS[light_hour_index],false)
	lighting_menu()

func toggle_weather() -> void:
	light_weather=1.0 if light_weather<.5 else 0.0
	city.light_director.set_weather(light_weather,false)
	lighting_menu()

func toggle_day_cycle() -> void:
	city.light_director.advance_clock=not city.light_director.advance_clock
	lighting_menu()

func lighting_menu() -> void:
	var day_label := "Смена суток: " + ("включена" if city.light_director.advance_clock else "пауза")
	dialogue("Пауза","СВЕТ И ПОГОДА","Смените время суток или погоду. Свет перестраивается плавно. Текущее время: %02d:%02d" % [int(city.light_director.get_time()), int(fmod(city.light_director.get_time(),1.0)*60.0)],[["Время: "+LIGHT_HOUR_NAMES[light_hour_index],next_light_hour],["Погода: "+("пасмурная" if light_weather>.5 else "ясная"),toggle_weather],[day_label,toggle_day_cycle],["Назад",settings_menu]])

func pause_game()->void:
	# Captured before the overlay appears, never an illustrative/mock screenshot.
	if not opened and DisplayServer.get_name()!="headless":
		ui_shot=get_viewport().get_texture().get_image()
	dialogue("Пауза","ПЕРЕДЫШКА","Вальденбург  ·  "+tale.objective(),[
		["Продолжить странствие",resume],["Сохранить",save_menu],["Загрузить",load_menu],
		["Снаряжение  ·  I",equipment_menu],["Карта  ·  M",map_menu],["Журнал  ·  J",journal_menu],
		["Настройки",settings_menu],["В главное меню",confirm_menu],["Выйти из игры",confirm_quit]])

func settings_menu()->void:
	dialogue("Пауза","НАСТРОЙКИ","Настройки сохраняются на этом устройстве.",[
		["Экран и графика",graphics_menu],["Свет и погода",lighting_menu],
		["Звук",audio_menu],["Интерфейс и доступность",interface_menu],
		["Управление",control_menu],["Камера",camera_settings_menu],["Создатели",show_credits],["Назад",pause_game]])

func graphics_menu()->void:
	var profile_name:String=PerfSettings.NAMES.get(perf_settings.profile,"Пользовательский")
	var requested:=perf_settings.effective_memory()
	var memory_note:=" (применится при следующем запуске мира)" if requested!=effective_memory else ""
	dialogue("Пауза","ЭКРАН И ГРАФИКА","Рендерер: "+DisplayConfig.renderer_label(DisplayConfig.active_renderer())+". Настройки не изменяют сюжет, население и физику. Смена рендерера доступна в главном меню.",[
		["Профиль: "+profile_name,graphics_profiles_menu],
		["Ручные графические параметры",graphics_detail_menu],
		["Качество: "+QUALITY_NAMES[quality],func():quality=(quality+1)%QUALITY_NAMES.size();perf_settings.set_custom_level(quality);_apply_graphics();graphics_menu()],
		["Память: "+perf_settings.memory_label()+memory_note,func():perf_settings.cycle_memory();perf_settings.save_values();graphics_menu()],
		["Подгрузка жилых комнат (эксп.): "+("вкл." if perf_settings.room_streaming else "выкл.")+" · Economy, следующий запуск",func():perf_settings.room_streaming=not perf_settings.room_streaming;perf_settings.save_values();graphics_menu()],
		["FPS: "+("без лимита" if perf_settings.fps_limit==0 else str(perf_settings.fps_limit)),func():_cycle_fps();graphics_menu()],
		["VSync: "+("вкл." if perf_settings.vsync else "выкл."),func():perf_settings.vsync=not perf_settings.vsync;perf_settings.save_values();perf_settings.apply_display();graphics_menu()],
		["Экран: "+("полный" if DisplayConfig.load_fullscreen() else "оконный")+"  ·  F11",func():DisplayConfig.toggle_fullscreen();graphics_menu()],
		["Оконное разрешение: %d × %d"%[DisplayConfig.load_window_size().x,DisplayConfig.load_window_size().y],cycle_resolution],
		["Тест производительности",benchmark_confirm],
		["Сравнить Normal / Economy",benchmark_compare_confirm],
		["Панель измерений  ·  F3",func():if is_instance_valid(perf_overlay):perf_overlay.set_overlay_open(not perf_overlay.is_open())],
		["Назад",settings_menu]])

func graphics_detail_menu()->void:
	var choices:Array=[]
	for id in GraphicsControls.MAXIMUM:
		var key:String=id
		choices.append([graphics_controls.label(key),func():_cycle_graphics_detail(key)])
	choices.append(["Сбросить ручные параметры",_reset_graphics_detail])
	choices.append(["Назад",graphics_menu])
	dialogue("Пауза","РУЧНЫЕ ГРАФИЧЕСКИЕ ПАРАМЕТРЫ","По профилю — наследуется исходный графический уровень. Только Forward+ поддерживает экранные отражения и расширенное освещение (SSAO/GI, объёмный туман). Анизотропия влияет на поддерживающие её материалы земли и растительности; карты не заменяются. Дальность деталей учитывает выбранную базовую геометрию, не отключает здания и коллизии. Искры и динамика кошеля — только визуальные эффекты.",choices)

func _cycle_graphics_detail(key:String)->void:
	graphics_controls.cycle(key)
	graphics_controls.save_values()
	_apply_graphics()
	graphics_detail_menu()

func _reset_graphics_detail()->void:
	graphics_controls.replace_snapshot({})
	graphics_controls.save_values()
	_apply_graphics()
	graphics_detail_menu()

func graphics_profiles_menu()->void:
	var options:Array=[]
	for id in PerfSettings.PROFILES:
		var p:String=id
		options.append([str(PerfSettings.NAMES[p]),func():_choose_graphics_profile(p)])
	options.append(["Назад",graphics_menu])
	dialogue("Пауза","ГРАФИЧЕСКИЕ ПРОФИЛИ","Автоматический — выбор из сопоставимых реальных тестов. Экономичный — Low + подгрузка 24 архитектурных моделей и трактира; можно отдельно выбрать высокую графику. Автополитика памяти не включает подгрузку без подтверждённой пользы. Кинематографический — Ultra, увеличенная дальность геометрии и 4x MSAA в Compatibility; очень высокая нагрузка. Остальные используют существующие реальные уровни качества. "+perf_settings.auto_note,options)

func _choose_graphics_profile(id:String)->void:
	quality=perf_settings.choose_profile(id)
	_apply_graphics()
	if id=="auto":graphics_profiles_menu()
	else:graphics_menu()

func _apply_graphics()->void:
	city.apply_quality(quality)
	_apply_hero_quality()
	graphics_controls.apply(self)
	DisplayConfig.save_quality(quality)
	perf_settings.save_values()
	perf_settings.apply_display()

func _cycle_fps()->void:
	var values:Array=PerfSettings.TARGETS
	perf_settings.fps_limit=values[(values.find(perf_settings.fps_limit)+1)%values.size()]
	perf_settings.save_values();perf_settings.apply_display()

func benchmark_confirm()->void:
	dialogue("Пауза","ТЕСТ ПРОИЗВОДИТЕЛЬНОСТИ","Тест запустится в отдельном процессе с текущим графическим профилем, политикой памяти, разрешением, рендерером, VSync и лимитом кадров. Текущее несохранённое странствие будет завершено. После теста игра закроется; отчёты CSV/JSON хранятся в папке benchmarks игровых данных. Сохраните игру перед запуском. Не меняйте размер окна во время теста.",[["Запустить тест и завершить странствие",_launch_benchmark],["Отмена",graphics_menu]])

func _benchmark_selected_snapshot()->Dictionary:
	var root:=get_tree().root
	var full:bool=root.mode==Window.MODE_FULLSCREEN or root.mode==Window.MODE_EXCLUSIVE_FULLSCREEN
	var custom:Dictionary={}
	for property in get_property_list():
		if str(property.name)=="graphics_controls":
			custom=get("graphics_controls").snapshot();break
	return perf_settings.benchmark_snapshot(quality,DisplayConfig.active_renderer(),DisplayServer.window_get_size(),full,true,custom)

func _launch_benchmark()->void:
	var pid:=PerfSettings.launch_benchmark(quality,_benchmark_selected_snapshot())
	if pid>0:_request_game_quit()
	else:dialogue("Пауза","ТЕСТ НЕ ЗАПУЩЕН","Не удалось запустить отдельный процесс. Странствие не завершено.",[["Назад",graphics_menu]])

func benchmark_compare_confirm()->void:
	dialogue("Пауза","СРАВНЕНИЕ ПАМЯТИ","Два последовательных теста с одним графическим профилем, одним разрешением и рендерером: Normal и Economy. Лимит кадров и VSync сняты только на время сравнения; сохранения и настройки не изменяются. Сохраните странствие перед запуском. После двух прогонов откроется папка отчёта.",[["Сравнить и завершить странствие",_launch_benchmark_compare],["Отмена",graphics_menu]])

func _launch_benchmark_compare()->void:
	var pid:=PerfSettings.launch_benchmark(quality,_benchmark_selected_snapshot(),true)
	if pid>0:_request_game_quit()
	else:dialogue("Пауза","СРАВНЕНИЕ НЕ ЗАПУЩЕНО","Не удалось запустить отдельный процесс. Странствие не завершено.",[["Назад",graphics_menu]])

func _performance_status()->String:
	var active:=0
	if city.life.ready:
		for id in city.life.actors:
			if city.life._active(id):active+=1
	for actor in city.ink.people.values():
		if is_instance_valid(actor) and actor.visible:active+=1
	if is_instance_valid(duel.actor) and duel.actor.visible:active+=1
	var snap:Dictionary=memory_manager.snapshot() if is_instance_valid(memory_manager) else {}
	var high:=0;var total:=0
	var arts:Array=city.architecture_art+city.residence_set.arts
	if is_instance_valid(city.landmarks):arts.append_array(city.landmarks.arts)
	if is_instance_valid(city.fortifications):arts.append_array(city.fortifications.arts)
	for art in arts:
		total+=1
		if is_instance_valid(art.visual):high+=1
	var room_high:=0;var room_total:=0
	for data in [city.cottage_room.room_art if is_instance_valid(city.cottage_room) else null, city.merchant_room.room_visual if is_instance_valid(city.merchant_room) else null]:
		if not is_instance_valid(data):continue
		room_total+=1
		if not data.has_meta("static_room_stream") or not bool(data.active_low):room_high+=1
	return "\nПрофиль: %s (%s)  |  RAM: %s / %s\nNPC в сцене: %d  |  активные тела: %d\nАрхитектура LOD0: %d/%d  |  очередь загрузки: %s"%[PerfSettings.NAMES.get(perf_settings.profile,"Пользовательский"),QUALITY_NAMES[quality],effective_memory,str(snap.get("pressure","н/д")),active,int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),high,total,str(snap.get("queued_paths","н/д"))]+("\nИИ: средняя оценка %.0f мкс (%d измерений)"%[float(city.life.decision_usec)/maxi(1,city.life.decision_samples),city.life.decision_samples] if city.life.decision_samples>0 else "\nИИ: н/д")+"\nИнтерьеры LOD0: %d/%d  |  очередь моделей: %s"%[room_high,room_total,str(snap.get("visual_admission_queue","н/д"))]

func cycle_resolution()->void:
	var i:=DisplayConfig.WINDOW_SIZES.find(DisplayConfig.load_window_size())
	DisplayConfig.set_window_size(DisplayConfig.WINDOW_SIZES[(i+1)%DisplayConfig.WINDOW_SIZES.size()])
	graphics_menu()

func interface_menu()->void:
	dialogue("Пауза","ИНТЕРФЕЙС","Настройте видимость подсказок, навигацию и доступность.",[
		["HUD: "+("вкл." if prefs.show_hud else "выкл."),func():prefs.show_hud=not prefs.show_hud;save_interface()],
		["Компас: "+("вкл." if prefs.show_compass else "выкл."),func():prefs.show_compass=not prefs.show_compass;save_interface()],
		["Постоянная цель: "+("вкл." if prefs.show_objective else "выкл."),func():prefs.show_objective=not prefs.show_objective;save_interface()],
		["Шрифт реплик: %d"%prefs.subtitle_size,func():prefs.subtitle_size=16 if prefs.subtitle_size>=26 else prefs.subtitle_size+2;save_interface()],
		["Плотность подложки: %d%%"%roundi(prefs.subtitle_opacity*100),func():prefs.subtitle_opacity=.64 if prefs.subtitle_opacity>=.98 else minf(1.0,prefs.subtitle_opacity+.12);save_interface()],
		["Масштаб: %d%%"%roundi(prefs.scale*100),func():prefs.scale=.85 if prefs.scale>=1.24 else minf(1.25,prefs.scale+.1);save_interface()],
		["Декоративная анимация: "+("выкл." if prefs.reduced_motion else "вкл."),func():prefs.reduced_motion=not prefs.reduced_motion;save_interface()],
		["Реплики: "+("автоматически" if prefs.dialogue_auto else "вручную"),func():prefs.dialogue_auto=not prefs.dialogue_auto;save_interface()],
		["Назад",settings_menu]])

func save_interface()->void:
	prefs.save_values()
	apply_ui_prefs()
	interface_menu()

func audio_menu()->void:
	var level:=roundi(db_to_linear(AudioServer.get_bus_volume_db(0))*100.0)
	var menu_audio:=get_node("/root/UIAudio")
	var ui_level:=roundi(float(menu_audio.level)*100.0)
	dialogue("Пауза","ЗВУК","Общая громкость мира и окружения.",[
		["Громкость мира: %d%%"%level,func():set_audio_level(0.0 if level>=100 else minf(1.0,float(level+20)/100.0));audio_menu()],
		["Громкость интерфейса: %d%%"%ui_level,func():menu_audio.set_level(0.0 if ui_level>=100 else minf(1.0,float(ui_level+20)/100.0));audio_menu()],
		["Назад",settings_menu]])

func set_audio_level(level:float)->void:
	AudioServer.set_bus_volume_db(0,linear_to_db(maxf(level,.0001)))
	var cfg:=ConfigFile.new()
	cfg.set_value("sound","master",level)
	cfg.save("user://audio.cfg")

func _key_name(action:String)->String:
	var code:int=controls.get_key(action)
	return OS.get_keycode_string(code)

func control_menu()->void:
	dialogue("Пауза","УПРАВЛЕНИЕ","Клавиатура и геймпад. Стрелки остаются дополнительными клавишами движения, Alt — медленный шаг, Tab — снаряжение. В диалогах управление ответами отделено от игрового движения.",[
		["Переназначить клавиши",binding_menu],
		["Клавиша реплики: "+OS.get_keycode_string(prefs.dialogue_advance_key),func():
			var keys:=[KEY_SPACE,KEY_E,KEY_F]
			prefs.dialogue_advance_key=keys[(keys.find(prefs.dialogue_advance_key)+1)%keys.size()]
			prefs.save_values()
			control_menu()],
		["Настройки камеры",camera_settings_menu],
		["Назад",settings_menu]])

func binding_menu()->void:
	_key_capture=""
	var rows:Array=[]
	for action in PlayerSettings.DEFAULT_KEYS:
		var name_:String=action
		rows.append([str(PlayerSettings.LABELS[action])+"  ·  "+_key_name(action),func():rebind_key(name_)])
	rows.append(["Назад",control_menu])
	dialogue("Пауза","КЛАВИШИ","Выберите действие. Занятые сочетания не перезаписываются. Дополнительные стрелки, Alt и Tab сохраняются.",rows)

func rebind_key(action:String,error:="")->void:
	dialogue("Пауза","НАЗНАЧЕНИЕ КЛАВИШИ",("Нажмите новую клавишу для «"+str(PlayerSettings.LABELS[action])+"». "+error).strip_edges(),[["Отмена",binding_menu]])
	_key_capture=action

func _adjust_camera(name:String,delta:float,low:float,high:float,menu:Callable)->void:
	var value:=float(controls.get(name))
	controls.set(name,low if value>=high-.00001 else minf(high,value+delta))
	_save_controls()
	menu.call()

func _toggle_camera(name:String,menu:Callable)->void:
	controls.set(name,not bool(controls.get(name)))
	_save_controls()
	menu.call()

func camera_settings_menu()->void:
	var rows:Array=[
		["Чувствительность мыши X: %.1f%%"%(controls.mouse_x/.0024*100.0),func():_adjust_camera("mouse_x",.0004,.0008,.0048,camera_settings_menu)],
		["Чувствительность мыши Y: %.1f%%"%(controls.mouse_y/.0024*100.0),func():_adjust_camera("mouse_y",.0004,.0008,.0048,camera_settings_menu)],
		["Инверсия горизонтали: "+("вкл." if controls.invert_x else "выкл."),func():_toggle_camera("invert_x",camera_settings_menu)],
		["Инверсия вертикали: "+("вкл." if controls.invert_y else "выкл."),func():_toggle_camera("invert_y",camera_settings_menu)],
		["FOV первое лицо: %.0f°"%controls.fp_fov,func():_adjust_camera("fp_fov",5.,55.,100.,camera_settings_menu)],
		["FOV третье лицо: %.0f°"%controls.tp_fov,func():_adjust_camera("tp_fov",5.,45.,95.,camera_settings_menu)],
		["Дистанция: %.2f м"%controls.distance,func():_adjust_camera("distance",.25,1.15,5.25,camera_settings_menu)],
		["Высота орбиты: %.2f м"%controls.height,func():_adjust_camera("height",.10,1.2,2.0,camera_settings_menu)],
		["Плечо: "+("правое" if controls.shoulder>0 else "левое"),func():controls.shoulder=-controls.shoulder;_save_controls();camera_settings_menu()],
		["Переходы и физические эффекты",camera_effects_menu],
		["Геймпад",camera_pad_menu],
		["Назад",settings_menu]]
	dialogue("Пауза","КАМЕРА","Настройте обзор и чувствительность. Безопасное сокращение расстояния у стен работает независимо от выбранных эффектов.",rows)

func camera_effects_menu()->void:
	dialogue("Пауза","ПЛАВНОСТЬ КАМЕРЫ","Сглаживание касается положения, а не задержки мыши. Реакции камеры ограничены и не накапливают смещение.",[
		["Сглаживание: %.0f"%controls.smoothing,func():_adjust_camera("smoothing",2.,2.,30.,camera_effects_menu)],
		["Переход вида: %.2f с"%controls.transition_seconds,func():_adjust_camera("transition_seconds",.05,.20,.40,camera_effects_menu)],
		["Покачивание: "+("вкл." if controls.bob else "выкл."),func():_toggle_camera("bob",camera_effects_menu)],
		["Боковое движение и приземление: "+("вкл." if controls.shake else "выкл."),func():_toggle_camera("shake",camera_effects_menu)],
		["Динамический FOV: "+("вкл." if controls.dynamic_fov else "выкл."),func():_toggle_camera("dynamic_fov",camera_effects_menu)],
		["Адаптация в тесноте: "+("вкл." if controls.auto_correction else "выкл."),func():_toggle_camera("auto_correction",camera_effects_menu)],
		["Назад",camera_settings_menu]])

func camera_pad_menu()->void:
	dialogue("Пауза","ГЕЙМПАД","Правый стик задаёт обзор, левый сохраняет аналоговое управление.",[
		["Горизонталь: %.1f"%controls.gamepad_x,func():_adjust_camera("gamepad_x",.3,.3,5.,camera_pad_menu)],
		["Вертикаль: %.1f"%controls.gamepad_y,func():_adjust_camera("gamepad_y",.3,.3,5.,camera_pad_menu)],
		["Мёртвая зона: %.2f"%controls.deadzone,func():_adjust_camera("deadzone",.05,.05,.6,camera_pad_menu);controls.install_actions()],
		["Назад",camera_settings_menu]])

func confirm_menu()->void:
	dialogue("Пауза","В ГЛАВНОЕ МЕНЮ","Несохранённый прогресс будет потерян.",[["Вернуться",_return_to_menu_after_drain],["Отмена",pause_game]])

func confirm_quit()->void:
	dialogue("Пауза","ПОКИНУТЬ ИГРУ","Несохранённый прогресс будет потерян.",[["Выйти",_request_game_quit],["Отмена",pause_game]])

func save_menu()->void:
	if ProgressSave.exists():
		var old:=ProgressSave.read()
		dialogue("Пауза","СОХРАНЕНИЕ","Перезаписать контрольную запись?\n"+str(old.get("date",""))+" · "+str(old.get("objective","")),[["Перезаписать",save_journey],["Отмена",pause_game]])
	else:save_journey()

func save_journey()->void:
	if duel.active:
		notices.announce("Сначала закончите тренировку","СОХРАНЕНИЕ");return
	if campaign.combat.active:
		dialogue("Пауза","СОХРАНЕНИЕ","Завершите или прервите противостояние.",[["Продолжить",resume],["Назад",pause_game]])
		return
	if interactions.ready and not interactions.can_save():
		dialogue("Пауза","СОХРАНЕНИЕ","Сначала поставьте удерживаемый предмет или дождитесь полной остановки упавшей кружки.",[["Продолжить",resume],["Назад",pause_game]])
		return
	var fixtures:Dictionary={}
	for k in city.interior_runtime.fixtures:
		var row:Dictionary=city.interior_runtime.fixtures[k]
		var pivot:=row.pivot as Node3D
		fixtures[k]={"open":row.open,"angle":pivot.rotation.y if row.type=="door" else pivot.rotation.x}
	var d:Dictionary={"position":hero.position,"yaw":yaw,"pitch":pitch,"third":third,"route":tale.route,"ledger":tale.ledger,"result":tale.result,"lead":tale.lead_started,"letter":tale.letter_read,"witness":tale.witness_choice,"promise":promise,"seconds":recorded_seconds+session_seconds,"date":Time.get_datetime_string_from_system(false,true),"location":"Вальденбург","objective":tale.objective(),"fixtures":fixtures}
	d["landmark_layout"]=1 if is_instance_valid(city.landmarks) else 0
	d["dialogue_history"]=dialogue_history.duplicate(true)
	d["ink_contract"]=campaign.snapshot()
	d["objective"]=goal.text
	if city.life.ready:d["npc_life"]=city.life.snapshot()
	if interactions.ready:d["interaction_world"]=interactions.snapshot()
	d["hour"]=city.light_director.get_time()
	d["weather"]=light_weather
	d["day_cycle"]=city.light_director.advance_clock
	if is_instance_valid(hero_controller):
		var slots:Dictionary=hero_controller.get_mesh_slots()
		d["outfit"]="LinenShirt" if slots.has(&"LinenShirt") and slots[&"LinenShirt"].visible else "Gambeson"
		d["gloves"]=hero_controller.has_gloves()
		d["scabbard"]=slots.has(&"Scabbard") and slots[&"Scabbard"].visible
	var ok:=ProgressSave.write(d)
	if ok and ui_shot!=null and not ui_shot.is_empty():
		ui_shot.resize(640,360,Image.INTERPOLATE_LANCZOS)
		ui_shot.save_jpg(ProgressSave.image_path(),.85)
	dialogue("Пауза","СОХРАНЕНИЕ","Странствие сохранено." if ok else "Не удалось записать сохранение.",[["Продолжить",resume],["Назад",pause_game]])
	if ok:notices.announce("Странствие сохранено","СОХРАНЕНИЕ")

func load_menu()->void:
	var checkpoint:=ProgressSave.checkpoint()
	var d:Dictionary=checkpoint.data
	if d.is_empty():
		dialogue("Пауза","ЗАГРУЗКА","Сохранённого странствия ещё нет.",[["Назад",pause_game]])
		return
	var secs:=int(d.get("seconds",0))
	dialogue("Пауза","ЗАГРУЗКА",("Резервная запись. Последнее сохранение недоступно.\n" if checkpoint.recovered else "")+str(d.get("location","Вальденбург"))+" · "+str(d.get("date",""))+"\n"+str(d.get("objective",""))+"\nВ пути: %d ч %02d мин. Текущий несохранённый прогресс будет потерян."%[secs/3600,(secs%3600)/60],[["Загрузить запись",func():get_tree().root.set_meta("restore_journey",true);restart()],["Отмена",pause_game]])

func load_journey()->bool:
	var checkpoint:=ProgressSave.checkpoint()
	var d:Dictionary=checkpoint.data
	if d.is_empty():return false
	dialogue_history.clear()
	var stored_history:Variant=d.get("dialogue_history",[])
	if stored_history is Array:
		for row in stored_history:
			if row is Dictionary and dialogue_history.size()<200:
				dialogue_history.append({"speaker":str(row.get("speaker","")).left(80),"node":str(row.get("node","")).left(100),"choice":str(row.get("choice","")).left(180)})
	tale.route=d.route
	tale.ledger=d.ledger
	tale.result=d.result
	tale.lead_started=d.lead
	tale.letter_read=d.letter
	tale.witness_choice=d.witness
	promise=d.promise
	city.ledger.visible=not tale.ledger
	city.lead_letter.visible=tale.lead_started and not tale.letter_read
	if not tale.result.is_empty():
		city.rup.position=Vector3(26,0,-12)
		city.rup.hide()
		city.shutter.visible=tale.result=="deal"
		city.watch.visible=tale.result=="proof"
		(city.watch.get_child(city.watch.get_child_count()-1) as StaticBody3D).collision_layer=2 if city.watch.visible else 0
	var fixtures:Dictionary=d.get("fixtures",{})
	for k in city.interior_runtime.fixtures:
		if not fixtures.has(k):continue
		var row:Dictionary=city.interior_runtime.fixtures[k]
		var data:Dictionary=fixtures[k]
		row.open=bool(data.get("open",false))
		row.target=row.opened if row.open else row.closed
		row.angular_velocity=0.
		var angle:=clampf(float(data.get("angle",row.target)),minf(row.opened,row.closed),maxf(row.opened,row.closed))
		if row.type=="door":row.pivot.rotation.y=angle
		else:row.pivot.rotation.x=angle
	hero.position=d.position
	if is_instance_valid(city.fortifications) and not fixtures.has("south-gate-left"):
		var migrated:Vector3=city.fortifications.legacy_safe_position(hero.position)
		if migrated!=hero.position:
			migrated.y=city.surface_height(migrated.x,migrated.z)+.02;hero.position=migrated
	if is_instance_valid(city.landmarks) and int(d.get("landmark_layout",0))<1:
		var migrated:Vector3=city.landmarks.legacy_safe_position(hero.position)
		if migrated!=hero.position:
			migrated.y=city.surface_height(migrated.x,migrated.z)+.02;hero.position=migrated
	hero_model.position=hero.position
	yaw=float(d.get("yaw",0.0))
	pitch=clampf(float(d.get("pitch",0.0)),-1.15,1.15)
	_set_camera_mode(bool(d.get("third",false)))
	recorded_seconds=float(d.get("seconds",0.0))
	session_seconds=0.0
	light_weather=clampf(float(d.get("weather",0.0)),0.0,1.0)
	city.light_director.set_weather(light_weather,true)
	city.light_director.set_time(fposmod(float(d.get("hour",13.0)),24.),true)
	city.light_director.advance_clock=bool(d.get("day_cycle",true))
	if city.life.ready and d.get("npc_life",{}) is Dictionary:city.life.restore(d.get("npc_life",{}),hero.position)
	if interactions.ready and d.has("interaction_world"):
		if not interactions.restore(d.interaction_world):push_warning("Invalid world-object save data; retained initial props")
	if is_instance_valid(hero_controller) and d.has("outfit"):
		hero_controller.set_outfit(&"LinenShirt" if d.outfit=="LinenShirt" else &"Gambeson")
		hero_controller.set_gloves(bool(d.get("gloves",false)))
		hero_controller.set_garment_visible(&"Scabbard",bool(d.get("scabbard",true)))
	if d.has("ink_contract") and not campaign.restore(d.ink_contract):return false
	resume()
	if checkpoint.recovered:notices.announce("Загружена предыдущая сохранённая запись","ВОССТАНОВЛЕНИЕ")
	return true

func contract_journal_view()->Dictionary:return campaign.journal_view()
func contract_map_target()->Node3D:return campaign.bearing_target()
func duel_map_target()->Node3D:return duel.actor if duel.usable else null
func fortification_map_target()->Node3D:return city.fortifications.gate_root if is_instance_valid(city.fortifications) else null
func landmark_map_rows()->Array[Dictionary]:return city.landmarks.marker_rows() if is_instance_valid(city.landmarks) else []
func contract_objective()->String:return campaign.objective()

func map_menu()->void:
	_open_explorer(true)
func journal_menu()->void:
	_open_explorer(false)
func _open_explorer(is_map:bool)->void:
	_open_ui()
	pane.hide()
	menu_scrim.hide()
	if not is_instance_valid(explorer_panel):
		explorer_panel=load("res://ui/journal/explorer_panel.gd").new()
		ui_root.add_child(explorer_panel)
		explorer_panel.setup(self)
		explorer_panel.closed.connect(resume)
	if is_map:explorer_panel.open_map()
	else:explorer_panel.open_journal()

func _load_appearance()->void:
	if not is_instance_valid(hero_controller):return
	var cfg:=ConfigFile.new()
	if cfg.load("user://hero_appearance.cfg")!=OK:return
	var outfit:=StringName(cfg.get_value("appearance","outfit","Gambeson"))
	hero_controller.set_outfit(outfit)
	hero_controller.set_gloves(bool(cfg.get_value("appearance","gloves",false)))
	hero_controller.set_garment_visible(&"Scabbard",bool(cfg.get_value("appearance","scabbard",true)))

func _save_appearance()->void:
	if not is_instance_valid(hero_controller):return
	var slots:Dictionary=hero_controller.get_mesh_slots()
	var cfg:=ConfigFile.new()
	cfg.set_value("appearance","outfit","LinenShirt" if slots.has(&"LinenShirt") and slots[&"LinenShirt"].visible else "Gambeson")
	cfg.set_value("appearance","gloves",hero_controller.has_gloves())
	cfg.set_value("appearance","scabbard",slots.has(&"Scabbard") and slots[&"Scabbard"].visible)
	if cfg.save("user://hero_appearance.cfg")!=OK:push_warning("Appearance settings not saved")

func equipment_menu()->void:
	_open_ui()
	pane.hide()
	menu_scrim.hide()
	if not is_instance_valid(hero_controller):
		dialogue("Пауза","СНАРЯЖЕНИЕ","Модель экипировки недоступна.",[["Назад",pause_game]])
		return
	if not is_instance_valid(inventory_panel):
		inventory_panel=load("res://ui/inventory/inventory_panel.gd").new()
		ui_root.add_child(inventory_panel)
		inventory_panel.setup(self)
		inventory_panel.closed.connect(resume)
	inventory_panel.open()

func show_credits() -> void:
	dialogue("Пауза","АВТОРЫ МОДЕЛЕЙ","Колодец, жаровня и торговый ящик: Avramania, CC0 1.0.\n\nЖаровня опубликована на Sketchfab. Файлы предоставлены автором.\n\nГерд: анатомия, веса и мимика MakeHuman CC0; одежда, борода и усы RehmanPolanski, волосы CulturaLibre из CC0 пакетов; кожа Jartur69 и OnlyTheGhosts, CC0; ткань Poly Haven Rough Linen, CC0. Крой, риг, анимации и сборка переработаны для игры.\n\nНаёмник: MakeHuman CC0, кожа MargaretToigo и Mindfront CC0; общая топология и лицензированные материалы, индивидуальные морфы, одежда и анимации переработаны для игры.",[["Назад",pause_game]])

## Called only after final gameplay / benchmark measurement. Engine mixer
## releases stream playbacks on a subsequent mix, not synchronously at stop.
func prepare_audio_shutdown(quitting:bool=true)->Dictionary:
	if _audio_shutdown_started:
		while not _audio_shutdown_done:
			await get_tree().process_frame
		return _audio_shutdown_report
	_audio_shutdown_started=true
	set_process(false)
	set_physics_process(false)
	set_process_input(false)
	loading=true
	if is_instance_valid(memory_manager):memory_manager.set_process(false)
	if is_instance_valid(perf_overlay):perf_overlay.set_overlay_open(false)
	var stopped:=AudioShutdown.stop_players(self)
	# On menu/scene replacement the autoload is reused; do not clear its clip.
	if quitting:
		var ui_audio:=get_tree().root.get_node_or_null("UIAudio")
		stopped+=AudioShutdown.stop_players(ui_audio)
	var result:Dictionary={}
	if stopped>0:result=await AudioShutdown.drain(get_tree())
	result["players_stopped"]=stopped
	_audio_shutdown_report=result
	_audio_shutdown_done=true
	return result

func _request_game_quit(code:int=0)->void:
	if _scene_exit_requested:return
	_scene_exit_requested=true
	await prepare_audio_shutdown(true)
	get_tree().quit(code)

func _return_to_menu_after_drain()->void:
	if _scene_exit_requested:return
	_scene_exit_requested=true
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	await prepare_audio_shutdown(false)
	get_tree().change_scene_to_file("res://boot.tscn")

func _notification(what:int)->void:
	if what==NOTIFICATION_WM_CLOSE_REQUEST and _owns_quit_policy:
		_request_game_quit.call_deferred()

func _exit_tree()->void:
	if _owns_quit_policy:
		get_tree().auto_accept_quit=_previous_auto_accept_quit
	# Immediate quit from external test/error remains safe and idempotent.
	AudioShutdown.stop_players(self)

func restart() -> void:
	if _scene_exit_requested:return
	_scene_exit_requested=true
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	await prepare_audio_shutdown(false)
	get_tree().reload_current_scene()

func _input(e:InputEvent)->void:
	if loading:return
	if _key_capture.is_empty() and is_instance_valid(perf_overlay) and perf_overlay.handle_input(e):
		get_viewport().set_input_as_handled();return
	if is_instance_valid(inspection) and inspection.is_open():
		if e.is_action_pressed(controls.action("pause")) or e.is_action_pressed(controls.action("inspect")):
			_close_inspection()
			get_viewport().set_input_as_handled()
		elif inspection.handle_input(e):get_viewport().set_input_as_handled()
		return
	if cinematic.active:
		if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode==KEY_F11:
			DisplayConfig.toggle_fullscreen()
			get_viewport().set_input_as_handled()
		elif cinematic.handle_input(e):get_viewport().set_input_as_handled()
		return
	if not _key_capture.is_empty() and e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode==KEY_ESCAPE and _key_capture!="pause":
			_key_capture=""
			binding_menu()
		else:
			var action:=_key_capture
			if controls.set_key(action,e.physical_keycode):
				_key_capture=""
				_save_controls()
				binding_menu()
			else:rebind_key(action,"Эта клавиша уже занята или зарезервирована.")
		get_viewport().set_input_as_handled()
		return
	var inventory_open:=is_instance_valid(inventory_panel) and inventory_panel.visible
	var explorer_open:=is_instance_valid(explorer_panel) and explorer_panel.visible
	if e is InputEventKey and e.pressed and not e.echo:
		pad_used=false
		last_prompt=""
		if e.physical_keycode==KEY_F11:
			DisplayConfig.toggle_fullscreen()
			if opened and title.text=="ЭКРАН И ГРАФИКА":graphics_menu()
			get_viewport().set_input_as_handled()
			return
		if explorer_open:
			if e.physical_keycode==KEY_ESCAPE or e.is_action_pressed(controls.action("pause")):explorer_panel.close()
			elif e.is_action_pressed(controls.action("map")):explorer_panel.open_map()
			elif e.is_action_pressed(controls.action("journal")):explorer_panel.open_journal()
			else:return
			get_viewport().set_input_as_handled()
			return
		if inventory_open:
			# Tab is the gameplay inventory alias, but inside the wardrobe
			# Godot's focus traversal must receive Tab and Shift+Tab.
			if e.physical_keycode==KEY_TAB:return
			if e.is_action_pressed(controls.action("inventory")):
				inventory_panel.close()
				get_viewport().set_input_as_handled()
			return
		if opened and (e.physical_keycode==KEY_ESCAPE or e.is_action_pressed(controls.action("pause"))):
			resume()
			get_viewport().set_input_as_handled()
			return
		if opened:return
		if e.physical_keycode==KEY_H:
			prefs.show_hud=not prefs.show_hud
			prefs.save_values()
			apply_ui_prefs()
			return
	elif e is InputEventJoypadButton and e.pressed:
		pad_used=true
		last_prompt=""
		if (inventory_open or explorer_open) and (e.button_index==JOY_BUTTON_B or e.is_action_pressed(controls.action("pause"))):
			if inventory_open:inventory_panel.close()
			else:explorer_panel.close()
			get_viewport().set_input_as_handled()
			return
		if explorer_open and e.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			explorer_panel.cycle_page(-1 if e.button_index==JOY_BUTTON_LEFT_SHOULDER else 1)
			get_viewport().set_input_as_handled()
			return
		if inventory_open or explorer_open:return
		if opened and e.is_action_pressed(controls.action("pause")):
			resume()
			get_viewport().set_input_as_handled()
			return
		if opened:return
	if opened:return
	if duel.active and duel.handle_input(e):
		get_viewport().set_input_as_handled();return
	if campaign.combat.active:
		if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed:
					hero_model.rotation.y=yaw
					campaign.combat.attack()
			get_viewport().set_input_as_handled();return
		if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT:
			campaign.combat.block(e.pressed)
			get_viewport().set_input_as_handled();return
		if e.is_action_pressed(controls.action("pause")):
			campaign.combat.cancel();get_viewport().set_input_as_handled();return
		if e.is_action_pressed(controls.action("interact")) or e.is_action_pressed(controls.action("inventory")) or e.is_action_pressed(controls.action("map")) or e.is_action_pressed(controls.action("journal")) or e.is_action_pressed(controls.action("inspect")):
			get_viewport().set_input_as_handled();return
	if e.is_action_pressed(controls.action("pause")):
		if interactions.motion_locked() and not interactions.carry_blocked:interactions.interrupt()
		else:pause_game()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("interact")):
		interact()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("drop_item")) and interactions.is_holding():
		interactions.release_item()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("inspect")):
		inspect_target()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("perspective")):
		_set_camera_mode(not third,true)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("shoulder")):
		if third and camera_ready:
			camera_rig.swap_shoulder()
			_save_controls()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("inventory")):
		equipment_menu()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("journal")):
		journal_menu()
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(controls.action("map")):
		map_menu()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed and third and camera_ready and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		camera_rig.zoom(-.25 if e.button_index==MOUSE_BUTTON_WHEEL_UP else .25)
		_save_controls()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		if pad_used:pad_used=false;last_prompt=""
		_apply_mouse_look(e.screen_relative)

func _apply_mouse_look(motion:Vector2)->void:
	# Pixel displacement, not delta multiplied; screen_relative bypasses
	# content-scale changes, so FOV/resolution/UI scale don't change gain.
	yaw=wrapf(yaw-motion.x*controls.mouse_x*(-1.0 if controls.invert_x else 1.0),-PI,PI)
	pitch=clampf(pitch-motion.y*controls.mouse_y*(-1.0 if controls.invert_y else 1.0),-deg_to_rad(70.0),deg_to_rad(70.0))

func _process(dt:float)->void:
	if camera_ready and not loading and not opened and not cinematic.active and not motion_testing and not interior_walk_capture and not _camera_manual_capture and not _physics_demo:
		camera_rig.present(dt)
		_apply_camera_mask()

func _physics_process(dt: float) -> void:
	if loading: return
	if _physics_demo:
		_step_physics_demo(dt)
		return
	if motion_testing:
		step_motion_test(dt)
		return
	if interior_walk_capture:
		step_interior_walk_record(dt)
		return
	city.tick_lighting(dt,camera.global_position)
	if cinematic.active:
		session_seconds+=dt
		cinematic.tick(dt)
		if cinematic.active:
			city.tick_life(dt,hero.position,focus,camera.global_position,locomotion.actual_planar_speed if not opened else 0.,hero.get_rid())
			city.update_interiors(dt,hero,crouched)
	if opened and interactions.ready:interactions.carry.tick_dynamics(dt)
	if not opened:
		session_seconds+=dt
		if compass.visible and hud.visible:compass.set_bearing(yaw,_objective_bearing())
		var pads:=Input.get_connected_joypads()
		var axes:=Input.get_vector(controls.action("move_left"),controls.action("move_right"),controls.action("move_forward"),controls.action("move_backward"),controls.deadzone)
		if not pads.is_empty():
			var stick:=Vector2(Input.get_joy_axis(pads[0],JOY_AXIS_LEFT_X),Input.get_joy_axis(pads[0],JOY_AXIS_LEFT_Y))
			if stick.length()>controls.deadzone:
				if not pad_used:pad_used=true;last_prompt=""
			var look:=Vector2(Input.get_joy_axis(pads[0],JOY_AXIS_RIGHT_X),Input.get_joy_axis(pads[0],JOY_AXIS_RIGHT_Y))
			if look.length()>controls.deadzone:
				var mag:=clampf((look.length()-controls.deadzone)/(1.0-controls.deadzone),0.0,1.0)
				look=look.normalized()*mag
				yaw=wrapf(yaw-look.x*controls.gamepad_x*dt*(-1.0 if controls.invert_x else 1.0),-PI,PI)
				pitch=clampf(pitch-look.y*controls.gamepad_y*dt*(-1.0 if controls.invert_y else 1.0),-deg_to_rad(70.0),deg_to_rad(70.0))
		var walk_rate:=1.55 if Input.is_action_pressed(controls.action("walk")) else (2.05 if Input.is_action_pressed(controls.action("brisk")) else 0.)
		if _camera_demo:
			_camera_demo_clock+=dt
			axes=Vector2.ZERO
			var sprint:=false
			var low:=false
			var t:=_camera_demo_clock
			if t<1.6:
				yaw=wrapf(PI+t/1.6*TAU,-PI,PI)
			elif t<4.2:
				yaw=PI
				axes=Vector2(0,-1)
				walk_rate=1.55
			elif t<4.9:
				yaw=PI
				axes=Vector2(0,-1)
				walk_rate=1.55
				low=true
			elif t<5.8:
				if third:_set_camera_mode(false,true)
				yaw=lerp_angle(yaw,3.*PI/2.,1.-exp(-3.*dt))
				pitch=lerpf(pitch,-.09,1.-exp(-4.*dt))
			elif t<7.3:
				yaw=lerp_angle(yaw,3.*PI/2.,1.-exp(-2.*dt))
				pitch=lerpf(pitch,-.32,1.-exp(-2.*dt))
			elif t<8.5:
				if not third:
					_set_camera_mode(true,true)
					camera_rig.swap_shoulder()
					camera_rig.zoom(-.5)
				yaw=lerp_angle(yaw,PI,1.-exp(-2.2*dt))
				pitch=lerpf(pitch,-.06,1.-exp(-2.*dt))
			elif t<9.5:
				axes=Vector2(0,1)
				walk_rate=.85
			_move_player(axes,sprint,low,false,dt,walk_rate)
		else:
			if _interaction_demo:axes=_interaction_demo_axes()
			var locked:=(interactions.ready and interactions.motion_locked()) or campaign.combat.motion_locked()
			var carrying:=interactions.ready and interactions.is_holding()
			if duel.active:
				axes=duel.motion_axes(axes,dt)
				_move_player(axes,false,false,false,dt,duel.walk_speed())
			else:_move_player(Vector2.ZERO if locked else axes,Input.is_action_pressed(controls.action("sprint")) and not carrying and not locked,Input.is_action_pressed(controls.action("crouch")) and not carrying and not locked,Input.is_action_pressed(controls.action("slow")),dt,.85 if carrying else walk_rate)
			if carrying and interactions.phase=="carry" and interactions.phase_time>.5 and axes.length()>.1:hero_model.rotation.y=lerp_angle(hero_model.rotation.y,yaw,1.-exp(-8.*dt))
		if interactions.ready:interactions.tick(dt)
		city.tick_life(dt,hero.position,focus,camera.global_position,locomotion.actual_planar_speed if not opened else 0.,hero.get_rid())
		city.update_interiors(dt,hero,crouched)
		if camera_ready:
			camera_rig.update(dt,false)
			_apply_camera_mask()
		else:update_view()
		var id := target()
		set_prompt(id)
	# Director poses every non-focused resident once; conversation owns its actor.
	if is_instance_valid(focus) and focus.has_meta("role"):
		turn(focus,dt)
		city.animate_npc_pose(focus,0.0,cinematic.is_actor_speaking(focus) if cinematic.active else true,dt,camera.global_position,true)
	elif not city.life.ready:
		for actor in [city.ger,city.vendor,city.rup,city.watch]:
			if actor.visible:
				var attention:bool=turn(actor,dt)
				city.animate_npc_pose(actor,0.0,false,dt,camera.global_position,attention)
	if is_instance_valid(_npc_debug):
		_npc_debug_clock+=dt
		if _npc_debug_clock>.5:
			_npc_debug_clock=0.
			_npc_debug.text=city.life.debug_nearest(hero.position)
	campaign.tick(dt)
	duel.tick(dt)
	if cinematic.active:cinematic.tick_camera(dt)
	if _interaction_demo:_step_interaction_demo(dt)
	if dialogue_demo:_step_dialogue_demo(dt)
	if _npc_demo:
		_npc_demo_clock+=dt
		if _npc_demo_clock<5.:
			yaw=lerp_angle(yaw,-.12,1.-exp(-.7*dt))
		elif _npc_demo_clock<21.:
			if _npc_demo_stage==0:
				_npc_demo_stage=1
				city.light_director.set_weather(.92,false)
			yaw=lerp_angle(yaw,-.15 if _npc_demo_clock<15. else PI*.85,1.-exp(-.5*dt))
		else:
			if _npc_demo_stage==1:
				_npc_demo_stage=2
				city.light_director.set_time(18.5,true)
			yaw=lerp_angle(yaw,PI*1.12,1.-exp(-.6*dt))
		if _npc_demo_clock>25.:
			print("NPC_DEMO complete arrivals=",city.life.visit_events," decisions=",city.life.decision_samples," max_tick_usec=",city.life.max_tick_usec)
			_npc_demo=false
			get_tree().quit(0 if city.life.visit_events>2 else 4)
	if _camera_demo and _camera_demo_clock>10.2:
		print("CAMERA_DEMO end position=",hero.position," grounded=",hero.is_on_floor()," third=",third)
		_camera_demo=false
		get_tree().quit(0 if hero.position.z>3.5 and hero.is_on_floor() and third else 3)

# Shared, collision-authoritative movement path for gameplay and the
# deterministic scenario recorder. No direct position control in gait tests.
func _move_player(axes:Vector2,sprint:bool,wants_crouch:bool,slow:bool,dt:float,walk_rate:=0.0)->void:
	surface_physics.tick(city,hero.global_position,city.light_director.get_weather(),dt)
	locomotion.surface_traction=surface_physics.traction
	crouched=is_instance_valid(hero_controller) and wants_crouch
	crouch_amount=lerpf(crouch_amount,1.0 if crouched else 0.0,1.0-exp(-9.0*dt))
	hero.velocity=locomotion.step(axes,yaw,sprint,crouched,hero.velocity,hero.is_on_floor(),hero.get_floor_normal(),dt,slow,walk_rate,third and not motion_testing,hero_model.rotation.y)
	var pre_slide:=hero.velocity
	hero.move_and_slide()
	contact_monitor.update(dt,hero,pre_slide,city)
	var actual:=hero.get_real_velocity()
	if hero.position.y < -4:
		hero.position=city.first
		hero.velocity=Vector3.ZERO
		actual=Vector3.ZERO
		locomotion.reset(yaw)
		if is_instance_valid(hero_controller):hero_controller.reset_contacts()
		if camera_ready:camera_rig.reset()
	hero_model.position=hero.position
	var prev_heading:=hero_model.rotation.y
	if not interactions.ready or (interactions.phase not in ["align_pick","reach_pick","align_place","reach_place"] and not (interactions.phase=="carry" and interactions.phase_time<.5)):
		hero_model.rotation.y=locomotion.facing_yaw(prev_heading,yaw,third,dt,actual,third and (not motion_testing or (sprint and axes.y<-.1 and not crouched and not slow)))
	locomotion.observe(actual,hero_model.rotation.y,dt,hero.is_on_floor(),hero.get_floor_normal())
	if is_instance_valid(hero_controller) and not duel.active:
		if locomotion.actual_planar_speed<.12: hero_controller.update_view_turn(angle_difference(prev_heading,hero_model.rotation.y),dt)
		var measured:=Vector2(locomotion.strafe_speed,locomotion.forward_speed)
		if locomotion.actual_planar_speed>.01 and hero.is_on_floor():
			measured*=locomotion.actual_surface_speed/locomotion.actual_planar_speed
		hero_controller.update_motion(measured,dt,crouched,hero.is_on_floor(),locomotion.turn_rate)
		secondary_motion.tick(dt,actual,hero_model.rotation.y,hero.is_on_floor())
	elif not is_instance_valid(hero_controller):
		gait=fmod(gait+dt*(9.6 if sprint else 7.7),TAU*20)
		if third:
			city.animate_pose(hero_model,clampf(locomotion.actual_planar_speed/3.35,0,1),gait,false,dt)

func cast(from: Vector3,to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1,[hero.get_rid()]))

func hero_eye() -> Vector3:
	if is_instance_valid(hero_controller):
		var anchor: Vector3=hero_controller.get_eye_local()
		# Third-person camera follows calibrated rest eye height; the first
		# person view adds its small forward offset inside the player capsule.
		return hero.position+Vector3(0,anchor.y-.285*crouch_amount,0)
	return hero.position+Vector3.UP*1.6

func update_view() -> void:
	if camera_ready:
		camera_rig.update(0.0,true)
		_apply_camera_mask()
		return
	var eye:=hero_eye()
	if not third and is_instance_valid(hero_controller):
		var anchor:Vector3=hero_controller.get_eye_local()
		eye=hero.position+anchor.rotated(Vector3.UP,yaw)-Vector3.UP*.285*crouch_amount
	var look := Vector3(0,sin(pitch),-cos(pitch)).rotated(Vector3.UP,yaw)
	var at := eye
	if third:
		var wanted := eye-look*3.4+Vector3.UP*.43
		var hit := cast(eye,wanted)
		at=wanted if hit.is_empty() else (hit.position as Vector3).move_toward(eye,.22)
	camera.position=at
	camera.look_at(eye+look*9)

func close_to(at: Vector3, limit: float) -> bool:
	# Preserve the original interaction ray and gameplay reach exactly.
	var eye:=hero.position+Vector3.UP*1.6
	return eye.distance_squared_to(at) <= limit*limit and cast(eye,at).is_empty()

func turn(actor: Node3D, dt: float) -> bool:
	var radius:=2.8
	var want: float = actor.get_meta("rest")
	var head := actor.get_meta("head") as Node3D
	var attention := focus==actor or close_to(head.global_position,radius)
	if attention:
		var direction := hero.position-actor.position
		if direction.length_squared()>.004: want=atan2(-direction.x,-direction.z)
	actor.rotation.y=lerp_angle(actor.rotation.y,want,1-exp(-6.0*dt))
	head.rotation.y=lerp_angle(head.rotation.y,clampf(angle_difference(actor.rotation.y,want),-.56,.56),1-exp(-12.0*dt))
	return attention

func target() -> String:
	if interactions.ready:return interactions.choose_target()
	for entry in [[city.ger,"ger"],[city.rup,"rup"],[city.vendor,"vendor"],[city.watch,"watch"]]:
		var a := entry[0] as Node3D
		if not a.visible: continue
		var head := a.get_meta("head") as Node3D
		if close_to(head.global_position,2.4): return entry[1]
	if city.lead_letter.visible and close_to(city.lead_letter.position+Vector3.UP*.13,2.1): return "letter"
	if tale.route=="proof" and not tale.ledger and close_to(city.ledger.position+Vector3.UP*.18,2.12): return "ledger"
	for person in city.locals:
		var actor := person.actor as Node3D
		var head := actor.get_meta("head") as Node3D
		if close_to(head.global_position,2.15): return str(person.key)
	var eye:=hero_eye()
	var view:=Vector3(0,sin(pitch),-cos(pitch)).rotated(Vector3.UP,yaw)
	return city.indoor_target(eye,view,hero.get_rid())

func set_prompt(id: String) -> void:
	if duel.active:
		prompt.text="ЛКМ – атака · ПКМ – защита · Alt – направление · Esc – закончить"
		last_prompt="";return
	if campaign.combat.active:
		prompt.text="Состояние Маттиаса: %d / %d  ·  Выносливость: %d  ·  %s\nЛКМ — удар   ПКМ — защита   Esc — отступить"%[campaign.combat.health,campaign.combat.MAX_HEALTH,campaign.combat.stamina,campaign.combat.last_feedback]
		last_prompt="";return
	if interactions.ready:
		var action_label:=interactions.label(id)
		if not action_label.is_empty():
			var interact_key:="A" if pad_used else OS.get_keycode_string(controls.get_key("interact"))
			var inspect_key:="B" if pad_used else OS.get_keycode_string(controls.get_key("inspect"))
			var message:=action_label if interactions.status_time>0. or id=="interaction_busy" else "[ "+interact_key+" ]  "+action_label
			if id.begins_with("tankard_") and not interactions.carry.can_standing_pickup(id):message=action_label
			if id.begins_with("tankard_") or id=="held_tankard":message+="   [ "+inspect_key+" ] Рассмотреть"
			if id=="held_tankard" and interactions.status_time<=0.:
				message+="   [ "+("Back" if pad_used else OS.get_keycode_string(controls.get_key("drop_item")))+" ] Отпустить"
			if prompt.text!=message:prompt.text=message
			last_prompt=id
			return
	if id==last_prompt: return
	last_prompt=id
	var name_: String={"letter":"письмо с красной печатью","ger":"Герд, трактирщик","rup":"Рупрехт","vendor":"Марта, торговка","watch":"городская стража","ledger":"долговая книга","ink_ledger":"книга сборщика","baron":"Отто фон Вальдек","poet":"Иво, поэт","trainer":"Дитрих, наставник"}.get(id,"")
	if name_.is_empty():
		for person in city.locals:
			if person.key==id:
				name_=person.label
				break
	if name_.is_empty():name_=city.indoor_prompt(id)
	var verb:=""
	if id in ["ger","rup","vendor","watch","porter","cooper","baker","baron","poet","trainer"]:verb="Заговорить · "
	elif id in ["letter","ledger","ink_ledger"]:verb="Осмотреть · "
	prompt.text="" if name_.is_empty() else "[ "+("A" if pad_used else OS.get_keycode_string(controls.get_key("interact")))+" ]   "+verb+name_.substr(0,1).to_upper()+name_.substr(1)
	if id=="inn-chest" and interactions.ready and bool(city.interior_runtime.fixtures[id].open):prompt.text+="   [ "+("B" if pad_used else OS.get_keycode_string(controls.get_key("inspect")))+" ] Содержимое"

func interact() -> void:
	var interaction_id:=target()
	if interactions.ready:
		if interaction_id=="interaction_busy":return
		if interaction_id=="held_tankard":
			interactions.begin_placement();return
		if interaction_id.begins_with("tankard_"):
			interactions.begin_pickup(interaction_id);return
		if city.interactive_candles.has(interaction_id):
			var lit:bool=city.interactive_candles[interaction_id].lit
			if city.set_candle(interaction_id,not lit):
				interactions.set_status("Свеча погашена" if lit else "Свеча зажжена")
			return
	if interaction_id=="trainer":duel.show_offer();return
	if campaign.try_interact(interaction_id):return
	match interaction_id:
		"ger": gerd()
		"rup": ruprecht()
		"vendor": vendor()
		"watch": dialogue("Стража","ДЕЛО В ПРОТОКОЛЕ","«До суда книгу держим у себя. Тебе лучше спросить у хозяина, кто ещё видел эту печать».",[["Отойти",resume]],city.watch)
		"porter", "cooper", "baker": talk_local(interaction_id)
		"letter": inspect_letter()
		"ledger":
			if tale.take_ledger():
				city.ledger.hide()
				update_goal()
				dialogue("Старый склад","ЧУЖАЯ ПЕЧАТЬ","Под долгами четырёх лавок один знак: башня над волной. В самой нижней строке рукой Рупрехта записано: «Половину сдать сборщику». Запись связывает их, но не говорит, кто придумал поборы.",[["Забрать книгу",resume]])
	if not city.indoor_prompt(interaction_id).is_empty():
		var did:=city.indoor_interact(interaction_id,hero.global_position)
		last_prompt=""
		if did:
			if is_instance_valid(hero_controller):hero_controller.play_clip(&"Interact",true)
		else:prompt.text="Отойди немного, чтобы освободить створку"
	if interaction_id in ["letter","ledger"] and is_instance_valid(hero_controller):
		hero_controller.play_clip(&"Interact",true)

func talk_local(key: String) -> void:
	for person in city.locals:
		if person.key!=key: continue
		var line: String
		match key:
			"porter":
				line="«С утра носил мешки к стене. Из дальнего склада больше не зовут. Стало тише, но работы теперь меньше»." if tale.result=="proof" else "«Отмостка скользкая. До вечернего звона надо донести мешки до лавки, а хозяин платит за мешок, не за падение»."
			"cooper":
				line="«Засовы на лавках уже опускают. Свежее дерево от сырости раздастся, а страх сам по себе не проходит»." if tale.result=="deal" else "«Сырые клёпки стягивать рано. Я обручи примеряю, а бочку соберу после полудня»."
			_:
				line="«Караульный взял хлеб и оставил монету. Вот бы каждый так понимал порядок»." if tale.result=="proof" else "«Первый хлеб переворошила дождём. Беру с собой только сухой. У Марты спроси, она с рассвета здесь»."
		if city.life.ready and city.life.knows_player(key):
			var greetings:Dictionary={"porter":"Снова встретились. ","cooper":"А, знакомое лицо. ","baker":"Доброго дня ещё раз. "}
			line=str(greetings.get(key,""))+line
		dialogue(person.label,"РЫНОЧНЫЕ СЛУХИ",line,[["Отойти",resume]],person.actor)
		return

func gerd() -> void:
	if not tale.witness_choice.is_empty():
		var answer := "«Караул знает, кого искать. Теперь бы только успеть раньше сборщика»." if tale.witness_choice=="named" else "«Имени не записали. Если спросят, скажу, что нашёл письмо сам»."
		dialogue("Герд","ЧЕРНИЛА И КРОВЬ",answer,[["Отойти",resume]],city.ger)
	elif not tale.result.is_empty():
		dialogue("Герд","ПОСЛЕ РАСЧЁТА","«Долг оплачен. На сегодня. Но человек с печатью всё ещё ходит по городу».",[["Отойти",resume]],city.ger)
	elif tale.ledger:
		dialogue("Герд","КНИГУ УВИДЯТ","«Я могу спрятать её, и тогда с меня слезут. А с Марты, что напротив? Дай книгу. Пойду к караулу и назову своё имя».",[["Передать книгу Герду",func(): finish("proof")],["Не сейчас",resume]],city.ger)
	elif promise:
		dialogue("Герд","ЦЕНА ТИШИНЫ","«Слово Рупрехта стоит ровно столько, сколько ему нужно, чтобы уйти. Но сегодня никто не пострадал. Вот двенадцать».",[["Принять плату",func(): finish("deal")],["Вернуться позже",resume]],city.ger)
	elif tale.route.is_empty():
		dialogue("Герд","ПУСТОЙ СТОЛ","«Вон тот стол пуст не из-за дождя. Рупрехт обошёл весь ряд. С меня требует восемнадцать грошей за долг, которого не было. Его книга на старом складе. Принесёшь её, заплачу те же восемнадцать. Раз уж серебру пропадать, пусть хоть за дело».",[
			["Сначала посмотрю книгу",func(): accept("proof")],
			["А если он уйдёт без стражи?",quiet_offer],
			["Чья печать на расписке?",seal],
			["Мне надо подумать",resume]],city.ger)
	else:
		dialogue("Герд","ДОРОГА НА СКЛАД","«За рынком. Иди прямо на север, до каменной стены. Дверь с улицы. Не обещай за меня больше, чем можешь сделать сам».",[["Иду",resume]],city.ger)

func quiet_offer() -> void:
	dialogue("Герд","СЛОВО БЕЗ СТРАЖИ","«Пусть уйдёт, коли оставит в покое весь ряд, не только меня. За тихий уговор дам двенадцать: шесть придержу на случай, если он вернётся». ",[["Попробую договориться",func(): accept("deal")],["Вернуться к разговору",gerd]],city.ger)

func seal() -> void:
	dialogue("Герд","ВОСК И СЕРЕБРО","«Печать сборщика барона. Только я не видел, кто приложил её к бумаге. Не назову вора, пока не увижу книгу».",[["Найду книгу",func(): accept("proof")],["Вернуться к разговору",gerd]],city.ger)

func accept(route: String) -> void:
	tale.accept(route)
	resume()

func ruprecht() -> void:
	if tale.route=="deal" and not promise:
		dialogue("Рупрехт","КОМУ ПЛАТЯТ","«Думаешь, гроши остаются у меня? Половину забирает сборщик. Если уйду с пустыми руками, завтра за долгом пошлют другого».",[
			["Уходи сегодня. Сборщик услышит, что ряд отказался платить",func(): promise=true; resume()],
			["Уйти",resume]],city.rup)
	else:
		dialogue("Рупрехт","СТАРЫЙ СКЛАД","«Чего тебе? Я не веду расчётов с людьми, которых вижу впервые».",[["Отойти",resume]],city.rup)

func vendor() -> void:
	var line := "«Вчера до темноты работала. Сегодня посмотрю, кто первым уберёт прилавок. Одна закрываться не стану»."
	if tale.result=="proof": line="«Караульный записал имя Герда. Моё тоже запишет, если спросят. Пока он на площади, торговать не страшно»."
	if tale.result=="deal": line="«Рупрехт ушёл, да печать осталась. Сегодня закроюсь пораньше, а до завтра ещё надо дожить»."
	if not tale.witness_choice.is_empty():
		line="«Записали бы хоть без ошибок. Пусть знают: я видела, кто оставил письмо»." if tale.witness_choice=="named" else "«Письмо у Герда, имя при мне. До завтра этого хватит»."
		dialogue("Марта","СВИДЕТЕЛЬНИЦА",line,[["Отойти",resume]],city.vendor)
	elif tale.letter_read:
		dialogue("Марта","ИМЯ В ПРОТОКОЛЕ","«До рассвета письмо подбросил писарь барона. Я видела его лицо. Запишешь моё имя — караул сможет позвать меня на допрос. Не запишешь — завтра сборщик, может, пройдёт мимо моей двери. Решай, но письмо отдай Герду».",[
			["Приложить к письму показания Марты",func(): close_lead("named")],
			["Передать письмо, не называя Марту",func(): close_lead("protected")],
			["Решу позже",resume]],city.vendor)
	elif tale.lead_started:
		dialogue("Марта","ЗА ПРИЛАВКОМ","«Низкий ящик за правой лавкой. И не рви печать, пока не запомнишь знак».",[["Проверю",resume]],city.vendor)
	elif not tale.result.is_empty():
		dialogue("Марта","ПОСЛЕ ПОБОРОВ",line+" «Погоди. Утром заметила письмо на ящике за моей лавкой. Печать та же, что на расписках. Отсюда я его не трону».",[["Проверить ящик",start_lead],["Позже",resume]],city.vendor)
	else:
		dialogue("Марта","РЫНОЧНЫЙ РЯД",line,[["Отойти",resume]],city.vendor)

func start_lead() -> void:
	if tale.start_lead():
		city.lead_letter.show()
	resume()

func inspect_letter() -> void:
	if not tale.read_letter(): return
	city.lead_letter.hide()
	update_goal()
	dialogue("Рыночный ряд","ПИСЬМО С ПЕЧАТЬЮ","Под башней над волной всего две строки: «До вечернего звона собрать недостачу с ряда. Потом отправить поэта Иво к северным воротам». При чём тут придворный поэт?",[["Показать письмо Марте",resume]])

func close_lead(choice: String) -> void:
	if not tale.choose_witness(choice): return
	update_goal()
	var ending := "Марта отдаёт письмо Герду и диктует своё имя. Теперь у караула есть свидетель, а у сборщика будет имя того, кто заговорил." if choice=="named" else "Герд берёт письмо без подписи. Караулу придётся искать писаря без свидетеля, зато имя Марты в протокол не попадёт."
	dialogue("Летопись","ЧЕРНИЛА И КРОВЬ",ending+" В обоих случаях письмо ведёт к поэту Иво.",[["Вернуться на площадь",resume]],null,false)

func finish(result: String) -> void:
	if result=="deal" and not promise: return
	if not tale.settle(result): return
	city.rup.position=Vector3(26,0,-12)
	city.rup.hide()
	city.shutter.visible=result=="deal"
	city.watch.visible=result=="proof"
	if city.watch.visible:
		(city.watch.get_child(city.watch.get_child_count()-1) as StaticBody3D).collision_layer=2
	if city.life.ready:city.life.settled_contract(result)
	resume()

func smoke() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var initial := hero.position
	hero.position=Vector3(1.0,0.07,5.55)
	hero_model.position=hero.position
	_aim_at((city.ger.get_meta("head") as Node3D).global_position)
	var sees_gerd := target()=="ger"
	hero.position=Vector3(2.75,0.07,1.9)
	var wall_blocks := not close_to((city.ger.get_meta("head") as Node3D).global_position,4.0)
	hero.position=initial
	var deal := "--smoke-deal" in OS.get_cmdline_user_args()
	var route := "deal" if deal else "proof"
	var witness := "protected" if deal else "named"
	accept(route)
	if deal: promise=true
	else: tale.take_ledger()
	finish(route)
	var consequence := city.watch.visible != deal and city.shutter.visible == deal and not city.rup.visible
	var hidden_until_tip := not city.lead_letter.visible
	vendor()
	_qa_complete_speech()
	_qa_select_answer(0)
	hero.position=Vector3(4.35,0.07,-5.15)
	hero_model.position=hero.position
	_aim_at(city.lead_letter.global_position+Vector3.UP*.13)
	var sees_letter := city.lead_letter.visible and target()=="letter"
	interact()
	var read := tale.letter_read and not city.lead_letter.visible
	resume()
	vendor()
	_qa_complete_speech()
	_qa_select_answer(1 if deal else 0)
	var ending := tale.witness_choice==witness and goal.text.begins_with("Пролог завершён")
	city.apply_quality(0)
	var fast:bool = city.lighting.directional_shadow_mode==DirectionalLight3D.SHADOW_ORTHOGONAL and (not city.puddles.visible if is_instance_valid(city.puddles) else not city.quarter_ground.water_visible())
	city.apply_quality(3)
	var detail:bool = city.lighting.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS and (city.puddles.visible and city.puddles.multimesh.instance_count==9 if is_instance_valid(city.puddles) else city.quarter_ground.water_visible() and city.quarter_ground.pool_count()==5)
	city.apply_quality(quality)
	var daylight := city.light_director
	daylight.advance_clock=false
	daylight.set_time(13.0,true)
	daylight.set_weather(0.0,true)
	city.tick_lighting(.25,Vector3(0,1.6,-4))
	var sun_day: float = city.lighting.light_energy
	daylight.set_time(0.0,true)
	city.tick_lighting(.25,Vector3(0,1.6,-4))
	var sun_night: float = city.lighting.light_energy
	daylight.set_time(13.0,true)
	city.tick_lighting(.25,Vector3(0,1.6,7.5))
	var window_open := cast(Vector3(4.15,1.63,4.35),Vector3(5.05,1.63,4.35)).is_empty()
	var solid_wall := not cast(Vector3(4.15,2.7,4.35),Vector3(5.05,2.7,4.35)).is_empty()
	var light_ok: bool = sun_day>sun_night and city.tavern_window_openings==4 and city.tavern_bench_supports==8 and window_open and solid_wall and city.lighting_zone_at(Vector3(0,1.6,7.5))==&"tavern" and city.lighting_zone_at(Vector3(0,1.6,-16.5))==&"warehouse"
	print("Lighting smoke: ",light_ok," day=",sun_day," night=",sun_night," window=",window_open," wall=",solid_wall," windows=",city.tavern_window_openings," bench_supports=",city.tavern_bench_supports)
	var pedestrian := city.locals[0].actor as Node3D
	var origin := pedestrian.position
	for i in range(42): city.tick_life(.03,Vector3(15,0,15),null)
	var life: bool = city.locals.size()==3 and pedestrian.position.distance_to(origin)>.32 and city.ger.get_meta("role")=="innkeeper" and city.vendor.get_meta("role")=="vendor"
	talk_local("porter")
	var local_talk:bool = focus==pedestrian and cinematic.active and cinematic.beats.size()>0 and str(cinematic.beats).contains("мешки") and not cinematic.has_camera
	resume()
	var props_ok := true
	for key in ["MarketWell","WarehouseBrazier","BakeryTray","VendorTray"]:
		var prop := city.get_node_or_null(key)
		props_ok = props_ok and is_instance_valid(prop) and prop.find_children("*","MeshInstance3D",true,false).size()==1
	var tavern_tables := 0
	var tavern_tankards := 0
	for prop in city.get_children():
		var asset := str(prop.get_meta("asset_key",""))
		if asset.begins_with("Oak"):
			var meshes := prop.find_children("*","MeshInstance3D",true,false)
			var wood_bound := false
			if meshes.size()==1:
				var mi := meshes[0] as MeshInstance3D
				for surface in range(mi.mesh.get_surface_count()):
					if mi.get_surface_override_material(surface)==city.tavern_oak:
						wood_bound = true
			props_ok = props_ok and wood_bound
		match asset:
			"OakTrestleTable":
				tavern_tables += 1
				props_ok = props_ok and prop.find_children("*","MeshInstance3D",true,false).size()==1
			"OakTankard":
				tavern_tankards += 1
				props_ok = props_ok and prop.find_children("*","MeshInstance3D",true,false).size()==1
	var facade_ok:bool=city.residence_set.valid() if city.residences_enabled else (city.facade_windows==8 and city.facade_materials.size()==5)
	props_ok = props_ok and city.facade_houses==6 and facade_ok and city.architecture_art.size()==3 and tavern_tables==2 and tavern_tankards==6 and is_instance_valid(city.tavern_oak) and city.tavern_oak.albedo_texture.get_width()==512 and city.tavern_oak.normal_texture.get_width()==512
	var architecture_ok: bool = city.architecture_art.size()==3
	for art in city.architecture_art:
		var streamed:=art.has_method("economy_stats")
		var tris: int = art.triangle_count(streamed)
		# Economy checks the actual visible fallback; high may correctly be nonresident.
		architecture_ok = architecture_ok and (art.low_ready and tris>0 and art.low_meshes.size()>0 and ResourceLoader.exists(art.high_path,"PackedScene") if streamed else tris>3000 and art.meshes.size()>0)
		print("Architecture mesh: ",art.name," tris=",tris," streamed=",streamed)
		city.apply_quality(0)
		for mesh in (art.low_meshes if streamed else art.meshes):
			architecture_ok = architecture_ok and is_equal_approx(mesh.lod_bias,.42)
		city.apply_quality(quality)
	var clear_entry := cast(Vector3(0,1.65,1.4),Vector3(0,1.65,3.5)).is_empty()
	architecture_ok = architecture_ok and clear_entry
	print("Architecture smoke: ",architecture_ok," clear entry=",clear_entry)
	props_ok = props_ok and architecture_ok
	print("Tavern assets: ",tavern_tables," tables, ",tavern_tankards," tankards; facades: ",city.facade_houses," houses, ",city.facade_windows," legacy windows, ",city.residence_set.arts.size()," authored residences")
	var rig_ok := true
	var residents:Array=[city.ger,city.rup,city.vendor,city.watch]
	for person in city.locals:
		residents.append(person.actor)
	var identities:Dictionary={}
	for citizen in residents:
		if not citizen.has_meta("innkeeper_controller"):
			rig_ok=false
			print("NPC missing authored model: ",citizen.get_meta("role"))
			continue
		var inn := citizen.get_meta("innkeeper_controller") as Node3D
		var human := inn.get_character_skeleton() as Skeleton3D
		var tree := inn.get_node("AnimationTree") as AnimationTree
		var clips:Array=inn.get_bound_clips()
		rig_ok = rig_ok and is_instance_valid(human) and human.get_bone_count()==57 and clips.has(&"Idle_Breathing") and clips.has(&"Walk") and clips.has(&"Talk")
		if human==null:continue
		var arm_idx:=human.find_bone(&"RightUpperArm")
		var prev:=human.get_bone_pose_rotation(arm_idx)
		inn.play_clip(&"Talk",true)
		tree.advance(0.0)
		tree.advance(.5)
		rig_ok = rig_ok and not human.get_bone_pose_rotation(arm_idx).is_equal_approx(prev)
		inn.play_clip(&"Idle_Breathing",true)
		var key:=String(citizen.get_meta("citizen_identity","innkeeper"))
		identities[key]=true
		print("NPC runtime rig ",key," bones=",human.get_bone_count()," clips=",clips.size()," LOD=",inn.get_current_lod())
	rig_ok = rig_ok and residents.size()==7 and identities.size()==7
	print("Rig smoke: ",rig_ok," (7 unique 57-bone NPCs)")
	var hero_ok:=true
	if ResourceLoader.exists("res://assets/characters/hero/Hero.glb","PackedScene"):
		hero_ok=is_instance_valid(hero_controller)
		if hero_ok:
			var hero_rig:=hero_controller.get_character_skeleton() as Skeleton3D
			var hero_tree:=hero_controller.get_node("AnimationTree") as AnimationTree
			hero_ok=hero_rig!=null and hero_rig.get_bone_count()==57 and hero_controller.get_bound_clips().size()==27 and hero_controller.get_head_part_count()>0
			hero_ok=hero_ok and hero_model.find_children("*","CollisionObject3D",true,false).is_empty() and hero.get_child_count()==1
			hero_model.position=hero.position
			_set_camera_mode(false)
			hero_ok=hero_ok and hero_controller.is_first_person() and hero_model.visible
			_set_camera_mode(true)
			hero_ok=hero_ok and not hero_controller.is_first_person() and hero_model.visible
			hero_controller.clear_action()
			hero_controller.update_locomotion(3.35,.8)
			hero_tree.advance(.25)
			hero_ok=hero_ok and hero_controller.get_current_state()==&"Locomotion" and absf(hero_controller.get_speed_blend()-3.35)<.04
		print("Hero integration smoke: ",hero_ok," (actual imported rig, cameras, collision authority, directional locomotion)")
	else:
		print("Hero integration smoke skipped: no authored asset installed")
	var ok := hero_ok and light_ok and rig_ok and props_ok and sees_gerd and wall_blocks and consequence and hidden_until_tip and sees_letter and read and ending and fast and detail and life and local_talk and is_instance_valid(camera)
	print("Scene smoke: dialogue=",sees_gerd,", wall=",wall_blocks,", consequence=",consequence,", locked=",hidden_until_tip,", letter=",sees_letter and read,", witness=",ending,", life=",life and local_talk,", imported_props=",props_ok)
	get_tree().quit(0 if ok else 1)


# QA mode uses the actual playable world, separate from normal input.
func capture_environment() -> void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	var director=city.light_director
	director.advance_clock=false
	director.set_time(13.0,true)
	director.set_weather(.30,true)
	var before:bool=city.qa_legacy_environment
	var prefix:="before-" if before else "after-"
	var shots:=[
		["street",Vector3(-.5,1.68,1.3),Vector3(-1.6,1.10,-8.8),2,null],
		["market",Vector3(1.35,1.68,-3.9),Vector3(-4.5,1.05,-5.0),2,null],
		["ground",Vector3(.1,1.68,-5.9),Vector3(-.7,.02,-7.7),2,null],
		["inn-yard",Vector3(.0,1.68,-2.8),Vector3(-4.7,1.55,1.15),2,null],
		["dirt-edge",Vector3(-2.2,1.68,-8.1),Vector3(-5.4,.15,-9.6),2,null],
		["street-low",Vector3(-.5,1.68,1.3),Vector3(-1.6,1.10,-8.8),0,null],
		["first-person",Vector3(.0,0,-6.8),Vector3.ZERO,2,false],
		["third-person",Vector3(.0,0,-6.8),Vector3.ZERO,2,true]]
	for shot in shots:
		city.apply_quality(int(shot[3]))
		if shot[4]!=null:
			third=bool(shot[4])
			hero.position=shot[1]
			if not before:hero.position.y=city.surface_height(hero.position.x,hero.position.z)+.025
			yaw=0.
			pitch=-.12
			hero_model.position=hero.position
			hero_model.visible=third or is_instance_valid(hero_controller)
			if is_instance_valid(hero_controller):hero_controller.set_first_person(not third)
			camera.fov=72.
			update_view()
		else:
			hero_model.hide()
			camera.position=shot[1]
			camera.fov=70.
			camera.look_at(shot[2])
		for i in range(2):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var samples:Array[float]=[]
		for i in range(2):
			var t:=Time.get_ticks_usec()
			city.tick_lighting(1./60.,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			samples.append(float(Time.get_ticks_usec()-t)/1000.)
		samples.sort()
		var img:=get_viewport().get_texture().get_image()
		var path:="res://environment-"+prefix+str(shot[0])+".png"
		if img==null or img.is_empty() or img.save_png(path)!=OK:
			get_tree().quit(3)
			return
		print("ENV_CAPTURE_OK: ",path," median_ms=",snappedf(samples[1],.01)," draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," engine_video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	get_tree().quit(0)


# Dedicated real-viewport art proof for the three architectural reference
# interiors. Existing merchant/craftsman shells were NOT playable before.
func capture_interiors()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	set_physics_process(false)
	set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	hero_model.hide()
	var director=city.light_director
	director.advance_clock=false
	director.set_weather(0.,true)
	var legacy:bool=city.qa_legacy_interiors
	var prefix:="before-" if legacy else "after-"
	var shots:Array=[
		["inn-day",Vector3(.1,1.68,9.3),Vector3(2.7,1.32,5.6),13.,2],
		["inn-night",Vector3(.1,1.68,9.3),Vector3(2.7,1.32,5.6),0.,2],
		["inn-floor",Vector3(-.25,1.68,8.5),Vector3(-2.2,.2,7.1),13.,2],
		["inn-hearth",Vector3(3.75,1.63,4.7),Vector3(1.95,.75,4.30),0.,2]]
	if legacy:
		shots.append(["cottage-entry",Vector3(-3.7,1.68,1.8),Vector3(-6.05,1.2,1.73),13.,2])
		shots.append(["merchant-entry",Vector3(3.45,1.68,-7.38),Vector3(6.23,1.2,-7.38),13.,2])
	else:
		var c:=city.cottage_room
		var m:=city.merchant_room
		c.door_pivot.rotation.y=PI*.5
		m.set_door_open(true,false)
		shots.append_array([
			["cottage-entry",Vector3(-3.7,1.68,1.8),Vector3(-6.05,1.2,1.73),13.,2],
			["merchant-entry",Vector3(3.45,1.68,-7.38),Vector3(6.23,1.2,-7.38),13.,2],
			["cottage-day",c.to_global(Vector3(-.9,1.98,1.60)),c.to_global(Vector3(.5,1.5,-1.4)),13.,2],
			["cottage-night",c.to_global(Vector3(-.9,1.98,1.60)),c.to_global(Vector3(.5,1.5,-1.4)),0.,2],
			["merchant-day",m.to_global(Vector3(-1.60,1.87,1.65)),m.to_global(Vector3(.45,1.50,-1.35)),13.,2],
			["merchant-night",m.to_global(Vector3(-1.60,1.87,1.65)),m.to_global(Vector3(.45,1.50,-1.35)),0.,2],
			["merchant-low",m.to_global(Vector3(-1.60,1.87,1.65)),m.to_global(Vector3(.45,1.50,-1.35)),13.,0]])
	for shot in shots:
		city.apply_quality(int(shot[4]))
		director.set_time(float(shot[3]),true)
		camera.position=shot[1]
		camera.fov=75.
		camera.look_at(shot[2])
		for i in range(2):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var times:Array[float]=[]
		for i in range(2):
			var t:=Time.get_ticks_usec()
			city.tick_lighting(1./60.,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			times.append((Time.get_ticks_usec()-t)/1000.)
		times.sort()
		var img:=get_viewport().get_texture().get_image()
		var path:="res://interior-"+prefix+str(shot[0])+".png"
		if img==null or img.is_empty() or img.save_png(path)!=OK:
			get_tree().quit(3)
			return
		print("INTERIOR_CAPTURE_OK: ",path," frame_ms=",snappedf(times[1],.01)," draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," engine_video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	get_tree().quit(0)


func begin_interior_walk_record()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	ui.hide()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(.1,true)
	hero.position=Vector3(0,.1,1.30)
	hero.velocity=Vector3.ZERO
	yaw=PI
	pitch=-.04
	third=false
	if is_instance_valid(hero_controller):hero_controller.set_first_person(true)
	hero_model.visible=is_instance_valid(hero_controller)
	update_view()
	interior_walk_clock=0.
	interior_walk_capture=true

func step_interior_walk_record(dt:float)->void:
	interior_walk_clock+=dt
	var t:=interior_walk_clock
	var axes:=Vector2.ZERO
	if t<3.0:
		axes=Vector2(0,-1)
	elif t<5.4:
		yaw=lerp_angle(yaw,3.0*PI/2.,1.-exp(-1.6*dt))
		pitch=lerpf(pitch,-.13,1.-exp(-2.*dt))
	else:
		yaw=lerp_angle(yaw,2.95,1.-exp(-1.2*dt))
	_move_player(axes,false,false,false,dt,1.55)
	city.tick_lighting(dt,camera.global_position)
	city.update_interiors(dt,hero,crouched)
	city.tick_life(dt,hero.position,focus,camera.global_position,locomotion.actual_planar_speed if not opened else 0.,hero.get_rid())
	update_view()
	for a in [city.ger,city.vendor,city.rup,city.watch]:
		if a.visible:
			var attention:bool=turn(a,dt)
			city.animate_npc_pose(a,0.,false,dt,camera.global_position,attention)
	if t>7.5:
		print("INTERIOR_WALK_CAPTURE ",hero.position," grounded=",hero.is_on_floor())
		interior_walk_capture=false
		get_tree().quit(0 if hero.position.z>4.5 and hero.is_on_floor() else 3)

# Real screenshots of the game's own controls/scene, not painted UI mockups.
func _ui_snapshot(name_:String)->void:
	await get_tree().process_frame
	await get_tree().create_timer(.30).timeout
	await RenderingServer.frame_post_draw
	var image:=get_viewport().get_texture().get_image()
	var dir:="res://ui-proof"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if image.save_png(dir+"/ui-"+name_+".png")!=OK:push_error("UI screenshot save failed: "+name_)

func capture_ui()->void:
	resume()
	prefs.reduced_motion=true
	city.light_director.advance_clock=false
	city.light_director.set_time(13.,true)
	city.light_director.set_weather(0.,true)
	city.apply_quality(1)
	hero.position=Vector3(0,.07,-3.3)
	hero_model.position=hero.position
	yaw=0.
	pitch=-.04
	_set_camera_mode(false)
	await _ui_snapshot("hud")
	hero.position=Vector3(1.,.07,5.55)
	hero_model.position=hero.position
	yaw=atan2(hero.position.x-city.ger.position.x,hero.position.z-city.ger.position.z)
	pitch=0.
	update_view()
	gerd()
	for i in range(24):await get_tree().physics_frame
	await _ui_snapshot("dialogue")
	resume()
	pause_game()
	await _ui_snapshot("pause")
	settings_menu()
	await _ui_snapshot("settings")
	interface_menu()
	await _ui_snapshot("accessibility")
	equipment_menu()
	await _ui_snapshot("inventory")
	inventory_panel.close()
	map_menu()
	await _ui_snapshot("map")
	explorer_panel.open_journal()
	await _ui_snapshot("journal")
	explorer_panel.close()
	print("UI_VIEWPORT_CAPTURE: complete")
	get_tree().quit(0)

func smoke_ui()->void:
	await get_tree().process_frame
	var checks:Array[bool]=[]
	resume()
	checks.append(prefs.show_hud==hud.visible)
	checks.append(not pane.visible)
	# Exercise actual persistent settings and UI bounds for all supported sizes.
	var previous_scale:=prefs.scale
	var previous_key:int=controls.get_key("interact")
	var original_size:=get_window().size
	for resolution in [Vector2i(1280,720),Vector2i(1366,768),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160),Vector2i(1920,1200),Vector2i(2100,900)]:
		get_window().size=resolution
		await get_tree().process_frame
		pause_game()
		await get_tree().process_frame
		checks.append(pane.position.x>=0 and pane.position.y>=0 and pane.position.x+pane.size.x<=ui_root.size.x+1. and pane.position.y+pane.size.y<=ui_root.size.y+1.)
		resume()
	get_window().size=original_size
	controls.set_key("interact",KEY_G)
	_save_controls()
	prefs.scale=1.15
	prefs.save_values()
	var verify:=UIPrefs.new()
	verify.load_values()
	var verify_controls:=PlayerSettings.new()
	verify_controls.load_values(_control_settings_path())
	checks.append(verify_controls.get_key("interact")==KEY_G and is_equal_approx(verify.scale,1.15))
	set_prompt("ger")
	checks.append(prompt.text.begins_with("[ G ]"))
	controls.set_key("interact",previous_key)
	_save_controls()
	prefs.scale=previous_scale
	prefs.save_values()
	apply_ui_prefs()
	last_prompt=""
	gerd()
	checks.append(opened and cinematic.active and not pane.visible and not hud.visible and cinematic.options.size()==4)
	checks.append(cinematic.heading=="ПУСТОЙ СТОЛ" and cinematic.who=="Герд")
	_qa_complete_speech()
	_qa_select_answer(0)
	checks.append(tale.route=="proof" and not opened)
	pause_game()
	checks.append(menu_scrim.visible and opts.get_child_count()==9)
	settings_menu()
	checks.append(title.text=="НАСТРОЙКИ")
	interface_menu()
	checks.append(opts.get_child_count()==9)
	equipment_menu()
	checks.append(is_instance_valid(inventory_panel) and inventory_panel.visible and opened and not pane.visible)
	inventory_panel.close()
	checks.append(not opened)
	map_menu()
	checks.append(explorer_panel.visible and opened)
	explorer_panel.open_journal()
	checks.append(explorer_panel.visible)
	explorer_panel.close()
	checks.append(not opened)
	# Exercise the real save/load state and existing story visuals.
	tale.take_ledger()
	finish("proof")
	start_lead()
	tale.read_letter()
	tale.choose_witness("named")
	hero.position=Vector3(1.,.07,5.55)
	save_journey()
	checks.append(ProgressSave.exists())
	save_journey()
	checks.append(ProgressSave.exists())
	tale.route=""
	tale.result=""
	tale.witness_choice=""
	hero.position=Vector3.ZERO
	checks.append(load_journey())
	checks.append(tale.route=="proof" and tale.result=="proof" and tale.witness_choice=="named")
	checks.append(city.watch.visible and not city.rup.visible and not city.lead_letter.visible)
	checks.append(hero.position.distance_to(Vector3(1.,.07,5.55))<.2)
	print("UI_SMOKE: ",checks.count(true),"/",checks.size())
	get_tree().quit(0 if not checks.has(false) else 1)

# QA uses the same input paths/state machine as play, without an alternate
# instant-story-callback path. Advance one visible speech beat at a time.
func _dialogue_key(key:int)->void:
	var e:=InputEventKey.new()
	e.physical_keycode=key
	e.pressed=true
	cinematic.handle_input(e)

func _qa_complete_speech()->void:
	var guard:=0
	while cinematic.active and cinematic.phase=="npc" and guard<48:
		cinematic.tick(.23)
		if cinematic.phase=="npc":_dialogue_key(prefs.dialogue_advance_key)
		guard+=1

func _qa_select_answer(index:int)->void:
	if cinematic.active and cinematic.phase=="choices":
		cinematic.tick(.23)
		_dialogue_key(KEY_1+index)
		if cinematic.phase=="hero":
			cinematic.tick(.23)
			if cinematic.phase=="hero":_dialogue_key(prefs.dialogue_advance_key)

func smoke_dialogue()->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var checks:Array[bool]=[]
	resume()
	hero.position=Vector3(1.,.07,5.55)
	hero_model.position=hero.position
	yaw=-PI*.5
	pitch=0.
	_set_camera_mode(false)
	await get_tree().physics_frame
	interact()
	checks.append(cinematic.active and cinematic.phase=="npc" and cinematic.who=="Герд")
	checks.append(opened and not hud.visible and not pane.visible)
	checks.append(cinematic.has_camera and not hero_controller.is_first_person())
	var first_text:=str(cinematic.current_beat.get("text",""))
	checks.append(not first_text.is_empty() and first_text.length()<=85 and tale.route.is_empty())
	var count:=dialogue_history.size()
	_dialogue_key(KEY_2) # numeric key during speech must not select a response
	checks.append(cinematic.phase=="npc" and dialogue_history.size()==count)
	cinematic.auto_mode=false
	cinematic.tick(12.)
	checks.append(cinematic.phase=="npc" and cinematic.current_beat.text==first_text)
	_qa_complete_speech()
	checks.append(cinematic.phase=="choices" and cinematic.options.size()==4 and tale.route.is_empty())
	cinematic.tick(.25)
	_dialogue_key(KEY_S)
	checks.append(cinematic.option_index==1)
	_dialogue_key(KEY_ENTER)
	checks.append(cinematic.phase=="hero" and cinematic.hero_speaking and str(cinematic.current_beat.text).contains("без стражи") and tale.route.is_empty())
	checks.append(dialogue_history.size()==count)
	cinematic.tick(.25)
	_dialogue_key(prefs.dialogue_advance_key)
	checks.append(cinematic.phase=="npc" and cinematic.heading=="СЛОВО БЕЗ СТРАЖИ" and dialogue_history.size()==count+1)
	_qa_complete_speech()
	_qa_select_answer(0)
	checks.append(not cinematic.active and not opened and tale.route=="deal" and hero_controller.is_first_person())
	checks.append(dialogue_history.size()==count+2 and hud.visible)
	# Third-person view and escape before callback: no uncommitted event/history.
	_set_camera_mode(true)
	gerd()
	_qa_complete_speech()
	cinematic.tick(.25)
	_dialogue_key(KEY_1)
	checks.append(cinematic.phase=="hero")
	var before_abort:=dialogue_history.size()
	_dialogue_key(KEY_ESCAPE)
	checks.append(not cinematic.active and third and not hero_controller.is_first_person() and dialogue_history.size()==before_abort)
	# Actual market resident conversation: no camera override.
	hero.position=Vector3(-3.8,.07,-10.7)
	hero_model.position=hero.position
	await get_tree().physics_frame
	var original:=camera.global_transform
	talk_local("porter")
	checks.append(cinematic.active and not cinematic.has_camera and camera.global_transform.is_equal_approx(original))
	resume()
	checks.append(not opened and not cinematic.active)
	# Validate authored beats for initial contract, all text in short chunks.
	var catalog=load("res://dialogue/dialogue_catalog.gd")
	var all_beats:Array=catalog.npc_beats("Герд","ПУСТОЙ СТОЛ","")
	var short:=all_beats.size()==5
	for b in all_beats:short=short and b.text.length()<=85
	checks.append(short)
	print("DIALOGUE_SMOKE ",checks.count(true),"/",checks.size()," flags=",checks)
	get_tree().quit(0 if not checks.has(false) else 1)

func _begin_dialogue_demo()->void:
	if DisplayServer.get_name()=="headless" and not "--smoke-dialogue-demo" in OS.get_cmdline_user_args():
		get_tree().quit(2)
		return
	resume()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(.1,true)
	prefs.dialogue_auto=true
	prefs.reduced_motion=false
	hero.position=Vector3(1.0,.07,5.55)
	hero_model.position=hero.position
	yaw=-PI*.5
	pitch=-.015
	_set_camera_mode(false)
	dialogue_demo=true
	dialogue_demo_clock=0.0
	dialogue_demo_stage=0
	dialogue_demo_wait=0.0
	print("DIALOGUE_DEMO begin: actual playable tavern")

func _step_dialogue_demo(dt:float)->void:
	dialogue_demo_clock+=dt
	if dialogue_demo_stage==0 and dialogue_demo_clock>.9:
		interact()
		if not cinematic.active:
			print("DIALOGUE_DEMO unable to interact, target=",target())
			dialogue_demo=false
			get_tree().quit(4)
			return
		dialogue_demo_stage=1
		dialogue_demo_wait=0.
	elif dialogue_demo_stage==1 and cinematic.active and cinematic.phase=="choices":
		dialogue_demo_wait+=dt
		if dialogue_demo_wait>=1.15:
			_dialogue_key(KEY_2)
			dialogue_demo_stage=2
			dialogue_demo_wait=0.
	elif dialogue_demo_stage==2 and cinematic.active and cinematic.phase=="choices" and cinematic.heading=="СЛОВО БЕЗ СТРАЖИ":
		dialogue_demo_wait+=dt
		if dialogue_demo_wait>=1.15:
			_dialogue_key(KEY_1)
			dialogue_demo_stage=3
			dialogue_demo_wait=0.
	elif dialogue_demo_stage==3 and not cinematic.active:
		dialogue_demo_wait+=dt
		if dialogue_demo_wait>=2.0:
			print("DIALOGUE_DEMO complete route=",tale.route," choices=",dialogue_history.size()," seconds=",dialogue_demo_clock," grounded=",hero.is_on_floor())
			dialogue_demo=false
			get_tree().quit(0 if tale.route=="deal" and dialogue_history.size()==2 else 3)
	if dialogue_demo_clock>55.:
		print("DIALOGUE_DEMO timeout stage=",dialogue_demo_stage," phase=",cinematic.phase)
		dialogue_demo=false
		get_tree().quit(5)

func capture_cinematic_dialogue()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	resume()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(.1,true)
	prefs.dialogue_auto=false
	prefs.reduced_motion=false
	hero.position=Vector3(1.,.07,5.55)
	hero_model.position=hero.position
	yaw=-PI*.5
	pitch=-.015
	_set_camera_mode(false)
	await get_tree().physics_frame
	interact()
	if not cinematic.active or not cinematic.has_camera:
		print("DIALOGUE_CAPTURE unable to enter safe camera")
		get_tree().quit(3)
		return
	for i in range(32):await get_tree().physics_frame
	await _ui_snapshot("cinematic-npc")
	_qa_complete_speech()
	for i in range(12):await get_tree().physics_frame
	await _ui_snapshot("cinematic-choices")
	cinematic.tick(.23)
	_dialogue_key(KEY_2)
	for i in range(30):await get_tree().physics_frame
	await _ui_snapshot("cinematic-hero")
	cinematic.tick(.23)
	_dialogue_key(prefs.dialogue_advance_key)
	for i in range(32):await get_tree().physics_frame
	await _ui_snapshot("cinematic-reaction")
	print("DIALOGUE_CAPTURE complete phase=",cinematic.phase," heading=",cinematic.heading)
	resume()
	get_tree().quit(0)

func _begin_camera_demo()->void:
	resume()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.0,true)
	city.light_director.set_weather(.1,true)
	hero.position=Vector3(0,.1,1.30)
	hero_model.position=hero.position
	hero_model.rotation.y=PI
	hero.velocity=Vector3.ZERO
	locomotion.reset(PI)
	hero_controller.reset_contacts()
	yaw=PI
	pitch=-.04
	_set_camera_mode(true)
	_camera_demo_clock=0.
	_camera_demo=true
	print("CAMERA_DEMO begin: actual playable street and tavern")

func smoke_controls()->void:
	resume()
	var checks:Array[bool]=[]
	checks.append(third and camera_rig.get_perspective_blend()>.99)
	var heading:=hero_model.rotation.y
	var old_yaw:=yaw
	_apply_mouse_look(Vector2(100,0))
	checks.append(is_equal_approx(angle_difference(old_yaw,yaw),-100.*controls.mouse_x*(-1. if controls.invert_x else 1.)))
	var old_pos:=hero.position
	_set_camera_mode(false,true)
	checks.append(not third and camera_rig.get_perspective_blend()>.99)
	for i in range(25):await get_tree().physics_frame
	checks.append(camera_rig.get_perspective_blend()<.01 and hero_controller.is_first_person())
	checks.append(Vector2(hero.position.x,hero.position.z).distance_to(Vector2(old_pos.x,old_pos.z))<.03)
	_set_camera_mode(true,true)
	for i in range(25):await get_tree().physics_frame
	checks.append(third and camera_rig.get_perspective_blend()>.99)
	var h:=hero_model.rotation.y
	_apply_mouse_look(Vector2(230,0))
	for i in range(15):await get_tree().physics_frame
	checks.append(absf(angle_difference(h,hero_model.rotation.y))<.05)
	var shoulder:=controls.shoulder
	camera_rig.swap_shoulder()
	checks.append(controls.shoulder==-shoulder)
	var d:=controls.distance
	camera_rig.zoom(-.4)
	checks.append(is_equal_approx(controls.distance,maxf(1.15,d-.4)))
	var current_yaw:=yaw
	pause_game()
	checks.append(opened)
	resume()
	checks.append(not opened and is_equal_approx(yaw,current_yaw))
	print("CONTROLS_SMOKE ",checks.count(true),"/",checks.size()," flags=",checks)
	get_tree().quit(0 if not checks.has(false) else 1)


func _begin_npc_demo()->void:
	resume()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=true
	city.light_director.day_length_minutes=36.
	city.light_director.set_time(10.0,true)
	city.light_director.set_weather(0.,true)
	hero.position=city.ground_point(0.,-3.3,.035)
	hero_model.position=hero.position
	hero.velocity=Vector3.ZERO
	yaw=0.
	pitch=-.04
	_set_camera_mode(false)
	_npc_demo_clock=0.
	_npc_demo=true
	print("NPC_DEMO begin: actual district residents")


func smoke_npc_save()->void:
	resume()
	var checks:Array[bool]=[]
	checks.append(city.life.ready and city.life.states.size()==7)
	city.life.committed(city.ger,"ПУСТОЙ СТОЛ","Найду книгу",.3)
	var before:Dictionary=city.life.snapshot()
	var trust:float=city.life.states.ger.relationships.player.trust
	checks.append(city.life.knows_player("ger") and trust>0.)
	save_journey()
	var saved:=ProgressSave.read()
	checks.append(saved.has("npc_life") and saved.npc_life.people.size()==7)
	city.life.states.ger.memory=[]
	city.life.states.ger.needs.hunger=99.
	checks.append(not city.life.knows_player("ger"))
	checks.append(load_journey())
	checks.append(city.life.knows_player("ger") and is_equal_approx(float(city.life.states.ger.relationships.player.trust),trust))
	checks.append(is_equal_approx(float(city.life.states.ger.needs.hunger),float(before.people.ger.state.needs.hunger)) and not city.watch.visible)
	print("NPC_SAVE_SMOKE ",checks.count(true),"/",checks.size()," flags=",checks)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if not checks.has(false) else 1)


func capture_npc_work()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
		return
	resume()
	set_process_input(false)
	city.apply_quality(1)
	city.light_director.advance_clock=false
	city.light_director.set_time(10.,true)
	city.light_director.set_weather(0.,true)
	hero.position=Vector3(2.7,.07,7.35)
	hero_model.position=hero.position
	var direction:=city.ger.global_position-hero.position
	yaw=atan2(-direction.x,-direction.z)
	pitch=-.12
	_set_camera_mode(false)
	for i in range(90):await get_tree().physics_frame
	await _ui_snapshot("gerd-work")
	var visible:bool=city.life.gerd_work.is_visible()
	print("NPC_WORK_CAPTURE mug_visible=",visible)
	get_tree().quit(0 if visible else 3)

func _aim_at(point:Vector3)->void:
	var d:=point-hero_eye()
	yaw=atan2(-d.x,-d.z)
	pitch=clampf(atan2(d.y,Vector2(d.x,d.z).length()),-1.22,1.22)
	update_view()

func inspect_target()->void:
	if not interactions.ready or (interactions.motion_locked() and not interactions.is_holding()):return
	var id:=target()
	if id=="inn-chest":
		if interactions.reserve_chest():_container_menu()
		else:interactions.set_status("Откройте сундук и подойдите ближе")
		return
	var source:=interactions.source_for(id)
	if not is_instance_valid(source):return
	var label:="Деревянная кружка"
	var details:="Дубовые клёпки и железные обручи. Имущество трактира."
	if id=="letter":label="Письмо с красной печатью";details="Непрочитанное письмо. Чтобы изучить содержание, используйте основное действие."
	elif id=="ledger":label="Долговая книга";details="Книга счетов. Содержание связано с текущим заданием."
	if inspection.open_asset(source,label,details):
		_open_ui()
		pane.hide()
		menu_scrim.hide()

func _close_inspection()->void:
	if is_instance_valid(inspection) and inspection.is_open():inspection.end()
	resume()

func _container_menu()->void:
	if not interactions.container_open:return
	var chest:=interactions.registry.contents("inn-chest")
	var bag:=interactions.registry.contents("hero-bag")
	var text_body:="Имущество трактирщика.\n\nВ сундуке: "+("пусто" if chest.is_empty() else str(chest[0].label))+"\nВ вашей сумке: "+("пусто" if bag.is_empty() else str(bag[0].label))
	var options:Array=[]
	if not chest.is_empty():
		options.append(["Взять запасную кружку",func():interactions.transfer_spare(true);_container_menu()])
	if not bag.is_empty():
		options.append(["Вернуть запасную кружку",func():interactions.transfer_spare(false);_container_menu()])
	options.append(["Отойти",resume])
	dialogue("Сундук","СОДЕРЖИМОЕ",text_body,options)

func _qa_place_hero(at:Vector3,heading:float,third_person:bool)->void:
	hero.position=at
	hero.velocity=Vector3.ZERO
	hero_model.position=at
	hero_model.rotation.y=heading
	locomotion.reset(heading)
	if is_instance_valid(hero_controller):hero_controller.reset_contacts()
	yaw=heading
	pitch=0.
	_set_camera_mode(third_person)

func _accessible_tankard()->String:
	var nearest:=""
	var distance:=INF
	for id in interactions.carry.list_ids():
		var node:Node3D=interactions.carry.get_node(id)
		var d:=node.global_position.distance_to(Vector3(-1.92,.885,7.76))
		if d<distance:nearest=id;distance=d
	return nearest

func smoke_interaction(quit_after:=true)->bool:
	resume()
	var checks:Array[bool]=[]
	checks.append(interactions.ready and interactions.grip_ready and interactions.carry.list_ids().size()==6)
	checks.append(city.interior_runtime.fixtures.has("inn-door") and city.interior_runtime.fixtures.has("inn-door-right"))
	checks.append(city.interactive_candles.size()==2)
	var row:Dictionary=city.interior_runtime.fixtures["inn-door"]
	_qa_place_hero(Vector3(0,.065,1.05),PI,false)
	await get_tree().physics_frame
	_aim_at(city.interior_runtime.fixture_point(row))
	var door_target:=target()
	checks.append(door_target in ["inn-door","inn-door-right"])
	interact()
	for i in range(50):await get_tree().physics_frame
	checks.append(not bool(row.open) and absf(float((row.pivot as Node3D).rotation.y)-float(row.closed))<.03)
	_aim_at(city.interior_runtime.fixture_point(row))
	interact()
	for i in range(50):await get_tree().physics_frame
	checks.append(bool(row.open) and bool(city.interior_runtime.fixtures["inn-door-right"].open))
	var mug_id:=_accessible_tankard()
	var cup:Node3D=interactions.carry.get_node(mug_id)
	var original:=cup.global_transform
	_qa_place_hero(Vector3(-1.40,.061,7.582),PI*.5,true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_aim_at(cup.global_position+Vector3.UP*.085)
	checks.append(target()==mug_id)
	interact()
	for i in range(125):
		await get_tree().physics_frame
		if interactions.is_holding() and interactions.phase=="carry":break
	checks.append(interactions.is_holding() and interactions.carry.held_id()==mug_id)
	for i in range(30):await get_tree().physics_frame
	checks.append(cup.global_position.distance_to(original.origin)>.025)
	if interactions.is_holding():
		_set_camera_mode(false)
		inspect_target()
		checks.append(inspection.is_open() and interactions.carry.get_node(mug_id)==cup)
		resume()
		checks.append(not inspection.is_open() and not opened)
		_aim_at(Vector3(-1.88,.885,7.70))
		interact()
		for i in range(125):
			await get_tree().physics_frame
			if not interactions.is_holding():break
		checks.append(not interactions.is_holding() and cup.global_position.distance_to(original.origin)>.04)
		print("PLACEMENT_FINAL ",interactions.phase," ",interactions.status," ",cup.global_position)
		if interactions.is_holding():
			if quit_after:get_tree().quit(1)
			return false
	else:
		checks.append(false);checks.append(false);checks.append(false)
	var chest:Dictionary=city.interior_runtime.fixtures["inn-chest"]
	_qa_place_hero(Vector3(3.72,.061,9.08),PI,false)
	await get_tree().physics_frame
	_aim_at(chest.at)
	interact()
	for i in range(65):await get_tree().physics_frame
	checks.append(bool(chest.open) and interactions.stock.visible)
	_aim_at(chest.at)
	inspect_target()
	checks.append(interactions.container_open and opened)
	if interactions.container_open and opts.get_child_count()>0:(opts.get_child(0) as Button).pressed.emit()
	checks.append(interactions.registry.location_of("inn_spare_tankard")=="hero-bag" and not interactions.stock.visible)
	if interactions.container_open and opts.get_child_count()>0:(opts.get_child(0) as Button).pressed.emit()
	checks.append(interactions.registry.location_of("inn_spare_tankard")=="inn-chest" and interactions.stock.visible)
	resume()
	_qa_place_hero(Vector3(-1.4,.061,7.35),PI*.5,false)
	await get_tree().physics_frame
	var candle_id:="inn-candle-1"
	var candle:Dictionary=city.interactive_candles[candle_id]
	_aim_at(candle.position)
	interact()
	checks.append(not bool(candle.lit) and not candle.flame.visible and float(candle.light.light_energy)==0.)
	save_journey()
	var saved:=ProgressSave.read()
	checks.append(saved.has("interaction_world") and saved.interaction_world.candles.get(candle_id,true)==false)
	var placed_position:=cup.global_position
	var disturbed:Dictionary=interactions.snapshot()
	disturbed.carry.objects[mug_id]={"position":[original.origin.x,original.origin.y,original.origin.z],"yaw":original.basis.get_euler().y}
	disturbed.candles[candle_id]=true
	checks.append(interactions.restore(disturbed) and cup.global_position.distance_to(original.origin)<.005 and bool(candle.lit))
	checks.append(load_journey() and not bool(candle.lit) and not candle.flame.visible)
	checks.append(cup.global_position.distance_to(placed_position)<.005 and interactions.carry.list_ids().size()==6)
	checks.append(interactions.registry.location_of("inn_spare_tankard")=="inn-chest" and interactions.stock.visible)
	print("INTERACTION_SMOKE ",checks.count(true),"/",checks.size()," flags=",checks)
	await get_tree().process_frame
	if quit_after:get_tree().quit(0 if not checks.has(false) else 1)
	return not checks.has(false)

func _begin_interaction_demo()->void:
	resume()
	set_process_input(false)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.,true)
	city.light_director.set_weather(.1,true)
	_qa_place_hero(Vector3(-1.40,.061,7.582),PI*.5,true)
	var id:=_accessible_tankard()
	_aim_at(interactions.carry.get_node(id).global_position+Vector3.UP*.085)
	_interaction_demo_clock=0.
	_interaction_demo_stage=0
	_interaction_demo=true
	print("INTERACTION_DEMO begin: actual tankard")

func _interaction_demo_axes()->Vector2:
	return Vector2.ZERO

func _step_interaction_demo(dt:float)->void:
	_interaction_demo_clock+=dt
	var t:=_interaction_demo_clock
	if _physics_drop_demo:
		_step_drop_demo(t)
		return
	if _interaction_demo_stage==0 and t>.6:
		var mug_id:=_accessible_tankard()
		_aim_at(interactions.carry.get_node(mug_id).global_position+Vector3.UP*.085)
		print("INTERACTION_DEMO target=",target()," position=",hero.position)
		interact()
		_interaction_demo_stage=1
	elif _interaction_demo_stage==1 and interactions.is_holding() and t>2.3:
		_set_camera_mode(false,true)
		_interaction_demo_stage=2
	elif _interaction_demo_stage==2 and t>3.9:
		inspect_target()
		if inspection.is_open():_interaction_demo_stage=3
		else:
			print("INTERACTION_DEMO inspection unavailable")
			get_tree().quit(4)
	elif _interaction_demo_stage==3 and inspection.is_open() and t<7.0:
		var e:=InputEventKey.new()
		e.pressed=true
		e.physical_keycode=KEY_RIGHT
		inspection.handle_input(e)
	elif _interaction_demo_stage==3 and t>7.0:
		_close_inspection()
		_aim_at(Vector3(-1.88,.885,7.70))
		interact()
		_interaction_demo_stage=4
	elif _interaction_demo_stage==4 and not interactions.is_holding() and t>9.:
		_set_camera_mode(true,true)
		_interaction_demo_stage=5
	if t>11.8:
		var ok:=_interaction_demo_stage==5 and not interactions.is_holding() and interactions.status=="Кружка поставлена"
		print("INTERACTION_DEMO complete stage=",_interaction_demo_stage," held=",interactions.is_holding()," success=",ok," status=",interactions.status)
		_interaction_demo=false
		get_tree().quit(0 if ok else 4)


# Developer-only demonstration of the passive physical body. The player
# gameplay has no authored get-up clip, so this is not a new death or
# automatic fall mechanic. No movement, camera rig, IK or NPC driver can
# fight the simulated hero during this explicitly requested QA.
func _begin_physics_demo()->void:
	if not OS.has_feature("editor"):return
	physics_ragdoll=CharacterRagdoll.new()
	resume()
	set_process_input(false)
	city.light_director.advance_clock=false
	city.light_director.set_time(13.,true)
	city.light_director.set_weather(0.,true)
	_qa_place_hero(Vector3(.15,.08,5.25),0.,true)
	secondary_motion.reset()
	_physics_demo=true
	_physics_demo_time=0.
	_physics_demo_started=false
	_physics_demo_ui=Iron.label(20,Iron.TEXT,true)
	_physics_demo_ui.text="Физическая диагностика · 18 сегментов"
	_physics_demo_ui.position=Vector2(24,22)
	_physics_demo_ui.add_theme_color_override("font_shadow_color",Color.BLACK)
	_physics_demo_ui.add_theme_constant_override("shadow_offset_x",1)
	_physics_demo_ui.add_theme_constant_override("shadow_offset_y",2)
	ui.add_child(_physics_demo_ui)
	hud.hide()
	camera.global_position=hero.global_position+Vector3(-1.7,1.85,2.4)
	camera.look_at(hero.global_position+Vector3.UP*.95)
	camera.fov=52.
	print("RAGDOLL_CITY start")

func _step_physics_demo(dt:float)->void:
	_physics_demo_time+=dt
	city.tick_lighting(dt,camera.global_position)
	if not _physics_demo_started:
		hero.velocity=Vector3.DOWN*.28
		hero.move_and_slide()
		hero_model.position=hero.position
		hero_controller.update_motion(Vector2.ZERO,dt,false,hero.is_on_floor(),0.)
		if _physics_demo_time>.55:
			var ok:=physics_ragdoll.configure(hero_controller,hero) and physics_ragdoll.activate(Vector3(0,0,-1.7),Vector3(0,0,-12.))
			if not ok:
				print("RAGDOLL_CITY activation failed")
				get_tree().quit(4)
				return
			_physics_demo_started=true
			_physics_demo_ui.text="Пассивная физика · 79,1 кг · 18 сегментов"
	else:
		var m:=physics_ragdoll.metrics()
		_physics_demo_sample+=dt
		if _physics_demo_sample>.15:
			_physics_demo_sample=0.
			_physics_demo_ui.text="Пассивная диагностика · 79,1 кг · 18 сегментов\nСкорость %.2f м/с · зазор суставов %.1f мм" % [float(m.max_speed),float(m.max_joint_anchor_gap)*1000.]
		_physics_demo_peak=maxf(_physics_demo_peak,float(m.max_joint_anchor_gap))
		_physics_demo_fallen=_physics_demo_fallen or (m.hips.y<.45 and m.hips_displacement>.4)
		var aim:Vector3=physics_ragdoll.get_hips_world()
		var desired:=aim+Vector3(-1.7,1.85,2.4)
		camera.global_position=camera.global_position.lerp(desired,1.-exp(-3.*dt))
		camera.look_at(aim+Vector3.UP*.22)
		if _physics_demo_time>6.2:
			var ok:=bool(m.finite) and int(m.simulated)==18 and _physics_demo_fallen and float(m.max_speed)<.8 and _physics_demo_peak<.09
			print("RAGDOLL_CITY result=",ok," peak_gap=",_physics_demo_peak," hips=",m.hips," late_speed=",m.max_speed)
			get_tree().quit(0 if ok else 4)

func smoke_physics()->void:
	resume()
	var checks:Array[bool]=[]
	_qa_place_hero(Vector3(-1.40,.061,7.582),PI*.5,true)
	for i in range(10):await get_tree().physics_frame
	var id:=_accessible_tankard()
	var cup:Node3D=interactions.carry.get_node(id)
	var initial:Transform3D=cup.global_transform
	_aim_at(cup.global_position+Vector3.UP*.085)
	checks.append(target()==id)
	interact()
	for i in range(120):
		await get_tree().physics_frame
		if interactions.is_holding() and interactions.phase=="carry":break
	checks.append(interactions.is_holding())
	for i in range(36):await get_tree().physics_frame
	var elevated:=cup.global_position.y
	var e:=InputEventKey.new()
	e.pressed=true
	e.physical_keycode=controls.get_key("drop_item")
	_input(e)
	checks.append(not interactions.is_holding() and interactions.carry.is_dynamic(id))
	checks.append(not interactions.can_save())
	var max_speed:=0.
	for i in range(480):
		await get_tree().physics_frame
		if interactions.carry.is_dynamic(id):
			var rb:RigidBody3D=interactions.carry.dynamics.body(id)
			if is_instance_valid(rb):max_speed=maxf(max_speed,rb.linear_velocity.length())
		if interactions.carry.dynamics_settled(id) and interactions.can_save():break
	checks.append(interactions.carry.dynamics_settled(id) and interactions.can_save())
	checks.append(cup.global_position.y<elevated-.025 and max_speed>.4)
	if interactions.can_save():
		var final:=cup.global_transform
		var snap:=interactions.snapshot()
		save_journey()
		var saved:=ProgressSave.read()
		checks.append(saved.has("interaction_world") and bool(saved.interaction_world.carry.objects[id].get("dynamic",false)))
		snap.carry.objects[id]={"position":[initial.origin.x,initial.origin.y,initial.origin.z],"yaw":initial.basis.get_euler().y}
		checks.append(interactions.restore(snap) and not interactions.carry.is_dynamic(id))
		checks.append(load_journey() and interactions.carry.is_dynamic(id) and cup.global_position.distance_to(final.origin)<.015 and cup.global_basis.get_rotation_quaternion().angle_to(final.basis.get_rotation_quaternion())<.05)
	else:
		checks.append(false);checks.append(false);checks.append(false)
	print("PHYSICS_GAME_SMOKE ",checks.count(true),"/",checks.size()," max_mps=",max_speed," flags=",checks)
	await get_tree().process_frame
	get_tree().quit(0 if not checks.has(false) else 1)


func _step_drop_demo(t:float)->void:
	var id:=_accessible_tankard()
	var cup:Node3D=interactions.carry.get_node(id)
	if _interaction_demo_stage==0 and t>.6:
		_aim_at(cup.global_position+Vector3.UP*.085)
		interact()
		_interaction_demo_stage=1
	elif _interaction_demo_stage==1 and interactions.is_holding() and t>2.:
		_set_camera_mode(false,true)
		_interaction_demo_stage=2
	elif _interaction_demo_stage==2 and t>3.1:
		if interactions.release_item():_interaction_demo_stage=3
		else:
			print("DROP_DEMO failed release")
			get_tree().quit(4)
	elif _interaction_demo_stage==3:
		if interactions.carry.is_dynamic(id):
			var rb:RigidBody3D=interactions.carry.dynamics.body(id)
			if is_instance_valid(rb):_physics_drop_speed=maxf(_physics_drop_speed,rb.linear_velocity.length())
		if t>5.2 and interactions.carry.dynamics_settled(id) and interactions.can_save():_interaction_demo_stage=4
	if t>7.5:
		var ok:=_interaction_demo_stage==4 and interactions.carry.is_dynamic(id) and _physics_drop_speed>.4
		print("DROP_DEMO result=",ok," peak_mps=",_physics_drop_speed," position=",cup.global_position)
		get_tree().quit(0 if ok else 4)

# Actual city fixture: select an unobstructed position and use the interaction
# resolver. Repositioning only sets up distinct QA scenes; release gameplay
# never calls this method.
func _qa_contract_approach(id:String)->bool:
	var a:=campaign.actor(id)
	if not is_instance_valid(a) or not a.visible:return false
	var p:Vector3=a.global_position
	for heading in [0.,PI*.5,PI,-PI*.5,PI*.25,-PI*.25,PI*.75,-PI*.75]:
		var candidate:=p+Vector3(0,0,1.24).rotated(Vector3.UP,heading)
		_qa_place_hero(candidate,heading,false)
		await get_tree().physics_frame
		_aim_at((a.get_meta("head") as Node3D).global_position)
		interactions.previous=""
		if target()==id:
			print("INK_APPROACH ",id," ",hero.position," actor=",p)
			return true
	return false

func _qa_ink_choice(index:int)->void:
	var movie:bool="--record-contract" in OS.get_cmdline_user_args()
	if movie:
		# Let the live cinematic camera and subtitles animate, then choose
		# via the same keyboard handling as an ordinary player.
		await get_tree().create_timer(2.5).timeout
	_qa_complete_speech()
	if movie:await get_tree().create_timer(1.6).timeout
	_qa_select_answer(index)
	if movie:await get_tree().create_timer(1.1).timeout

func smoke_contract()->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var checks:Dictionary={}
	var movie:bool="--record-contract" in OS.get_cmdline_user_args()
	if movie:
		city.light_director.advance_clock=false
		city.light_director.set_time(13.0,true)
		city.light_director.set_weather(.1,true)
	if city.ink.people.size()!=2:
		print("INK_FAIL missing actors ",city.ink.people)
		get_tree().quit(4);return
	checks["actors"]=true
	for id in ["baron","poet"]:
		var art:Node3D=campaign.actor(id).get_meta("innkeeper_controller")
		checks[id+"_rig"]=art.get_character_skeleton().get_bone_count()==57
	tale.accept("proof");tale.take_ledger();finish("proof")
	tale.start_lead();tale.read_letter();tale.choose_witness("named")
	resume()
	checks["baron_target"]=await _qa_contract_approach("baron")
	if not checks.baron_target:
		print("INK_FAIL baron unreachable ",campaign.actor("baron").global_position)
		get_tree().quit(5);return
	interact()
	checks["offered"]=campaign.phase()=="offered" and cinematic.active
	await _qa_ink_choice(1)
	checks["negotiation"]=campaign.state.snapshot().terms=="advance"
	await _qa_ink_choice(0)
	checks["accepted"]=campaign.active() and campaign.state.snapshot().money==26
	checks["poet_target"]=await _qa_contract_approach("poet")
	if not checks.poet_target:
		print("INK_FAIL poet unreachable")
		get_tree().quit(6);return
	interact();await _qa_ink_choice(0)
	checks["identity"]=campaign.met
	await _qa_ink_choice(0)
	checks["manuscript"]=campaign.state.snapshot().evidence.has("poet_manuscript")
	checks["porter_target"]=await _qa_contract_approach("porter")
	if checks.porter_target:
		interact();await _qa_ink_choice(0)
	checks["testimony"]=campaign.state.snapshot().evidence.has("porter_testimony")
	checks["ger_target"]=await _qa_contract_approach("ger")
	if checks.ger_target:
		interact();await _qa_ink_choice(0)
	checks["ledger"]=campaign.state.snapshot().evidence.has("collector_ledger")
	save_journey()
	checks["save"]=load_journey() and campaign.active() and campaign.state.snapshot().evidence.size()>=4
	if movie:
		journal_menu();explorer_panel.open_contracts()
		await get_tree().create_timer(4.0).timeout
		explorer_panel.close()
	checks["ger_again"]=await _qa_contract_approach("ger")
	if checks.ger_again:
		interact();await _qa_ink_choice(0)
		await _qa_ink_choice(0)
	checks["expose"]=campaign.state.snapshot().outcome=="expose"
	resume()
	if await _qa_contract_approach("ger"):
		interact();await _qa_ink_choice(0)
	checks["reward"]=campaign.state.snapshot().money==40 and campaign.state.claim_reward()==0
	var before:=campaign.state.snapshot()
	checks["no_spoiler"]=before.flags.is_empty()
	for flag in campaign.state.tick(30):campaign.apply_consequence(flag,true)
	checks["delayed"]=campaign.state.snapshot().flags.has("watch_opens_inquiry") and city.watch.visible
	save_journey()
	checks["resolved_save"]=load_journey() and campaign.state.snapshot().reward_claimed and campaign.state.snapshot().flags.has("watch_opens_inquiry")
	if movie:
		journal_menu();explorer_panel.open_contracts()
		await get_tree().create_timer(5.0).timeout
	var pass_count:=0
	for k in checks:
		if checks[k]:pass_count+=1
		print("INK_CITY ",k,"=",checks[k])
	print("INK_CITY_RESULT ",pass_count,"/",checks.size())
	get_tree().quit(0 if pass_count==checks.size() else 7)

func smoke_contract_escort()->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	tale.accept("proof");tale.take_ledger();finish("proof")
	tale.start_lead();tale.read_letter();tale.choose_witness("named")
	resume()
	campaign.state.offer("proof","named");campaign.state.accept();campaign.met=true
	campaign.state.record_evidence("poet_manuscript")
	var poet:=campaign.actor("poet")
	if not is_instance_valid(poet) or not await _qa_contract_approach("poet"):
		get_tree().quit(4);return
	interact();await _qa_ink_choice(0)
	var began:bool=city.ink.escort
	var start:Vector3=poet.position
	for n in range(1500):
		await get_tree().physics_frame
		# QA follows within the actual escort proximity; NPC must traverse
		# actual collidable geometry with no position overrides.
		if city.ink.escort and hero.position.distance_to(poet.position)>2.9:
			var offset:Vector3=(hero.position-poet.position).normalized()*1.8
			_qa_place_hero(poet.position+offset,yaw,false)
		if campaign.phase()=="resolved":break
	var passed:bool=began and campaign.state.snapshot().outcome=="protect" and poet.position.distance_to(start)>3.5
	print("INK_ESCORT_RESULT ",passed," start=",start," end=",poet.position," index=",city.ink.escort_index," outcome=",campaign.state.snapshot().outcome)
	get_tree().quit(0 if passed else 7)

func smoke_contract_fight()->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	tale.accept("proof");tale.take_ledger();finish("proof")
	tale.start_lead();tale.read_letter();tale.choose_witness("named")
	resume()
	campaign.state.offer("proof","named");campaign.state.accept();campaign.met=true
	var poet:=campaign.actor("poet")
	if not is_instance_valid(poet) or not await _qa_contract_approach("poet"):
		get_tree().quit(4);return
	interact();await _qa_ink_choice(1)
	var forward_action:=controls.action("move_forward")
	for n in range(1200):
		await get_tree().physics_frame
		if not campaign.combat.active:break
		var offset:=poet.global_position-hero.global_position
		offset.y=0.
		yaw=atan2(-offset.x,-offset.z)
		if not campaign.combat.motion_locked() and offset.length()>.64:
			Input.action_press(forward_action, .65)
		else:
			Input.action_release(forward_action)
			if not campaign.combat.motion_locked() and locomotion.actual_planar_speed<.11:
				var click:=InputEventMouseButton.new()
				click.button_index=MOUSE_BUTTON_LEFT;click.pressed=true
				_input(click)
	Input.action_release(forward_action)
	var passed:bool=campaign.state.snapshot().outcome=="killed" and campaign.combat.hits==3 and not poet.visible
	print("INK_FIGHT_RESULT ",passed," hits=",campaign.combat.hits," attempts=",campaign.combat.attempts," outcome=",campaign.state.snapshot().outcome," hero=",hero.position," poet=",poet.position)
	get_tree().quit(0 if passed else 8)

func _qa_duel_mouse(button:int,pressed:bool)->void:
	var e:=InputEventMouseButton.new()
	e.button_index=button;e.pressed=pressed
	_input(e)
func _qa_duel_key(code:int)->void:
	var e:=InputEventKey.new();e.physical_keycode=code;e.pressed=true
	_input(e)
func _qa_duel_direction(dir:String)->void:
	Input.action_press("duel_select")
	var e:=InputEventMouseMotion.new()
	e.screen_relative=Vector2(-45,0) if dir=="left" else (Vector2(45,0) if dir=="right" else Vector2(0,-45))
	_input(e)
	Input.action_release("duel_select")
func _qa_duel_stage(n:int)->void:
	for i in range(n):await get_tree().physics_frame

func smoke_duel(quit_after:=true)->bool:
	await _qa_duel_stage(4)
	var movie:bool="--record-duel" in OS.get_cmdline_user_args()
	if not duel.usable or not is_instance_valid(duel.actor):
		print("DUEL_CITY_FAIL mentor or animation missing")
		if quit_after:get_tree().quit(4)
		return false
	resume()
	if movie:
		city.light_director.advance_clock=false;city.light_director.set_time(13.,true);city.light_director.set_weather(.1,true)
	var mentor:Vector3=duel.actor.global_position
	var checks:Dictionary={}
	# Fixture enters the real courtyard. Only the initial QA placement is
	# scripted; all duel movement uses the same physics as normal play.
	_qa_place_hero(mentor+Vector3(1.30,0,0),PI*.5,true)
	await _qa_duel_stage(12)
	_aim_at((duel.actor.get_meta("head") as Node3D).global_position)
	interactions.previous=""
	checks["target"]=target()=="trainer"
	if not checks.target:
		print("DUEL_CITY_FAIL target=",target()," position=",hero.position," mentor=",mentor)
		if quit_after:get_tree().quit(5)
		return false
	interact()
	checks["dialogue"]=cinematic.active
	if movie:await get_tree().create_timer(2.0).timeout
	_qa_complete_speech()
	if movie:await get_tree().create_timer(1.0).timeout
	_qa_select_answer(0)
	await _qa_duel_stage(4)
	checks["started"]=duel.active
	if not duel.active:
		print("DUEL_CITY_FAIL begin")
		if quit_after:get_tree().quit(6)
		return false
	_qa_duel_direction("left")
	checks["direction"]=duel.direction=="left"
	_qa_duel_mouse(MOUSE_BUTTON_LEFT,true);await _qa_duel_stage(3);_qa_duel_mouse(MOUSE_BUTTON_LEFT,false)
	var guard_pressed:=false
	var toggled:=false
	var second_attack:=false
	var second_heavy:=false
	var long_guard:=false
	var dodge_started:=false
	var dodge_from:=Vector3.ZERO
	var dodge_moved:=false
	var locked_toggle:=false
	for i in range(800):
		await get_tree().physics_frame
		if not duel.active:break
		var snap:Dictionary=duel.snapshot()
		var p:Dictionary=snap.state.fighters.player
		var o:Dictionary=snap.state.fighters.opponent
		# First let an AI-originated action go through without guard; then
		# time actual guard input against its telegraph, not fake damage.
		var ready_guard:bool=snap.stats.opponent_hits>0 and o.state=="active" and int(snap.state.tick)-int(o.since)<=2
		if ready_guard and not guard_pressed:
			_qa_duel_mouse(MOUSE_BUTTON_RIGHT,true);guard_pressed=true
			print("DUEL_QA_GUARD tick=",snap.state.tick," p=",p.state," o=",o.direction," since=",o.since," gap=",hero.global_position.distance_to(duel.actor.global_position)," now=",duel.state.view("player").state)
		if guard_pressed and not long_guard and o.state not in ["windup","active"]:
			_qa_duel_mouse(MOUSE_BUTTON_RIGHT,false);guard_pressed=false
		if long_guard and snap.stats.blocks>0:
			_qa_duel_mouse(MOUSE_BUTTON_RIGHT,false);guard_pressed=false;long_guard=false
		if not toggled and i>160 and p.state=="idle":
			_qa_duel_key(controls.get_key("perspective"));toggled=true
			_qa_duel_mouse(MOUSE_BUTTON_MIDDLE,true)
			locked_toggle=not duel.locked
			_qa_duel_mouse(MOUSE_BUTTON_MIDDLE,true)
			locked_toggle=locked_toggle and duel.locked
		if toggled and not second_attack and p.state=="idle" and o.state in ["idle","recovery","stagger"] and i>190:
			_qa_duel_direction("right");_qa_duel_mouse(MOUSE_BUTTON_LEFT,true)
			await _qa_duel_stage(14)
			second_heavy=bool(duel.state.view("player").heavy)
			_qa_duel_mouse(MOUSE_BUTTON_LEFT,false);second_attack=true
		if second_attack and snap.stats.player_parries>0 and snap.stats.blocks==0 and p.state=="idle" and o.state not in ["windup","active"] and not guard_pressed:
			_qa_duel_mouse(MOUSE_BUTTON_RIGHT,true);guard_pressed=true;long_guard=true
		if snap.stats.blocks>0 and not dodge_started and p.state=="idle" and not guard_pressed:
			dodge_from=hero.global_position
			_qa_duel_key(KEY_SPACE)
			dodge_started=true
		if dodge_started:
			dodge_moved=dodge_moved or hero.global_position.distance_to(dodge_from)>.08
		if snap.stats.player_hits>0 and snap.stats.opponent_hits>0 and snap.stats.player_parries>0 and snap.stats.blocks>0 and toggled and second_attack and dodge_moved and i>250:break
	var snap:Dictionary=duel.snapshot()
	checks["player_contact"]=snap.stats.player_hits>0
	checks["ai_contact"]=snap.stats.opponent_hits>0
	checks["perfect_guard"]=snap.stats.player_parries>0
	checks["stagger"]=snap.stats.stagger>0
	checks["first_person"]=toggled and not third
	checks["held_block"]=snap.stats.blocks>0
	checks["heavy_input"]=second_heavy
	checks["dodge_motion"]=dodge_started and dodge_moved
	checks["lock_on"]=locked_toggle
	checks["sweep"]=snap.stats.samples>0 and snap.stats.invalid==0
	if duel.active:
		_qa_duel_mouse(MOUSE_BUTTON_RIGHT,false);_qa_duel_key(controls.get_key("pause"))
	await _qa_duel_stage(5)
	checks["restore"]=not duel.active and not opened and hero_controller.get_node("AnimationTree").active
	if movie:await get_tree().create_timer(1.5).timeout
	var count:=0
	for k in checks:
		if checks[k]:count+=1
		print("DUEL_CITY ",k,"=",checks[k])
	print("DUEL_CITY_STATS ",snap.stats)
	print("DUEL_CITY_EVENTS ",snap.events)
	print("DUEL_CITY_RESULT ",count,"/",checks.size())
	if quit_after:get_tree().quit(0 if count==checks.size() else 7)
	return count==checks.size()

func _qa_fort_frames(count:int)->void:
	for i in range(count):await get_tree().physics_frame

func _qa_fort_gate_target()->String:
	var row:Dictionary=city.interior_runtime.fixtures["south-gate-left"]
	_aim_at(city.interior_runtime.fixture_point(row))
	interactions.previous=""
	return target()

func smoke_fortifications()->void:
	await _qa_fort_frames(4)
	if not is_instance_valid(city.fortifications):
		print("FORT_CITY_FAIL missing authored assets");get_tree().quit(4);return
	resume()
	var fort:Node3D=city.fortifications
	var checks:Dictionary={}
	var totals:Dictionary=fort.stats()
	checks["instances"]=totals.instances==15 and totals.pieces.get("FortWall")==6 and totals.pieces.get("FortWallShort")==2 and totals.pieces.get("TowerHalfTimber")==2 and totals.pieces.get("TowerStone")==2 and totals.pieces.get("Gate")==1 and totals.pieces.get("GateLeaf")==2
	if fort.economy:
		# Resident high sums are intentionally partial; validate authored LOD1 and
		# actual resident budget if present, not fictitious high triangle totals.
		var lod_ready:=true
		for art in fort.arts:
			if art.has_method("economy_stats"):
				lod_ready=lod_ready and art.low_ready and art.triangle_count(true)>0 and ResourceLoader.exists(art.high_path,"PackedScene")
				if is_instance_valid(art.visual):lod_ready=lod_ready and art.triangle_count(false)>art.triangle_count(true)
			else:lod_ready=lod_ready and art.triangle_count(false)>art.triangle_count(true)
		checks["lod_fallback_resident"]=lod_ready
	else:checks["lod_budget"]=totals.low_triangles<totals.high_triangles*.65
	var z:float=fort.WALL_Z_S
	var left:Dictionary=city.interior_runtime.fixtures["south-gate-left"]
	var right:Dictionary=city.interior_runtime.fixtures["south-gate-right"]
	checks["open_default"]=left.open and right.open
	checks["unobstructed_gate"]=cast(Vector3(.5,1.15,z-2.0),Vector3(.5,1.15,z+2.0)).is_empty()
	checks["solid_wall"]=not cast(Vector3(-5.4,1.15,z-2),Vector3(-5.4,1.15,z+2)).is_empty()
	checks["arch_clearance"]=cast(Vector3(0,3.8,z-2),Vector3(0,3.8,z+2)).is_empty() and not cast(Vector3(0,5.1,z-2),Vector3(0,5.1,z+2)).is_empty()
	_qa_place_hero(city.ground_point(.05,z-2.15,.02),PI,false)
	await _qa_fort_frames(12)
	var first_target:=_qa_fort_gate_target()
	checks["closed_interaction_target"]=first_target.begins_with("south-gate")
	if checks.closed_interaction_target:interact()
	await _qa_fort_frames(100)
	checks["closed_group"]=not left.open and not right.open and absf(left.pivot.rotation.y-float(left.closed))<.015 and absf(right.pivot.rotation.y-float(right.closed))<.015
	checks["closed_collision"]=not cast(Vector3(.5,1.2,z-2),Vector3(.5,1.2,z+2)).is_empty()
	# Actual CharacterBody3D movement through the same game controller.
	_qa_place_hero(city.ground_point(0,z-2.10,.02),PI,false)
	await _qa_fort_frames(6)
	Input.action_press(controls.action("move_forward"))
	await _qa_fort_frames(110)
	Input.action_release(controls.action("move_forward"))
	await _qa_fort_frames(10)
	checks["player_blocked"]=hero.position.z<z-.18
	_qa_place_hero(city.ground_point(-.85,z-.62,.02),PI,false)
	await _qa_fort_frames(5)
	checks["safe_sweep"]=not city.indoor_interact("south-gate-left",hero.global_position) and not left.open
	_qa_place_hero(city.ground_point(.0,z-2.1,.02),PI,false)
	await _qa_fort_frames(9)
	var second_target:=_qa_fort_gate_target()
	checks["open_interaction_target"]=second_target.begins_with("south-gate")
	if checks.open_interaction_target:interact()
	await _qa_fort_frames(100)
	checks["open_group"]=left.open and right.open and absf(left.pivot.rotation.y-float(left.opened))<.015 and absf(right.pivot.rotation.y-float(right.opened))<.015
	_qa_place_hero(city.ground_point(0,z-2.10,.02),PI,false)
	await _qa_fort_frames(6)
	Input.action_press(controls.action("move_forward"))
	await _qa_fort_frames(100)
	Input.action_release(controls.action("move_forward"))
	await _qa_fort_frames(8)
	checks["player_crosses"]=hero.position.z>z+1.4 and hero.is_on_floor()
	var migration:Vector3=fort.legacy_safe_position(Vector3(-5,0,z))
	checks["legacy_position_safe"]=migration.z<z-.9 and fort.legacy_safe_position(Vector3(0,0,z))==Vector3(0,0,z)
	city.apply_quality(0)
	var low_ok:=true
	for art in fort.arts:low_ok=low_ok and art.low_active
	city.apply_quality(2)
	checks["quality_lod"]=low_ok
	save_journey()
	checks["saved_open"]=load_journey() and left.open and right.open
	var pass_count:=0
	for k in checks:
		if checks[k]:pass_count+=1
		print("FORT_CITY ",k,"=",checks[k])
	print("FORT_CITY_ASSETS ",totals)
	print("FORT_CITY_TARGETS ",first_target," ",second_target," hero=",hero.position)
	print("FORT_CITY_RESULT ",pass_count,"/",checks.size())
	get_tree().quit(0 if pass_count==checks.size() else 7)

func capture_fortifications()->void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2);return
	resume()
	set_physics_process(false);set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	city.light_director.advance_clock=false;city.light_director.set_time(13.0,true);city.light_director.set_weather(0.,true)
	quality=2;city.apply_quality(quality);_apply_hero_quality()
	var tag:="before" if city.qa_legacy_fortifications else "after"
	var views:Array=[
		["gate-first",Vector3(0.,0.,21.10),Vector3(0.,3.55,16.3),false],
		["gate-third",Vector3(1.7,0.,20.5),Vector3(0.,3.4,16.3),true],
		["wall-close",Vector3(-5.4,0.,18.7),Vector3(-5.4,1.65,16.3),false],
		["tower",Vector3(-8.1,0.,21.),Vector3(-9.9,4.2,16.3),false],
		["east-a",Vector3(1.7,0.,.70),Vector3(5.70,2.4,.70),false],
		["west-a",Vector3(-1.5,0.,-5.8),Vector3(-5.80,2.45,-5.70),true],
		["east-b",Vector3(2.0,0.,-11.4),Vector3(6.20,2.3,-12.0),false],
		["west-b",Vector3(-2.0,0.,-10.4),Vector3(-6.30,2.35,-12.1),true]]
	print("FORT_RENDERER ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_video_adapter_name())
	for row in views:
		var at:Vector3=row[1];at.y=city.surface_height(at.x,at.z)+.02
		_qa_place_hero(at,0.,bool(row[3]));_aim_at(row[2])
		update_view()
		for i in range(5):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var draw_times:Array[float]=[]
		for i in range(4):
			var t:=Time.get_ticks_usec()
			city.tick_lighting(1./60.,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			draw_times.append(float(Time.get_ticks_usec()-t)/1000.)
		var photo:=get_viewport().get_texture().get_image()
		if photo==null or photo.is_empty() or photo.save_png("res://fort-"+tag+"-"+str(row[0])+".png")!=OK:
			get_tree().quit(6);return
		print("FORT_CAPTURE_OK ",tag," ",row[0]," size=",photo.get_size()," mean_ms=",draw_times.reduce(func(a,b):return a+b,0.)/draw_times.size()," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," video_bytes=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	get_tree().quit(0)

func smoke_residences()->void:
	await _qa_fort_frames(3)
	resume()
	var checks:Dictionary={}
	checks["layout_preserved"]=city.facade_houses==6 and city.architecture_art.size()==3 and city.residences_enabled
	checks["actual_art"]=city.residence_set.valid()
	for i in range(city.residence_set.arts.size()):
		var art:Node3D=city.residence_set.arts[i]
		var shell:Node3D=city.residence_set.collision_shells[i]
		var a:Vector3=art.global_position
		var b:StaticBody3D
		for child in shell.get_children():
			if child is StaticBody3D:b=child;break
		if not is_instance_valid(b):
			checks[str(art.building_type)+"_body"]=false;continue
		var shape:CollisionShape3D=b.get_child(0)
		var width:float=float((shape.shape as BoxShape3D).size.x)
		var side:=signf(a.x)
		var front:=a.x-side*width*.5
		var ray:=PhysicsRayQueryParameters3D.create(Vector3(front-side*.40,1.6,a.z),Vector3(front+side*.60,1.6,a.z),1,[hero.get_rid()])
		var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
		checks[str(art.building_type)+"_body"]=not hit.is_empty() and hit.collider==b
		if art.has_method("economy_stats"):
			checks[str(art.building_type)+"_authored"]=art.low_ready and art.triangle_count(true)>0 and is_instance_valid(art.low_visual) and ResourceLoader.exists(art.high_path,"PackedScene")
			if is_instance_valid(art.visual):checks[str(art.building_type)+"_authored"]=checks[str(art.building_type)+"_authored"] and art.triangle_count(false)>art.triangle_count(true)
		else:checks[str(art.building_type)+"_authored"]=art.triangle_count(false)>1500 and art.triangle_count(true)<art.triangle_count(false) and is_instance_valid(art.low_visual)
	city.apply_quality(0)
	var low_ok:=true
	for art in city.residence_set.arts:low_ok=low_ok and art.low_active
	# Economy ownership audit across all streamed architectural roots, not just
	# residences; force existing lowest graphics profile and let grace timers drain.
	if city.economy_visuals:
		await _qa_fort_frames(150)
		var streamed_count:=0;var ownership_ok:=true
		var all_arts:Array=[]
		all_arts.append_array(city.architecture_art)
		all_arts.append_array(city.residence_set.arts)
		all_arts.append_array(city.fortifications.arts)
		all_arts.append_array(city.landmarks.arts)
		for art in all_arts:
			if not art.has_method("economy_stats"):continue
			streamed_count+=1
			var state:Dictionary=art.economy_stats()
			var high_cached:=ResourceLoader.has_cached(art.high_path)
			var ok:bool=state.low_visible and not state.high_resident and not high_cached
			ownership_ok=ownership_ok and ok
			print("ARCHITECTURE_OWNERSHIP ",art.name," low=",state.low_visible," high_resident=",state.high_resident," high_cached=",high_cached)
		checks["economy_ownership"]=ownership_ok and streamed_count==24
		print("ARCHITECTURE_OWNERSHIP_COUNT ",streamed_count)
	city.apply_quality(2)
	checks["lod"]=low_ok
	var total:=0
	for k in checks:
		if checks[k]:total+=1
		print("RESIDENCE_CITY ",k,"=",checks[k])
	print("RESIDENCE_CITY_ASSETS ",city.residence_set.stats())
	print("RESIDENCE_CITY_RESULT ",total,"/",checks.size())
	get_tree().quit(0 if total==checks.size() and city.residence_set.arts.size()==4 else 8)

func smoke_landmarks()->void:
	await _qa_fort_frames(5)
	resume()
	var checks:Dictionary={}
	if not is_instance_valid(city.landmarks):
		print("LANDMARK_CITY_FAIL unavailable models");get_tree().quit(4);return
	var runtime:Node3D=city.landmarks
	checks["all_four_authored"]=runtime.valid() and runtime.sites.size()==4
	checks["old_assets_retained"]=city.facade_houses==6 and city.architecture_art.size()==3 and city.residence_set.valid() and is_instance_valid(city.fortifications)
	var actual:Dictionary={}
	# Model-space entrance tests, from the public lane then through the actual
	# doorway with ordinary player movement. No test-only collider or teleport
	# between start and end, only the usual staging of the route start.
	var routes:Dictionary={"Church":[4.67,-.85],"Rathaus":[4.18,.30],"NobleManor":[4.05,.20],"Forge":[3.55,.60]}
	for id in routes:
		if not runtime.sites.has(id):checks[id+"_missing"]=false;continue
		var row:Dictionary=runtime.sites[id]
		var art:Node3D=row.art
		var origin:Vector3=art.to_global(Vector3(0.,0.,float(routes[id][0])))
		origin.y=city.surface_height(origin.x,origin.z)+.025
		var heading:float=art.rotation.y
		_qa_place_hero(origin,heading,false)
		await _qa_fort_frames(9)
		var launch:Vector3=art.to_local(hero.position)
		var goal_z:float=float(routes[id][1])
		var arrived:=false
		Input.action_press(controls.action("move_forward"))
		for i in range(260):
			await get_tree().physics_frame
			var local:Vector3=art.to_local(hero.position)
			if local.z<=goal_z:
				arrived=true;break
		Input.action_release(controls.action("move_forward"))
		await _qa_fort_frames(9)
		var destination:Vector3=art.to_local(hero.position)
		actual[id]={"launch":launch,"destination":destination,"grounded":hero.is_on_floor()}
		checks[id+"_actual_entry"]=arrived and absf(destination.x)<.22 and hero.is_on_floor() and destination.y>-.11 and destination.y<.24
		checks[id+"_zone"]=runtime.zone_at(hero.position)==StringName(String(id).to_lower())
		# Side/end wall must provide a physical response to the same body
		# and camera queries, with no full-room collision volume.
		var half:Vector2=row.site.size*.5
		var side_from:Vector3=art.to_global(Vector3(-half.x-.18,1.05,-half.y*.45))
		var side_to:Vector3=art.to_global(Vector3(-half.x+.62,1.05,-half.y*.45))
		var side_hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(side_from,side_to,1,[hero.get_rid()]))
		checks[id+"_wall_collision"]=not side_hit.is_empty() and side_hit.collider==row.body
		if runtime.economy:
			var deadline:=Time.get_ticks_msec()+15000
			while not is_instance_valid(art.visual) and Time.get_ticks_msec()<deadline:
				await get_tree().process_frame
			checks[id+"_lod_budget"]=is_instance_valid(art.visual) and art.triangle_count(true)<art.triangle_count(false)*.80 and art.triangle_count(true)>100
		else:checks[id+"_lod_budget"]=art.triangle_count(true)<art.triangle_count(false)*.80 and art.triangle_count(true)>100
		# The old terrain was intentionally not lifted beneath existing buildings.
		var center:Vector3=row.site.at
		checks[id+"_grade"]=absf(city.surface_height(center.x,center.z)+.01)<.015
		# New saves inside each new room must retain exact progress coordinates.
		if arrived:
			var saved:=hero.position
			save_journey()
			checks[id+"_save_restore"]=load_journey() and hero.position.distance_to(saved)<.04
		else:checks[id+"_save_restore"]=false
		# Exit uses normal backwards locomotion (the door still has full clearance).
		var exited:=false
		Input.action_press(controls.action("move_backward"))
		for i in range(420):
			await get_tree().physics_frame
			if art.to_local(hero.position).z>=float(routes[id][0])-.10:
				exited=true;break
		Input.action_release(controls.action("move_backward"))
		await _qa_fort_frames(5)
		actual[id]["exit"]=art.to_local(hero.position)
		checks[id+"_actual_exit"]=exited and hero.is_on_floor()
	# Check both public side lanes are actually connected to the initial
	# playable thoroughfare, not isolated decorative/exterior models.
	for sign_ in [-1.,1.]:
		var a:=city.ground_point(sign_*5.15,3.85,.02)
		_qa_place_hero(a,-sign_*PI*.5,false)
		await _qa_fort_frames(6)
		Input.action_press(controls.action("move_forward"))
		var reached:=false
		for i in range(230):
			await get_tree().physics_frame
			if sign_*hero.position.x>11.05:reached=true;break
		Input.action_release(controls.action("move_forward"))
		await _qa_fort_frames(4)
		checks["side_lane_"+str(sign_)]=reached and hero.is_on_floor()
	city.apply_quality(0)
	var low_ok:=true
	for art in runtime.arts:low_ok=low_ok and art.low_active
	city.apply_quality(2)
	checks["low_setting"]=low_ok
	var budget_ok:=true
	for art in runtime.arts:
		if runtime.economy:
			# Asynchronous high can take multiple frames; keep the visible low
			# fallback throughout. Direct camera staging for the LOD test only.
			var near:Vector3=art.global_position+Vector3.UP*1.6
			_qa_place_hero(near-Vector3.UP*1.6,0.,false)
			runtime.update_distance(near)
			var deadline:=Time.get_ticks_msec()+15000
			while art.low_active and Time.get_ticks_msec()<deadline:
				budget_ok=budget_ok and is_instance_valid(art.low_visual) and art.low_visual.visible
				await get_tree().process_frame
				runtime.update_distance(near)
			budget_ok=budget_ok and not art.low_active
		else:
			runtime.update_distance(art.global_position+Vector3.UP*1.6)
			budget_ok=budget_ok and not art.low_active
		runtime.update_distance(art.global_position+Vector3(32.,1.6,0.))
		budget_ok=budget_ok and art.low_active
	checks["distance_budget"]=budget_ok
	checks["map_markers"]=landmark_map_rows().size()==4
	# Create a test-only old-layout save, simulating a player who left the
	# game on ground later occupied by the church. Preserve all story fields.
	var saved_data:=ProgressSave.read()
	var legacy:=saved_data.duplicate(true)
	legacy.erase("landmark_layout")
	legacy.position=runtime.sites["Church"].art.global_position
	var legacy_ok:=not saved_data.is_empty() and ProgressSave.write(legacy) and load_journey()
	await _qa_fort_frames(5)
	var local:Vector3=runtime.sites["Church"].art.to_local(hero.position)
	checks["legacy_save_safe_entrance"]=legacy_ok and local.z>4.5 and local.z<4.95 and hero.is_on_floor()
	if not saved_data.is_empty():ProgressSave.write(saved_data)
	var total:=0
	for k in checks:
		if checks[k]:total+=1
		print("LANDMARK_CITY ",k,"=",checks[k])
	print("LANDMARK_CITY_ROUTE ",actual)
	print("LANDMARK_CITY_STATS ",runtime.stats())
	print("LANDMARK_CITY_RESULT ",total,"/",checks.size())
	get_tree().quit(0 if total==checks.size() else 9)

func capture_landmarks()->void:
	if DisplayServer.get_name()=="headless":get_tree().quit(2);return
	resume()
	set_physics_process(false);set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	ui.hide()
	city.light_director.advance_clock=false;city.light_director.set_time(13.0,true);city.light_director.set_weather(0.,true)
	quality=2;city.apply_quality(quality);_apply_hero_quality()
	var tag:="before" if city.qa_no_landmarks else "after"
	# Same physical locations, lens, profile and weather for both captures.
	# "before" means prepared sites before new building models are added.
	var views:Array=[
		["church-exterior",Vector3(-11.66,0.,-10.0),Vector3(-16.,4.6,-5.7),false],
		["church-hall",Vector3(-12.4,0.,-5.7),Vector3(-18.5,1.65,-5.7),false],
		["rathaus-exterior",Vector3(11.9,0.,-2.7),Vector3(16.,3.8,-7.2),false],
		["rathaus-hall",Vector3(13.1,0.,-7.2),Vector3(17.5,1.4,-7.2),false],
		["manor-exterior",Vector3(-9.4,0.,12.6),Vector3(-15.8,3.8,7.8),true],
		["manor-hall",Vector3(-13.0,0.,7.8),Vector3(-17.7,1.45,7.8),false],
		["forge-exterior",Vector3(10.6,0.,4.0),Vector3(15.7,2.1,6.),true],
		["forge-interior",Vector3(13.45,0.,6.),Vector3(16.5,1.35,6.7),false]]
	print("LANDMARK_RENDERER ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_video_adapter_name())
	for row in views:
		if tag=="before" and not str(row[0]).ends_with("-exterior"):continue
		print("LANDMARK_CAPTURE_BEGIN ",tag," ",row[0])
		var at:Vector3=row[1];at.y=city.surface_height(at.x,at.z)+.035
		_qa_place_hero(at,0.,bool(row[3]));_aim_at(row[2]);update_view()
		for i in range(3):
			city.tick_lighting(.24,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
		var times:Array[float]=[]
		for i in range(2):
			var st:=Time.get_ticks_usec()
			city.tick_lighting(1./60.,camera.global_position)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			times.append(float(Time.get_ticks_usec()-st)/1000.)
		var photo:=get_viewport().get_texture().get_image()
		if photo==null or photo.is_empty() or photo.save_png("res://civic-"+tag+"-"+str(row[0])+".png")!=OK:
			get_tree().quit(6);return
		print("LANDMARK_CAPTURE_OK ",tag," ",row[0]," size=",photo.get_size()," mean_ms=",times.reduce(func(a,b):return a+b,0.)/times.size()," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	get_tree().quit(0)


func capture_performance_ui()->void:
	if DisplayServer.get_name()=="headless":get_tree().quit(2);return
	resume();set_physics_process(false);set_process_input(false)
	city.light_director.advance_clock=false;city.light_director.set_time(13.,true);city.light_director.set_weather(0.,true)
	_qa_place_hero(Vector3(-.5,.04,1.3),0.,false);_aim_at(Vector3(-1.6,1.1,-8.8))
	graphics_menu()
	for i in range(3):await get_tree().process_frame;await RenderingServer.frame_post_draw
	var image:=get_viewport().get_texture().get_image()
	if image==null or image.is_empty() or image.save_png("res://perf-ui-settings.png")!=OK:get_tree().quit(3);return
	graphics_profiles_menu()
	for i in range(3):await get_tree().process_frame;await RenderingServer.frame_post_draw
	image=get_viewport().get_texture().get_image()
	if image==null or image.is_empty() or image.save_png("res://perf-ui-profiles.png")!=OK:get_tree().quit(3);return
	graphics_detail_menu()
	for i in range(3):await get_tree().process_frame;await RenderingServer.frame_post_draw
	image=get_viewport().get_texture().get_image()
	if image==null or image.is_empty() or image.save_png("res://perf-ui-detail.png")!=OK:get_tree().quit(3);return
	resume()
	if not is_instance_valid(perf_overlay):get_tree().quit(4);return
	perf_overlay.set_overlay_open(true)
	for i in range(4):await get_tree().process_frame;await RenderingServer.frame_post_draw
	image=get_viewport().get_texture().get_image()
	if image==null or image.is_empty() or image.save_png("res://perf-ui-f3.png")!=OK:get_tree().quit(3);return
	print("PERF_UI_CAPTURE_OK settings profiles F3 real viewport")
	get_tree().quit(0)


func smoke_performance_ui()->void:
	await _qa_fort_frames(3)
	var checks:Dictionary={}
	checks["overlay_integrated"]=is_instance_valid(perf_overlay) and not perf_overlay.is_open()
	var key:=InputEventKey.new();key.physical_keycode=KEY_F3;key.pressed=true
	_input(key)
	checks["f3_open"]=is_instance_valid(perf_overlay) and perf_overlay.is_open()
	_input(key)
	checks["f3_closed"]=not perf_overlay.is_open()
	var original:=quality
	quality=3;city.apply_quality(quality);_apply_hero_quality();city.apply_cinematic_detail(true)
	checks["cinematic_actual"]=city.architecture_art[0].distance_multiplier==1.5 and city.landmarks.detail_multiplier==1.5
	quality=original;city.apply_quality(quality);_apply_hero_quality();city.apply_cinematic_detail(false)
	checks["normal_reset"]=city.architecture_art[0].distance_multiplier==1.0 and city.landmarks.detail_multiplier==1.0
	graphics_menu()
	checks["graphics_menu"]=opened and title.text=="ЭКРАН И ГРАФИКА"
	graphics_profiles_menu()
	checks["profiles_menu"]=opened and title.text=="ГРАФИЧЕСКИЕ ПРОФИЛИ"
	graphics_detail_menu()
	checks["detail_menu"]=opened and title.text=="РУЧНЫЕ ГРАФИЧЕСКИЕ ПАРАМЕТРЫ"
	var prior_graphics:=graphics_controls.snapshot()
	graphics_controls.replace_snapshot({"vegetation":0,"distance":3,"shadows":0})
	graphics_controls.apply(self)
	checks["detail_runtime"]=city.quarter_green.quality_level==0 and city.architecture_art[0].distance_multiplier==1.75
	graphics_controls.replace_snapshot(prior_graphics)
	_apply_graphics()
	var indexed:=0;var expected:=0
	for actor in city.get_children():
		if actor is Node3D and actor.has_meta("role") and str(actor.get_meta("role"))!="player":expected+=1
	for actor in city._door_actor_roots:
		if is_instance_valid(actor):indexed+=1
	checks["actor_index_matches_tree"]=indexed==expected
	resume()
	checks["return_game"]=not opened and city.landmarks.valid()
	var n:=0
	for k in checks:
		if checks[k]:n+=1
		print("PERF_INTEGRATED ",k,"=",checks[k])
	print("PERF_INTEGRATED_RESULT ",n,"/",checks.size())
	_request_game_quit(0 if n==checks.size() else 9)

