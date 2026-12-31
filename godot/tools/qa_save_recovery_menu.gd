extends SceneTree
# Real title -> new game -> two saves -> return to title -> continue recovery.
const Save=preload("res://ui/core/progress_save.gd")
var good:=0
var bad:=0
func _initialize()->void:
	run.call_deferred()
func check(ok:bool,label:String)->void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok:good+=1
	else:bad+=1
func frames(n:int=3)->void:
	for i in range(n):await process_frame
func key(k:Key)->void:
	var e:=InputEventKey.new()
	e.keycode=k
	e.physical_keycode=k
	e.pressed=true
	Input.parse_input_event(e)
	await frames()
	e=e.duplicate();e.pressed=false
	Input.parse_input_event(e)
	await frames()
func wait_for(method:String,old_id:int)->Node:
	var deadline:=Time.get_ticks_msec()+90000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		var n:=current_scene
		if is_instance_valid(n) and n.get_instance_id()!=old_id and n.has_method(method):
			if method!="save_journey" or n.get("loading")==false:return n
	return null
func run()->void:
	var qa_root:=OS.get_environment("OATH_QA_SAVE_ROOT").rstrip("/")
	if not OS.get_cmdline_user_args().has("--qa-save-recovery") or qa_root.is_empty() or not qa_root.get_file().begins_with("qa-save-recovery-") or not ProjectSettings.globalize_path("user://").begins_with(qa_root+"/"):
		quit(2);return
	if Save.exists() or FileAccess.file_exists(Save.path()) or FileAccess.file_exists(Save.path()+".bak"):
		print("QA requires a fresh empty profile");quit(2);return
	change_scene_to_file("res://boot.tscn")
	await frames(6)
	var boot:=current_scene
	check(is_instance_valid(boot) and root.gui_get_focus_owner()==boot.start_button,"title focused New Game")
	var boot_id:=boot.get_instance_id()
	await key(KEY_ENTER)
	var game:Node=await wait_for("save_journey",boot_id)
	if not is_instance_valid(game):quit(3);return
	await frames(15)
	await key(KEY_ENTER)
	check(not game.opened and is_instance_valid(game.hero_controller),"normal entry")
	game.recorded_seconds=111.0
	game.save_journey()
	var first:=Save.read()
	check(not first.is_empty() and first.seconds>=111.0,"actual first game save")
	if first.is_empty():quit(4);return
	game.resume()
	game.recorded_seconds=222.0
	game.save_journey()
	var second:=Save.read()
	check(not second.is_empty() and second.seconds>=222.0,"actual second game save")
	var staged:=Save._read_file(Save.path()+".bak")
	check(staged==first,"first actual save retained in backup")
	var cfg:=ConfigFile.new()
	cfg.set_value("save","version",99)
	cfg.set_value("save","data",second)
	check(cfg.save(Save.path())==OK,"simulate invalid primary version")
	var image:=Image.create(32,32,false,Image.FORMAT_RGB8)
	image.fill(Color.BLUE)
	check(image.save_jpg(Save.IMAGE)==OK,"latest screenshot fixture")
	check(Save.checkpoint().recovered and Save.read()==first,"actual prior save now selected")
	var game_id:=game.get_instance_id()
	game._return_to_menu_after_drain()
	boot=await wait_for("begin_load",game_id)
	if not is_instance_valid(boot):quit(5);return
	await frames(6)
	check(boot.saved_recovered and boot.saved_state==first,"real title detects recovery")
	check(is_instance_valid(boot.continue_button) and root.gui_get_focus_owner()==boot.continue_button,"Continue enabled and focused")
	boot._show_saved_slot()
	await frames()
	var images:=0
	var heading:=false
	for child in boot.extra_box.get_children():
		if child is TextureRect:images+=1
		if child is Label and child.text=="Резервное странствие":heading=true
	check(heading and images==0,"load screen labels backup and suppresses unrelated screenshot")
	boot._show_settings(false)
	await frames()
	boot_id=boot.get_instance_id()
	await key(KEY_ENTER)
	game=await wait_for("save_journey",boot_id)
	if not is_instance_valid(game):quit(6);return
	await frames(15)
	check(not game.opened and absf(game.recorded_seconds-float(first.seconds))<.1,"Continue restored previous play time")
	check(game.tale.route==first.route and game.tale.result==first.result and game.tale.ledger==first.ledger,"story state restored")
	check(game.hero.position.distance_to(first.position)<.2,"actual checkpoint position restored")
	var stored:=Save._read_file(Save.path()+".bak")
	check(stored==first,"read recovery did not mutate backup")
	game.recorded_seconds=333.0
	game.save_journey()
	check(Save.read().seconds>=333.0 and not Save.checkpoint().recovered,"save after recovery returns to primary")
	check(Save._read_file(Save.path()+".bak")==first,"valid backup survives recovery save")
	print("SAVE_RECOVERY_MENU ",good,"/",good+bad)
	await game.prepare_audio_shutdown(true)
	quit(0 if bad==0 else 1)
