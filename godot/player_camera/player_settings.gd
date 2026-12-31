extends RefCounted
const PATH := "user://player_controls.cfg"
const PREFIX := "player_"
const DEFAULT_KEYS := {
	"move_left":KEY_A,"move_right":KEY_D,"move_forward":KEY_W,"move_backward":KEY_S,
	"sprint":KEY_SHIFT,"crouch":KEY_CTRL,"slow":KEY_Z,"walk":KEY_X,"brisk":KEY_C,
	"interact":KEY_E,"inspect":KEY_F,"drop_item":KEY_R,"perspective":KEY_V,"shoulder":KEY_Q,"inventory":KEY_I,
	"map":KEY_M,"journal":KEY_J,"pause":KEY_ESCAPE
}
const ALIASES := {"move_left":[KEY_LEFT],"move_right":[KEY_RIGHT],"move_forward":[KEY_UP],"move_backward":[KEY_DOWN],"slow":[KEY_ALT],"inventory":[KEY_TAB]}
const BUTTONS := {
	"sprint":JOY_BUTTON_LEFT_STICK,"crouch":JOY_BUTTON_X,"slow":JOY_BUTTON_LEFT_SHOULDER,
	"walk":JOY_BUTTON_DPAD_DOWN,"brisk":JOY_BUTTON_DPAD_UP,"interact":JOY_BUTTON_A,
	"inspect":JOY_BUTTON_B,"drop_item":JOY_BUTTON_BACK,"perspective":JOY_BUTTON_RIGHT_STICK,"shoulder":JOY_BUTTON_RIGHT_SHOULDER,"inventory":JOY_BUTTON_Y,
	"map":JOY_BUTTON_DPAD_LEFT,"journal":JOY_BUTTON_DPAD_RIGHT,"pause":JOY_BUTTON_START
}
const AXES := {"move_left":[JOY_AXIS_LEFT_X,-1.0],"move_right":[JOY_AXIS_LEFT_X,1.0],"move_forward":[JOY_AXIS_LEFT_Y,-1.0],"move_backward":[JOY_AXIS_LEFT_Y,1.0]}
const RESERVED := [KEY_F11,KEY_H,KEY_F3]
const LABELS:Dictionary={"move_left":"Влево","move_right":"Вправо","move_forward":"Вперёд","move_backward":"Назад","sprint":"Спринт","crouch":"Присесть","slow":"Медленный шаг","walk":"Обычная ходьба","brisk":"Быстрый шаг","interact":"Взаимодействие","inspect":"Рассмотреть / содержимое","drop_item":"Отпустить предмет","perspective":"Первое / третье лицо","shoulder":"Сменить плечо","inventory":"Снаряжение","map":"Карта","journal":"Журнал","pause":"Пауза"}
var mouse_x:=.0024
var mouse_y:=.0024
var invert_x:=false
var invert_y:=false
var fp_fov:=72.0
var tp_fov:=66.0
var distance:=3.2
var height:=1.55
var shoulder:=1
var smoothing:=12.0
var bob:=true
var shake:=true
var dynamic_fov:=true
var auto_correction:=true
var gamepad_x:=2.2
var gamepad_y:=1.7
var deadzone:=.23
var transition_seconds:=.3
var keys:Dictionary=DEFAULT_KEYS.duplicate()

static func _logical(name:String)->String:
	return name.trim_prefix(PREFIX)
static func action(name:String)->StringName:
	return StringName(PREFIX+_logical(name))
static func _safe_key(key:int)->bool:
	return key>0 and not OS.get_keycode_string(key).is_empty() and key not in RESERVED
static func _unique(bindings:Dictionary)->bool:
	var used:Dictionary={}
	for name in DEFAULT_KEYS:
		var code:int=int(bindings.get(name,DEFAULT_KEYS[name]))
		if not _safe_key(code):return false
		var family:Array=[code]
		family.append_array(ALIASES.get(name,[]))
		for k in family:
			if used.has(k) and used[k]!=name:return false
			used[k]=name
	return true
static func _num(c:ConfigFile,key:String,fallback:float,lo:float,hi:float)->float:
	var v:Variant=c.get_value("camera",key,fallback)
	if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(v)):return fallback
	return clampf(float(v),lo,hi)
static func _flag(c:ConfigFile,key:String,fallback:bool)->bool:
	var v:Variant=c.get_value("camera",key,fallback)
	return bool(v) if typeof(v)==TYPE_BOOL else fallback

func load_values(path:String=PATH)->Error:
	var c:=ConfigFile.new()
	var result:=c.load(path)
	mouse_x=_num(c,"mouse_x",.0024,.0004,.008)
	mouse_y=_num(c,"mouse_y",.0024,.0004,.008)
	invert_x=_flag(c,"invert_x",false)
	invert_y=_flag(c,"invert_y",false)
	fp_fov=_num(c,"fp_fov",72.,55.,100.)
	tp_fov=_num(c,"tp_fov",66.,45.,95.)
	distance=_num(c,"distance",3.2,1.15,5.25)
	height=_num(c,"height",1.55,1.2,2.0)
	shoulder=-1 if _num(c,"shoulder",1.,-1.,1.)<0. else 1
	smoothing=_num(c,"smoothing",12.,2.,30.)
	bob=_flag(c,"bob",true)
	shake=_flag(c,"shake",true)
	dynamic_fov=_flag(c,"dynamic_fov",true)
	auto_correction=_flag(c,"auto_correction",true)
	gamepad_x=_num(c,"gamepad_x",2.2,.3,5.0)
	gamepad_y=_num(c,"gamepad_y",1.7,.3,5.0)
	deadzone=_num(c,"deadzone",.23,.05,.6)
	transition_seconds=_num(c,"transition_seconds",.3,.20,.40)
	var candidate:Dictionary=DEFAULT_KEYS.duplicate()
	var reserved_f3_actions:Array[String]=[]
	for name in DEFAULT_KEYS:
		var val:Variant=c.get_value("keys",name,DEFAULT_KEYS[name])
		if typeof(val)==TYPE_INT and _safe_key(int(val)):candidate[name]=int(val)
		elif typeof(val)==TYPE_INT and int(val)==KEY_F3:reserved_f3_actions.append(name)
	# Preserve all unrelated valid custom bindings when migrating old F3.
	for name in reserved_f3_actions:
		for code in [DEFAULT_KEYS[name],KEY_G,KEY_T,KEY_Y,KEY_U,KEY_B,KEY_N,KEY_P,KEY_O,KEY_Z]:
			candidate[name]=code
			if _unique(candidate):break
	# Old configs may already assign F to a different action; preserve every
	# existing binding and give the new inspect action an available key.
	var inspect_options:Array=[candidate.inspect] if c.has_section_key("keys","inspect") else [KEY_F,KEY_G,KEY_T,KEY_Y,KEY_U,KEY_B,KEY_N,KEY_P]
	var drop_options:Array=[candidate.drop_item] if c.has_section_key("keys","drop_item") else [KEY_R,KEY_G,KEY_T,KEY_Y,KEY_U,KEY_B,KEY_N,KEY_P]
	var found:=false
	for a in inspect_options:
		for b in drop_options:
			candidate.inspect=a;candidate.drop_item=b
			if _unique(candidate):found=true;break
		if found:break
	keys=candidate if _unique(candidate) else DEFAULT_KEYS.duplicate()
	return result

func save_values(path:String=PATH)->Error:
	var c:=ConfigFile.new()
	for name in ["mouse_x","mouse_y","invert_x","invert_y","fp_fov","tp_fov","distance","height","shoulder","smoothing","bob","shake","dynamic_fov","auto_correction","gamepad_x","gamepad_y","deadzone","transition_seconds"]:
		c.set_value("camera",name,get(name))
	for name in DEFAULT_KEYS:c.set_value("keys",name,int(keys.get(name,DEFAULT_KEYS[name])))
	return c.save(path)

static func _add_key(id:StringName,code:int)->void:
	var e:=InputEventKey.new()
	e.physical_keycode=code
	if not InputMap.action_has_event(id,e):InputMap.action_add_event(id,e)

func install_actions()->void:
	for name in DEFAULT_KEYS:
		var id:=action(name)
		if not InputMap.has_action(id):InputMap.add_action(id,deadzone)
		else:InputMap.action_erase_events(id)
		InputMap.action_set_deadzone(id,deadzone)
		_add_key(id,get_key(name))
		for code in ALIASES.get(name,[]):_add_key(id,int(code))
		if BUTTONS.has(name):
			var button:=InputEventJoypadButton.new()
			button.button_index=BUTTONS[name]
			button.device=-1
			InputMap.action_add_event(id,button)
		if AXES.has(name):
			var axis:=InputEventJoypadMotion.new()
			axis.axis=AXES[name][0]
			axis.axis_value=AXES[name][1]
			axis.device=-1
			InputMap.action_add_event(id,axis)

func get_key(name:String)->int:
	return int(keys.get(_logical(name),0))
func mapped_key(name:String)->int:
	return get_key(name)
func set_key(name:String,key:int)->bool:
	var short:=_logical(name)
	if not DEFAULT_KEYS.has(short) or not _safe_key(key):return false
	var candidate:=keys.duplicate()
	candidate[short]=key
	if not _unique(candidate):return false
	var old:=get_key(short)
	if old==key:return true
	keys=candidate
	var id:=action(short)
	if InputMap.has_action(id):
		if old not in ALIASES.get(short,[]):
			for event in InputMap.action_get_events(id):
				if event is InputEventKey and event.physical_keycode==old:InputMap.action_erase_event(id,event)
		_add_key(id,key)
	return true
