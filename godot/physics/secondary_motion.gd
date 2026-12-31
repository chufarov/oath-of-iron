extends RefCounted
const PIVOT:=Vector3(.1966,1.023,.0624)
const OUT_MAX:=PI/30.0
const FORE_MAX:=PI/60.0
const STEP:=1.0/240.0
const STIFFNESS:=95.0
const DAMPING:=15.5
var enabled:=true

func set_enabled(value:bool)->void:
	if enabled==value:return
	enabled=value
	reset()

var controller:Node3D
var body:CollisionObject3D
var collider:CollisionShape3D
var skeleton:Skeleton3D
var pouch:MeshInstance3D
var original_skin:Skin
var local_skin:Skin
var original_bind:=Transform3D.IDENTITY
var hip:=-1
var bind:=-1
var corners:Array[Vector3]=[]
var angle:=Vector2.ZERO
var angular_velocity:=Vector2.ZERO
var applied_angle:=Vector2.ZERO
var blocked_samples:=0
var accumulator:=0.0
var _sampled:=false
var _last_velocity:=Vector3.ZERO
var _last_position:=Vector3.ZERO
var _last_yaw:=0.0
var _last_turn:=0.0
var _last_grounded:=true

func is_bound()->bool:
	return is_instance_valid(pouch) and is_instance_valid(skeleton) and local_skin!=null and bind>=0 and hip>=0

func setup(hero:Node3D,movement_body:CollisionObject3D)->bool:
	if is_instance_valid(controller) and controller.visual_changed.is_connected(_changed):controller.visual_changed.disconnect(_changed)
	_detach()
	controller=hero
	body=movement_body
	if not is_instance_valid(controller) or not controller.has_method("get_mesh_slots") or not is_instance_valid(body):return false
	_find_capsule()
	if not is_instance_valid(collider):return false
	controller.visual_changed.connect(_changed)
	return _bind()

func _find_capsule()->void:
	collider=null
	if not is_instance_valid(body):return
	for child in body.get_children():
		if child is CollisionShape3D and not child.disabled and child.shape is CapsuleShape3D:
			collider=child
			return

func _detach()->void:
	if is_instance_valid(pouch) and pouch.skin==local_skin:pouch.skin=original_skin
	pouch=null
	skeleton=null
	original_skin=null
	local_skin=null
	hip=-1
	bind=-1
	corners.clear()
	reset()

func _changed(_lod:int,_skeleton:Skeleton3D)->void:
	_detach()
	_bind()

func _bind()->bool:
	var slots:Dictionary=controller.get_mesh_slots()
	pouch=slots.get(&"BeltPouch") as MeshInstance3D
	skeleton=controller.get_character_skeleton() as Skeleton3D
	if not is_instance_valid(pouch) or not is_instance_valid(skeleton) or pouch.mesh==null or pouch.skin==null:return false
	hip=skeleton.find_bone(&"Hips")
	if hip<0:return false
	original_skin=pouch.skin
	for i in range(original_skin.get_bind_count()):
		if original_skin.get_bind_name(i)==&"Hips" or (original_skin.get_bind_name(i)==&"" and original_skin.get_bind_bone(i)==hip):
			bind=i
			break
	if bind<0:return false
	var vertex_count:=0
	for s in range(pouch.mesh.get_surface_count()):
		var a:Array=pouch.mesh.surface_get_arrays(s)
		if a[Mesh.ARRAY_VERTEX]==null or a[Mesh.ARRAY_BONES]==null or a[Mesh.ARRAY_WEIGHTS]==null:return false
		var vertices:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var bones:PackedInt32Array=a[Mesh.ARRAY_BONES]
		var weights:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		if vertices.is_empty() or bones.size()!=weights.size():return false
		var stride:=int(bones.size()/vertices.size())
		if stride not in [4,8] or bones.size()!=stride*vertices.size():return false
		for k in range(vertices.size()):
			var sum:=0.0
			for q in range(stride):
				var w:=weights[k*stride+q]
				if w>0.00001:
					if bones[k*stride+q]!=bind:return false
					sum+=w
			if absf(sum-1.0)>.001:return false
		vertex_count+=vertices.size()
	if vertex_count<=0:return false
	original_bind=original_skin.get_bind_pose(bind)
	local_skin=original_skin.duplicate() as Skin
	if local_skin==null:return false
	pouch.skin=local_skin
	var box:=pouch.mesh.get_aabb()
	for x in [box.position.x,box.end.x]:
		for y in [box.position.y,box.end.y]:
			for z in [box.position.z,box.end.z]:corners.append(Vector3(x,y,z))
	reset()
	return true

static func correction(a:Vector2)->Transform3D:
	var basis:=Basis(Vector3.BACK,a.x)*Basis(Vector3.RIGHT,a.y)
	return Transform3D(basis,PIVOT-basis*PIVOT)

func reset()->void:
	angle=Vector2.ZERO
	angular_velocity=Vector2.ZERO
	accumulator=0.0
	_sampled=false
	if local_skin!=null and bind>=0 and applied_angle!=Vector2.ZERO:local_skin.set_bind_pose(bind,original_bind)
	applied_angle=Vector2.ZERO

func _integrate(target:Vector2,dt:float)->void:
	accumulator+=minf(dt,.10)
	while accumulator+0.0000001>=STEP:
		accumulator=maxf(0.,accumulator-STEP)
		var accel:Vector2=(target-angle)*STIFFNESS-angular_velocity*DAMPING
		angular_velocity+=accel*STEP
		angle+=angular_velocity*STEP
		if angle.x<0.0 or angle.x>OUT_MAX:
			angle.x=clampf(angle.x,0.,OUT_MAX)
			angular_velocity.x=0.
		if absf(angle.y)>FORE_MAX:
			angle.y=clampf(angle.y,-FORE_MAX,FORE_MAX)
			angular_velocity.y=0.
	if target.length_squared()<1e-12 and angle.length_squared()<1e-10 and angular_velocity.length_squared()<1e-10:
		angle=Vector2.ZERO
		angular_velocity=Vector2.ZERO

func _fits_capsule(candidate:Transform3D)->bool:
	if not is_instance_valid(collider) or collider.disabled or not collider.shape is CapsuleShape3D:_find_capsule()
	if not is_instance_valid(collider):return false
	var shape:=collider.shape as CapsuleShape3D
	var radius:=shape.radius-.006
	var half_line:=maxf(0.,shape.height*.5-shape.radius)
	var to_capsule:=collider.global_transform.affine_inverse()*skeleton.global_transform*skeleton.get_bone_global_pose(hip)*candidate
	for corner in corners:
		var p:=to_capsule*corner
		var nearest:=Vector3(0.,clampf(p.y,-half_line,half_line),0.)
		if p.distance_squared_to(nearest)>radius*radius:return false
	return true

func tick(dt:float,world_velocity:Vector3,yaw:float,grounded:bool)->void:
	if not enabled or not is_bound() or not is_instance_valid(body):return
	if not is_finite(dt) or dt<=0.0 or dt>.15 or not world_velocity.is_finite() or not is_finite(yaw):reset();return
	var p:=body.global_position
	if not _sampled or p.distance_to(_last_position)>1.2:
		reset()
		_sampled=true
		_last_velocity=world_velocity
		_last_position=p
		_last_yaw=yaw
		_last_turn=0.
		_last_grounded=grounded
		return
	var turn:=clampf(angle_difference(_last_yaw,yaw)/dt,-7.,7.)
	var angular_accel:=clampf((turn-_last_turn)/dt,-20.,20.)
	var acc:=((world_velocity-_last_velocity)/dt).limit_length(24.).rotated(Vector3.UP,-yaw)
	var target:=Vector2(clampf(atan2(-acc.x+PIVOT.x*turn*turn,9.81)*.24,0.,OUT_MAX),clampf(atan2(acc.z+PIVOT.x*angular_accel,9.81)*.22,-FORE_MAX,FORE_MAX))
	if grounded and not _last_grounded:
		angular_velocity.x+=clampf(-_last_velocity.y*.07,0.,.24)
	_last_velocity=world_velocity
	_last_position=p
	_last_yaw=yaw
	_last_turn=turn
	_last_grounded=grounded
	_integrate(target,dt)
	var candidate:=original_bind*correction(angle)
	if angle!=Vector2.ZERO and not _fits_capsule(candidate):
		blocked_samples+=1
		angle=Vector2.ZERO
		angular_velocity=Vector2.ZERO
		candidate=original_bind
	if angle!=applied_angle:
		local_skin.set_bind_pose(bind,candidate)
		applied_angle=angle
