extends SceneTree
const BASE:= "res://assets/characters/citizens/"
const NAMES:=["Ruprecht","Marta","Guard","Porter","Cooper","Agnes"]
var checks:=0
var failures:=0
var portraits:Dictionary={}
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error("NPC CHECK: "+label)
func _initialize()->void:
	call_deferred("run")
func run()->void:
	var selected:=OS.get_cmdline_user_args()
	for model in NAMES:
		if not selected.is_empty() and not selected.has(model):continue
		var sc:=load(BASE+model+".tscn") as PackedScene
		check(sc!=null,model+" scene")
		if sc==null:continue
		var art:=sc.instantiate() as Node3D
		root.add_child(art)
		await process_frame
		check(art.get_current_lod()==0 and art.get_max_lod()>=1,model+" high + low LOD")
		var high:=0
		for lod in [0,1]:
			var ok:bool=art.set_lod(lod)
			check(ok,model+" LOD"+str(lod)+" import")
			if not ok:continue
			check(art.get_node("Visuals").get_child_count()==1,model+" single visual rig")
			var rig:=art.get_character_skeleton() as Skeleton3D
			check(rig!=null and rig.get_bone_count()==57,model+" 57-joint rig")
			if rig==null:continue
			var bm:BoneMap=art.get_humanoid_bone_map()
			var essentials:=["Root","Hips","Spine","Chest","Neck","Head","LeftUpperArm","RightUpperArm","LeftHand","RightHand","LeftUpperLeg","RightUpperLeg","LeftFoot","RightFoot","LeftIndexProximal","RightIndexProximal"]
			var mapped:=true
			for n in essentials:mapped=mapped and bm.get_skeleton_bone_name(n)!=&""
			check(mapped,model+" humanoid core/finger map")
			var clips:Array=art.get_bound_clips()
			check(clips.has(&"Idle_Breathing") and clips.has(&"Walk") and clips.has(&"Talk"),model+" actual required clips")
			var tree:=art.get_node("AnimationTree") as AnimationTree
			for clip in [&"Idle_Breathing",&"Walk",&"Talk"]:
				check(art.play_clip(clip,true),model+" play "+clip)
				tree.advance(0.0)
				var prev:=rig.get_bone_global_pose(rig.find_bone(&"Hips"))
				tree.advance(.39)
				var finite:=true
				for b in range(rig.get_bone_count()):finite=finite and rig.get_bone_global_pose(b).is_finite()
				check(finite and sample_deformation(art,rig),model+" finite animated bones and sampled skin "+clip)
			var stat:=geometry(art)
			check(stat.tris>5000 and stat.tris<100000,model+" mesh budget")
			check(stat.skinned>0 and stat.bad==0 and stat.max_weights<=4,model+" four normalized skin influences")
			check(stat.materials>1 and stat.textured>=2,model+" real textured materials")
			check(stat.bounds.position.y>-.15 and stat.bounds.end.y>1.40 and stat.bounds.end.y<2.10,model+" meter scale and plausible height")
			if lod==0:
				high=stat.tris
				check(art.get_expression_names().size()>=4,model+" actual facial blend shapes")
				var signature:int=stat.fingerprint
				check(not portraits.has(signature),model+" unique skin geometry")
				portraits[signature]=model
			else:
				check(stat.tris<high*.75,model+" explicit reduced LOD")
			print("NPC_ASSET ",model," LOD",lod," triangles=",stat.tris," surfaces=",stat.surfaces," materials=",stat.materials," morphs=",art.get_expression_names().size()," bounds=",stat.bounds," max_weights=",stat.max_weights)
		art.queue_free()
		await process_frame
	print("NPC_STRICT_RESULT ",checks-failures,"/",checks," unique=",portraits.size())
	quit(0 if failures==0 else 1)

func geometry(art:Node3D)->Dictionary:
	var out:Dictionary={"tris":0,"surfaces":0,"materials":0,"textured":0,"bad":0,"max_weights":0,"skinned":0,"bounds":AABB(),"fingerprint":0}
	var materials:Dictionary={}
	var texture_ids:Dictionary={}
	for mi in art.get_mesh_slots().values():
		var mesh:Mesh=mi.mesh
		if mesh==null:continue
		out.bounds=(out.bounds as AABB).merge(mi.global_transform*mi.get_aabb())
		for j in range(mesh.get_surface_count()):
			out.surfaces+=1
			var a:=mesh.surface_get_arrays(j)
			var index=a[Mesh.ARRAY_INDEX]
			var verts:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
			out.tris+=int((index.size() if index!=null and not index.is_empty() else verts.size())/3)
			var mat:=mi.get_active_material(j) as StandardMaterial3D
			if mat!=null:
				materials[mat.get_instance_id()]=true
				if mat.albedo_texture!=null:texture_ids[mat.albedo_texture.get_instance_id()]=true
				if "skin" in mat.resource_name.to_lower() or "skin" in String(mi.name).to_lower():
					out.fingerprint=hash([out.fingerprint,hash(verts)])
			var weights=a[Mesh.ARRAY_WEIGHTS]
			if weights==null or weights.is_empty() or verts.is_empty():continue
			out.skinned+=1
			var stride:=int(weights.size()/verts.size())
			for i in range(verts.size()):
				var count:=0
				var total:=0.0
				for k in range(stride):
					var w:float=weights[i*stride+k]
					total+=w
					if w>0.00001:count+=1
				out.max_weights=maxi(out.max_weights,count)
				if absf(total-1.0)>0.015 or count>4:out.bad+=1
	out.materials=materials.size()
	out.textured=texture_ids.size()
	return out

func sample_deformation(art:Node3D,rig:Skeleton3D)->bool:
	for item in art.get_mesh_slots().values():
		var node:=item as MeshInstance3D
		var mesh:=node.mesh as ArrayMesh
		var skin:=node.skin
		if mesh==null or skin==null:continue
		var matrices:Array[Transform3D]=[]
		for i in range(skin.get_bind_count()):
			var name_:=skin.get_bind_name(i)
			var bone:=rig.find_bone(name_) if name_!=&"" else skin.get_bind_bone(i)
			if bone<0 or bone>=rig.get_bone_count():return false
			matrices.append(rig.get_bone_global_pose(bone)*skin.get_bind_pose(i))
		for s in range(mesh.get_surface_count()):
			var arrays:=mesh.surface_get_arrays(s)
			var vertices=arrays[Mesh.ARRAY_VERTEX]
			var bones=arrays[Mesh.ARRAY_BONES]
			var weights=arrays[Mesh.ARRAY_WEIGHTS]
			if vertices==null or vertices.is_empty() or bones==null or weights==null or weights.is_empty():continue
			var stride:=int(weights.size()/vertices.size())
			var step:=maxi(1,int(vertices.size()/120))
			for vi in range(0,vertices.size(),step):
				var source:Vector3=vertices[vi]
				var posed:=Vector3.ZERO
				for j in range(stride):
					var w:float=weights[vi*stride+j]
					if w<=0.00001:continue
					var id:int=bones[vi*stride+j]
					if id<0 or id>=matrices.size():return false
					posed+=(matrices[id]*source)*w
				if not posed.is_finite() or posed.length()>3.5 or (posed-source).length()>2.2:return false
	return true
