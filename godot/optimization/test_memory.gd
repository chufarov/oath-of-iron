extends SceneTree
const Manager = preload("res://optimization/memory_budget_manager.gd")
const Art = preload("res://optimization/landmark_memory_art.gd")
const MIB=1024*1024
var failures:=0
var checks:=0
var manager: Node

func _initialize():
	call_deferred("_run")

func check(v:bool,msg:String)->void:
	checks+=1
	if v: print("PASS ",msg)
	else:
		failures+=1
		push_error(msg)

func _sample(avail_mib:int, count:int=1)->void:
	for i in range(count):
		manager.ingest_host_sample({"physical":4*1024*MIB,"available":(avail_mib+2048)*MIB,"physical_available":avail_mib*MIB,"free":100*MIB})

func _wait_idle(max_frames:int=900)->bool:
	for i in range(max_frames):
		manager.pump()
		await process_frame
		var s: Dictionary=manager.snapshot()
		if int(s.inflight_paths)==0 and int(s.queued_paths)==0: return true
	return false

func _wait_cached(path:String,max_frames:int=900)->bool:
	for i in range(max_frames):
		manager.pump()
		await process_frame
		if manager.is_cached(path): return true
	return false

func _fixture(letter:String)->String:
	return "res://optimization/test_fixtures/"+letter+".tres"

func _run()->void:
	manager=Manager.new()
	manager.read_saved_profile=false
	manager.normal_cache_cap_override=2
	root.add_child(manager)
	manager.set_process(false) # deterministically pump from test
	var live:Dictionary=manager.snapshot()
	print("LIVE_MEMORY ",JSON.stringify(live))
	check(live.has("host_os_allocatable_bytes") and live.has("process_resident_bytes") and live.has("engine_static_allocated_bytes") and live.has("render_video_bytes"),"live metrics distinct, unknown values explicit")
	check(live.host_os_allocatable_bytes==null or int(live.host_os_allocatable_bytes)>=0,"live OS available bytes or unknown")
	if OS.get_name()=="Linux":
		check(live.process_resident_bytes==null or int(live.process_resident_bytes)>0,"Linux VmRSS optional genuine")
	_sample(1500)
	# If actual live host was under pressure, recover to normal deterministically.
	_sample(1500,12)
	check(manager.pressure==Manager.Pressure.NORMAL,"normal on ample available host memory")
	# OS allocatable/commit may include existing swap; only free/physical available drive pressure.
	manager.ingest_host_sample({"physical":4*1024*MIB,"available":20*1024*MIB,"free":350*MIB})
	check(manager.snapshot().pressure_basis_bytes==350*MIB and String(manager.snapshot().pressure_basis_source).begins_with("OS free"),"free physical fallback separate from swap-inclusive availability")
	check(manager.snapshot().host_os_allocatable_bytes==20*1024*MIB and manager.snapshot().host_physical_available_bytes==null,"no fabricated physical availability")
	_sample(1500)
	_sample(650)
	check(manager.pressure==Manager.Pressure.NORMAL,"warning needs two consecutive samples")
	_sample(650)
	check(manager.pressure==Manager.Pressure.WARNING,"warning threshold")
	_sample(350,2)
	check(manager.pressure==Manager.Pressure.PRESSURE,"pressure threshold")
	_sample(160)
	check(manager.pressure==Manager.Pressure.CRITICAL,"immediate critical threshold")
	_sample(220,6)
	check(manager.pressure==Manager.Pressure.CRITICAL,"recovery hysteresis holds critical")
	manager.ingest_host_sample({"physical":4*1024*MIB,"available":900*MIB,"free":-1})
	check(not manager.snapshot().pressure_measurement_known and manager.pressure==Manager.Pressure.CRITICAL and not manager.speculative_allowed(),"unknown available neither fabricated nor recovered")
	_sample(1500,3)
	check(manager.pressure==Manager.Pressure.PRESSURE,"recover only one stage after dwell")
	_sample(1500,3)
	check(manager.pressure==Manager.Pressure.WARNING,"recover pressure→warning")
	_sample(1500,3)
	check(manager.pressure==Manager.Pressure.NORMAL,"recover warning→normal")
	check(manager.set_memory_profile(Manager.Profile.CONSTRAINED),"constrained profile set independently")
	check(manager.save_profile("user://memory_budget_test.cfg")==OK,"independent profile persistence")
	manager.set_memory_profile(Manager.Profile.BALANCED)
	check(manager.load_profile("user://memory_budget_test.cfg")==OK and manager.profile==Manager.Profile.CONSTRAINED,"profile round-trip")
	check(manager.inflight_limit()==1,"constrained cap=1")
	# Prefetch pauses during warning; actual required request still progresses.
	_sample(650,2)
	check(manager.prefetch(_fixture("a"),"StandardMaterial3D"),"prefetch queued")
	manager.pump()
	check(manager.snapshot().queued_paths==1 and manager.snapshot().inflight_paths==0,"speculative paused on warning")
	var b:int=manager.acquire(_fixture("b"),"test-required","StandardMaterial3D")
	check(b>0,"required handle obtained")
	check(await _wait_cached(_fixture("b")),"required load completes despite pressure")
	check(manager.resource_for(b) is StandardMaterial3D,"lease returns actual resource")
	check(manager.snapshot().queued_paths==1,"prefetch still waiting")
	check(manager.release(b),"lease released")
	_sample(1500,3)
	check(await _wait_idle(),"prefetch resumes after recovery")
	# Clear previous idle only via deliberate discard.
	manager.discard_idle(_fixture("a"));manager.discard_idle(_fixture("b"))
	for i in range(3):manager.pump();await process_frame
	check(not manager.is_cached(_fixture("a")) and not manager.is_cached(_fixture("b")),"idle discard clears manager-owned refs")
	# Required duplicate dedupe and pin; concurrent load cap observed each pump.
	var start_count:int=manager.snapshot().requests_started
	var c:int=manager.acquire(_fixture("c"),"lease-one")
	var c2:int=manager.pin(_fixture("c"),"pin-two")
	var d:int=manager.acquire(_fixture("d"),"lease-three")
	var bounded=true
	for i in range(900):
		manager.pump()
		bounded=bounded and int(manager.snapshot().inflight_paths)<=1
		await process_frame
		if manager.is_cached(_fixture("c")) and manager.is_cached(_fixture("d")):break
	check(bounded and manager.is_cached(_fixture("c")) and manager.is_cached(_fixture("d")),"real threaded loads bounded")
	check(int(manager.snapshot().requests_started)-start_count==2,"duplicate requests coalesced")
	check(manager.resource_for(c)==manager.resource_for(c2),"shared resource identity")
	_sample(160)
	manager.trim_cache()
	check(manager.is_cached(_fixture("c")) and manager.is_cached(_fixture("d")),"leases and pins protect during CRITICAL")
	manager.release(c);manager.release(d)
	manager.trim_cache()
	check(manager.is_cached(_fixture("c")) and not manager.is_cached(_fixture("d")),"remaining pin protects only c")
	manager.release(c2);manager.trim_cache()
	check(not manager.is_cached(_fixture("c")),"released pin becomes evictable")
	_sample(1500,9)
	# LRU order: touch e after f, add g, expect f removed.
	check(manager.prefetch(_fixture("e")) and await _wait_idle(),"cache e")
	check(manager.prefetch(_fixture("f")) and await _wait_idle(),"cache f")
	var lease_e:int=manager.acquire(_fixture("e"),"lru-touch")
	check(manager.resource_for(lease_e)!=null,"touch e")
	manager.release(lease_e)
	check(manager.prefetch(_fixture("g")) and await _wait_idle(),"cache g")
	manager.pump()
	check(manager.is_cached(_fixture("e")) and manager.is_cached(_fixture("g")) and not manager.is_cached(_fixture("f")),"LRU evicts oldest idle entry")
	# Direct scene reference remains untouched even if client mistakenly releases lease.
	var node=MeshInstance3D.new();node.mesh=BoxMesh.new();root.add_child(node)
	var lease_g:int=manager.acquire(_fixture("g"),"scene-node")
	node.material_override=manager.resource_for(lease_g)
	manager.release(lease_g)
	_sample(160)
	manager.trim_cache()
	check(node.material_override!=null and manager.is_cached(_fixture("g")),"scene-held material is not evicted even after lease released")
	node.material_override=null;node.queue_free();await process_frame
	manager.trim_cache()
	check(not manager.is_cached(_fixture("g")),"scene material evictable only after last external ref removed")
	check(manager.acquire("res://missing.tres","test")==0 and not manager.prefetch("res://../missing.tres"),"invalid paths rejected")
	var s:Dictionary=manager.snapshot()
	check(s.gets_after_loaded==s.requests_completed and s.requests_failed==0,"get only after load status LOADED")
	print("MEMORY_RUNTIME_TEST ",checks-failures,"/",checks, " stats=",JSON.stringify(s))
	# Test actual four authored scenes and identical static collision shapes.
	_sample(1500,9)
	manager.normal_cache_cap_override=4
	manager.set_memory_profile(Manager.Profile.BALANCED)
	var ids=["Church","Rathaus","NobleManor","Forge"]
	var arts=[]
	var colliders=[]
	for i in range(ids.size()):
		var id:String=ids[i]
		var art=Art.new()
		art.building_type=StringName(id)
		art.release_delay_seconds=.01
		check(art.configure(manager,"res://assets/landmarks/"+id+".glb","res://assets/landmarks/"+id+"_LOD1.glb",2),id+" configure paths")
		root.add_child(art)
		art.position=Vector3(i*35.0,0,0)
		var body=StaticBody3D.new();art.add_child(body)
		var rows=JSON.parse_string(FileAccess.get_file_as_string("res://assets/landmarks/"+id+"_collision.json"))
		for row in rows:
			var collider=CollisionShape3D.new();var box=BoxShape3D.new()
			box.size=Vector3(row.size[0],row.size[1],row.size[2]);collider.shape=box
			collider.position=Vector3(row.center[0],row.center[1],row.center[2])
			body.add_child(collider)
		colliders.append(body.get_child_count())
		arts.append(art)
		var st:Dictionary=art.economy_stats()
		check(st.low_ready and st.low_visible and not st.high_resident and st.low_triangles>0,id+" initial visible low only")
		check(not ResourceLoader.has_cached(art.high_path),id+" engine has no high PackedScene during low-only initial state")
	# Real assets prefetch then required high, ensure no visible gaps and no collision edits.
	for i in range(arts.size()):
		var art:Node3D=arts[i]
		var id:String=ids[i]
		art.update_economy_distance(art.global_position+Vector3(19,0,0),16.0)
		check(manager.snapshot().queued_paths>0 or manager.snapshot().inflight_paths>0 or manager.is_cached(art.high_path),id+" near prefetch queued")
		art.update_economy_distance(art.global_position+Vector3(2,0,0),16.0)
		var no_gap=true
		var loaded=false
		for frame in range(1800):
			manager.pump()
			await process_frame
			var state:Dictionary=art.economy_stats()
			no_gap=no_gap and (state.low_visible or state.high_visible)
			if state.high_visible:
				loaded=true;break
		check(loaded and no_gap and art.triangle_count(false)>art.triangle_count(true),id+" high ready, no gap")
		for frame in range(5):manager.pump();await process_frame
		check(not manager.is_cached(art.high_path),id+" no retained high PackedScene registry ref")
		check(not ResourceLoader.has_cached(art.high_path),id+" engine PackedScene weak cache no longer holds a live high scene resource")
		art.update_economy_distance(art.global_position+Vector3(50,0,0),16.0)
		check(art.low_visual.visible,id+" low restored before unloading high")
		for frame in range(30):
			manager.pump()
			await process_frame
			if not art.economy_stats().high_resident:break
		check(not art.economy_stats().high_resident and art.low_visual.visible,id+" inactive high child released")
		await process_frame
		check(art.get_node_or_null("LOD0OnDemand")==null,id+" high child actually freed after deferred queue")
		var body: StaticBody3D
		for child in art.get_children():
			if child is StaticBody3D:body=child
		check(is_instance_valid(body) and body.get_child_count()==colliders[i],id+" exact same static collider count")
	# Force warning/critical and request a near high: do not suppress required visible quality.
	_sample(160)
	var first:Node3D=arts[0]
	first.update_economy_distance(first.global_position+Vector3(20,0,0),16.)
	check(not manager.speculative_allowed() and manager.snapshot().queued_paths==0,"critical prohibits speculative landmark prefetch")
	first.update_economy_distance(first.global_position+Vector3(1,0,0),16.)
	var critical_ready=false
	for frame in range(1800):
		manager.pump()
		await process_frame
		if first.economy_stats().high_visible:critical_ready=true;break
	check(critical_ready,"required near landmark high still loads in critical")
	check(first.economy_stats().high_visible or first.economy_stats().low_visible,"visible throughout")
	# Reverse direction before high completes: low never disappears; no stale request.
	var other:Node3D=arts[1]
	other.update_economy_distance(other.global_position+Vector3(1,0,0),16.)
	other.update_economy_distance(other.global_position+Vector3(60,0,0),16.)
	for frame in range(10):manager.pump();await process_frame
	check(other.economy_stats().low_visible and not other.economy_stats().high_resident,"quick direction reversal before high ready leaves guaranteed low")
	for a in arts:a.queue_free()
	await process_frame
	manager.pump()
	check(manager.snapshot().lease_count==0,"all active handles released")
	print("TOTAL_MEMORY_AND_LANDMARK_TEST ",checks-failures,"/",checks)
	quit(failures)
