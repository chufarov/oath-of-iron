extends SceneTree
const Combat=preload("res://contracts/ink_combat.gd")
class Harness extends Node3D:
	var hero:CharacterBody3D
	var hero_controller:Node3D
var checks:=0
var failures:=0
func check(ok:bool,label:String):
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func box(parent:Node3D,at:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new();parent.add_child(b);b.position=at
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);return b
func advance(c:RefCounted,frames:int):
	for i in range(frames):
		await physics_frame
		c.tick(1.0/60)
func pose_at(actor:Node3D,b:Node3D,z:float):
	actor.position=Vector3(0,.02,z);actor.rotation.y=PI
	b.position=Vector3(0,0,0);b.rotation.y=0.
func run():
	var g:=Harness.new();root.add_child(g)
	box(g,Vector3(0,-.5,0),Vector3(20,1,20))
	g.hero=CharacterBody3D.new();g.add_child(g.hero)
	var pcol:=CollisionShape3D.new();var pshape:=CapsuleShape3D.new();pshape.radius=.32;pshape.height=1.70;pcol.shape=pshape;pcol.position.y=.87;g.hero.add_child(pcol)
	g.hero_controller=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	g.add_child(g.hero_controller);g.hero_controller.bind_movement_body(g.hero,2)
	g.hero_controller.set_first_person(false)
	var a:=Node3D.new();g.add_child(a)
	var npc=(load("res://assets/characters/citizens/Porter.tscn") as PackedScene).instantiate()
	a.add_child(npc);a.set_meta("innkeeper_controller",npc)
	var body:=StaticBody3D.new();a.add_child(body);body.position.y=.86;body.collision_layer=2
	var col:=CollisionShape3D.new();var sh:=CapsuleShape3D.new();sh.radius=.24;sh.height=1.70;col.shape=sh;body.add_child(col)
	pose_at(a,g.hero_controller,-.60)
	for i in range(10):await physics_frame
	var c:=Combat.new()
	check(c.configure(g,a),"configure actual imported Hero+NPC 57-bone art with real collider")
	check(g.hero_controller.get_character_skeleton().get_bone_count()==57 and npc.get_character_skeleton().get_bone_count()==57,"both original rigs preserved")
	var outcomes:Array[String]=[]
	c.finished.connect(func(res):outcomes.append(res))
	check(not c.attack(),"no attack before contract confrontation")
	check(c.begin() and c.owns_actor(),"begin clear nearby confrontation")
	c.block(true);await advance(c,12)
	check(c.is_blocking() and c.motion_locked() and g.hero_controller.get_current_state()==&"Block" and c.stamina<100.,"real Block consumes stamina")
	check(not c.attack(),"block prevents attack stacking")
	c.block(false);await advance(c,1)
	check(not c.motion_locked(),"release block restores movement")
	# Place an actual solid barrier after begin; active attack cannot hit through it.
	var wall:=box(g,Vector3(0,1.10,-.31),Vector3(1,.80,.08))
	await physics_frame
	check(c.attack(),"attempt with wall plays animation")
	await advance(c,60)
	check(c.health==100 and c.hits==0 and not c.motion_locked(),"wall blocks actual attack; no hit")
	wall.queue_free();await process_frame
	# Target beyond physical reach. It may withdraw further; no fabricated hit.
	a.position.z=-1.05
	await physics_frame
	check(c.attack(),"out of range swing still animated")
	await advance(c,60)
	check(c.health==100 and c.hits==0,"miss beyond physical hand contact")
	# Three actual authored attacks; test repositions between attempts to mimic
	# separately controlled movement, never in the combat module itself.
	for n in range(3):
		pose_at(a,g.hero_controller,-.59)
		await physics_frame
		await advance(c,40)
		# Need to begin after the test controlled placement, not after NPC walk.
		pose_at(a,g.hero_controller,-.57)
		a.rotation.y=PI;c._hesitation=.9
		await physics_frame
		check(c.attack(),"actual attack accepted "+str(n))
		check(not c.attack(),"single action cannot stack "+str(n))
		await advance(c,26)
		print("HIT_SAMPLE ",n," health=",c.health," hits=",c.hits," pose=",npc.get_current_clip()," phase=",g.hero_controller.get_current_state()," palm=",c._palm()," actor=",a.position)
		check(c.hits==n+1 and c.health==maxi(0,100-34*(n+1)),"actual hand contact damage "+str(n))
		check(npc.get_current_clip()==&"React","actual NPC React animation "+str(n))
		await advance(c,70)
		check(c.hits==n+1,"one damage event per clip "+str(n))
	check(outcomes==["defeated"] and a.visible and bool(a.get_meta("ink_combat_defeated",false)),"actual accumulated damage only then defeat event, actor remains visible")
	check(not c.attack() and not c.begin(),"cannot duplicate defeat or reward")
	# A fresh instance demonstrates real withdrawal and obstacle handling.
	a.remove_meta("ink_combat_defeated");pose_at(a,g.hero_controller,-.64)
	await physics_frame
	var d:=Combat.new();check(d.configure(g,a) and d.begin(),"fresh independent confrontation")
	var back:=box(g,Vector3(0,.9,-1.02),Vector3(2,1.8,.12))
	await physics_frame
	await advance(d,120)
	check(a.position.z>-.74 and a.position.is_finite(),"real wall blocks withdrawal along Z")
	check(a.position.distance_to(Vector3(0,.02,-.64))>.01 or npc.get_current_clip()==&"Idle_Breathing","withdrawal obeys geometry, may move laterally")
	var interrupted:Array[String]=[];d.finished.connect(func(res):interrupted.append(res));d.cancel()
	check(interrupted==["interrupted"] and not d.owns_actor() and not d.motion_locked(),"cancel restores ownership without defeat")
	g.queue_free();await process_frame
	print("INK_COMBAT_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
