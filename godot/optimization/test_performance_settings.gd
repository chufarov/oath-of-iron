extends SceneTree
const Settings=preload("res://optimization/performance_settings.gd")
const Controls=preload("res://player_camera/player_settings.gd")
var checks:=0
var fails:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:fails+=1;printerr("PERF_SETTINGS_FAIL ",label)
func _initialize()->void:
	var s:=Settings.new()
	var path:="user://qa-perf-settings.cfg"
	s.load_values(2,path)
	check(s.selected_level==2,"old graphics level retained")
	check(not s.room_streaming,"experimental room streaming is opt-in")
	check(s.choose_profile("low_memory")==0 and s.memory_policy=="economy","economy selects profile and independent memory")
	check(s.choose_profile("high")==2 and s.memory_policy=="economy","high graphics with economy RAM")
	check(s.choose_profile("cinematic")==3 and s.profile=="cinematic","cinematic uses max level")
	s.set_custom_level(1);s.fps_limit=45;s.vsync=false;s.target_fps=60
	check(s.profile=="custom" and s.memory_policy=="economy","custom preserves memory")
	s.room_streaming=true
	check(s.save_values(path),"settings persist")
	var t:=Settings.new();t.load_values(1,path)
	check(t.profile=="custom" and t.selected_level==1 and t.memory_policy=="economy" and t.fps_limit==45 and not t.vsync and t.target_fps==60,"round trip")
	check(t.room_streaming,"explicit room streaming setting roundtrip")
	var snap:Dictionary=t.benchmark_snapshot(1,"gl_compatibility",Vector2i(1280,720),false)
	check(Settings.validate_snapshot(snap).room_streaming,"explicit room streaming snapshot roundtrip")
	snap.erase("room_streaming")
	check(not Settings.validate_snapshot(snap).room_streaming,"legacy snapshot defaults room streaming off")
	check(t.choose_profile("auto")==1 and not t.auto_note.is_empty(),"headless cannot fabricate benchmark")
	t.apply_display();check(Engine.max_fps==45,"FPS cap actually applied")
	var cfg:=ConfigFile.new();var control_path:="user://qa-perf-f3.cfg"
	# Old user bound interact to F3 and used its former default E on slow.
	cfg.set_value("keys","interact",KEY_F3);cfg.set_value("keys","slow",KEY_E);cfg.save(control_path)
	var c:=Controls.new();c.load_values(control_path)
	check(c.get_key("slow")==KEY_E and c.get_key("interact")!=KEY_F3,"F3 migration preserves unrelated custom key")
	check(not c.set_key("interact",KEY_F3),"F3 reserved")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path));DirAccess.remove_absolute(ProjectSettings.globalize_path(control_path))
	print("PERF_SETTINGS_RESULT ",checks-fails,"/",checks)
	quit(fails)
