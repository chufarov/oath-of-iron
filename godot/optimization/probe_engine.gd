extends SceneTree
func _initialize()->void:
	print("ENGINE_PROBE ",JSON.stringify({"godot":Engine.get_version_info().string,"project_physics_engine":ProjectSettings.get_setting("physics/3d/physics_engine","unknown"),"physics_ticks_per_second":Engine.physics_ticks_per_second,"render_method":RenderingServer.get_current_rendering_method(),"render_driver":RenderingServer.get_current_rendering_driver_name(),"os_memory_info":OS.get_memory_info()}))
	quit()
