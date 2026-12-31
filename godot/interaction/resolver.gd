extends RefCounted
## Pure candidate score plus actual physics LOS from the player's eye.
## Camera center refines intent but never extends reach or pierces walls.
func choose(space:PhysicsDirectSpaceState3D,eye:Vector3,look:Vector3,camera:Camera3D,candidates:Array,exclude:Array[RID],previous:String="")->String:
	var best:=""
	var best_score:=-INF
	for row in candidates:
		var point:Vector3=row.position
		var delta:=point-eye
		var distance:=delta.length()
		var reach:float=float(row.get("reach",2.0))
		if distance<.015 or distance>reach:continue
		var facing:=look.normalized().dot(delta/distance)
		# Require intent for world objects; allow a directly adjacent NPC in
		# peripheral vision but never interaction behind the player's back.
		if facing<float(row.get("min_dot",.24)) and not (distance<.75 and facing>.0):continue
		var screen_alignment:=facing
		if is_instance_valid(camera) and camera.is_inside_tree() and not camera.is_position_behind(point):
			var resolution:=camera.get_viewport().get_visible_rect().size
			var projected:=camera.unproject_position(point)
			var normalized:=(projected-resolution*.5)/Vector2(maxf(resolution.x,.1),maxf(resolution.y,.1))
			screen_alignment=1.-clampf(normalized.length()*1.75,0.,1.)
		var query:=PhysicsRayQueryParameters3D.create(eye,point,7,exclude)
		query.collide_with_areas=false
		var hit:=space.intersect_ray(query)
		if not hit.is_empty():
			var own:Variant=row.get("body",null)
			if not is_instance_valid(own) or hit.collider!=own:continue
		var id:=str(row.id)
		var score:=facing*.46+screen_alignment*.35+(1.-distance/reach)*.19+float(row.get("priority",0.))
		if id==previous:score+=.045
		if score>best_score:best_score=score;best=id
	return best
