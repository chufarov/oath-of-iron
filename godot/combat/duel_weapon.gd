extends Node3D
## Render-only game prop; contact geometry is read from the same visible blade.
## A separate collision proxy is enabled only during the simulated guard.
var blade_start:=Marker3D.new()
var blade_end:=Marker3D.new()
var guard_body:=StaticBody3D.new()
var guard_shape:=CollisionShape3D.new()
var _guard_capsule:=CapsuleShape3D.new()
var _rig:Skeleton3D
var _hand:=-1
var _grip:=Transform3D.IDENTITY
var _steel:=StandardMaterial3D.new()
var _wood:=StandardMaterial3D.new()
func setup(rig:Skeleton3D,grip_pose:Transform3D)->bool:
	_rig=rig;_hand=rig.find_bone(&"RightHand");_grip=grip_pose
	if _hand<0:return false
	name="TrainingBlade"
	_steel.albedo_color=Color("#b0ae9f");_steel.metallic=.72;_steel.roughness=.36
	_wood.albedo_color=Color("#453b2f");_wood.roughness=.92
	# Small, bevelled game mesh, not a physical manufacturing model.
	var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES);st.set_material(_steel)
	var rings:Array[Array]=[]
	for row in [[.10,.033,.011],[.25,.031,.011],[.79,.019,.008],[.94,.004,.003]]:
		var y:float=row[0];var x:float=row[1];var z:float=row[2]
		rings.append([Vector3(-x,y,0),Vector3(0,y,-z),Vector3(x,y,0),Vector3(0,y,z)])
	for i in range(rings.size()-1):
		for j in range(4):
			var k:=(j+1)%4
			for p in [rings[i][j],rings[i+1][j],rings[i+1][k],rings[i][j],rings[i+1][k],rings[i][k]]:st.add_vertex(p)
	for points in [[rings[0][0],rings[0][1],rings[0][2],rings[0][0],rings[0][2],rings[0][3]],[rings[-1][0],rings[-1][2],rings[-1][1],rings[-1][0],rings[-1][3],rings[-1][2]]]:
		for p in points:st.add_vertex(p)
	st.generate_normals()
	var blade:=MeshInstance3D.new();blade.mesh=st.commit();add_child(blade)
	_part(Vector3(.23,.035,.038),Vector3(0,.082,0),_steel)
	_part(Vector3(.044,.17,.041),Vector3(0,-.015,0),_wood)
	_part(Vector3(.075,.054,.052),Vector3(0,-.12,0),_steel)
	add_child(blade_start);blade_start.position=Vector3(0,.10,0)
	add_child(blade_end);blade_end.position=Vector3(0,.94,0)
	guard_body.collision_mask=0;guard_body.collision_layer=0
	guard_body.name="GuardContact"
	guard_shape.shape=_guard_capsule;_guard_capsule.radius=.032;_guard_capsule.height=.84
	guard_body.add_child(guard_shape);add_child(guard_body)
	guard_shape.position.y=.52
	sync(false)
	return true
func _part(size:Vector3,at:Vector3,mat:Material)->void:
	var b:=BoxMesh.new();b.size=size;b.material=mat
	var m:=MeshInstance3D.new();m.mesh=b;add_child(m);m.position=at
func sync(defending:bool)->bool:
	if not is_instance_valid(_rig) or _hand<0:return false
	_rig.force_update_all_bone_transforms()
	global_transform=_rig.global_transform*_rig.get_bone_global_pose(_hand)*_grip
	force_update_transform()
	guard_body.force_update_transform()
	guard_body.collision_layer=4 if defending else 0
	return true
func points()->Array[Vector3]:return [blade_start.global_position,blade_end.global_position]
