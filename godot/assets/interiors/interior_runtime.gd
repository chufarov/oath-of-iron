extends Node3D
## Shared, collision-safe manual door and chest interactions. No automatic
## item transfer, invented inventory, or interaction through a solid wall.
var fixtures: Dictionary={}
var rooms: Array[Dictionary]=[]
var quality_level:=1

func register_room(key: StringName, holder: Node3D, world_bounds: AABB, visuals: Array=[]) -> void:
	rooms.append({"key":key,"node":holder,"bounds":world_bounds,"visuals":visuals})

func zone_at(point:Vector3)->StringName:
	for room in rooms:
		if (room.bounds as AABB).has_point(point):
			return room.key
	return &""

func register_door(key:String, label:String, pivot:Node3D, body:CollisionObject3D, width:float, height:float, open_angle:float, leaf_sign:=1.0, group:String="")->void:
	fixtures[key]={"label":label,"pivot":pivot,"body":body,"width":width,"height":height,
		"closed":pivot.rotation.y,"opened":pivot.rotation.y+open_angle,"target":pivot.rotation.y,
		"sign":leaf_sign,"group":group if not group.is_empty() else key,"type":"door","open":false,"angular_velocity":0.0,"mass":width*height*.045*640.,"inertia":width*height*.045*640.*width*width/3.}

func register_chest(key:String,label:String,pivot:Node3D,at:Vector3,body:CollisionObject3D=null,opening_angle:float=-1.05)->void:
	fixtures[key]={"label":label,"pivot":pivot,"body":body,"at":at,"closed":pivot.rotation.x,
		"opened":pivot.rotation.x+opening_angle,"target":pivot.rotation.x,"group":key,"type":"chest","open":false,"angular_velocity":0.0,"mass":6.2,"inertia":.68}

func fixture_point(row:Dictionary)->Vector3:
	if row.type=="chest":return row.at
	var pivot:=row.pivot as Node3D
	return pivot.to_global(Vector3(float(row.sign)*float(row.width)*.52,.98,0.))

func interaction_target(eye:Vector3,look:Vector3,excluded:RID)->String:
	var best:=""
	var distance:=2.35
	for key in fixtures:
		var row:Dictionary=fixtures[key]
		var at:=fixture_point(row)
		var d:=eye.distance_to(at)
		if d>=distance or d<.02:continue
		if look.dot((at-eye).normalized())<.18 and d>.8:continue
		var q:=PhysicsRayQueryParameters3D.create(eye,at,1,[excluded])
		var hit:=get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var own:bool=is_instance_valid(row.body) and hit.collider==row.body
			if not own:continue
		best=key
		distance=d
	return best

func prompt_label(key:String)->String:
	if not fixtures.has(key):return ""
	var row:Dictionary=fixtures[key]
	return ("Закрыть " if row.open else "Открыть ")+String(row.label)

func segment_distance(point:Vector2,a:Vector2,b:Vector2)->float:
	var offset:=b-a
	var t:=clampf((point-a).dot(offset)/maxf(offset.length_squared(),.001),0.,1.)
	return point.distance_to(a+offset*t)

func sweep_clear(row:Dictionary,actors:Array[Vector3],end:float)->bool:
	if row.type!="door":return true
	var pivot:=row.pivot as Node3D
	var parent:=pivot.get_parent() as Node3D
	var a:=pivot.global_position
	for actor in actors:
		if actor.y>a.y+float(row.height) or actor.y+1.65<a.y:continue
		for i in range(13):
			var angle:=lerpf(pivot.rotation.y,end,float(i)/12.)
			var leaf:=Vector3(float(row.sign)*float(row.width),0,0).rotated(Vector3.UP,angle)
			var endpoint:=a+parent.global_basis*leaf
			if segment_distance(Vector2(actor.x,actor.z),Vector2(a.x,a.z),Vector2(endpoint.x,endpoint.z))<.39:
				return false
	return true

func toggle(key:String,actors:Array[Vector3])->bool:
	if not fixtures.has(key):return false
	var requested:Dictionary=fixtures[key]
	var opening:bool=not requested.open
	var group:String=requested.group
	for row in fixtures.values():
		if row.group!=group:continue
		if not sweep_clear(row,actors,float(row.opened if opening else row.closed)):return false
	for row in fixtures.values():
		if row.group!=group:continue
		row.open=opening
		row.target=row.opened if opening else row.closed
	return true

func advance(dt:float,actors:Array[Vector3])->void:
	for row in fixtures.values():
		var pivot:=row.pivot as Node3D
		if not is_instance_valid(pivot):continue
		var current:float=pivot.rotation.y if row.type=="door" else pivot.rotation.x
		var error:=float(row.target)-current
		if absf(error)<.00001:
			row.angular_velocity=0.
			continue
		# Controlled hinged mechanism: torque/inertia rate, braking distance,
		# angle stop; stable collision sweep remains the final authority.
		var inertia:=maxf(.40,float(row.get("inertia",1.)))
		var acceleration:=clampf(460./inertia,21.,34.) if row.type=="door" else 32.
		var top_speed:=clampf(4.0-inertia*.04,3.10,3.55) if row.type=="door" else 3.45
		var goal_speed:=signf(error)*minf(top_speed,sqrt(2.*acceleration*absf(error)))
		var speed:=move_toward(float(row.get("angular_velocity",0.)),goal_speed,acceleration*dt)
		var next:=current+speed*dt
		if signf(float(row.target)-next)!=signf(error):
			next=float(row.target);speed=0.
		# Never crush/cross an actor who enters the sweep mid-open. Preserve
		# open target, but dissipate all virtual angular momentum on contact.
		if not sweep_clear(row,actors,next):
			row.angular_velocity=0.
			continue
		row.angular_velocity=speed
		if row.type=="door":pivot.rotation.y=next
		else:pivot.rotation.x=next

func set_quality(level:int)->void:
	quality_level=clampi(level,0,3)

func update_visibility(camera:Vector3)->void:
	# Leave doorway views active within 12m. Cull whole decorative room groups
	# farther away; colliders remain enabled independent of render visibility.
	for room in rooms:
		var box:=room.bounds as AABB
		var center:=box.get_center()
		var visible:=box.grow(3.).has_point(camera) or center.distance_to(camera)<(12. if quality_level==0 else 20.)
		for node in room.visuals:
			if is_instance_valid(node):
				# Verified complete streamed room fallback remains visible through
				# windows/doors; never distance-hide it. Native frustum handles
				# off-screen geometry; other room visibility policy is unchanged.
				node.visible=true if node.has_meta("static_room_stream") else visible
