extends SceneTree
const BladeContact=preload("res://combat/blade_contact.gd")
var checks:=0
var failures:=0
var world:Node3D
var target:PhysicsBody3D
var guard:StaticBody3D
var wall:StaticBody3D
var other:StaticBody3D
var attacker:CharacterBody3D
var query:=BladeContact.new()
var excludes:Array[RID]=[]
var mask:=1|2|256
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;push_error(label)
func box(at:Vector3,size:Vector3,layer:int,as_character:=false)->PhysicsBody3D:
	var b:PhysicsBody3D=CharacterBody3D.new() if as_character else StaticBody3D.new()
	world.add_child(b);b.position=at;b.collision_layer=layer;b.collision_mask=0
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=size;c.shape=sh;b.add_child(c)
	return b
func set_positions(t:Vector3,g=Vector3(10,0,0),w=Vector3(11,0,0),o=Vector3(12,0,0)):
	target.position=t;guard.position=g;wall.position=w;other.position=o
	await physics_frame
	await physics_frame
func trace(x0:float,x1:float,z:=0.,origin:=Vector3.INF,dt:=1./60.)->Dictionary:
	return query.query(world.get_world_3d().direct_space_state,Vector3(x0,.5,z),Vector3(x0,1.5,z),Vector3(x1,.5,z),Vector3(x1,1.5,z),target,[guard],excludes,mask,dt,.018,origin)
func run():
	world=Node3D.new();root.add_child(world)
	target=box(Vector3(.10,1.,0),Vector3(.09,.4,.10),2)
	guard=box(Vector3(10,1.,0),Vector3(.035,.55,.18),256)
	wall=box(Vector3(11,1.,0),Vector3(.025,.80,.50),1)
	other=box(Vector3(12,1.,0),Vector3(.045,.6,.30),2)
	attacker=box(Vector3(-.25,1.,0),Vector3(.11,.45,.10),1,true)
	excludes=[attacker.get_rid()]
	await physics_frame
	await physics_frame
	var r:=trace(-.35,.35)
	print("DIRECT ",r)
	check(r.kind=="body" and r.rid==target.get_rid() and r.fraction>.35 and r.fraction<.8,"continuous moving blade contacts actual target body between sampled poses")
	check(r.point.is_finite(),"actual surface point returned")
	r=trace(-.35,.35,.15)
	check(r.kind=="none","distance miss despite broad movement")
	await set_positions(Vector3(.1,1.,0),Vector3(10,1.,0),Vector3(-.10,1.,0))
	r=trace(-.35,.35)
	print("WALL_FIRST ",r)
	check(r.kind=="blocked" and r.rid==wall.get_rid() and r.fraction<.5,"actual wall first suppresses body")
	await set_positions(Vector3(-.10,1.,0),Vector3(10,1.,0),Vector3(.15,1.,0))
	r=trace(-.35,.35)
	check(r.kind=="body" and r.rid==target.get_rid() and r.fraction<.5,"actual nearer target first; later wall not misclassified")
	await set_positions(Vector3(.10,1.,0),Vector3(-.10,1.,0))
	r=trace(-.35,.35)
	print("GUARD_FIRST ",r)
	check(r.kind=="guard" and r.rid==guard.get_rid(),"actual earlier guard collider wins")
	await set_positions(Vector3(-.10,1.,0),Vector3(.10,1.,0))
	r=trace(-.35,.35)
	check(r.kind=="body","guard later does not retrospectively block earlier contact")
	await set_positions(Vector3(.10,1.,0),Vector3(.10,1.,0))
	r=trace(.10,.10)
	check(r.kind=="guard" and r.rid==guard.get_rid(),"simultaneous initial body+guard overlap prioritizes guard")
	await set_positions(Vector3(.10,1.,0),Vector3(.10,1.,0),Vector3(.10,1.,0))
	r=trace(.10,.10)
	check(r.kind=="blocked" and r.rid==wall.get_rid(),"simultaneous wall+guard+body fails closed to wall")
	await set_positions(Vector3(.10,1.,0),Vector3(10,1.,0),Vector3(11,1.,0),Vector3(-.1,1.,0))
	r=trace(-.35,.35)
	check(r.kind=="blocked" and r.rid==other.get_rid(),"non-target body blocks, never grants target contact")
	await set_positions(Vector3(.10,1.,0),Vector3(10,1.,0),Vector3(-.10,1.,0))
	r=trace(.10,.10,0.,Vector3(-.35,1.,0))
	check(r.kind=="blocked" and r.rid==wall.get_rid(),"actual source ray prevents blade already behind wall scoring")
	await set_positions(Vector3(.10,1.,0))
	check(query.begin_swing(10),"new swing token accepted")
	r=query.sweep(world.get_world_3d().direct_space_state,Vector3(-.35,.5,0),Vector3(-.35,1.5,0),Vector3(.35,.5,0),Vector3(.35,1.5,0),target,[guard],excludes,mask,1./60.)
	check(r.kind=="body" and query.resolved(),"one contact resolves swing")
	r=query.sweep(world.get_world_3d().direct_space_state,Vector3(-.35,.5,0),Vector3(-.35,1.5,0),Vector3(.35,.5,0),Vector3(.35,1.5,0),target,[guard],excludes,mask,1./60.)
	check(r.kind=="none" and not query.begin_swing(10) and not query.begin_swing(9),"repeat and older swing tokens never duplicate result")
	check(query.begin_swing(11),"higher token resets eligibility")
	query.cancel()
	check(query.resolved(),"cancel consumes pending swing")
	check(query.begin_swing(12),"fresh token before invalid frame")
	r=query.sweep(world.get_world_3d().direct_space_state,Vector3(-1.,.5,0),Vector3(-1.,1.5,0),Vector3(1.,.5,0),Vector3(1.,1.5,0),target,[guard],excludes,mask,1./60.)
	check(r.kind=="invalid" and query.resolved(),"discontinuous active swing fails closed and cannot hit next frame")
	r=trace(-1.0,1.0)
	check(r.kind=="invalid","teleport-sized pose discontinuity rejected")
	r=trace(-.35,.35,0.,Vector3.INF,.2)
	check(r.kind=="invalid","invalid frame delta rejected")
	# Rotational crossing: base remains fixed but tip sweeps sideways;
	# endpoints individually miss, interior time contact must count.
	await set_positions(Vector3(0,1.38,0))
	r=query.query(world.get_world_3d().direct_space_state,Vector3(0,.5,0),Vector3(-.20,1.5,0),Vector3(0,.5,0),Vector3(.20,1.5,0),target,[guard],excludes,mask,1./60.)
	print("ROTATION ",r)
	check(r.kind=="body" and r.fraction>0. and r.fraction<1. and r.rotational_slack<=.00101,"continuous rotation catches middle-time contact; bounded inflation")
	# Rates use identical physical trajectory with different sampling; each
	# contact timestamp must agree within solver tolerance, not whole frames.
	await set_positions(Vector3(.10,1.,0))
	var timestamps:Array[float]=[]
	var times:Array[float]=[]
	for hz in [30,60,90,120,144]:
		var steps:=ceili(.2*float(hz))
		var elapsed:=0.0
		var found:=false
		for i in range(steps):
			var t0:=float(i)/steps
			var t1:=float(i+1)/steps
			var start:=Time.get_ticks_usec()
			r=trace(lerpf(-.35,.35,t0),lerpf(-.35,.35,t1),0.,Vector3.INF,.2/steps)
			times.append(float(Time.get_ticks_usec()-start))
			if r.kind=="body":
				timestamps.append(lerpf(t0,t1,r.fraction)*.2)
				found=true;break
		check(found,"actual contact at sampling rate "+str(hz))
	if timestamps.size()==5:
		check(timestamps.max()-timestamps.min()<.004,"mixed-rate physical contact time spread <4ms")
		print("CONTACT_TIMES ",timestamps)
	var avg:=0.0
	for us in times:avg+=us/maxf(1.,times.size())
	print("QUERY_BENCH count=",times.size()," mean_usec=",avg," max_usec=",times.max())
	# Actual rotating-case cost (100 identical queries, no fake FPS claim).
	var begin:=Time.get_ticks_usec()
	for i in range(100):
		query.query(world.get_world_3d().direct_space_state,Vector3(0,.5,0),Vector3(-.20,1.5,0),Vector3(0,.5,0),Vector3(.20,1.5,0),target,[guard],excludes,mask,1./60.)
	print("ROTATION_BENCH mean_usec=",float(Time.get_ticks_usec()-begin)/100.)
	# Rotation-only mixed-rate path, identical continuous endpoint motion.
	await set_positions(Vector3(0,1.38,0))
	var rot_times:Array[float]=[]
	for hz in [30,60,90,120,144]:
		var steps:=ceili(.2*float(hz))
		var found:=false
		for i in range(steps):
			var t0:=float(i)/steps;var t1:=float(i+1)/steps
			var a0:=Vector3(lerpf(-.20,.20,t0),1.5,0)
			var a1:=Vector3(lerpf(-.20,.20,t1),1.5,0)
			r=query.query(world.get_world_3d().direct_space_state,Vector3(0,.5,0),a0,Vector3(0,.5,0),a1,target,[guard],excludes,mask,.2/steps)
			if r.kind=="body":rot_times.append(lerpf(t0,t1,r.fraction)*.2);found=true;break
		check(found,"rotating contact at sampling rate "+str(hz))
	if rot_times.size()==5:
		check(rot_times.max()-rot_times.min()<.004,"mixed-rate rotating contact timing <4ms")
		print("ROTATION_TIMES ",rot_times)
	await set_positions(Vector3(5,1.38,0))
	var broad_begin:=Time.get_ticks_usec()
	var miss_ok:=true
	for i in range(100):
		r=query.query(world.get_world_3d().direct_space_state,Vector3(0,.5,0),Vector3(-.20,1.5,0),Vector3(0,.5,0),Vector3(.20,1.5,0),target,[guard],excludes,mask,1./60.)
		miss_ok=miss_ok and r.kind=="none" and r.substeps==0
	check(miss_ok,"complete envelope rejects distant rotation without narrow substeps")
	print("ROTATION_MISS_BENCH mean_usec=",float(Time.get_ticks_usec()-broad_begin)/100.)
	# Real moving CharacterBody3D target (hero in reciprocal game encounter).
	var prior_target:=target;prior_target.position.x=8.
	target=box(Vector3(.10,1.,0),Vector3(.09,.4,.10),2,true)
	await physics_frame;await physics_frame
	r=trace(-.35,.35)
	check(r.kind=="body" and r.collider==target and r.rid==target.get_rid(),"actual CharacterBody3D target and returned collider")
	(target as CharacterBody3D).move_and_collide(Vector3(0,0,.4))
	await physics_frame;await physics_frame
	r=trace(-.35,.35)
	check(r.kind=="none","moved target's current actual physics pose is authoritative")
	world.queue_free();await process_frame
	print("BLADE_CONTACT_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
