extends SceneTree
const Ragdoll=preload("res://physics/character_ragdoll.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _initialize():call_deferred("run")
func box(parent:Node3D,at:Vector3,size:Vector3,angle:=0.0)->StaticBody3D:
	var b:=StaticBody3D.new();parent.add_child(b);b.position=at;b.rotation.x=angle
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c);return b
func run():
	var world:=Node3D.new();root.add_child(world)
	box(world,Vector3(0,-.5,0),Vector3(20,1,20))
	var wall:=box(world,Vector3(0,1.3,-1.05),Vector3(8,2.6,.25))
	var b:=CharacterBody3D.new();world.add_child(b)
	var sh:=CapsuleShape3D.new();sh.radius=.32;sh.height=1.70
	var c:=CollisionShape3D.new();c.shape=sh;c.position.y=.87;b.add_child(c)
	var hero:Node3D=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	world.add_child(hero)
	hero.bind_movement_body(b,2)
	hero.set_first_person(true)
	var r:=Ragdoll.new()
	check(r.configure(hero,b) and r.segment_count()==18,"18 authored physical segments on actual rig")
	check(absf(r.total_mass()-79.1)<.01,"real mass budget 79.1kg")
	check(hero.get_character_skeleton().get_bone_count()==57,"all original 57 bones retained")
	print("PHYSICS_ENGINE_SETTING ",ProjectSettings.get_setting("physics/3d/physics_engine"))
	var hinges:=0
	var joints:=0
	var disabled:=true
	for pb in r._bones.values():
		if pb.joint_type!=PhysicalBone3D.JOINT_TYPE_NONE:joints+=1
		if pb.joint_type==PhysicalBone3D.JOINT_TYPE_HINGE and pb.get("joint_constraints/angular_limit_enabled"):hinges+=1
		disabled=disabled and pb.collision_layer==0 and pb.collision_mask==0 and not pb.is_simulating_physics()
	check(joints==17 and disabled and hinges==4,"17 constraints (4 limited hinges), all colliders inactive at rest")
	check(not r.activate(Vector3(0,0,-12),Vector3.ZERO),"reject unvalidated high speed event")
	check(not r.activate(Vector3.ZERO,Vector3(0,0,80)),"reject unvalidated high impulse")
	# Inspect the actual final SkeletonModifier pose, not just detached
	# physics nodes. Godot restores input poses after the modifier pipeline.
	var observed:Dictionary={"samples":0,"finite":true,"max_hips_error":0.0}
	var skeleton:Skeleton3D=hero.get_character_skeleton()
	var prior_sim_id:=0
	var max_gap:=0.0
	var peak_speed:=0.0
	var peak_angular:=0.0
	for scenario in range(3):
		# Forward wall impact, sideways free fall, then backward free fall.
		wall.position.x=0.0 if scenario==0 else 8.0
		b.global_position=Vector3(0,.04,0)
		b.velocity=Vector3.ZERO
		hero.position=b.position
		hero.rotation.y=0.0
		hero.reset_contacts()
		for i in range(12):
			await physics_frame
			b.velocity=Vector3(0,-.28,0);b.move_and_slide();hero.position=b.position
			hero.update_motion(Vector2.ZERO,1.0/60,false,b.is_on_floor(),0)
		var v:=Vector3(0,0,-1.7) if scenario==0 else (Vector3(1.25,0,0) if scenario==1 else Vector3(0,0,1.5))
		var impulse:=v.normalized()*12.0
		check(r.activate(v,impulse),"passive activation "+str(scenario))
		var sim_id:=r._sim.get_instance_id() if is_instance_valid(r._sim) else 0
		check(sim_id!=0 and sim_id!=prior_sim_id,"fresh simulator/joint lifetime "+str(scenario))
		prior_sim_id=sim_id
		r._sim.modification_processed.connect(func():
			if not r.is_active():return
			observed.samples+=1
			for i in range(skeleton.get_bone_count()):
				observed.finite=observed.finite and skeleton.get_bone_global_pose(i).is_finite()
			var actual_hips:=skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone(&"Hips")).origin)
			observed.max_hips_error=maxf(observed.max_hips_error,actual_hips.distance_to(r.get_hips_world())))
		check(not r.dispose(),"cannot dispose active simulation "+str(scenario))
		check(not r.apply_impulse(&"Chest",Vector3(1,0,0)),"event impulse budget cannot stack "+str(scenario))
		check(r.is_active() and b.collision_layer==0 and b.collision_mask==0 and not hero.animation_tree.active,"gameplay capsule/animator disabled only during fall "+str(scenario))
		var m:=r.metrics()
		var finite:=true
		var all_simulated:=true
		var gap:=0.0
		var speed:=0.0
		var angular:=0.0
		var lowest:=INF
		for i in range(300):
			await physics_frame
			m=r.metrics()
			finite=finite and m.finite
			all_simulated=all_simulated and m.simulated==18
			gap=maxf(gap,m.max_joint_anchor_gap)
			speed=maxf(speed,m.max_speed)
			if m.max_angular_speed>angular and m.max_angular_speed>80.0:
				for bone_name in r._bones:
					var pb:PhysicalBone3D=r._bones[bone_name]
					if pb.angular_velocity.length()>80.0:print("RAGDOLL_SPIKE scenario=",scenario," tick=",i," bone=",bone_name," angular=",pb.angular_velocity.length()," pos=",pb.global_position," linear=",pb.linear_velocity.length())
			angular=maxf(angular,m.max_angular_speed)
			lowest=minf(lowest,m.min_surface_y)
		max_gap=maxf(max_gap,gap)
		peak_speed=maxf(peak_speed,speed)
		peak_angular=maxf(peak_angular,angular)
		print("SCENARIO ",scenario," peak_gap=",gap," peak_speed=",speed," peak_angular=",angular," lowest_surface_y=",lowest," late=",m)
		check(finite and all_simulated,"actual all-18 constrained physics finite "+str(scenario))
		check(gap<.09 and speed<12.0 and angular<80.0,"no exploding or separating segments "+str(scenario))
		check(lowest>-.09 and m.hips.y<.45 and m.hips_displacement>.40,"actual floor contact and fall displacement "+str(scenario))
		check(m.max_speed<.7 and m.max_joint_anchor_gap<.025,"settled late without large drift "+str(scenario))
		if scenario==0:
			check(m.hips.z> -1.35,"wall prevents traversal")
			check(not r.stop_for_reset(Transform3D(Basis.IDENTITY,Vector3(0,.03,-1.05))),"occupied reset capsule rejected")
		var reset:=Transform3D(Basis.IDENTITY,Vector3(2,.05,2))
		check(r.stop_for_reset(reset),"explicit clear checkpoint reset "+str(scenario))
		check(not is_instance_valid(r._sim) and r.segment_count()==0,"old physics RIDs detached on reset "+str(scenario))
		check(not r.is_active() and hero.animation_tree.active and b.collision_layer==1 and b.collision_mask==1 and hero.is_first_person(),"normal animator/body/FP restored "+str(scenario))
		await physics_frame
		check(hero.global_position.distance_to(reset.origin)<.001 and b.global_position.distance_to(reset.origin)<.001,"no accidental body offset after reset "+str(scenario))
	print("ACTUAL_MODIFIER_POSE ",observed)
	check(observed.samples>100 and observed.finite and observed.max_hips_error<.04,"actual applied 57-bone skeleton pose follows simulated hips")
	check(r.dispose(),"inactive resource disposal")
	world.queue_free()
	await process_frame
	print("RAGDOLL_RESULT ",checks-failures,"/",checks," max_gap=",max_gap," peak_speed=",peak_speed," peak_angular=",peak_angular)
	quit(0 if failures==0 else 1)

