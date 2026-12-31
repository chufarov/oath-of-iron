extends RefCounted
const History:=preload("res://optimization/frame_history.gd")
var frames:=History.new()
var _hardware:Dictionary={}
var _measuring:=false
var _measurement_rid:=RID()

## Unknown measurements are null, not zero. MEMORY_STATIC is engine allocator,
## never presented as process RAM. RenderingServer memory is engine allocation,
## not physical VRAM capacity or global GPU memory consumption.
static func positive(value:Variant)->Variant:
	if typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value)) and float(value)>0.0:return value
	return null

static func nonnegative(value:Variant)->Variant:
	if typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value)) and float(value)>=0.0:return value
	return null

static func known_text(value:String)->Variant:
	var s:=value.strip_edges()
	return null if s.is_empty() else s

static func rss_from_status(text:String)->Variant:
	# Linux /proc/self/status documents VmRSS in KiB. No elevated access, subprocess,
	# external tools or unrelated processes. Reject malformed/negative values.
	for line in text.split("\n",false):
		if not line.begins_with("VmRSS:"):continue
		var columns:=line.trim_prefix("VmRSS:").strip_edges().replace("\t"," ").split(" ",false)
		if columns.size()!=2 or columns[1]!="kB" or not columns[0].is_valid_int():return null
		var kb:=int(columns[0])
		return kb*1024 if kb>0 and kb<1000000000000 else null
	return null

static func process_rss()->Variant:
	if OS.get_name()!="Linux":return null
	var f:=FileAccess.open("/proc/self/status",FileAccess.READ)
	if f==null:return null
	# procfs entries report size zero; read line by line until EOF, not get_length.
	for i in range(160):
		if f.eof_reached():break
		var line:=f.get_line()
		if line.begins_with("VmRSS:"):
			f.close()
			return rss_from_status(line)
	f.close()
	return null

func record_frame()->void:
	frames.record_tick(Time.get_ticks_usec())

func refresh_hardware()->Dictionary:
	var graphical:=DisplayServer.get_name()!="headless"
	_hardware={
		"os":OS.get_name(),"processor":known_text(OS.get_processor_name()),
		"logical_processors":positive(OS.get_processor_count()),
		"gpu_adapter":null,"gpu_vendor":null,"gpu_api":null,
		"render_method":known_text(RenderingServer.get_current_rendering_method()),
		"render_driver":known_text(RenderingServer.get_current_rendering_driver_name()),
		"display_backend":DisplayServer.get_name(),"graphical":graphical,
		"dedicated_vram_bytes":null,
	}
	if graphical:
		_hardware.gpu_adapter=known_text(RenderingServer.get_video_adapter_name())
		_hardware.gpu_vendor=known_text(RenderingServer.get_video_adapter_vendor())
		_hardware.gpu_api=known_text(RenderingServer.get_video_adapter_api_version())
	return _hardware.duplicate()

func set_render_measurement(viewport:Viewport,enabled:bool)->void:
	if _measuring:
		if _measurement_rid.is_valid():
			RenderingServer.viewport_set_measure_render_time(_measurement_rid,false)
		_measuring=false
		_measurement_rid=RID()
	if not enabled or viewport==null or DisplayServer.get_name()=="headless":return
	# GL Compatibility may not provide render timestamps on all drivers. Query
	# only documented positive values and keep the measurement off when hidden.
	_measurement_rid=viewport.get_viewport_rid()
	if not _measurement_rid.is_valid():return
	RenderingServer.viewport_set_measure_render_time(_measurement_rid,true)
	_measuring=true

func is_measuring()->bool:
	return _measuring

func snapshot(viewport:Viewport=null)->Dictionary:
	if _hardware.is_empty():refresh_hardware()
	var result:Dictionary=frames.summary()
	result.merge(_hardware,true)
	var mem:=OS.get_memory_info()
	result.ram_total_bytes=positive(mem.get("physical",-1))
	result.ram_free_bytes=nonnegative(mem.get("free",-1))
	# "available" includes swap. Do not label it free physical RAM.
	result.memory_available_including_swap_bytes=nonnegative(mem.get("available",-1))
	result.process_rss_bytes=process_rss()
	result.process_private_bytes=null
	result.engine_allocator_bytes=positive(Performance.get_monitor(Performance.MEMORY_STATIC))
	result.engine_allocator_peak_bytes=positive(Performance.get_monitor(Performance.MEMORY_STATIC_MAX))
	result.process_ms=positive(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
	result.physics_ms=positive(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
	result.cpu_render_ms=null
	result.gpu_render_ms=null
	result.engine_video_bytes=null
	result.engine_texture_bytes=null
	result.engine_buffer_bytes=null
	result.draw_calls=null
	result.primitives=null
	result.render_objects=null
	result.screen_size=null
	result.window_size=null
	result.screen_hz=null
	if bool(result.graphical):
		var screen:=DisplayServer.window_get_current_screen()
		if screen>=0 and screen<DisplayServer.get_screen_count():
			var pixels:=DisplayServer.screen_get_size(screen)
			if pixels.x>0 and pixels.y>0:result.screen_size=pixels
			result.screen_hz=positive(DisplayServer.screen_get_refresh_rate(screen))
		var window_px:=DisplayServer.window_get_size()
		if window_px.x>0 and window_px.y>0:result.window_size=window_px
		result.engine_video_bytes=positive(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		result.engine_texture_bytes=positive(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
		result.engine_buffer_bytes=positive(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))
		# Performance monitor may return zero for unsupported/back-end unavailable;
		# positive-only prevents false zero draw calls in unsupported configurations.
		result.draw_calls=positive(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		result.primitives=positive(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		result.render_objects=positive(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		if _measuring and viewport!=null and viewport.get_viewport_rid()==_measurement_rid:
			result.cpu_render_ms=positive(RenderingServer.viewport_get_measured_render_time_cpu(_measurement_rid))
			result.gpu_render_ms=positive(RenderingServer.viewport_get_measured_render_time_gpu(_measurement_rid))
	return result
