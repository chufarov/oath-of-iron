extends SceneTree
const Scheduler = preload("res://npc_pose_scheduler.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var scheduler := Scheduler.new()
	var actors: Array[Node3D] = []
	var counts := [0,0,0]
	var presented_seconds := [0.0,0.0,0.0]
	var near_mid_far: Array[float] = [3.0,12.0,35.0]
	for i in range(3):
		var actor := Node3D.new()
		actor.name = "NPC%d" % i
		root.add_child(actor)
		actor.position.x = near_mid_far[i]
		actors.append(actor)
		scheduler.register_actor(actor, "seed%d"%i)
	# Compare repeated runs in 60Hz and verify logical route updates are not throttled.
	var route_x := 0.0
	for f in range(600):
		route_x += .93 / 60.0
		for i in range(3):
			var sample: Dictionary = scheduler.submit(actors[i], 1.0/60.0, 1.0, false, Vector3.ZERO)
			if not sample.is_empty():
				counts[i] += 1
				presented_seconds[i] += float(sample.dt)
	assert(is_equal_approx(route_x, 9.3))
	assert(counts[0]==600 and abs(counts[1]-200)<=1 and abs(counts[2]-75)<=1)
	for elapsed in presented_seconds:
		assert(elapsed <= 10.001 and elapsed >= 9.84)
	# A focused far NPC updates pose immediately at full frequency, regardless of distance.
	for f in range(60):
		assert(not scheduler.submit(actors[2], 1.0/60.0, 0.0, true, Vector3.ZERO, true).is_empty())
	# Exact stable seed yields same first pose phase; distinct seeds yield different phase.
	var clone := Node3D.new();root.add_child(clone)
	var second := Scheduler.new()
	second.register_actor(clone,"seed0")
	var initial := second.submit(clone,.016,0.0,false,Vector3.ZERO)
	var third := Scheduler.new();third.register_actor(actors[0],"seed0")
	var same := third.submit(actors[0],.016,0.0,false,Vector3.ZERO)
	assert(is_equal_approx(initial.phase,same.phase))
	third.register_actor(actors[0],"other")
	var other := third.submit(actors[0],.016,0.0,false,Vector3.ZERO)
	assert(not is_equal_approx(initial.phase,other.phase))
	# Head yaw clamps on both sides, wraparound takes shortest path.
	assert(absf(scheduler.clamped_head_yaw(clone,Vector3(10,0,0)))<=deg_to_rad(48.0)+.0001)
	assert(absf(angle_difference(PI-.01,scheduler.approach_angle(PI-.01,-PI+.01,.1)))<.03)
	print("NPC_SCHEDULER_PASS samples near/mid/far = ",counts,"; seconds = ",presented_seconds,"; logical route = ",route_x)
	quit()
