extends RefCounted
## Every continuous gait is a baked authored animation. Normalize the phase
## of each cycle to one second inside a separate library; original clips are
## left untouched and remain available for cutscenes, QA and action states.
const RUN_POINTS := [[&"Idle",0.0],[&"Slow_Walk",.85],[&"Walk",1.55],[&"Fast_Walk",2.05],[&"Run",3.35],[&"Sprint",4.65]]
const CROUCH_POINTS := [[&"Crouch",0.0],[&"Crouch_Walk",.90]]
const GAITS := [&"Slow_Walk",&"Walk",&"Fast_Walk",&"Run",&"Sprint",&"Walk_Back",&"Strafe_Left",&"Strafe_Right",&"Crouch_Walk",&"Crouch_Back",&"Crouch_Strafe_Left",&"Crouch_Strafe_Right"]
var lengths: Dictionary = {}
var aliases: Dictionary = {}
var player: AnimationPlayer

func _init(p: AnimationPlayer, names: Dictionary):
	player=p
	aliases=names

func build_phase_library() -> void:
	var library := AnimationLibrary.new()
	if player.has_animation_library(&"phase"):
		player.remove_animation_library(&"phase")
	for clip in GAITS:
		if not aliases.has(clip):
			continue
		var anim:=player.get_animation(aliases[clip])
		if anim==null or anim.length<.05:continue
		lengths[clip]=anim.length
		var normalized:=anim.duplicate(true) as Animation
		var scale:=1.0/anim.length
		if scale>1.0:normalized.length=1.0
		for t in range(normalized.get_track_count()):
			var size:=normalized.track_get_key_count(t)
			# Retiming in order avoids overwriting keys as their times move.
			for j in range(size):
				var i:=size-1-j if scale>1.0 else j
				var tm:=normalized.track_get_key_time(t,i)
				normalized.track_set_key_time(t,i,tm*scale)
		normalized.length=1.0
		normalized.step=1.0/30.0
		normalized.loop_mode=Animation.LOOP_LINEAR
		library.add_animation(clip,normalized)
	player.add_animation_library(&"phase",library)

func clip_node(clip: StringName, phase := true) -> AnimationNodeAnimation:
	var node:=AnimationNodeAnimation.new()
	node.animation=StringName("phase/"+String(clip)) if phase and lengths.has(clip) else aliases.get(clip,aliases[&"Idle"])
	return node

func forward_node(points: Array) -> AnimationNodeBlendSpace1D:
	var b:=AnimationNodeBlendSpace1D.new()
	b.min_space=0.0
	b.max_space=points.back()[1]
	b.sync=true
	for p in points:
		b.add_blend_point(clip_node(p[0]),p[1],-1,p[0])
	return b

func state(crouched: bool) -> AnimationNodeBlendTree:
	var direction:=AnimationNodeBlendSpace2D.new()
	direction.sync=true
	direction.min_space=Vector2(-1,-1)
	direction.max_space=Vector2.ONE
	var idle:=&"Crouch" if crouched else &"Idle"
	direction.add_blend_point(clip_node(idle),Vector2.ZERO,-1,&"idle")
	direction.add_blend_point(forward_node(CROUCH_POINTS if crouched else RUN_POINTS),Vector2(0,1),-1,&"forward")
	direction.add_blend_point(clip_node(&"Crouch_Back" if crouched else &"Walk_Back"),Vector2(0,-1),-1,&"back")
	direction.add_blend_point(clip_node(&"Crouch_Strafe_Left" if crouched else &"Strafe_Left"),Vector2(-1,0),-1,&"left")
	direction.add_blend_point(clip_node(&"Crouch_Strafe_Right" if crouched else &"Strafe_Right"),Vector2(1,0),-1,&"right")
	var tree:=AnimationNodeBlendTree.new()
	tree.add_node(&"Direction",direction,Vector2(0,0))
	tree.add_node(&"Cadence",AnimationNodeTimeScale.new(),Vector2(230,0))
	tree.connect_node(&"Cadence",0,&"Direction")
	tree.connect_node(&"output",0,&"Cadence")
	return tree

func _forward_sample(speed: float, crouched: bool) -> Array:
	var points:=CROUCH_POINTS if crouched else RUN_POINTS
	if speed<.02:return [points[0][0],1.0]
	# First point is stationary; keep the lowest movement cadence continuous.
	for i in range(1,points.size()):
		if speed<=points[i][1] or i==points.size()-1:
			var a:Array=points[maxi(i-1,1)]
			var b:Array=points[i]
			var weight:=clampf(inverse_lerp(a[1],b[1],speed),0.0,1.0) if a[1]!=b[1] else 0.0
			var fa:=1.0/float(lengths.get(a[0],1.0))
			var fb:=1.0/float(lengths.get(b[0],1.0))
			return [b[0] if weight>=.5 else a[0],lerpf(fa,fb,weight)]
	return [points.back()[0],1.0]

# Direction blending uses an L1-normalized diamond, which is exactly the
# convex hull of the four authored directions. Idle weight follows speed.
# Axes are +x right, +y forward. Forward speed interpolates actual gait.
func parameters(local: Vector2, crouched: bool) -> Dictionary:
	var speed:=local.length()
	var direction:=Vector2.ZERO
	if speed>.02:
		direction=local/(absf(local.x)+absf(local.y))
		direction*=minf(speed/(.63 if crouched else .75),1.0)
	var fw:=maxf(local.y,0.0)
	var sample:=_forward_sample(fw,crouched)
	var side_clip:= (&"Crouch_Strafe_Right" if local.x>=0 else &"Crouch_Strafe_Left") if crouched else (&"Strafe_Right" if local.x>=0 else &"Strafe_Left")
	var zclip: StringName= sample[0] if local.y>=0.0 else (&"Crouch_Back" if crouched else &"Walk_Back")
	var fz:= float(sample[1]) if local.y>=0.0 else 1.0/float(lengths.get(zclip,1.0))
	var fx:=1.0/float(lengths.get(side_clip,1.0))
	var mix:=absf(local.x)/(absf(local.x)+absf(local.y)) if speed>.02 else 0.0
	var cadence:=lerpf(fz,fx,mix)
	if speed<.10:cadence=1.0
	# When pure forward, phase and stance model match the dominant clip.
	var clip: StringName= &"Crouch" if crouched else &"Idle"
	var path: String="idle"
	if speed>.10:
		if mix>.15 and mix<.85:
			clip=&"Directional"
			path="forward/"+String(sample[0]) if local.y>=0 else "back"
		elif mix>=.85:
			clip=side_clip;path="right" if local.x>=0 else "left"
		else:
			clip=zclip
			path="forward/"+String(sample[0]) if local.y>=0 else "back"
	return {"direction":direction,"forward":fw,"cadence":clampf(cadence,.5,2.6),"dominant":clip,"path":path}
