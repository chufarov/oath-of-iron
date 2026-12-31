extends SceneTree
const IK = preload("res://assets/characters/hero/foot_grounding.gd")
var sk: Skeleton3D
var ik: SkeletonModifier3D
var actor: CharacterBody3D
var fails: int
func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond: fails += 1
func _initialize() -> void:
	call_deferred("_run")
func find_sk(node: Node) -> Skeleton3D:
	if node is Skeleton3D: return node
	for child in node.get_children():
		var found := find_sk(child)
		if found: return found
	return null
func _run() -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var args := OS.get_cmdline_user_args()
	var rig_path: String = args[0] if not args.is_empty() else "res://assets/characters/hero/Hero.glb"
	var err := doc.append_from_file(rig_path,state)
	check(err == OK,"real exported rig loaded")
	var hero := doc.generate_scene(state)
	actor = CharacterBody3D.new()
	root.add_child(actor)
	actor.add_child(hero)
	sk = find_sk(hero)
	check(sk != null and sk.get_bone_count() == 57,"real 57-joint rig")
	print("skeleton transform ",sk.global_transform)
	print("root ",sk.get_bone_global_pose(sk.find_bone("Root")))
	print("rest ankle ",sk.get_bone_global_rest(sk.find_bone("LeftFoot")))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size=Vector3(1,1,1)
	shape.shape=box
	shape.position.y=0.25
	actor.add_child(shape)
	var floorbody := StaticBody3D.new()
	root.add_child(floorbody)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size=Vector3(4,0.2,4)
	floor_shape.shape=floor_box
	floorbody.add_child(floor_shape)
	floorbody.position.y=-0.1
	ik = IK.new()
	ik.collision_owner=actor
	sk.add_child(ik)
	# Manual solver invocation in physics tick with engine's own modifier
	# callback disabled, allowing inspection of nonpersistent posed joints.
	ik.active=false
	await physics_frame
	await physics_frame
	for i in range(10):
		sk.reset_bone_poses()
		ik.set_locomotion("Idle",0.0,true,2,0)
		ik._process_modification_with_delta(1.0/60)
	var lf := sk.find_bone("LeftFoot")
	var lu := sk.find_bone("LeftUpperLeg")
	var ll := sk.find_bone("LeftLowerLeg")
	var ankle_world := sk.to_global(sk.get_bone_global_pose(lf).origin)
	print("ankle ",ankle_world," weights ",ik._feet[0].weight, " target ",ik._feet[0].last_target)
	check(ik.ray_count == 2 and ik.solved_count==2,"two physical rays and solves")
	check(absf(ankle_world.y-ik._feet[0].last_target.y)<0.02,"ankle approaches calibrated sole plane, self collider excluded")
	check(ik._feet[0].locked,"stance contact locked")
	var rest_length: float=sk.get_bone_global_rest(lu).origin.distance_to(sk.get_bone_global_rest(ll).origin)
	var real_length: float=sk.get_bone_global_pose(lu).origin.distance_to(sk.get_bone_global_pose(ll).origin)
	check(absf(rest_length-real_length)<0.0001,"upper leg length preserved")
	var anchor: Vector3=ik._feet[0].anchor
	actor.position.z+=0.1
	sk.reset_bone_poses()
	ik._process_modification_with_delta(1.0/60)
	check(ik._feet[0].anchor.distance_to(anchor)<0.001,"world stance remains locked during body motion")
	ik.set_locomotion("Walk",0.85,true)
	sk.reset_bone_poses()
	ik._process_modification_with_delta(1.0/60)
	check(not ik._feet[0].locked and ik.ray_count==1,"left swing releases and does not probe")
	ik.set_locomotion("Strafe_Right",0.2,true)
	for i in range(10):
		sk.reset_bone_poses()
		ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==1 and ik._feet[0].locked,"directional explicit stance")
	actor.position.x += 0.055
	sk.reset_bone_poses()
	ik._process_modification_with_delta(1.0/60)
	var strafe_target: Vector3 = ik._feet[0].last_target
	var strafe_ankle: Vector3 = sk.to_global(sk.get_bone_global_pose(lf).origin)
	check(strafe_target.distance_to(strafe_ankle)<0.02,"lateral displacement corrected without foot slide")
	ik.set_locomotion("Directional",-1.0,true)
	sk.reset_bone_poses()
	ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==2,"directional blended-pose fallback")
	ik.set_locomotion("Attack",0.2,true)
	sk.reset_bone_poses()
	ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==0 and ik.solved_count==0,"combat bypass")
	ik.set_locomotion("Idle",0.0,false)
	ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==0 and ik.solved_count==0,"airborne bypass")
	ik.set_locomotion("Idle",0.0,true,0)
	ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==0 and ik.solved_count==0,"low quality bypass")
	ik.set_locomotion("Idle",0.0,true,3,100.0)
	ik._process_modification_with_delta(1.0/60)
	check(ik.ray_count==0 and ik.solved_count==0,"distance bypass")
	floorbody.rotation.z=deg_to_rad(15)
	await physics_frame
	await physics_frame
	for i in range(25):
		sk.reset_bone_poses()
		ik.set_locomotion("Idle",0.0,true,2)
		ik._process_modification_with_delta(1.0/60)
	var n: Vector3=ik._feet[0].last_normal
	var local_up:=sk.global_basis.inverse()*Vector3.UP
	var rest_up:=sk.get_bone_global_rest(lf).basis.inverse()*local_up
	var sole_up: Vector3=(sk.global_basis*sk.get_bone_global_pose(lf).basis*rest_up).normalized()
	print("sole normal ",sole_up, " collision normal ",n)
	check(n.dot(sole_up)>0.99 and absf(n.x)>0.1,"slope alignment physical normal")
	ik.reset_contacts()
	check(not ik._feet[0].locked and ik._feet[0].weight==0,"LOD / teleport explicit reset")
	# Verify the actual Godot SkeletonModifier physics callback, not just
	# the solver function. The modification result is temporary by design.
	sk.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	ik.active=true
	var callback_seen: Array[bool] = [false]
	ik.modification_processed.connect(func(): callback_seen[0] = ik.solved_count > 0)
	await physics_frame
	await physics_frame
	await physics_frame
	check(callback_seen[0],"engine SkeletonModifier3D physics callback running")
	quit(fails)
