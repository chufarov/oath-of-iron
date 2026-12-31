extends Node
## A short, quiet wooden contact recorded by TinyWorlds (CC0; see
## assets/interiors/audio/LICENSES.md). No electronic menu beeps.
const PATH:="user://ui_audio.cfg"
const CLIP:=preload("res://assets/interiors/audio/wood02.ogg")
var player:AudioStreamPlayer
var level:=0.7
func _ready()->void:
	var cfg:=ConfigFile.new()
	if cfg.load(PATH)==OK:level=clampf(float(cfg.get_value("sound","interface",.7)),0.,1.)
	var index:=AudioServer.get_bus_index("Interface")
	if index<0:
		AudioServer.add_bus()
		index=AudioServer.bus_count-1
		AudioServer.set_bus_name(index,"Interface")
		AudioServer.set_bus_send(index,"Master")
	player=AudioStreamPlayer.new()
	player.stream=CLIP
	player.bus=&"Interface"
	player.volume_db=-17.
	add_child(player)
	_apply()
	get_tree().node_added.connect(_on_node)
func _on_node(node:Node)->void:
	if node is BaseButton and not node.pressed.is_connected(_play):
		node.pressed.connect(_play)
func _play()->void:
	if level>0.0 and DisplayServer.get_name()!="headless":
		player.pitch_scale=1.05
		player.play()
func _apply()->void:
	var index:=AudioServer.get_bus_index("Interface")
	if index>=0:AudioServer.set_bus_volume_db(index,linear_to_db(maxf(level,.0001)))
func set_level(value:float)->void:
	level=clampf(value,0.,1.)
	_apply()
	var cfg:=ConfigFile.new()
	cfg.set_value("sound","interface",level)
	cfg.save(PATH)
