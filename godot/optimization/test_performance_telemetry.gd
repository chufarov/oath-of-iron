extends SceneTree
const History:=preload("res://optimization/frame_history.gd")
const Telemetry:=preload("res://optimization/performance_telemetry.gd")
const Overlay:=preload("res://optimization/performance_overlay.gd")
var passed:=0
var failed:=0
func _initialize()->void:
	call_deferred("run")
func check(cond:bool,label:String)->void:
	if cond:passed+=1
	else:failed+=1;printerr("FAIL: ",label)
func near(a:float,b:float)->bool:return absf(a-b)<0.0001
func run()->void:
	var h:=History.new(120)
	check(h.summary().fps==null,"empty FPS unknown")
	check(not h.push(0) and not h.push(-2) and not h.push(NAN) and not h.push(INF),"invalid intervals rejected")
	check(not h.record_tick(1000),"first tick establishes epoch")
	check(h.record_tick(11000) and near(h.recent()[0],10),"real wall interval microseconds")
	h.clear()
	for i in 99:h.push(10)
	check(h.summary().mean_ms==null and h.summary().low_1_fps==null,"statistics wait for 100")
	h.push(100)
	var a:=h.summary()
	check(near(a.mean_ms,10.9),"mean interval")
	check(near(a.fps,1000.0/10.9),"FPS from mean interval")
	check(near(a.low_1_fps,10.0),"slowest 1% at 100 samples")
	check(near(a.p95_ms,10) and near(a.p99_ms,10),"nearest-rank quantiles")
	check(near(a.span_s,1.09),"elapsed wall span")
	for i in 120:h.push(float(i+1))
	check(h.size()==120 and h.recent().size()==120,"capacity bounded")
	check(near(h.recent()[0],1) and near(h.recent()[-1],120),"wrap chronological")
	check(near(h.summary().low_1_fps,1000.0/119.5),"slowest ceil(1%*120)")
	check(h.recent(3)==PackedFloat64Array([118,119,120]),"graph latest samples")
	check(Telemetry.positive(0)==null and Telemetry.positive(-1)==null and Telemetry.positive(1)==1,"unknown render sample not zero")
	check(Telemetry.nonnegative(0)==0 and Telemetry.nonnegative(-1)==null,"real free memory zero distinct from unknown")
	check(Telemetry.rss_from_status("Name:\tgame\nVmRSS:\t1234 kB\nVmSize:\t99999 kB")==1263616,"RSS parse from own status")
	check(Telemetry.rss_from_status("VmRSS: bad kB")==null and Telemetry.rss_from_status("VmRSS: 9 bytes")==null and Telemetry.rss_from_status("VmSize: 999 kB")==null,"reject malformed/virtual RSS")
	var t:=Telemetry.new()
	var snapshot:=t.snapshot(root)
	check(snapshot.has("processor") and snapshot.has("ram_total_bytes"),"hardware fields")
	check(snapshot.gpu_render_ms==null and snapshot.dedicated_vram_bytes==null,"unavailable GPU stats")
	check(snapshot.graphical==false and snapshot.screen_hz==null and snapshot.screen_size==null,"safe headless no screen APIs")
	check(snapshot.process_private_bytes==null,"unknown private bytes")
	if OS.get_name()=="Linux":
		check(snapshot.process_rss_bytes!=null and int(snapshot.process_rss_bytes)>0,"actual Linux RSS")
	var overlay:=Overlay.new()
	root.add_child(overlay)
	check(not overlay.is_open() and overlay.refresh_count==0,"starts hidden")
	check(not is_instance_valid(overlay._panel) and not overlay.is_processing(),"hidden overlay lazily defers UI and process")
	await process_frame
	await process_frame
	check(overlay.telemetry.frames.size()==0,"no dormant frame sampling before opening")
	var key:=InputEventKey.new()
	key.physical_keycode=KEY_F3
	key.pressed=true
	check(overlay.handle_input(key) and overlay.is_open(),"F3 opens")
	check(is_instance_valid(overlay._graph) and is_instance_valid(overlay._resource_label),"opening actually creates overlay")
	check(overlay.is_processing() and overlay.telemetry.frames.size()==0,"open starts fresh ring")
	var refresh:=overlay.refresh_count
	check(refresh==1,"one immediate refresh")
	check("RSS" in overlay._resource_label.text and ("CPU" in overlay._hardware_label.text),"actual Russian resource/hardware labels")
	key.echo=true
	check(not overlay.handle_input(key) and overlay.is_open(),"ignore repeated key")
	key.echo=false
	key.pressed=false
	check(not overlay.handle_input(key),"ignore release")
	key.pressed=true
	await create_timer(.38).timeout
	check(overlay.telemetry.frames.size()>0,"actual visible frames sampled")
	refresh=overlay.refresh_count
	check(overlay.handle_input(key) and not overlay.is_open(),"F3 closes")
	var closed_samples:=overlay.telemetry.frames.size()
	var closed_frames:=Engine.get_process_frames()
	await create_timer(.48).timeout
	check(overlay.refresh_count==refresh,"hidden no refresh")
	check(not overlay.is_processing() and overlay.telemetry.frames.size()==closed_samples and Engine.get_process_frames()>closed_frames,"hidden no process callback while real frames advance")
	check(not overlay.telemetry.is_measuring(),"render measurement off when hidden")
	check(overlay.handle_input(key),"F3 reopen")
	check(overlay.telemetry.frames.size()==0 and overlay.telemetry.frames.summary().fps==null,"reopen excludes hidden gap and warms new sample window")
	var shown_at:=overlay.refresh_count
	await create_timer(.75).timeout
	var visible_refreshes:=overlay.refresh_count-shown_at
	check(visible_refreshes>=1 and visible_refreshes<=3,"visible refresh 3Hz bounded")
	var weak:WeakRef=weakref(overlay)
	overlay.queue_free()
	await process_frame
	await process_frame
	check(weak.get_ref()==null,"queued overlay actually freed before engine exit")
	print("TELEMETRY RESULT ",passed," passed, ",failed," failed")
	print("HEADLESS HARDWARE ",snapshot.processor," logical=",snapshot.logical_processors," RSS bytes=",snapshot.process_rss_bytes," engine RAM bytes=",snapshot.engine_allocator_bytes)
	quit(0 if failed==0 else 1)
