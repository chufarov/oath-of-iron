extends VBoxContainer

const Iron:=preload("res://ui/core/iron_theme.gd")
var current_message:=""
var count:=0
var timer:Timer
var caption:Label
var message:Label
var reduced_motion:=false

func _ready()->void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	caption=Iron.label(13,Iron.BRASS)
	caption.text="ЛЕТОПИСЬ"
	message=Iron.label(18,Iron.TEXT)
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	for n in [caption,message]:
		n.add_theme_color_override("font_shadow_color",Color("#111210"))
		n.add_theme_constant_override("shadow_offset_x",1)
		n.add_theme_constant_override("shadow_offset_y",2)
		n.add_theme_constant_override("outline_size",3)
		n.add_theme_color_override("font_outline_color",Color("#111210"))
	add_child(caption)
	add_child(message)
	timer=Timer.new()
	timer.one_shot=true
	timer.timeout.connect(hide)
	add_child(timer)
	hide()

func announce(body:String,kind:="НОВОЕ ПОРУЧЕНИЕ")->void:
	if current_message==body and visible:count+=1
	else:count=1
	current_message=body
	caption.text=kind
	message.text=body+(" ×%d"%count if count>1 else "")
	show()
	Iron.fade_in(self,reduced_motion,.2)
	timer.start(4.5)
