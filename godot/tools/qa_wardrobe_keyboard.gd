extends SceneTree
# Normal title -> new journey -> intro -> gameplay, real input events.
# Run with isolated XDG data/config, never against a user's saved profile.
var good := 0
var bad := 0
func _initialize() -> void:
	run.call_deferred()
func check(ok:bool, label:String)->void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok:good+=1
	else:bad+=1
func frames(n:int=3)->void:
	for i in range(n):await process_frame
func key(k:Key, shift:bool=false)->void:
	var e:=InputEventKey.new()
	e.keycode=k
	e.physical_keycode=k
	e.shift_pressed=shift
	e.pressed=true
	Input.parse_input_event(e)
	await frames()
	e=e.duplicate()
	e.pressed=false
	Input.parse_input_event(e)
	await frames()
func pad(k:JoyButton)->void:
	var e:=InputEventJoypadButton.new()
	e.button_index=k
	e.pressed=true
	Input.parse_input_event(e)
	await frames()
	e=e.duplicate()
	e.pressed=false
	Input.parse_input_event(e)
	await frames()
func focus_is(b:Control) -> bool:
	return root.gui_get_focus_owner()==b
func run()->void:
	change_scene_to_file("res://boot.tscn")
	await frames(6)
	var boot:Node=current_scene
	check(is_instance_valid(boot) and focus_is(boot.start_button),"normal title focused New Game")
	await key(KEY_ENTER)
	var deadline:=Time.get_ticks_msec()+60000
	while (current_scene==boot or not is_instance_valid(current_scene) or current_scene.get("loading")!=false) and Time.get_ticks_msec()<deadline:
		await process_frame
	var game:Node=current_scene
	if not is_instance_valid(game) or game==boot or game.get("loading")!=false:
		check(false,"game loaded")
		quit(2)
		return
	await frames(15)
	check(game.opened,"authored intro is open")
	await key(KEY_ENTER)
	check(not game.opened and is_instance_valid(game.hero_controller),"normal entry to world")
	await key(KEY_I)
	var p:Control=game.inventory_panel
	if not is_instance_valid(p):
		check(false,"wardrobe exists")
		quit(2)
		return
	var rows:Dictionary=p.get("_rows")
	check(p.is_open() and p.has_actual_preview(),"I opens live wardrobe")
	check(focus_is(rows["gambeson"]),"initial focus")
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(focus_is(rows["linen"]) and p.get_pending_state().get("outfit")=="LinenShirt","Down+Enter selects preview")
	var live:Dictionary=p.get_committed_state()
	await key(KEY_TAB)
	check(p.is_open() and focus_is(rows["gloves"]),"Tab navigates rather than closing")
	check(p.get_pending_state().get("outfit")=="LinenShirt" and p.get_committed_state()==live,"Tab preserves staged and live outfit")
	if not p.is_open():
		print("WARDROBE_KEYS ",good,"/",good+bad)
		quit(1)
		return
	await key(KEY_TAB,true)
	check(p.is_open() and focus_is(rows["linen"]),"Shift+Tab navigates backward")
	check(p.get_pending_state().get("outfit")=="LinenShirt" and p.get_committed_state()==live,"Shift+Tab preserves staged and live outfit")
	await key(KEY_ESCAPE)
	check(not p.is_open() and not game.opened,"Esc closes")
	await key(KEY_TAB)
	check(p.is_open() and p.get_pending_state()==live,"gameplay Tab opens; discarded preview not committed")
	await key(KEY_I)
	check(not p.is_open(),"I toggles close")
	check(game.controls.set_key("inventory",KEY_U),"custom inventory key accepted")
	await key(KEY_U)
	check(p.is_open(),"custom key opens")
	await key(KEY_TAB)
	check(p.is_open() and focus_is(rows["linen"]),"Tab nav with custom binding")
	await key(KEY_U)
	check(not p.is_open(),"custom key closes")
	await pad(JOY_BUTTON_Y)
	check(p.is_open(),"gamepad Y opens")
	await pad(JOY_BUTTON_B)
	check(not p.is_open() and not game.opened,"gamepad B closes")
	await key(KEY_M)
	check(game.explorer_panel.is_open(),"map opens")
	await key(KEY_J)
	check(game.explorer_panel.is_open(),"journal switches in explorer")
	await key(KEY_ESCAPE)
	check(not game.explorer_panel.is_open() and not game.opened,"explorer escape")
	await key(KEY_ESCAPE)
	check(game.opened,"pause opens")
	await key(KEY_ESCAPE)
	check(not game.opened,"pause closes")
	check(game.controls.set_key("inventory",KEY_I),"restores original primary inventory binding")
	print("WARDROBE_KEYS ",good,"/",good+bad)
	quit(0 if bad==0 else 1)
