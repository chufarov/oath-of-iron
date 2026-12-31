extends RefCounted
## Lazy real RigidBody dynamics for existing registered tankard holders.
## The GLB is never duplicated or reparented. Body is a collision-only proxy,
## its actual integrated transform drives the existing visible holder.
const Profiles=preload("res://physics/material_profiles.gd")
const PROP_LAYER:=4
const WORLD_MASK:=1
const PROP_MASK:=5
const CYLINDER_RADIUS:=.079
const CYLINDER_HEIGHT:=.165
const CYLINDER_CENTER:=Vector3(0.,.0825,0.)
const HANDLE_SIZE:=Vector3(.059,.128,.032)
const HANDLE_CENTER:=Vector3(.1115,.088,0.)
const QUIET_LINEAR:=.032
const QUIET_ANGULAR:=.12
var world:Node3D
var hero:Node3D
var _entries:Dictionary={}
var _surface_count:=0
var _hero_rids:Array[RID]=[]
var _hull:=ConvexPolygonShape3D.new()
var _handle:=BoxShape3D.new()
var _overlap:=PhysicsShapeQueryParameters3D.new()

func setup(host:Node3D,player:Node3D)->void:
	world=host
	hero=player
	_entries.clear()
	_hero_rids.clear()
	if is_instance_valid(hero):_body_rids(hero,_hero_rids)
	_overlap.collision_mask=7
	_overlap.collide_with_bodies=true
	_overlap.collide_with_areas=false
	_overlap.margin=.0003
	# Slightly inset restore probes tolerate solver contact resting on the
	# actual surface, while still disallowing wall or body penetration.
	_hull.points=_tankard_hull(.0015)
	_hull.margin=.001
	_handle.size=HANDLE_SIZE-Vector3.ONE*.002
	_surface_count=_apply_known_oak_surfaces()

func _body_rids(node:Node,out:Array[RID])->void:
	if node is CollisionObject3D:out.append((node as CollisionObject3D).get_rid())
	for child in node.get_children():_body_rids(child,out)

func _apply_known_oak_surfaces()->int:
	var count:=0
	# Fail closed: match exact source box position AND dimensions. Character
	# motion/terrain collision and unknown props retain their old materials.
	for child in world.get_children():
		var parent:=child as MeshInstance3D
		if parent==null:continue
		for member in parent.get_children():
			var body:=member as StaticBody3D
			if body==null:continue
			for c in body.get_children():
				var shape:=c as CollisionShape3D
				if shape==null or not (shape.shape is BoxShape3D):continue
				var size:Vector3=(shape.shape as BoxShape3D).size
				var p:=parent.position
				var key:=""
				if p.is_equal_approx(Vector3(0,.018,7.2)) and size.is_equal_approx(Vector3(9.,.074,9.)):key="oak_plank"
				elif p.is_equal_approx(Vector3(2.9,.45,6.42)) and size.is_equal_approx(Vector3(2.66,.90,.75)):key="oak_table"
				elif absf(p.x+2.75)<.001 and absf(p.y-.82)<.001 and (absf(p.z-7.6)<.001 or absf(p.z-10.2)<.001) and size.is_equal_approx(Vector3(2.02,.13,.96)):key="oak_table"
				elif absf(p.x+2.75)<.001 and absf(p.y-.42)<.001 and size.is_equal_approx(Vector3(2.,.13,.29)):key="oak_plank"
				if not key.is_empty():
					Profiles.apply_static(body,key)
					count+=1
	return count

func surface_count()->int:return _surface_count

func has(id:String)->bool:return _entries.has(id) and is_instance_valid(_entries[id].body)

func body(id:String)->RigidBody3D:return _entries[id].body if has(id) else null

func body_rid(id:String)->RID:return body(id).get_rid() if has(id) else RID()

func rids()->Array[RID]:
	var result:Array[RID]=[]
	for id in _entries:
		if has(id):result.append(body_rid(id))
	return result

func _normalized(pose:Transform3D)->Transform3D:return Transform3D(pose.basis.orthonormalized(),pose.origin)

func _space()->PhysicsDirectSpaceState3D:return world.get_world_3d().direct_space_state

func _ray(a:Vector3,b:Vector3,exclude:Array[RID])->Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(a,b,WORLD_MASK,exclude)
	q.hit_from_inside=true
	return _space().intersect_ray(q)

func _support_below(pose:Transform3D,exclude:Array[RID])->bool:
	var origin:=pose.origin+pose.basis*CYLINDER_CENTER
	var ids:=exclude.duplicate()
	ids.append_array(_hero_rids)
	# Real gravitational release only over an actual reachable physical
	# floor/table. Reject unsupported world void, not arbitrary fallback.
	return not _ray(origin,origin-Vector3.UP*3.0,ids).is_empty()

func _shape_clear(pose:Transform3D,exclude:Array[RID])->bool:
	_overlap.exclude=exclude
	_overlap.motion=Vector3.ZERO
	_overlap.shape=_hull
	_overlap.transform=pose
	if not _space().intersect_shape(_overlap,1).is_empty():return false
	_overlap.shape=_handle
	_overlap.transform=pose*Transform3D(Basis.IDENTITY,HANDLE_CENTER)
	return _space().intersect_shape(_overlap,1).is_empty()

## Actual authored mug radius profile measured from GLB position arrays:
## base .061, y=.008 .068, y=.025/.041 .073, y=.122/.138 .079,
## rim y=.165 .076. 16-sided convex hull with flat bottom; slight
## circumscribed side margin (<=1.6mm) covers polygon chords.
func _tankard_hull(inset:=0.)->PackedVector3Array:
	var points:=PackedVector3Array()
	var sides:=16
	for ring in [Vector2(0.,.061),Vector2(.008,.068),Vector2(.025,.073),Vector2(.041,.073),Vector2(.122,.079),Vector2(.138,.079),Vector2(.165,.076)]:
		var y:float=lerpf(inset,CYLINDER_HEIGHT-inset,ring.x/CYLINDER_HEIGHT)
		var r:float=maxf(.01,ring.y/cos(PI/float(sides))-inset)
		for i in range(sides):
			var angle:=TAU*float(i)/float(sides)
			points.append(Vector3(cos(angle)*r,y,sin(angle)*r))
	return points

func _add_shapes(target:RigidBody3D)->void:
	var hull:=ConvexPolygonShape3D.new()
	hull.points=_tankard_hull()
	hull.margin=.001
	var shell:=CollisionShape3D.new()
	shell.name="TaperedOakHull"
	shell.shape=hull
	target.add_child(shell)
	# Conservative filled handle envelope; no fragile concave collider.
	var box:=BoxShape3D.new()
	box.size=HANDLE_SIZE
	box.margin=.001
	var handle:=CollisionShape3D.new()
	handle.name="IronHandleEnvelope"
	handle.shape=box
	handle.position=HANDLE_CENTER
	target.add_child(handle)

func _create(id:String,holder:Node3D,query_body:StaticBody3D,pose:Transform3D,linear:Vector3,angular:Vector3,resting:bool)->bool:
	if has(id) or not is_instance_valid(holder) or not is_instance_valid(query_body):return false
	var proxy:=RigidBody3D.new()
	proxy.name="PhysicalTankard_"+id
	proxy.collision_layer=0
	proxy.collision_mask=0
	proxy.freeze=true
	Profiles.apply_rigid(proxy,"oak_tankard")
	proxy.center_of_mass_mode=RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	proxy.center_of_mass=Vector3(.008,.080,0.)
	_add_shapes(proxy)
	world.add_child(proxy)
	proxy.global_transform=pose
	# Layer4 is not in player mask3; explicitly except the hero as well
	# because the hero's own layer1 would otherwise be seen by the cup.
	if hero is CollisionObject3D:proxy.add_collision_exception_with(hero as CollisionObject3D)
	proxy.add_collision_exception_with(query_body)
	query_body.collision_layer=0
	proxy.collision_layer=PROP_LAYER
	proxy.collision_mask=PROP_MASK
	proxy.freeze=false
	proxy.linear_velocity=linear
	proxy.angular_velocity=angular
	proxy.sleeping=resting
	holder.global_transform=pose
	_entries[id]={"body":proxy,"holder":holder,"query":query_body,"quiet":.8 if resting else 0.,"anchor":pose}
	return true

func activate(id:String,holder:Node3D,query_body:StaticBody3D,pose:Transform3D,linear:=Vector3.ZERO,angular:=Vector3.ZERO)->bool:
	if not pose.is_finite() or not linear.is_finite() or not angular.is_finite():return false
	if not is_instance_valid(holder) or not is_instance_valid(query_body):return false
	if holder.global_position.distance_to(pose.origin)>.025:return false
	var normal:=_normalized(pose)
	var exclude:Array[RID]=[query_body.get_rid()]
	if not _shape_clear(normal,exclude) or not _support_below(normal,exclude):return false
	# This is a release, not a launch action. Restrict carried hand velocity
	# to gentle movement and bounded spin, while letting gravity do the rest.
	return _create(id,holder,query_body,normal,linear.limit_length(1.5),angular.limit_length(4.),false)

func tick(dt:float)->void:
	for id in _entries.keys():
		var row:Dictionary=_entries[id]
		var rb:=row.body as RigidBody3D
		var node:=row.holder as Node3D
		if not is_instance_valid(rb) or not is_instance_valid(node):continue
		var current:=_normalized(rb.global_transform)
		node.global_transform=current
		if rb.sleeping:
			row.quiet=.8
			row.anchor=current
			continue
		# Supplemental sleep only after a genuinely stationary supported
		# contact window. Native tiny-body contact jitter can report larger
		# instantaneous velocity than actual movement. Require <=6 mm and
		# <=.06 rad over .85s, bounded velocity, and physical support probe.
		var anchor:Transform3D=row.anchor
		var still:=current.origin.distance_to(anchor.origin)<=.006 and current.basis.get_rotation_quaternion().angle_to(anchor.basis.get_rotation_quaternion())<=.06
		if still and rb.linear_velocity.length()<.09 and rb.angular_velocity.length()<.8:
			row.quiet=float(row.quiet)+maxf(dt,0.)
			if float(row.quiet)>=.85:
				var exclude:Array[RID]=[rb.get_rid(),(row.query as StaticBody3D).get_rid()]
				if can_restore(current,exclude):
					rb.linear_velocity=Vector3.ZERO
					rb.angular_velocity=Vector3.ZERO
					rb.sleeping=true
				else:
					row.quiet=0.
					row.anchor=current
		else:
			row.quiet=0.
			row.anchor=current

func settled(id:String)->bool:
	if not has(id):return true
	return body(id).sleeping

func all_settled()->bool:
	for id in _entries:
		if not settled(id):return false
	return true

func pose(id:String)->Variant:
	return _normalized(body(id).global_transform) if has(id) else null

func snapshot(id:String)->Dictionary:
	if not has(id) or not settled(id):return {}
	var p:Transform3D=pose(id)
	var q:=p.basis.get_rotation_quaternion()
	return {"position":[p.origin.x,p.origin.y,p.origin.z],"rotation":[q.x,q.y,q.z,q.w],"dynamic":true}

func decode(row:Dictionary)->Variant:
	if not row.get("position") is Array or not row.get("rotation") is Array:return null
	var p:Array=row.position
	var r:Array=row.rotation
	if p.size()!=3 or r.size()!=4:return null
	for v in p+r:
		if not (v is float or v is int):return null
	var at:=Vector3(float(p[0]),float(p[1]),float(p[2]))
	var q:=Quaternion(float(r[0]),float(r[1]),float(r[2]),float(r[3]))
	if not at.is_finite() or not q.is_finite() or absf(q.length()-1.)>.015:return null
	var local:=world.to_local(at)
	if absf(local.x)>20. or local.z< -30. or local.z>20. or local.y<-.4 or local.y>4.:return null
	return Transform3D(Basis(q.normalized()),at)

func _contact_samples(pose:Transform3D)->Array[Vector3]:
	# Lowest actual hull points and handle corners, including flat base
	# contact centre. This is measured mesh-derived geometry, not an
	# assumed upright base after tipping.
	var pts:Array[Vector3]=[]
	for local in _tankard_hull():pts.append(pose*local)
	pts.append(pose.origin)
	var half:=HANDLE_SIZE*.5
	for x in [-1.,1.]:
		for y in [-1.,1.]:
			for z in [-1.,1.]:pts.append(pose*(HANDLE_CENTER+Vector3(x*half.x,y*half.y,z*half.z)))
	return pts

func support_rids(pose_:Transform3D,exclude:Array[RID])->Array[RID]:
	var p:=_normalized(pose_)
	var supports:Array[RID]=[]
	if not p.is_finite():return supports
	var points:=_contact_samples(p)
	var min_y:=INF
	for contact in points:min_y=minf(min_y,contact.y)
	var ids:=exclude.duplicate()
	ids.append_array(_hero_rids)
	for contact in points:
		if contact.y>min_y+.018:continue
		var hit:=_ray(contact+Vector3.UP*.04,contact-Vector3.UP*.034,ids)
		if not hit.is_empty() and float(hit.normal.y)>.48 and absf(float(hit.position.y)-contact.y)<.017:
			if hit.rid not in supports:supports.append(hit.rid)
	return supports

func can_restore(pose_:Transform3D,exclude:Array[RID])->bool:
	var p:=_normalized(pose_)
	if not p.is_finite():return false
	var supports:=support_rids(p,exclude)
	if supports.is_empty():return false
	if _shape_clear(p,exclude):return true
	# Godot's actual settled cylinder can have ~10 mm allowed contact
	# penetration into its supporting plane. Validate a 14 mm lifted probe
	# AND ensure the exact saved pose overlaps ONLY the measured support,
	# never a neighboring wall, actor or unsupported collision. Restore
	# the original observed pose rather than silently raising the cup.
	var raised:=p
	raised.origin.y+=.014
	if not _shape_clear(raised,exclude):return false
	var support_excluded:=exclude.duplicate()
	support_excluded.append_array(supports)
	return _shape_clear(p,support_excluded)

func restore(id:String,holder:Node3D,query_body:StaticBody3D,p:Transform3D)->bool:
	# Caller prevalidated all poses atomically. Start in the exact tested
	# settled transform, no impulses, no forced upright replacement.
	return _create(id,holder,query_body,_normalized(p),Vector3.ZERO,Vector3.ZERO,true)

func deactivate(id:String)->bool:
	if not has(id):return false
	var row:Dictionary=_entries[id]
	var proxy:RigidBody3D=row.body
	var holder:Node3D=row.holder
	if is_instance_valid(holder):holder.global_transform=_normalized(proxy.global_transform)
	proxy.collision_layer=0
	proxy.collision_mask=0
	proxy.freeze=true
	proxy.queue_free()
	_entries.erase(id)
	# Query owner decides whether this prop is held (0) or placed (4).
	return true

func clear_all()->void:
	for id in _entries.keys():deactivate(id)
