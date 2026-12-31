extends SceneTree
const AnimationDirector = preload("res://dialogue/dialogue_animation.gd")
class FakeGame extends Node3D:
	var hero_controller:Node3D
	var hero_model:Node3D
	var hero:Node3D
var checks:=0
var failures:=0
func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(what)
	else:print("PASS ",what)
func _initialize():
	call_deferred("run")
func run():
	var game:=FakeGame.new()
	root.add_child(game)
	game.hero=Node3D.new()
	game.add_child(game.hero)
	game.hero_model=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	game.hero_controller=game.hero_model
	game.add_child(game.hero_model)
	game.hero_controller.set_first_person(false)
	game.hero_controller.set_process(false)
	var actor:=Node3D.new()
	game.add_child(actor)
	actor.position=Vector3(0,0,-2.0)
	actor.rotation.y=PI
	var npc:Node3D=(load("res://assets/characters/innkeeper/Innkeeper.tscn") as PackedScene).instantiate()
	actor.add_child(npc)
	npc.set_process(false)
	var head:=Node3D.new()
	head.position.y=1.65
	actor.add_child(head)
	actor.set_meta("head",head)
	actor.set_meta("innkeeper_controller",npc)
	await process_frame
	var director:=AnimationDirector.new()
	director.begin(game,actor)
	director.set_speaker(false,"warm")
	check(director.is_active() and director.is_actor_speaking(actor),"NPC owns initial line; hero listens")
	npc.step_npc_pose(.017,&"Talk",0.0,0.2)
	var time:float=npc.get_current_phase()
	director.tick(.016)
	check(npc.get_current_phase()==time,"director does not advance NPC scheduler")
	check(game.hero_controller._action==&"","hero no simultaneous Talk")
	check(game.hero_controller._dialogue_pose,"hero text dialogue mode")
	check(game.hero_controller.get_character_skeleton().get_bone_count()==57 and npc.get_character_skeleton().get_bone_count()==57,"both real 57-bone skeletons")
	check(director._hero_gaze.eyes.size()==2 and director._npc_gaze.eyes.size()==2,"both eyes resolved on actual rigs")
	print("HERO SHAPES ",game.hero_controller.get_expression_names())
	print("NPC SHAPES ",npc.get_expression_names())
	print("overlay channels hero/npc ",director._hero_face.records.size(),"/",director._npc_face.records.size())
	check(director._npc_face.records.size()>0,"actual NPC face overlay channels")
	var smile_row:Dictionary={}
	for row in director._npc_face.records:
		if row.name=="smile":smile_row=row;break
	check(not smile_row.is_empty(),"actual Smile morph selected")
	for i in range(12):director.tick(.016)
	check(float(smile_row.mesh.get_blend_shape_value(smile_row.index))>.05,"warm speaker facial weight rises on real mesh")
	var gaze_node = director._npc_gaze
	gaze_node.target_world=game.hero.global_position+Vector3(.6,1.8,0)
	for i in range(5):await physics_frame
	check(gaze_node.look.is_finite() and absf(gaze_node.look.x)<=.241 and absf(gaze_node.look.y)<=.141,"actual engine gaze modifier updates within limits")
	check(gaze_node.look.length()>.001,"actual eye offset is not a no-op")
	# Preserve a pre-existing explicit expression across the encounter.
	npc.set_expression(&"Smile",.35)
	director.tick(.016)
	check(is_equal_approx(smile_row.mesh.get_blend_shape_value(smile_row.index),.35),"manual expression untouched")

	var original_gaze:SkeletonModifier3D=director._npc_gaze
	director.begin(game,actor)
	director.tick(.016)
	check(director._npc_gaze==original_gaze,"same encounter idempotent")
	director.set_speaker(true,"stern")
	check(not director.is_actor_speaking(actor),"NPC listens to hero")
	check(game.hero_controller._action==&"Talk","hero authored Talk selected")
	npc.step_npc_pose(.017,&"Idle_Breathing",.05,0.2)
	director.tick(.016)
	check(npc.get_current_clip()==&"Idle_Breathing","NPC authored listening idle")
	game.hero_controller._tick_face(.15)
	check(not game.hero_controller._last_auto_talk,"no synthetic speech visemes")
	director.set_speaker(false,"stern","pause")
	check(not director.is_actor_speaking(actor) and game.hero_controller._action==&"","pause neither actor talking")
	director.set_speaker(false,"stern","talk")
	check(npc.set_lod(1),"NPC real LOD swap")
	director.tick(.016)
	check(director._npc_gaze.get_parent()==npc.get_character_skeleton(),"NPC gaze rebound after actual model swap")
	check(game.hero_controller.set_lod(1),"Hero real LOD swap")
	director.tick(.016)
	check(director._hero_gaze.get_parent()==game.hero_controller.get_character_skeleton(),"Hero gaze rebound after actual model swap")
	director.end()
	check(not director.is_active() and not game.hero_controller._dialogue_pose and game.hero_controller._action==&"","exit returns regular locomotion")
	await process_frame
	check(game.hero_controller.get_character_skeleton().find_child("EncounterGaze",true,false)==null and npc.get_character_skeleton().find_child("EncounterGaze",true,false)==null,"temporary modifiers removed")
	game.hero_controller.set_lod(0)
	game.hero_controller.set_first_person(false)
	director.begin(game,actor)
	director.set_speaker(true)
	director.tick(.016)
	director.end()
	check(game.hero_controller._gaze.active,"normal third-person gaze restored")
	game.hero_controller.set_first_person(true)
	director.begin(game,actor)
	director.tick(.016)
	check(not director._hero_gaze.active,"first-person hidden face does not need gaze processing")
	director.end()
	check(not game.hero_controller._gaze.active,"first-person gaze remains disabled")
	game.queue_free()
	await process_frame
	print("DIALOGUE_ANIMATION_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
