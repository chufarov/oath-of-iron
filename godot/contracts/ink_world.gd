extends RefCounted
const Citizens=preload("res://assets/characters/citizens/citizen_registry.gd")
var city:Node3D
var people:Dictionary={}
var routes:Dictionary={}
var probe:=CapsuleShape3D.new()
var query:=PhysicsShapeQueryParameters3D.new()
var escort:=false
var escort_index:=0
var escort_points:Array[Vector3]=[]
var safe_arrived:=false
func actor(id:String)->Node3D:return people.get(id) as Node3D
func setup(world:Node3D)->bool:
	if not people.is_empty():return people.size()==2
	if world.qa_legacy_interiors or world.qa_legacy_environment or world.folk.qa_legacy_citizens:return false
	if not is_instance_valid(world.merchant_room):return false
	for id in ["baron","poet"]:
		if Citizens.path_for(id,id).is_empty() or not ResourceLoader.exists(Citizens.path_for(id,id),"PackedScene"):return false
	city=world
	probe.radius=.265;probe.height=1.62
	query.shape=probe;query.collision_mask=3;query.collide_with_bodies=true;query.collide_with_areas=false;query.margin=.009
	var baron_route:Array[Vector3]=[world.merchant_room.to_global(Vector3(-1.20,.19,-.25)),world.merchant_room.to_global(Vector3(-1.20,.19,.30))]
	var poet_route:Array[Vector3]=[world.to_global(world.ground_point(-1.75,-11.65,.02)),world.to_global(world.ground_point(-1.75,-10.65,.02))]
	escort_points.assign([world.ground_point(-.65,-11.7,.02),world.ground_point(-.50,-12.7,.02),world.ground_point(-.50,-14.5,.02),world.ground_point(0.,-15.15,.02)])
	if not _spawn("baron",baron_route,PI*.5) or not _spawn("poet",poet_route,PI):
		for a in people.values():a.queue_free()
		people.clear();routes.clear()
		return false
	return true
func _spawn(id:String,points:Array[Vector3],yaw:float)->bool:
	var a:Node3D=city.figure(city.to_local(points[0]),"66586a","584a38","b28167",yaw,id,true,id)
	if not a.has_meta("innkeeper_controller"):
		a.queue_free();return false
	var art:Node3D=a.get_meta("innkeeper_controller")
	if art.get_character_skeleton()==null or art.get_character_skeleton().get_bone_count()!=57:
		a.queue_free();return false
	a.name=id
	a.set_meta("npc_walk_speed",.78)
	a.set_meta("citizen_identity",id)
	city.npc_pose.register_actor(a,id)
	var exclude:Array[RID]=[]
	for child in a.find_children("*","CollisionObject3D",true,false):exclude.append((child as CollisionObject3D).get_rid())
	people[id]=a
	routes[id]={"points":points,"index":1,"wait":18. if id=="baron" else 24.,"phase":0.,"exclude":exclude}
	return true
func _clear(src:Vector3,dest:Vector3,exclude:Array[RID])->bool:
	var space:=city.get_world_3d().direct_space_state
	query.exclude=exclude
	query.transform=Transform3D(Basis.IDENTITY,src+Vector3.UP*(probe.height*.5+.04))
	query.motion=dest-src
	var fractions:=space.cast_motion(query)
	if fractions.size()<2 or fractions[0]<.999:return false
	query.transform.origin=dest+Vector3.UP*(probe.height*.5+.04)
	query.motion=Vector3.ZERO
	return space.intersect_shape(query,1).is_empty()
func start_escort()->bool:
	if escort or not is_instance_valid(actor("poet")) or not actor("poet").visible:return false
	escort=true;escort_index=0;safe_arrived=false
	return true
func stop_escort()->void:escort=false;safe_arrived=false
func _move(a:Node3D,dest:Vector3,dt:float,row:Dictionary,id:String)->bool:
	var delta:=dest-a.global_position
	if delta.length_squared()<.008:return true
	var step:=a.global_position.move_toward(dest,.90*dt if escort and id=="poet" else .78*dt)
	if id=="poet":step.y=city.surface_height(city.to_local(step).x,city.to_local(step).z)+.02+city.global_position.y
	if not _clear(a.global_position,step,row.exclude):return false
	a.global_position=step
	a.rotation.y=lerp_angle(a.rotation.y,atan2(-delta.x,-delta.z),1.-exp(-5.*dt))
	return true
func tick(dt:float,player:Vector3,focus:Node3D,camera:Vector3,skip:Node3D=null)->void:
	if not is_instance_valid(city):return
	for id in people:
		var a:Node3D=people[id]
		if not is_instance_valid(a) or not a.visible or a==skip or a==focus:continue
		var row:Dictionary=routes[id]
		var movement:=0.0
		if id=="poet" and escort:
			if a.global_position.distance_to(player)<4.:
				var dest:=escort_points[escort_index]
				if a.global_position.distance_to(dest)<.13:
					escort_index+=1
					if escort_index>=escort_points.size():escort=false;safe_arrived=true
				elif _move(a,dest,dt,row,id):movement=1.
		elif not safe_arrived or id!="poet":
			if a.global_position.distance_to(player)>4.:
				row.wait=maxf(0.,float(row.wait)-dt)
				if float(row.wait)<=0.:
					var dest:Vector3=row.points[int(row.index)]
					if a.global_position.distance_to(dest)<.13:
						row.index=(int(row.index)+1)%row.points.size()
						row.wait=18. if id=="baron" else 24.
					elif _move(a,dest,dt,row,id):movement=1.
					else:row.wait=4.
		a.set_meta("rest",a.rotation.y)
		city.animate_npc_pose(a,movement,false,dt,camera,false)
func dispose_poet()->void:
	var a:=actor("poet")
	if not is_instance_valid(a):return
	a.hide()
	for child in a.find_children("*","CollisionObject3D",true,false):(child as CollisionObject3D).collision_layer=0
	stop_escort()
func snapshot()->Dictionary:
	var out:Dictionary={"escort":escort,"escort_index":escort_index,"safe_arrived":safe_arrived,"actors":{}}
	for id in people:
		var a:Node3D=people[id]
		out.actors[id]={"position":a.position,"yaw":a.rotation.y,"visible":a.visible}
	return out
func restore(d:Variant)->bool:
	if not d is Dictionary or not d.get("actors") is Dictionary:return false
	var incoming:Dictionary=d.actors
	for id in people:
		var row:Variant=incoming.get(id)
		if not row is Dictionary or not row.get("position") is Vector3 or not row.position.is_finite() or not row.get("visible") is bool:return false
		var p:Vector3=row.position
		# Saved actors can remain in their actual bounded home or escort lane,
		# never in a random inaccessible location.
		if id=="baron" and p.distance_to(routes[id].points[0])>1.:return false
		if id=="poet" and (absf(p.x)>20.0 or absf(p.z)>25.0 or p.y<-.5 or p.y>2.0):return false
	for id in people:
		var a:Node3D=people[id]
		var row:Dictionary=incoming[id]
		a.position=row.position;a.rotation.y=float(row.get("yaw",a.rotation.y))
		a.visible=row.visible
		for child in a.find_children("*","CollisionObject3D",true,false):(child as CollisionObject3D).collision_layer=2 if a.visible else 0
	escort=bool(d.get("escort",false))
	escort_index=clampi(int(d.get("escort_index",0)),0,escort_points.size()-1)
	safe_arrived=bool(d.get("safe_arrived",false))
	return true
