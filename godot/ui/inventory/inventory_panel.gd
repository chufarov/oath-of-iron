extends Control
## A visual wardrobe over the existing Hero controller; this is deliberately
## not a new economy, loot system or statistics model. The isolated preview
## stages a complete appearance. Only Apply changes the authoritative player.

signal closed

const IronTheme = preload("res://ui/core/iron_theme.gd")
const HERO = preload("res://assets/characters/hero/Hero.tscn")
const OPTIONS := [
	{"key":"gambeson","group":"ОДЕЖДА","name":"Стёганый гамбезон","category":"outfit","value":"Gambeson","description":"Стёганая одежда наёмника из плотной ткани. Дорожный наряд, пригодный для холодных утренних переходов."},
	{"key":"linen","group":"ОДЕЖДА","name":"Льняная рубаха","category":"outfit","value":"LinenShirt","description":"Льняная рубаха с открытым воротом. Простая одежда для отдыха в трактире и спокойной прогулки по городу."},
	{"key":"gloves","group":"КИСТИ","name":"Кожаные перчатки","category":"gloves","value":true,"description":"Плотные кожаные перчатки с заметными швами."},
	{"key":"bare","group":"КИСТИ","name":"Без перчаток","category":"gloves","value":false,"description":"Оставить руки открытыми."},
	{"key":"scabbard","group":"ПОЯС","name":"Ножны на поясе","category":"scabbard","value":true,"description":"Кожаные ножны, подвешенные к поясу."},
	{"key":"no_scabbard","group":"ПОЯС","name":"Снять ножны","category":"scabbard","value":false,"description":"Снять ножны с пояса."}
]

var _game: Node
var _opened := false
var _built := false
var _committed: Dictionary = {}
var _pending: Dictionary = {}
var _available: Dictionary = {}
var _selected := "gambeson"
var _rows: Dictionary = {}

var _frame: MarginContainer
var _outer: VBoxContainer
var _columns: HBoxContainer
var _left: PanelContainer
var _center: PanelContainer
var _right: PanelContainer
var _preview_container: SubViewportContainer
var _preview_viewport: SubViewport
var _preview_pivot: Node3D
var _preview_camera: Camera3D
var _preview_hero: Node3D
var _preview_hint: Label
var _preview_ok := false
var _zoom := 2.10
var _yaw := 0.0
var _dragging := false

var _detail_name: Label
var _detail_kind: Label
var _detail_body: Label
var _detail_state: Label
var _pending_summary: Label
var _status: Label
var _apply: Button
var _reset: Button
var _close: Button

func setup(game: Node) -> void:
	_game=game
	if is_inside_tree() and not _built:_build_ui()

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	_build_ui()
	hide()

func is_open() -> bool:
	return _opened

func get_pending_state() -> Dictionary:
	return _pending.duplicate(true)

func get_committed_state() -> Dictionary:
	return _committed.duplicate(true)

func has_actual_preview() -> bool:
	return _preview_ok and is_instance_valid(_preview_hero)

func _live() -> Node:
	if not is_instance_valid(_game):return null
	var live: Node=_game.get("hero_controller") as Node
	if not is_instance_valid(live):return null
	return live

func _quality() -> int:
	if not is_instance_valid(_game):return 1
	var level: Variant=_game.get("quality")
	return clampi(int(level),0,3) if level!=null else 1

func _slot_is_visible(slots:Dictionary,key:StringName)->bool:
	return slots.has(key) and is_instance_valid(slots[key]) and bool((slots[key] as Node3D).visible)

func _read_state(actor:Node)->Dictionary:
	if not is_instance_valid(actor) or not actor.has_method("get_mesh_slots"):return {}
	var slots:Dictionary=actor.call("get_mesh_slots")
	var outfit: String=""
	if _slot_is_visible(slots,&"LinenShirt"):outfit="LinenShirt"
	elif _slot_is_visible(slots,&"Gambeson"):outfit="Gambeson"
	return {"outfit":outfit,"gloves":bool(actor.call("has_gloves")),"scabbard":_slot_is_visible(slots,&"Scabbard")}

func _find_available(actor:Node)->Dictionary:
	if not is_instance_valid(actor):return {}
	var slots:Dictionary=actor.call("get_mesh_slots")
	var hands:bool=slots.has(&"Gloves") and slots.has(&"BareHands") and slots.has(&"NaturalFingernails")
	return {"gambeson":slots.has(&"Gambeson"),"linen":slots.has(&"LinenShirt"),"gloves":hands,"bare":hands,
		"scabbard":slots.has(&"Scabbard"),"no_scabbard":slots.has(&"Scabbard")}

func _option(key:String)->Dictionary:
	for option:Dictionary in OPTIONS:
		if String(option.key)==key:return option
	return {}

func _value_matches(state:Dictionary,option:Dictionary)->bool:
	if state.is_empty() or option.is_empty():return false
	return state.get(option.category,null)==option.value

func _same(a:Dictionary,b:Dictionary)->bool:
	return a.get("outfit","")==b.get("outfit","") and a.get("gloves",false)==b.get("gloves",false) and a.get("scabbard",false)==b.get("scabbard",false)

func open() -> void:
	if _opened:return
	if not _built:_build_ui()
	_opened=true
	var actor:=_live()
	_committed=_read_state(actor)
	_pending=_committed.duplicate(true)
	_available=_find_available(actor)
	_selected="linen" if _committed.get("outfit","")=="LinenShirt" else "gambeson"
	if not bool(_available.get(_selected,false)):
		for option:Dictionary in OPTIONS:
			if bool(_available.get(option.key,false)):
				_selected=option.key
				break
	_status.text="Изменения вступят в силу только после подтверждения."
	if actor==null:_status.text="Модель героя недоступна. Снаряжение не изменено."
	show()
	_create_preview()
	_refresh()
	# Focus stays in this modal. Keyboard Tab/arrow navigation then works.
	var first:=_rows.get(_selected,null) as Button
	if first!=null and not first.disabled:first.grab_focus()
	else:_close.grab_focus()

func close() -> void:
	if not _opened:return
	_opened=false
	_dragging=false
	_pending.clear()
	_committed.clear()
	_available.clear()
	_destroy_preview()
	hide()
	closed.emit()

func reset_pending() -> void:
	if not _opened:return
	_pending=_committed.duplicate(true)
	_status.text="Предпросмотр возвращён к текущему облику."
	_sync_preview()
	_refresh()

func select_option(key:String)->void:
	if not _opened:return
	var choice:=_option(key)
	if choice.is_empty():return
	_selected=key
	if not bool(_available.get(key,false)):
		_status.text="Эта часть модели недоступна."
		_refresh()
		return
	_pending[choice.category]=choice.value
	_status.text="Выбор относится только к предпросмотру."
	_sync_preview()
	_refresh()

func _actor_set(actor:Node, state:Dictionary, reference:Dictionary = {})->bool:
	# Apply real mesh visibility methods; only categories that can be changed
	# and actually differ are touched. This avoids hiding unavailable assets.
	if not is_instance_valid(actor):return false
	var slots:Dictionary=actor.call("get_mesh_slots")
	var ok:=true
	var outfit:String=String(state.get("outfit",""))
	if not outfit.is_empty() and (reference.is_empty() or outfit!=reference.get("outfit","")):
		if not slots.has(StringName(outfit)):return false
		ok=bool(actor.call("set_outfit",StringName(outfit))) and ok
	if state.has("gloves") and (reference.is_empty() or state.gloves!=reference.get("gloves",false)):
		if not slots.has(&"Gloves") or not slots.has(&"BareHands") or not slots.has(&"NaturalFingernails"):return false
		ok=bool(actor.call("set_gloves",bool(state.gloves))) and ok
	if state.has("scabbard") and (reference.is_empty() or state.scabbard!=reference.get("scabbard",false)):
		if not slots.has(&"Scabbard"):return false
		ok=bool(actor.call("set_garment_visible",&"Scabbard",bool(state.scabbard))) and ok
	return ok

func apply_pending() -> bool:
	if not _opened or _pending.is_empty() or not _preview_ok:return false
	if _same(_pending,_committed):return false
	var live:=_live()
	if live==null:
		_status.text="Герой недоступен. Изменения не применены."
		_refresh()
		return false
	var before:=_read_state(live)
	if not _same(before,_committed):
		# Another authoritative controller changed while the menu was open.
		# Rebase rather than overwrite unexpected state.
		_committed=before
		_pending=before.duplicate(true)
		_available=_find_available(live)
		_status.text="Облик героя изменился. Предпросмотр обновлён."
		_sync_preview()
		_refresh()
		return false
	if not _game.has_method("_save_appearance"):
		_status.text="Сохранение внешности недоступно."
		_refresh()
		return false
	var valid:=_actor_set(live,_pending,before)
	if not valid or not _same(_read_state(live),_pending):
		# Restore any categories already changed before a failed method.
		_actor_set(live,before,_read_state(live))
		_committed=_read_state(live)
		_pending=_committed.duplicate(true)
		_status.text="Снять или надеть предмет не удалось. Выбор отменён."
		_sync_preview()
		_refresh()
		return false
	_game.call("_save_appearance")
	_committed=_read_state(live)
	_pending=_committed.duplicate(true)
	_status.text="Облик применён. Можно продолжить путь."
	_refresh()
	return true

func _panel(tone:Color=IronTheme.PANEL)->PanelContainer:
	var p:=PanelContainer.new()
	p.add_theme_stylebox_override("panel",IronTheme.flat(tone,IronTheme.RULE,1,16.0))
	p.size_flags_vertical=Control.SIZE_EXPAND_FILL
	return p

func _label(words:String,points:int,color:Color=IronTheme.TEXT,serif:=false,wrap:=false)->Label:
	var l:=IronTheme.label(points,color,serif)
	l.text=words
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	if wrap:l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	return l

func _button(words:String,action:Callable,points:=18)->Button:
	var b:=Button.new()
	b.text=words
	b.add_theme_font_size_override("font_size",points)
	b.custom_minimum_size.y=39
	b.pressed.connect(action)
	return b

func _vbox(parent:Node,gap:int=8)->VBoxContainer:
	var v:=VBoxContainer.new()
	v.add_theme_constant_override("separation",gap)
	v.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	v.size_flags_vertical=Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	return v

func _line(parent:Node)->void:
	parent.add_child(HSeparator.new())

func _spacer(parent:Node)->void:
	var blank:=Control.new()
	blank.size_flags_vertical=Control.SIZE_EXPAND_FILL
	blank.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(blank)

func _build_ui() -> void:
	if _built:return
	_built=true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_STOP
	theme=IronTheme.build()
	var bg:=ColorRect.new()
	bg.color=IronTheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(bg)
	_frame=MarginContainer.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)
	_outer=_vbox(_frame,12)
	var head:=HBoxContainer.new()
	_outer.add_child(head)
	var titles:=VBoxContainer.new()
	titles.add_theme_constant_override("separation",1)
	titles.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(_label("КЛЯТВА ЖЕЛЕЗА  /  ЛИЧНЫЕ ВЕЩИ",13,IronTheme.BRASS))
	titles.add_child(_label("Снаряжение",36,IronTheme.TEXT,true))
	_close=_button("Назад  Esc",close,17)
	_close.custom_minimum_size.x=125
	_close.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	head.add_child(_close)
	_line(_outer)
	_columns=HBoxContainer.new()
	_columns.add_theme_constant_override("separation",14)
	_columns.size_flags_vertical=Control.SIZE_EXPAND_FILL
	_outer.add_child(_columns)
	_left=_panel()
	_right=_panel()
	_center=_panel(Color("#1b1c19"))
	_center.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_columns.add_child(_left)
	_columns.add_child(_center)
	_columns.add_child(_right)
	_build_list()
	_build_center()
	_build_details()
	_line(_outer)
	var foot:=HBoxContainer.new()
	_outer.add_child(foot)
	_status=_label("Изменения не вступят в силу без подтверждения.",14,IronTheme.MUTED,false,true)
	_status.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	foot.add_child(_status)
	var hints:=_label("Tab — выбор  ·  Enter — действие",13,IronTheme.MUTED)
	hints.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	foot.add_child(hints)
	resized.connect(_resize)
	_resize()

func _build_list()->void:
	var list_box:=_vbox(_left,10)
	list_box.add_child(_label("Гардероб",24,IronTheme.TEXT,true))
	list_box.add_child(_label("Имеющиеся варианты",14,IronTheme.MUTED))
	_line(list_box)
	var scroll:=ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus=true
	list_box.add_child(scroll)
	var choices:=_vbox(scroll,6)
	var group:String=""
	for item:Dictionary in OPTIONS:
		if group!=item.group:
			if not group.is_empty():_line(choices)
			group=String(item.group)
			choices.add_child(_label(group,13,IronTheme.BRASS))
		var key:=String(item.key)
		var b:=_button(String(item.name),select_option.bind(key),17)
		b.custom_minimum_size.y=45
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		b.tooltip_text=String(item.description)
		choices.add_child(b)
		_rows[key]=b
	_line(list_box)
	list_box.add_child(_label("◆  Выбор для предпросмотра\n●  Уже на герое",13,IronTheme.MUTED,false,true))

func _build_center()->void:
	var center_box:=_vbox(_center,8)
	var center_head:=HBoxContainer.new()
	center_box.add_child(center_head)
	var caption:=_label("Облик героя",23,IronTheme.TEXT,true)
	caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	center_head.add_child(caption)
	center_head.add_child(_label("ПРЕДПРОСМОТР",12,IronTheme.BRASS))
	_line(center_box)
	_preview_container=SubViewportContainer.new()
	_preview_container.name="WardrobePreview"
	_preview_container.size_flags_vertical=Control.SIZE_EXPAND_FILL
	_preview_container.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_preview_container.custom_minimum_size=Vector2(190,205)
	_preview_container.stretch=true
	_preview_container.mouse_filter=Control.MOUSE_FILTER_STOP
	_preview_container.gui_input.connect(_preview_input)
	center_box.add_child(_preview_container)
	_preview_viewport=SubViewport.new()
	_preview_viewport.name="WardrobeWorld"
	_preview_viewport.size=Vector2i(440,440)
	_preview_viewport.own_world_3d=true
	_preview_viewport.transparent_bg=false
	_preview_viewport.gui_disable_input=true
	_preview_viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	_preview_container.add_child(_preview_viewport)
	var scene:=Node3D.new()
	scene.name="PreviewOnlyScene"
	_preview_viewport.add_child(scene)
	var world:=WorldEnvironment.new()
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("#151613")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#d0c8b7")
	env.ambient_light_energy=.79
	env.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
	world.environment=env
	scene.add_child(world)
	var key_light:=DirectionalLight3D.new()
	key_light.rotation_degrees=Vector3(-42.,-148.,0.)
	key_light.light_color=Color("#fff0d6")
	key_light.light_energy=1.28
	key_light.shadow_enabled=false
	scene.add_child(key_light)
	var rim:=DirectionalLight3D.new()
	rim.rotation_degrees=Vector3(-37.,34.,0.)
	rim.light_color=Color("#c1cde0")
	rim.light_energy=.78
	rim.shadow_enabled=false
	scene.add_child(rim)
	_preview_pivot=Node3D.new()
	_preview_pivot.name="PreviewModelPivot"
	scene.add_child(_preview_pivot)
	_preview_camera=Camera3D.new()
	_preview_camera.name="InventoryCamera"
	_preview_camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	_preview_camera.keep_aspect=Camera3D.KEEP_HEIGHT
	_preview_camera.size=_zoom
	_preview_camera.near=.1
	_preview_camera.far=20.
	scene.add_child(_preview_camera)
	_preview_camera.position=Vector3(0.,1.02,-4.0)
	_preview_camera.look_at(Vector3(0.,.94,0.))
	_preview_camera.current=true
	_preview_hint=_label("ЛКМ — вращение  ·  Колесо — масштаб",13,IronTheme.MUTED,false,true)
	_preview_hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	center_box.add_child(_preview_hint)
	var actions:=HBoxContainer.new()
	actions.alignment=BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation",4)
	center_box.add_child(actions)
	for pair:Array in [["←",func():_rotate(-.27)],["→",func():_rotate(.27)],["−",func():_scale(.16)],["+",func():_scale(-.16)]]:
		var b:=_button(pair[0],pair[1],19)
		b.custom_minimum_size.x=42
		b.tooltip_text="Повернуть / масштабировать модель"
		actions.add_child(b)
	var reset_view:=_button("Сброс вида",_reset_camera,13)
	actions.add_child(reset_view)

func _build_details()->void:
	var detail_box:=_vbox(_right,11)
	detail_box.add_child(_label("Выбор",24,IronTheme.TEXT,true))
	_line(detail_box)
	var scroll:=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	detail_box.add_child(scroll)
	var info:=_vbox(scroll,12)
	_detail_kind=_label("ОДЕЖДА",13,IronTheme.BRASS)
	info.add_child(_detail_kind)
	_detail_name=_label("Стёганый гамбезон",24,IronTheme.TEXT,true,true)
	info.add_child(_detail_name)
	_detail_state=_label("На герое",14,IronTheme.BRASS,false,true)
	info.add_child(_detail_state)
	_detail_body=_label("",16,IronTheme.TEXT,false,true)
	info.add_child(_detail_body)
	_line(info)
	info.add_child(_label("Выбранный облик",18,IronTheme.BRASS,true))
	_pending_summary=_label("",15,IronTheme.TEXT,false,true)
	info.add_child(_pending_summary)
	_line(info)
	info.add_child(_label("Пока одежда меняет внешний вид, а не характеристики или стоимость. Новые свойства не назначаются.",13,IronTheme.MUTED,false,true))
	_spacer(info)
	_apply=_button("Применить изменения",func():apply_pending(),17)
	_apply.custom_minimum_size.y=48
	_apply.alignment=HORIZONTAL_ALIGNMENT_CENTER
	_apply.add_theme_stylebox_override("normal",IronTheme.flat(Color("#383225"),IronTheme.BRASS,1,9.0))
	_apply.add_theme_color_override("font_color",IronTheme.BRASS)
	detail_box.add_child(_apply)
	_reset=_button("Отменить выбор",reset_pending,16)
	_reset.alignment=HORIZONTAL_ALIGNMENT_CENTER
	detail_box.add_child(_reset)

func _resize()->void:
	if not _built or not is_instance_valid(_frame):return
	var w:float=size.x
	var h:float=size.y
	var side:int=roundi(maxf(15.0,(w-1560.0)*.5))
	var vertical:int=20 if h>=640. else 10
	if w<1000.:side=11
	_frame.add_theme_constant_override("margin_left",side)
	_frame.add_theme_constant_override("margin_right",side)
	_frame.add_theme_constant_override("margin_top",vertical)
	_frame.add_theme_constant_override("margin_bottom",vertical)
	_left.custom_minimum_size.x=clampf(w*.225,190.,300.)
	_right.custom_minimum_size.x=clampf(w*.245,215.,330.)
	_columns.add_theme_constant_override("separation",14 if w>=1100. else 8)
	_preview_viewport.scaling_3d_scale=1.0 if _quality()>=2 else .85

func _create_preview()->void:
	_destroy_preview()
	_reset_camera()
	_preview_ok=false
	_preview_viewport.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
	if _live()==null:
		_preview_hint.text="Модель недоступна."
		return
	_preview_hero=HERO.instantiate() as Node3D
	if _preview_hero==null:
		_preview_hint.text="Не удалось загрузить модель."
		return
	var level:=_quality()
	_preview_hero.set("initial_lod",2 if level==0 else (1 if level==1 else 0))
	_preview_pivot.add_child(_preview_hero)
	if int(_preview_hero.call("get_current_lod"))<0:
		_preview_hint.text="Не удалось открыть реальную модель."
		return
	_preview_hero.call("set_first_person",false)
	_preview_hero.call("set_motion_quality",level)
	_preview_hero.call("play_clip",&"Idle",true)
	_preview_hint.text="ЛКМ — вращение  ·  Колесо — масштаб"
	_sync_preview()

func _destroy_preview()->void:
	_preview_ok=false
	if is_instance_valid(_preview_hero):
		var old:=_preview_hero
		_preview_hero=null
		if old.get_parent()!=null:old.get_parent().remove_child(old)
		old.queue_free()
	if is_instance_valid(_preview_viewport):_preview_viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED

func _sync_preview()->void:
	if not is_instance_valid(_preview_hero) or _pending.is_empty():
		_preview_ok=false
		return
	var before:=_read_state(_preview_hero)
	_preview_ok=_actor_set(_preview_hero,_pending,before) and _same(_read_state(_preview_hero),_pending)
	if not _preview_ok:
		_preview_hint.text="Выбранный вариант не удалось отобразить."
		_status.text="Подтверждение отключено до успешного предпросмотра."
	else:
		_preview_hint.text="ЛКМ — вращение  ·  Колесо — масштаб"

func _refresh()->void:
	for item:Dictionary in OPTIONS:
		var b:=_rows[item.key] as Button
		var available:bool=bool(_available.get(item.key,false))
		var old:bool=_value_matches(_committed,item)
		var next:bool=_value_matches(_pending,item)
		var mark:String="◆" if next and not old else ("●" if old else "○")
		b.text=mark+"  "+String(item.name)
		if not available:b.text="—  "+String(item.name)
		b.disabled=not available
		if String(item.key)==_selected:
			var selected:=IronTheme.flat(Color("#37362dcc"),IronTheme.BRASS,1,9.0)
			selected.border_width_left=3
			b.add_theme_stylebox_override("normal",selected)
			b.add_theme_color_override("font_color",IronTheme.TEXT)
		else:
			b.remove_theme_stylebox_override("normal")
			b.add_theme_color_override("font_color",IronTheme.BRASS if next and not old else IronTheme.TEXT)
	var option:=_option(_selected)
	if option.is_empty():return
	_detail_kind.text=String(option.group)
	_detail_name.text=String(option.name)
	var available:bool=bool(_available.get(_selected,false))
	var current:=_value_matches(_committed,option)
	var planned:=_value_matches(_pending,option)
	_detail_state.text="Недоступно" if not available else ("На герое" if current and planned else ("В предпросмотре" if planned else ("Будет заменено" if current else "Доступно")))
	_detail_body.text=String(option.description)
	var outfit:String=String(_pending.get("outfit",""))
	_pending_summary.text="Одежда: "+("льняная рубаха" if outfit=="LinenShirt" else ("гамбезон" if outfit=="Gambeson" else "недоступно"))+"\nПерчатки: "+("надеты" if _pending.get("gloves",false) else "сняты")+"\nНожны: "+("на поясе" if _pending.get("scabbard",false) else "сняты")
	var dirty:=not _pending.is_empty() and not _same(_committed,_pending)
	_apply.disabled=not dirty or not _preview_ok
	_reset.disabled=not dirty

func _rotate(amount:float)->void:
	_yaw=wrapf(_yaw+amount,-PI,PI)
	if is_instance_valid(_preview_pivot):_preview_pivot.rotation.y=_yaw

func _scale(amount:float)->void:
	_zoom=clampf(_zoom+amount,1.30,2.80)
	if is_instance_valid(_preview_camera):_preview_camera.size=_zoom

func _reset_camera()->void:
	_yaw=0.
	_zoom=2.10
	if is_instance_valid(_preview_pivot):_preview_pivot.rotation.y=0.
	if is_instance_valid(_preview_camera):_preview_camera.size=_zoom

func _preview_input(event:InputEvent)->void:
	if not _opened:return
	if event is InputEventMouseButton:
		var m:=event as InputEventMouseButton
		if m.button_index==MOUSE_BUTTON_LEFT:
			_dragging=m.pressed
			_preview_container.accept_event()
		elif m.pressed and m.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_scale(-.14 if m.button_index==MOUSE_BUTTON_WHEEL_UP else .14)
			_preview_container.accept_event()
	elif event is InputEventMouseMotion:
		var motion:=event as InputEventMouseMotion
		if _dragging and (motion.button_mask & MOUSE_BUTTON_MASK_LEFT)!=0:
			_rotate(motion.relative.x*.012)
			_preview_container.accept_event()
		elif motion.button_mask==0:_dragging=false

func _input(event:InputEvent)->void:
	if not _opened or not is_visible_in_tree() or not event is InputEventKey:return
	var key:=event as InputEventKey
	if not key.pressed or key.echo:return
	match key.keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close()
		KEY_Q:
			_rotate(-.27)
			get_viewport().set_input_as_handled()
		KEY_E:
			_rotate(.27)
			get_viewport().set_input_as_handled()
		KEY_EQUAL,KEY_KP_ADD:
			_scale(-.14)
			get_viewport().set_input_as_handled()
		KEY_MINUS,KEY_KP_SUBTRACT:
			_scale(.14)
			get_viewport().set_input_as_handled()
