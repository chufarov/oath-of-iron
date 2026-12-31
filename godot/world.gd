extends Node3D
const Folk = preload("res://folk.gd")
const InkWorld=preload("res://contracts/ink_world.gd")
var ink:=InkWorld.new()
const QuarterTerrain = preload("res://assets/environment/terrain/terrain.gd")
const QuarterVegetation = preload("res://assets/environment/vegetation/vegetation.gd")
const QuarterAssets = preload("res://assets/environment/quarter_assets.gd")
const InteriorRuntime = preload("res://assets/interiors/interior_runtime.gd")
const InteriorAudio = preload("res://assets/interiors/interior_audio.gd")
const COTTAGE_OPEN = "res://assets/interiors/cottage/CottageOpen.tscn"
const COTTAGE_ROOM = preload("res://assets/interiors/cottage/cottage_interior.gd")
const MERCHANT_OPEN = "res://assets/interiors/merchant/MerchantOpen.tscn"
const MERCHANT_ROOM = preload("res://assets/interiors/merchant/MerchantInterior.tscn")
var interior_runtime: Node3D
const InnDoor=preload("res://interaction/inn_door.gd")
var inn_door:=InnDoor.new()
var interactive_candles:Dictionary={}
var interior_audio: Node3D
var cottage_room: Node3D
var merchant_room: Node3D
var inn_parts: Array[Node3D]=[]
var inn_visuals: Array[Dictionary]=[]
const InnInteriorStreamer=preload("res://optimization/inn_interior_streamer.gd")
var inn_streamer:Node
var qa_legacy_interiors := false

var quarter_ground: Node3D
var quarter_green: Node3D
var quarter_props: Node3D
var qa_legacy_environment := false

func surface_height(x:float,z:float)->float:
	if is_instance_valid(quarter_ground):return float(quarter_ground.ground_height(x,z))
	return -.01

func ground_point(x:float,z:float,offset:=0.0)->Vector3:
	return Vector3(x,surface_height(x,z)+offset,z)

const NPCPose = preload("res://npc_pose_scheduler.gd")
var npc_pose := NPCPose.new()
const LifeDirector=preload("res://npc/life_director.gd")
var life:=LifeDirector.new()
const Lighting = preload("res://lighting.tscn")
const MARKET_WELL = preload("res://assets/avramania/well.glb")
const WAREHOUSE_BRAZIER = preload("res://assets/avramania/brazier.glb")
const MARKET_TRAY = preload("res://assets/avramania/produce_crate.glb")
const TAVERN_TABLE = preload("res://assets/tavern/tavern_table.glb")
const TAVERN_TANKARD = preload("res://assets/tavern/tankard.glb")
const TAVERN_OAK_COLOR = preload("res://assets/tavern/oak-color.jpg")
const TAVERN_OAK_NORMAL = preload("res://assets/tavern/oak-normal.jpg")
const TAVERN_OAK_ROUGH = preload("res://assets/tavern/oak-rough.jpg")
var tavern_oak: StandardMaterial3D
# Legacy procedural facades are created only when the authored building fallback is requested.
const FACADE_PLASTER_COLOR_PATH = "res://assets/facades/plaster-color.jpg"
const FACADE_PLASTER_NORMAL_PATH = "res://assets/facades/plaster-normal.jpg"
const FACADE_STONE_COLOR_PATH = "res://assets/facades/masonry-color.jpg"
const FACADE_STONE_NORMAL_PATH = "res://assets/facades/masonry-normal.jpg"
var facade_materials: Dictionary = {}
var facade_windows := 0
var facade_houses := 0
var architecture_art: Array[Node3D] = []
const FortificationRuntime=preload("res://assets/fortifications/fortification_runtime.gd")
var fortifications:Node3D
var qa_legacy_fortifications:=false
const ResidenceRuntime=preload("res://assets/residences/residence_runtime.gd")
var residence_set:=ResidenceRuntime.new()
var residences_enabled:=false
const LandmarkRuntime=preload("res://assets/landmarks/landmark_runtime.gd")
var landmarks:Node3D
var qa_no_landmarks:=false
var memory_manager:Node
var economy_visuals:=false
# Explicit experimental room paging: default Economy keeps original rooms until peak is reduced.
var economy_room_visuals:=false
const COTTAGE_PATH = "res://assets/architecture/Cottage.tscn"
const MERCHANT_PATH = "res://assets/architecture/Merchant.tscn"
const INN = "res://assets/architecture/Inn.tscn"
const EconomyArchitectureArt=preload("res://optimization/landmark_memory_art.gd")
var architecture_quality := 2
var architecture_lod_clock := 0.0

var folk := Folk.new()
var locals: Array[Dictionary] = []
# All actors enter through figure(); avoid walking every architecture/physics child per tick.
var _door_actor_roots: Array[Node3D] = []
var market_beat := 0.0
var props := {}
var textures := {}
var normals := {}
var lighting: DirectionalLight3D
var light_director: Node3D
var flame: StandardMaterial3D
var tavern_window_openings := 0
var tavern_bench_supports := 0
var puddles: MultiMeshInstance3D
var set_dressing := Node3D.new()
var shared_sphere := SphereMesh.new()
# Immutable construction primitives: exact Vector3 dimensions, no geometry/UV
# approximation, per-instance material and transform remain unchanged.
var _box_mesh_cache:Dictionary={}
var _box_shape_cache:Dictionary={}
func _box_mesh(size:Vector3)->BoxMesh:
	if not _box_mesh_cache.has(size):
		var m:=BoxMesh.new()
		m.size=size
		_box_mesh_cache[size]=m
	return _box_mesh_cache[size]
func _box_shape(size:Vector3)->BoxShape3D:
	if not _box_shape_cache.has(size):
		var shape:=BoxShape3D.new()
		shape.size=size
		_box_shape_cache[size]=shape
	return _box_shape_cache[size]
var first := Vector3(0, 0, 7.5)
var ger: Node3D
var rup: Node3D
var vendor: Node3D
var watch: Node3D
var shutter: Node3D
var ledger: MeshInstance3D
var lead_letter: MeshInstance3D
var wick: Material
var rng := RandomNumberGenerator.new()

func paint(hex: String, kind := "") -> StandardMaterial3D:
	var key := hex + kind
	if props.has(key): return props[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.86
	if not kind.is_empty():
		m.roughness=float({"wet_stone":0.44,"stone":0.78,"wood":0.72,"plaster":0.92,"cloth":0.98,"iron":0.58,"glass":0.3}.get(kind,0.86))
		if kind=="iron": m.metallic=0.56
		var pattern := "stone" if kind=="wet_stone" else kind
		if not textures.has(pattern):
			var n := FastNoiseLite.new()
			n.seed = pattern.hash()
			n.frequency = float({"wood":0.075,"stone":0.092,"plaster":0.042,"cloth":0.22,"iron":0.17,"glass":0.065}.get(pattern,0.11))
			n.fractal_octaves = 3
			var t := NoiseTexture2D.new()
			t.width = 256
			t.height = 256
			t.seamless = true
			t.generate_mipmaps = true
			var ramp := Gradient.new()
			ramp.offsets = PackedFloat32Array([0.03,0.46,0.91])
			ramp.colors = PackedColorArray([Color("#9c9284"),Color("#d0c4b1"),Color("#e6d9c3")]) if pattern=="plaster" else PackedColorArray([Color("#6b645c"),Color("#baaf9d"),Color("#f1e4cb")])
			t.color_ramp = ramp
			if pattern == "wood":
				n.domain_warp_enabled = true
				n.domain_warp_amplitude = 15.0
				n.fractal_octaves = 2
			t.noise = n
			textures[pattern] = t
			if pattern in ["stone","plaster","wood"]:
				var relief := NoiseTexture2D.new()
				relief.width = 256
				relief.height = 256
				relief.seamless = true
				relief.generate_mipmaps = true
				relief.noise = n
				relief.as_normal_map = true
				relief.bump_strength = 3.0
				normals[pattern] = relief
		if kind=="wood": m.uv1_scale = Vector3(3.4,0.62,1)
		if kind=="plaster":
			m.uv1_triplanar=true
			m.uv1_world_triplanar=true
			m.uv1_scale=Vector3.ONE*.48
		m.albedo_texture = textures[pattern]
		if normals.has(pattern):
			m.normal_enabled=true
			m.normal_texture=normals[pattern]
			m.normal_scale=.46 if pattern=="stone" else (.11 if pattern=="plaster" else .24)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	props[key] = m
	return m

func box(at: Vector3, size: Vector3, m: Material, solid := false, parent: Node3D = self) -> MeshInstance3D:
	var mesh:=_box_mesh(size)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = m
	parent.add_child(part)
	part.position = at
	if solid:
		var b := StaticBody3D.new()
		var c := CollisionShape3D.new()
		var shape:=_box_shape(size)
		c.shape = shape
		b.add_child(c)
		part.add_child(b)
	return part

func round_part(at: Vector3, size: Vector3, m: Material, parent: Node3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shared_sphere
	part.material_override = m
	parent.add_child(part)
	part.position = at
	part.scale = size
	return part

func figure(at: Vector3, coat: String, hat: String, skin: String, face: float, role: String = "player", solid := true, identity := "") -> Node3D:
	var body := folk.figure(self,at,coat,hat,skin,face,role,identity)
	if role != "player":
		npc_pose.register_actor(body,role+":"+str(at))
		_door_actor_roots.append(body)
		body.tree_exiting.connect(_unregister_door_actor.bind(body), CONNECT_ONE_SHOT)
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius=.24
	capsule.height=1.70
	c.shape=capsule
	b.add_child(c)
	body.add_child(b)
	b.position.y=.86
	b.collision_layer=2 if solid else 0
	return body

func _unregister_door_actor(actor: Node3D) -> void:
	_door_actor_roots.erase(actor)

func add_local(key: String, label_: String, waypoints: Array[Vector3], coat: String, hat: String, skin: String, role: String, delay: float) -> void:
	if not qa_legacy_environment:
		for i in range(waypoints.size()):
			var w:=waypoints[i]
			waypoints[i]=ground_point(w.x,w.z,.020)
	var actor := figure(waypoints[0],coat,hat,skin,0,role,not qa_legacy_environment,key)
	actor.name=key
	npc_pose.register_actor(actor,key)
	actor.set_meta("npc_walk_speed",.93 if role=="porter" else 1.03)
	var heading := waypoints[1]-waypoints[0]
	actor.rotation.y=atan2(-heading.x,-heading.z)
	locals.append({"key":key,"label":label_,"actor":actor,"route":waypoints,"index":1,
		"wait":delay,"phase":delay*2.7,"speed":.93 if role=="porter" else 1.03})

func animate_pose(actor: Node3D, movement: float, phase: float, active: bool, dt: float, idle_amp := 0.0) -> void:
	if actor.has_meta("innkeeper_controller"):
		var inn := actor.get_meta("innkeeper_controller") as Node3D
		inn.play_clip(&"Talk" if active else (&"Walk" if movement>.1 else &"Idle_Breathing"))
		return
	var hands: Array=actor.get_meta("arms")
	var boots: Array=actor.get_meta("legs")
	var a: float=1.0-exp(-8.0*dt)
	for i in range(2):
		var side := -1.0 if i==0 else 1.0
		var leg := boots[i] as Node3D
		var arm := hands[i] as Node3D
		leg.rotation.x=lerpf(leg.rotation.x,side*sin(phase)*.34*movement,a)
		var gesture := -.16+.12*sin(phase*.82) if active and i==1 else 0.0
		var idle := side*sin(phase*.55)*.018*idle_amp*(1.0-movement)
		arm.rotation.x=lerpf(arm.rotation.x,-side*sin(phase)*.23*movement+gesture+idle,a)
	folk.sync_rig(actor,movement,phase,active)

func animate_npc_pose(actor: Node3D, movement: float, active: bool, dt: float, camera_position: Vector3, priority := false) -> void:
	# A single scheduling decision per NPC/tick. Hero stays on animate_pose.
	var sample := npc_pose.submit(actor,dt,movement,active,camera_position,priority)
	if sample.is_empty(): return
	if actor.has_meta("innkeeper_controller"):
		var inn := actor.get_meta("innkeeper_controller") as Node3D
		var look := actor.get_meta("head") as Node3D
		# Only verified work clip/prop pairing is allowed. Other jobs still
		# use genuine Idle/Walk/Talk until their contact animations exist.
		var clip:=&"Talk" if active else (&"Walk" if float(sample.movement)>.1 else &"Idle_Breathing")
		if not active and float(sample.movement)<=.1 and str(actor.get_meta("npc_work_clip",""))=="Clean_Mug":
			clip=&"Clean_Mug"
		inn.step_npc_pose(float(sample.dt),clip,look.rotation.y,float(sample.phase),float(actor.get_meta("npc_walk_speed",-1.0)))
		return
	animate_pose(actor,float(sample.movement),float(sample.phase),active,float(sample.dt),float(sample.idle_amp))

func tick_life(dt: float, player: Vector3, focus: Node3D, camera_position := Vector3.INF, player_speed:=0.0, player_rid:=RID()) -> void:
	if camera_position == Vector3.INF: camera_position = player
	if life.ready:
		life.tick(dt,player,focus,camera_position,player_speed,player_rid)
		return
	market_beat=fmod(market_beat+dt,480.0)
	for person in locals:
		var actor := person.actor as Node3D
		if actor==focus:
			# The focused actor is posed exactly once by the conversation loop.
			continue
		var destination: Vector3=person.route[person.index]
		var offset := destination-actor.position
		var moving := false
		if person.wait>0.0:
			person.wait=maxf(0.0,float(person.wait)-dt)
		elif offset.length_squared()<.008:
			person.index=(int(person.index)+1)%person.route.size()
			person.wait=1.8 if person.key=="porter" else 2.45
		else:
			var step := actor.position.move_toward(destination,person.speed*dt)
			if Vector2(step.x-player.x,step.z-player.z).length_squared()>.45 or step.distance_squared_to(player)>actor.position.distance_squared_to(player):
				if is_instance_valid(quarter_ground):step.y=surface_height(step.x,step.z)+.020
				actor.position=step
				actor.rotation.y=lerp_angle(actor.rotation.y,atan2(-offset.x,-offset.z),1-exp(-5.0*dt))
				moving=true
		actor.set_meta("rest",actor.rotation.y)
		person.phase=fmod(float(person.phase)+dt*7.9,TAU*20)
		# Return head toward the route heading after conversation. Logical route
		# movement above runs every physics tick, regardless of pose budget.
		var head := actor.get_meta("head") as Node3D
		head.rotation.y=npc_pose.approach_angle(head.rotation.y,0.0,dt,10.0)
		animate_npc_pose(actor,1.0 if moving else 0.0,false,dt,camera_position)

# Every local light has a visible flame. The flame centre is the light origin;
# warm colour, attenuation and the near-player shadow budget are controlled here
# and by the LightingDirector. Opaque roofs and walls remain real shadow casters.
func fire_light(at: Vector3, power: float, reach: float, zone: StringName) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = Color("#ffb979")
	l.light_energy = power
	l.omni_range = reach
	l.omni_attenuation = 1.4
	l.shadow_enabled = true
	l.shadow_bias = .055
	l.shadow_normal_bias = .65
	l.light_size = .08
	add_child(l)
	l.position = at
	light_director.register_local(l,true,zone)
	return l

func lamp(at: Vector3, power: float, reach: float, zone: StringName, anchor: Vector3) -> void:
	var iron := paint("3e3933","iron")
	var wax := paint("c9b188")
	var housing := at + Vector3.DOWN * .055
	# Vented wrought-iron frame with a candle beneath the flame, not an opaque
	# glowing sphere. The bracket physically joins a wall or roof beam.
	box(housing+Vector3.UP*.15,Vector3(.255,.035,.23),iron,false,set_dressing)
	box(housing-Vector3.UP*.15,Vector3(.245,.035,.22),iron,false,set_dressing)
	for x in [-.102,.102]:
		for z in [-.085,.085]:
			box(housing+Vector3(x,0,z),Vector3(.014,.30,.014),iron,false,set_dressing)
	for z in [-.085,.085]:
		box(housing+Vector3(0,-.08,z),Vector3(.215,.012,.014),iron,false,set_dressing)
	var candle := CylinderMesh.new()
	candle.top_radius = .023
	candle.bottom_radius = .026
	candle.height = .105
	candle.radial_segments = 8
	var candle_geo := MeshInstance3D.new()
	candle_geo.mesh = candle
	candle_geo.material_override = wax
	candle_geo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(candle_geo)
	candle_geo.position = at + Vector3.DOWN*.080
	var small_wick := box(at+Vector3.DOWN*.027,Vector3(.007,.03,.007),iron)
	small_wick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var visible_flame := round_part(at,Vector3(.037,.073,.037),flame,self)
	visible_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var top := housing+Vector3.UP*.175
	var direction := anchor-top
	if direction.length()>.04:
		var support := box((anchor+top)*.5,Vector3(.025,direction.length(),.025),iron,false,set_dressing)
		support.quaternion = Quaternion(Vector3.UP,direction.normalized())
	fire_light(at,power,reach,zone)

func candle_at(at: Vector3, zone: StringName, energy := .32, reach := 1.65, interactive:=true) -> void:
	var holder := paint("5a4434","iron")
	var wax := paint("d3ba88")
	var base := round_part(at+Vector3.DOWN*.12,Vector3(.14,.035,.14),holder,self)
	base.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var candle := CylinderMesh.new()
	candle.top_radius=.017
	candle.bottom_radius=.022
	candle.height=.10
	candle.radial_segments=8
	var body := MeshInstance3D.new()
	body.mesh=candle
	body.material_override=wax
	body.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	body.position=at+Vector3.DOWN*.064
	var visible_flame := round_part(at,Vector3(.028,.057,.028),flame,self)
	visible_flame.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var local_light:=fire_light(at,energy,reach,zone)
	if interactive:
		var id:="inn-candle-"+str(interactive_candles.size()+1)
		interactive_candles[id]={"position":at,"flame":visible_flame,"light":local_light,"lit":true}

func set_candle(id:String,lit:bool)->bool:
	if not interactive_candles.has(id):return false
	var row:Dictionary=interactive_candles[id]
	if not is_instance_valid(row.light) or not is_instance_valid(row.flame):return false
	if not light_director.set_local_enabled(row.light,lit):return false
	row.lit=lit
	row.flame.visible=lit
	return true

# Split each structural wall around actual open apertures: sunlight and
# moonlight can cross the opening, whereas the sill, lintel and plaster cast
# shadows. No glowing opaque 'glass' or invisible fill-light is used.
func tavern_side_wall(x: float, window_centres: Array[float], plaster: Material, timber: Material) -> void:
	var from_z := 2.55
	var to_z := 11.85
	var half := .61
	var floor_y := -.02
	var sill_y := 1.18
	var head_y := 2.22
	var ceiling_y := 3.28
	var cursor := from_z
	for z in window_centres:
		var left := z-half
		var right := z+half
		if left>cursor:
			box(Vector3(x,1.63,(left+cursor)*.5),Vector3(.30,3.30,left-cursor),plaster,true)
		box(Vector3(x,(floor_y+sill_y)*.5,z),Vector3(.30,sill_y-floor_y,right-left),plaster,true)
		box(Vector3(x,(head_y+ceiling_y)*.5,z),Vector3(.30,ceiling_y-head_y,right-left),plaster,true)
		var middle := (sill_y+head_y)*.5
		# Jambs, an exposed central upright and two narrow crossbars can cast
		# directly visible sunlight patterns on the floor and furnishings.
		for edge in [left+.035,right-.035]:
			box(Vector3(x,middle,edge),Vector3(.38,head_y-sill_y,.09),timber,true)
		box(Vector3(x,middle,z),Vector3(.13,head_y-sill_y,.062),timber,true)
		for fy in [middle-.18,middle+.18]:
			box(Vector3(x,fy,z),Vector3(.14,.045,1.13),timber,true)
		box(Vector3(x,sill_y+.03,z),Vector3(.58,.12,1.39),timber,true)
		box(Vector3(x,head_y-.035,z),Vector3(.40,.09,1.35),timber,true)
		# The wooden shutters are folded against the outside wall.
		var outward: float = -1.0 if x<0.0 else 1.0
		for sz in [left-.22,right+.22]:
			box(Vector3(x+outward*.197,middle,sz),Vector3(.068,.92,.44),timber,false,set_dressing)
		cursor = right
		tavern_window_openings += 1
	if cursor<to_z:
		box(Vector3(x,1.63,(to_z+cursor)*.5),Vector3(.30,3.30,to_z-cursor),plaster,true)

func lighting_zone_at(point: Vector3) -> StringName:
	if is_instance_valid(landmarks):
		var zone:StringName=landmarks.zone_at(point)
		if zone!=&"":return zone
	if is_instance_valid(cottage_room) and cottage_room.is_inside(point):return &"cottage"
	if is_instance_valid(merchant_room) and merchant_room.contains_global(point):return &"merchant"
	if absf(point.x)<4.46 and point.z>2.65 and point.z<11.63 and point.y<3.23:
		return &"tavern"
	if absf(point.x)<3.25 and point.z<-13.43 and point.z>-19.84 and point.y<3.19:
		return &"warehouse"
	return &"exterior"

func tick_lighting(delta: float, camera_position: Vector3) -> void:
	architecture_lod_clock+=delta
	if architecture_lod_clock>=.30:
		architecture_lod_clock=0.
		if is_instance_valid(interior_runtime):interior_runtime.update_visibility(camera_position)
		update_inn_lod(camera_position)
		if is_instance_valid(cottage_room) and is_instance_valid(cottage_room.room_art) and cottage_room.room_art.has_meta("static_room_stream"):
			cottage_room.room_art.update_camera(camera_position)
		if is_instance_valid(merchant_room) and is_instance_valid(merchant_room.room_visual) and merchant_room.room_visual.has_meta("static_room_stream"):
			merchant_room.room_visual.update_camera(camera_position)
		for art in architecture_art:
			art.update_distance(camera_position)
		if is_instance_valid(fortifications):fortifications.update_distance(camera_position)
		residence_set.update_distance(camera_position)
		if is_instance_valid(landmarks):landmarks.update_distance(camera_position)
	if is_instance_valid(light_director):
		light_director.set_zone(lighting_zone_at(camera_position))
		light_director.tick(delta,camera_position)
		if is_instance_valid(quarter_ground):quarter_ground.set_wetness(light_director.get_weather())
		if is_instance_valid(quarter_green):quarter_green.tick_wind(light_director.get_weather(),camera_position,delta)
	if is_instance_valid(quarter_props):quarter_props.tick(delta,camera_position)

func label_at(words: String, at: Vector3, angle: float = 0.0) -> void:
	var sign_ := Label3D.new()
	sign_.text = words
	sign_.font_size = 70
	sign_.pixel_size = 0.0030
	sign_.outline_size = 4
	sign_.modulate = Color("#f0d7ae")
	sign_.rotation.y = angle
	add_child(sign_)
	sign_.position = at

func facade_surface(tint: String, masonry := false) -> StandardMaterial3D:
	var key := tint+str(masonry)
	if facade_materials.has(key):
		return facade_materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color=Color(tint)
	m.albedo_texture=load(FACADE_STONE_COLOR_PATH) if masonry else load(FACADE_PLASTER_COLOR_PATH)
	m.normal_enabled=true
	m.normal_texture=load(FACADE_STONE_NORMAL_PATH) if masonry else load(FACADE_PLASTER_NORMAL_PATH)
	m.normal_scale=.53 if masonry else .32
	m.roughness=.92
	m.uv1_triplanar=true
	m.uv1_world_triplanar=true
	m.uv1_scale=Vector3.ONE*(.64 if masonry else .46)
	m.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	facade_materials[key]=m
	return m

func front_box(fx: float, side: float, y: float, z: float, depth: float, height: float, width: float, offset: float, material: Material) -> MeshInstance3D:
	return box(Vector3(fx+side*offset,y,z),Vector3(depth,height,width),material,false,set_dressing)

func brace(fx: float, side: float, from_y: float, from_z: float, to_y: float, to_z: float, timber: Material) -> void:
	var a := Vector3(fx+side*.083,from_y,from_z)
	var b := Vector3(fx+side*.083,to_y,to_z)
	var member := box((a+b)*.5,Vector3(.15,a.distance_to(b),.14),timber,false,set_dressing)
	member.rotation.x=atan2(b.z-a.z,b.y-a.y)

func medieval_window(fx: float, side: float, cy: float, cz: float, timber: Material, lit: bool, variant: int) -> void:
	facade_windows+=1
	var recess := paint("302b25")
	var glass := wick if lit else paint("53636a","glass")
	var lead := paint("4e4b43","iron")
	var shutter := paint("62584a" if variant==0 else "79745d","wood")
	# Layered pane, casing, mullions and sill; all static and batchable.
	front_box(fx,side,cy,cz,.035,.94,.83,.025,recess)
	front_box(fx,side,cy,cz,.022,.67,.54,.055,glass)
	for k in [-1,1]:
		front_box(fx,side,cy,cz+k*.355,.135,.93,.12,.077,timber)
		front_box(fx,side,cy+k*.41,cz,.135,.115,.83,.077,timber)
	front_box(fx,side,cy,cz,.06,.72,.055,.092,timber)
	front_box(fx,side,cy,cz,.06,.048,.60,.092,timber)
	for j in [-1,1]:
		front_box(fx,side,cy+j*.17,cz,.026,.018,.54,.076,lead)
		front_box(fx,side,cy,cz+j*.14,.028,.67,.018,.076,lead)
	front_box(fx,side,cy-.49,cz,.25,.095,1.02,.105,timber)
	for k in [-1,1]:
		var sz: float = cz+k*.62
		front_box(fx,side,cy,sz,.085,.80,.30,.095,shutter)
		for slat in [-1,1]:
			front_box(fx,side,cy,sz+slat*.05,.008,.74,.012,.141,timber)
		for h in [-.25,.25]:
			front_box(fx,side,cy+h,sz,.026,.05,.28,.144,lead)

func add_architecture(scene_path: String, key: String, at: Vector3, heading: float, high_path: String, low_path: String, building_kind: StringName) -> Node3D:
	var art:Node3D
	if economy_visuals and is_instance_valid(memory_manager):
		art=EconomyArchitectureArt.new()
		art.name=key;art.building_type=building_kind
		art.position=at;art.rotation.y=heading
		if art.configure(memory_manager,high_path,low_path,architecture_quality):
			add_child(art)
			if not art.low_ready:
				remove_child(art);art.free();art=null
		else:art.free();art=null
	# If the optional economy art cannot build its low fallback, use the authored
	# original scene. Never leave a missing exterior shell.
	if not is_instance_valid(art):
		var scene:=load(scene_path) as PackedScene
		if scene==null:push_error("Architecture scene missing "+scene_path);return null
		art=scene.instantiate() as Node3D
		art.name=key;art.position=at;art.rotation.y=heading
		art.quality_level=architecture_quality
		add_child(art)
	architecture_art.append(art)
	return art

func building(x: float, z: float, w: float, d: float, h: float, plaster_color: String) -> void:
	facade_houses+=1
	# Gate the rollout: only the two authored reference homes replace legacy
	# houses in this pass. Keep original collision volumes and street widths.
	if is_equal_approx(x,-8.5) and is_equal_approx(z,.3):
		if qa_legacy_interiors:
			box(Vector3(x,h*.5,z),Vector3(w,h,d),paint("766f61"),true).hide()
			add_architecture(COTTAGE_PATH,"CraftsmanHouse",Vector3(x,0,z),PI*.5,"res://assets/architecture/Cottage.glb","res://assets/architecture/Cottage_LOD1.glb",&"Cottage")
		else:
			add_architecture(COTTAGE_OPEN,"CraftsmanHouse",Vector3(x,0,z),PI*.5,"res://assets/interiors/cottage/CottageOpen.glb","res://assets/interiors/cottage/CottageOpen_LOD1.glb",&"Cottage")
			cottage_room=COTTAGE_ROOM.new()
			cottage_room.name="CraftsmanGroundFloor"
			add_child(cottage_room)
			cottage_room.position=Vector3(x,0,z)
			cottage_room.rotation.y=PI*.5
			cottage_room.build(architecture_quality,false,memory_manager,economy_room_visuals)
			register_cottage()
		return
	if is_equal_approx(x,8.5) and is_equal_approx(z,-5.9):
		if qa_legacy_interiors:
			box(Vector3(x,h*.5,z),Vector3(w,h,d),paint("766f61"),true).hide()
			add_architecture(MERCHANT_PATH,"MerchantHouse",Vector3(x,0,z),-PI*.5,"res://assets/architecture/Merchant.glb","res://assets/architecture/Merchant_LOD1.glb",&"Merchant")
		else:
			add_architecture(MERCHANT_OPEN,"MerchantHouse",Vector3(x,0,z),-PI*.5,"res://assets/architecture/MerchantOpen.glb","res://assets/architecture/MerchantOpen_LOD1.glb",&"Merchant")
			merchant_room=MERCHANT_ROOM.instantiate() as Node3D
			merchant_room.name="MerchantGroundFloor"
			merchant_room.position=Vector3(x,0,z)
			merchant_room.rotation.y=-PI*.5
			merchant_room.door_open=false
			merchant_room.configure_room_streaming(memory_manager,economy_room_visuals,architecture_quality)
			add_child(merchant_room)
			register_merchant()
		return

	if residences_enabled and residence_set.build(self,x,z,w,d,h,architecture_quality):return
	var timber := paint("463228", "wood")
	var base := facade_surface("b3ad9f",true)
	var plaster := facade_surface(plaster_color)
	box(Vector3(x,h*.5,z),Vector3(w,h,d),plaster,true)
	var side := 1.0 if x < 0 else -1.0
	var fx := x+w*.5*side
	front_box(fx,side,.32,z,.23,.64,d+.06,.025,base)
	front_box(fx,side,.68,z,.18,.11,d+.1,.085,timber)
	# Distinct framing bays and diagonal structural braces.
	for dz in [-.47,0.0,.47]:
		front_box(fx,side,h*.5,z+d*dz,.17,h,.17,.047,timber)
	for dy in [.38,.60,.98]:
		front_box(fx,side,h*dy,z,.18,.17,d+.03,.045,timber)
	for sign_ in [-1,1]:
		var center: float = z+sign_*d*.25
		brace(fx,side,h*.39,center-sign_*.85,h*.58,center+sign_*.72,timber)
		brace(fx,side,h*.61,center-sign_*.9,h*.96,center-sign_*.49,timber)
		medieval_window(fx,side,h*.79,center,timber,sin(x+z+center)>0.36,0 if x<0 else 1)
	# Closed street doors communicate the domestic frontage without inventing playable interiors.
	var door_z := z-d*.22
	front_box(fx,side,1.18,door_z,.055,1.94,.97,.027,paint("302b25"))
	for j in range(5):
		front_box(fx,side,1.16,door_z-.36+j*.18,.065,1.78,.174,.059,paint("74503b" if x<0 else "655342","wood"))
	for k in [-1,1]:
		front_box(fx,side,1.16,door_z+k*.49,.16,2.0,.14,.08,timber)
	front_box(fx,side,2.18,door_z,.15,.13,1.12,.08,timber)
	for y in [.67,1.70]:
		front_box(fx,side,y,door_z-.20,.04,.055,.55,.105,paint("4e4b43","iron"))
	front_box(fx,side,1.12,door_z+.32,.10,.045,.095,.102,paint("4e4b43","iron"))
	front_box(fx,side,.15,door_z,.34,.16,1.16,.145,base)
	# Steeper roof profile and gable: no visible open gap under the ridge.
	var rise := 1.43 if x<0 else 1.28
	var half := w*.5+.24
	var slope := atan2(rise,half)
	var gable := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size=Vector3(w,rise,d)
	gable.mesh=prism
	gable.material_override=plaster
	set_dressing.add_child(gable)
	gable.position=Vector3(x,h+rise*.5,z)
	for sign_ in [-1.0,1.0]:
		var roof := box(Vector3(x+half*.5*sign_,h+rise*.5+.08,z),Vector3(sqrt(half*half+rise*rise)+.15,.17,d+.58),paint("58372f","plaster"),false,set_dressing)
		roof.rotation.z=-slope*sign_
	front_box(fx,side,h-.10,z,.25,.20,d+.15,.08,timber)

func make_puddles() -> void:
	var model := PlaneMesh.new()
	model.size=Vector2.ONE
	var water := ShaderMaterial.new()
	water.shader=preload("res://puddles.gdshader")
	model.material=water
	var data := MultiMesh.new()
	data.transform_format=MultiMesh.TRANSFORM_3D
	data.mesh=model
	var patches := [
		Vector3(-1.3,1.55,1.8),Vector3(1.6,-.15,2.1),Vector3(-3.2,-2.7,1.3),
		Vector3(.4,-3.15,2.45),Vector3(2.4,-5.7,1.8),Vector3(-1.4,-7.2,1.8),
		Vector3(1.1,-9.6,2.7),Vector3(-3.5,-10.65,1.75),Vector3(.1,-11.98,2.05)]
	data.instance_count=patches.size()
	for i in range(patches.size()):
		var p: Vector3=patches[i]
		var m := Basis(Vector3.UP,float(i)*.83).scaled_local(Vector3(p.z,1,p.z*.61))
		data.set_instance_transform(i,Transform3D(m,Vector3(p.x,.056,p.y)))
	puddles=MultiMeshInstance3D.new()
	puddles.multimesh=data
	puddles.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(puddles)

func batch_dressing() -> void:
	var batches := {}
	var branches := set_dressing.get_children()
	for node in set_dressing.find_children("*","MeshInstance3D",true,false):
		var part := node as MeshInstance3D
		var m := part.material_override
		var p := part.global_position
		var key := "%s:%s:%s" % [m.get_instance_id(), floori(p.x/7.0), floori(p.z/7.0)]
		if not batches.has(key):
			var pipe := SurfaceTool.new()
			pipe.begin(Mesh.PRIMITIVE_TRIANGLES)
			pipe.set_material(m)
			batches[key]=pipe
		var pipe: SurfaceTool=batches[key]
		pipe.append_from(part.mesh,0,part.global_transform)
	for old in branches:
		set_dressing.remove_child(old)
		old.queue_free()
	for key in batches:
		var pipe: SurfaceTool=batches[key]
		var chunk := MeshInstance3D.new()
		chunk.mesh=pipe.commit()
		chunk.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		set_dressing.add_child(chunk)

func apply_quality(level: int) -> void:
	architecture_quality = level
	if is_instance_valid(interior_runtime):interior_runtime.set_quality(level)
	if is_instance_valid(cottage_room):cottage_room.apply_quality(level)
	if is_instance_valid(merchant_room):merchant_room.apply_quality(level)
	if economy_visuals and is_instance_valid(inn_streamer):
		inn_streamer.update_quality(level)
	else:
		update_inn_lod(first)
	if is_instance_valid(quarter_ground):quarter_ground.apply_quality(level)
	if is_instance_valid(quarter_green):quarter_green.apply_quality(level)
	if is_instance_valid(quarter_props):quarter_props.apply_quality(level)
	for art in architecture_art:
		art.apply_quality(level)
	if is_instance_valid(fortifications):fortifications.apply_quality(level)
	residence_set.apply_quality(level)
	if is_instance_valid(landmarks):landmarks.apply_quality(level)
	folk.quality_level=level
	for actor in get_children():
		if actor.has_meta("innkeeper_controller"):
			var controller := actor.get_meta("innkeeper_controller") as Node3D
			controller.minimum_lod=mini(controller.get_max_lod(),2 if level==0 else (1 if level==1 else 0))
			controller.lod_distances=Vector3(7,14,25) if level==0 else Vector3(8,17,32)
			if controller.get_current_lod()<controller.minimum_lod:
				controller.set_lod(controller.minimum_lod)
	if is_instance_valid(light_director): light_director.apply_quality(level)
	if is_instance_valid(puddles): puddles.visible=level>0

func assemble(start_quality := 1, staged := false) -> void:
	folk.quality_level=start_quality
	rng.seed = 1909
	add_child(set_dressing)
	if not qa_legacy_interiors:
		interior_runtime=InteriorRuntime.new()
		interior_runtime.name="InteriorRuntime"
		add_child(interior_runtime)
		# Audio has no effect on headless gameplay logic.
		interior_audio=InteriorAudio.new()
		interior_audio.name="InteriorAcoustics"
		add_child(interior_audio)
	shared_sphere.radius=.5
	shared_sphere.height=1.0
	shared_sphere.radial_segments=12
	shared_sphere.rings=6
	wick = paint("ba9c67","glass")
	wick.emission_enabled = true
	wick.emission = Color("#d1a66e")
	wick.emission_energy_multiplier = .13
	flame=StandardMaterial3D.new()
	flame.albedo_color=Color("#ffb17a")
	flame.emission_enabled=true
	flame.emission=Color("#ffc17d")
	flame.emission_energy_multiplier=2.8
	flame.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	# Keep the original public directional-light handle for smoke tests and
	# gameplay dependencies; all configuration is owned by LightingDirector.
	var we := WorldEnvironment.new()
	we.name="WorldEnvironment"
	we.environment=Environment.new()
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name="Sun"
	add_child(sun)
	lighting=sun
	light_director=Lighting.instantiate()
	light_director.name="LightingDirector"
	add_child(light_director)
	light_director.setup(we,sun)
	var stone := paint("766f61", "stone")
	var plaster := paint("bca486", "plaster")
	var timber := paint("4e3428", "wood")
	var boards := paint("74543c", "wood")
	residences_enabled=not qa_legacy_environment and not qa_legacy_interiors and not qa_legacy_fortifications and ResidenceRuntime.available()
	var new_fortifications:=not qa_legacy_environment and not qa_legacy_interiors and not qa_legacy_fortifications and FortificationRuntime.available()
	if not new_fortifications:
		# Low-cost silhouettes close the street's empty horizon outside the playable route.
		var far_stone := paint("666e70","stone")
		var far_roof := paint("41464d","plaster")
		for gz in [-23.8,16.3]:
			box(Vector3(0,1.8,gz),Vector3(24,3.55,1.25),far_stone)
			box(Vector3(0,3.62,gz),Vector3(24.4,.33,1.57),far_stone)
			for index in range(13):
				box(Vector3(-11.45+index*1.9,3.99,gz),Vector3(.88,.49,1.49),far_stone,false,set_dressing)
			for x in [-9.9,9.9]:
				var h := 7.3 if x < 0 else 6.05
				box(Vector3(x,h*.5,gz+.12),Vector3(3.12,h,2.9),far_stone)
				box(Vector3(x,h+.03,gz+.12),Vector3(3.42,.25,3.21),far_roof)
				for side in [-1,1]:
					var cap := box(Vector3(x+side*.78,h+.49,gz+.12),Vector3(1.82,.13,3.28),far_roof)
					cap.rotation.z=-side*.53
	if qa_legacy_environment:
		box(Vector3(0,-.31,-3),Vector3(42,.6,50),stone,true)
		var tiles := {"96928b": [], "817c71": [], "8a8275": []}
		for j in range(38):
			for i in range(16):
				var x := (i-8)*.72 + (j % 2)*.34
				var z := 2.4-j*.54
				var tone := "96928b" if (i+j*3)%7==0 else ("817c71" if (i*j)%5==0 else "8a8275")
				var position_ := Vector3(x+rng.randf_range(-.013,.013),.014+rng.randf_range(-.004,.008),z+rng.randf_range(-.016,.016))
				var basis_ := Basis(Vector3.UP,rng.randf_range(-.038,.038)).scaled_local(Vector3(rng.randf_range(.94,1.03),1,rng.randf_range(.94,1.02)))
				tiles[tone].append(Transform3D(basis_,position_))
		for tone in tiles:
			var inst := MultiMeshInstance3D.new()
			var tile := BoxMesh.new()
			tile.size = Vector3(.687,.047,.497)
			tile.material = paint(tone,"wet_stone")
			var mesh := MultiMesh.new()
			mesh.transform_format = MultiMesh.TRANSFORM_3D
			mesh.mesh = tile
			mesh.instance_count = tiles[tone].size()
			for i in range(mesh.instance_count):
				mesh.set_instance_transform(i, tiles[tone][i])
			inst.multimesh = mesh
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(inst)
		make_puddles()
	else:
		quarter_ground=QuarterTerrain.new()
		quarter_ground.name="ValdenburgTerrain"
		add_child(quarter_ground)
		quarter_ground.build(start_quality)
		quarter_props=QuarterAssets.new()
		quarter_props.name="QuarterProps"
		add_child(quarter_props)
		quarter_props.apply_quality(start_quality)
	if new_fortifications:
		fortifications=FortificationRuntime.new()
		add_child(fortifications)
		if not fortifications.setup(self,start_quality,memory_manager,economy_visuals):push_error("Fortification assembly unavailable")
	apply_quality(start_quality)
	if staged: await get_tree().process_frame
	# The front wall and entrance geometry remain unchanged (including the
	# dialogue line-of-sight test). Four working side windows allow sunlight.
	var shell_start := get_child_count()
	var shutter_start := set_dressing.get_child_count()
	for x in [-4.6,4.6]:
		tavern_side_wall(x,[4.62,9.12],plaster,timber)
	box(Vector3(0,1.63,11.8),Vector3(9.25,3.3,.3),plaster,true)
	for x in [-2.9,2.9]: box(Vector3(x,1.63,2.55),Vector3(3.6,3.3,.34),plaster,true)
	box(Vector3(0,2.82,2.55),Vector3(2.2,1.0,.38),timber,true)
	# Keep collision shapes and skylight openings identical. Imported wall
	# geometry replaces only rendering, not the tested physics layout.
	for i in range(shell_start,get_child_count()):
		var legacy := get_child(i) as MeshInstance3D
		if legacy: legacy.hide()
	for i in range(set_dressing.get_child_count()-1,shutter_start-1,-1):
		var shutter_part := set_dressing.get_child(i)
		set_dressing.remove_child(shutter_part)
		shutter_part.queue_free()
	add_architecture(INN,"BlackBoarInn",Vector3(0,0,7.2),0.0,"res://assets/architecture/Inn.glb","res://assets/architecture/Inn_LOD1.glb",&"Inn")
	var ceiling:=box(Vector3(0,3.37,7.2),Vector3(9.7,.32,9.55),timber,true)
	if not qa_legacy_interiors:ceiling.hide()
	if qa_legacy_interiors:
		for i in range(25):
			box(Vector3(-4.4+i*.36,.025,7.2),Vector3(.342,.064,8.96),boards)
		for j in range(7):
			box(Vector3(0,3.1,2.88+j*1.35),Vector3(9.13,.19,.18),timber)
	else:
		# Walkable level matches the authored visible floor. Underlying ground
		# stays at -0.01; thin floor collider remains continuous across seams.
		box(Vector3(0,.018,7.2),Vector3(9.0,.074,9.0),boards,true).hide()
		build_inn_interior()
	var stained := paint("422e23","wood")
	box(Vector3(0,2.83,2.29),Vector3(3.12,.47,.108),stained)
	box(Vector3(0,2.63,2.222),Vector3(3.0,.029,.057),paint("a9784b","iron"))
	label_at("У ЧЁРНОГО КАБАНА",Vector3(0,2.82,2.219),PI)
	var counter_collision:=box(Vector3(2.9,.45,6.42),Vector3(2.66,.90,.75),timber,true)
	if not qa_legacy_interiors:counter_collision.hide()
	if qa_legacy_interiors:
		for y in [.87,1.03]:
			box(Vector3(-4.42,y,7.23),Vector3(.17,.115,8.52),stained,false,set_dressing)
			box(Vector3(4.42,y,7.23),Vector3(.17,.115,8.52),stained,false,set_dressing)
		box(Vector3(2.9,.93,6.42),Vector3(2.82,.12,.87),boards)
		box(Vector3(2.90,.35,6.018),Vector3(2.62,.12,.061),stained)
		for x in [1.71,2.41,3.33,4.09]:
			box(Vector3(x,.48,6.018),Vector3(.09,.81,.062),stained,false,set_dressing)
		for x in [3.47,3.66,3.86]:
			var jade := paint("566757","glass")
			round_part(Vector3(x,1.082,6.44),Vector3(.139,.21,.139),jade,self)
			round_part(Vector3(x,1.22,6.44),Vector3(.068,.095,.068),jade,self)
		for y in [1.19,1.58]:
			box(Vector3(4.35,y,7.53),Vector3(.47,.077,1.4),stained)
			for slot in range(4):
				round_part(Vector3(4.28,y+.139,7.05+slot*.31),Vector3(.125,.22,.123),paint("a07658","plaster"),self)
	ger=figure(Vector3(2.75,.05,5.51),"655044","624037","bf8d69",.15,"innkeeper")
	for z in [7.6,10.2]:
		# Keep simple, tested collision volumes; the visible geometry is original Blender art.
		box(Vector3(-2.75,.82,z),Vector3(2.02,.13,.96),boards,true).hide()
		for x in [-3.5,-2.0]:
			box(Vector3(x,.41,z),Vector3(.19,.82,.59),timber,true).hide()
		place_model(TAVERN_TABLE,"OakTrestleTable",Vector3(-2.75,0,z),0)
		for side in [-1,1]:
			var bench_z: float = z+side*.8
			var slab:=box(Vector3(-2.75,.42,bench_z),Vector3(2,.13,.29),boards,true)
			if not qa_legacy_environment:slab.hide()
			# Trestles join the bench slab to the existing plank floor.
			for dx in [-.76,.76]:
				var support:=box(Vector3(-2.75+dx,.208,bench_z),Vector3(.13,.30,.26),timber,true)
				if not qa_legacy_environment:support.hide()
				tavern_bench_supports+=1
			if qa_legacy_environment:
				box(Vector3(-2.75,.22,bench_z),Vector3(1.48,.085,.115),timber)
			else:
				quarter_props.place("TrestleBench","InnBench"+str(bench_z),Vector3(-2.75,.055,bench_z),0.,Vector3(2./1.48,.45/.4837,.29/.4596))
		for i in range(3):
			var mug_at:=Vector3(-3.43+i*.31,.885,z+.25)
			# One real cup is at the reachable table end, not behind the bench.
			if i==2:mug_at=Vector3(-1.88,.885,z+.16)
			place_model(TAVERN_TANKARD,"OakTankard",mug_at,-.51 if i==2 else i*1.1)
		candle_at(Vector3(-2.28,1.025,z-.22),&"tavern")
	# Real ceiling-mounted flames in the room. One forward lantern illuminates
	# the innkeeper's face from the same source the player sees near the door.
	lamp(Vector3(-1.65,2.39,8.8),1.35,4.5,&"tavern",Vector3(-1.65,3.21,8.8))
	lamp(Vector3(2.70,2.32,7.1),1.15,3.8,&"tavern",Vector3(2.70,3.21,7.1))
	lamp(Vector3(3.14,2.15,3.76),1.35,3.6,&"tavern",Vector3(3.14,3.21,3.76))
	# Wall lantern outside the tavern, not an illumination floating in the street.
	lamp(Vector3(-1.52,2.04,2.16),.95,3.7,&"exterior",Vector3(-1.52,2.34,2.39))
	if qa_legacy_environment:
		var cask_wood := paint("6f503e","wood")
		var barrel_band := paint("625a54","iron")
		for data in [Vector3(-3.85,.3,11.0),Vector3(-3.2,.3,11.02),Vector3(3.8,.33,-11.55),Vector3(4.43,.31,-11.25)]:
			var barrel := CylinderMesh.new()
			barrel.top_radius=.26
			barrel.bottom_radius=.28
			barrel.height=data.y*2
			barrel.radial_segments=14
			barrel.rings=1
			var cask := MeshInstance3D.new()
			cask.mesh=barrel
			cask.material_override=cask_wood
			set_dressing.add_child(cask)
			cask.position=data
			var hoop := TorusMesh.new()
			hoop.inner_radius=.246
			hoop.outer_radius=.292
			hoop.rings=14
			hoop.ring_segments=6
			for h in [-.171,.166]:
				var band := MeshInstance3D.new()
				band.mesh=hoop
				band.material_override=barrel_band
				cask.add_child(band)
				band.position.y=h
	else:
		for data in [Vector3(-3.85,.055,11.0),Vector3(-3.2,.055,11.02),ground_point(3.8,-11.55),ground_point(4.43,-11.25)]:
			quarter_props.place("CooperedCask","CellarCask"+str(data),data,.35*data.x)
	if staged: await get_tree().process_frame
	for spec in [[-8.5,0.3,4.8,4.9,4.5,"aa8f75"],[8.3,0.7,5.2,4.9,4.7,"a89680"],[-8.3,-5.7,5.0,5.4,4.6,"cbb699"],[8.5,-5.9,4.6,5.4,4.7,"bfa686"],[-8.7,-12.1,4.8,5.2,4.0,"b09c7f"],[8.6,-12,4.8,4.9,4.1,"9c8b7b"]]:
		building(spec[0],spec[1],spec[2],spec[3],spec[4],spec[5])
	if not qa_legacy_interiors and not qa_legacy_environment and not qa_legacy_fortifications and not qa_no_landmarks and LandmarkRuntime.available():
		landmarks=LandmarkRuntime.new()
		add_child(landmarks)
		if not landmarks.setup(start_quality,memory_manager,economy_visuals):
			push_error("Civic landmark assembly failed")
			landmarks.free();landmarks=null
		else:
			var forge:Node3D=landmarks.sites["Forge"].art
			var sockets:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://assets/landmarks/Forge_sockets.json"))
			if sockets is Dictionary and sockets.get("fire") is Array:
				var v:Array=sockets.fire
				if v.size()==3:hearth_fire(forge.to_global(Vector3(float(v[0]),float(v[1]),float(v[2]))),&"forge",1.55,3.4)
			var manor:Node3D=landmarks.sites["NobleManor"].art
			hearth_fire(manor.to_global(Vector3(1.36,.48,-2.55)),&"noblemanor",1.25,3.5)
			var church:Node3D=landmarks.sites["Church"].art
			for x in [-.56,.56]:
				var point:Vector3=church.to_global(Vector3(x,1.53,-2.89))
				var visible_flame:=round_part(point,Vector3(.028,.057,.028),flame,self)
				visible_flame.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				fire_light(point,.42,2.4,&"church")
			var hall:Node3D=landmarks.sites["Rathaus"].art
			# A visible static candle on the verified empty corner of the table.
			candle_at(hall.to_global(Vector3(.82,1.115,-2.12)),&"rathaus",.50,2.5,false)
	if qa_legacy_environment:
		for x in [-4.5,4.35]:
			var z := -5.0 if x < 0 else -2.0
			box(Vector3(x,.44,z),Vector3(1.91,.88,.79),timber,true)
			var dark := paint("864842" if x < 0 else "536f67","cloth")
			var light := paint("bda982" if x < 0 else "a4a088","cloth")
			for i in range(7):
				var tent := box(Vector3(x-.99+i*.33,2.10,z),Vector3(.324,.052,1.56),dark if i%2==0 else light)
				tent.rotation.x=.15
				box(Vector3(x-.99+i*.33,1.94,z+.76),Vector3(.322,.145,.041),dark if i%2==0 else light,false,set_dressing)
			for dx in [-.94,.94]:
				box(Vector3(x+dx,1.25,z-.56),Vector3(.083,1.8,.083),timber)
			for i in range(6):
				round_part(Vector3(x-.72+i*.28,.98,z),Vector3(.22,.19,.21),paint("a77a4f" if i%2 else "6c7950"),self)
	else:
		for x in [-4.5,4.35]:
			var z:float=-5.0 if x<0 else -2.0
			box(Vector3(x,.44,z),Vector3(1.91,.88,.79),timber,true).hide()
			quarter_props.place("MarketBooth","BakeryBooth" if x<0 else "ProduceBooth",ground_point(x,z),0.,Vector3.ONE,Vector3.ZERO,0 if x<0 else 1)
			# Product trays remain the imported tested food props below;
			# woven baskets are added without blocking the merchant.
			quarter_props.place("WillowBasket","BakeryBasket" if x<0 else "ProduceBasket",Vector3(x+.56,.886,z-.08),.2,Vector3(.64,.60,.64))
	# Ribbons and papers are static, with no new dynamic light or collision.
	box(Vector3(4.35,.27,-4.20),Vector3(.92,.54,.71),boards,true)
	for x in [3.99,4.71]:
		box(Vector3(x,.548,-4.20),Vector3(.085,.035,.71),timber)
	box(Vector3(4.35,.55,-4.50),Vector3(.91,.03,.095),timber)
	lead_letter=box(Vector3(4.35,.563,-4.17),Vector3(.29,.027,.23),paint("dbc394"))
	lead_letter.rotation.y=-.24
	round_part(Vector3(.065,.024,.01),Vector3(.079,.029,.075),paint("8c3d31"),lead_letter)
	lead_letter.hide()
	shutter = Node3D.new()
	add_child(shutter)
	shutter.position=Vector3(4.35,1.47,-1.59)
	for i in range(8):
		box(Vector3(-.84+i*.24,0,0),Vector3(.228,1.06,.08),boards,false,shutter)
	shutter.visible = false
	vendor = figure(Vector3(3.65,0,-1.1) if qa_legacy_environment else ground_point(3.65,-1.1,.02),"737160","634f50","b9815c",.6,"vendor")
	watch = figure(Vector3(-3.6,0,-4.6) if qa_legacy_environment else ground_point(-3.6,-4.6,.02),"505964","443d37","b48062",.6,"watch")
	watch.visible = false
	# The hidden story guard is not a participant yet. Its pose is scheduled
	# when revealed by the story as before; do not auto-evaluate a hidden rig
	# every rendered frame while LifeDirector excludes it.
	if watch.has_meta("innkeeper_controller"):
		var hidden_rig:Node3D=watch.get_meta("innkeeper_controller")
		if is_instance_valid(hidden_rig.animation_tree):hidden_rig.animation_tree.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	(watch.get_child(watch.get_child_count()-1) as StaticBody3D).collision_layer = 0
	box(Vector3(0,1.6,-20),Vector3(7,3.2,.3),stone,true)
	for x in [-3.45,3.45]: box(Vector3(x,1.6,-16.65),Vector3(.35,3.2,6.7),stone,true)
	for x in [-2.25,2.25]: box(Vector3(x,1.6,-13.3),Vector3(2.4,3.2,.4),stone,true)
	box(Vector3(0,3.3,-16.64),Vector3(7.43,.22,7),timber,true)
	box(Vector3(0,2.65,-13.055),Vector3(2.47,.38,.16),stained)
	label_at("СТАРЫЙ СКЛАД",Vector3(0,2.65,-12.970))
	box(Vector3(-2.05,.42,-17.35),Vector3(1.62,.84,1.06),boards,true)
	ledger=box(Vector3(-2.05,.87,-17.34),Vector3(.45,.072,.58),paint("984a36"))
	ledger.rotation.y=.23
	box(Vector3(0,.041,0),Vector3(.27,.012,.29),paint("c7a781"),false,ledger)
	rup=figure(Vector3(2.02,.02,-15.73),"845b4c","423530","ad7755",.8,"collector")
	lamp(Vector3(-2.03,2.12,-17),1.65,4.1,&"warehouse",Vector3(-2.03,3.17,-17))
	lamp(Vector3(1.47,2.28,-12.86),.92,3.4,&"exterior",Vector3(1.47,2.53,-13.10))
	lamp(Vector3(-4.73,1.72,-4.22),.78,2.9,&"exterior",Vector3(-4.73,2.07,-4.38))
	# Authored spawn/reference points; ordinary gameplay uses the connected life director.
	add_local("porter","Лукас, носильщик",[Vector3(-3.8,.04,-10.7),Vector3(-1.1,.04,-10.1),Vector3(-.2,.04,-11.2)],"5d6e65","695745","aa795e","porter",.25)
	add_local("cooper","Ханнес, бондарь",[Vector3(4.85,.04,-9.6),Vector3(4.69,.04,-7.0),Vector3(5.2,.04,-6.0)],"746854","625044","be8d6a","craft",1.3)
	add_local("baker","Агнес, пекарка",[Vector3(-4.83,.04,-6.97),Vector3(-4.91,.04,-8.77),Vector3(-5.45,.04,-9.30)],"93594d","71534b","bd8e71","vendor",2.3)
	if staged: await get_tree().process_frame
	if qa_legacy_environment:market_props(boards)
	else:
		new_quarter_props()
		quarter_green=QuarterVegetation.new()
		quarter_green.name="QuarterVegetation"
		add_child(quarter_green)
		quarter_green.build(Callable(quarter_ground,"ground_height"))
		quarter_green.apply_quality(start_quality)
	batch_dressing()
	add_market_models()
	# Register all flames and apply the initial quality after assembly. Start
	# with the correct interior profile instead of briefly lighting all zones.
	light_director.apply_quality(start_quality)
	tick_lighting(.25,first+Vector3.UP*1.6)
	# Surviving instances retain their shared meshes/shapes. Do not retain
	# construction-only meshes removed by batch_dressing().
	_box_mesh_cache.clear()
	_box_shape_cache.clear()
	if not qa_legacy_interiors:inn_door.setup(self)
	if not qa_legacy_environment:life.setup(self)
	ink.setup(self)
func new_quarter_props() -> void:
	for at in [Vector2(-5.04,-5.22),Vector2(5.15,-2.36),Vector2(-5.01,-9.7),Vector2(5.45,-7.2) if qa_legacy_interiors else Vector2(5.55,-5.15)]:
		var y:=surface_height(at.x,at.y)
		quarter_props.place("MarketCrate","GoodsCrate"+str(at),Vector3(at.x,y,at.y),.08*at.x)
	# cart shafts toward street edge, outside central path and building doors.
	quarter_props.place("MarketCart","MarketCart",ground_point(-4.3,-1.2),PI,Vector3.ONE,Vector3(1.65,.85,1.30))
	quarter_props.place("FirewoodStack","InnWood",ground_point(-4.83,10.65),PI*.5,Vector3.ONE)
	quarter_props.place("FirewoodStack","CooperWood",ground_point(5.5,-10.65),PI*.5,Vector3(.78,.78,.78))
	quarter_props.place("MarketCrate","InnSupplies",ground_point(-4.42,1.35) if qa_legacy_interiors else ground_point(-4.02,2.13),.2)
	quarter_props.place("WillowBasket","EmptyBasket",ground_point(-4.91,-8.8),.3,Vector3(.80,.80,.80))
	quarter_props.place("CooperedCask","CaskDisplay",ground_point(5.40,-9.22),.2)
	# Keep the original story-independent tavern key dressing.
	var copper:=paint("845b45","iron")
	var tavern_key:=box(Vector3(2.98,1.061,6.17),Vector3(.105,.028,.045),copper,false,set_dressing)
	tavern_key.rotation.y=.6

func market_props(boards: Material) -> void:
	var canvas := paint("867d6d","cloth")
	var earth := paint("6c6050","stone")
	var rye := paint("b48450","wood")
	var copper := paint("845b45","iron")
	var chalk := paint("ceb68d","wood")
	# Goods, thresholds and tools suggest separate businesses without blocking the road.
	for data in [Vector3(-5.04,.46,-5.22),Vector3(5.15,.42,-2.36),Vector3(-5.01,.36,-9.7),Vector3(5.45,.40,-7.2)]:
		box(data-Vector3.UP*.13,Vector3(.69,.58,.64),boards,false,set_dressing)
		for y in [-.24,.11]:
			box(data+Vector3(0,y,-.329),Vector3(.72,.065,.037),copper,false,set_dressing)
		round_part(data+Vector3(.02,.31,.05),Vector3(.43,.34,.43),canvas,set_dressing)
	for j in range(4):
		var loaf := round_part(Vector3(-4.9+j*.27,.985,-4.94),Vector3(.23,.135,.19),rye,set_dressing)
		loaf.rotation.y=j*.36
		for i in [-1,0,1]:
			box(loaf.position+Vector3(i*.047,.063,-.008),Vector3(.015,.008,.077),chalk,false,set_dressing)
	for x in [-5.64,5.76]:
		for z in [-3.32,-8.8]:
			box(Vector3(x,.097,z),Vector3(.70,.17,1.55),earth,false,set_dressing)
			box(Vector3(x,.185,z),Vector3(.63,.064,1.48),boards,false,set_dressing)
	box(Vector3(5.52,.83,-9.22),Vector3(1.2,.13,.69),boards,false,set_dressing)
	for x in [-.46,.46]:
		box(Vector3(5.52+x,.42,-9.22),Vector3(.11,.84,.59),boards,false,set_dressing)
	for i in range(3):
		round_part(Vector3(5.21+i*.24,.968,-9.22),Vector3(.19,.17,.19),chalk,set_dressing)
	var tavern_key := box(Vector3(2.98,1.061,6.17),Vector3(.105,.028,.045),copper,false,set_dressing)
	tavern_key.rotation.y=.6



# All imported props are static, share the same 256px source palette, and add
# neither animated bones nor additional lights. Collision uses simple shapes.
func tavern_wood_material() -> StandardMaterial3D:
	if tavern_oak==null:
		tavern_oak=StandardMaterial3D.new()
		tavern_oak.resource_name="Shared weathered oak"
		tavern_oak.albedo_texture=TAVERN_OAK_COLOR
		tavern_oak.normal_enabled=true
		tavern_oak.normal_texture=TAVERN_OAK_NORMAL
		tavern_oak.normal_scale=.58
		tavern_oak.roughness=1.0
		tavern_oak.roughness_texture=TAVERN_OAK_ROUGH
		tavern_oak.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
		tavern_oak.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tavern_oak.cull_mode=BaseMaterial3D.CULL_DISABLED
	return tavern_oak

func place_model(scene: PackedScene, key: String, at: Vector3, heading: float) -> Node3D:
	var prop := scene.instantiate() as Node3D
	prop.name=key
	prop.set_meta("asset_key",key)
	prop.position=at
	prop.rotation.y=heading
	for visual in prop.find_children("*","MeshInstance3D",true,false):
		var mesh_instance := visual as MeshInstance3D
		# Tables and sizeable props must cast their contact and sun shadows.
		# Tiny mugs/trays are excluded to avoid disproportionate shadow work.
		mesh_instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key in ["OakTrestleTable","MarketWell","WarehouseBrazier"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key.begins_with("Oak"):
			for surface in range(mesh_instance.mesh.get_surface_count()):
				var material := mesh_instance.mesh.surface_get_material(surface)
				if is_instance_valid(material) and material.resource_name.begins_with("Weathered oak"):
					mesh_instance.set_surface_override_material(surface,tavern_wood_material())
	add_child(prop)
	return prop

func prop_collision(prop: Node3D, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.position.y=height*.5
	var collider := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius=radius
	cylinder.height=height
	collider.shape=cylinder
	body.add_child(collider)
	prop.add_child(body)

func add_market_models() -> void:
	var well := place_model(MARKET_WELL,"MarketWell",Vector3(-5.31,.04,-11.80),.18)
	prop_collision(well,.68,.94)
	var brazier := place_model(WAREHOUSE_BRAZIER,"WarehouseBrazier",Vector3(2.84,.045,-12.63),-.24)
	prop_collision(brazier,.29,.86)
	# The imported brazier is a physical ember bowl. Visible flame is centred
	# over the coals and shares a single warm local light.
	var hearth := brazier.position+Vector3.UP*.85
	for i in range(3):
		var offset := Vector3((i-1)*.056,0.015*float(i%2),.015*float(i-1))
		var coal_flame := round_part(hearth+offset,Vector3(.070,.16+.03*float(i%2),.064),flame,self)
		coal_flame.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire_light(hearth,1.3,4.0,&"exterior")
	place_model(MARKET_TRAY,"BakeryTray",Vector3(-4.60,.88,-5.21),.09)
	place_model(MARKET_TRAY,"VendorTray",Vector3(4.59,.88,-2.02),-.13)


func register_cottage()->void:
	var r:=cottage_room
	# All fixture pivots are in correctly authored hinge-local coordinates.
	interior_runtime.register_door("cottage-door","дверь мастерской",r.door_pivot,r.door_body,.916,1.858,PI*.5)
	var base:=r.get_node("ChestBaseCollision") as CollisionObject3D
	interior_runtime.register_chest("cottage-chest","сундук ремесленника",r.chest_lid,r.to_global(Vector3(1.43,.88,-1.58)),base,-PI*.5)
	interior_runtime.register_room(&"cottage",r,AABB(Vector3(-10.7,.28,-1.9),Vector3(4.4,2.4,4.4)),[r.room_art])
	var candle:Vector3=r.candle_world()
	fire_light(candle,.46,2.4,&"cottage")
	var hearth:Vector3=r.hearth_world()
	fire_light(hearth,1.25,4.2,&"cottage")
	if is_instance_valid(interior_audio):interior_audio.add_hearth(hearth)

func register_merchant()->void:
	var r:=merchant_room
	var left_body:=r.left_pivot.get_node("LeftLeafCollision") as CollisionObject3D
	var right_body:=r.right_pivot.get_node("RightLeafCollision") as CollisionObject3D
	interior_runtime.register_door("merchant-left","дверь купеческого дома",r.left_pivot,left_body,.696,2.05,PI*.5,1.,"merchant-door")
	interior_runtime.register_door("merchant-right","дверь купеческого дома",r.right_pivot,right_body,.696,2.05,-PI*.5,-1.,"merchant-door")
	var base:=r.chest_body.get_node("ChestPhysicalBase") as CollisionObject3D
	interior_runtime.register_chest("merchant-chest","купеческий сундук",r.lid_pivot,r.chest_world(),base,-1.52)
	interior_runtime.register_room(&"merchant",r,AABB(Vector3(6.39,.19,-8.40),Vector3(4.22,2.94,5.0)),[r.room_visual])
	for candle in r.candle_world_positions():fire_light(candle,.48,2.8,&"merchant")

func interior_box(at:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new()
	var c:=CollisionShape3D.new()
	var shape:=_box_shape(size)
	c.shape=shape
	b.add_child(c)
	add_child(b)
	b.position=at
	return b

func hearth_fire(at:Vector3,zone:StringName,power:float,reach:float)->void:
	# Visible ember glowing in the actual modeled firebox. One registered
	# flickering light per hearth, not arbitrary lamps behind walls.
	for i in range(3):
		var visible_flame:=round_part(at+Vector3((i-1)*.075,.045,0),Vector3(.095,.21+.035*float(i%2),.09),flame,self)
		visible_flame.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire_light(at+Vector3.UP*.15,power,reach,zone)
	if is_instance_valid(interior_audio):interior_audio.add_hearth(at)

func inn_part(path:String,key:String,at:Vector3,high_only:=false)->Node3D:
	var holder:=Node3D.new()
	holder.name=key
	add_child(holder)
	holder.position=at
	var row:Dictionary={"holder":holder,"path":path,"visual":null,"low":false,"high_only":high_only}
	set_inn_part_lod(row,architecture_quality<=1 and not high_only)
	inn_visuals.append(row)
	inn_parts.append(holder)
	return holder

func set_inn_part_lod(row:Dictionary,low:bool)->void:
	var path:="res://assets/interiors/inn/"+String(row.path)+("_LOD1" if low else "")+".glb"
	var packed:=load(path) as PackedScene
	if packed==null:
		push_error("Missing inn visual "+path)
		return
	if is_instance_valid(row.visual):(row.visual as Node3D).free()
	var visual:=packed.instantiate() as Node3D
	(row.holder as Node3D).add_child(visual)
	row.visual=visual
	row.low=low

func update_inn_lod(camera_position:Vector3)->void:
	if inn_visuals.is_empty():return
	var d:=camera_position.distance_to(Vector3(0,1.55,7.2))
	# Existing LOD distances/visual holders are invariant; only economy
	# replacement IO uses the common memory-budget queue.
	if economy_visuals and is_instance_valid(memory_manager):
		if not is_instance_valid(inn_streamer):
			var candidate:=InnInteriorStreamer.new()
			if candidate.configure(memory_manager,inn_visuals):
				candidate.name="InnInteriorStreamer"
				add_child(candidate)
				inn_streamer=candidate
			else:
				candidate.free()
		if is_instance_valid(inn_streamer):
			inn_streamer.update_distance(d,architecture_quality)
			return
	for row in inn_visuals:
		if row.high_only:continue
		var low:bool=architecture_quality<=1 or d>(12. if row.low else 15.)
		if low!=row.low:set_inn_part_lod(row,low)

func build_inn_interior()->void:
	var at:=Vector3(0,0,7.2)
	inn_part("InnStructure","InnTimberAndPlanks",at)
	inn_part("InnFurniture","InnFurniture",at)
	inn_part("InnHearth","InnStoneHearth",at)
	inn_part("InnVessels","InnKitchenVessels",at)
	# Exact occupied footprints, independent from LOD. Leave firebox open on
	# the service side and keep the original Gerd ray clear at z=5.55.
	interior_box(Vector3(1.24,.80,4.30),Vector3(.26,1.49,1.58))
	interior_box(Vector3(1.90,.80,3.64),Vector3(1.58,1.49,.26))
	interior_box(Vector3(1.90,.80,4.96),Vector3(1.58,1.49,.26))
	interior_box(Vector3(1.90,.13,4.30),Vector3(1.58,.15,1.58))
	interior_box(Vector3(3.92,.48,3.415),Vector3(.742,.865,.85))
	interior_box(Vector3(4.185,1.075,7.53),Vector3(.45,1.91,1.82))
	interior_box(Vector3(3.16,1.03,11.18),Vector3(2.30,1.95,.58))
	hearth_fire(Vector3(1.93,.36,4.30),&"tavern",1.45,4.8)
	var chest:=Node3D.new()
	chest.name="InnStorageChest"
	add_child(chest)
	chest.position=Vector3(3.72,.055,10.0)
	var base:=load("res://assets/interiors/inn/InnChestBody.glb") as PackedScene
	chest.add_child(base.instantiate())
	var body:=interior_box(Vector3(3.72,.31,10.0),Vector3(.964,.52,.59))
	var hinge:=Node3D.new()
	hinge.name="InnChestPivot"
	chest.add_child(hinge)
	hinge.position=Vector3(0,.51,.275)
	var lid:=load("res://assets/interiors/inn/InnChestLid.glb") as PackedScene
	hinge.add_child(lid.instantiate())
	interior_runtime.register_chest("inn-chest","сундук припасов",hinge,Vector3(3.72,.66,10.0),body,1.35)
	interior_runtime.register_room(&"tavern",self,AABB(Vector3(-4.46,0.,2.65),Vector3(8.92,3.23,8.98)),inn_parts)

func update_interiors(dt:float,body:CharacterBody3D,crouch:bool)->void:
	if not is_instance_valid(interior_runtime):return
	var actors:Array[Vector3]=[body.global_position]
	for a in _door_actor_roots:
		if is_instance_valid(a) and a.visible and a.has_meta("role") and str(a.get_meta("role"))!="player":actors.append(a.global_position)
	if life.ready and interior_runtime.fixtures.has("inn-door") and not bool(interior_runtime.fixtures["inn-door"].open):
		var approaching:Array[Vector3]=[]
		for id in life.actors:
			var actor:Node3D=life.actors[id]
			if not is_instance_valid(actor) or not actor.visible:continue
			var target_id:=str(life.runtime[id].target)
			if target_id.is_empty():continue
			var spot:Dictionary=life.nav.get_spot(target_id)
			if spot.is_empty():continue
			var p:=to_local(actor.global_position)
			var goal:=to_local(spot.position)
			if (p.z-2.53)*(goal.z-2.53)<0. and absf(p.x)<1.25:approaching.append(actor.global_position)
		inn_door.auto_open_for(approaching,actors)
	interior_runtime.advance(dt,actors)
	if is_instance_valid(interior_audio):
		var eye:=body.global_position+Vector3.UP*1.6
		interior_audio.tick(dt,lighting_zone_at(eye),body,light_director.get_weather(),light_director.get_time(),crouch)

func indoor_target(eye:Vector3,look:Vector3,excluded:RID)->String:
	return interior_runtime.interaction_target(eye,look,excluded) if is_instance_valid(interior_runtime) else ""

func indoor_prompt(key:String)->String:
	return interior_runtime.prompt_label(key) if is_instance_valid(interior_runtime) else ""

func indoor_interact(key:String,player:Vector3)->bool:
	if not is_instance_valid(interior_runtime):return false
	var actors:Array[Vector3]=[player]
	for a in _door_actor_roots:
		if is_instance_valid(a) and a.visible and a.has_meta("role") and str(a.get_meta("role"))!="player":actors.append(a.global_position)
	return interior_runtime.toggle(key,actors)


func apply_cinematic_detail(enabled:bool)->void:
	var factor:=1.5 if enabled else 1.
	for art in architecture_art:art.distance_multiplier=factor
	for art in residence_set.arts:art.distance_multiplier=factor
	if is_instance_valid(fortifications):
		for art in fortifications.arts:art.distance_multiplier=factor
	if is_instance_valid(landmarks):landmarks.detail_multiplier=factor
	if get_viewport()!=null and RenderingServer.get_current_rendering_method()=="gl_compatibility":
		# Restore current base quality, not a stale value captured in another preset.
		get_viewport().msaa_3d=Viewport.MSAA_4X if enabled else (Viewport.MSAA_2X if architecture_quality>=2 else Viewport.MSAA_DISABLED)
