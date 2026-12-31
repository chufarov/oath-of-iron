extends RefCounted
## Compare independent game processes sequentially. No other world is loaded
## by this coordinator and it never saves settings or gameplay.
const Settings=preload("res://optimization/performance_settings.gd")
const DisplayConfig=preload("res://display_config.gd")

func _write(path:String,value:String)->bool:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if f==null:return false
	f.store_string(value);return f.get_error()==OK

func _read_report(path:String)->Dictionary:
	if not FileAccess.file_exists(path):return {}
	var d:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}

func _software(meta:Dictionary)->bool:
	var gpu:=str(meta.get("gpu","")).to_lower()
	return bool(meta.get("software_renderer_detected",false)) or "llvmpipe" in gpu or "swiftshader" in gpu or "lavapipe" in gpu or "software" in gpu or "warp" in gpu or "basic render" in gpu

func compare_reports(normal:Dictionary,economy:Dictionary)->Dictionary:
	var reasons:Array[String]=[]
	if not normal.get("metadata") is Dictionary or not economy.get("metadata") is Dictionary:
		return {"comparable":false,"hardware_comparison":false,"reasons":["Missing or invalid reports"],"scenes":[]}
	var a:Dictionary=normal.metadata;var b:Dictionary=economy.metadata
	for key in ["godot","mode","renderer","gpu","cpu_name","viewport","quality","startup_quality","graphics_profile","graphics_controls","room_streaming_requested","cinematic","effective_msaa_3d","native_game_physics","occlusion","frames_per_view","warmup_frames","scenario_names","display_policy","fps_limit_effective","vsync_effective","fullscreen_actual"]:
		if a.get(key)!=b.get(key):reasons.append("Mismatch: "+key)
	if a.get("memory_policy")!="normal" or b.get("memory_policy")!="economy":reasons.append("Memory mode mismatch")
	if a.get("display_policy")!="uncapped benchmark" or b.get("display_policy")!="uncapped benchmark":reasons.append("Expected controlled uncapped pair")
	var sa:Variant=normal.get("scenarios");var sb:Variant=economy.get("scenarios")
	if not sa is Array or not sb is Array or sa.size()==0 or sa.size()!=sb.size():
		return {"comparable":false,"hardware_comparison":false,"reasons":reasons+["Scenario count mismatch"],"scenes":[]}
	var out:Array[Dictionary]=[]
	var max_a:=0.;var max_b:=0.
	for i in range(sa.size()):
		if not sa[i] is Dictionary or not sb[i] is Dictionary:
			reasons.append("Invalid scenario");continue
		var x:Dictionary=sa[i];var y:Dictionary=sb[i]
		var name_:String=str(x.get("name",""))
		if name_.is_empty() or name_!=str(y.get("name","")) or x.get("repeat")!=y.get("repeat") or x.get("samples")!=y.get("samples") or int(x.get("samples",0))!=int(a.get("frames_per_view",0)) or not bool(x.get("valid_view",false)) or not bool(y.get("valid_view",false)) or not bool(x.get("zone_matches",false)) or not bool(y.get("zone_matches",false)) or not bool(x.get("placement_matches",false)) or not bool(y.get("placement_matches",false)):
			reasons.append("Invalid or unmatched scenario: "+name_);continue
		for key in ["perspective","actual_hour","actual_weather","actual_zone","expected_zone","eye_requested","target_requested"]:
			if x.get(key)!=y.get(key):reasons.append(name_+" mismatch "+key)
		var av:Variant=x.get("wall_p95_ms");var bv:Variant=y.get("wall_p95_ms")
		if (not av is int and not av is float) or (not bv is int and not bv is float):
			reasons.append("Missing times: "+name_);continue
		var pa:=float(av);var pb:=float(bv)
		if pa<=0. or pb<=0. or not is_finite(pa) or not is_finite(pb):
			reasons.append("Invalid times: "+name_);continue
		max_a=maxf(max_a,pa);max_b=maxf(max_b,pb)
		var alloc_a:Variant=x.get("engine_static_memory_B");var alloc_b:Variant=y.get("engine_static_memory_B")
		var alloc_delta:Variant=null
		if (alloc_a is int or alloc_a is float) and (alloc_b is int or alloc_b is float) and float(alloc_a)>0. and float(alloc_b)>0.:alloc_delta=float(alloc_b)-float(alloc_a)
		else:alloc_a=null;alloc_b=null
		var fps_a:Variant=x.get("mean_fps");var fps_b:Variant=y.get("mean_fps")
		out.append({"name":name_,"repeat":x.get("repeat"),"normal_wall_p95_ms":pa,"economy_wall_p95_ms":pb,"economy_wall_p95_percent_change":(pb-pa)/pa*100.,"normal_engine_allocator_B":alloc_a,"economy_engine_allocator_B":alloc_b,"economy_engine_allocator_delta_B":alloc_delta,"normal_mean_fps":fps_a,"economy_mean_fps":fps_b})
	var comparable:bool=reasons.is_empty() and out.size()==sa.size()
	var hardware:bool=comparable and a.get("mode")=="graphical" and bool(a.get("native_game_physics",false)) and int(a.get("frames_per_view",0))>=100 and not _software(a) and not _software(b)
	# Headless and software comparisons are diagnostics, not recommendations.
	return {"comparable":comparable,"hardware_comparison":hardware,"reasons":reasons,"scenes":out,"normal_worst_wall_p95_ms":max_a if comparable else null,"economy_worst_wall_p95_ms":max_b if comparable else null,"note":"Allocator is not process RSS. Headless/quick/software wall time is diagnostic, not hardware FPS. No automatic settings change; sequential order can affect caches and thermals."}

func run(owner:Control,args:PackedStringArray)->void:
	var tree:=owner.get_tree()
	var graphical:=DisplayServer.get_name()!="headless"
	var snapshot:=Settings.snapshot_from_args(args)
	if Settings.snapshot_requested(args) and snapshot.is_empty():
		printerr("BENCH_PAIR_ERROR invalid snapshot");tree.quit(2);return
	if snapshot.is_empty():snapshot=Settings.selected_benchmark_snapshot(DisplayConfig.load_quality(),DisplayConfig.active_renderer(),DisplayConfig.load_window_size(),DisplayConfig.load_fullscreen())
	# Comparison holds rendering constant and removes FPS/VSync caps.
	snapshot["respect_display"]=false
	var token:=Time.get_datetime_string_from_system(false,true).replace(":","-").replace(" ","_")+"-"+str(OS.get_process_id())
	var root_path:="user://benchmarks/pair-"+token
	for arg in args:
		if arg.begins_with("--bench-pair-output="):root_path=arg.trim_prefix("--bench-pair-output=")
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_path)) not in [OK,ERR_ALREADY_EXISTS]:
		printerr("BENCH_PAIR_ERROR output unavailable");tree.quit(2);return
	var common:=PackedStringArray()
	for arg in args:
		if arg=="--bench-quick" or arg=="--bench-occlusion" or arg.begins_with("--bench-samples=") or arg.begins_with("--bench-scenes="):common.append(arg)
	if graphical:tree.root.hide()
	var reports:Dictionary={}
	var exits:Dictionary={}
	for mode in ["normal","economy"]:
		var child_snapshot:=snapshot.duplicate(true)
		child_snapshot.memory_policy=mode
		var child_output:String=root_path+"/"+mode
		var extra:=common.duplicate()
		extra.append_array(["--bench-output="+ProjectSettings.globalize_path(child_output),"--bench-run-id="+token+"-"+mode])
		var child_args:=Settings.benchmark_process_args(child_snapshot,false,extra)
		var pid:=OS.create_process(OS.get_executable_path(),child_args) if not child_args.is_empty() else -1
		if pid<0:
			exits[mode]=-1;break
		print("BENCH_PAIR_START ",mode," pid=",pid)
		var deadline:=Time.get_ticks_msec()+7200000
		while OS.is_process_running(pid):
			if Time.get_ticks_msec()>=deadline:
				OS.kill(pid);break
			await tree.create_timer(.5).timeout
		var code:=OS.get_process_exit_code(pid)
		exits[mode]=code
		print("BENCH_PAIR_EXIT ",mode," code=",code)
		if code!=0:break
		reports[mode]=_read_report(child_output+"/summary.json")
		if reports[mode].is_empty():break
	var result:=compare_reports(reports.get("normal",{}),reports.get("economy",{}))
	result["exit_codes"]=exits;result["snapshot"]=snapshot;result["normal_report"]="normal/summary.json";result["economy_report"]="economy/summary.json"
	var ok:bool=bool(result.comparable) and exits.get("normal",-1)==0 and exits.get("economy",-1)==0
	var text:="Oath of Iron — Normal / Economy\n"
	text+="Comparable: "+str(ok)+"\nHardware comparison: "+str(result.hardware_comparison)+"\n"
	text+="Normal exit: "+str(exits.get("normal","not run"))+"\nEconomy exit: "+str(exits.get("economy","not run"))+"\n"
	for reason in result.reasons:text+=str(reason)+"\n"
	for scene in result.scenes:
		var delta:Variant=scene.economy_engine_allocator_delta_B
		var memory_text:="%+d B"%int(delta) if delta!=null else "unsupported"
		text+="%s: p95 %.2f / %.2f ms; allocator %s (Economy minus Normal)\n"%[scene.name,scene.normal_wall_p95_ms,scene.economy_wall_p95_ms,memory_text]
	text+=str(result.get("note",""))+"\n"
	var written:=_write(root_path+"/comparison.json",JSON.stringify(result,"\t")) and _write(root_path+"/comparison.txt",text)
	print("BENCH_PAIR_COMPLETE ",ok and written," ",ProjectSettings.globalize_path(root_path))
	if graphical:
		tree.root.show()
		OS.shell_open(ProjectSettings.globalize_path(root_path))
	tree.call_deferred("quit",0 if ok and written else 1)

