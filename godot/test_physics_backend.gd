extends SceneTree
func _initialize():
	print("PHYSICS_BACKEND version=",Engine.get_version_info().string," settings=",ProjectSettings.get_setting("physics/3d/physics_engine")," server=",PhysicsServer3D.get_class()," rate=",Engine.physics_ticks_per_second," gravity=",ProjectSettings.get_setting("physics/3d/default_gravity")," solver=",ProjectSettings.get_setting("physics/3d/solver/solver_iterations"))
	quit()
