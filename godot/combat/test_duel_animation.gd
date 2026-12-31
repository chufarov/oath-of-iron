extends SceneTree
const DIR="res://combat/"
func _initialize()->void:call_deferred("run")
func run()->void:
	var module:Script=load(DIR+"duel_animation.gd")
	if module==null:push_error("LOADER_FAILED");quit(2);return
	module._data=JSON.parse_string(FileAccess.get_file_as_string(DIR+"duel_animations.json"))
	var checks:=0
	for item in [["hero","res://assets/characters/hero/Hero.glb"],["hero","res://assets/characters/hero/Hero_LOD1.glb"],["hero","res://assets/characters/hero/Hero_LOD2.glb"],["hero","res://assets/characters/hero/Hero_LOD3.glb"],["guard","res://assets/characters/citizens/Guard.glb"],["guard","res://assets/characters/citizens/Guard_LOD1.glb"],["guard","res://assets/characters/citizens/Matthias.glb"],["guard","res://assets/characters/citizens/Matthias_LOD1.glb"]]:
		var profile:String=item[0]
		var path:String=item[1]
		var model=(load(path) as PackedScene).instantiate()
		root.add_child(model)
		var skel:=model.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
		var ap:=model.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
		var old:=ap.get_animation_list().size()
		print("DATA ",module._data.keys()," ",skel.get_bone_count()," root=",ap.root_node," exists=",ap.get_node_or_null(ap.root_node)," bones=",skel.get_concatenated_bone_names())
		for b in module._data.get("bones",[]):
			if skel.find_bone(StringName(b))<0:print("MISSING ",b)
		if not module.install(ap,skel,profile):push_error("INSTALL_FAILED "+profile);quit(2);return
		var defs:Dictionary=module._data.profiles[profile]
		var hand:=skel.find_bone(&"RightHand")
		var checks_here:=0;var max_delta:=0.0;var max_ang:=0.0;var max_limb:=0.0
		for clip in defs:
			var c:Dictionary=defs[clip];var n:int=c.frames.size()
			ap.play(StringName("duel/"+clip))
			var first_feet:Array=[];var max_foot:=0.0;var props:Array=[]
			for i in range(0,n):
				ap.seek(float(i)/float(c.fps),true);ap.advance(0.0)
				skel.force_update_all_bone_transforms()
				for bone in module._data.bones:
					var id:=skel.find_bone(StringName(bone))
					if id<0 and String(bone) in ["Tongue","LeftEye","RightEye"]:id=skel.find_bone(StringName(String(bone)+"_2"))
					var data:Array=c.frames[i][bone]
					var ex:=Vector3(data[0],data[1],data[2]);var qr:=Quaternion(data[3],data[4],data[5],data[6]).normalized()
					max_delta=maxf(max_delta,skel.get_bone_pose_position(id).distance_to(ex));max_ang=maxf(max_ang,skel.get_bone_pose_rotation(id).angle_to(qr))
					if not skel.get_bone_global_pose(id).is_finite():push_error("NONFINITE");quit(2);return
				var feet:Array=[skel.get_bone_global_pose(skel.find_bone("LeftFoot")).origin,skel.get_bone_global_pose(skel.find_bone("RightFoot")).origin]
				if i==0:first_feet=feet
				for j in range(2):max_foot=maxf(max_foot,feet[j].distance_to(first_feet[j]))
				if i==0 or i==roundi((n-1)*.45) or i==roundi((n-1)*.50) or i==n-1:
					var grip:Transform3D=skel.global_transform*skel.get_bone_global_pose(hand)*module.grip_transform(profile)
					props.append([grip.origin,grip.basis.y.normalized()])
				checks_here+=1
			print(profile," ",clip," max foot drift=",max_foot," sample prop origin/direction ",props)
		if ap.get_animation_list().size()!=old+8 or max_delta>.005 or max_ang>.01:push_error("MISMATCH "+profile+" p="+str(max_delta)+" q="+str(max_ang));quit(2);return
		checks+=checks_here;print(path," original clips=",old," total=",ap.get_animation_list().size()," samples=",checks_here," pose p=",max_delta," angle rad=",max_ang)
		model.queue_free();await process_frame
	print("DUEL ANIM PASS ",checks);quit()
