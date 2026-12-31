extends SceneTree
var checked:int=0
var bad:Array[String]=[]
func _initialize()->void:
	call_deferred("run")
func check(v:bool,msg:String)->void:
	checked+=1
	if not v:
		bad.append(msg)
		print("FAIL ",msg)
func run()->void:
	for entry in [["Gate",17336,9],["Gate_LOD1",1658,9],["GateLeaf",1488,3],["GateLeaf_LOD1",600,3]]:
		var label:String=entry[0]
		var p:PackedScene=load("res://assets/fortifications/"+label+".glb")
		check(p!=null,label+" imported")
		if p==null:continue
		var art:Node3D=p.instantiate()
		root.add_child(art)
		var merged:AABB
		var first:=true
		var count:=0
		var surfaces:=0
		var textured:=0
		for child in art.find_children("*","MeshInstance3D",true,false):
			var node:MeshInstance3D=child
			var mesh:Mesh=node.mesh
			if first:
				merged=node.global_transform*mesh.get_aabb()
				first=false
			else:
				merged=merged.merge(node.global_transform*mesh.get_aabb())
			for i in mesh.get_surface_count():
				surfaces+=1
				var arr:=mesh.surface_get_arrays(i)
				var idx:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
				count+=(idx.size() if not idx.is_empty() else arr[Mesh.ARRAY_VERTEX].size())/3
				check(arr[Mesh.ARRAY_TEX_UV]!=null and not (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).is_empty(),label+" UV")
				var m:Material=mesh.surface_get_material(i)
				check(m!=null,label+" surface material")
				if m is StandardMaterial3D and (m as StandardMaterial3D).albedo_texture!=null:
					var sm:=m as StandardMaterial3D
					textured+=1
					check(sm.normal_enabled and sm.normal_texture!=null,label+" actual normal")
					check(sm.roughness_texture!=null,label+" actual roughness map")
		check(count>=int(entry[1])*.99 and count<=int(entry[1])*1.01,label+" triangles")
		check(surfaces==int(entry[2]),label+" surface count")
		check(textured>=2,label+" actual shared textures")
		if label.begins_with("GateLeaf"):
			check(absf(merged.position.x-.006)<.012 and absf(merged.end.x-1.574)<.02,label+" local hinge & width")
			check(absf(merged.end.y-4.54)<.02,label+" door arch silhouette")
		else:
			check(absf(merged.position.x+2.7)<.02 and absf(merged.end.x-2.7)<.02,label+" width")
			check(absf(merged.end.y-8.28885)<.02,label+" height")
		print("IMPORTED ",label," triangles=",count," surfaces=",surfaces," textures=",textured," bounds=",merged)
		art.queue_free()
		await process_frame
	print("GATE_IMPORT ",checked-bad.size(),"/",checked," failed=",bad)
	quit(0 if bad.is_empty() else 1)
