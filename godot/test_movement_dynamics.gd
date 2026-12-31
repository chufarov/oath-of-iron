extends SceneTree
const Movement := preload("res://movement_dynamics.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",what)

func near(a: float,b: float,tol: float = 0.001) -> bool:
	return absf(a-b)<tol

func _initialize() -> void:
	var m := Movement.new()
	check(near(m.desired_velocity(Vector2(0,-1),0,false,false).length(),3.35),"walk")
	check(near(m.desired_velocity(Vector2(0,-1),0,true,false).length(),4.65),"sprint")
	check(near(m.desired_velocity(Vector2(0,-1),0,true,true).length(),0.90),"crouch takes precedence")
	check(near(m.desired_velocity(Vector2(0,1),0,true,false).length(),0.95),"no back sprint")
	check(near(m.desired_velocity(Vector2(1,0),0,true,false).length(),0.95),"no sideways sprint")
	check(m.desired_velocity(Vector2(1,-1),0,true,false).length()<4.65,"diagonal no boost")
	check(m.desired_velocity(Vector2(0,-1),PI/2,false,false).is_equal_approx(Vector3(-3.35,0,0)),"camera yaw")
	var times := [30,60,90,120,144]
	var speeds: Array[float] = []
	for hz in times:
		var dt: float=1.0/hz
		var v := Vector3.ZERO
		for i in range(hz/6):
			v = m.step(Vector2(0,-1),0,false,false,v,true,Vector3.UP,dt)
		speeds.append(Vector2(v.x,v.z).length())
		check(v.z<0.0,"acceleration movement")
		for i in range(hz):
			v = m.step(Vector2.ZERO,0,false,false,v,true,Vector3.UP,dt)
		check(near(v.z,0.0),"brake complete")
	for speed in speeds:check(near(speed,speeds[0]),"time stable ramp")
	var slope:=Vector3(0,0.8660254,0.5).normalized()
	var slope_v:=m.step(Vector2(0,-1),0,false,false,Vector3.ZERO,true,slope,1.0/60)
	check(near(m.requested_surface_velocity.dot(slope),0.0),"slope projection")
	check(near(m.requested_surface_velocity.length(),3.35),"slope surface speed")
	check(slope_v.y<0.0,"no slope-generated impulse")
	m.observe(Vector3.ZERO,0.0,1.0/60)
	check(near(m.actual_planar_speed,0.0),"blocked animation velocity")
	m.observe(Vector3(0,0,-1),0.0,1.0/60)
	check(near(m.forward_speed,1.0),"signed forward")
	m.observe(Vector3(0,0,1),0.0,1.0/60)
	check(near(m.forward_speed,-1.0),"signed backward")
	m.observe(Vector3(1,0,0),0.0,1.0/60)
	check(near(m.strafe_speed,1.0),"signed strafe")
	var facing:=m.facing_yaw(0.0,0.0,true,1.0/60,Vector3(1,0,0),true)
	check(facing<0.0 and absf(facing)<0.18,"bounded facing")
	check(m.facing_yaw(0.0,PI/2,false,1.0/60)>0.0 and m.facing_yaw(0.0,PI/2,false,1.0/60)<0.18,"first-person smooth body; independent camera")
	check(near(m.desired_velocity(Vector2(0,-1),0,true,false,true).length(),0.85),"slow walk precedence")
	check(near(m.facing_yaw(0.0,0.0,true,1.0/60,Vector3(1,0,0)),0.0),"camera-oriented strafe")
	m.reset()
	check(near(m.actual_planar_speed,0.0) and near(m.turn_rate,0.0),"teleport reset")
	# Free camera orbit is purely camera yaw: no idle body rotation.
	for camera in [-PI,0.0,PI/2,PI]:
		check(near(m.facing_yaw(.37,camera,true,1.0/60,Vector3.ZERO,true),.37),"free idle heading preserved")
	check(near(m.desired_velocity(Vector2(1,0),0,false,false,false,0.0,true).length(),3.35),"free side travel uses forward run clip")
	check(near(m.desired_velocity(Vector2(0,1),0,true,false,false,0.0,true).length(),4.65),"free reverse travel sprint after body turn")
	check(near(m.desired_velocity(Vector2(1,-1),0,true,false,false,0.0,true).length(),4.65),"free diagonal cap")
	check(near(m.desired_velocity(Vector2(.5,0),0,false,false,false,0.0,true).length(),1.675),"free analog magnitude")
	check(near(m.desired_velocity(Vector2(1,0),0,false,false,false,1.55,true).length(),1.55),"free deliberate walk")
	check(near(m.desired_velocity(Vector2(0,1),0,false,false,false,2.05,true).length(),2.05),"free fast walk")
	check(near(m.desired_velocity(Vector2(1,0),0,true,true,false,0.0,true).length(),.9),"free crouch precedence")
	check(near(Movement.turning_velocity(Vector3(3.35,0,0),0,false,3.35).length(),.95),"side-turn speed fits original clip")
	check(near(Movement.turning_velocity(Vector3(1.675,0,0),0,false,3.35).length(),.475),"side-turn proportional analog magnitude")
	check(near(Movement.turning_velocity(Vector3(0,0,3.35),0,false,3.35).length(),.95),"reverse-turn speed fits original clip")
	check(near(Movement.turning_velocity(Vector3(0,0,-3.35),0,false,3.35).length(),3.35),"aligned gait unchanged")
	for hz in times:
		var dt:float=1.0/hz
		var fyaw:=0.0
		var vel:=Vector3.ZERO
		# Side- and reverse-facing keyboard start, camera-relative motion;
		# simulate fixed-step body yaw against actual resolved velocity.
		for i in range(hz):
			var old_yaw:=fyaw
			vel=m.step(Vector2(1,0),0,false,false,vel,true,Vector3.UP,dt,false,0.0,true,fyaw)
			fyaw=m.facing_yaw(fyaw,0,true,dt,vel,true)
			check(absf(angle_difference(old_yaw,fyaw))<=Movement.TURN_MAX*dt+.0001,"yaw bound")
		check(absf(angle_difference(fyaw,-PI/2))<.02 and near(vel.x,3.35,.03),"side exploration converges to real run gait at "+str(hz))
		for i in range(hz):
			vel=m.step(Vector2(-1,0),0,false,false,vel,true,Vector3.UP,dt,false,0.0,true,fyaw)
			fyaw=m.facing_yaw(fyaw,0,true,dt,vel,true)
		check(absf(angle_difference(fyaw,PI/2))<.03 and near(vel.x,-3.35,.03),"reversal converges at "+str(hz))
		for i in range(hz/2):
			vel=m.step(Vector2.ZERO,1.9,false,false,vel,true,Vector3.UP,dt,false,0.0,true,fyaw)
			fyaw=m.facing_yaw(fyaw,1.9,true,dt,vel,true)
		var heading:=fyaw
		check(near(Vector2(vel.x,vel.z).length(),0.0),"brake from free travel")
		check(near(m.facing_yaw(fyaw,-PI,true,dt,vel,true),heading),"body remains stationary when orbiting after stop")
	print("MOVEMENT_TEST: ",failures," failures (30/60/90/120/144Hz rates ",speeds,")")
	quit(0 if failures==0 else 1)
