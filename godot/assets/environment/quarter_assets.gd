extends Node3D
## Static modular environment props, shared GLB scenes, distance LOD with
## hysteresis. Gameplay collision does not depend on visual LOD.
const ROOT := "res://assets/environment/"
var instances: Array[Dictionary] = []
var scenes: Dictionary = {}
var quality := 1
var clock := 0.0

func template(id: String, low: bool) -> PackedScene:
	var folder := "stalls/" if id == "MarketBooth" else "props/"
	if id in ["TrestleBench","FirewoodStack"]:low=false
	if id=="WillowBasket" and quality<=1:low=true
	var path := ROOT+folder+id+("_LOD1" if low else "")+".glb"
	if not ResourceLoader.exists(path,"PackedScene"):
		path=ROOT+folder+id+".glb"
	if not scenes.has(path):
		scenes[path]=load(path) as PackedScene
	return scenes[path]

func place(id: String, key: String, at: Vector3, heading: float=0.0, size: Vector3=Vector3.ONE, collide: Vector3=Vector3.ZERO, variant: int=0) -> Node3D:
	var holder:=Node3D.new()
	holder.name=key
	holder.set_meta("environment_asset",id)
	add_child(holder)
	holder.position=at
	holder.rotation.y=heading
	holder.scale=size
	var row: Dictionary={"node":holder,"id":id,"visual":null,"low":false,"variant":variant}
	replace_visual(row,quality==0 or (id=="WillowBasket" and quality<=1))
	instances.append(row)
	if collide!=Vector3.ZERO:
		var body:=StaticBody3D.new()
		var shape:=BoxShape3D.new()
		shape.size=collide
		var col:=CollisionShape3D.new()
		col.shape=shape
		col.position.y=collide.y*.5
		body.add_child(col)
		holder.add_child(body)
	return holder

func replace_visual(row: Dictionary, low: bool) -> void:
	var holder:=row.node as Node3D
	if is_instance_valid(row.visual) and row.id in ["TrestleBench","FirewoodStack"]:
		row.low=low
		for n in row.visual.find_children("*","MeshInstance3D",true,false):
			n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		return
	var packed:=template(row.id,low)
	if packed==null:
		push_error("Missing authored prop "+String(row.id))
		return
	if is_instance_valid(row.visual):
		(row.visual as Node3D).free()
	var view:=packed.instantiate() as Node3D
	holder.add_child(view)
	# Toggle static shadow only when the visual is near and high; ultra uses
	# the same geometry, avoiding shadow caster inflation from clutter.
	for n in view.find_children("*","MeshInstance3D",true,false):
		var mi:=n as MeshInstance3D
		mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if not low else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if row.id=="MarketBooth" and int(row.variant)==1:
			for surf in range(mi.mesh.get_surface_count()):
				var m:=mi.mesh.surface_get_material(surf) as StandardMaterial3D
				if m and "madder" in m.resource_name.to_lower():
					var tint:=m.duplicate() as StandardMaterial3D
					# Same physical weave but distinct subdued green/blue dye.
					# Stand-alone green texture is authored, not multiplying red.
					var green:=load(ROOT+"stalls/MarketBooth-green.jpg") as Texture2D
					if green: tint.albedo_texture=green
					mi.set_surface_override_material(surf,tint)
	row.visual=view
	row.low=low

func apply_quality(level: int) -> void:
	quality=clampi(level,0,3)
	if quality==0:
		for row in instances:
			if not row.low:replace_visual(row,true)

func tick(dt:float, camera:Vector3) -> void:
	clock+=dt
	if clock<.4:return
	clock=0.
	var limit:=13.0 if quality==1 else 19.0
	for row in instances:
		var d:float=(row.node as Node3D).global_position.distance_to(camera)
		var low:bool=quality==0 or (row.id=="WillowBasket" and quality<=1) or d>limit+(1.5 if not row.low else -1.5)
		if low!=row.low:replace_visual(row,low)
