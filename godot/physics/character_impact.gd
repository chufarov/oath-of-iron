extends RefCounted
## A small, event-driven angular spring on the actual spine, layered after
## authored animation. Not an Active Ragdoll; pelvis and feet retain their
## authority and there is no invented push/knockdown or combat mechanic.
const STIFFNESS:=82.
const DAMPING:=15.
const MAX_ANGLE:=deg_to_rad(5.5)
const INERTIA:=10.0 # approximate upper-body yaw/pitch inertia, kg m^2
class ImpactModifier extends SkeletonModifier3D:
	var spine:=-1
	var angle:=0.
	var angular_velocity:=0.
	var axis:=Vector3.RIGHT
	var peak:=0.
	func excite(world_axis:Vector3,impulse:float):
		var rig:=get_skeleton()
		if not is_instance_valid(rig):return
		axis=(rig.global_basis.inverse()*world_axis).normalized()
		angular_velocity=clampf(angular_velocity+impulse*.24/INERTIA,-1.05,1.05)
		active=true
	func _process_modification_with_delta(delta:float)->void:
		var rig:=get_skeleton()
		if not is_instance_valid(rig) or spine<0:return
		var dt:=minf(maxf(delta,0.),.1)
		var count:=maxi(1,ceili(dt*240.))
		for i in range(count):
			var step:=dt/float(count)
			angular_velocity+=(-STIFFNESS*angle-DAMPING*angular_velocity)*step
			angle+=angular_velocity*step
			if absf(angle)>MAX_ANGLE:angle=clampf(angle,-MAX_ANGLE,MAX_ANGLE);angular_velocity=0.
		peak=maxf(peak,absf(angle))
		if absf(angle)<.0001 and absf(angular_velocity)<.0001:
			angle=0.;angular_velocity=0.;active=false
			return
		var pose:=rig.get_bone_global_pose(spine)
		pose.basis=Basis(axis,angle)*pose.basis
		rig.set_bone_global_pose(spine,pose)
var active:Dictionary={}
func react(actor:Node3D,event:Dictionary)->bool:
	if not is_instance_valid(actor) or not actor.has_meta("rig"):return false
	var rig:=actor.get_meta("rig") as Skeleton3D
	if not is_instance_valid(rig):return false
	var spine:=rig.find_bone(&"Spine")
	if spine<0:return false
	var id:=actor.get_instance_id()
	var existing:Variant=active.get(id)
	var modifier:ImpactModifier=null
	if is_instance_valid(existing) and existing.get_parent()==rig:modifier=existing
	else:
		if is_instance_valid(existing):existing.queue_free()
		modifier=ImpactModifier.new()
		modifier.name="ContactSpineSpring"
		modifier.spine=spine
		modifier.active=false
		rig.add_child(modifier)
		active[id]=modifier
	var direction:Vector3=-event.normal
	direction.y=0.
	if direction.length_squared()<.001:return false
	modifier.excite(Vector3.UP.cross(direction.normalized()),clampf(float(event.impulse_estimate),0.,160.))
	return true
func prune()->void:
	for id in active.keys():
		var mod:Variant=active[id]
		if not is_instance_valid(mod):
			active.erase(id)
		elif not mod.active:
			mod.queue_free()
			active.erase(id)
func reset()->void:
	for mod in active.values():
		if is_instance_valid(mod):mod.queue_free()
	active.clear()
