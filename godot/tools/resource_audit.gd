extends SceneTree
func _initialize():run.call_deferred()
func run()->void:
	var game:=load("res://main.tscn").instantiate() as Node3D
	root.add_child(game)
	while game.loading:await process_frame
	var meshes:Dictionary={}
	var shapes:Dictionary={}
	var refs:=0
	var shape_refs:=0
	for n in game.city.find_children("*","MeshInstance3D",true,false):
		if n.mesh is BoxMesh:
			refs+=1
			meshes[n.mesh.get_instance_id()]=true
	for n in game.city.find_children("*","CollisionShape3D",true,false):
		if n.shape is BoxShape3D:
			shape_refs+=1
			shapes[n.shape.get_instance_id()]=true
	print("RESOURCE_AUDIT ",JSON.stringify({"box_mesh_instances":refs,"unique_box_meshes":meshes.size(),"box_shape_instances":shape_refs,"unique_box_shapes":shapes.size(),"texture_memory_bytes":Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),"allocator":Performance.get_monitor(Performance.MEMORY_STATIC)}))
	game.queue_free()
	await process_frame
	await process_frame
	quit()
