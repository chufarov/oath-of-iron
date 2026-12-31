extends RefCounted
## Deterministic diagnostic, no save/appearance/preferences writes.
## Full mode: 1000 frames per fixed camera; quick mode only gives means
## and counts, never labels insufficient samples as 1% / 0.1% lows.
var game:Node3D
var tree:SceneTree
var graphical:=true
var native_play:=false
var samples:=1000
var warmup:=60
var quality:=2
var out:=""
var results:Array[Dictionary]=[]
var load_started:=0
var repeat_count:=1
var repeat_index:=1
var run_id:=""
var scene_filter:PackedStringArray=[]
var raw_stream:FileAccess
var csv_stream:FileAccess
var raw_count:=0
var stream_ok:=true
var pipeline_ids:Dictionary={}
var pipeline_labels:PackedStringArray=[]
var quick:=false
const LEGACY_COMMON=["street","market","tavern","vegetation-edge","night-city","merchant"]
# Explicit capability access: historical benchmark adapter may have no
# current civic/residency/profile properties. Missing is not zero.
func _optional(obj:Object,key:String,default:Variant=null)->Variant:
	if not is_instance_valid(obj):return default
	for property in obj.get_property_list():
		if str(property.name)==key:return obj.get(key)
	return default

func _snapshot()->Dictionary:
	var value:Variant=_optional(game,"benchmark_snapshot",{})
	return value if value is Dictionary else {}

func _has_civic_layout()->bool:
	return is_instance_valid(_optional(game.city,"landmarks"))

func _allocator()->Variant:
	var bytes:=_monitor(Performance.MEMORY_STATIC)
	# Official release templates can expose this debug allocator monitor
	# as 0: unsupported, NOT a process consuming zero bytes.
	return bytes if bytes>0. else null
const DRAW_KEYS=["visible_draws","shadow_draws","canvas_draws","visible_primitives","shadow_primitives","total_draws","total_primitives"]
const PIPELINE_KEYS=["PIPELINE_COMPILATIONS_CANVAS","PIPELINE_COMPILATIONS_MESH","PIPELINE_COMPILATIONS_SURFACE","PIPELINE_COMPILATIONS_DRAW","PIPELINE_COMPILATIONS_SPECIALIZATION"]
var frame_csv:PackedStringArray=["scenario,frame,wall_ms,sim_cpu_ms,render_cpu_ms,render_gpu_ms,visible_draws,shadow_draws,canvas_draws,visible_primitives,shadow_primitives,total_draws,total_primitives,static_memory_B,video_bytes,nodes,resources,physics_pairs,run_id,repeat,perspective,hour,weather,engine_texture_memory_B,engine_buffer_memory_B,finite_camera_and_player,physics_active_objects,orphan_node_count"]

func _args()->void:
	var args:=OS.get_cmdline_user_args()
	graphical=DisplayServer.get_name()!="headless"
	quick="--bench-quick" in args
	native_play=graphical and not quick
	quality=game.quality
	if not graphical:samples=240;warmup=30
	if quick:samples=6;warmup=3
	for arg in args:
		if arg.begins_with("--bench-samples="):
			samples=clampi(int(arg.trim_prefix("--bench-samples=")),3,4000)
		if arg.begins_with("--bench-quality=") and _snapshot().is_empty():
			quality=clampi(int(arg.trim_prefix("--bench-quality=")),0,3)
		if arg.begins_with("--bench-output="):out=arg.trim_prefix("--bench-output=")
		if arg.begins_with("--bench-repeats="):repeat_count=clampi(int(arg.trim_prefix("--bench-repeats=")),1,5)
		if arg.begins_with("--bench-run-id="):run_id=arg.trim_prefix("--bench-run-id=").validate_filename().replace(",","_")
		if arg.begins_with("--bench-scenes="):scene_filter=arg.trim_prefix("--bench-scenes=").split(",",false)
	if run_id.is_empty():run_id=Time.get_datetime_string_from_system(false,true).replace(":","-").replace(" ","_")+"-"+str(OS.get_process_id())
	if out.is_empty():out="user://benchmarks/"+run_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	# Only RenderingDevice backends report these compilation counters. A
	# headless dummy or Compatibility GL zero is not evidence of no compilation.
	if graphical and RenderingServer.get_current_rendering_method() in ["forward_plus","mobile"] and RenderingServer.get_rendering_device()!=null:
		for key in PIPELINE_KEYS:
			if ClassDB.class_has_integer_constant("Performance",key):
				pipeline_ids[key]=ClassDB.class_get_integer_constant("Performance",key)
				pipeline_labels.append(key.to_lower())
	if not pipeline_labels.is_empty():frame_csv[0]+=","+",".join(pipeline_labels)

func _pipeline_snapshot()->Dictionary:
	var row:Dictionary={}
	for label in pipeline_ids:row[label.to_lower()]=_monitor(int(pipeline_ids[label]))
	return row

func _hardware_metadata()->Dictionary:
	var adapter:Variant=RenderingServer.get_video_adapter_name() if graphical else null
	var software:Variant=null
	if adapter is String:
		var low:String=adapter.to_lower()
		software=true if ("llvmpipe" in low or "swiftshader" in low or "softpipe" in low or "software" in low or "lavapipe" in low) else null
	var mem:Variant=OS.call("get_memory_info") if OS.has_method("get_memory_info") else null
	var vendor:Variant=RenderingServer.call("get_video_adapter_vendor") if graphical and RenderingServer.has_method("get_video_adapter_vendor") else null
	var version:Variant=RenderingServer.call("get_video_adapter_api_version") if graphical and RenderingServer.has_method("get_video_adapter_api_version") else null
	var os_version:Variant=OS.call("get_version") if OS.has_method("get_version") else null
	var distro:Variant=OS.call("get_distribution_name") if OS.has_method("get_distribution_name") else null
	return {"gpu":adapter,"adapter_vendor":vendor,"adapter_api_version":version,"software_renderer_detected":software,"cpu_cores":OS.get_processor_count(),"cpu_logical_processors":OS.get_processor_count(),"cpu_count_label":"OS-reported logical processor count, not physical-core count.","cpu_name":OS.get_processor_name(),"os":OS.get_name(),"os_version":os_version,"os_distribution":distro,"system_memory_info_OS_bytes":mem,"system_memory_label":"OS.get_memory_info is system/stack information reported by OS API; not process RSS or hardware VRAM.","process_rss_B":null,"hardware_vram_capacity_B":null,"display_server":DisplayServer.get_name()}

func _csv_cell(value:Variant)->String:
	if value==null:return ""
	if value is float:return "%.4f"%value
	return str(value).replace(",","_").replace("\n","_")

func _monitor(which:int)->float:
	return Performance.get_monitor(which)

func _quantile(sorted:Array[float],q:float)->float:
	return sorted[clampi(ceili(float(sorted.size())*q)-1,0,sorted.size()-1)]

func _mean(values:Array[float])->float:
	var sum:=0.
	for value in values:sum+=value
	return sum/maxi(1,values.size())

func _slow_fps(sorted:Array[float],fraction:float)->Variant:
	if float(sorted.size())*fraction<1.0:return null
	var count:=ceili(float(sorted.size())*fraction)
	var ms:=0.
	for i in range(sorted.size()-count,sorted.size()):ms+=sorted[i]
	return 1000./maxf(.001,ms/count)

func _summary(name_:String,times:Array[float],sim:Array[float],cpu:Array[float],gpu:Array[float],draws:Array[Array],elapsed:int)->Dictionary:
	times.sort()
	sim.sort()
	var result:Dictionary={"name":name_,"samples":times.size(),"wall_mean_ms":_mean(times),"wall_p50_ms":_quantile(times,.5),"wall_p95_ms":_quantile(times,.95),"wall_max_ms":times.back(),"sim_mean_ms":_mean(sim),"sim_p95_ms":_quantile(sim,.95),"elapsed_ms":elapsed}
	var pauses:=0
	for sample in times:
		if sample>50.:pauses+=1
	result["frames_over_50_ms"]=pauses
	# Frame pacing in headless mode reflects the test runner, not playable FPS.
	result["mean_fps"]=1000./maxf(.001,_mean(times)) if graphical else null
	result["one_percent_low_fps"]=_slow_fps(times,.01) if graphical else null
	result["point_one_percent_low_fps"]=_slow_fps(times,.001) if graphical else null
	result["wall_p99_ms"]=_quantile(times,.99) if times.size()>=100 else null
	result["render_cpu_ms"]=null if not graphical or cpu.is_empty() else _mean(cpu)
	result["render_gpu_ms"]=null if not graphical or gpu.is_empty() else _mean(gpu)
	for i in range(7):
		var col:Array[float]=[]
		for row in draws:
			if row[i]!=null:col.append(float(row[i]))
		result[["visible_draws","shadow_draws","canvas_draws","visible_primitives","shadow_primitives","total_draws","total_primitives"][i]]=_mean(col) if graphical and not col.is_empty() else null
	result["engine_static_memory_B"]=_allocator()
	result["engine_video_memory_B"]=_monitor(Performance.RENDER_VIDEO_MEM_USED) if graphical else null
	result["engine_texture_memory_B"]=_monitor(Performance.RENDER_TEXTURE_MEM_USED) if graphical else null
	result["engine_buffer_memory_B"]=_monitor(Performance.RENDER_BUFFER_MEM_USED) if graphical else null
	result["node_count"]=_monitor(Performance.OBJECT_NODE_COUNT)
	result["resource_count"]=_monitor(Performance.OBJECT_RESOURCE_COUNT)
	result["orphan_node_count"]=_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	result["physics_pairs"]=_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)
	result["physics_active_objects"]=_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)
	return result

func _place(eye:Vector3,target:Vector3,hour:float,weather:=0.,third:=false)->void:
	var base:=eye-Vector3.UP*1.65
	var d:=target-eye
	var heading:=atan2(-d.x,-d.z)
	# Same game camera API used by existing capture and playable scene tests.
	if game.has_method("_qa_place_hero") and game.has_method("_aim_at"):
		game._qa_place_hero(base,heading,third)
		game._aim_at(target)
	else:
		# 91fcc38 pre-civic API: these are its real CharacterBody, locomotion,
		# hero rig and view setters. Do not copy current gameplay code into it.
		game.hero.position=base
		game.hero_model.position=base
		game.hero.velocity=Vector3.ZERO
		game.hero_model.rotation.y=heading
		game.locomotion.reset(heading)
		if is_instance_valid(game.hero_controller):game.hero_controller.reset_contacts()
		game.yaw=heading
		var aim:Vector3=target-game.hero_eye()
		game.pitch=clampf(atan2(aim.y,Vector2(aim.x,aim.z).length()),-1.15,1.15)
		game._set_camera_mode(third)
		game.update_view()
	game.city.light_director.set_time(hour,true)
	game.city.light_director.set_weather(weather,true)
	game.city.tick_lighting(.35,game.camera.global_position)

func _site_eye(at:Vector3)->Vector3:
	at.y=game.city.surface_height(at.x,at.z)+.035+1.65
	return at

func _shot(name_:String,eye:Vector3,target:Vector3,hour:=13.,weather:=0.,third:=false,expected_zone:="exterior")->Dictionary:
	return {"name":name_,"eye":eye,"target":target,"hour":hour,"weather":weather,"third":third,"expected_zone":expected_zone}

func _shots()->Array[Dictionary]:
	# Original six points preserved for longitudinal comparisons. The extra
	# sites use coordinates from actual capture_landmarks/fortifications
	# and capture_interiors, not proxy geometry or purpose-built scenes.
	var rows:Array[Dictionary]=[
		_shot("street",Vector3(-.5,1.68,1.3),Vector3(-1.6,1.10,-8.8)),
		_shot("market",Vector3(1.35,1.68,-3.9),Vector3(-4.5,1.05,-5.0)),
		_shot("tavern",Vector3(.1,1.68,9.3),Vector3(2.7,1.32,5.6),13.,0.,false,"tavern"),
		_shot("vegetation-edge",Vector3(-2.2,1.68,-8.1),Vector3(-5.4,.15,-9.6)),
		_shot("night-city",Vector3(-.5,1.68,1.3),Vector3(-1.6,1.10,-8.8),0.),
		_shot("merchant",game.city.merchant_room.to_global(Vector3(-1.6,1.87,1.65)),game.city.merchant_room.to_global(Vector3(.45,1.5,-1.35)),13.,0.,false,"merchant"),
		_shot("street-third",Vector3(-.5,1.68,1.3),Vector3(-1.6,1.10,-8.8),13.,0.,true),
		_shot("market-rain",Vector3(1.35,1.68,-3.9),Vector3(-4.5,1.05,-5.0),13.,1.,true),
		_shot("tavern-night",Vector3(.1,1.68,9.3),Vector3(2.7,1.32,5.6),0.,0.,false,"tavern"),
		_shot("market-night-rain",Vector3(1.35,1.68,-3.9),Vector3(-4.5,1.05,-5.0),0.,1.),
		_shot("gate-first",_site_eye(Vector3(0.,0.,21.10)),Vector3(0.,3.55,16.3)),
		_shot("gate-third",_site_eye(Vector3(1.7,0.,20.5)),Vector3(0.,3.4,16.3),13.,0.,true),
		_shot("church-exterior",_site_eye(Vector3(-11.66,0.,-10.0)),Vector3(-16.,4.6,-5.7)),
		_shot("church-hall",_site_eye(Vector3(-12.4,0.,-5.7)),Vector3(-18.5,1.65,-5.7),13.,0.,false,"church"),
		_shot("rathaus-exterior",_site_eye(Vector3(11.9,0.,-2.7)),Vector3(16.,3.8,-7.2)),
		_shot("rathaus-hall",_site_eye(Vector3(13.1,0.,-7.2)),Vector3(17.5,1.4,-7.2),13.,0.,false,"rathaus"),
		_shot("manor-exterior",_site_eye(Vector3(-9.4,0.,12.6)),Vector3(-15.8,3.8,7.8),13.,0.,true),
		_shot("manor-hall",_site_eye(Vector3(-13.0,0.,7.8)),Vector3(-17.7,1.45,7.8),13.,0.,false,"noblemanor"),
		_shot("forge-exterior",_site_eye(Vector3(10.6,0.,4.0)),Vector3(15.7,2.1,6.),13.,0.,true),
		_shot("forge-interior",_site_eye(Vector3(13.45,0.,6.)),Vector3(16.5,1.35,6.7),13.,0.,false,"forge")]
	if is_instance_valid(game.city.cottage_room):
		var cottage:Node3D=game.city.cottage_room
		rows.append(_shot("cottage",cottage.to_global(Vector3(-.9,1.98,1.60)),cottage.to_global(Vector3(.5,1.5,-1.4)),13.,0.,false,"cottage"))
	return rows

func _step_frame()->void:
	await tree.process_frame
	if graphical:await RenderingServer.frame_post_draw

func _finite_state()->bool:
	return game.camera.global_transform.is_finite() and game.hero.global_transform.is_finite() and game.hero.velocity.is_finite() and game.hero.get_real_velocity().is_finite() and is_finite(game.locomotion.actual_planar_speed)

func _open_raw()->bool:
	raw_stream=FileAccess.open(out+"/frames.json",FileAccess.WRITE)
	csv_stream=FileAccess.open(out+"/frames.csv",FileAccess.WRITE)
	if raw_stream==null or csv_stream==null:return false
	raw_stream.store_string('{"run_id":'+JSON.stringify(run_id)+',"samples":[')
	csv_stream.store_string(frame_csv[0]+"\n")
	return true

func _flush_scene(raw:Array[Dictionary],csv:PackedStringArray)->void:
	# Bounded per-view buffering: don't retain previous sample dictionaries
	# and CSV rows in the measured engine allocator across the whole run.
	csv_stream.store_string("\n".join(csv)+"\n")
	var chunks:PackedStringArray=[]
	for row in raw:chunks.append(JSON.stringify(row))
	if not chunks.is_empty():
		raw_stream.store_string(("," if raw_count>0 else "")+",".join(chunks))
		raw_count+=chunks.size()
	raw_stream.flush();csv_stream.flush()
	stream_ok=stream_ok and raw_stream.get_error()==OK and csv_stream.get_error()==OK

func _close_raw()->bool:
	raw_stream.store_string("]}")
	raw_stream.flush();csv_stream.flush()
	var ok:=stream_ok and raw_stream.get_error()==OK and csv_stream.get_error()==OK
	raw_stream.close();csv_stream.close()
	return ok

func _landmark_residency()->Dictionary:
	var visible_lod:Dictionary={}
	var landmarks:Variant=_optional(game.city,"landmarks")
	if not is_instance_valid(landmarks):return visible_lod
	for art in landmarks.arts:
		visible_lod[str(art.building_type)]={"high_resident":is_instance_valid(art.visual),"visible_lod":1 if art.low_active else 0}
	return visible_lod

func _architecture_residency()->Dictionary:
	var arts:Array=game.city.architecture_art.duplicate()
	for key in ["residence_set","landmarks","fortifications"]:
		var group:Variant=_optional(game.city,key)
		if is_instance_valid(group):arts.append_array(group.arts)
	var high:=0;var low:=0;var streamed:=0;var invisible:=0
	for art in arts:
		if is_instance_valid(art.visual):high+=1
		if is_instance_valid(art.low_visual):low+=1
		if art.has_method("economy_stats"):streamed+=1
		if not ((is_instance_valid(art.visual) and art.visual.visible) or (is_instance_valid(art.low_visual) and art.low_visual.visible)):invisible+=1
	return {"count":arts.size(),"high_resident":high,"low_resident":low,"streamed":streamed,"invisible_pairs":invisible}

func _room_residency()->Dictionary:
	var result:Dictionary={}
	for key in ["cottage_room","merchant_room"]:
		var room:Variant=_optional(game.city,key)
		if not is_instance_valid(room):continue
		var art:Variant=_optional(room,"room_art" if key=="cottage_room" else "room_visual")
		if not is_instance_valid(art):continue
		if art.has_method("stats") and art.has_meta("static_room_stream"):
			result[key]=art.stats()
		else:result[key]={"streamed":false,"high_resident":true,"visible":art.visible}
	return result

func _memory_snapshot()->Variant:
	var manager:Variant=_optional(game,"memory_manager")
	return manager.snapshot() if is_instance_valid(manager) and manager.has_method("snapshot") else null

func _population_snapshot()->Variant:
	var life:Variant=_optional(game.city,"life")
	if not is_instance_valid(life):return null
	var actors:Variant=_optional(life,"actors")
	if not actors is Dictionary:return null
	var active:=0
	if life.has_method("_active"):
		for id in actors:
			if life._active(id):active+=1
	return {"registered_actors":actors.size(),"active_actors":active if life.has_method("_active") else null,"decision_samples":_optional(life,"decision_samples"),"decision_usec_total":_optional(life,"decision_usec"),"max_tick_usec":_optional(life,"max_tick_usec")}

func _placement_matches(eye:Vector3)->bool:
	var want:=eye-Vector3.UP*1.65
	var actual:Vector3=game.hero.global_position
	return actual.is_finite() and Vector2(actual.x-want.x,actual.z-want.z).length()<=.30 and absf(actual.y-want.y)<=.35

func _collect(shot:Dictionary)->void:
	await tree.physics_frame
	var name_:String=shot.name
	_place(shot.eye,shot.target,shot.hour,shot.weather,shot.third)
	var viewport:=game.get_viewport()
	var rid:=viewport.get_viewport_rid()
	var time_values:Array[float]=[]
	var cpu_values:Array[float]=[]
	var render_cpu:Array[float]=[]
	var render_gpu:Array[float]=[]
	var draws:Array[Array]=[]
	var scene_raw:Array[Dictionary]=[]
	var scene_csv:PackedStringArray=[]
	# Pipeline counters, when available, are cumulative backend counters.
	# Snapshot before warmup as well as after; never invent unsupported zeros.
	var pipe_before:=_pipeline_snapshot()
	var invalid_warmup:=0
	for i in range(warmup):
		if not native_play:
			# CharacterBody3D.move_and_slide chooses delta from the engine's
			# current phase. Calling this from process_frame could give a
			# zero render delta and an infinite real velocity/camera bob.
			await tree.physics_frame
			game._physics_process(1./60.)
		await _step_frame()
		if not _finite_state():invalid_warmup+=1
	var pipe_warm:=_pipeline_snapshot()
	var zone:String=String(game.city.lighting_zone_at(game.hero.global_position))
	var placement_after_warmup:=_placement_matches(shot.eye)
	var memory_at_capture:Variant=_memory_snapshot()
	var population_at_capture:Variant=_population_snapshot()
	var camera_at:Vector3=game.camera.global_position
	var residency_at_capture:=_landmark_residency()
	var architecture_at_capture:=_architecture_residency()
	var rooms_at_capture:=_room_residency()
	var screenshot:Variant=null
	if graphical:
		var img:=viewport.get_texture().get_image()
		var suffix:="" if repeat_count==1 else "_r"+str(repeat_index)
		screenshot=false
		if img!=null and not img.is_empty():screenshot=img.save_png(out+"/"+name_+suffix+".png")==OK
	var started:=Time.get_ticks_msec()
	var invalid_frames:=0
	var manual_not_physics_frames:=0
	for i in range(samples):
		if not native_play:await tree.physics_frame
		var tick:=Time.get_ticks_usec()
		if not native_play:
			if not Engine.is_in_physics_frame():manual_not_physics_frames+=1
			game._physics_process(1./60.)
		var sim_ms:float=float(Time.get_ticks_usec()-tick)/1000.
		await _step_frame()
		if native_play:sim_ms=_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.
		var wall_ms:float=float(Time.get_ticks_usec()-tick)/1000.
		var finite_camera:=_finite_state()
		if not finite_camera:invalid_frames+=1
		time_values.append(wall_ms)
		cpu_values.append(sim_ms)
		var rc:Variant=null
		var rg:Variant=null
		var row:Array=[null,null,null,null,null,null,null]
		if graphical:
			var cpu_ms:=RenderingServer.viewport_get_measured_render_time_cpu(rid)
			var gpu_ms:=RenderingServer.viewport_get_measured_render_time_gpu(rid)
			if cpu_ms>0.:
				rc=cpu_ms;render_cpu.append(cpu_ms)
			if gpu_ms>0.:
				rg=gpu_ms;render_gpu.append(gpu_ms)
			row=[viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)]
		draws.append(row)
		# Raw rows are constructed only after sample timing is captured.
		var alloc:Variant=_allocator()
		var video:Variant=_monitor(Performance.RENDER_VIDEO_MEM_USED) if graphical else null
		var texture:Variant=_monitor(Performance.RENDER_TEXTURE_MEM_USED) if graphical else null
		var buffer:Variant=_monitor(Performance.RENDER_BUFFER_MEM_USED) if graphical else null
		var nodes:=_monitor(Performance.OBJECT_NODE_COUNT)
		var resources:=_monitor(Performance.OBJECT_RESOURCE_COUNT)
		var pairs:=_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)
		var active:=_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)
		var orphans:=_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		var pipe:=_pipeline_snapshot()
		var perspective:="third" if game.third else "first"
		var raw:Dictionary={"scenario":name_,"frame":i,"wall_ms":wall_ms,"sim_cpu_ms":sim_ms,"render_cpu_ms":rc,"render_gpu_ms":rg,"engine_static_memory_B":alloc,"engine_video_memory_B":video,"engine_texture_memory_B":texture,"engine_buffer_memory_B":buffer,"nodes":nodes,"resources":resources,"physics_pairs":pairs,"physics_active_objects":active,"orphan_node_count":orphans,"run_id":run_id,"repeat":repeat_index,"perspective":perspective,"hour":shot.hour,"weather":shot.weather,"pipeline_compilations":pipe if not pipe.is_empty() else null,"finite_camera_and_player":finite_camera}
		for j in range(DRAW_KEYS.size()):raw[DRAW_KEYS[j]]=row[j]
		scene_raw.append(raw)
		var csv:Array=[name_,i,wall_ms,sim_ms,rc,rg]
		csv.append_array(row)
		csv.append_array([alloc,video,nodes,resources,pairs,run_id,repeat_index,perspective,shot.hour,shot.weather,texture,buffer,finite_camera,active,orphans])
		for label in pipeline_labels:csv.append(pipe.get(label))
		var cells:PackedStringArray=[]
		for value in csv:cells.append(_csv_cell(value))
		scene_csv.append(",".join(cells))
	var result:=_summary(name_,time_values,cpu_values,render_cpu,render_gpu,draws,Time.get_ticks_msec()-started)
	var pipe_end:=_pipeline_snapshot()
	var actual_hour:float=game.city.light_director.get_time()
	var actual_weather:float=game.city.light_director.get_weather()
	var weather_matches:=absf(actual_hour-float(shot.hour))<.001 and absf(actual_weather-float(shot.weather))<.001
	var perspective_matches:bool=game.third==shot.third
	var pipe_delta:Dictionary={}
	for label in pipe_end:
		pipe_delta[label]={"warmup":pipe_warm[label]-pipe_before[label],"measured":pipe_end[label]-pipe_warm[label]}
	result.merge({"run_id":run_id,"repeat":repeat_index,"perspective":"third" if game.third else "first","hour":shot.hour,"weather":shot.weather,"eye_requested":str(shot.eye),"target_requested":str(shot.target),"camera_after_warmup":str(camera_at),"camera_end":str(game.camera.global_position),"hero_position_end":str(game.hero.global_position),"actual_zone":zone,"expected_zone":shot.expected_zone,"zone_matches":zone==shot.expected_zone and String(game.city.lighting_zone_at(game.hero.global_position))==shot.expected_zone,"placement_matches":placement_after_warmup and _placement_matches(shot.eye),"memory_at_capture":memory_at_capture,"memory_at_end":_memory_snapshot(),"population_at_capture":population_at_capture,"population_at_end":_population_snapshot(),"pipeline_compilations_delta":pipe_delta if not pipe_delta.is_empty() else null,"invalid_camera_frames":invalid_frames,"invalid_warmup_frames":invalid_warmup,"manual_outside_physics_frames":manual_not_physics_frames,"screenshot_saved":screenshot,"actual_hour":actual_hour,"actual_weather":actual_weather,"weather_matches":weather_matches,"perspective_matches":perspective_matches,"valid_view":invalid_frames==0 and invalid_warmup==0 and manual_not_physics_frames==0 and weather_matches and perspective_matches and placement_after_warmup and _placement_matches(shot.eye)})
	result["civic_lod_at_capture"]=residency_at_capture
	result["architecture_at_capture"]=architecture_at_capture
	result["rooms_at_capture"]=rooms_at_capture
	result["rooms_at_end"]=_room_residency()
	result["architecture_at_end"]=_architecture_residency()
	result["civic_lod_at_end"]=_landmark_residency()
	results.append(result)
	_flush_scene(scene_raw,scene_csv)
	print("BENCH_SCENE ",JSON.stringify(result))

func _route()->Dictionary:
	await tree.physics_frame
	# Same controller, actual collisions and doorway traversal, not camera teleport.
	_place(Vector3(0,1.72,7.5),Vector3(0,1.72,-10),13.)
	var path_frames:=int(180 if "--bench-quick" in OS.get_cmdline_user_args() else 330)
	var steps:Array[float]=[]
	var ground:=0
	var invalid_frames:=0
	var outside_physics_frames:=0
	var min_z:float=game.hero.position.z
	var initial:Vector3=game.hero.position
	var route_nodes:=_monitor(Performance.OBJECT_NODE_COUNT)
	var start_mem:Variant=_allocator()
	for i in range(path_frames*2):
		await tree.physics_frame
		if not Engine.is_in_physics_frame():outside_physics_frames+=1
		var t:=Time.get_ticks_usec()
		var direction:=Vector2(0,-1) if i<path_frames else Vector2(0,1)
		game._move_player(direction,false,false,false,1./60.,2.05)
		game.city.tick_lighting(1./60.,game.camera.global_position)
		game.city.tick_life(1./60.,game.hero.position,null,game.camera.global_position)
		game.city.update_interiors(1./60.,game.hero,false)
		game.update_view()
		if game.hero.is_on_floor():ground+=1
		if not _finite_state():invalid_frames+=1
		min_z=minf(min_z,game.hero.position.z)
		steps.append(float(Time.get_ticks_usec()-t)/1000.)
	steps.sort()
	return {"ticks":steps.size(),"sim_mean_ms":_mean(steps),"sim_p95_ms":_quantile(steps,.95),"sim_p99_ms":_quantile(steps,.99),"sim_max_ms":steps.back(),"start_z":initial.z,"min_z":min_z,"final_z":game.hero.position.z,"grounded_ticks":ground,"route_matches":min_z<initial.z-1.0 and game.hero.position.z>min_z+.5,"invalid_camera_frames":invalid_frames,"manual_outside_physics_frames":outside_physics_frames,"nodes_before":route_nodes,"nodes_after":_monitor(Performance.OBJECT_NODE_COUNT),"allocator_before_B":start_mem,"allocator_after_B":_allocator()}

func _inventory()->Dictionary:
	var before:Variant=_allocator()
	var timings:Array[float]=[]
	for i in range(3):
		var start:=Time.get_ticks_usec()
		game.equipment_menu()
		await _step_frame()
		timings.append(float(Time.get_ticks_usec()-start)/1000.)
		game.inventory_panel.close()
		await _step_frame()
	return {"open_to_first_frame_ms":timings,"allocator_before_B":before,"allocator_after_close_B":_allocator(),"orphan_after_close":_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)}

# Opt-in wall-clock soak. Uses the same real collision-controlled tavern
# traversal, actual inventory UI, and bounded checkpoint staging to exercise
# streaming. Does not write player saves or preferences; output is JSONL.
func _soak(duration_seconds:float)->Dictionary:
	var file:=FileAccess.open(out+"/soak.jsonl",FileAccess.WRITE)
	if file==null:return {"ok":false,"reason":"cannot open soak log"}
	var started:=Time.get_ticks_msec()
	var stop:=started+int(duration_seconds*1000.)
	var cycles:=0;var bad:=0;var gameplay_cycles:=0
	var mixed:bool="--bench-soak-gameplay" in OS.get_cmdline_user_args()
	if mixed and (not game.has_method("smoke_duel") or not game.has_method("smoke_interaction") or graphical):
		file.close();return {"ok":false,"reason":"mixed QA requires this headless edition and dedicated save"}
	var fixture_state:Dictionary={}
	var starting_interactions:Dictionary={}
	if mixed:
		starting_interactions=game.interactions.snapshot()
		for k in game.city.interior_runtime.fixtures:
			var f:Dictionary=game.city.interior_runtime.fixtures[k]
			fixture_state[k]=bool(f.open)
		# Fixture starts with open tavern entrance and closed chest. Actual
		# subsequent open/close/pickup uses normal input and collision logic.
		fixture_state["inn-door"]=true;fixture_state["inn-door-right"]=true;fixture_state["inn-chest"]=false
	var points:=_shots().filter(func(row):return row.name in ["street","gate-first","church-hall","forge-interior","merchant","tavern"])
	while Time.get_ticks_msec()<stop:
		var route:=await _route()
		if route.invalid_camera_frames!=0 or route.grounded_ticks!=route.ticks or not route.route_matches:bad+=1
		game.ui.show()
		await _inventory()
		game.ui.hide()
		# Separate known positions exercise room/architecture paging without
		# pretending these checkpoint jumps are pathfinding or movement.
		for shot in points:
			await tree.physics_frame
			_place(shot.eye,shot.target,shot.hour,shot.weather,shot.third)
			for j in range(120):
				await tree.physics_frame
				game._physics_process(1./60.)
				if not _finite_state():bad+=1
			var residency:=_architecture_residency()
			if residency.invisible_pairs!=0 or not _placement_matches(shot.eye) or String(game.city.lighting_zone_at(game.hero.global_position))!=shot.expected_zone:bad+=1
			var memory:Variant=_memory_snapshot()
			var row:Dictionary={"elapsed_seconds":float(Time.get_ticks_msec()-started)/1000.,"cycle":cycles,"view":shot.name,"allocator_B":_allocator(),"node_count":_monitor(Performance.OBJECT_NODE_COUNT),"resource_count":_monitor(Performance.OBJECT_RESOURCE_COUNT),"orphans":_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),"memory":memory,"architecture":residency,"rooms":_room_residency(),"failures":bad}
			file.store_line(JSON.stringify(row));file.flush()
			if bad>0 or Time.get_ticks_msec()>=stop:break
		if mixed and bad==0:
			# Restore QA fixture, not user save. The normal gameplay commands then
			# execute the very same strict smoke paths (no shortened predicates).
			game.ui.show()
			game.set_physics_process(true)
			game.resume()
			var restored:bool=game.interactions.restore(starting_interactions)
			for k in fixture_state:
				var f:Dictionary=game.city.interior_runtime.fixtures[k]
				f.open=fixture_state[k];f.target=f.opened if f.open else f.closed;f.angular_velocity=0.0
				if f.type=="door":f.pivot.rotation.y=f.target
				else:f.pivot.rotation.x=f.target
			var interaction_ok:bool=await game.smoke_interaction(false) if restored else false
			var duel_ok:bool=await game.smoke_duel(false) if interaction_ok else false
			var original_quality:int=game.quality
			game.quality=0;game.city.apply_quality(0);game._apply_hero_quality();game.graphics_controls.apply(game)
			await tree.process_frame
			game.quality=original_quality;game.city.apply_quality(original_quality);game._apply_hero_quality();game.graphics_controls.apply(game)
			await tree.process_frame
			var settings_ok:bool=game.city.architecture_quality==original_quality
			game.set_physics_process(false);game.resume();game.ui.hide()
			if not (interaction_ok and duel_ok and settings_ok):bad+=1
			else:gameplay_cycles+=1
			var gameplay_row:Dictionary={"elapsed_seconds":float(Time.get_ticks_msec()-started)/1000.,"cycle":cycles,"view":"gameplay","interaction_save_load":interaction_ok,"dialogue_duel":duel_ok,"settings_restore":settings_ok,"node_count":_monitor(Performance.OBJECT_NODE_COUNT),"resource_count":_monitor(Performance.OBJECT_RESOURCE_COUNT),"orphans":_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),"allocator_B":_allocator(),"memory":_memory_snapshot(),"failures":bad}
			file.store_line(JSON.stringify(gameplay_row));file.flush()
		cycles+=1
		if bad>0:break
	file.close()
	return {"ok":bad==0 and Time.get_ticks_msec()>=stop and (not mixed or gameplay_cycles>0),"wall_seconds":float(Time.get_ticks_msec()-started)/1000.,"requested_seconds":duration_seconds,"cycles":cycles,"gameplay_cycles":gameplay_cycles,"failures":bad,"scope":"actual door route/inventory, staged room checkpoints, actual interaction/save-load, dialogue and training duel, graphics switch (isolated QA save)" if mixed else "actual door route and inventory, staged room checkpoints; no combat or save/load stress claim"}


func _write(name_:String,content:String)->bool:
	var file:=FileAccess.open(out+"/"+name_,FileAccess.WRITE)
	if file==null:return false
	file.store_string(content)
	return true

func run(owner:Node3D,start_ms:int)->void:
	game=owner
	tree=game.get_tree()
	load_started=start_ms
	_args()
	var startup_level:int=game.quality
	var snapshot:=_snapshot()
	var profile:Variant=_optional(game,"perf_settings")
	var respect_display:bool=bool(snapshot.get("respect_display",false))
	if respect_display and is_instance_valid(profile):profile.apply_display()
	else:
		Engine.max_fps=0
		if graphical:DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game.resume()
	game.set_physics_process(native_play)
	game.set_process_input(false)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	game.ui.hide()
	game.quality=quality
	game.city.apply_quality(quality)
	game._apply_hero_quality()
	if game.city.has_method("apply_cinematic_detail") and is_instance_valid(profile):game.city.apply_cinematic_detail(profile.profile=="cinematic")
	for property in game.get_property_list():
		if str(property.name)=="graphics_controls":
			game.get("graphics_controls").replace_snapshot(snapshot.get("graphics_controls",{}))
			game.get("graphics_controls").apply(game);break
	game.city.light_director.advance_clock=false
	# Scene-instance IDs change with resource sharing; use identical phase
	# seeds for A/B only, preserving flicker algorithm and normal play.
	var index:=0
	for entry in game.city.light_director._local_lights:
		entry.phase=float(index)*.037
		index+=1
	game.city.light_director._fire_time=0.0
	if graphical:RenderingServer.viewport_set_measure_render_time(game.get_viewport().get_viewport_rid(),true)
	var viewport_size:=game.get_viewport().get_visible_rect().size
	var meta:Dictionary={"godot":Engine.get_version_info().string,"mode":"graphical" if graphical else "headless CPU diagnostic","renderer":RenderingServer.get_current_rendering_method() if graphical else null,"viewport":str(viewport_size) if graphical else null,"quality":quality,"native_game_physics":native_play,"frames_per_view":samples,"warmup_frames":warmup,"startup_world_ms":Time.get_ticks_msec()-load_started,"startup_total_ms":Time.get_ticks_msec()-int(tree.root.get_meta("bench_boot_start",load_started)),"occlusion":game.get_viewport().use_occlusion_culling,"run_id":run_id,"repeat_count":repeat_count,"repeat_note":"Repeated views within one process are warm runs, simulation state carries over. For independent startups use separate --bench-run-id and --bench-output.","sim_cpu_note":"Native graphical uses engine physics-process monitor; manual/headless measures direct game physics call. Headless wall time is diagnostic runner time, not FPS.","pipeline_note":"Cumulative RenderingDevice counters, only included if engine/backend API exposes them; deltas across warmup and measured period. Null otherwise.","pipeline_monitors":pipeline_labels,"memory_note":"Engine allocator and renderer counters are not process RSS or physical GPU VRAM. OS memory info is system information. Engine allocator includes benchmark bookkeeping; raw rows are flushed per view to avoid accumulation across the run. Unsupported graphics timing and counters are null/empty CSV. Full frame samples are frames.csv and frames.json."}
	meta.merge(_hardware_metadata(),true)
	meta["memory_policy"]=_optional(game,"effective_memory","legacy_standard")
	meta["requested_memory_policy"]=_optional(profile,"memory_policy","legacy_standard")
	meta["room_streaming_requested"]=bool(_optional(profile,"room_streaming",false))
	meta["room_streaming_active"]=bool(_optional(game.city,"economy_room_visuals",false))
	meta["graphics_profile"]=_optional(profile,"profile","legacy")
	meta["cinematic"]=bool(_optional(profile,"profile","legacy")=="cinematic")
	meta["effective_msaa_3d"]=int(game.get_viewport().msaa_3d) if graphical else null
	meta["startup_quality"]=startup_level
	meta["fps_limit_requested"]=_optional(profile,"fps_limit")
	meta["vsync_requested"]=_optional(profile,"vsync")
	meta["historical_adapter"]=not game.has_method("_qa_place_hero")
	meta["civic_layout_available"]=_has_civic_layout()
	meta["allocator_monitor_supported"]=_allocator()!=null
	meta["fps_limit_effective"]=Engine.max_fps if graphical else null
	meta["vsync_effective"]=int(DisplayServer.window_get_vsync_mode()) if graphical else null
	meta["display_policy"]="selected" if respect_display else "uncapped benchmark"
	meta["requested_settings_snapshot"]=snapshot if not snapshot.is_empty() else null
	meta["window_size_actual"]=str(DisplayServer.window_get_size()) if graphical else null
	meta["fullscreen_actual"]=(tree.root.mode==Window.MODE_FULLSCREEN or tree.root.mode==Window.MODE_EXCLUSIVE_FULLSCREEN) if graphical else null
	var custom:Dictionary={}
	for property in game.get_property_list():
		if str(property.name)=="graphics_controls":
			custom=game.get("graphics_controls").snapshot();break
	meta["graphics_controls"]=custom
	print("BENCH_META ",JSON.stringify(meta))
	var shots:=_shots()
	# Historic release lacks these later-created locations by design. Only
	# the explicit common-scope protocol is legal there; never silently
	# relabel a missing landmark as an exterior or skip a failed oracle.
	if not _has_civic_layout() and (scene_filter.is_empty() or not Array(scene_filter).all(func(name_):return name_ in LEGACY_COMMON)):
		printerr("BENCH_ERROR historical baseline requires explicit common scenes: ",LEGACY_COMMON);tree.quit(2);return
	var selected:Array[Dictionary]=[]
	for shot in shots:
		if scene_filter.is_empty() or shot.name in scene_filter:selected.append(shot)
	if selected.is_empty() or (not scene_filter.is_empty() and selected.size()!=scene_filter.size()):
		printerr("BENCH_ERROR unknown or duplicate --bench-scenes; available: ",shots.map(func(s):return s.name));tree.quit(2);return
	meta["scenario_names"]=selected.map(func(s):return s.name)
	if not _open_raw():
		printerr("BENCH_ERROR unable to create raw sample files");tree.quit(2);return
	for iteration in range(1,repeat_count+1):
		repeat_index=iteration
		for shot in selected:await _collect(shot)
	game.set_physics_process(false)
	var route:Dictionary={"skipped":"Quick software graphical diagnostic; run headless route separately or full hardware benchmark."}
	if not graphical or not quick:route=await _route()
	game.ui.show()
	var inventory:=await _inventory()
	var report:Dictionary={"metadata":meta,"scenarios":results,"route":route,"inventory":inventory,"untested":"Standalone benchmark covers city, gate, civic buildings, market, indoor views and weather; not exhaustive combat, CPU/GPU hardware certification or full forest-region benchmarking."}
	var soak_seconds:=0.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bench-soak-seconds="):soak_seconds=clampf(float(arg.trim_prefix("--bench-soak-seconds=")),0.,3600.)
	if soak_seconds>0.0:
		report["soak"]=await _soak(soak_seconds)
		print("BENCH_SOAK ",JSON.stringify(report.soak))
	var ok:=_close_raw() and _write("summary.json",JSON.stringify(report,"\t"))
	if report.has("soak"):ok=ok and bool(report.soak.ok)
	print("BENCH_ROUTE ",JSON.stringify(route))
	print("BENCH_INVENTORY ",JSON.stringify(inventory))
	var valid:=startup_level==quality and results.all(func(r):return r.valid_view and r.zone_matches and r.placement_matches) and bool(route.get("route_matches",true)) and int(route.get("invalid_camera_frames",0))==0 and int(route.get("manual_outside_physics_frames",0))==0
	print("BENCH_COMPLETE ",ok and valid," ",ProjectSettings.globalize_path(out))
	# Drain scene audio only after all timings and reports (legacy source may not expose hook).
	if game.has_method("prepare_audio_shutdown"):
		var shutdown_report:Dictionary=await game.prepare_audio_shutdown(true)
		print("AUDIO_SHUTDOWN ",JSON.stringify(shutdown_report))
	tree.call_deferred("quit",0 if ok and valid else 1)


