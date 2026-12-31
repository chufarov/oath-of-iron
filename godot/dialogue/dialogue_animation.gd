extends RefCounted
## Encounter presentation only. The game still owns motion, focus, camera,
## dialogue state and the single NPC scheduler advance per physics tick.
## Call tick after scheduling NPC pose; use is_actor_speaking for active,
## retaining priority for the focused actor even while listening.

# Target-aware look is an additive SkeletonModifier; no animation tree advance.
class DialogueGaze extends SkeletonModifier3D:
	var target_world := Vector3.ZERO
	var head_id := -1
	var eyes: Array[int] = []
	var rest_head := Basis.IDENTITY
	var look := Vector2.ZERO
	func _ready() -> void:
		var rig := get_skeleton()
		if rig == null: return
		head_id = rig.find_bone(&"Head")
		if head_id >= 0:
			rest_head = rig.get_bone_global_rest(head_id).basis.orthonormalized()
		for prefix in ["LeftEye","RightEye"]:
			for id in range(rig.get_bone_count()):
				if String(rig.get_bone_name(id)).begins_with(prefix):
					eyes.append(id)
					break
	func _process_modification_with_delta(delta:float) -> void:
		var rig := get_skeleton()
		if rig == null or head_id < 0 or eyes.size()!=2:return
		var head := rig.get_bone_global_pose(head_id)
		var head_basis := head.basis.orthonormalized()
		var direction := rig.to_local(target_world)-head.origin
		if direction.length_squared()<.001:return
		# Convert current head-local direction back to canonical rest axes.
		# The model's forward is -Z; head axes are calibrated from imported rest.
		var canonical := rest_head * (head_basis.inverse()*direction.normalized())
		var desired := Vector2.ZERO
		if canonical.z < -.10:
			desired.x = clampf(atan2(-canonical.x,-canonical.z),-.24,.24)
			desired.y = clampf(atan2(canonical.y,Vector2(canonical.x,canonical.z).length()),-.14,.14)
		look=look.lerp(desired,1.0-exp(-16.0*maxf(0.0,delta)))
		var inv_rest := rest_head.inverse()
		var yaw_axis := head_basis*(inv_rest*Vector3.UP)
		var pitch_axis := head_basis*(inv_rest*Vector3.RIGHT)
		var rotation := Basis(Quaternion(yaw_axis.normalized(),look.x))*Basis(Quaternion(pitch_axis.normalized(),look.y))
		for id in eyes:
			var parent := rig.get_bone_parent(id)
			if parent<0:continue
			var global_pose := rig.get_bone_global_pose(id)
			var parent_pose := rig.get_bone_global_pose(parent)
			var local := parent_pose.basis.inverse()*rotation*global_pose.basis
			rig.set_bone_pose_rotation(id,local.orthonormalized().get_rotation_quaternion())

# Face channels are actual imported morphs, resolved once per visual rig.
# No fabricated visemes, no face-resource edits or permanent controller overrides.
class FaceLayer extends RefCounted:
	var rig:Skeleton3D
	var controller:Node3D
	var records:Array[Dictionary] = []
	var clock := 0.0
	var next_blink := 2.8
	var blink_start := -4.0
	var amount := 0.0
	var rng := RandomNumberGenerator.new()
	var is_hero := false
	const CHANNELS := ["blinkleft","blinkright","browinnerup","browinnerupleft","browinnerupright","browouterupleft","browouterupright","browdownleft","browdownright","smile","smileleft","smileright","mouthsmileleft","mouthsmileright","frownleft","frownright","mouthfrownleft","mouthfrownright"]
	func bind(art:Node3D,skel:Skeleton3D,hero:bool) -> void:
		restore()
		controller=art
		rig=skel
		is_hero=hero
		rng.seed=String(art.name).hash()+int(hero)*19
		next_blink=clock+rng.randf_range(1.7,3.8)
		if art.has_method("get_mesh_slots"):
			for node in art.get_mesh_slots().values():
				var mi := node as MeshInstance3D
				if mi==null or not mi.mesh is ArrayMesh:continue
				for i in range(mi.mesh.get_blend_shape_count()):
					var actual_name:StringName=mi.mesh.get_blend_shape_name(i)
					var canonical:=String(actual_name).to_lower().replace("_","")
					if canonical not in CHANNELS:continue
					if hero and canonical.begins_with("blink"):continue # hero already has blink
					var existing:=mi.get_blend_shape_value(i)
					records.append({"mesh":mi,"index":i,"name":canonical,"actual_name":actual_name,"base":existing,"last":existing,"overlay":0.0})
	func restore()->void:
		for row in records:
			var node:=row.mesh as MeshInstance3D
			if is_instance_valid(node):
				# Only revert our last write; never clobber another layer.
				if is_equal_approx(node.get_blend_shape_value(row.index),float(row.last)):
					node.set_blend_shape_value(row.index,row.base)
		records.clear()
		rig=null
		controller=null
	func apply(dt:float, emotion:String, speaking:bool)->void:
		clock+=maxf(dt,0.0)
		if clock>=next_blink:
			blink_start=clock
			next_blink=clock+rng.randf_range(2.6,4.7)
		var t:=clock-blink_start
		var blink:=sin(PI*t/.18) if t>=0.0 and t<.18 else 0.0
		var target:=1.0 if emotion!="calm" and emotion!="neutral" else 0.0
		amount=lerpf(amount,target,1.0-exp(-6.0*maxf(dt,0.0)))
		for row in records:
			var node:=row.mesh as MeshInstance3D
			if not is_instance_valid(node):continue
			# Imported clips may author this channel. Preserve the new value and
			# never force an existing explicitly set expression.
			if is_instance_valid(controller):
				var manual=controller.get("_expressions")
				if manual is Dictionary and manual.has(row.actual_name):continue
			var current:=node.get_blend_shape_value(row.index)
			if not is_equal_approx(current,float(row.last)):row.base=current
			var name_:String=row.name
			var value:=0.0
			if name_.begins_with("blink"):
				value=blink
			elif emotion in ["worry","sad","concern","fear"] and "browinnerup" in name_:
				value=.27*amount
			elif emotion in ["anger","stern","suspicion","suspicious","distrust","threat","contempt"] and "browdown" in name_:
				value=.23*amount
			elif emotion in ["surprise","surprised"] and "brow" in name_ and "up" in name_:
				value=.25*amount
			elif emotion in ["warm","happy","friendly","smile","joy"] and "smile" in name_:
				value=.17*amount
			elif emotion in ["thoughtful","tired","fatigue"] and "browinnerup" in name_:
				value=.10*amount
			elif emotion in ["sad","worry","concern"] and "frown" in name_:
				value=.13*amount
			if not name_.begins_with("blink") and not speaking:value*=.65
			if not name_.begins_with("blink"):
				row.overlay=lerpf(float(row.overlay),value,1.0-exp(-8.0*maxf(dt,0.0)))
				value=float(row.overlay)
			var result:=maxf(float(row.base),value)
			if not is_equal_approx(current,result):node.set_blend_shape_value(row.index,result)
			row.last=node.get_blend_shape_value(row.index)

var _game:Node3D
var _actor:Node3D
var _hero_controller:Node3D
var _npc_controller:Node3D
var _hero_gaze:DialogueGaze
var _npc_gaze:DialogueGaze
var _hero_face:=FaceLayer.new()
var _npc_face:=FaceLayer.new()
var _hero_speaking:=false
var _emotion:="calm"
var _gesture:="talk"
var _active:=false

func begin(game:Node3D,actor:Node3D)->void:
	if _active and game==_game and actor==_actor:return
	end()
	if not is_instance_valid(game) or not is_instance_valid(actor):return
	_game=game
	_actor=actor
	_hero_controller=game.get("hero_controller") as Node3D
	_npc_controller=actor.get_meta("innkeeper_controller") as Node3D if actor.has_meta("innkeeper_controller") else null
	_hero_speaking=false
	_emotion="calm"
	_gesture="talk"
	_active=true
	if is_instance_valid(_hero_controller) and _hero_controller.has_method("set_dialogue_pose"):
		_hero_controller.set_dialogue_pose(false)

func set_speaker(hero_speaking:bool,emotion:String="calm",gesture:String="talk")->void:
	_hero_speaking=hero_speaking
	_emotion=emotion.to_lower()
	_gesture=gesture.to_lower()
	if is_instance_valid(_hero_controller) and _hero_controller.has_method("set_dialogue_pose"):
		_hero_controller.set_dialogue_pose(_hero_speaking and _gesture not in ["listen","pause","silent","none"])

func is_active()->bool:
	return _active and is_instance_valid(_actor) and is_instance_valid(_game)

func is_actor_speaking(actor:Node3D)->bool:
	return is_active() and actor==_actor and not _hero_speaking and _gesture not in ["listen","pause","silent","none"]

func _release_gaze(gaze:DialogueGaze)->void:
	if is_instance_valid(gaze):
		gaze.active=false
		gaze.queue_free()

func _ensure_gaze(art:Node3D,gaze:DialogueGaze,face:FaceLayer,hero:bool)->DialogueGaze:
	if not is_instance_valid(art) or not art.has_method("get_character_skeleton"):return null
	var skel:=art.get_character_skeleton() as Skeleton3D
	if not is_instance_valid(skel):return null
	if is_instance_valid(gaze) and gaze.get_parent()==skel:return gaze
	_release_gaze(gaze)
	face.bind(art,skel,hero)
	var new_gaze:=DialogueGaze.new()
	new_gaze.name="EncounterGaze"
	# Set disabled while attaching, to avoid a transient target at world zero.
	new_gaze.active=false
	skel.add_child(new_gaze)
	return new_gaze

func tick(dt:float)->void:
	if not is_active():
		end()
		return
	var model:=_game.get("hero_model") as Node3D
	var body:=_game.get("hero") as Node3D
	if not is_instance_valid(model) or not is_instance_valid(body):return
	var head:=_actor.get_meta("head") as Node3D if _actor.has_meta("head") else null
	var target:=head.global_position if is_instance_valid(head) else _actor.global_position+Vector3.UP*1.6
	var hero_eye:=body.global_position+Vector3.UP*1.6
	if is_instance_valid(_hero_controller):
		if _hero_controller.has_method("get_eye_local"):
			var local_eye:Vector3=_hero_controller.get_eye_local()
			hero_eye=model.to_global(local_eye)
		if _hero_controller.has_method("set_dialogue_pose"):
			_hero_controller.set_dialogue_pose(_hero_speaking and _gesture not in ["listen","pause","silent","none"])
		# This is visual body heading only; do not touch player collision/yaw.
		var offset:=target-model.global_position
		if offset.x*offset.x+offset.z*offset.z>.004:
			model.rotation.y=lerp_angle(model.rotation.y,atan2(-offset.x,-offset.z),1.0-exp(-5.0*dt))
		_hero_gaze=_ensure_gaze(_hero_controller,_hero_gaze,_hero_face,true)
		if is_instance_valid(_hero_gaze):
			_hero_gaze.target_world=target
			_hero_gaze.active=not _hero_controller.is_first_person()
			if _hero_gaze.active:_hero_face.apply(dt,_emotion if _hero_speaking else "calm",_hero_speaking)
	if is_instance_valid(_npc_controller):
		_npc_gaze=_ensure_gaze(_npc_controller,_npc_gaze,_npc_face,false)
		if is_instance_valid(_npc_gaze):
			_npc_gaze.target_world=hero_eye
			_npc_gaze.active=true
			_npc_face.apply(dt,_emotion if not _hero_speaking else "thoughtful",not _hero_speaking)

func end()->void:
	if is_instance_valid(_hero_controller) and _hero_controller.has_method("end_dialogue_pose"):
		_hero_controller.end_dialogue_pose()
	_release_gaze(_hero_gaze)
	_release_gaze(_npc_gaze)
	_hero_gaze=null
	_npc_gaze=null
	_hero_face.restore()
	_npc_face.restore()
	_game=null
	_actor=null
	_hero_controller=null
	_npc_controller=null
	_active=false
	_hero_speaking=false
