extends RefCounted

const BG := Color("#111210")
const PANEL := Color("#22231f")
const TEXT := Color("#e8e2d4")
const BRASS := Color("#b49a67")
const DANGER := Color("#792d30")
const STAMINA := Color("#647354")
const MUTED := Color("#989489")
const RULE := Color("#59574b")
const SANS := preload("res://ui/fonts/NotoSans-Regular.ttf")
const SERIF := preload("res://ui/fonts/NotoSerif-Regular.ttf")
static func flat(fill:Color, border:=Color.TRANSPARENT, width:=0, padding:=12.0)->StyleBoxFlat:
	var s:=StyleBoxFlat.new()
	s.bg_color=fill
	s.border_color=border
	s.set_border_width_all(width)
	s.content_margin_left=padding
	s.content_margin_right=padding
	s.content_margin_top=padding
	s.content_margin_bottom=padding
	return s

static func build()->Theme:
	var t:=Theme.new()
	t.default_font=SANS
	t.default_font_size=18
	for kind in ["Button","OptionButton","CheckButton","CheckBox","MenuButton"]:
		var normal:=flat(Color(0.0,0.0,0.0,0.10),Color.TRANSPARENT,0,9)
		var hover:=flat(Color("#37362dcc"),BRASS,0,9)
		hover.border_width_left=2
		var pressed:=flat(Color("#3c382b"),BRASS,0,9)
		pressed.border_width_left=2
		var focus:=flat(Color.TRANSPARENT,BRASS,1,9)
		focus.draw_center=false
		t.set_stylebox("normal",kind,normal)
		t.set_stylebox("hover",kind,hover)
		t.set_stylebox("pressed",kind,pressed)
		t.set_stylebox("focus",kind,focus)
		t.set_stylebox("disabled",kind,flat(Color("#18191780"),Color.TRANSPARENT,0,9))
		t.set_color("font_color",kind,TEXT)
		t.set_color("font_hover_color",kind,TEXT)
		t.set_color("font_pressed_color",kind,BRASS)
		t.set_color("font_focus_color",kind,TEXT)
		t.set_color("font_disabled_color",kind,MUTED)
		t.set_constant("h_separation",kind,12)
	t.set_color("font_color","Label",TEXT)
	t.set_color("font_color","RichTextLabel",TEXT)
	t.set_color("default_color","RichTextLabel",TEXT)
	t.set_stylebox("panel","PanelContainer",flat(Color("#22231fef"),RULE,1,18))
	t.set_stylebox("panel","Panel",flat(Color("#22231fef"),RULE,1,18))
	t.set_stylebox("panel","PopupMenu",flat(PANEL,RULE,1,8))
	t.set_stylebox("hover","PopupMenu",flat(Color("#3c382b"),BRASS,0,8))
	t.set_color("font_color","PopupMenu",TEXT)
	t.set_color("font_hover_color","PopupMenu",TEXT)
	t.set_stylebox("background","ProgressBar",flat(Color("#111210c0"),RULE,1,0))
	t.set_stylebox("fill","ProgressBar",flat(BRASS,Color.TRANSPARENT,0,0))
	t.set_stylebox("scroll","VScrollBar",flat(Color("#171813b0"),Color.TRANSPARENT,0,3))
	t.set_stylebox("grabber","VScrollBar",flat(RULE,Color.TRANSPARENT,0,3))
	t.set_stylebox("grabber_highlight","VScrollBar",flat(BRASS,Color.TRANSPARENT,0,3))
	t.set_constant("separation","VBoxContainer",10)
	t.set_constant("separation","HBoxContainer",12)
	var sep:=StyleBoxLine.new()
	sep.color=RULE
	sep.thickness=1
	t.set_stylebox("separator","HSeparator",sep)
	return t

static func label(size:int, color:Color=TEXT, heading:=false)->Label:
	var n:=Label.new()
	n.add_theme_font_override("font",SERIF if heading else SANS)
	n.add_theme_font_size_override("font_size",size)
	n.add_theme_color_override("font_color",color)
	return n
static func line()->HSeparator:
	return HSeparator.new()

static func button(caption:String, on_press:Callable)->Button:
	var b:=Button.new()
	b.text=caption
	b.alignment=HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y=36
	b.pressed.connect(on_press)
	return b

static func fade_in(node:Control, reduced:=false, duration:=0.22)->void:
	if reduced:
		node.modulate.a=1.0
		return
	node.modulate.a=0.0
	node.create_tween().tween_property(node,"modulate:a",1.0,duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
