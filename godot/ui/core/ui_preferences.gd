extends RefCounted
const PATH := "user://interface.cfg"
var show_hud:=true
var show_compass:=true
var show_objective:=false
var reduced_motion:=false
var subtitle_size:=20
var subtitle_opacity:=0.84
var scale:=1.0
var interact_key:=KEY_E
var dialogue_auto:=true
var dialogue_advance_key:=KEY_SPACE
func _path()->String:
	return "user://qa-smoke-interface.cfg" if "--smoke-ui" in OS.get_cmdline_user_args() else PATH
func load_values()->void:
	var cfg:=ConfigFile.new()
	if cfg.load(_path())!=OK:return
	show_hud=bool(cfg.get_value("interface","hud",true))
	show_compass=bool(cfg.get_value("interface","compass",true))
	show_objective=bool(cfg.get_value("interface","objective",false))
	reduced_motion=bool(cfg.get_value("interface","reduced_motion",false))
	subtitle_size=clampi(int(cfg.get_value("interface","subtitle_size",20)),16,26)
	subtitle_opacity=clampf(float(cfg.get_value("interface","subtitle_opacity",.84)),.62,1.0)
	scale=clampf(float(cfg.get_value("interface","scale",1.0)),.85,1.25)
	var k:=int(cfg.get_value("input","interact",KEY_E))
	interact_key=k if k in [KEY_E,KEY_F,KEY_G] else KEY_E
	dialogue_auto=bool(cfg.get_value("dialogue","auto",true))
	var advance:=int(cfg.get_value("dialogue","advance_key",KEY_SPACE))
	dialogue_advance_key=advance if advance in [KEY_SPACE,KEY_E,KEY_F] else KEY_SPACE
func save_values()->void:
	var c:=ConfigFile.new()
	c.set_value("interface","hud",show_hud)
	c.set_value("interface","compass",show_compass)
	c.set_value("interface","objective",show_objective)
	c.set_value("interface","reduced_motion",reduced_motion)
	c.set_value("interface","subtitle_size",subtitle_size)
	c.set_value("interface","subtitle_opacity",subtitle_opacity)
	c.set_value("interface","scale",scale)
	c.set_value("input","interact",interact_key)
	c.set_value("dialogue","auto",dialogue_auto)
	c.set_value("dialogue","advance_key",dialogue_advance_key)
	c.save(_path())
