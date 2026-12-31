extends RefCounted
## Offline Blender-authored game animation data. Existing libraries and rigs are untouched.
const PATH := "res://combat/duel_animations.json"
static var _data: Dictionary={}
static var _cache: Dictionary={}
static func _load() -> bool:
	if not _data.is_empty(): return true
	if not FileAccess.file_exists(PATH): return false
	var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary or not parsed.has("profiles"): return false
	_data=parsed
	return true
static func grip_transform(_profile:String="hero")->Transform3D:
	if not _load():return Transform3D.IDENTITY
	var g:Array=_data.get("grip",[])
	if g.size()!=4:return Transform3D.IDENTITY
	return Transform3D(Basis(_v(g[0]),_v(g[1]),_v(g[2])).orthonormalized(),_v(g[3]))
static func _v(a:Array)->Vector3:return Vector3(float(a[0]),float(a[1]),float(a[2]))
static func install(player:AnimationPlayer,skeleton:Skeleton3D,profile:String="hero")->bool:
	if not is_instance_valid(player) or not is_instance_valid(skeleton) or not _load(): return false
	if not _data.profiles.has(profile) or skeleton.get_bone_count()!=_data.bones.size():return false
	var actual:Dictionary={}
	for bone in _data.bones:
		var id:=skeleton.find_bone(StringName(bone))
		if id<0 and String(bone) in ["Tongue","LeftEye","RightEye"]:id=skeleton.find_bone(StringName(String(bone)+"_2"))
		if id<0:return false
		actual[bone]=skeleton.get_bone_name(id)
	var trackroot:=player.get_node_or_null(player.root_node)
	if not is_instance_valid(trackroot):return false
	var prefix:=String(trackroot.get_path_to(skeleton))
	var key:=profile+"@"+prefix+"@"+str(actual.get("Tongue","Tongue"))+"@"+str(actual.get("LeftEye","LeftEye"))+"@"+str(actual.get("RightEye","RightEye"))
	var lib:AnimationLibrary=_cache.get(key,null)
	if lib==null:
		lib=AnimationLibrary.new()
		var clips:Dictionary=_data.profiles[profile]
		for clip in clips:
			var data:Dictionary=clips[clip]
			var anim:=Animation.new()
			anim.length=float(data.duration)
			anim.step=1.0/float(data.fps)
			anim.loop_mode=Animation.LOOP_LINEAR if bool(data.loop) else Animation.LOOP_NONE
			var frames:Array=data.frames
			for bone in _data.bones:
				var path:=NodePath(prefix+":"+String(actual[bone]))
				var p:=anim.add_track(Animation.TYPE_POSITION_3D)
				var r:=anim.add_track(Animation.TYPE_ROTATION_3D)
				anim.track_set_path(p,path)
				anim.track_set_path(r,path)
				anim.track_set_interpolation_type(p,Animation.INTERPOLATION_LINEAR)
				anim.track_set_interpolation_type(r,Animation.INTERPOLATION_LINEAR)
				var prev:=Quaternion.IDENTITY
				for i in frames.size():
					var v:Array=frames[i][bone]
					var q:=Quaternion(float(v[3]),float(v[4]),float(v[5]),float(v[6])).normalized()
					if i>0 and prev.dot(q)<0.0:q=-q
					prev=q
					var t:=float(i)/float(data.fps)
					anim.position_track_insert_key(p,t,_v(v))
					anim.rotation_track_insert_key(r,t,q)
			lib.add_animation(StringName(clip),anim)
		if not lib.has_animation(&"Idle"):lib.add_animation(&"Idle",lib.get_animation(&"Guard"))
		_cache[key]=lib
	if player.has_animation_library(&"duel"):
		player.remove_animation_library(&"duel")
	player.add_animation_library(&"duel",lib)
	return true
