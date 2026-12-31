extends Node3D
## CC0 recordings; one spatial player per hearth, one shared footstep voice,
## outside low-pass and room reverb. No actor speech simulated as ambience.
const BASE := "res://assets/interiors/audio/"
const Surface=preload("res://physics/surface_physics.gd")
var wind: AudioStreamPlayer
var bird: AudioStreamPlayer
var foot: AudioStreamPlayer3D
var fires:Array[AudioStreamPlayer3D]=[]
var room_reverb:AudioEffectReverb
var exterior_filter:AudioEffectLowPassFilter
var step_bank:Dictionary={}
var distance_accum:=0.
var previous_pos:=Vector3.ZERO
var position_valid:=false
var bird_timer:=12.
var step_events:=0
var rng:=RandomNumberGenerator.new()
var indoors_mix:=0.
var current_room: StringName=&"exterior"

func create_bus(bus_name:String)->int:
	var index:=AudioServer.get_bus_index(bus_name)
	if index<0:
		AudioServer.add_bus()
		index=AudioServer.bus_count-1
		AudioServer.set_bus_name(index,bus_name)
	return index

func loop_stream(path:String)->AudioStreamOggVorbis:
	var s:=load(BASE+path) as AudioStreamOggVorbis
	var copy:=s.duplicate() as AudioStreamOggVorbis
	copy.loop=true
	return copy

func _ready()->void:
	rng.seed=314159
	var room_bus:=create_bus("ValdenburgRoom")
	if AudioServer.get_bus_effect_count(room_bus)==0:
		room_reverb=AudioEffectReverb.new()
		room_reverb.room_size=.42
		room_reverb.damping=.6
		room_reverb.wet=.18
		room_reverb.dry=1.
		AudioServer.add_bus_effect(room_bus,room_reverb)
	else:room_reverb=AudioServer.get_bus_effect(room_bus,0) as AudioEffectReverb
	var exterior_bus:=create_bus("ValdenburgOutside")
	if AudioServer.get_bus_effect_count(exterior_bus)==0:
		exterior_filter=AudioEffectLowPassFilter.new()
		exterior_filter.cutoff_hz=14500.
		AudioServer.add_bus_effect(exterior_bus,exterior_filter)
	else:exterior_filter=AudioServer.get_bus_effect(exterior_bus,0) as AudioEffectLowPassFilter
	wind=AudioStreamPlayer.new()
	wind.name="WeatherWind"
	wind.stream=loop_stream("wind_loop.ogg")
	wind.volume_db=-38.
	wind.bus="ValdenburgOutside"
	add_child(wind)
	wind.play()
	bird=AudioStreamPlayer.new()
	bird.stream=load(BASE+"chaffinch.ogg")
	bird.volume_db=-30.
	bird.bus="ValdenburgOutside"
	add_child(bird)
	foot=AudioStreamPlayer3D.new()
	foot.unit_size=3.
	foot.max_distance=12.
	foot.volume_db=-15.
	add_child(foot)
	for entry in {"wood":["wood01.ogg","wood02.ogg","wood03.ogg"],"stone":["stone01.ogg"],"earth":["gravel.ogg"],"mud":["mud02.ogg"]}:
		var list:Array[AudioStream]=[]
		for file in {"wood":["wood01.ogg","wood02.ogg","wood03.ogg"],"stone":["stone01.ogg"],"earth":["gravel.ogg"],"mud":["mud02.ogg"]}[entry]:
			list.append(load(BASE+file) as AudioStream)
		step_bank[entry]=list

func add_hearth(at:Vector3)->void:
	var emitter:=AudioStreamPlayer3D.new()
	emitter.stream=loop_stream("fire_loop.ogg")
	emitter.unit_size=2.8
	emitter.max_distance=14.0
	emitter.volume_db=-18.0
	emitter.bus="ValdenburgRoom"
	add_child(emitter)
	emitter.global_position=at
	emitter.play()
	fires.append(emitter)

func sample_zone(zone:StringName,dt:float)->void:
	current_room=zone
	var inside:=zone!=&"exterior"
	indoors_mix=move_toward(indoors_mix,.35 if zone==&"forge" else (1. if inside else 0.),dt*2.7)
	exterior_filter.cutoff_hz=lerpf(13500.,1100.,indoors_mix)
	var stone:=zone==&"merchant" or zone==&"warehouse" or zone==&"church" or zone==&"rathaus"
	var small:=zone==&"cottage" or zone==&"noblemanor" or zone==&"forge"
	room_reverb.room_size=lerpf(room_reverb.room_size,.84 if zone==&"church" else (.63 if stone else (.28 if small else .42)),minf(1.,dt*4.))
	room_reverb.damping=.43 if stone else .70
	room_reverb.wet=(.27 if stone else .14)*indoors_mix
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("ValdenburgOutside"),lerpf(0.,-13.,indoors_mix))

func tick(dt:float,zone:StringName,body:CharacterBody3D,weather:float,hour:float,crouch:bool)->void:
	if not is_instance_valid(foot):return
	sample_zone(zone,dt)
	wind.volume_db=lerpf(-42.,-29.,clampf(weather,0.,1.))
	bird_timer-=dt
	if bird_timer<=0.:
		bird_timer=rng.randf_range(19.,48.)
		if hour>5.5 and hour<19.3 and weather<.78:
			bird.pitch_scale=rng.randf_range(.95,1.06)
			bird.play()
	for emitter in fires:
		emitter.stream_paused=emitter.global_position.distance_squared_to(body.global_position)>225.
	var at:=body.global_position
	if not position_valid:
		position_valid=true
		previous_pos=at
		return
	var travelled:=Vector2(at.x-previous_pos.x,at.z-previous_pos.z).length()
	previous_pos=at
	if not body.is_on_floor() or travelled>.5:
		distance_accum=0.
		return
	if travelled<.001:return
	distance_accum+=travelled
	var speed:=travelled/maxf(dt,.001)
	var spacing:=.33 if crouch else clampf(.43+speed*.08,.48,.80)
	if distance_accum<spacing:return
	distance_accum=fmod(distance_accum,spacing)
	var host:=get_parent() as Node3D
	var local:=host.to_local(at) if is_instance_valid(host) else at
	var tag:=str(Surface.profile(zone,local,weather).material)
	var key:="earth" if tag=="grass" else tag
	if not step_bank.has(key):key="earth"
	var clips:Array=step_bank[key]
	foot.stream=clips[rng.randi_range(0,clips.size()-1)]
	foot.pitch_scale=rng.randf_range(.92,1.08)
	foot.bus="ValdenburgRoom" if zone!=&"exterior" else "Master"
	foot.global_position=at+Vector3.UP*.1
	foot.volume_db=-20. if crouch else -13.
	foot.play()
	step_events+=1

## Stop mixer playback and drop resource references on real scene teardown.
## Keep shared buses/effects: a subsequent game scene reuses them.
func _exit_tree()->void:
	for emitter in fires:
		if is_instance_valid(emitter):
			emitter.stop()
			emitter.stream=null
	fires.clear()
	for player in [wind,bird,foot]:
		if is_instance_valid(player):
			player.stop()
			player.stream=null
	step_bank.clear()
