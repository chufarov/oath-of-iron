extends RefCounted
## AudioServer stops a stream asynchronously: stop() is not a completion
## fence. Before destroying a live scene, give the mixer and main-loop
## cleanup callbacks real elapsed time to release playback references.
## Only called at scene/application exit, never in the gameplay hot path.

const MIN_DRAIN_US:=40000
const MAX_DRAIN_US:=200000
const REQUIRED_MIXES:=3

static func stop_players(root:Node,clear_stream:bool=true)->int:
	if not is_instance_valid(root):return 0
	var stack:Array[Node]=[root]
	var stopped:=0
	while not stack.is_empty():
		var n:Node=stack.pop_back()
		# AudioStreamPlayer, 2D and 3D have independent native classes.
		if n is AudioStreamPlayer or n is AudioStreamPlayer2D or n is AudioStreamPlayer3D:
			if n.playing or n.stream!=null:
				n.stop()
				if clear_stream:
					n.autoplay=false
					n.stream=null
				stopped+=1
		stack.append_array(n.get_children())
	return stopped

static func _mix_stamp_us(now:int)->int:
	var since:=AudioServer.get_time_since_last_mix()
	if not is_finite(since) or since<=0.0 or since>60.0:return -1
	return now-int(since*1000000.0)

static func drain(tree:SceneTree)->Dictionary:
	# A fixed-FPS/headless benchmark may execute virtual frames much faster
	# than the native mixer. Await real frames AND monotonic wall time.
	# Count distinct estimated mix timestamps; do not assume each frame = mix.
	var started:=Time.get_ticks_usec()
	var prev:=_mix_stamp_us(started)
	var observed:=0
	var frames:=0
	while true:
		await tree.process_frame
		frames+=1
		var now:=Time.get_ticks_usec()
		var stamp:=_mix_stamp_us(now)
		if stamp>=0 and prev>=0 and stamp>prev+2000:
			observed+=1
			prev=stamp
		elif prev<0 and stamp>=0:prev=stamp
		var elapsed:=now-started
		if (observed>=REQUIRED_MIXES and elapsed>=MIN_DRAIN_US) or elapsed>=MAX_DRAIN_US:
			# One final main-loop frame to collect finished playback nodes.
			await tree.process_frame
			return {"mixes_observed":observed,"frames":frames+1,"wall_ms":float(Time.get_ticks_usec()-started)*.001,"mix_target_met":observed>=REQUIRED_MIXES}
		# Exit-only yield to native audio worker; no wait based on virtual delta.
		OS.delay_msec(2)
	return {}
