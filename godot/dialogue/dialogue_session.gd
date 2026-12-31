extends RefCounted
## Each displayed beat is independent of quest conditions/actions. A choice
## invokes the ORIGINAL story callback only after the hero beat has finished.
const Catalog:=preload("res://dialogue/dialogue_catalog.gd")
const CameraDirector:=preload("res://dialogue/dialogue_camera.gd")
const Animator:=preload("res://dialogue/dialogue_animation.gd")
const DialogueUI:=preload("res://dialogue/dialogue_ui.gd")
var game:Node3D
var actor:Node3D
var view:Control
var camera_director=CameraDirector.new()
var animation=Animator.new()
var has_camera:=false
var active:=false
var phase:="idle"
var who:=""
var heading:=""
var beats:Array[Dictionary]=[]
var beat_index:=0
var options:Array=[]
var option_index:=0
var remainder:=0.0
var input_lock:=0.0
var pending:Callable
var pending_choice:=""
var voice:AudioStreamPlayer3D
var auto_mode:=true
var current_beat:Dictionary={}
var hero_speaking:=false
var original_heading:=0.0

func setup(owner:Node3D,root:Control)->void:
	game=owner
	view=DialogueUI.new()
	view.name="CinematicDialogue"
	root.add_child(view)
	view.setup(game.prefs)
	view.choice_pressed.connect(choose)
	view.choice_hovered.connect(_hover)
	voice=AudioStreamPlayer3D.new()
	voice.name="DialogueVoice"
	voice.max_distance=18.0
	voice.volume_db=-3.0
	game.add_child(voice)

func start(other:Node3D,name_:String,heading_:String,body:String,rows:Array,cinematic:bool)->void:
	# Restart a connected conversation without returning to the gameplay camera.
	if active and (not is_instance_valid(actor) or actor!=other):end()
	if not active:
		actor=other
		original_heading=game.hero_model.rotation.y
		active=true
		has_camera=cinematic and bool(camera_director.begin(game,actor))
		if has_camera and is_instance_valid(game.hero_controller):
			game.hero_controller.set_first_person(false)
		animation.begin(game,actor)
	who=name_
	heading=heading_
	options=rows.duplicate()
	beats=[]
	for b in Catalog.npc_beats(who,heading,body):
		if b is Dictionary and not str(b.get("text","")).strip_edges().is_empty():beats.append(b)
	if beats.is_empty():beats.append({"speaker":"npc","text":body,"emotion":"calm","gesture":"talk","camera_preset":"auto","voice_file":""})
	beat_index=0
	option_index=0
	pending=Callable()
	pending_choice=""
	auto_mode=bool(game.prefs.dialogue_auto)
	_show_beat(beats[0],false)

func _show_beat(beat:Dictionary,is_hero:bool)->void:
	hero_speaking=is_hero
	phase="hero" if is_hero else "npc"
	current_beat=beat.duplicate(true)
	var body:=str(beat.get("text","")).strip_edges()
	var emotion:=str(beat.get("emotion","calm"))
	var gesture:=str(beat.get("gesture","talk"))
	var preset:=str(beat.get("camera_preset","auto"))
	# Content is either subtitled (timed by reading length) or synchronized
	# to that utterance's own authored voice asset. No fake phoneme track.
	var provided:=float(beat.get("duration",0.0))
	remainder=provided if provided>0.0 else clampf(1.10+float(body.length())/19.0,1.9,7.0)
	voice.stop()
	var path:=str(beat.get("voice_file",""))
	if not path.is_empty() and ResourceLoader.exists(path,"AudioStream"):
		var stream:=load(path) as AudioStream
		if stream:
			voice.stream=stream
			voice.play()
			remainder=maxf(remainder,stream.get_length())
	animation.set_speaker(is_hero,emotion,gesture)
	if has_camera:camera_director.set_speaker(is_hero,emotion,preset)
	view.show_line("Наёмник" if is_hero else who,body,auto_mode,is_hero)
	Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	input_lock=.18

func _show_choices()->void:
	voice.stop()
	if options.is_empty():
		game.resume()
		return
	phase="choices"
	hero_speaking=false
	animation.set_speaker(false,"thoughtful","idle")
	# Stay on a listening NPC while selecting. Hero gets his own shot on answer.
	option_index=0
	var labels:Array=[]
	for row in options:labels.append(str(row[0]))
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	view.show_choices(labels)
	input_lock=.20

func _hover(index:int)->void:
	if active and phase=="choices":
		option_index=index
		view.select(index)

func choose(index:int)->void:
	if not active or phase!="choices" or input_lock>0.0 or index<0 or index>=options.size():return
	var row:Array=options[index]
	pending=row[1] as Callable
	option_index=index
	pending_choice=str(row[0])
	var beat:Dictionary=Catalog.hero_beat(who,heading,str(row[0]))
	_show_beat(beat,true)

func advance()->void:
	if not active or input_lock>0.0 or phase=="choices":return
	if phase=="npc":
		if beat_index+1<beats.size():
			beat_index+=1
			_show_beat(beats[beat_index],false)
		else:_show_choices()
	elif phase=="hero":
		# Exactly once, after the visible hero reply; callbacks may start another
		# dialogue node or resume the game. Never fire a choice while skipping.
		var action:Callable=pending
		var committed_choice:=pending_choice
		pending=Callable()
		pending_choice=""
		if not committed_choice.is_empty():game.record_dialogue_choice(who,heading,committed_choice)
		phase="transition"
		voice.stop()
		if action.is_valid():action.call()
		else:game.resume()
		if active and phase=="transition":game.resume()

func handle_input(e:InputEvent)->bool:
	if not active:return false
	if e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode==game.prefs.dialogue_advance_key:advance();return true
		match e.physical_keycode:
			KEY_ESCAPE:game.resume();return true
			KEY_W,KEY_UP:
				if phase=="choices":option_index=posmod(option_index-1,options.size());view.select(option_index)
				return true
			KEY_S,KEY_DOWN:
				if phase=="choices":option_index=posmod(option_index+1,options.size());view.select(option_index)
				return true
			KEY_ENTER,KEY_KP_ENTER:
				if phase=="choices":choose(option_index)
				return true
		if e.physical_keycode>=KEY_1 and e.physical_keycode<=KEY_9:
			if phase=="choices":choose(int(e.physical_keycode-KEY_1))
			return true
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_A:
				if phase=="choices":choose(option_index)
				else:advance()
				return true
			JOY_BUTTON_B,JOY_BUTTON_START:game.resume();return true
			JOY_BUTTON_DPAD_UP:
				if phase=="choices":option_index=posmod(option_index-1,options.size());view.select(option_index)
				return true
			JOY_BUTTON_DPAD_DOWN:
				if phase=="choices":option_index=posmod(option_index+1,options.size());view.select(option_index)
				return true
	return false

func tick(dt:float)->void:
	if not active:return
	if not is_instance_valid(actor):game.resume();return
	input_lock=maxf(0.0,input_lock-dt)
	if phase in ["npc","hero"]:
		remainder-=dt
		if auto_mode and remainder<=0.0 and input_lock<=0.0:advance()
	if not active:return
	if voice.playing:
		if hero_speaking:voice.global_position=game.hero_eye()
		elif actor.has_meta("head"):voice.global_position=(actor.get_meta("head") as Node3D).global_position
		else:voice.global_position=actor.global_position+Vector3.UP*1.55

func tick_camera(dt:float)->void:
	if active:animation.tick(dt)
	if active and has_camera:
		camera_director.tick(dt)
		if not camera_director.active:
			has_camera=false
			game._set_camera_mode(game.third)

func is_actor_speaking(other:Node3D)->bool:
	return active and actor==other and phase=="npc"

func end()->void:
	if not active:return
	active=false
	phase="idle"
	pending=Callable()
	pending_choice=""
	voice.stop()
	view.hide_dialogue()
	animation.end()
	game.hero_model.rotation.y=original_heading
	if has_camera:camera_director.end()
	has_camera=false
	actor=null
