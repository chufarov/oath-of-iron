extends SceneTree
const Secondary=preload("res://physics/secondary_motion.gd")
var checks:=0
var failed:=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:failed+=1;printerr("SECONDARY_FAIL ",label)
func _initialize():call_deferred("run")
func run():
	check((Secondary.correction(Vector2(.07,.025))*Secondary.PIVOT).distance_to(Secondary.PIVOT)<.000001,"fixed real attachment pivot")
	var body:=CharacterBody3D.new();root.add_child(body)
	var col:=CollisionShape3D.new()
	var cap:=CapsuleShape3D.new();cap.radius=.32;cap.height=1.70
	col.shape=cap;col.position.y=.87;body.add_child(col)
	var hero:Node3D=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	root.add_child(hero)
	hero.bind_movement_body(body)
	var secondary:=Secondary.new()
	check(secondary.setup(hero,body),"actual skin binding")
	var results:Array[Vector2]=[]
	for hz in [30,60,120]:
		secondary.reset()
		for i in range(hz):secondary._integrate(Vector2(.07,.025),1./hz)
		results.append(secondary.angle)
		for i in range(hz*2):secondary._integrate(Vector2.ZERO,1./hz)
		check(secondary.angle.length()<.001,"spring settles "+str(hz))
	check(results[0].distance_to(results[1])<.00001 and results[0].distance_to(results[2])<.00001,"fixed-step rate independence")
	for lod in range(4):
		check(hero.set_lod(lod),"actual LOD "+str(lod))
		await physics_frame
		check(secondary.is_bound() and secondary.local_skin!=secondary.original_skin,"local skin "+str(lod))
		if not secondary.is_bound():continue
		var grounded_id=hero.get_grounding_modifier()
		var cord:MeshInstance3D=hero.get_mesh_slots()[&"PouchCord"]
		var cord_skin:Skin=cord.skin
		var hit:=false
		for i in range(30):
			await physics_frame
			var speed:=minf(float(i)*.07,1.5)
			var vel:=Vector3(0,0,-speed)
			body.position+=vel/60.
			hero.position=body.position
			hero.update_motion(Vector2(0.,speed),1./60.,false,true,0.)
			secondary.tick(1./60.,vel,0.,true)
			if secondary.applied_angle.length()>.002:
				hit=true
				check(secondary.local_skin.get_bind_pose(secondary.bind)!=secondary.original_bind,"changed actual bind "+str(lod))
				break
		check(hit,"actual nonzero motion "+str(lod))
		check(secondary.original_skin.get_bind_pose(secondary.bind).is_equal_approx(secondary.original_bind),"original unchanged "+str(lod))
		check(hero.get_character_skeleton().get_bone_count()==57 and hero.get_grounding_modifier()==grounded_id,"rig intact "+str(lod))
		check(cord.skin==cord_skin and secondary._fits_capsule(secondary.local_skin.get_bind_pose(secondary.bind)),"cord and capsule untouched "+str(lod))
		cap.radius=.10
		secondary.reset()
		var old_blocked:=secondary.blocked_samples
		for i in range(20):secondary.tick(1./60.,Vector3(-float(i)*.2,0.,0.),0.,true)
		check(secondary.applied_angle==Vector2.ZERO and secondary.blocked_samples>old_blocked,"actual narrowed capsule rejects motion "+str(lod))
		cap.radius=.32
		secondary.reset()
		check(secondary.local_skin.get_bind_pose(secondary.bind).is_equal_approx(secondary.original_bind),"reset "+str(lod))
	print("SECONDARY_RESULT ",checks-failed,"/",checks," blocked=",secondary.blocked_samples," spring=",results)
	body.queue_free();hero.queue_free();await process_frame
	quit(0 if failed==0 else 1)
