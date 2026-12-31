extends SceneTree
const Terrain=preload("res://assets/environment/terrain/terrain.gd")
func _initialize()->void:call_deferred("run")
func run()->void:
	var terrain:=Terrain.new()
	root.add_child(terrain)
	terrain.build(2)
	var result:=terrain.save_bake("res://assets/environment/terrain/terrain_baked.scn")
	print("LANDMARK_TERRAIN_BAKE ",result," chunks=",terrain.mesh_chunks," tris=",terrain.mesh_triangles)
	terrain.queue_free()
	await process_frame
	quit(0 if result==OK else 3)
