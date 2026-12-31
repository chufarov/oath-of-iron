extends Control
signal close_requested
const Iron=preload("res://ui/core/iron_theme.gd")
var preview:SubViewport
var holder:Node3D
var camera:Camera3D
var distance:=1.0
var base_distance:=1.0
var drag_active:=false
var turn_y:=0.0
var tilt_x:=0.0
var opened:=false
var title_label:Label
var details_label:Label
var close_button:Button

func _ready()->void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_STOP
	var dim:=ColorRect.new()
	dim.color=Color("#111210ee")
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin:=MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+side,26)
	var column:=VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	margin.add_child(column)
	var brow:=Iron.label(13,Iron.BRASS)
	brow.text="ОСМОТР ПРЕДМЕТА"
	column.add_child(brow)
	title_label=Iron.label(30,Iron.TEXT,true)
	column.add_child(title_label)
	column.add_child(Iron.line())
	var frame:=SubViewportContainer.new()
	frame.stretch=true
	frame.mouse_filter=Control.MOUSE_FILTER_STOP
	frame.size_flags_vertical=Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size=Vector2(240,200)
	column.add_child(frame)
	preview=SubViewport.new()
	preview.own_world_3d=true
	preview.transparent_bg=false
	preview.render_target_update_mode=SubViewport.UPDATE_DISABLED
	frame.add_child(preview)
	var environment:=WorldEnvironment.new()
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("#191a17")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#e4dbc9")
	env.ambient_light_energy=.55
	environment.environment=env
	preview.add_child(environment)
	var key:=DirectionalLight3D.new()
	key.rotation_degrees=Vector3(-38,-40,0)
	key.light_color=Color("#fff0da")
	key.light_energy=1.2
	preview.add_child(key)
	var fill:=DirectionalLight3D.new()
	fill.rotation_degrees=Vector3(-23,137,0)
	fill.light_color=Color("#cfd8ec")
	fill.light_energy=.45
	preview.add_child(fill)
	holder=Node3D.new()
	preview.add_child(holder)
	camera=Camera3D.new()
	camera.fov=45.
	camera.near=.008
	camera.far=25.
	camera.current=true
	preview.add_child(camera)
	details_label=Iron.label(17,Iron.TEXT)
	details_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	column.add_child(details_label)
	var row:=HBoxContainer.new()
	column.add_child(row)
	var keys:=Iron.label(14,Iron.MUTED)
	keys.text="ЛКМ + мышь / стики — вращение · колесо — масштаб"
	keys.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	keys.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	row.add_child(keys)
	close_button=Iron.button("Вернуться",func():close_requested.emit())
	row.add_child(close_button)
	hide()

func open_asset(source:Node3D,label:String,details:String)->bool:
	if not is_instance_valid(source) or not is_instance_valid(holder):return false
	for node in holder.get_children():node.free()
	holder.rotation=Vector3.ZERO
	var meshes:Array[Node]=[]
	if source is MeshInstance3D:meshes.append(source)
	meshes.append_array(source.find_children("*","MeshInstance3D",true,false))
	var combined:=AABB()
	var has_bounds:=false
	var relative:=source.global_transform.affine_inverse()
	for original in meshes:
		var mi:=original as MeshInstance3D
		if mi.mesh==null or not mi.visible:continue
		var clone:=MeshInstance3D.new()
		clone.mesh=mi.mesh
		clone.material_override=mi.material_override
		for i in range(mi.mesh.get_surface_count()):
			var mat:=mi.get_surface_override_material(i)
			if mat!=null:clone.set_surface_override_material(i,mat)
		holder.add_child(clone)
		clone.transform=relative*mi.global_transform
		var a: AABB=clone.transform*clone.get_aabb()
		combined=combined.merge(a) if has_bounds else a
		has_bounds=true
	if not has_bounds:return false
	var center:=combined.get_center()
	for node in holder.get_children():(node as Node3D).position-=center
	var extent:=maxf(maxf(combined.size.x,combined.size.y),combined.size.z)
	base_distance=maxf(.16,extent*2.35)
	distance=base_distance
	turn_y=0.;tilt_x=0.
	opened=true
	title_label.text=label
	details_label.text=details
	preview.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE
	show()
	close_button.grab_focus()
	_update()
	return true

func is_open()->bool:return opened
func end()->void:
	opened=false
	drag_active=false
	hide()
	preview.render_target_update_mode=SubViewport.UPDATE_DISABLED
	for node in holder.get_children():node.free()

func _update()->void:
	holder.rotation=Vector3(tilt_x,turn_y,0)
	camera.position=Vector3(0,.04*base_distance,distance)
	camera.look_at(Vector3.ZERO)

func handle_input(e:InputEvent)->bool:
	if not opened:return false
	if e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_LEFT:
			drag_active=e.pressed
			return false # allow the actual close button
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			distance=clampf(distance*(.88 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.14),base_distance*.55,base_distance*2.4)
			_update()
			return true
	if e is InputEventMouseMotion and drag_active:
		turn_y=wrapf(turn_y+e.relative.x*.012,-PI,PI)
		tilt_x=clampf(tilt_x+e.relative.y*.012,-PI*.49,PI*.49)
		_update()
		return true
	if e is InputEventJoypadMotion:
		if absf(e.axis_value)>.25 and e.axis in [JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
			if e.axis==JOY_AXIS_RIGHT_X:turn_y=wrapf(turn_y+e.axis_value*.11,-PI,PI)
			else:tilt_x=clampf(tilt_x+e.axis_value*.09,-PI*.49,PI*.49)
			_update();return true
	if e is InputEventKey and e.pressed:
		if e.physical_keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
			if e.physical_keycode==KEY_LEFT:turn_y-=.15
			elif e.physical_keycode==KEY_RIGHT:turn_y+=.15
			elif e.physical_keycode==KEY_UP:tilt_x=clampf(tilt_x-.12,-PI*.49,PI*.49)
			else:tilt_x=clampf(tilt_x+.12,-PI*.49,PI*.49)
			_update();return true
	return false
