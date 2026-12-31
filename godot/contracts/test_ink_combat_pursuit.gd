extends SceneTree
const Combat=preload("res://contracts/ink_combat.gd")
class Harness extends Node3D:
	var hero:CharacterBody3D
	var hero_controller:Node3D
func _initialize():call_deferred("run")
func run_trial(lod:int)->bool:
	var g:=Harness.new();root.add_child(g)
	var floor:=StaticBody3D.new();g.add_child(floor);floor.position.y=-.5
	var fc:=CollisionShape3D.new();var fs:=BoxShape3D.new();fs.size=Vector3(10,1,10);fc.shape=fs;floor.add_child(fc)
	g.hero=CharacterBody3D.new();g.add_child(g.hero);g.hero.collision_mask=3
	var pcol:=CollisionShape3D.new();var pshape:=CapsuleShape3D.new();pshape.radius=.32;pshape.height=1.70;pcol.shape=pshape;pcol.position.y=.87;g.hero.add_child(pcol)
	g.hero_controller=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	g.hero_controller.initial_lod=lod
	g.add_child(g.hero_controller);g.hero_controller.bind_movement_body(g.hero,2)
	g.hero_controller.set_first_person(lod%2==1)
	var a:=Node3D.new();g.add_child(a);a.position=Vector3(0,.02,-1.30);a.rotation.y=PI
	var npc=(load("res://assets/characters/citizens/Porter.tscn") as PackedScene).instantiate()
	npc.initial_lod=mini(lod,2);a.add_child(npc);a.set_meta("innkeeper_controller",npc)
	var body:=StaticBody3D.new();a.add_child(body);body.position.y=.86;body.collision_layer=2
	var col:=CollisionShape3D.new();var sh:=CapsuleShape3D.new();sh.radius=.24;sh.height=1.70;col.shape=sh;body.add_child(col)
	for i in range(10):await physics_frame
	var c:=Combat.new()
	if not c.configure(g,a) or not c.begin():return false
	var outcomes:Array[String]=[];c.finished.connect(func(res):outcomes.append(res))
	var first:=true
	for i in range(650):
		await physics_frame
		var d:=a.global_position-g.hero.global_position;d.y=0.
		var wish:=Vector3.ZERO
		if not c.motion_locked() and d.length()>.585:wish=d.normalized()*1.25
		g.hero.velocity=wish+Vector3.DOWN*.3
		g.hero.move_and_slide()
		g.hero_controller.global_position=g.hero.global_position
		var measured:=Vector2(wish.x,-wish.z)
		g.hero_controller.update_motion(measured,1.0/60,false,g.hero.is_on_floor())
		# Actual collision-authoritative approach, no teleports after begin,
		# no mock damage and no test access to private combat timer.
		if not c.motion_locked() and wish.length()<.01 and c.health>0:
			g.hero.velocity.x=0;g.hero.velocity.z=0
			c.attack()
		c.tick(1.0/60)
		if not c.active:break
	var ok:=outcomes==["defeated"] and c.hits==3 and c.attempts<10 and c.health==0 and a.visible
	print("LIVE_LOD ",lod," fp=",g.hero_controller.is_first_person()," time_attempts=",c.attempts," hits=",c.hits," result=",outcomes," hero=",g.hero.global_position," actor=",a.global_position," stamina=",c.stamina," pass=",ok)
	g.queue_free();await process_frame
	return ok
func run():
	var passed:=0
	for lod in range(1):
		if await run_trial(lod):passed+=1
	print("LIVE_COMBAT_RESULT ",passed,"/1")
	quit(0 if passed==1 else 1)
