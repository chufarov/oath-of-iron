extends RefCounted
## Fictional game contact only. Continuous previous/current visual blade
## capsule sweep; does not decide damage, animation, stamina, or AI.
## One object per attacking actor. Caller owns the real collision bodies,
## layer masks, and animation-derived world-space endpoints.
const ROTATION_SLACK:=.001 # metre; max conservative rotational envelope
const QUERY_MARGIN:=.0002
const MAX_SUBSTEPS:=128
var _token:int=-1
var _resolved:=false
var _capsule:=CapsuleShape3D.new()

func begin_swing(token:int)->bool:
	# A repeated token is not a new swing. Never reset damage eligibility
	# merely because an input event repeated or an animation looped.
	if token<=_token:return false
	_token=token;_resolved=false
	return true

func resolved()->bool:return _resolved
func cancel()->void:_resolved=true

func sweep(space:PhysicsDirectSpaceState3D,previous_base:Vector3,previous_tip:Vector3,current_base:Vector3,current_tip:Vector3,target:CollisionObject3D,guards:Array[CollisionObject3D],exclude:Array[RID],mask:int,dt:float,radius:=.018,attack_origin:=Vector3.INF,world_mask:=1)->Dictionary:
	if _token<0:return _result("invalid")
	if _resolved:return _result("none")
	var r:=query(space,previous_base,previous_tip,current_base,current_tip,target,guards,exclude,mask,dt,radius,attack_origin,world_mask)
	if str(r.kind) in ["body","guard","blocked","invalid"]:
		_resolved=true
	r["token"]=_token
	return r

func query(space:PhysicsDirectSpaceState3D,previous_base:Vector3,previous_tip:Vector3,current_base:Vector3,current_tip:Vector3,target:CollisionObject3D,guards:Array[CollisionObject3D],exclude:Array[RID],mask:int,dt:float,radius:=.018,attack_origin:=Vector3.INF,world_mask:=1)->Dictionary:
	if space==null or not is_instance_valid(target) or not target.is_inside_tree() or not (target is PhysicsBody3D) or mask<=0 or target.collision_layer&mask==0 or target.get_rid() in exclude:return _result("invalid")
	if attack_origin!=Vector3.INF and not attack_origin.is_finite():return _result("invalid")
	if not previous_base.is_finite() or not previous_tip.is_finite() or not current_base.is_finite() or not current_tip.is_finite() or not is_finite(dt) or dt<=0. or dt>.10 or not is_finite(radius) or radius<.003 or radius>.08:return _result("invalid")
	var v0:=previous_tip-previous_base
	var v1:=current_tip-current_base
	if v0.length()<.015 or v1.length()<.015 or v0.length()>2.2 or v1.length()>2.2:return _result("invalid")
	# Explicit discontinuity guard. A teleport/LOD replacement is not a swing.
	if previous_base.distance_to(current_base)>.85 or previous_tip.distance_to(current_tip)>.85:return _result("invalid")
	var count:=maxi(1,ceili((v1-v0).length()/(4.*ROTATION_SLACK)))
	if count>MAX_SUBSTEPS:return _result("invalid")
	var guard_rids:Array[RID]=[]
	for guard in guards:
		if not is_instance_valid(guard) or not guard.is_inside_tree() or not (guard is PhysicsBody3D) or guard==target or guard.get_rid() in exclude:continue
		if guard.collision_layer&mask!=0:guard_rids.append(guard.get_rid())
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=_capsule
	q.collision_mask=mask
	q.exclude=exclude
	q.collide_with_bodies=true
	q.collide_with_areas=false
	q.margin=QUERY_MARGIN
	# Broad-phase envelope is a provable superset of every refined capsule.
	# Skip expensive rotational substeps only when that complete envelope
	# cannot touch any masked object in the current physics snapshot.
	if count>4:
		var mid_vector:=(v0+v1)*.5
		var c0:=(previous_base+previous_tip)*.5
		var c1:=(current_base+current_tip)*.5
		_capsule.radius=radius+(v1-v0).length()*.25
		_capsule.height=maxf(_capsule.radius*2.,mid_vector.length()+_capsule.radius*2.)
		q.transform=Transform3D(_basis(mid_vector),c0)
		q.motion=Vector3.ZERO
		if space.intersect_shape(q,1).is_empty():
			var maybe:=false
			if c0.distance_squared_to(c1)>.00000001:
				q.motion=c1-c0
				var broad:=space.cast_motion(q)
				q.motion=Vector3.ZERO
				if broad.size()!=2:return _result("invalid")
				maybe=broad[0]<1.0 or broad[1]<1.0
			if not maybe:
				q.transform.origin=c1
				maybe=not space.intersect_shape(q,1).is_empty()
			if not maybe:return _result("none",0)
	for i in range(count):
		var t0:=float(i)/float(count)
		var t1:=float(i+1)/float(count)
		var b0:=previous_base.lerp(current_base,t0)
		var p0:=previous_tip.lerp(current_tip,t0)
		var b1:=previous_base.lerp(current_base,t1)
		var p1:=previous_tip.lerp(current_tip,t1)
		var c0:=(b0+p0)*.5
		var c1:=(b1+p1)*.5
		var dv0:=p0-b0
		var dv1:=p1-b1
		var midpoint_vector:=(dv0+dv1)*.5
		# Over the subinterval a linearly interpolated endpoint can deviate
		# from the fixed midpoint capsule axis by at most |dv1-dv0|/4.
		# Inflating by that bound covers continuous translation AND rotation,
		# not just sampled endpoint rays. Error is at most 1mm + query margin.
		var slack:=(dv1-dv0).length()*.25
		_capsule.radius=radius+slack
		_capsule.height=maxf(_capsule.radius*2.,midpoint_vector.length()+_capsule.radius*2.)
		q.transform=Transform3D(_basis(midpoint_vector),c0)
		q.motion=Vector3.ZERO
		# cast_motion ignores colliders initially intersected, so explicitly
		# classify those before attempting the swept motion.
		var hits:=space.intersect_shape(q,32)
		var local_fraction:=0.0
		var cast_reported:=false
		if hits.is_empty():
			var motion:=c1-c0
			if motion.length_squared()>.00000001:
				q.motion=motion
				var fractions:=space.cast_motion(q)
				q.motion=Vector3.ZERO
				if fractions.size()!=2:return _result("invalid")
				if fractions[0]<1.0 or fractions[1]<1.0:
					cast_reported=true
					local_fraction=clampf(fractions[1],0.,1.)
					# Move only a tiny, explicitly bounded amount into the
					# reported unsafe interval to classify the contact body
					# despite float/solver boundary tolerances.
					var eps:=minf(.0004/motion.length(),1.0-local_fraction)
					q.transform.origin=c0+motion*(local_fraction+eps)
					hits=space.intersect_shape(q,32)
			if not cast_reported:
				# Endpoint contact when the native cast returns exactly 1.
				q.transform.origin=c1
				hits=space.intersect_shape(q,32)
				local_fraction=1.0
		if hits.is_empty() and not cast_reported:continue
		var kind:="blocked"
		var selected:RID=RID()
		var selected_id:int=0
		var candidates:=hits.duplicate()
		if candidates.is_empty() and cast_reported:
			var info:=space.get_rest_info(q)
			if not info.is_empty():candidates.append(info)
		# In the earliest swept interval: unrelated solid geometry wins
		# ties, then explicitly registered guard shape, then target body.
		# Unknown/truncated contacts are conservative blockers, never damage.
		var priority:=-1
		for candidate in candidates:
			var rid:RID=candidate.get("rid",RID())
			if not rid.is_valid():continue
			var p:=2
			var k:="blocked"
			if rid in guard_rids:p=1;k="guard"
			elif rid==target.get_rid():p=0;k="body"
			if p>priority:
				priority=p;kind=k;selected=rid
				selected_id=int(candidate.get("collider_id",0))
		if candidates.size()>=32:
			kind="blocked";selected=RID();selected_id=0
		# If native sweep reports collision but cannot classify the actual
		# overlapped physics object, fail closed. Never infer a target hit.
		var fraction:=lerpf(t0,t1,local_fraction)
		var contact_point:=Vector3.INF
		var normal:=Vector3.ZERO
		if selected.is_valid():
			var saved:Array[RID]=q.exclude.duplicate()
			var only:Array[RID]=saved.duplicate()
			for candidate in candidates:
				var rid:RID=candidate.get("rid",RID())
				if rid.is_valid() and rid!=selected and rid not in only:only.append(rid)
			q.exclude=only
			var detail:=space.get_rest_info(q)
			q.exclude=saved
			if detail.get("rid",RID())==selected:
				contact_point=detail.get("point",Vector3.INF)
				normal=detail.get("normal",Vector3.ZERO)
		# Optional separate physical LOS prevents a blade spawned through an
		# obstacle from scoring merely because current geometry is beyond it.
		if kind in ["body","guard"] and attack_origin.is_finite() and world_mask>0:
			var los_exclude:Array[RID]=exclude.duplicate()
			if target.get_rid() not in los_exclude:los_exclude.append(target.get_rid())
			for rid in guard_rids:
				if rid not in los_exclude:los_exclude.append(rid)
			var to:=contact_point
			if not to.is_finite():to=target.global_position+Vector3.UP*.9
			if attack_origin.distance_squared_to(to)>.000001:
				var ray:=PhysicsRayQueryParameters3D.create(attack_origin,to,world_mask,los_exclude)
				ray.collide_with_areas=false
				ray.hit_from_inside=true
				var obstacle:=space.intersect_ray(ray)
				if not obstacle.is_empty():
					kind="blocked";selected=obstacle.get("rid",RID())
					selected_id=int(obstacle.get("collider_id",0));contact_point=obstacle.get("position",Vector3.INF);normal=obstacle.get("normal",Vector3.ZERO)
		return {"kind":kind,"fraction":fraction,"collider_id":selected_id,"collider":instance_from_id(selected_id) if selected_id>0 else null,"rid":selected,"point":contact_point,"normal":normal,"sample_center":q.transform.origin,"substeps":i+1,"rotational_slack":slack}
	return _result("none",count)

func _basis(axis:Vector3)->Basis:
	if axis.length_squared()<.00000001:return Basis.IDENTITY
	var y:=axis.normalized()
	var ref:=Vector3.UP if absf(y.dot(Vector3.UP))<.9 else Vector3.RIGHT
	var x:=y.cross(ref).normalized()
	var z:=x.cross(y).normalized()
	return Basis(x,y,z)

func _result(kind:String,substeps:=0)->Dictionary:
	return {"kind":kind,"fraction":1.0,"collider_id":0,"collider":null,"rid":RID(),"point":Vector3.INF,"normal":Vector3.ZERO,"sample_center":Vector3.INF,"substeps":substeps,"rotational_slack":0.0}
