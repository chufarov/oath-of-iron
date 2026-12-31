extends SceneTree
const Stream=preload("res://optimization/inn_interior_streamer.gd")
const Manager=preload("res://optimization/memory_budget_manager.gd")
const MIB=1024*1024
var manager:Node
var stream:Node
var holders:Array[Node3D]=[]
var rows:Array[Dictionary]=[]
var original_weak:Array[WeakRef]=[]
var sentinels:Array[Node3D]=[]
var fails:=0
var checks:=0
var max_lease:=0
var max_frames:=0
var frame_count:=0
var visual_invariant:=true
func _initialize():
	call_deferred("_test")
func check(v:bool,msg:String)->void:
	checks+=1
	if v:print("PASS ",msg)
	else:fails+=1;push_error(msg)
func sample(available_mib:int,n:int=1)->void:
	for i in range(n):
		manager.ingest_host_sample({"physical":4*1024*MIB,"available":available_mib*MIB,"physical_available":available_mib*MIB,"free":available_mib*MIB})
func make_rows(low:bool)->void:
	for key in Stream.SAFE_PARTS:
		var parent:=Node3D.new();parent.name=key+"Holder";root.add_child(parent)
		parent.position=Vector3(0,0,7.2)
		var art:Node3D=(load(Stream.ROOT_PATH+key+("_LOD1" if low else "")+".glb") as PackedScene).instantiate()
		parent.add_child(art)
		var sentinel:=Node3D.new();sentinel.name="RetainedMarker";parent.add_child(sentinel)
		sentinel.set_meta("save_state", 17)
		holders.append(parent);sentinels.append(sentinel)
		original_weak.append(weakref(art))
		rows.append({"holder":parent,"path":key,"visual":art,"low":low,"high_only":false})
func invariant()->bool:
	for i in rows.size():
		var row:=rows[i]
		var art:=row.visual as Node3D
		if not is_instance_valid(art) or not art.visible or art.get_parent()!=holders[i] or holders[i].get_child_count()!=2:return false
		if not is_instance_valid(sentinels[i]) or sentinels[i].get_parent()!=holders[i] or sentinels[i].get_meta("save_state")!=17:return false
		if art.find_children("*","MeshInstance3D",true,false).is_empty():return false
		var expected=Stream.ROOT_PATH+String(row.path)+("_LOD1" if bool(row.low) else "")+".glb"
		if art.scene_file_path!=expected:return false
	return true
func all_low(value:bool)->bool:
	for row in rows:
		if bool(row.low)!=value:return false
	return true
func step()->void:
	manager.pump()
	await process_frame
	max_lease=maxi(max_lease,int(manager.snapshot().lease_count))
	visual_invariant=visual_invariant and invariant()
	frame_count+=1
func wait_lod(low:bool,timeout_msec:int=12000)->bool:
	var start:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<timeout_msec:
		await step()
		if all_low(low) and stream.stats().pending=="":
			await step()
			return true
		OS.delay_msec(2)
	return false
func wait_idle(timeout_msec:int=12000)->bool:
	var start:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<timeout_msec:
		await step()
		var s:Dictionary=manager.snapshot()
		if int(s.queued_paths)==0 and int(s.inflight_paths)==0 and int(s.lease_count)==0 and int(s.cache_entries)==0:return true
		OS.delay_msec(2)
	return false
func _test()->void:
	manager=Manager.new();manager.read_saved_profile=false;manager.profile=Manager.Profile.CONSTRAINED;root.add_child(manager);manager.set_process(false)
	sample(1600,12)
	make_rows(false)
	stream=Stream.new()
	check(stream.configure(manager,rows),"configure reviewed authored four parts")
	root.add_child(stream)
	check(invariant(),"initial intact visible high art")
	stream.update_distance(20.,2)
	check(await wait_lod(true),"far distance replaces all four with real LOD1")
	check(await wait_idle(),"no idle cached packed scene references after LOD1")
	var all_released:=true
	for ref in original_weak:all_released=all_released and ref.get_ref()==null
	check(all_released,"four displaced high scene nodes released")
	var swaps0:int=stream.stats().swaps
	stream.update_distance(2.,1)
	for i in 8:await step()
	check(all_low(true) and int(stream.stats().swaps)==swaps0,"quality 1 stays authored low when near")
	stream.update_distance(19.,2)
	var prev_swaps:int=stream.stats().swaps
	stream.update_quality(3)
	for i in 8:await step()
	check(all_low(true) and int(stream.stats().swaps)==prev_swaps,"live quality change while far uses actual last distance")
	stream.update_distance(14.2,2)
	check(int(stream.stats().prefetches)==1,"one speculative request while approaching at normal pressure")
	stream.update_distance(10.,2)
	await step();await step()
	check(int(manager.snapshot().lease_count)<=1,"bounded demand lease")
	stream.update_distance(24.,2)
	check(await wait_idle(),"rapid reversal cancels or drains pending load")
	check(all_low(true),"no obsolete high visual committed after reversal")
	# CRITICAL pressure cannot force an extra graphics downgrade on near demand.
	sample(100,5)
	check(manager.pressure==Manager.Pressure.CRITICAL and not manager.speculative_allowed(),"real manager constrained pressure")
	var prefetch0:int=stream.stats().prefetches
	stream.update_distance(14.,2)
	check(int(stream.stats().prefetches)==prefetch0,"no speculative prefetch under CRITICAL")
	stream.update_distance(8.,2)
	check(await wait_lod(false),"required high art delivered even under CRITICAL")
	check(await wait_idle(),"only live visuals own high meshes after demand")
	stream.update_distance(13.,2)
	for i in 8:await step()
	check(all_low(false),"old 12/15 hysteresis preserved")
	# inherited holder visibility is untouched by swaps
	holders[0].visible=false
	stream.update_distance(17.,2)
	check(await wait_lod(true),"far transition still succeeds with pre-existing hidden holder")
	check(not holders[0].visible and not (rows[0].visual as Node3D).is_visible_in_tree(),"holder visibility unchanged")
	holders[0].visible=true
	check((rows[0].visual as Node3D).is_visible_in_tree(),"door/window views can resume immediately")
	# Failure notification injected deliberately: previous valid art must remain.
	stream.update_distance(8.,2)
	await step()
	var pending:String=stream.stats().pending
	if pending.is_empty():
		await step();pending=stream.stats().pending
	check(not pending.is_empty(),"required request active for simulated failure")
	if not pending.is_empty():manager.resource_failed.emit(pending,ERR_CANT_OPEN)
	check(all_low(true) and invariant() and int(stream.stats().failed)>0,"simulated failure retains former visuals")
	stream.update_distance(20.,2)
	check(await wait_idle(),"failed/canceled lease drained")
	stream.update_distance(8.,2)
	check(await wait_lod(false),"recover after simulated failure and new demand")
	stream.update_distance(0.,0)
	check(await wait_lod(true),"live quality change to low restores authored LOD1")
	check(await wait_idle(),"zero idle cache after quality change")
	check(visual_invariant,"every observed frame retains all four visible art children and saved holder markers")
	check(max_lease<=1 and int(stream.stats().max_pending_leases)==1,"at most one lease per transition")
	check(not stream.is_processing(),"no streamer frame loop when settled")
	# Teardown while another replacement is requested.
	stream.update_distance(0.,3);await step()
	stream.queue_free()
	await process_frame
	check(await wait_idle(),"teardown releases pending request and cache")
	check(invariant(),"teardown never removes live holder visuals")
	print("INN_STREAM_RESULT ",checks-fails,"/",checks," frames=",frame_count," max_lease=",max_lease)
	print("INN_STREAM_MEMORY ",JSON.stringify(manager.snapshot()))
	quit(0 if fails==0 else 1)
