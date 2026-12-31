extends SceneTree
const Manager=preload("res://optimization/memory_budget_manager.gd")
const Art=preload("res://optimization/landmark_memory_art.gd")
const HIGH="res://assets/fortifications/FortWall.glb"
const LOW="res://assets/fortifications/FortWall_LOD1.glb"
const HIGH_SHORT="res://assets/fortifications/FortWallShort.glb"
const HIGH_TOWER="res://assets/fortifications/TowerStone.glb"
const HIGH_HALF="res://assets/fortifications/TowerHalfTimber.glb"
const HIGH_GATE="res://assets/fortifications/Gate.glb"
const LOW_GATE="res://assets/fortifications/Gate_LOD1.glb"
const MIB=1024*1024
var failures:=0
var checks:=0
var manager:Node
var arts:Array[Node3D]=[]
var peak_per_frame:=0
var installed_frames:Dictionary={}
var install_order:Array[int]=[]
var started_paths:Array[String]=[]
var final_mode:=false
func _initialize():
	call_deferred("_test")
func check(v:bool,msg:String)->void:
	checks+=1
	if v:print("PASS ",msg)
	else:failures+=1;push_error(msg)
func _sample(avail_mib:int,count:int=1)->void:
	for i in range(count):
		manager.ingest_host_sample({"physical":4*1024*MIB,"physical_available":avail_mib*MIB})
func _wait_idle(timeout_ms:=15000)->bool:
	var deadline:=Time.get_ticks_msec()+timeout_ms
	while Time.get_ticks_msec()<deadline:
		await create_timer(.005).timeout
		var d:Dictionary=manager.snapshot()
		if int(d.inflight_paths)==0 and int(d.queued_paths)==0:return true
	return false
func _wait_cached(path:String)->bool:
	var deadline:=Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<deadline:
		await create_timer(.005).timeout
		if manager.is_cached(path):return true
	return false
func _ready_high(index:int)->void:
	var frame:=Engine.get_process_frames()
	installed_frames[frame]=int(installed_frames.get(frame,0))+1
	peak_per_frame=maxi(peak_per_frame,int(installed_frames[frame]))
	install_order.append(index)
func _on_started(path:String,_speculative:bool)->void:
	started_paths.append(path)
func _test()->void:
	manager=Manager.new();manager.read_saved_profile=false;manager.profile=Manager.Profile.CONSTRAINED;manager.sample_interval=10000.
	root.add_child(manager)
	_sample(1500,12)
	final_mode=manager.has_method("request_visual_install")
	if final_mode:manager.resource_load_started.connect(_on_started)
	var seed:=load(LOW) as PackedScene
	# Descending distances in scene order: nearest must win admission despite being last.
	for i in range(6):
		var art=Art.new()
		art.building_type=&"FortWall"
		art.release_delay_seconds=.01
		check(art.configure(manager,HIGH,LOW,2,true,seed),"configure actual shared wall "+str(i))
		root.add_child(art)
		art.position=Vector3(float(6-i)*3.0,0,0)
		art.high_visual_ready.connect(_ready_high.bind(i))
		arts.append(art)
	seed=null
	check(arts[0].low_meshes[0].mesh==arts[5].low_meshes[0].mesh,"shared low Mesh identity")
	check(not ResourceLoader.has_cached(HIGH),"initial high PackedScene absent")
	var start_requests:int=manager.snapshot().requests_started
	check(manager.prefetch(HIGH,"PackedScene"),"single shared prefetch request")
	check(await _wait_cached(HIGH),"shared high PackedScene cached before simultaneous approach")
	# Everyone enters the high radius in same frame, load already ready.
	for a in arts:a.update_economy_distance(Vector3.ZERO,27.0)
	var no_gap:=true
	for i in range(1500):
		await process_frame
		for a in arts:
			var d:Dictionary=a.economy_stats()
			no_gap=no_gap and (d.low_visible or d.high_visible)
		if install_order.size()==6:break
	check(install_order.size()==6 and no_gap,"all six high instances ready, no invisible visual state")
	check(manager.snapshot().requests_started-start_requests==1,"one threaded request for six same-path instances")
	check(arts[0].meshes[0].mesh==arts[5].meshes[0].mesh and manager.snapshot().lease_count==6,"shared high Mesh identity and six resident leases")
	print("VISUAL_BURST mode=",("final" if final_mode else "original")," peak=",peak_per_frame," installed=",install_order," frame_counts=",installed_frames)
	if final_mode:
		check(peak_per_frame==1,"global cap one actual high install per Engine process frame")
		check(install_order==[5,4,3,2,1,0],"nearest ready high chosen before earlier farther instances")
		check(manager.snapshot().visual_installs_completed==6 and manager.snapshot().visual_install_frame_peak==1,"manager measures actual completed install admissions")
	else:
		check(peak_per_frame>1,"original same-path high completion causes multi-install frame burst")
	# Walk away, every low remains visible and shared lease/cache released.
	for a in arts:a.set_low(true)
	for i in range(240):
		await process_frame
		var any_high:=false
		for a in arts:any_high=any_high or a.economy_stats().high_resident
		if not any_high and not manager.is_cached(HIGH):break
	var cleared:=true
	for a in arts:
		cleared=cleared and a.low_visual.visible and not a.economy_stats().high_resident
	check(cleared and manager.snapshot().lease_count==0 and not manager.is_cached(HIGH),"all shared leases/high children released, low remains")
	check(not ResourceLoader.has_cached(HIGH),"engine weak cache no live high PackedScene after release")
	if final_mode:
		started_paths.clear()
		# Mandatory nearest wins even if farther requested earlier; speculative has lower priority.
		var far:int=manager.acquire(HIGH_SHORT,"far_required","PackedScene",30.)
		var near:int=manager.acquire(HIGH_TOWER,"near_required","PackedScene",2.)
		check(far>0 and near>0 and manager.prefetch(HIGH_HALF,"PackedScene",.5),"queue required far+near and closer speculative")
		check(await _wait_idle(),"all bounded requests complete")
		check(started_paths.size()>=3 and started_paths[0]==HIGH_TOWER and started_paths[1]==HIGH_SHORT and started_paths[2]==HIGH_HALF,"required distance priority then speculation")
		manager.release(far);manager.release(near)
		for p in [HIGH_SHORT,HIGH_TOWER,HIGH_HALF]:manager.discard_idle(p)
		for i in range(60):await process_frame
		started_paths.clear()
		var a_token:int=manager.acquire(HIGH_SHORT,"moving","PackedScene",50.)
		var b_token:int=manager.acquire(HIGH_TOWER,"other","PackedScene",8.)
		manager.prioritize(a_token,1.)
		check(await _wait_idle(),"reprioritized queue completes")
		check(started_paths.size()>=2 and started_paths[0]==HIGH_SHORT,"updated lease distance wins queued load")
		manager.release(a_token);manager.release(b_token)
		manager.discard_idle(HIGH_SHORT);manager.discard_idle(HIGH_TOWER)
		for i in range(60):await process_frame
		# Directional speculation: recovery while receding should not queue a fresh high.
		var gate=Art.new();gate.building_type=&"Gate"
		check(gate.configure(manager,HIGH_GATE,LOW_GATE,2),"configure actual gate for directional prefetch")
		root.add_child(gate)
		_sample(650,2)
		gate.update_economy_distance(Vector3(19,0,0),16.)
		check(not manager.has_pending_or_cached(HIGH_GATE),"warning prevents speculative prefetch")
		_sample(1500,3)
		gate.update_economy_distance(Vector3(20,0,0),16.)
		check(not manager.has_pending_or_cached(HIGH_GATE),"receding camera does not launch fresh speculative load")
		gate.update_economy_distance(Vector3(19,0,0),16.)
		check(manager.has_pending_or_cached(HIGH_GATE),"approach within outer radius prefetches")
		check(await _wait_cached(HIGH_GATE),"idle speculative reaches real cache")
		_sample(160)
		for i in range(60):await process_frame
		check(not manager.has_pending_or_cached(HIGH_GATE),"pressure trims unused speculative cache")
		_sample(1500,9)
		gate.update_economy_distance(Vector3(18.5,0,0),16.)
		check(manager.has_pending_or_cached(HIGH_GATE),"stale armed owner is cleared and new approach can prefetch again")
		gate.update_economy_distance(Vector3(23,0,0),16.)
		check(manager.has_pending_or_cached(HIGH_GATE),"outer exit hysteresis retains near speculative request")
		gate.update_economy_distance(Vector3(27,0,0),16.)
		check(await _wait_idle(),"discarded speculative terminal request settled")
		for i in range(60):await process_frame
		check(not manager.has_pending_or_cached(HIGH_GATE) and gate.low_visual.visible,"far exit drops idle speculation, low remains")
		gate.queue_free();await process_frame
	# Keep the six roots stable but cancel one ready installation before its admission.
	if final_mode:
		install_order.clear()
		check(manager.prefetch(HIGH,"PackedScene") and await _wait_cached(HIGH),"re-prefetch after release")
		arts[0].update_economy_distance(Vector3.ZERO,27.)
		arts[5].update_economy_distance(Vector3.ZERO,27.)
		await process_frame
		# Both requested; remove farther visual before its queued grant.
		arts[0].update_economy_distance(Vector3(100,0,0),27.)
		for i in range(600):
			await process_frame
			if arts[5].economy_stats().high_visible:break
		check(arts[0].low_visual.visible and not arts[0].economy_stats().high_resident and arts[5].economy_stats().high_visible,"rapid far reversal cancels waiting install, sibling still loads")
		arts[5].set_low(true)
		for i in range(120):await process_frame
	for a in arts:a.queue_free()
	await process_frame
	print("VISUAL_ADMISSION_RESULT ",checks-failures,"/",checks," snapshot=",JSON.stringify(manager.snapshot()))
	quit(failures)
