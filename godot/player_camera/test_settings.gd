extends SceneTree
const Settings=preload("res://player_camera/player_settings.gd")
func _initialize():
	var s=Settings.new()
	s.install_actions()
	var checks:Array[bool]=[]
	checks.append(s.get_key("move_forward")==KEY_W)
	checks.append(InputMap.action_get_events(s.action("move_forward")).size()==3)
	checks.append(not s.set_key("move_forward",KEY_D))
	checks.append(not s.set_key("move_forward",KEY_F11))
	checks.append(s.get_key("inspect")==KEY_F and not s.set_key("move_forward",KEY_F) and s.set_key("move_forward",KEY_T))
	checks.append(InputMap.action_get_events(s.action("move_forward")).size()==3)
	checks.append(s.set_key("move_forward",KEY_UP))
	checks.append(InputMap.action_get_events(s.action("move_forward")).size()==2)
	checks.append(s.set_key("interact",KEY_G))
	s.fp_fov=83.
	s.distance=4.2
	s.deadzone=.37
	s.invert_y=true
	var qa:="user://qa-player-controls-test.cfg"
	checks.append(s.save_values(qa)==OK)
	var t=Settings.new()
	checks.append(t.load_values(qa)==OK and t.get_key("interact")==KEY_G and t.get_key("move_forward")==KEY_UP)
	checks.append(is_equal_approx(t.fp_fov,83.) and is_equal_approx(t.distance,4.2) and is_equal_approx(t.deadzone,.37) and t.invert_y)
	t.install_actions()
	checks.append(InputMap.action_get_events(t.action("inventory")).size()==3)
	checks.append(InputMap.action_get_events(t.action("slow")).size()==3)
	var c:=ConfigFile.new()
	c.set_value("keys","move_left",KEY_W)
	c.set_value("camera","fp_fov",900.)
	c.save(qa)
	t.load_values(qa)
	checks.append(t.get_key("move_left")==KEY_A and t.get_key("move_forward")==KEY_W)
	checks.append(is_equal_approx(t.fp_fov,100.))
	var old:=ConfigFile.new()
	old.set_value("keys","interact",KEY_R)
	old.set_value("keys","inspect",KEY_F)
	old.save(qa)
	t.load_values(qa)
	checks.append(t.get_key("interact")==KEY_R and t.get_key("drop_item")!=KEY_R and t.get_key("inspect")==KEY_F)
	checks.append(s.get_key("drop_item")==KEY_R and not s.set_key("move_left",KEY_R))
	print("PLAYER_SETTINGS ",checks.count(true),"/",checks.size(), " flags=",checks)
	quit(0 if not checks.has(false) else 1)
