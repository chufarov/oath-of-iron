extends Node3D
## Ground floor of the original Cottage; transform matches CottageOpen shell.
## Door/lid pivots are actual local coordinates from the GLB and can be
## animated by shared gameplay interaction. Colliders are not visual proxies.
const ROOM_PATH := "res://assets/interiors/cottage/CottageRoom.glb"
const ROOM_LOW_PATH := "res://assets/interiors/cottage/CottageRoom_LOD1.glb"
const RoomStreamer := preload("res://optimization/room_visual_streamer.gd")
const LEAF := preload("CottageDoor.glb")
const LID := preload("CottageChestLid.glb")
const DOOR_HINGE := Vector3(-1.88,.356,2.375)
const CHEST_HINGE := Vector3(1.43,.822,-1.90)
const ENTRY := Vector3(-1.425,.025,3.8)
const CENTER := Vector3(-.72,.38,.80)
var room_art: Node3D
var door_pivot: Node3D
var door_body: AnimatableBody3D
var chest_lid: Node3D
var built := false
var quality := 1

func static_box(key:String,center:Vector3,size:Vector3,rotation_:Vector3=Vector3.ZERO)->StaticBody3D:
	var body:=StaticBody3D.new()
	body.name=key
	var shape:=BoxShape3D.new()
	shape.size=size
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	body.add_child(collider)
	add_child(body)
	body.position=center
	body.rotation=rotation_
	return body

func front_segment(key:String,x0:float,x1:float,y0:float,y1:float)->void:
	static_box(key,Vector3((x0+x1)*.5,(y0+y1)*.5,2.32),Vector3(x1-x0,y1-y0,.35))
func back_segment(key:String,x0:float,x1:float,y0:float,y1:float)->void:
	static_box(key,Vector3((x0+x1)*.5,(y0+y1)*.5,-2.32),Vector3(x1-x0,y1-y0,.35))
func side_segment(key:String,side:float,z0:float,z1:float,y0:float,y1:float)->void:
	static_box(key,Vector3(side*2.32,(y0+y1)*.5,(z0+z1)*.5),Vector3(.35,y1-y0,z1-z0))

func build(level:int=1,open_initial:bool=false,manager:Node=null,economy:=false)->void:
	if built:return
	built=true
	if economy and is_instance_valid(manager):
		var candidate:=RoomStreamer.new()
		if candidate.configure(manager,"cottage",ROOM_PATH,ROOM_LOW_PATH,level):
			candidate.name="AuthoredRoom"
			add_child(candidate)
			if candidate.ready_ok:room_art=candidate
			else:candidate.free()
		else:candidate.free()
	if not is_instance_valid(room_art):
		room_art=(load(ROOM_PATH) as PackedScene).instantiate() as Node3D
		room_art.name="AuthoredRoom"
		add_child(room_art)
	# Exact split wall segments aligned to existing actual front and rear
	# openings. Ground leadlight panes intentionally removed from shell.
	front_segment("FacadeLeftJamb",-2.49,-1.91,0.,2.60)
	front_segment("FacadeDoorHead",-1.91,-.935,2.225,2.60)
	front_segment("FacadeCenterJamb",-.935,-.165,0.,2.60)
	front_segment("FacadeWindowSill",-.165,1.455,0.,1.20)
	front_segment("FacadeWindowHead",-.165,1.455,1.94,2.60)
	front_segment("FacadeRightJamb",1.455,2.49,0.,2.60)
	back_segment("RearWest",-2.49,-.632,0.,2.60)
	back_segment("RearWindowSill",-.632,.332,0.,1.23)
	back_segment("RearWindowHead",-.632,.332,1.87,2.60)
	back_segment("RearEast",.332,2.49,0.,2.60)
	for side in [-1.,1.]:
		var z0:float=-.02 if side<0. else .40
		var z1:float=.86 if side<0. else 1.06
		var lo:float=1.23 if side<0. else 1.28
		side_segment("SideRear"+str(side),side,-2.49,z0,0.,2.60)
		side_segment("SideSill"+str(side),side,z0,z1,0.,lo)
		side_segment("SideHead"+str(side),side,z0,z1,1.84,2.60)
		side_segment("SideFront"+str(side),side,z1,2.49,0.,2.60)
	# Visible room plank floor y=.36, roof/upper decorative storey non-playable.
	static_box("PlankedFloor",Vector3(0,.30,.02),Vector3(4.50,.12,4.52))
	static_box("BeamedCeiling",Vector3(0,2.515,0),Vector3(4.5,.25,4.5))
	# Door threshold rise 0.375m over 1.36m, 15.4-degree walkable ramp:
	# CharacterBody3D can ascend without an unsupported step-up mechanic.
	var slope:=atan2(.375,1.36)
	var top:=Vector3(-1.425,.1725,2.95)
	var normal:=Vector3(0.,cos(slope),sin(slope))
	static_box("WalkableStoneEntry",top-normal*.055,Vector3(1.15,.11,sqrt(1.36*1.36+.375*.375)),Vector3(slope,0.,0.))
	# Furniture obstructs only its actual occupied footprint. No new nav route.
	static_box("HearthBody",Vector3(-.75,1.35,-1.55),Vector3(1.18,1.98,.93))
	static_box("WorkbenchCollision",Vector3(-1.76,.80,-.55),Vector3(.65,.88,1.48))
	static_box("BedCollision",Vector3(1.52,.68,.62),Vector3(1.,.64,2.04))
	static_box("TableCollision",Vector3(.34,.72,-.32),Vector3(.60,.72,.64))
	static_box("StoolCollision",Vector3(.32,.61,.52),Vector3(.42,.50,.42))
	static_box("ChestBaseCollision",Vector3(1.43,.60,-1.58),Vector3(1.03,.48,.68))
	# Leaf is authored in hinge local space and can rotate inward +Y.
	door_pivot=Node3D.new()
	door_pivot.name="CottageDoorPivot"
	door_pivot.position=DOOR_HINGE
	add_child(door_pivot)
	door_body=AnimatableBody3D.new()
	door_body.name="CottageDoorCollider"
	door_body.sync_to_physics=false
	door_pivot.add_child(door_body)
	var ds:=BoxShape3D.new()
	ds.size=Vector3(.93,1.858,.07)
	var dc:=CollisionShape3D.new()
	dc.shape=ds
	dc.position=Vector3(.453,.929,.005)
	door_body.add_child(dc)
	door_pivot.add_child(LEAF.instantiate())
	door_pivot.rotation.y=PI*.5 if open_initial else 0.
	chest_lid=Node3D.new()
	chest_lid.name="CottageChestLidPivot"
	chest_lid.position=CHEST_HINGE
	add_child(chest_lid)
	chest_lid.add_child(LID.instantiate())
	apply_quality(level)

func apply_quality(level:int)->void:
	quality=clampi(level,0,3)
	if not is_instance_valid(room_art):return
	if room_art.has_meta("static_room_stream"):
		room_art.apply_quality(quality)
		return
	var limit:float=[15.,22.,30.,36.][quality]
	for mi in room_art.find_children("*","MeshInstance3D",true,false):
		(mi as MeshInstance3D).visibility_range_end=limit
		(mi as MeshInstance3D).visibility_range_end_margin=2.
		(mi as MeshInstance3D).lod_bias=[.45,.75,1.,1.3][quality]

func doorway_world()->Vector3:
	return to_global(Vector3(-1.425,1.12,2.48))
func inside_world()->Vector3:
	return to_global(CENTER)
func is_inside(point:Vector3)->bool:
	var p:=to_local(point)
	return absf(p.x)<2.13 and absf(p.z)<2.10 and p.y>=.28 and p.y<2.58
func hearth_world()->Vector3:
	return to_global(Vector3(-.75,.65,-1.43))
func candle_world()->Vector3:
	return to_global(Vector3(.37,1.33,-.51))
