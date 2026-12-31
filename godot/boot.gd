extends Control
# Startup remains independent from the 3D world. The set on the right is
# a separate, optional miniature; smoke and renderer probe skip it entirely.
const GAME_PATH := "res://main.tscn"
const DisplayConfig := preload("res://display_config.gd")
const PerfSettings=preload("res://optimization/performance_settings.gd")
const IronTheme := preload("res://ui/core/iron_theme.gd")
const ProgressSave := preload("res://ui/core/progress_save.gd")
const UIPreferences := preload("res://ui/core/ui_preferences.gd")
const MENU_BACKDROP_PATH := "res://ui/menu/menu_backdrop.gd"
const RENDERERS := [DisplayConfig.COMPATIBILITY, DisplayConfig.FORWARD_PLUS]
var status_label: Label
var start_button: Button
var continue_button: Button
var load_button: Button
var saved_state: Dictionary = {}
var saved_recovered:=false
var reduced_motion := false
var quality_option: OptionButton
var renderer_option: OptionButton
var fullscreen_option: CheckButton
var progress: ProgressBar
var settings_button: Button
var settings_back: Button
var settings_box: VBoxContainer
var actions_box: VBoxContainer
var settings_open := false
var preview_panel: Control
var preview_scene: Control
var backdrop_ticket := 0
var backdrop_available := false
var credits_button:Button
var extra_box:VBoxContainer
var capture_menu := false
var capture_deadline := 0
var capture_queued := false
var loading := false
var _game_load_pending:=false
var smoke_mode := false
var began_at := 0
var renderer_pid := -1
var renderer_probe := ""
var renderer_expected := ""
var renderer_deadline := 0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# Lightweight snapshot exporter used by the Windows process sampler.
	# It reads existing profiles without creating a city or writing settings.
	for arg in args:
		if arg.begins_with("--bench-export-snapshot="):
			var method:=DisplayConfig.load_benchmark_renderer()
			for opt in args:
				if opt.begins_with("--bench-export-renderer=") and opt.trim_prefix("--bench-export-renderer=")!="auto":method=opt.trim_prefix("--bench-export-renderer=")
			var snap:=PerfSettings.selected_benchmark_snapshot(DisplayConfig.load_quality(),method,DisplayConfig.load_window_size(),DisplayConfig.load_fullscreen())
			var checked:=PerfSettings.validate_snapshot(snap)
			var file:=FileAccess.open(arg.trim_prefix("--bench-export-snapshot="),FileAccess.WRITE)
			if file==null or checked.is_empty():get_tree().quit(2);return
			file.store_string(JSON.stringify(checked,"\t"));file.close()
			get_tree().quit(0);return
	if "--benchmark-compare" in args:
		# Coordinator does not construct/load the city; children execute normal boot.
		var pair=load("res://optimization/benchmark_pair.gd").new()
		await pair.run(self,args)
		return
	if "--benchmark" in args:get_tree().root.set_meta("bench_boot_start",Time.get_ticks_msec())
	smoke_mode = "--smoke-perf-ui" in args or "--capture-performance-ui" in args or "--smoke-landmarks" in args or "--capture-landmarks" in args or "--capture-landmarks-before" in args or "--smoke-residences" in args or "--smoke-fortifications" in args or "--capture-fortifications" in args or "--capture-fortifications-before" in args or "--smoke-duel" in args or "--record-duel" in args or "--smoke-contract-fight" in args or "--smoke-contract-escort" in args or "--smoke-contract" in args or "--record-contract" in args or "--smoke" in args or "--smoke-deal" in args or "--capture-preview" in args or "--smoke-menu" in args or "--capture-lighting" in args or "--smoke-ui" in args or "--smoke-dialogue" in args or "--smoke-controls" in args or "--smoke-npc" in args or "--smoke-interaction" in args or "--smoke-physics" in args or "--benchmark" in args
	capture_menu = "--capture-menu" in args
	if not smoke_mode and not capture_menu:
		DisplayConfig.set_fullscreen(DisplayConfig.load_fullscreen(), false)
	theme = IronTheme.build()
	var prefs := UIPreferences.new()
	prefs.load_values()
	reduced_motion = prefs.reduced_motion
	if not smoke_mode:
		var checkpoint:=ProgressSave.checkpoint()
		saved_state=checkpoint.data
		saved_recovered=checkpoint.recovered
	_build_menu()
	_update_renderer_hint()
	_focus_main_action()
	print("[startup] menu ready: ", Time.get_ticks_msec(), " ms")
	if "--smoke-menu" in args:
		print("MENU_SMOKE: menu independent of world")
		get_tree().quit(0)
	elif smoke_mode:
		begin_load()
	else:
		var probing := false
		for arg in args:
			if arg.begins_with("--renderer-probe="):
				probing = true
		_check_renderer_probe(args)
		if not probing:
			_schedule_backdrop()
		if capture_menu:
			capture_deadline = Time.get_ticks_msec()+25000

func _fill(color:Color, parent:Control) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return rect

func _rule(parent:Container, width:=64.0) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",0)
	parent.add_child(row)
	var rule := ColorRect.new()
	rule.color = IronTheme.BRASS
	rule.custom_minimum_size = Vector2(width,2)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule)

func _menu_action(words:String, call:Callable, emphasis:=false) -> Button:
	var b := Button.new()
	b.text = words
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 42.0
	b.add_theme_font_override("font",IronTheme.SERIF)
	b.add_theme_font_size_override("font_size",24 if emphasis else 21)
	b.add_theme_stylebox_override("normal",IronTheme.flat(Color.TRANSPARENT,Color.TRANSPARENT,0,9))
	b.add_theme_color_override("font_color",IronTheme.BRASS if emphasis else IronTheme.TEXT)
	b.pressed.connect(call)
	return b

func _field(parent:VBoxContainer, words:String, node:Control) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",4)
	parent.add_child(col)
	var tag := IronTheme.label(14,IronTheme.MUTED)
	tag.text = words
	col.add_child(tag)
	node.custom_minimum_size.y = 35
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.add_theme_font_size_override("font_size",16)
	col.add_child(node)

func _build_menu() -> void:
	_fill(IronTheme.BG,self)
	var split := HBoxContainer.new()
	split.name = "MenuSplit"
	split.add_theme_constant_override("separation",0)
	add_child(split)
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var left := PanelContainer.new()
	left.name = "LeftNavigation"
	left.custom_minimum_size.x = 410
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = .79
	left.add_theme_stylebox_override("panel",IronTheme.flat(IronTheme.BG,Color.TRANSPARENT,0,0))
	split.add_child(left)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",42)
	margin.add_theme_constant_override("margin_right",36)
	margin.add_theme_constant_override("margin_top",35)
	margin.add_theme_constant_override("margin_bottom",24)
	left.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.name = "MenuScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	margin.add_child(scroll)
	var col := VBoxContainer.new()
	col.name = "MenuText"
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation",9)
	scroll.add_child(col)
	var kicker := IronTheme.label(14,IronTheme.BRASS)
	kicker.text = "ИСТОРИЧЕСКАЯ РОЛЕВАЯ ИГРА"
	kicker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(kicker)
	_rule(col,56.)
	var name_label := IronTheme.label(56,IronTheme.TEXT,true)
	name_label.name = "GameTitle"
	name_label.text = "КЛЯТВА\nЖЕЛЕЗА"
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_constant_override("line_spacing",-8)
	col.add_child(name_label)
	var sub := IronTheme.label(15,IronTheme.MUTED)
	sub.text = "ВАЛЬДЕНБУРГ · КОНЕЦ XV ВЕКА"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 16
	col.add_child(gap)
	actions_box = VBoxContainer.new()
	actions_box.name = "MainActions"
	actions_box.add_theme_constant_override("separation",5)
	col.add_child(actions_box)
	if not saved_state.is_empty():
		continue_button = _menu_action("Продолжить",_resume_journey,true)
		continue_button.name = "ContinueJourney"
		actions_box.add_child(continue_button)
		var saved_date := str(saved_state.get("date","")).left(64)
		var saved_objective := str(saved_state.get("objective","")).left(100)
		if saved_recovered or not saved_date.is_empty() or not saved_objective.is_empty():
			var slot_info := IronTheme.label(13,IronTheme.MUTED)
			slot_info.text = ("Резервная запись · " if saved_recovered else "") + saved_date + (" · " if not saved_date.is_empty() and not saved_objective.is_empty() else "") + saved_objective
			slot_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			actions_box.add_child(slot_info)
		load_button = _menu_action("Загрузить игру",_show_saved_slot)
		load_button.name = "LoadJourney"
		actions_box.add_child(load_button)
	start_button = _menu_action("Новая игра",_new_journey,saved_state.is_empty())
	start_button.name = "StartJourney"
	actions_box.add_child(start_button)
	settings_button = _menu_action("Настройки",func(): _show_settings(true))
	settings_button.name = "OpenSettings"
	actions_box.add_child(settings_button)
	credits_button=_menu_action("Создатели",_show_credits)
	actions_box.add_child(credits_button)
	var quit := _menu_action("Выйти из игры",_exit_menu)
	quit.name = "QuitGame"
	actions_box.add_child(quit)
	settings_box = VBoxContainer.new()
	settings_box.name = "GraphicsSettings"
	settings_box.add_theme_constant_override("separation",7)
	col.add_child(settings_box)
	var graphics := IronTheme.label(20,IronTheme.TEXT,true)
	graphics.text = "Настройки графики"
	settings_box.add_child(graphics)
	quality_option = OptionButton.new()
	quality_option.name = "Quality"
	for q in DisplayConfig.QUALITY_NAMES:
		quality_option.add_item(q)
	quality_option.select(DisplayConfig.load_quality())
	_field(settings_box,"Качество",quality_option)
	renderer_option = OptionButton.new()
	renderer_option.name = "Renderer"
	for method in RENDERERS:
		renderer_option.add_item(DisplayConfig.renderer_label(method))
	renderer_option.select(1 if DisplayConfig.is_advanced_renderer() else 0)
	_field(settings_box,"Режим отрисовки",renderer_option)
	fullscreen_option = CheckButton.new()
	fullscreen_option.name = "Fullscreen"
	fullscreen_option.text = "Полноэкранный режим (F11)"
	fullscreen_option.button_pressed = DisplayConfig.load_fullscreen()
	fullscreen_option.add_theme_font_size_override("font_size",16)
	fullscreen_option.custom_minimum_size.y = 33
	fullscreen_option.toggled.connect(func(enabled: bool): DisplayConfig.set_fullscreen(enabled))
	settings_box.add_child(fullscreen_option)
	var bench_button:=_menu_action("Тест производительности",_boot_benchmark)
	bench_button.name="LaunchBenchmark"
	bench_button.tooltip_text="Отдельный тест текущего качества, без записи сохранения. Игра завершится после экспорта отчёта."
	settings_box.add_child(bench_button)
	var pair_button:=_menu_action("Сравнить Normal / Economy",_boot_benchmark_compare)
	pair_button.name="LaunchBenchmarkPair"
	pair_button.tooltip_text="Два самостоятельных последовательных теста с одинаковыми графическими настройками; отчёт сравнит их."
	settings_box.add_child(pair_button)
	settings_back = _menu_action("Вернуться",func(): _show_settings(false))
	settings_back.name = "BackToMenu"
	settings_back.custom_minimum_size.y = 37
	settings_box.add_child(settings_back)
	settings_box.hide()
	extra_box=VBoxContainer.new()
	extra_box.add_theme_constant_override("separation",10)
	col.add_child(extra_box)
	extra_box.hide()
	renderer_option.item_selected.connect(func(_index: int): _update_renderer_hint())
	quality_option.item_selected.connect(func(_index: int): _update_renderer_hint())
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size.y = 10
	col.add_child(spacer)
	col.add_child(IronTheme.line())
	var chapter := IronTheme.label(16,IronTheme.TEXT,true)
	chapter.text = "ПРОЛОГ  ·  ДОЛГ ТРАКТИРЩИКА"
	chapter.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(chapter)
	progress = ProgressBar.new()
	progress.name = "WorldLoadProgress"
	progress.custom_minimum_size.y = 6
	progress.show_percentage = false
	col.add_child(progress)
	progress.hide()
	status_label = IronTheme.label(13,IronTheme.MUTED)
	status_label.name = "Status"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 32
	col.add_child(status_label)

	var separator := ColorRect.new()
	separator.color = Color("#35352e")
	separator.custom_minimum_size.x = 1
	separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split.add_child(separator)
	preview_panel = Control.new()
	preview_panel.name = "ValdenburgBackdrop"
	preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_panel.size_flags_stretch_ratio = 1.21
	preview_panel.custom_minimum_size.x = 220
	preview_panel.clip_contents = true
	preview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split.add_child(preview_panel)
	_fill(Color("#242b2c"),preview_panel)
	# Vignette is a tiny CanvasItem draw, not a 3D post-processing pipeline.
	var vignette := _fill(Color.WHITE,preview_panel)
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; void fragment(){ float d=distance(UV,vec2(0.52,0.43)); float a=0.25*smoothstep(0.20,0.72,d)+0.56*smoothstep(0.59,1.0,UV.y); COLOR=vec4(0.065,0.064,0.052,clamp(a,0.0,0.82)); }"
	var shader_mat := ShaderMaterial.new()
	shader_mat.shader = shader
	vignette.material = shader_mat
	var caption := MarginContainer.new()
	caption.add_theme_constant_override("margin_left",34)
	caption.add_theme_constant_override("margin_right",26)
	caption.add_theme_constant_override("margin_bottom",27)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_panel.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var caption_col := VBoxContainer.new()
	caption_col.add_theme_constant_override("separation",3)
	caption.add_child(caption_col)
	var image_title := IronTheme.label(27,IronTheme.TEXT,true)
	image_title.text = "Вальденбург"
	caption_col.add_child(image_title)
	var image_desc := IronTheme.label(14,IronTheme.BRASS)
	image_desc.text = "У ЧЁРНОГО КАБАНА"
	caption_col.add_child(image_desc)

func _focus_main_action() -> void:
	if is_instance_valid(continue_button) and not continue_button.disabled:
		continue_button.grab_focus()
	elif is_instance_valid(start_button) and not start_button.disabled:
		start_button.grab_focus()

func _new_journey() -> void:
	get_tree().root.set_meta("restore_journey",false)
	begin_load()

func _resume_journey() -> void:
	# Continue/Load share one validated checkpoint. Resume in the current
	# renderer so the fresh-process renderer probe cannot lose this flag.
	if not ProgressSave.exists():
		status_label.text = "Контрольная запись повреждена или недоступна."
		_set_controls_enabled(true)
		return
	get_tree().root.set_meta("restore_journey",true)
	renderer_option.select(1 if DisplayConfig.is_advanced_renderer() else 0)
	begin_load()

func _clear_extra()->void:
	for child in extra_box.get_children():
		extra_box.remove_child(child)
		child.queue_free()
func _show_extra(title_:String,body:String)->void:
	_clear_extra()
	actions_box.hide()
	settings_box.hide()
	extra_box.show()
	var heading:=IronTheme.label(25,IronTheme.TEXT,true)
	heading.text=title_
	extra_box.add_child(heading)
	extra_box.add_child(IronTheme.line())
	var message:=IronTheme.label(15,IronTheme.TEXT)
	message.text=body
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	extra_box.add_child(message)
func _show_credits()->void:
	_show_extra("Создатели","""Клятва железа · независимый проект

Разработка: Кирилл и Васян.

Модели людей: MakeHuman и авторы CC0 ресурсов.
Текстуры: Poly Haven и другие CC0 источники.
Шрифты Noto Serif и Noto Sans: SIL OFL 1.1.
Звук: TinyWorlds и Wikimedia Commons, CC0.
Подробные сведения доступны в исходных материалах и игровом меню.""")
	var back:=_menu_action("Вернуться",func():_show_settings(false))
	extra_box.add_child(back)
	back.grab_focus()
func _show_saved_slot()->void:
	var checkpoint:=ProgressSave.checkpoint()
	var data:Dictionary=checkpoint.data
	if data.is_empty():
		_show_extra("Загрузить игру","Запись недоступна.")
	else:
		var seconds:=int(data.get("seconds",0))
		_show_extra("Резервное странствие" if checkpoint.recovered else "Сохранённое странствие",str(data.get("location","Вальденбург"))+" · "+str(data.get("date",""))+"\n"+str(data.get("objective",""))+"\nВ пути: %d ч %02d мин"%[seconds/3600,(seconds%3600)/60])
		if not checkpoint.recovered and FileAccess.file_exists(ProgressSave.IMAGE):
			var img:=Image.load_from_file(ProgressSave.IMAGE)
			if not img.is_empty():
				var shot:=TextureRect.new()
				shot.texture=ImageTexture.create_from_image(img)
				shot.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
				shot.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				shot.custom_minimum_size.y=132
				extra_box.add_child(shot)
		var select:=_menu_action("Загрузить запись",_resume_journey,true)
		extra_box.add_child(select)
		select.grab_focus()
	var back:=_menu_action("Вернуться",func():_show_settings(false))
	extra_box.add_child(back)
func _show_settings(show_settings:bool) -> void:
	extra_box.hide()
	settings_open = show_settings
	settings_box.visible = show_settings
	actions_box.visible = not show_settings
	_update_renderer_hint()
	if show_settings and not quality_option.disabled:
		quality_option.grab_focus()
	elif not show_settings:
		_focus_main_action()

func _schedule_backdrop() -> void:
	if smoke_mode or DisplayServer.get_name() == "headless" or loading or renderer_pid >= 0:
		return
	if is_instance_valid(preview_scene):
		return
	backdrop_ticket += 1
	var ticket := backdrop_ticket
	# Allow the initial menu and focus to draw first. If the player acts
	# before the timer, the independent scene is never requested.
	await get_tree().create_timer(.20).timeout
	if not is_inside_tree() or ticket != backdrop_ticket or loading or renderer_pid >= 0:
		return
	_create_backdrop()

func _create_backdrop() -> void:
	if is_instance_valid(preview_scene) or not ResourceLoader.exists(MENU_BACKDROP_PATH):
		return
	var script: Variant = load(MENU_BACKDROP_PATH)
	if script == null:
		return
	preview_scene = script.new() as Control
	if preview_scene == null:
		return
	preview_scene.name = "LivingArchitecture"
	preview_panel.add_child(preview_scene)
	preview_panel.move_child(preview_scene,1)
	preview_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_scene.hide()
	preview_scene.connect("background_ready",func(ok:bool):
		backdrop_available = ok
		if ok and is_instance_valid(preview_scene):
			preview_scene.show()
			preview_scene.call_deferred("request_redraw")
	)
	preview_scene.call("setup",quality_option.selected,not reduced_motion)

func _release_backdrop() -> void:
	backdrop_ticket += 1
	backdrop_available = false
	if is_instance_valid(preview_scene):
		preview_scene.call("release")
	preview_scene = null

func _poll_menu_capture() -> void:
	if capture_queued:
		return
	if backdrop_available and is_instance_valid(preview_scene) and not bool(preview_scene.get("ground_pending")):
		capture_queued = true
		_capture_after_frame.call_deferred()
	elif Time.get_ticks_msec() > capture_deadline:
		capture_queued = true
		print("MENU_CAPTURE_FAILED: independent background did not render")
		get_tree().quit(2)

func _capture_after_frame() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(2)
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty() or img.save_png("res://menu-preview.png") != OK:
		get_tree().quit(2)
		return
	print("MENU_CAPTURE_OK: res://menu-preview.png size=",img.get_size()," low_models=",preview_scene.get("models_loaded"))
	get_tree().quit(0)

func _update_renderer_hint() -> void:
	if not settings_open and not loading and renderer_pid < 0:
		status_label.text = DisplayConfig.renderer_label(RENDERERS[renderer_option.selected]) + "  ·  " + DisplayConfig.QUALITY_NAMES[quality_option.selected]
		return
	if renderer_option.selected == 1 and not DisplayConfig.is_advanced_renderer():
		status_label.text = "Forward+ требует поддержки Vulkan. Игра проверит запуск нового режима; при сбое останется открыто это меню."
	elif renderer_option.selected == 0 and quality_option.selected >= 2:
		status_label.text = "Высокий/ультра в Compatibility сохраняют тени и материалы, но без современных экранных эффектов и GI."
	elif renderer_option.selected == 0 and DisplayConfig.is_advanced_renderer():
		status_label.text = "Compatibility будет запущен отдельным процессом."
	else:
		status_label.text = "Выберите режим графики перед входом в город."

func _check_renderer_probe(args: PackedStringArray) -> void:
	var token := ""
	var wanted := ""
	for arg in args:
		if arg.begins_with("--renderer-probe="):
			token = arg.trim_prefix("--renderer-probe=")
		if arg.begins_with("--renderer-wanted="):
			wanted = arg.trim_prefix("--renderer-wanted=")
	if token.is_empty():
		return
	var path := DisplayConfig.probe_path(token)
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		get_tree().quit(1)
		return
	file.store_string(DisplayConfig.active_renderer())
	file = null
	if DisplayConfig.active_renderer() != wanted:
		get_tree().quit(1)
		return
	# New renderer really reached the independent boot scene. Enter the world.
	begin_load.call_deferred()

func _begin_renderer_switch(method: String) -> void:
	var token := str(OS.get_process_id()) + "-" + str(Time.get_ticks_msec())
	renderer_probe = DisplayConfig.probe_path(token)
	renderer_expected = method
	if not renderer_probe.is_empty() and FileAccess.file_exists(renderer_probe):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(renderer_probe))
	renderer_pid = DisplayConfig.launch_renderer(method, token)
	if renderer_pid < 0:
		_renderer_failed("Не удалось запустить новый процесс. Выберите Compatibility.")
		return
	renderer_deadline = Time.get_ticks_msec() + 45000
	_set_controls_enabled(false)
	status_label.text = "Проверка запуска " + DisplayConfig.renderer_label(method) + "…"

func _renderer_failed(message: String) -> void:
	if renderer_pid >= 0 and OS.is_process_running(renderer_pid):
		OS.kill(renderer_pid)
	if not renderer_probe.is_empty() and FileAccess.file_exists(renderer_probe):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(renderer_probe))
	renderer_pid = -1
	renderer_probe = ""
	renderer_option.select(1 if DisplayConfig.is_advanced_renderer() else 0)
	_set_controls_enabled(true)
	_show_settings(true)
	status_label.text = message + " Текущий режим сохранён."
	_schedule_backdrop()

func _poll_renderer() -> void:
	if renderer_pid < 0:
		return
	if FileAccess.file_exists(renderer_probe):
		var actual := FileAccess.get_file_as_string(renderer_probe).strip_edges()
		if not actual.is_empty():
			if actual == renderer_expected:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(renderer_probe))
				renderer_pid = -1
				get_tree().quit(0)
				return
			_renderer_failed("GPU запустил другой рендерер. Попробуйте Compatibility.")
			return
	if not OS.is_process_running(renderer_pid):
		_renderer_failed("Новый режим не запустился. Возможно, Vulkan недоступен.")
	elif Time.get_ticks_msec() > renderer_deadline:
		_renderer_failed("Новый режим не ответил за 45 секунд.")

func _set_controls_enabled(enabled: bool) -> void:
	start_button.disabled = not enabled
	if is_instance_valid(continue_button):
		continue_button.disabled = not enabled
	if is_instance_valid(load_button):
		load_button.disabled = not enabled
	quality_option.disabled = not enabled
	renderer_option.disabled = not enabled
	fullscreen_option.disabled = not enabled
	settings_button.disabled = not enabled
	credits_button.disabled=not enabled
	settings_back.disabled = not enabled

func begin_load() -> void:
	if loading or renderer_pid >= 0:
		return
	_release_backdrop()
	_show_settings(false)
	if not smoke_mode:
		DisplayConfig.save_quality(quality_option.selected)
		var requested: String = RENDERERS[renderer_option.selected]
		if requested != DisplayConfig.active_renderer():
			_begin_renderer_switch(requested)
			return
		DisplayConfig.save_benchmark_renderer(requested)
	loading = true
	began_at = Time.get_ticks_msec()
	_set_controls_enabled(false)
	progress.value = 0.0
	progress.show()
	status_label.text = "Подготовка ресурсов…"
	print("[startup] requesting world")
	# Threads avoid synchronous loading of the entire scene from the button callback.
	var err := ResourceLoader.load_threaded_request(GAME_PATH, "PackedScene", false)
	_game_load_pending=err==OK
	if err != OK:
		load_failed("Не удалось начать загрузку.")

func _process(_delta: float) -> void:
	_poll_renderer()
	if capture_menu:
		_poll_menu_capture()
	if not loading:
		return
	var parts := []
	var state := ResourceLoader.load_threaded_get_status(GAME_PATH, parts)
	if not parts.is_empty():
		progress.value = clampf(float(parts[0]), 0.0, 1.0) * 100.0
	match state:
		ResourceLoader.THREAD_LOAD_LOADED:
			loading = false
			var scene := ResourceLoader.load_threaded_get(GAME_PATH) as PackedScene
			_game_load_pending=false
			if scene == null:
				load_failed("Не удалось прочитать сцену.")
				return
			print("[startup] resources loaded: ", Time.get_ticks_msec() - began_at, " ms")
			status_label.text = "Вход в Вальденбург…"
			if get_tree().change_scene_to_packed(scene) != OK:
				load_failed("Не удалось открыть Вальденбург.")
		ResourceLoader.THREAD_LOAD_FAILED:
			# A terminal failed request still owns a ResourceLoader user token.
			# Collect once (null is expected) so a retry does not retain it.
			if _game_load_pending:
				ResourceLoader.load_threaded_get(GAME_PATH)
				_game_load_pending=false
			load_failed("Не удалось загрузить ресурсы.")
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_game_load_pending=false
			load_failed("Не удалось загрузить ресурсы.")

func _exit_tree()->void:
	# User may close the menu during an asynchronous load. Never block the
	# active loading UI or call get() while in progress; at exit only allow a
	# bounded wait for *our* request, then consume a terminal result once.
	if not _game_load_pending:return
	set_process(false)
	var deadline:=Time.get_ticks_msec()+2000
	while _game_load_pending:
		var state:=ResourceLoader.load_threaded_get_status(GAME_PATH)
		if state in [ResourceLoader.THREAD_LOAD_LOADED,ResourceLoader.THREAD_LOAD_FAILED]:
			ResourceLoader.load_threaded_get(GAME_PATH)
			_game_load_pending=false
		elif state==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_game_load_pending=false
		elif Time.get_ticks_msec()>=deadline:
			push_warning("Boot: game load still in progress at shutdown")
			break
		else:
			OS.delay_msec(2)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		if not loading and renderer_pid < 0:
			fullscreen_option.set_pressed_no_signal(DisplayConfig.toggle_fullscreen())
		get_viewport().set_input_as_handled()

func _exit_menu() -> void:
	if renderer_pid >= 0:
		_renderer_failed("Проверка отменена.")
		get_tree().quit()

func load_failed(message: String) -> void:
	loading = false
	print("[startup] ", message)
	if smoke_mode:
		get_tree().quit(1)
		return
	progress.hide()
	status_label.text = message + " Попробуйте ещё раз."
	_set_controls_enabled(true)
	_schedule_backdrop()

func _boot_benchmark_snapshot()->Dictionary:
	var size:=DisplayServer.window_get_size() if fullscreen_option.button_pressed else DisplayConfig.load_window_size()
	return PerfSettings.selected_benchmark_snapshot(quality_option.selected,RENDERERS[renderer_option.selected],size,fullscreen_option.button_pressed)

func _boot_benchmark()->void:
	if loading or renderer_pid>=0:return
	_release_backdrop()
	var pid:=PerfSettings.launch_benchmark(quality_option.selected,_boot_benchmark_snapshot())
	if pid>0:get_tree().quit()
	else:status_label.text="Не удалось запустить тест. Настройки и сохранения не менялись."

func _boot_benchmark_compare()->void:
	if loading or renderer_pid>=0:return
	_release_backdrop()
	var pid:=PerfSettings.launch_benchmark(quality_option.selected,_boot_benchmark_snapshot(),true)
	if pid>0:get_tree().quit()
	else:status_label.text="Не удалось запустить сравнение. Настройки и сохранения не менялись."

