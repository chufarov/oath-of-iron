extends SceneTree
var failures:=0
func _initialize()->void:
	call_deferred("run")
func check(v:bool,label:String)->void:
	print("EXIT_QA ",label,"=",v)
	if not v:failures+=1
func wait_game(old_id:int=0)->Node:
	var deadline:=Time.get_ticks_msec()+30000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		var n:=current_scene
		if is_instance_valid(n) and n.get_instance_id()!=old_id and n.has_method("prepare_audio_shutdown") and not bool(n.get("loading")):return n
	return null
func run()->void:
	if change_scene_to_file("res://main.tscn")!=OK:quit(1);return
	var game:Node=await wait_game()
	if not is_instance_valid(game):quit(2);return
	check(not auto_accept_quit,"game owns window close")
	var interface_audio:=root.get_node_or_null("UIAudio")
	check(is_instance_valid(interface_audio) and interface_audio.player.stream!=null,"interface clip initially present")
	var old_id:=game.get_instance_id()
	var weak:WeakRef=weakref(game)
	game.restart()
	game=await wait_game(old_id)
	if not is_instance_valid(game):quit(3);return
	check(weak.get_ref()==null,"old game freed on restart")
	check(is_instance_valid(interface_audio) and interface_audio.player.stream!=null,"interface clip survives restart")
	check(game.city.interior_audio.wind.playing,"new world wind playing")
	old_id=game.get_instance_id()
	weak=weakref(game)
	game._return_to_menu_after_drain()
	var deadline:=Time.get_ticks_msec()+30000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.get_instance_id()!=old_id and current_scene.has_method("begin_load"):break
	check(is_instance_valid(current_scene) and current_scene.has_method("begin_load"),"real menu restored")
	check(weak.get_ref()==null,"old game freed on return")
	check(auto_accept_quit,"menu window policy restored")
	check(is_instance_valid(interface_audio) and interface_audio.player.stream!=null,"interface clip survives return")
	# Enter direct scene for WM-close test; async boot already tested separately.
	if change_scene_to_file("res://main.tscn")!=OK:quit(4);return
	game=await wait_game()
	if not is_instance_valid(game):quit(5);return
	check(not auto_accept_quit,"reentered game owns window close")
	print("EXIT_QA_RESULT ",failures)
	if failures!=0:quit(6);return
	game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
