extends SceneTree
const Grip=preload("res://interaction/hand_grip.gd")
const IK=preload("res://interaction/arm_ik.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _initialize():
	call_deferred("run")
func run():
	var actor:=Node3D.new()
	root.add_child(actor)
	var hero:Node3D=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	actor.add_child(hero)
	hero.set_process(false)
	var grip:=Grip.new()
	check(grip.configure(hero),"configure actual hero")
	var target:=Transform3D(Basis(Vector3.UP,-.51),Vector3(-1.92,.885,7.94))
	hero.global_position=Vector3(-1.40,0,7.762)
	hero.rotation.y=PI/2
	await physics_frame
	await physics_frame
	check(grip.can_reach(target),"real tabletop x=-1.92 from body x=-1.40, yaw=-.51 reachable")
	var unreachable:=target;unreachable.origin.x=-2.9
	check(not grip.request_grab(unreachable),"reject impossible arm extension")
	var floor_prop:=target;floor_prop.origin.y=.03
	check(not grip.request_grab(floor_prop),"reject unsupported ground pickup")
	var upside:=target;upside.basis=Basis(Vector3.RIGHT,PI)
	check(not grip.request_grab(upside),"reject inverted mug")
	check(grip.request_grab(target),"begin actual waist-high grasp")
	var stable_holder:=grip.get_holder_node()
	var solved:=false
	for i in range(90):
		await physics_frame
		grip.update(1.0/60)
		if grip.reach_complete(.025):solved=true
	check(solved and grip.has_valid_pose(),"actual physics modifier reaches table grip")
	var reached:=grip.get_holder_transform()
	print("REACH ERROR m=",reached.origin.distance_to(target.origin))
	check(reached.origin.distance_to(target.origin)<.025,"no initial prop teleport beyond .025m")
	check(grip.hold(),"take upright carry after reach")
	for i in range(70):
		await physics_frame
		grip.update(1.0/60)
	check(grip.is_holding() and grip.has_valid_pose(),"actual standing carry remains solved")
	for lod in range(4):
		check(hero.set_lod(lod),"actual hero LOD "+str(lod))
		grip.update(.016)
		for i in range(35):
			await physics_frame
			grip.update(1.0/60)
		var rig:Skeleton3D=hero.get_character_skeleton()
		var finite:=true
		for i in range(rig.get_bone_count()):finite=finite and rig.get_bone_global_pose(i).is_finite()
		check(rig.get_bone_count()==57 and finite,"all 57 bones finite LOD "+str(lod))
		check(grip.get_holder_node()==stable_holder and grip.has_valid_pose(),"persistent holder and valid rebind LOD "+str(lod))
		var carried:=grip.get_holder_transform()
		check(carried.basis.y.dot(Vector3.UP)>.98,"upright tankard in carry LOD "+str(lod))
		for fp in [true,false]:
			hero.set_first_person(fp)
			await physics_frame
			grip.update(.016)
			check(grip.has_valid_pose() and grip.get_holder_transform().is_finite(),"FP/TP grip LOD "+str(lod)+" "+str(fp))
	# Actual CharacterBody + original locomotion/FootGrounding and hand
	# modifier run together with all preserved model tracks during a walk.
	hero.set_lod(0)
	var floor_body:=StaticBody3D.new()
	root.add_child(floor_body)
	var floor_collision:=CollisionShape3D.new()
	var floor_shape:=BoxShape3D.new()
	floor_shape.size=Vector3(30,1,30)
	floor_collision.shape=floor_shape
	floor_body.add_child(floor_collision)
	floor_body.position.y=-.5
	var body:=CharacterBody3D.new()
	root.add_child(body)
	body.global_position=hero.global_position+Vector3.UP*.03
	var body_collider:=CollisionShape3D.new()
	var capsule:=CapsuleShape3D.new()
	capsule.radius=.32;capsule.height=1.70
	body_collider.shape=capsule
	body_collider.position.y=.87
	body.add_child(body_collider)
	body.floor_snap_length=.23
	hero.bind_movement_body(body,2)
	var walking_valid:=0
	var ground_solves:=0
	for i in range(90):
		await physics_frame
		body.velocity=Vector3(-1.55,-.28,0) if i>=15 else Vector3(0,-.28,0)
		body.move_and_slide()
		hero.global_position=body.global_position
		var actual:=body.get_real_velocity()
		var local:=actual.rotated(Vector3.UP,-hero.rotation.y)
		hero.update_motion(Vector2(local.x,-local.z),1.0/60,false,body.is_on_floor(),0.0)
		grip.update(1.0/60)
		if i>=30 and grip.has_valid_pose() and grip.get_holder_transform().basis.y.dot(Vector3.UP)>.98:walking_valid+=1
		if hero.get_grounding_modifier().solved_count>0:ground_solves+=1
	check(walking_valid>=56,"real walk + arm target stays valid and upright")
	check(ground_solves>0 and body.is_on_floor(),"existing FootGrounding still solves concurrently")
	# Reset only the test body for the original table placement test.
	body.global_position=Vector3(-1.4,0,7.762)
	body.velocity=Vector3.ZERO
	hero.global_position=body.global_position
	hero.reset_contacts()
	for i in range(40):
		await physics_frame
		body.velocity=Vector3(0,-.28,0)
		body.move_and_slide()
		hero.global_position=body.global_position
		hero.update_motion(Vector2.ZERO,1.0/60,false,body.is_on_floor(),0.0)
		grip.update(1.0/60)
	body.queue_free()
	floor_body.queue_free()
	# Existing user garment option is preserved while holding.
	check(hero.set_gloves(true),"equip actual gloves")
	await physics_frame
	grip.update(.016)
	check(grip.is_holding() and grip.has_valid_pose(),"glove grip variant carries calibrated same mug")
	hero.set_gloves(false)
	check(grip.request_grab(target),"same supported surface reach to place")
	for i in range(80):
		await physics_frame
		grip.update(1.0/60)
	check(grip.reach_complete(.025),"real supported target reached again")
	grip.release()
	for i in range(30):
		await physics_frame
		grip.update(1.0/60)
	check(not grip.is_holding() and not grip.has_valid_pose() and grip.get_weight()<.001,"release fades back to authored animation")
	check(hero.get_character_skeleton().get_bone_count()==57,"no rig changes after release")
	# Analytic solver invariant exact segment lengths, no stretching.
	var a:=Vector3.ZERO;var b:=Vector3(.1,-.2,0);var c:=Vector3(.15,-.3,-.17)
	var solved_chain:=IK.solve(a,b,c,Vector3(.25,-.2,-.18),Vector3.RIGHT)
	check(not solved_chain.is_empty() and absf(a.distance_to(solved_chain.elbow)-a.distance_to(b))<.00001 and absf(solved_chain.elbow.distance_to(solved_chain.wrist)-b.distance_to(c))<.00001,"analytical segment lengths invariant")
	grip.reset()
	actor.queue_free()
	await process_frame
	print("HAND_GRIP_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
