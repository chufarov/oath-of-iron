extends SceneTree
const Manager=preload("res://optimization/memory_budget_manager.gd")
const Art=preload("res://optimization/landmark_memory_art.gd")
const HIGH="res://assets/fortifications/FortWall.glb"
const LOW="res://assets/fortifications/FortWall_LOD1.glb"
var checks:=0
var failures:=0
var manager:Node
func _initialize():
	call_deferred("_test")
func check(v:bool,msg:String)->void:
	checks+=1
	if v:print("PASS ",msg)
	else:failures+=1;push_error(msg)
func _await_frames(n:int)->void:
	for i in range(n):await process_frame
func _sample(avail_mib:int)->void:
	manager.ingest_host_sample({"physical":4*1024*1024*1024,"physical_available":avail_mib*1024*1024})
func _test()->void:
	manager=Manager.new();manager.read_saved_profile=false;manager.profile=Manager.Profile.CONSTRAINED
	root.add_child(manager);manager.sample_interval=10000.
	for i in range(10):_sample(1500)
	var seed:=load(LOW) as PackedScene
	var a=Art.new();var b=Art.new();var far=Art.new()
	for each in [a,b,far]:
		each.name="SharedFortVisual"
		each.building_type=&"FortWall";each.release_delay_seconds=.03
		check(each.configure(manager,HIGH,LOW,2,true,seed),"configure shared module")
		root.add_child(each,true)
		var static_body:=StaticBody3D.new();static_body.name="InvariantCollision";each.add_child(static_body)
		var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();static_body.add_child(shape)
	seed=null
	a.position=Vector3.ZERO;b.position=Vector3(10,0,0);far.position=Vector3(100,0,0)
	check(a.low_ready and b.low_ready and far.low_ready and a.low_meshes[0].mesh==b.low_meshes[0].mesh and b.low_meshes[0].mesh==far.low_meshes[0].mesh,"initial low instances share actual Mesh resource identity")
	check(not ResourceLoader.has_cached(HIGH),"no initial high PackedScene")
	var before:int=manager.snapshot().requests_started
	# A approaching outer margin prefetch; far copy repeatedly updated must NOT cancel it.
	a.update_economy_distance(Vector3(29,0,0),27.)
	for i in range(4):far.update_economy_distance(Vector3(0,0,0),27.)
	var st:Dictionary=manager.snapshot()
	check(st.queued_paths+st.inflight_paths>0 or manager.is_cached(HIGH),"distant twin cannot discard near sibling speculative prefetch")
	# Both near. Same path requests are deduped and stay shared while nodes resident.
	a.set_low(false);b.set_low(false)
	var good=true
	for i in range(1500):
		await process_frame
		good=good and (a.economy_stats().low_visible or a.economy_stats().high_visible) and (b.economy_stats().low_visible or b.economy_stats().high_visible)
		if a.economy_stats().high_visible and b.economy_stats().high_visible:break
	check(good and is_instance_valid(a.visual) and is_instance_valid(b.visual),"two high visuals ready, low never absent")
	check(a.meshes[0].mesh==b.meshes[0].mesh,"high instances share actual Mesh resource identity")
	check(manager.snapshot().requests_started-before==1,"one threaded high request for two instances")
	check(manager.snapshot().lease_count==2 and manager.is_cached(HIGH),"two explicit shared resident leases")
	# A goes beyond threshold; ensure its stable root/collider retained, sibling not invalidated.
	var a_collider:Node=a.get_node("InvariantCollision")
	var b_collider:Node=b.get_node("InvariantCollision")
	a.set_low(true)
	check(a.low_visual.visible and not a.visual.visible,"low shown before high hidden")
	for i in range(100):
		await process_frame
		if not is_instance_valid(a.visual):break
	check(not is_instance_valid(a.visual) and is_instance_valid(b.visual) and b.visual.visible and manager.snapshot().lease_count==1 and manager.is_cached(HIGH),"one released, other high remains resident/shared lease")
	check(a.get_node("InvariantCollision")==a_collider and b.get_node("InvariantCollision")==b_collider,"static collision/root identity unchanged")
	# Rapid near/far toggles within grace, do not thrash or start more requests while shared resident.
	for i in range(12):
		b.update_economy_distance(b.global_position+Vector3(26.9,0,0),27.0)
		b.update_economy_distance(b.global_position+Vector3(28.1,0,0),27.0)
		await process_frame
	check(is_instance_valid(b.visual) and manager.snapshot().requests_started-before==1,"hysteresis oscillation causes no duplicate request")
	# Last shared high release, then manager/cache references reach zero.
	b.set_low(true)
	for i in range(150):
		await process_frame
		if not is_instance_valid(b.visual) and not manager.is_cached(HIGH):break
	check(not is_instance_valid(b.visual) and b.low_visual.visible and manager.snapshot().lease_count==0 and not manager.is_cached(HIGH),"final high released while low visible")
	check(not ResourceLoader.has_cached(HIGH),"engine weak cache no live high PackedScene after last lease")
	a.queue_free();b.queue_free();far.queue_free();await process_frame
	check(Art._shared_prefetch_owners.is_empty(),"no stale path prefetch owner")
	print("SHARED_ARCHITECTURE_TEST ",checks-failures,"/",checks)
	quit(failures)
