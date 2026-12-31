extends RefCounted
## Physical, one-hand carry of the existing oak tankards. No duplicate art,
## RigidBody push, fake air surface, or automatic teleport through geometry.
const Dynamics=preload("res://physics/object_dynamics.gd")
const CARRY_LAYER:=4
const QUERY_MASK:=7
const SUPPORT_MASK:=1
const REACH:=2.0
const ALIGN_DIST:=.08
const ALIGN_ANGLE:=.35
const BASE_RADIUS:=.079
const HANDLE_RADIUS:=.145
const HEIGHT:=.165
var dynamics:=Dynamics.new()
var world:Node3D
var hero:Node3D
var _items:Dictionary={}
var _held:=""
var _lowering:=false
var _lower_target:=Transform3D.IDENTITY
var _blocked_time:=0.
var _box:=BoxShape3D.new()
var _expanded:=BoxShape3D.new()
var _overlap:=PhysicsShapeQueryParameters3D.new()
var _sweep:=PhysicsShapeQueryParameters3D.new()
var _hero_rids:Array[RID]=[]
var _pending:Variant=null
var _lift_supports:Array[RID]=[]
var _lift_from:=Vector3.ZERO
var _recovery_query:=false

func setup(host:Node3D,player:Node3D)->void:
	dynamics.clear_all()
	world=host
	hero=player
	dynamics.setup(host,player)
	_items.clear()
	_held=""
	_lowering=false
	_pending=null
	_lift_supports.clear()
	_recovery_query=false
	_hero_rids.clear()
	if is_instance_valid(hero):_body_rids(hero,_hero_rids)
	for q in [_overlap,_sweep]:
		q.collision_mask=QUERY_MASK
		q.collide_with_bodies=true
		q.collide_with_areas=false
		q.margin=.001
	# Existing source places three actual tankards at each of two tables.
	# Stable IDs independent of Godot's automatically generated node names.
	var found:Array[Node3D]=[]
	for child in world.get_children():
		if child is Node3D and child.get_meta("asset_key","")=="OakTankard":
			found.append(child)
	found.sort_custom(func(a:Node3D,b:Node3D):
		var p:=a.global_position
		var q:=b.global_position
		if absf(p.z-q.z)>.02:return p.z<q.z
		return p.x<q.x)
	for i in range(found.size()):register("tankard_%02d"%(i+1),found[i],HANDLE_RADIUS,HEIGHT)

func _body_rids(node:Node,out:Array[RID])->void:
	if node is CollisionObject3D:out.append((node as CollisionObject3D).get_rid())
	for child in node.get_children():_body_rids(child,out)

func register(id:String,node:Node3D,radius:=HANDLE_RADIUS,height:=HEIGHT)->bool:
	if id.is_empty() or not is_instance_valid(node) or _items.has(id):return false
	# Exact GLB extents: x[-.079,.14112], y[0,.165], z[-.079,.079].
	# Bottom query starts 5mm above contact; top and handle still enclosed.
	var bounds:=Vector3(.224,.160,.164)
	var center:=Vector3(.031,.085,0.)
	if not is_equal_approx(radius,HANDLE_RADIUS) or not is_equal_approx(height,HEIGHT):
		bounds=Vector3(radius*2.,maxf(.02,height-.005),radius*2.)
		center=Vector3(0.,height*.5+.0025,0.)
	var body:=node.get_node_or_null("CarryQueryBody") as StaticBody3D
	if body==null:
		body=StaticBody3D.new()
		body.name="CarryQueryBody"
		var shape:=BoxShape3D.new()
		shape.size=bounds
		var col:=CollisionShape3D.new()
		col.shape=shape
		col.position=center
		body.add_child(col)
		node.add_child(body)
	body.collision_layer=CARRY_LAYER
	body.collision_mask=0
	var pose:=_normalized(node.global_transform)
	node.set_meta("carry_id",id)
	_items[id]={"node":node,"body":body,"bounds":bounds,"center":center,"initial":pose,"supported":pose,"height":height,"radius":radius}
	return true

func ids()->Array[String]:
	var result:Array[String]=[]
	for key in _items:result.append(String(key))
	return result

func list_ids()->Array[String]:return ids()

func held_id()->String:return _held

func get_node(id:String)->Node3D:
	return _items[id].node if _items.has(id) else null

func initial_transform(id:String)->Variant:
	return _items[id].initial if _items.has(id) else null

func _normalized(pose:Transform3D)->Transform3D:
	return Transform3D(pose.basis.orthonormalized(),pose.origin)

func _upright(pose:Transform3D)->Transform3D:
	var forward:Vector3=-pose.basis.z
	forward.y=0.
	var yaw:=atan2(-forward.x,-forward.z) if forward.length_squared()>.0001 else 0.
	return Transform3D(Basis(Vector3.UP,yaw),pose.origin)

func _space()->PhysicsDirectSpaceState3D:return world.get_world_3d().direct_space_state

func _exclude(id:String,exclude_hero:=false,all_items:=false)->Array[RID]:
	var out:Array[RID]=[]
	if exclude_hero:out.append_array(_hero_rids)
	if all_items:
		for key in _items:out.append((_items[key].body as StaticBody3D).get_rid())
		out.append_array(dynamics.rids())
	elif _items.has(id):
		out.append((_items[id].body as StaticBody3D).get_rid())
		if dynamics.has(id):out.append(dynamics.body_rid(id))
	if _recovery_query and id==_held:out.append_array(_lift_supports)
	return out

func _center_pose(id:String,pose:Transform3D)->Transform3D:
	var center:Vector3=_items[id].center
	return pose*Transform3D(Basis.IDENTITY,center)

func _clear(id:String,pose:Transform3D,all_items:=false)->bool:
	if not _items.has(id):return false
	_box.size=_items[id].bounds
	_overlap.shape=_box
	_overlap.transform=_center_pose(id,pose)
	_overlap.motion=Vector3.ZERO
	_overlap.exclude=_exclude(id,false,all_items)
	return _space().intersect_shape(_overlap,1).is_empty()

func _sweep_step(id:String,a:Transform3D,b:Transform3D)->bool:
	var ca:=_center_pose(id,a)
	var cb:=_center_pose(id,b)
	var angle:=a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion())
	var bounds:Vector3=_items[id].bounds
	# A linear cast cannot rotate its shape. Pad the previous orientation by
	# a conservative arc radius for this small angular sub-step, then check
	# the real next oriented box. This encloses intermediate swept corners.
	var pad:=bounds.length()*.5*2.*sin(angle*.5)
	_expanded.size=bounds+Vector3.ONE*(pad*2.)
	_overlap.shape=_expanded
	_overlap.transform=ca
	_overlap.motion=Vector3.ZERO
	_overlap.exclude=_exclude(id)
	if not _space().intersect_shape(_overlap,1).is_empty():return false
	_sweep.shape=_expanded
	_sweep.transform=ca
	_sweep.motion=cb.origin-ca.origin
	_sweep.exclude=_exclude(id)
	var fractions:=_space().cast_motion(_sweep)
	if fractions.size()<2 or fractions[0]<.999:return false
	return _clear(id,b)

func _path_clear(id:String,a:Transform3D,b:Transform3D)->bool:
	if not _clear(id,a):return false
	var qa:=a.basis.get_rotation_quaternion()
	var qb:=b.basis.get_rotation_quaternion()
	var count:=maxi(1,maxi(int(ceil(a.origin.distance_to(b.origin)/.04)),int(ceil(qa.angle_to(qb)/.07))))
	var previous:=a
	for i in range(1,count+1):
		var t:=float(i)/float(count)
		var next:=Transform3D(Basis(qa.slerp(qb,t)),a.origin.lerp(b.origin,t))
		if not _sweep_step(id,previous,next):return false
		previous=next
	return true

func _ray(a:Vector3,b:Vector3,id:String,mask:int,exclude_hero:=true)->Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(a,b,mask,_exclude(id,exclude_hero))
	query.hit_from_inside=true
	return _space().intersect_ray(query)

func _eye_reaches(id:String,eye:Vector3,position:Vector3,limit:float)->bool:
	var center:=position+Vector3.UP*.085
	return eye.distance_to(center)<=limit and _ray(eye,center,id,QUERY_MASK).is_empty()

func target(eye:Vector3,forward:Vector3,max_distance:=REACH)->String:
	if not _held.is_empty() or forward.length_squared()<.001:return ""
	var gaze:=forward.normalized()
	var best:=""
	var score:=INF
	for id in _items:
		var node:Node3D=_items[id].node
		if not is_instance_valid(node) or not node.is_visible_in_tree():continue
		if dynamics.has(id) and not dynamics.settled(id):continue
		var center:=node.global_position+node.global_basis.y*.085
		var offset:=center-eye
		var d:=offset.length()
		if d<.01 or d>max_distance:continue
		var dot:=gaze.dot(offset/d)
		if dot<cos(deg_to_rad(14.)):continue
		var rank:=d*.12+(1.-dot)*10.
		if rank<score and _ray(eye,center,id,QUERY_MASK).is_empty():
			score=rank
			best=String(id)
	return best

func nearest(eye:Vector3,forward:Vector3,max_distance:=REACH)->String:
	return target(eye,forward,max_distance)

func can_standing_pickup(id:String)->bool:
	if not _items.has(id):return false
	if not dynamics.has(id):return true
	if not dynamics.settled(id):return false
	var p:Transform3D=dynamics.pose(id)
	# Existing calibrated hand supports standing, upright waist-height grabs
	# only. A fallen/tipped vessel is preserved, not magically righted.
	return p.basis.y.dot(Vector3.UP)>.94 and world.to_local(p.origin).y>=.70

func tick_dynamics(dt:float)->void:dynamics.tick(dt)

func is_dynamic(id:String)->bool:return dynamics.has(id)

func dynamics_settled(id:String)->bool:return dynamics.settled(id)

func can_save_state()->bool:
	return _held.is_empty() and dynamics.all_settled() and not save_state().is_empty()

func release_dynamic(linear:=Vector3.ZERO,angular:=Vector3.ZERO)->bool:
	if _held.is_empty() or _lowering:return false
	var id:=_held
	var node:Node3D=_items[id].node
	var current:=_normalized(node.global_transform)
	if not _clear(id,current):return false
	if not dynamics.activate(id,node,_items[id].body,current,linear,angular):return false
	_held=""
	_lowering=false
	_blocked_time=0.
	_pending=null
	_lift_supports.clear()
	_recovery_query=false
	return true

func pickup(id:String,eye:Vector3,grip:Transform3D)->bool:
	if not _held.is_empty() or not _items.has(id) or not can_standing_pickup(id):return false
	var node:Node3D=_items[id].node
	if not is_instance_valid(node) or not node.is_visible_in_tree():return false
	var current:=_normalized(node.global_transform)
	var desired:=_normalized(grip)
	if desired.origin.distance_to(current.origin)>ALIGN_DIST:return false
	if desired.basis.get_rotation_quaternion().angle_to(current.basis.get_rotation_quaternion())>ALIGN_ANGLE:return false
	if not _eye_reaches(id,eye,current.origin,REACH):return false
	var recovery:Array[RID]=[]
	if not _clear(id,current):
		# A truly settled upright rigidbody can be 10 mm inside its measured
		# support due to native solver contact slop. Accept only if the
		# full actual rest validation proves that support and nothing else.
		if not dynamics.has(id) or not dynamics.can_restore(current,_exclude(id)):return false
		recovery=dynamics.support_rids(current,_exclude(id))
		if recovery.is_empty():return false
	# Attach logical ownership at the real existing pose, without snapping
	# to the hand. Root moves the matched IK grip; tick is the sole mover.
	if dynamics.has(id):
		var fallback:=_upright(current)
		var support_hit:=_ray(fallback.origin+Vector3.UP*.045,fallback.origin-Vector3.UP*.035,id,SUPPORT_MASK)
		if not support_hit.is_empty() and float(support_hit.normal.y)>.94:
			fallback.origin.y=float(support_hit.position.y)+.001
		if not dynamics.deactivate(id):return false
		_items[id].supported=fallback
	_held=id
	_lift_supports=recovery
	_lift_from=current.origin
	_recovery_query=false
	(_items[id].body as StaticBody3D).collision_layer=0
	_lowering=false
	_blocked_time=0.
	_pending=null
	return true

func _support_at(id:String,pose:Transform3D,all_items:=false)->bool:
	if not _items.has(id) or pose.basis.y.dot(Vector3.UP)<.995:return false
	if not all_items:
		var others:Array[Transform3D]=[]
		for key in _items:
			if key!=id:others.append((_items[key].node as Node3D).global_transform)
		if not _spacing(pose,others):return false
	# The cylinder's base, not its protruding handle, must be supported. Five
	# samples must hit the same physical collider, nearly flat and coplanar.
	var origin:=pose.origin
	var support:RID=RID()
	for offset in [Vector3.ZERO,Vector3(.064,0,0),Vector3(-.064,0,0),Vector3(0,0,.064),Vector3(0,0,-.064)]:
		var point:Vector3=origin+offset
		var hit:=_ray(point+Vector3.UP*.045,point-Vector3.UP*.035,id,SUPPORT_MASK)
		if hit.is_empty() or float(hit.normal.y)<.94:return false
		if absf(float(hit.position.y)-origin.y)>.014:return false
		if not support.is_valid():support=hit.rid
		elif support!=hit.rid:return false
	return _clear(id,pose,all_items)

func placement_target(eye:Vector3,forward:Vector3,max_distance:=REACH,hand_aligned:=false)->Variant:
	if _held.is_empty() or forward.length_squared()<.001 or _lowering:return null
	var hit:=_ray(eye,eye+forward.normalized()*max_distance,_held,SUPPORT_MASK)
	if hit.is_empty() or float(hit.normal.y)<.94:return null
	var node:Node3D=_items[_held].node
	var pose:=_upright(_normalized(node.global_transform))
	pose.origin=hit.position+Vector3.UP*.001
	if hand_aligned and is_instance_valid(hero):
		var offset:=pose.origin-hero.global_position
		var required:=atan2(-offset.x,-offset.z)-atan2(.16,maxf(Vector2(offset.x,offset.z).length(),.18))
		pose.basis=Basis(Vector3.UP,required-2.0808)
	if eye.distance_to(pose.origin+Vector3.UP*.085)>max_distance+.05:return null
	if not _support_at(_held,pose):return null
	_pending=pose
	return pose

func place_at(pose:Transform3D,eye:=Vector3.INF,max_distance:=REACH)->bool:
	if _held.is_empty() or _lowering:return false
	var id:=_held
	var node:Node3D=_items[id].node
	var current:=_normalized(node.global_transform)
	var final:=_upright(_normalized(pose))
	if eye==Vector3.INF and is_instance_valid(hero):eye=hero.global_position+Vector3.UP*1.6
	if eye!=Vector3.INF and not _eye_reaches(id,eye,final.origin,max_distance+.05):return false
	if current.origin.distance_to(final.origin)>ALIGN_DIST:return false
	if current.basis.get_rotation_quaternion().angle_to(final.basis.get_rotation_quaternion())>ALIGN_ANGLE:return false
	if not _support_at(id,final) or not _path_clear(id,current,final):return false
	node.global_transform=final
	_finish_place(id,final)
	return true

func place(eye:Vector3,forward:Vector3,max_distance:=REACH)->bool:
	var pose:Variant=placement_target(eye,forward,max_distance)
	return pose is Transform3D and place_at(pose,eye,max_distance)

func _finish_place(id:String,pose:Transform3D)->void:
	_lift_supports.clear()
	_recovery_query=false
	_items[id].supported=pose
	(_items[id].body as StaticBody3D).collision_layer=CARRY_LAYER
	_held=""
	_lowering=false
	_blocked_time=0.
	_pending=null

func drop_safe()->bool:
	if _held.is_empty():return false
	if _lowering:return true
	var id:=_held
	var node:Node3D=_items[id].node
	var current:=_normalized(node.global_transform)
	var start:=current.origin+Vector3.UP*.025
	var hit:=_ray(start,start-Vector3.UP*2.,id,SUPPORT_MASK)
	if hit.is_empty() or float(hit.normal.y)<.94:return false
	var pose:=_upright(current)
	pose.origin=hit.position+Vector3.UP*.001
	if pose.origin.y>current.origin.y+.015 or not _support_at(id,pose):return false
	# Lower with checked substeps in tick(), not a sudden displacement to
	# yesterday's table or an arbitrary point in space.
	_lower_target=pose
	_lowering=true
	return true

func tick(grip:Transform3D,dt:float)->Dictionary:
	if _held.is_empty():return {"status":"released","id":"","position":Vector3.ZERO}
	var id:=_held
	var node:Node3D=_items[id].node
	if not is_instance_valid(node):
		_held=""
		return {"status":"released","id":id}
	var current:=_normalized(node.global_transform)
	var desired:=_lower_target if _lowering else _normalized(grip)
	var safe_dt:=clampf(dt,0.,.10)
	if safe_dt<=0.:return {"status":"held","id":id,"position":current.origin}
	var distance:=current.origin.distance_to(desired.origin)
	if not _lowering and distance>.65:
		_blocked_time+=safe_dt
		if _blocked_time>.25 and drop_safe():
			return {"status":"lowering","id":id,"position":current.origin}
		return {"status":"blocked","id":id,"position":current.origin,"reason":"grip_out_of_reach"}
	var qa:=current.basis.get_rotation_quaternion()
	var qb:=desired.basis.get_rotation_quaternion()
	var angle:=qa.angle_to(qb)
	var speed:=1.0 if _lowering else 6.0
	var t_pos:=minf(1.,speed*safe_dt/maxf(distance,.000001))
	var t_rot:=minf(1.,deg_to_rad(440.)*safe_dt/maxf(angle,.000001))
	var next:=Transform3D(Basis(qa.slerp(qb,t_rot)),current.origin.lerp(desired.origin,t_pos))
	# Short vertical extraction of solver contact only, not a bypass of
	# world collision. The calibrated initial hand lift retains yaw/XZ.
	if not _lift_supports.is_empty():
		if _clear(id,current):_lift_supports.clear()
		else:
			var planar:=Vector2(next.origin.x-_lift_from.x,next.origin.z-_lift_from.z).length()
			if next.origin.y<current.origin.y-.0005 or planar>.012 or qa.angle_to(next.basis.get_rotation_quaternion())>.025:
				return {"status":"blocked","id":id,"position":current.origin,"reason":"lift_from_contact"}
			next.origin.y=minf(next.origin.y,_lift_from.y+.025)
			_recovery_query=true
	var path_ok:=_path_clear(id,current,next)
	_recovery_query=false
	if not path_ok:
		_blocked_time+=safe_dt
		if _lowering:
			_lowering=false
			return {"status":"blocked","id":id,"position":current.origin,"reason":"lowering_obstructed"}
		if _blocked_time>.35 and distance>.25 and drop_safe():
			return {"status":"lowering","id":id,"position":current.origin}
		return {"status":"blocked","id":id,"position":current.origin,"reason":"solid_clearance"}
	node.global_transform=next
	if not _lift_supports.is_empty() and _clear(id,next):_lift_supports.clear()
	_blocked_time=0.
	if _lowering and next.origin.distance_to(_lower_target.origin)<.006 and next.basis.get_rotation_quaternion().angle_to(_lower_target.basis.get_rotation_quaternion())<.025:
		if _support_at(id,_lower_target) and _path_clear(id,next,_lower_target):
			node.global_transform=_lower_target
			_finish_place(id,_lower_target)
			return {"status":"released","id":id,"position":_lower_target.origin}
		_lowering=false
		return {"status":"blocked","id":id,"position":next.origin,"reason":"support_changed"}
	return {"status":"lowering" if _lowering else "held","id":id,"position":next.origin}

func _serial(pose:Transform3D)->Dictionary:
	var upright:=_upright(pose)
	return {"position":[upright.origin.x,upright.origin.y,upright.origin.z],"yaw":upright.basis.get_euler().y}

func _decode(row:Variant)->Variant:
	if not row is Dictionary or not row.get("position",null) is Array:return null
	var p:Array=row.position
	if p.size()!=3:return null
	for number in p:
		if not (number is float or number is int):return null
	var pos:=Vector3(float(p[0]),float(p[1]),float(p[2]))
	var yaw:Variant=row.get("yaw",0.)
	if not (yaw is float or yaw is int) or not pos.is_finite() or not is_finite(float(yaw)):return null
	var local:=world.to_local(pos)
	if absf(local.x)>20. or local.z< -30. or local.z>20. or local.y<-.4 or local.y>4.:return null
	return Transform3D(Basis(Vector3.UP,float(yaw)),pos)

func _spacing(pose:Transform3D,others:Array[Transform3D])->bool:
	for other in others:
		if absf(pose.origin.y-other.origin.y)<HEIGHT and Vector2(pose.origin.x-other.origin.x,pose.origin.z-other.origin.z).length()<HANDLE_RADIUS*2.+.008:return false
	return true

# Conservative SAT for collision envelopes at restored transforms. Dynamic
# cylinder+handle use two oriented bounding boxes; ordinary placed mug uses
# its existing exact query envelope. Contact tolerance matches solver inset.
func _box_overlap(a:Transform3D,ha:Vector3,b:Transform3D,hb:Vector3)->bool:
	var axes:Array[Vector3]=[]
	for i in range(3):
		axes.append(a.basis[i]);axes.append(b.basis[i])
		for j in range(3):
			var cross:=a.basis[i].cross(b.basis[j])
			if cross.length_squared()>.00001:axes.append(cross.normalized())
	var delta:=b.origin-a.origin
	for axis in axes:
		var ra:=0.
		var rb:=0.
		for i in range(3):
			ra+=absf(axis.dot(a.basis[i]))*ha[i]
			rb+=absf(axis.dot(b.basis[i]))*hb[i]
		if absf(delta.dot(axis))>=ra+rb-.002:return false
	return true

func _pose_envelopes(id:String,p:Transform3D,is_dynamic_pose:bool)->Array[Dictionary]:
	if is_dynamic_pose:
		return [{"pose":p*Transform3D(Basis.IDENTITY,Dynamics.CYLINDER_CENTER),"half":Vector3(Dynamics.CYLINDER_RADIUS,Dynamics.CYLINDER_HEIGHT*.5,Dynamics.CYLINDER_RADIUS)},
			{"pose":p*Transform3D(Basis.IDENTITY,Dynamics.HANDLE_CENTER),"half":Dynamics.HANDLE_SIZE*.5}]
	return [{"pose":_center_pose(id,p),"half":(_items[id].bounds as Vector3)*.5}]

func _pose_conflicts(id:String,p:Transform3D,is_dynamic_pose:bool,others:Array[Dictionary])->bool:
	for other in others:
		var q:Transform3D=other.pose
		var od:bool=other.dynamic
		if not is_dynamic_pose and not od:
			if not _spacing(p,[q]):return true
			continue
		for a in _pose_envelopes(id,p,is_dynamic_pose):
			for b in _pose_envelopes(other.id,q,od):
				if _box_overlap(a.pose,a.half,b.pose,b.half):return true
	return false

func save_state()->Dictionary:
	# Existing yaw-only ordinary rows stay backward compatible. Dynamic
	# rows serialize the actual settled quaternion and position. Refuse an
	# unstable/unsupported simulation snapshot rather than normalize it upright.
	if not dynamics.all_settled():return {}
	var rows:Dictionary={}
	var occupied:Array[Dictionary]=[]
	for id in _items:
		if id==_held:continue
		var physical:=dynamics.has(id)
		var p:Transform3D=dynamics.pose(id) if physical else _items[id].supported
		if physical and not dynamics.can_restore(p,_exclude(id,false,true)):return {}
		if _pose_conflicts(id,p,physical,occupied):return {}
		rows[id]=dynamics.snapshot(id) if physical else _serial(p)
		occupied.append({"id":id,"pose":p,"dynamic":physical})
	if not _held.is_empty():
		var id:=_held
		var p:Transform3D=_items[id].supported
		if _pose_conflicts(id,p,false,occupied):
			p=_items[id].initial
			if _pose_conflicts(id,p,false,occupied):
				var found:=false
				for radius in [.31,.45,.60]:
					for i in range(12):
						var angle:=TAU*float(i)/12.
						var candidate:=p
						candidate.origin+=Vector3(cos(angle)*radius,0.,sin(angle)*radius)
						if not _pose_conflicts(id,candidate,false,occupied) and _support_at(id,candidate,true):
							p=candidate;found=true;break
					if found:break
				if not found:return {}
		rows[id]=_serial(p)
	return {"schema":1,"objects":rows,"normalized_held":_held}

func restore_state(data:Dictionary)->bool:
	if int(data.get("schema",0))!=1 or not data.get("objects",null) is Dictionary:return false
	var rows:Dictionary=data.objects
	if rows.size()!=_items.size():return false
	var poses:Dictionary={}
	var occupied:Array[Dictionary]=[]
	# Atomic validation of all known unique identities and actual supports,
	# including tilted stable dynamic objects, before replacing any body.
	for id in _items:
		if not rows.has(id) or not rows[id] is Dictionary:return false
		var row:Dictionary=rows[id]
		var physical:=bool(row.get("dynamic",false))
		var decoded:Variant=dynamics.decode(row) if physical else _decode(row)
		if not decoded is Transform3D:return false
		var p:Transform3D=decoded
		if _pose_conflicts(id,p,physical,occupied):return false
		if physical:
			if not dynamics.can_restore(p,_exclude(id,false,true)):return false
		elif not _support_at(id,p,true):return false
		if not is_instance_valid(_items[id].node) or not is_instance_valid(_items[id].body):return false
		poses[id]={"pose":p,"dynamic":physical}
		occupied.append({"id":id,"pose":p,"dynamic":physical})
	dynamics.clear_all()
	for id in poses:
		var node:Node3D=_items[id].node
		var p:Transform3D=poses[id].pose
		node.global_transform=p
		if bool(poses[id].dynamic):
			if not dynamics.restore(id,node,_items[id].body,p):return false
		else:
			_items[id].supported=p
			(_items[id].body as StaticBody3D).collision_layer=CARRY_LAYER
	_held=""
	_lowering=false
	_pending=null
	_blocked_time=0.
	_lift_supports.clear()
	_recovery_query=false
	return true
