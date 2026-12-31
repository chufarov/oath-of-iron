extends SceneTree
const Manager=preload("res://optimization/memory_budget_manager.gd")
const Cottage=preload("res://assets/interiors/cottage/cottage_interior.gd")
const Merchant=preload("res://assets/interiors/merchant/MerchantInterior.tscn")
const Runtime=preload("res://assets/interiors/interior_runtime.gd")
const MIB=1024*1024
var city:Node3D
var manager:Node
var rooms:Array[Node3D]=[]
var arts:Array[Node3D]=[]
var fixture_ids:Array=[]
var collision_ids:Array=[]
var checks:=0
var failures:=0
var frames:=0
var max_inflight:=0
var max_leases:=0
var intact:=true
func _initialize():call_deferred("_test")
func check(v:bool,msg:String)->void:
 checks+=1
 if v:print("PASS ",msg)
 else:failures+=1;push_error(msg)
func sample(mib:int,n:int=1)->void:
 for i in n:manager.ingest_host_sample({"physical":4096*MIB,"physical_available":mib*MIB,"available":mib*MIB,"free":mib*MIB})
func invariants()->bool:
 for i in rooms.size():
  var room:=rooms[i];var art:=arts[i]
  if not is_instance_valid(art) or not art.visible or not is_instance_valid(art.active_visual) or not art.active_visual.visible:return false
  if art.active_visual.get_parent()!=art or art.get_child_count()!=1:return false
  var actual:Array=[]
  for n in room.find_children("*","CollisionObject3D",true,false):actual.append(n.get_instance_id())
  actual.sort()
  if actual!=collision_ids[i]:return false
  var id_now:Array=[]
  if i==0:id_now=[room.door_pivot.get_instance_id(),room.chest_lid.get_instance_id()]
  else:id_now=[room.left_pivot.get_instance_id(),room.right_pivot.get_instance_id(),room.lid_pivot.get_instance_id()]
  if id_now!=fixture_ids[i]:return false
 return true
func step()->void:
 manager.pump()
 await process_frame
 var snapshot:Dictionary=manager.snapshot()
 max_inflight=maxi(max_inflight,int(snapshot.inflight_paths));max_leases=maxi(max_leases,int(snapshot.lease_count))
 intact=intact and invariants()
 frames+=1
func wait_state(low:bool,timeout:=15000)->bool:
 var start:=Time.get_ticks_msec()
 while Time.get_ticks_msec()-start<timeout:
  await step()
  var all:=true
  for art in arts:all=all and art.active_low==low and not bool(art.stats().lease)
  if all:await step();return true
  OS.delay_msec(2)
 return false
func wait_idle(timeout:=15000)->bool:
 var start:=Time.get_ticks_msec()
 while Time.get_ticks_msec()-start<timeout:
  await step()
  var s:Dictionary=manager.snapshot()
  if int(s.inflight_paths)==0 and int(s.queued_paths)==0 and int(s.lease_count)==0 and int(s.cache_entries)==0:return true
  OS.delay_msec(2)
 return false
func change(d:float)->void:
 for art in arts:art.update_distance(d)
func _test():
 city=Node3D.new();root.add_child(city)
 manager=Manager.new();manager.read_saved_profile=false;manager.profile=Manager.Profile.CONSTRAINED;root.add_child(manager);manager.set_process(false)
 sample(1600,12)
 var c=Cottage.new();city.add_child(c);c.position=Vector3(-8.5,0,.3);c.rotation.y=PI*.5;c.build(0,false,manager,true)
 var m=Merchant.instantiate();m.position=Vector3(8.5,0,-5.9);m.rotation.y=-PI*.5;m.configure_room_streaming(manager,true,0);city.add_child(m)
 rooms=[c,m];arts=[c.room_art,m.room_visual]
 for i in rooms.size():
  var a:Array=[]
  for n in rooms[i].find_children("*","CollisionObject3D",true,false):a.append(n.get_instance_id())
  a.sort();collision_ids.append(a)
 fixture_ids=[[c.door_pivot.get_instance_id(),c.chest_lid.get_instance_id()],[m.left_pivot.get_instance_id(),m.right_pivot.get_instance_id(),m.lid_pivot.get_instance_id()]]
 check(arts[0].has_meta("static_room_stream") and arts[1].has_meta("static_room_stream"),"both actual room controllers use streamed holder")
 check(arts[0].active_low and arts[1].active_low and invariants(),"complete low proxy loaded at startup")
 check(not ResourceLoader.has_cached(arts[0].high_path) and not ResourceLoader.has_cached(arts[1].high_path),"high PackedScenes not pinned by preloads")
 var rt=Runtime.new();city.add_child(rt)
 rt.register_room(&"cottage",c,AABB(Vector3(-10.7,.28,-1.9),Vector3(4.4,2.4,4.4)),[c.room_art])
 rt.register_room(&"merchant",m,AABB(Vector3(6.39,.19,-8.40),Vector3(4.22,2.94,5.0)),[m.room_visual])
 rt.set_quality(0);rt.update_visibility(Vector3(100,2,100))
 check(arts[0].visible and arts[1].visible,"far low room proxies not hidden by coarse visibility")
 check(arts[0].active_visual.find_children("*","MeshInstance3D",true,false)[0].visibility_range_end==0.0 and arts[1].active_visual.find_children("*","MeshInstance3D",true,false)[0].visibility_range_end==0.0,"proxy no arbitrary distance cutoff")
 change(8.)
 check(await wait_state(false),"required near high on graphics level 0 for both actual rooms")
 check(await wait_idle(),"no idle cache/lease after high load")
 var old_weak:Array[WeakRef]=[]
 for art in arts:old_weak.append(weakref(art.active_visual))
 var high_mesh_weak:Array[WeakRef]=[]
 for art in arts:high_mesh_weak.append(weakref(art.active_visual.find_children("*","MeshInstance3D",true,false)[0].mesh))
 c.door_pivot.rotation.y=.72;c.chest_lid.rotation.x=-.8;m.left_pivot.rotation.y=.62;m.right_pivot.rotation.y=-.63;m.lid_pivot.rotation.x=-1.1
 change(15.)
 for i in 8:await step()
 check(not arts[0].active_low and not arts[1].active_low,"near hysteresis retains high until 17m")
 change(25.)
 check(await wait_state(true),"far swap returns both complete low proxies")
 check(await wait_idle(),"far release drains manager ownership")
 check(old_weak[0].get_ref()==null and old_weak[1].get_ref()==null,"former high node instances actually destroyed")
 check(high_mesh_weak[0].get_ref()==null and high_mesh_weak[1].get_ref()==null,"former high meshes actually released")
 check(not ResourceLoader.has_cached(arts[0].high_path) and not ResourceLoader.has_cached(arts[1].high_path),"no high packed scene pinned after far transition")
 check(is_equal_approx(c.door_pivot.rotation.y,.72) and is_equal_approx(c.chest_lid.rotation.x,-.8) and is_equal_approx(m.left_pivot.rotation.y,.62) and is_equal_approx(m.right_pivot.rotation.y,-.63) and is_equal_approx(m.lid_pivot.rotation.x,-1.1),"door/chest poses unchanged across swaps")
 sample(100,6)
 check(manager.pressure==Manager.Pressure.CRITICAL and not manager.speculative_allowed(),"synthetic physical pressure critical")
 change(15.);change(8.);await step();await step()
 change(25.)
 check(await wait_idle(),"rapid reversal drains required pending jobs")
 check(arts[0].active_low and arts[1].active_low,"no obsolete high committed on reversal")
 change(8.)
 check(await wait_state(false),"both full high required under CRITICAL memory")
 check(await wait_idle(),"critical required jobs released")
 check(intact,"all observed frames preserve complete visuals, fixture and collider identities")
 check(max_inflight<=1 and max_leases<=2,"global loading concurrency bounded, at most one lease per room")
 check(not arts[0].is_processing() and not arts[1].is_processing(),"no idle per-frame streaming work")
 # Real normal branch must still load original with no streamed holder.
 var normal_c=Cottage.new();city.add_child(normal_c);normal_c.build(2,false)
 var normal_m=Merchant.instantiate();city.add_child(normal_m)
 check(not normal_c.room_art.has_meta("static_room_stream") and normal_c.room_art.scene_file_path.ends_with("/CottageRoom.glb"),"normal cottage keeps exact original")
 check(not normal_m.room_visual.has_meta("static_room_stream") and normal_m.room_visual.scene_file_path.ends_with("/MerchantRoom.glb"),"normal merchant keeps exact original")
 normal_c.queue_free();normal_m.queue_free();await process_frame
 print("ROOM_STREAM_RESULT ",checks-failures,"/",checks," frames=",frames," max_inflight=",max_inflight," max_leases=",max_leases)
 print("ROOM_STREAM_STATS ",arts[0].stats(),arts[1].stats(),manager.snapshot())
 city.queue_free();await process_frame;manager.pump();await process_frame
 quit(0 if failures==0 else 1)
