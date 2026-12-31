extends Control
## Lightweight in-world subtitles. This is separate from system menus and
## the reader for letters/quest documents.
signal choice_pressed(index:int)
signal choice_hovered(index:int)
const Iron:=preload("res://ui/core/iron_theme.gd")
var shade:TextureRect
var gradient:Gradient
var content:VBoxContainer
var name_label:Label
var subtitle:Label
var hint:Label
var choices:VBoxContainer
var choice_scroll:ScrollContainer
var buttons:Array[Button]=[]
var selected:=-1
var prefs

func setup(ui_prefs)->void:
	prefs=ui_prefs
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade=TextureRect.new()
	shade.mouse_filter=Control.MOUSE_FILTER_IGNORE
	gradient=Gradient.new()
	gradient.offsets=PackedFloat32Array([0.0,0.36,1.0])
	gradient.colors=PackedColorArray([Color(0,0,0,0),Color(0.026,0.023,0.019,.48),Color(0.026,0.023,0.019,.88)])
	var tex:=GradientTexture2D.new()
	tex.width=8
	tex.height=256
	tex.gradient=gradient
	tex.fill_from=Vector2(0,0)
	tex.fill_to=Vector2(0,1)
	shade.texture=tex
	shade.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	add_child(shade)
	shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top=-240
	shade.offset_bottom=0
	content=VBoxContainer.new()
	content.mouse_filter=Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation",7)
	add_child(content)
	content.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	content.grow_vertical=Control.GROW_DIRECTION_BEGIN
	name_label=Iron.label(15,Iron.BRASS,true)
	name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_outline(name_label,2)
	content.add_child(name_label)
	subtitle=Iron.label(21,Iron.TEXT)
	subtitle.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	subtitle.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_outline(subtitle,4)
	content.add_child(subtitle)
	choice_scroll=ScrollContainer.new()
	choice_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	choice_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	choice_scroll.follow_focus=true
	choice_scroll.mouse_filter=Control.MOUSE_FILTER_PASS
	content.add_child(choice_scroll)
	choices=VBoxContainer.new()
	choices.add_theme_constant_override("separation",4)
	choices.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	choice_scroll.add_child(choices)
	hint=Iron.label(13,Color("#dfd9cf"))
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_outline(hint,3)
	content.add_child(hint)
	resized.connect(_layout)
	hide()

func _outline(label:Label,thickness:int)->void:
	label.add_theme_constant_override("outline_size",thickness)
	label.add_theme_color_override("font_outline_color",Color("#11100f"))

func _layout()->void:
	if not is_instance_valid(content):return
	var width:=minf(size.x-54.0,920.0 if not choice_scroll.visible else 760.0)
	content.offset_left=-width*.5
	content.offset_right=width*.5
	content.offset_bottom=-26.0
	content.offset_top=-147.0 if not choice_scroll.visible else -minf(254.0,52.0+float(buttons.size())*38.0)
	choice_scroll.custom_minimum_size.y=minf(size.y*.32, maxf(34.0,float(buttons.size())*38.0)) if choice_scroll.visible else 0.0
	shade.offset_top=-minf(size.y*.48,content.size.y+70.0) if choice_scroll.visible else -minf(size.y*.35,190.0)
	var opacity:float=clampf(float(prefs.subtitle_opacity),.45,1.0)
	gradient.colors=PackedColorArray([Color(0,0,0,0),Color(.026,.023,.019,opacity*.38),Color(.026,.023,.019,opacity*.92)])
	subtitle.add_theme_font_size_override("font_size",int(prefs.subtitle_size))

func show_line(who:String,body:String,automatic:bool,is_hero:bool)->void:
	show()
	choice_scroll.hide()
	subtitle.show()
	name_label.text=who
	name_label.add_theme_color_override("font_color",Iron.BRASS)
	subtitle.text=body
	hint.text=("ПРОБЕЛ" if prefs.dialogue_advance_key==KEY_SPACE else OS.get_keycode_string(prefs.dialogue_advance_key).to_upper())+" — "+("пропустить" if automatic else "продолжить")+"  ·  ESC — уйти"
	set_deferred("mouse_filter",Control.MOUSE_FILTER_IGNORE)
	_layout()

func show_choices(labels:Array)->void:
	show()
	subtitle.hide()
	name_label.text="Наёмник  ·  Что ответить?"
	for old in buttons:
		choices.remove_child(old)
		old.queue_free()
	buttons.clear()
	for i in range(labels.size()):
		var b:=Button.new()
		b.text=str(i+1)+"  "+str(labels[i])
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y=34
		b.add_theme_font_size_override("font_size",17)
		b.add_theme_color_override("font_color",Iron.TEXT)
		b.add_theme_color_override("font_hover_color",Iron.TEXT)
		b.add_theme_color_override("font_pressed_color",Iron.TEXT)
		var clear:=Iron.flat(Color.TRANSPARENT,Color.TRANSPARENT,0,5.0)
		var active:=Iron.flat(Color(.16,.13,.09,.38),Iron.BRASS,0,5.0)
		active.border_width_left=2
		b.add_theme_stylebox_override("normal",clear)
		b.add_theme_stylebox_override("hover",active)
		b.add_theme_stylebox_override("focus",active)
		b.add_theme_stylebox_override("pressed",active)
		b.pressed.connect(func():choice_pressed.emit(i))
		b.mouse_entered.connect(func():choice_hovered.emit(i))
		b.focus_entered.connect(func():choice_hovered.emit(i))
		choices.add_child(b)
		buttons.append(b)
	choice_scroll.show()
	hint.text="W/S — выбор  ·  ENTER — ответ  ·  1–9 — быстрый выбор  ·  ESC — уйти"
	selected=-1
	_layout()
	select(0)

func select(index:int)->void:
	if buttons.is_empty() or not choice_scroll.visible:return
	index=clampi(index,0,buttons.size()-1)
	if selected==index and buttons[index].has_focus():return
	selected=index
	if not buttons[index].has_focus():buttons[index].grab_focus()
	for i in range(buttons.size()):
		buttons[i].add_theme_color_override("font_color",Iron.BRASS if i==index else Iron.TEXT)

func hide_dialogue()->void:
	hide()
	choice_scroll.hide()
	subtitle.hide()
	selected=-1
