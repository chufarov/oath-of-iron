extends SceneTree
# Strict validation of actual import, not an image-based guess at geometry.
const COTTAGE = preload("res://assets/architecture/Cottage.tscn")
const MERCHANT = preload("res://assets/architecture/Merchant.tscn")
const INN = preload("res://assets/architecture/Inn.tscn")
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error("ARCH TEST: "+label)
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	for packed in [COTTAGE,MERCHANT,INN]:
		var art := packed.instantiate() as Node3D
		root.add_child(art)
		await process_frame
		check(art.meshes.size()>2 and art.meshes.size()<25,str(art.name)+" merged batches")
		var n: int = art.triangle_count()
		check(n>5000 and n<90000,str(art.name)+" high triangle count")
		var bound := AABB()
		for mi in art.meshes:
			bound = bound.merge(mi.global_transform*mi.get_aabb())
			check(mi.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"architectural shadow enabled")
			for s in range(mi.mesh.get_surface_count()):
				var material: Material = mi.mesh.surface_get_material(s)
				check(material!=null,"surface material exists")
				if material is StandardMaterial3D and material.albedo_texture!=null:
					check(material.normal_enabled and material.normal_texture!=null,"photographic normal on textured surface")
		check(absf(bound.position.y)<.2 and bound.end.y>6. and bound.end.y<14.,"meter scale and actual multistorey height")
		if is_instance_valid(art.low_visual):
			check(art.triangle_count(true)<n*.60,"explicit low triangle budget")
			art.apply_quality(0)
			check(art.low_active and not art.visual.visible and art.low_visual.visible,"Low preset single mesh set")
			art.apply_quality(2)
			art.update_distance(art.global_position+Vector3(0,0,50))
			check(art.low_active,"distance far")
			art.update_distance(art.global_position+Vector3(0,0,4))
			check(not art.low_active and art.visual.visible and not art.low_visual.visible,"near restores high")
		print("ARCH ASSET ",art.name," high ",n," low ",art.triangle_count(true)," bbox ",bound)
		art.queue_free()
		await process_frame
	print("ARCH STRICT: ",checks-failures,"/",checks)
	quit(1 if failures else 0)
