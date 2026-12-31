extends CanvasLayer
## Add once to game scene. User toggles via F3 through handle_input().
## Hidden: no per-frame callbacks, UI construction before first use,
## rendering timestamps, hardware polling, or redraw. Each opening warms a new window.
const Iron:=preload("res://ui/core/iron_theme.gd")
const Telemetry:=preload("res://optimization/performance_telemetry.gd")
const Graph:=preload("res://optimization/performance_graph.gd")
const REFRESH_US:=333333
@export var auto_input_enabled:=false
var telemetry:=Telemetry.new()
var _panel:PanelContainer
var _hardware_label:Label
var _summary_label:Label
var _resource_label:Label
var _graph:Control
var _next_refresh_us:=0
var refresh_count:=0
var status_provider:Callable

func _ready()->void:
	layer=90
	process_mode=Node.PROCESS_MODE_ALWAYS
	set_process_input(auto_input_enabled)
	visible=false
	set_process(false)

func _build()->void:
	_panel=PanelContainer.new()
	_panel.theme=Iron.build()
	_panel.add_theme_stylebox_override("panel",Iron.flat(Color("#22231fee"),Iron.RULE,1,10.0))
	_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_panel.position=Vector2(12,12)
	_panel.custom_minimum_size=Vector2(510,0)
	var stack:=VBoxContainer.new()
	stack.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation",4)
	_panel.add_child(stack)
	var heading:=Iron.label(19,Iron.BRASS,true)
	heading.text="ПРОИЗВОДИТЕЛЬНОСТЬ  ·  F3 скрыть"
	heading.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stack.add_child(heading)
	_hardware_label=_label(stack,13,Iron.MUTED)
	_summary_label=_label(stack,15,Iron.TEXT)
	_graph=Graph.new()
	_graph.custom_minimum_size=Vector2(460,89)
	_graph.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_graph.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stack.add_child(_graph)
	_resource_label=_label(stack,13,Iron.TEXT)
	var note:=_label(stack,11,Iron.MUTED)
	note.text="Окно до 600 кадров с момента открытия F3. Н/д = недоступно; VRAM движка ≠ ёмкость GPU."

func _label(parent:Control,font_size:int,color:Color)->Label:
	var label:=Iron.label(font_size,color)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x=480
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func handle_input(event:InputEvent)->bool:
	if not (event is InputEventKey):return false
	if not event.pressed or event.echo or event.physical_keycode!=KEY_F3:return false
	# No game movement or UI focus changes; caller consumes handled event.
	set_overlay_open(not visible)
	return true

func _input(event:InputEvent)->void:
	if auto_input_enabled and handle_input(event):get_viewport().set_input_as_handled()

func set_overlay_open(enabled:bool)->void:
	if visible==enabled:return
	visible=enabled
	if enabled:
		# Hidden frames are intentionally not collected. Do not mix pre-open
		# idle/loading/focus gaps with the fresh, visible measurement interval.
		if not is_instance_valid(_panel):_build()
		telemetry.frames.clear()
		telemetry.refresh_hardware()
		telemetry.set_render_measurement(get_viewport(),true)
		_refresh()
		_next_refresh_us=Time.get_ticks_usec()+REFRESH_US
		set_process(true)
	else:
		set_process(false)
		telemetry.set_render_measurement(null,false)

func is_open()->bool:
	return visible

func _exit_tree()->void:
	set_process(false)
	telemetry.set_render_measurement(null,false)
	# Drop bound target/captured objects before game scene teardown.
	status_provider=Callable()

func _process(_delta:float)->void:
	if not visible:return
	telemetry.record_frame()
	var now:=Time.get_ticks_usec()
	if now>=_next_refresh_us:
		_next_refresh_us=now+REFRESH_US
		_refresh()

static func _text(v:Variant)->String:
	return str(v) if v!=null else "н/д"

static func _number(v:Variant,pattern:String="%.1f")->String:
	return pattern % float(v) if v!=null else "н/д"

static func _bytes(v:Variant)->String:
	if v==null:return "н/д"
	var n:=float(v)
	return "%.2f ГиБ" % (n/1073741824.0) if n>=1073741824.0 else "%.1f МиБ" % (n/1048576.0)

static func _pixels(v:Variant)->String:
	return "%d×%d" % [v.x,v.y] if v!=null else "н/д"

func _refresh()->void:
	if not visible or _panel==null:return
	refresh_count+=1
	var d:=telemetry.snapshot(get_viewport())
	_hardware_label.text=("CPU: %s (%s лог. потоков)\nGPU: %s\n%s / %s / API %s\nЭкран %s • %s Гц  |  окно %s%s" % [
		_text(d.processor),_text(d.logical_processors),_text(d.gpu_adapter),
		_text(d.render_method),_text(d.render_driver),_text(d.gpu_api),
		_pixels(d.screen_size),_number(d.screen_hz,"%.0f"),_pixels(d.window_size),
		"  [headless]" if not d.graphical else ""])
	if d.mean_ms==null:
		_summary_label.text="Сбор кадров: %d / %d (минимум 100)\nИнтервал: %s мс" % [d.samples,d.capacity,_number(d.latest_ms,"%.2f")]
	else:
		_summary_label.text=("FPS: %s    1%% low: %s    среднее: %s мс\nИнтервал: %s мс  |  P95: %s  P99: %s мс\n%d кадров за %s с (монотонное время)" % [
			_number(d.fps),_number(d.low_1_fps),_number(d.mean_ms,"%.2f"),
			_number(d.latest_ms,"%.2f"),_number(d.p95_ms,"%.2f"),_number(d.p99_ms,"%.2f"),
			d.samples,_number(d.span_s,"%.1f")])
	_graph.set_samples(telemetry.frames.recent(120))
	_resource_label.text=("Время обработки Godot: %s мс  |  физика: %s мс\nРендер viewport CPU: %s мс  |  GPU: %s мс\nDraw calls: %s  |  примитивы: %s  |  объекты: %s\nОЗУ системы: %s  |  свободно: %s\nRSS процесса: %s  |  private bytes: %s\nАллокатор Godot: %s  |  пик: %s\nVRAM движка: %s  |  текстуры: %s\nБуферы: %s  |  ёмкость выделенной VRAM: %s" % [
		_number(d.process_ms,"%.2f"),_number(d.physics_ms,"%.2f"),_number(d.cpu_render_ms,"%.2f"),_number(d.gpu_render_ms,"%.2f"),
		_text(d.draw_calls),_text(d.primitives),_text(d.render_objects),_bytes(d.ram_total_bytes),_bytes(d.ram_free_bytes),
		_bytes(d.process_rss_bytes),_bytes(d.process_private_bytes),_bytes(d.engine_allocator_bytes),_bytes(d.engine_allocator_peak_bytes),
		_bytes(d.engine_video_bytes),_bytes(d.engine_texture_bytes),_bytes(d.engine_buffer_bytes),_bytes(d.dedicated_vram_bytes)])
	if status_provider.is_valid():_resource_label.text+=str(status_provider.call())
