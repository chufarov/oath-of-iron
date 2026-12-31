extends SceneTree
# Diagnostic only. Runs genuine boot.tscn -> main world. Traverses existing
# resources, never calls load() for an uncached asset. The per-resource payload
# queries may allocate temporary copies; measure RSS BEFORE snapshot, separately.
var rows:Dictionary={}
var cached_paths:Dictionary={}
var seen_nodes:=0
var budget:Dictionary={}
var game
const EXTENSIONS=["glb","gltf","tscn","scn","tres","res","jpg","jpeg","png","webp","ogg","wav","mp3","ttf","otf","material"]
func _initialize()->void:
	call_deferred("_run")
func _memory()->Dictionary:
	var m={"engine_allocator_B":Performance.get_monitor(Performance.MEMORY_STATIC),"node_count":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"resource_count":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),"orphan_nodes":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),"process_rss_B":null,"process_peak_rss_B":null}
	if FileAccess.file_exists("/proc/self/status"):
		for line in FileAccess.get_file_as_string("/proc/self/status").split("\n"):
			if line.begins_with("VmRSS:"):m.process_rss_B=int(line.get_slice(":",1).strip_edges().split(" ",false)[0])*1024
			if line.begins_with("VmHWM:"):m.process_peak_rss_B=int(line.get_slice(":",1).strip_edges().split(" ",false)[0])*1024
	return m
func _node_label(n:Node)->String:
	return str(n.get_path()) if n.is_inside_tree() else str(n.name)
func _add(r:Resource,owner:String,visible:Variant=null)->bool:
	if not is_instance_valid(r):return false
	var id:=str(r.get_instance_id())
	if rows.has(id):
		var existing:Dictionary=rows[id]
		existing.references+=1
		if visible is bool and visible:existing.visible_references+=1
		if not owner in existing.owners and existing.owners.size()<12:existing.owners.append(owner)
		return false
	var row={"id":id,"type":r.get_class(),"path":r.resource_path,"name":r.resource_name,"references":1,"visible_references":1 if visible is bool and visible else 0,"owners":[owner],"payload_B":null,"payload_kind":"unknown"}
	rows[id]=row
	return true
func _packed_bytes(v:Variant)->int:
	if v is PackedByteArray:return v.size()
	if v is PackedInt32Array or v is PackedFloat32Array:return v.size()*4
	if v is PackedInt64Array or v is PackedFloat64Array:return v.size()*8
	if v is PackedVector2Array:return v.size()*8
	if v is PackedVector3Array:return v.size()*12
	if v is PackedVector4Array or v is PackedColorArray:return v.size()*16
	return 0
func _visit(r:Resource,owner:String,visible:Variant=null)->void:
	if not _add(r,owner,visible):return
	var id:=str(r.get_instance_id())
	var row:Dictionary=rows[id]
	if r is Texture2D:
		row.width=r.get_width();row.height=r.get_height()
		# No source image reload; engine-held image only. This returns a temporary
		# CPU image (or null); bytes are image-format payload, not measured VRAM.
		if not r is ViewportTexture:
			var img:Image=r.get_image()
			if img!=null and not img.is_empty():
				row.payload_B=img.get_data().size()
				row.payload_kind="texture_image_payload_including_mips_not_vram"
				row.format=img.get_format();row.mips=img.get_mipmap_count();row.compressed=img.is_compressed()
		return
	if r is Mesh:
		var mesh:Mesh=r
		var bytes:=0;var exact_packed:=0;var exact_count:=0;var vertex_count:=0;var index_count:=0
		for i in range(mesh.get_surface_count()):
			var mat:Material=mesh.surface_get_material(i)
			if mat!=null:_visit(mat,owner+":surface"+str(i),visible)
			if mesh is ArrayMesh:
				vertex_count+=mesh.surface_get_array_len(i);index_count+=mesh.surface_get_array_index_len(i)
				if RenderingServer.has_method("mesh_get_surface"):
					var surface:Variant=RenderingServer.call("mesh_get_surface",mesh.get_rid(),i)
					if surface is Dictionary and surface.has("vertex_data"):
						exact_count+=1
						for key in ["vertex_data","attribute_data","skin_data","index_data","blend_shape_data"]:
							if surface.has(key):exact_packed+=_packed_bytes(surface[key])
						var lods:Variant=surface.get("lods",[])
						if lods is Array:
							for lod in lods:
								if lod is Dictionary and lod.has("index_data"):exact_packed+=_packed_bytes(lod.index_data)
				# Expanded vertex arrays are diagnostic and omit native LOD buffers.
			for array in mesh.surface_get_arrays(i):
				bytes+=_packed_bytes(array)
		row.surfaces=mesh.get_surface_count();row.vertex_entries=vertex_count;row.index_entries=index_count
		row.expanded_array_payload_B=bytes
		row.packed_surface_payload_partial_B=exact_packed if exact_count>0 else null
		row.payload_B=bytes
		row.payload_kind="expanded_mesh_arrays_not_heap_or_vram"
		return
	if r is Animation:
		var anim:Animation=r
		var keys:=0;var tracks:Dictionary={}
		for i in range(anim.get_track_count()):
			var type:=str(anim.track_get_type(i))
			tracks[type]=int(tracks.get(type,0))+anim.track_get_key_count(i)
			keys+=anim.track_get_key_count(i)
		row.tracks=anim.get_track_count();row.keys=keys;row.key_types=tracks;row.length=anim.length
		return
	if r is AnimationLibrary:
		for clip in r.get_animation_list():_visit(r.get_animation(clip),owner+":anim:"+str(clip))
		return
	if r is PackedScene:
		var st:SceneState=r.get_state()
		row.packed_nodes=st.get_node_count()
		for i in range(st.get_node_count()):
			var label:=owner+":packed:"+str(st.get_node_path(i))
			for j in range(st.get_node_property_count(i)):
				var field_name:=str(st.get_node_property_name(i,j))
				if field_name=="script":continue
				_visit_variant(st.get_node_property_value(i,j),label+":"+field_name)
			var instance:=st.get_node_instance(i)
			if instance!=null and instance!=r:_visit(instance,label+":instance")
		return
	if r is AudioStreamWAV:
		row.payload_B=r.data.size()
		row.payload_kind="audio_wav_encoded_data_not_heap"
		return
	if r is AudioStreamOggVorbis:
		var seq=r.packet_sequence
		if seq!=null:
			# packet_data is loaded byte packets; only exposed values counted.
			var pack_data:Variant=seq.get("packet_data")
			if pack_data is Array:
				var count:=0
				for pack in pack_data:
					if pack is Array:
						for value in pack:count+=_packed_bytes(value)
					else:count+=_packed_bytes(pack)
				if count>0:
					row.payload_B=count;row.payload_kind="ogg_packet_payload_not_heap"
		return
	if r is Script: return # Avoid traversing GDScript static state/getters.
	if r is Material:
		# Explicit engine resource storage incl material texture slots. Ignore scalar values.
		if r is ShaderMaterial and r.shader!=null:
			for item in r.shader.get_shader_uniform_list():
				if item.has("name"):
					var v:Variant=r.get_shader_parameter(StringName(item.name))
					_visit_variant(v,owner+":shader_param:"+str(item.name))
	for p in r.get_property_list():
		if not (int(p.usage)&PROPERTY_USAGE_STORAGE):continue
		if str(p.name)=="script":continue
		if int(p.type) in [TYPE_OBJECT,TYPE_ARRAY,TYPE_DICTIONARY]:
			_visit_variant(r.get(p.name),owner+":"+str(p.name))
func _visit_variant(v:Variant,owner:String,depth:int=0)->void:
	if depth>3:return
	if v is Resource:_visit(v,owner)
	elif v is Array:
		for val in v:_visit_variant(val,owner,depth+1)
	elif v is Dictionary:
		for val in v.values():_visit_variant(val,owner,depth+1)
func _scan_nodes(n:Node)->void:
	seen_nodes+=1
	var owner:=_node_label(n)
	if n is MeshInstance3D and n.mesh!=null:
		_visit(n.mesh,owner,n.is_visible_in_tree())
		for i in range(n.mesh.get_surface_count()):
			var mat:Material=n.get_active_material(i)
			if mat!=null:_visit(mat,owner+":active_material",n.is_visible_in_tree())
	if n is MultiMeshInstance3D and n.multimesh!=null:
		_visit(n.multimesh,owner,n.is_visible_in_tree())
		if n.multimesh.mesh!=null:_visit(n.multimesh.mesh,owner+":instanced_mesh",n.is_visible_in_tree())
	if n is AnimationPlayer:
		for lib in n.get_animation_library_list():
			var l:AnimationLibrary=n.get_animation_library(lib)
			if l!=null:_visit(l,owner+":library:"+str(lib))
	# Also inspect exported/stored node resource fields (e.g. PackedScene,
	# collision shapes, environment and audio), not arbitrary getters.
	for p in n.get_property_list():
		if not (int(p.usage)&PROPERTY_USAGE_STORAGE):continue
		if str(p.name)=="script":continue
		if int(p.type) in [TYPE_OBJECT,TYPE_ARRAY,TYPE_DICTIONARY]:
			_visit_variant(n.get(p.name),owner+":"+str(p.name))
	for child in n.get_children():_scan_nodes(child)
func _scan_cache(prefix:String)->void:
	# Enumerate file paths only; get_cached_ref never loads cold files.
	var d=DirAccess.open(prefix)
	if d==null:return
	for file in d.get_files():
		if not file.get_extension().to_lower() in EXTENSIONS:continue
		var path:=prefix.path_join(file)
		if ResourceLoader.has_cached(path):
			var res:=ResourceLoader.get_cached_ref(path)
			if res!=null:
				cached_paths[path]={"id":str(res.get_instance_id()),"class":res.get_class(),"refcount_diagnostic":res.get_reference_count()}
				_visit(res,"cache:"+path)
	for child in d.get_directories():
		if not child.begins_with(".") and child not in ["build","docs"]:_scan_cache(prefix.path_join(child))
func _snapshot(name_:String,where:String)->void:
	var mem_before:=_memory()
	rows={};cached_paths={};seen_nodes=0
	_scan_cache("res://")
	_scan_nodes(root)
	var values:Array=rows.values()
	var category:Dictionary={}
	for r in values:
		var k:=str(r.type)
		if not category.has(k):category[k]={"unique_resources":0,"known_payload_B":0,"known_payload_count":0,"unknown_payload_count":0,"animation_keys":0}
		var c:Dictionary=category[k]
		c.unique_resources+=1
		if r.payload_B==null:c.unknown_payload_count+=1
		else:c.known_payload_B+=int(r.payload_B);c.known_payload_count+=1
		if r.has("keys"):c.animation_keys+=int(r.keys)
	var sized:=values.filter(func(r):return r.payload_B!=null)
	sized.sort_custom(func(a,b):return int(a.payload_B)>int(b.payload_B))
	var anims:=values.filter(func(r):return r.has("keys"))
	anims.sort_custom(func(a,b):return int(a.keys)>int(b.keys))
	var out={"name":name_,"quality":game.get("quality"),"memory_policy":game.get("effective_memory"),"memory_before_traversal":mem_before,
		"memory_after_traversal_DIAGNOSTIC_NOT_BASELINE":_memory(),"scene_nodes_visited":seen_nodes,"cached_paths":cached_paths,"categories":category,
		"top50_known_payload":sized.slice(0,50),"top50_animation_key_count":anims.slice(0,50),"all_unique_resources":values,
		"scope":"Only existing cached source paths and scene tree reachable Resource storage; typed image/expanded mesh/encoded audio payloads do not sum to RSS or actual VRAM. Unknown bytes remain null. Introspection may allocate temporary memory."}
	var f=FileAccess.open(where,FileAccess.WRITE)
	f.store_string(JSON.stringify(out,"  "))
	f.close()
	print("RESOURCE_INVENTORY ",name_," ",JSON.stringify(mem_before)," categories ",JSON.stringify(category))
func _legacy_state()->Dictionary:
	var out:Dictionary={}
	for rel in ["ruprecht.glb","gerd-skin.jpg","ruprecht-skin.jpg","eye-brown.jpg","wool-color.jpg","wool-normal.jpg","hose-color.jpg","boot-color.jpg"]:
		out[rel]=ResourceLoader.has_cached("res://assets/characters/"+rel)
	return out
func _facade_state()->Dictionary:
	var out:Dictionary={}
	for rel in ["plaster-color.jpg","plaster-normal.jpg","masonry-color.jpg","masonry-normal.jpg"]:
		out[rel]=ResourceLoader.has_cached("res://assets/facades/"+rel)
	return out
func _fallback_test(out_path:String)->bool:
	var pre:=_legacy_state()
	var facade_pre:=_facade_state()
	var holder:=Node3D.new();holder.name="AuditLegacyFallback"
	game.city.add_child(holder);holder.position=Vector3(0,0,50)
	var prior:bool=game.city.folk.qa_legacy_citizens
	game.city.folk.qa_legacy_citizens=true
	var actor:Node3D=game.city.folk.figure(holder,Vector3.ZERO,"a09080","776655","b08060",0.0,"collector","collector")
	game.city.folk.qa_legacy_citizens=prior
	var rig:Skeleton3D=actor.get_meta("rig",null)
	var post:=_legacy_state()
	var mat_ok:=false
	for mesh:MeshInstance3D in actor.find_children("*","MeshInstance3D",true,false):
		for i in range(mesh.mesh.get_surface_count()):
			var mat:Material=mesh.get_active_material(i)
			if mat is StandardMaterial3D and mat.albedo_texture!=null:mat_ok=true
	# Deliberately request a procedural fallback outside the playable city
	# AFTER the ordinary-world inventory, without changing production scene paths.
	var previous_windows:int=game.city.facade_windows
	var previous_houses:int=game.city.facade_houses
	game.city.building(80.,80.,4.8,4.9,4.5,"aa8f75")
	var facade_post:=_facade_state()
	var facade_ok:bool=game.city.facade_houses==previous_houses+1 and game.city.facade_windows>previous_windows
	for cache in facade_post.values():facade_ok=facade_ok and cache
	var colors_ok:bool=true
	for material in game.city.facade_materials.values():
		colors_ok=colors_ok and material.albedo_texture!=null and material.normal_texture!=null
	facade_ok=facade_ok and colors_ok
	var report={"facade_cached_before":facade_pre,"facade_cached_after":facade_post,"facade_fallback_passed":facade_ok,"legacy_cached_before":pre,"legacy_cached_after":post,"fallback_actor_valid":is_instance_valid(actor),"fallback_rig_bones":rig.get_bone_count() if is_instance_valid(rig) else 0,"fallback_material_has_texture":mat_ok}
	report["passed"]=is_instance_valid(actor) and is_instance_valid(rig) and rig.get_bone_count()==16 and mat_ok and post["ruprecht-skin.jpg"] and facade_ok
	var f=FileAccess.open(out_path,FileAccess.WRITE);f.store_string(JSON.stringify(report,"  "));f.close()
	print("LEGACY_FALLBACK_TEST ",JSON.stringify(report))
	holder.queue_free()
	return report.passed
func _run()->void:
	var output:="user://resource_inventory.json"
	var quality:=0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--audit-output="):output=arg.trim_prefix("--audit-output=")
		if arg.begins_with("--audit-quality="):quality=clampi(int(arg.trim_prefix("--audit-quality=")),0,3)
	# Run only under an isolated XDG data folder. This intentionally configures
	# the diagnostic user's preset BEFORE city startup.
	load("res://display_config.gd").save_quality(quality)
	var boot=load("res://boot.tscn").instantiate()
	root.add_child(boot);current_scene=boot
	boot.smoke_mode=true
	boot.begin_load()
	var startup_deadline:=Time.get_ticks_msec()+180000
	while Time.get_ticks_msec()<startup_deadline:
		game=current_scene
		if is_instance_valid(game) and game.name=="Waldenburg" and not game.loading:break
		OS.delay_msec(1) # yield worker even under fixed-fps diagnostic
		await create_timer(.05).timeout
	if not is_instance_valid(game) or game.name!="Waldenburg" or game.loading:
		printerr("RESOURCE_INVENTORY startup failed");quit(2);return
	for i in range(180):await physics_frame
	_snapshot("stable_spawn",output)
	if "--audit-fallback" in OS.get_cmdline_user_args() and not _fallback_test(output.get_base_dir().path_join(output.get_file().get_basename()+"-fallback.json")):quit(3);return
	quit(0)
