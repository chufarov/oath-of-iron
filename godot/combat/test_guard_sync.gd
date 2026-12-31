extends SceneTree
const BladeContact=preload("res://combat/blade_contact.gd")
const Weapon=preload("res://combat/duel_weapon.gd")
const DuelAnimations=preload("res://combat/duel_animation.gd")
var world:Node3D
var hero:Node3D
var guard:Node3D
var hbody:CharacterBody3D
var gbody:StaticBody3D
var hw:Node3D
var gw:Node3D
var checks:=0
var failures:=0
var times:Array[float]=[]
var sample_substeps:=20
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;push_error(label)
func capsule(body:PhysicsBody3D,radius:float):
	var c:=CollisionShape3D.new();var sh:=CapsuleShape3D.new();sh.radius=radius;sh.height=1.70;c.shape=sh;c.position.y=.86;body.add_child(c)
func setup(lod_h:int,lod_g:int)->bool:
	world=Node3D.new();root.add_child(world)
	hbody=CharacterBody3D.new();world.add_child(hbody);hbody.collision_layer=1;hbody.collision_mask=0;capsule(hbody,.32)
	gbody=StaticBody3D.new();world.add_child(gbody);gbody.collision_layer=2;gbody.collision_mask=0;capsule(gbody,.24)
	hero=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	hero.initial_lod=lod_h;world.add_child(hero)
	hero.set_first_person(lod_h%2==1)
	guard=(load("res://assets/characters/citizens/Guard.tscn") as PackedScene).instantiate()
	guard.initial_lod=lod_g;world.add_child(guard)
	for row in [[hero,"hero"],[guard,"guard"]]:
		var c:Node3D=row[0]
		var rig:Skeleton3D=c.get_character_skeleton()
		var p:AnimationPlayer=c.get_animation_player()
		if not DuelAnimations.install(p,rig,row[1]):
			var raw:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://combat/duel_animations.json"))
			for name_ in raw.bones:
				if rig.find_bone(name_)<0:print("ACTUAL_MISSING ",name_," alias=",rig.find_bone(StringName(name_+"_2")))
			print("INSTALL_FAIL ",row[1]," lod ",c.get_current_lod()," trackroot=",p.root_node," valid=",is_instance_valid(p.get_node_or_null(p.root_node)))
			return false
		c.get_node("AnimationTree").active=false;c.set_process(false)
		p.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var blade:=Weapon.new();world.add_child(blade)
		if not blade.setup(rig,DuelAnimations.grip_transform(row[1])):return false
		if row[1]=="hero":hw=blade
		else:gw=blade
	return true
func pose(c:Node3D,name_:String,phase:float):
	var p:AnimationPlayer=c.get_animation_player()
	var clip:="duel/"+name_
	if p.current_animation!=clip:p.play(clip,0.0)
	p.seek(clampf(phase*p.get_animation(clip).length,0.,p.get_animation(clip).length-.001),true)
func trial(side:String,clip:String,distance:float,defending:bool)->Dictionary:
	hero.global_position=Vector3.ZERO;hbody.global_position=Vector3.ZERO;hero.rotation.y=0.
	guard.global_position=Vector3(0,0,-distance);gbody.global_position=guard.global_position;guard.rotation.y=PI
	var ac:Node3D=hero if side=="hero" else guard
	var dc:Node3D=guard if side=="hero" else hero
	var aw:Node3D=hw if side=="hero" else gw
	var dw:Node3D=gw if side=="hero" else hw
	var target:CollisionObject3D=gbody if side=="hero" else hbody
	var own:CollisionObject3D=hbody if side=="hero" else gbody
	pose(dc,"Guard",.65 if defending else .15)
	dw.sync(defending)
	aw.sync(false)
	await physics_frame
	await physics_frame
	if defending and distance==1.10:print("GUARD_MARKERS ",side," ",dw.points()," layer=",dw.guard_body.collision_layer," guard_transform=",dw.guard_body.global_transform)
	var prev:Array[Vector3]=[]
	var blade:=BladeContact.new();blade.begin_swing(1)
	var result:Dictionary={"kind":"none"}
	var max_delta:=0.
	var max_toward:=0.
	var min_y:=INF;var max_y:=-INF
	# Match controller's phase mapping: 13 windup ticks, 5 active ticks.
	# First active sample sees the prior windup sample at phase 12/13*0.34.
	for i in range(sample_substeps+1):
		var phase:=lerpf(.34,.62,float(i)/float(sample_substeps))
		pose(ac,clip,phase)
		aw.sync(false)
		var points:Array[Vector3]=aw.points()
		for point in points:
			min_y=minf(min_y,point.y);max_y=maxf(max_y,point.y)
			max_toward=maxf(max_toward,-point.z if side=="hero" else point.z+distance)
		if i>0:
			max_delta=maxf(max_delta,maxf(prev[0].distance_to(points[0]),prev[1].distance_to(points[1])))
			var begin:=Time.get_ticks_usec()
			var guards:Array[CollisionObject3D]=[dw.guard_body]
			var exclude:Array[RID]=[own.get_rid(),aw.guard_body.get_rid()]
			result=blade.sweep(world.get_world_3d().direct_space_state,prev[0],prev[1],points[0],points[1],target,guards,exclude,7,1./240.,.018,ac.global_position+Vector3.UP*.95)
			times.append(float(Time.get_ticks_usec()-begin))
			if result.kind!="none":result["phase"]=phase;break
		prev=points
		if i%4==0:await physics_frame
	return {"kind":result.kind,"phase":result.get("phase",-1.),"max_delta":max_delta,"max_toward":max_toward,"min_y":min_y,"max_y":max_y,"rid":result.get("rid",RID())}
func guard_overlap(point:Vector3)->bool:
	var q:=PhysicsShapeQueryParameters3D.new();var sh:=SphereShape3D.new();sh.radius=.01;q.shape=sh;q.transform=Transform3D(Basis.IDENTITY,point);q.collision_mask=4
	for row in world.get_world_3d().direct_space_state.intersect_shape(q,4):
		if row.collider==gw.guard_body:return true
	return false
func run():
	var good:bool=await setup(0,0)
	check(good,"actual root prop and imported rigs")
	if not good:quit(1);return
	guard.position=Vector3(0,0,-1.10);guard.rotation.y=PI
	pose(guard,"Guard",.65);gw.sync(true)
	await physics_frame;await physics_frame
	var old:Vector3=(gw.points()[0]+gw.points()[1])*.5
	check(guard_overlap(old),"original actual guard position intersects")
	guard.position.x+=1.2
	pose(guard,"Guard",.65);gw.sync(true)
	var now:Vector3=(gw.points()[0]+gw.points()[1])*.5
	var fresh:=guard_overlap(now);var stale:=guard_overlap(old)
	print("GUARD_SAME_FRAME new=",fresh," old=",stale," physics_error=",PhysicsServer3D.body_get_state(gw.guard_body.get_rid(),PhysicsServer3D.BODY_STATE_TRANSFORM).origin.distance_to(gw.guard_body.global_transform.origin))
	check(fresh and not stale,"guard visual transform and physics query synchronized same tick")
	gw.sync(false)
	check(not guard_overlap(now),"guard disables physically same tick")
	gw.sync(true)
	check(guard_overlap(now),"guard enables physically same tick")
	world.queue_free();await process_frame
	print("GUARD_SYNC_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
