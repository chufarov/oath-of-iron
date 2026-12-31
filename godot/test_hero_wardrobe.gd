extends SceneTree
# Exercise the actual in-game wardrobe menu buttons in isolated user data.
var bad:=0
func _initialize()->void:
	run.call_deferred()
func check(ok:bool,label:String)->void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:bad+=1
func press(panel:Control,key:String)->bool:
	var rows:Dictionary=panel.get("_rows")
	var b:=rows.get(key) as Button
	if b==null or b.disabled:return false
	b.pressed.emit()
	return true
func run()->void:
	var game:=load("res://main.tscn").instantiate() as Node3D
	root.add_child(game)
	for i in range(600):
		if not game.loading:break
		await process_frame
	if game.loading or not is_instance_valid(game.hero_controller):
		check(false,"hero scene loaded with wardrobe")
		quit(1)
		return
	var h:Node3D=game.hero_controller
	h.set_outfit(&"Gambeson");h.set_gloves(false);h.set_garment_visible(&"Scabbard",true)
	game.equipment_menu()
	var panel:Control=game.inventory_panel
	check(is_instance_valid(panel) and panel.is_open() and panel.has_actual_preview(),"real wardrobe & separate Hero preview")
	var slots:Dictionary=h.get_mesh_slots()
	check(press(panel,"linen") and press(panel,"gloves") and press(panel,"no_scabbard"),"all six existing wardrobe alternatives use real buttons")
	check(slots[&"Gambeson"].visible and not h.has_gloves() and slots[&"Scabbard"].visible,"preview leaves authoritative player untouched")
	(panel.get("_apply") as Button).pressed.emit()
	check(slots[&"LinenShirt"].visible and not slots[&"Gambeson"].visible and slots[&"CollarSkin"].visible,"confirmed clothing & collar coverage")
	check(h.has_gloves() and not slots[&"BareHands"].visible,"confirmed gloves and skin coverage")
	check(not slots[&"Scabbard"].visible,"confirmed scabbard toggle")
	panel.close()
	h.set_outfit(&"Gambeson");h.set_gloves(false);h.set_garment_visible(&"Scabbard",true)
	game._load_appearance()
	check(slots[&"LinenShirt"].visible and h.has_gloves() and not slots[&"Scabbard"].visible,"saved wardrobe restored")
	game.equipment_menu()
	press(panel,"gambeson")
	panel.close()
	check(slots[&"LinenShirt"].visible and not panel.is_open(),"close discards unconfirmed change")
	# Reset this isolated process's appearance state for smoke checks.
	h.set_outfit(&"Gambeson");h.set_gloves(false);h.set_garment_visible(&"Scabbard",true)
	game._save_appearance()
	game.queue_free()
	await process_frame
	print("WARDROBE_RESULT ",(8-bad),"/8 PASS")
	quit(0 if bad==0 else 1)
