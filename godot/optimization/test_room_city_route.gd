extends SceneTree
const World=preload("res://world.gd")
const Movement=preload("res://movement_dynamics.gd")
const Manager=preload("res://optimization/memory_budget_manager.gd")
const AudioShutdown=preload("res://optimization/audio_shutdown.gd")
var checks:=0
var failures:=0
func check(ok:bool,what:String)->void:
	checks+=1
	if not ok:
		failures+=1
		printerr("INTERIOR_FAIL ",what)

func _initialize()->void:
	call_deferred("run")
func cast(city:Node3D,a:Vector3,b:Vector3,exclude:Array[RID]=[])->Dictionary:
	return city.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,1,exclude))

func walk(body:CharacterBody3D,direction:Vector2,yaw:float,count:int)->int:
	var m:=Movement.new()
	m.configure_body(body)
	var grounded:=0
	body.velocity=Vector3.ZERO
	for i in range(count):
		await physics_frame
		body.velocity=m.step(direction,yaw,false,false,body.velocity,body.is_on_floor(),body.get_floor_normal(),1./60.)
		body.move_and_slide()
		m.observe(body.get_real_velocity(),yaw,1./60.,body.is_on_floor(),body.get_floor_normal())
		if body.is_on_floor():grounded+=1
	return grounded

func room_test(city:Node3D,body:CharacterBody3D,room:Node3D,key:String,door_x:float,heading:float,street_z:float,expect_y:float)->void:
	body.position=room.to_global(Vector3(door_x,.09,street_z))
	body.velocity=Vector3.ZERO
	await physics_frame
	var start:=body.position
	var eye:=start+Vector3.UP*1.6
	var view:=Vector3(0,0,-1).rotated(Vector3.UP,heading)
	var target:String=city.indoor_target(eye,view,body.get_rid())
	check(target.begins_with(key),key+" E target from street: "+target)
	var door_key:=target if target.begins_with(key) else ("cottage-door" if key=="cottage" else "merchant-left")
	var wall_closed:=cast(city,room.to_global(Vector3(door_x-.20,1.1,street_z)),room.to_global(Vector3(door_x-.20,1.1,1.6)),[body.get_rid()])
	check(not wall_closed.is_empty(),key+" closed leaf solid")
	var actors:Array[Vector3]=[start]
	check(city.interior_runtime.toggle(door_key,actors),key+" toggle open")
	for i in range(50):
		city.interior_runtime.advance(1./60.,actors)
		await physics_frame
	check(city.interior_runtime.fixtures[door_key].open,key+" open state")
	check(cast(city,room.to_global(Vector3(door_x,1.1,street_z)),room.to_global(Vector3(door_x,1.1,1.6)),[body.get_rid()]).is_empty(),key+" open doorway clear")
	var grounded:=await walk(body,Vector2(0,-1),heading,66)
	var local:=room.to_local(body.position)
	check(local.z<1.6,key+" body entered actual room; z="+str(local.z))
	check(absf(local.y-expect_y)<.09 and grounded>=50,key+" ramp and floor grounded")
	check(city.lighting_zone_at(body.position+Vector3.UP*1.6)!=&"exterior",key+" correct room zone")
	var out_grounded:=await walk(body,Vector2(0,-1),heading+PI,88)
	check(room.to_local(body.position).z>2.65 and out_grounded>=70,key+" exit to street")
	print("INTERIOR_ROUTE ",key," entered=",local," exit=",room.to_local(body.position)," ground=",grounded,"/",out_grounded)

func wait_room_state(city:Node3D,low:bool)->bool:
	for i in range(600):
		await physics_frame
		var c:Node3D=city.cottage_room.room_art
		var m:Node3D=city.merchant_room.room_visual
		if c.active_low==low and m.active_low==low and not bool(c.stats().lease) and not bool(m.stats().lease):return true
	return false
func wait_inn_state(city:Node3D,low:bool)->bool:
	for i in range(600):
		await physics_frame
		var ok:=true
		for row in city.inn_visuals:ok=ok and bool(row.low)==low
		if ok:return true
	return false

func run()->void:
	var manager:=Manager.new()
	manager.read_saved_profile=false
	manager.profile=Manager.Profile.CONSTRAINED
	root.add_child(manager)
	var city:=World.new()
	city.economy_visuals=true
	city.economy_room_visuals=true
	city.memory_manager=manager
	root.add_child(city)
	var begin:=Time.get_ticks_msec()
	await city.assemble(1,false)
	print("INTERIOR_ASSEMBLE_MS ",Time.get_ticks_msec()-begin)
	for i in range(3):await physics_frame
	check(is_instance_valid(city.cottage_room) and is_instance_valid(city.merchant_room),"three interiors integrated")
	var c_art:Node3D=city.cottage_room.room_art
	var m_art:Node3D=city.merchant_room.room_visual
	check(c_art.has_meta("static_room_stream") and m_art.has_meta("static_room_stream"),"both actual room streamers integrated")
	city.tick_lighting(.31,Vector3(0,1.6,-2.8))
	check(await wait_room_state(city,false),"both near actual high rooms loaded")
	var original_c:Node3D=c_art.active_visual
	var original_m:Node3D=m_art.active_visual
	var c_id:int=c_art.get_instance_id()
	var m_id:int=m_art.get_instance_id()
	var ger_id:int=city.ger.get_instance_id()
	var expected:Array=["inn-door","inn-door-right","cottage-door","merchant-left","merchant-right","inn-chest","cottage-chest","merchant-chest"]
	if is_instance_valid(city.fortifications):expected.append_array(["south-gate-left","south-gate-right"])
	var actual:Array=city.interior_runtime.fixtures.keys();actual.sort();expected.sort()
	check(actual==expected,"all original fixture IDs preserved and new gate leaves explicitly registered")
	var expected_fires:Array[Vector3]=[Vector3(1.93,.36,4.30),city.cottage_room.hearth_world()]
	if is_instance_valid(city.landmarks):
		expected_fires.append(city.landmarks.sites["Forge"].art.to_global(Vector3(-1.72,1.12,-1.30)))
		expected_fires.append(city.landmarks.sites["NobleManor"].art.to_global(Vector3(1.36,.48,-2.55)))
	var actual_fires:Array=city.interior_audio.fires
	var matched:=actual_fires.size()==expected_fires.size()
	for position_ in expected_fires:
		var found:=false
		for emitter in actual_fires:found=found or emitter.global_position.distance_to(position_)<.03
		matched=matched and found
	check(matched,"original hearths and both added spatial hearths at actual modeled locations")
	check(city.tavern_window_openings==4 and city.tavern_bench_supports==8,"tavern openings and benches unchanged")
	check(cast(city,Vector3(1.,1.67,5.55),Vector3(2.75,1.58,5.51)).is_empty(),"Gerd view clear")
	# Real hero-sized collider, real movement code, both directions.
	var body:=CharacterBody3D.new()
	body.collision_mask=3
	var c:=CollisionShape3D.new()
	var shape:=CapsuleShape3D.new()
	shape.radius=.32;shape.height=1.70
	c.shape=shape;c.position.y=.87
	body.add_child(c);root.add_child(body)
	await room_test(city,body,city.cottage_room,"cottage", -1.425,PI*.5,3.8,.34)
	await room_test(city,body,city.merchant_room,"merchant",-1.48,-PI*.5,3.38,.17)
	# Door state and physical fixture identities must survive actual low/high swaps.
	var keys=["cottage-door","merchant-left","merchant-right","cottage-chest","merchant-chest"]
	var saved={}
	for key in keys:
		var r:Dictionary=city.interior_runtime.fixtures[key]
		saved[key]=[r.pivot.get_instance_id(),r.body.get_instance_id(),r.open,r.pivot.rotation]
	var high_c:WeakRef=weakref(original_c);var high_m:WeakRef=weakref(original_m)
	original_c=null;original_m=null
	city.tick_lighting(.31,Vector3(0,1.6,22.0))
	check(await wait_room_state(city,true),"both far complete low proxies swapped")
	await process_frame
	check(high_c.get_ref()==null and high_m.get_ref()==null,"both actual high room instances destroyed")
	check(c_art.visible and m_art.visible and c_art.active_visual.visible and m_art.active_visual.visible,"both far window-visible proxy roots retained")
	city.tick_lighting(.31,Vector3(0,1.6,-2.8))
	check(await wait_room_state(city,false),"both near high restored")
	check(c_id==city.cottage_room.room_art.get_instance_id() and m_id==city.merchant_room.room_visual.get_instance_id() and ger_id==city.ger.get_instance_id(),"stable holder and live NPC identities")
	var preserved:=true
	for key in keys:
		var r:Dictionary=city.interior_runtime.fixtures[key]
		var prior:Array=saved[key]
		preserved=preserved and prior[0]==r.pivot.get_instance_id() and prior[1]==r.body.get_instance_id() and prior[2]==r.open and prior[3].is_equal_approx(r.pivot.rotation)
	check(preserved,"fixture states, pivot/collision references intact")
	for key in ["inn-chest","cottage-chest","merchant-chest"]:
		var actors:Array[Vector3]=[]
		check(city.interior_runtime.toggle(key,actors),key+" open")
		for i in range(40):city.interior_runtime.advance(1./60.,actors)
		var row:Dictionary=city.interior_runtime.fixtures[key]
		check(absf((row.pivot as Node3D).rotation.x-float(row.opened))<.03,key+" lid moves to authored hinge angle")
		check(city.interior_runtime.toggle(key,actors),key+" close")
		for i in range(40):city.interior_runtime.advance(1./60.,actors)
		check(absf((row.pivot as Node3D).rotation.x-float(row.closed))<.03,key+" lid returns")
	city.interior_audio.sample_zone(&"tavern",1.)
	check(city.interior_audio.exterior_filter.cutoff_hz<1300.,"acoustic exterior attenuation")
	city.interior_audio.sample_zone(&"merchant",1.)
	check(city.interior_audio.room_reverb.room_size>.6,"different stone room reverb")
	city.apply_quality(0)
	check(await wait_inn_state(city,true),"inn low geometry active")
	city.apply_quality(2)
	city.update_inn_lod(Vector3(0,1.6,7.2))
	check(await wait_inn_state(city,false),"near detailed inn geometry restored")
	var paging:Dictionary=manager.snapshot()
	check(int(paging.visual_install_frame_peak)<=1 and int(paging.visual_installs_completed)>=4,"shared world-wide visual install budget across architecture and rooms")
	print("ROOM_GLOBAL_ADMISSION ",paging.visual_install_frame_peak," installs ",paging.visual_installs_completed)
	print("INTERIOR_STRICT_RESULT ",checks-failures,"/",checks)
	if AudioShutdown.stop_players(city)>0:await AudioShutdown.drain(self)
	city.queue_free();body.queue_free()
	await process_frame
	for i in range(10):manager.pump();await process_frame
	quit(0 if failures==0 else 1)
