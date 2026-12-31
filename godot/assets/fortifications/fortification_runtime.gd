extends Node3D
## Static authored fortification art; only simple collision volumes and two
## grouped fixture leaves are created at run time. No mesh-per-stone nodes.
const BASE:="res://assets/fortifications/"
const BuildingArt=preload("res://assets/architecture/building_art.gd")
const EconomyArt=preload("res://optimization/landmark_memory_art.gd")
const WALL_Z_N:=-23.8
const WALL_Z_S:=16.3
const PORTAL_HALF:=2.4
const OPEN_HALF:=1.6
const LEAF_WIDTH:=1.58
const PASS_HEIGHT:=3.10
var arts:Array[Node3D]=[]
var pieces:Dictionary={}
var blockers:Array[StaticBody3D]=[]
var gate_root:Node3D
var gate_leaves:Array[Node3D]=[]
var gate_bodies:Array[CollisionObject3D]=[]
var _loaded:Dictionary={}
var quality:=1
var _ready_art:=false
var economy:=false
var _budget:Node
var _low_seeds:Dictionary={}
static func available()->bool:
	for name in ["FortWall","FortWall_LOD1","FortWallShort","FortWallShort_LOD1","TowerHalfTimber","TowerHalfTimber_LOD1","TowerStone","TowerStone_LOD1","Gate","Gate_LOD1","GateLeaf","GateLeaf_LOD1"]:
		if not ResourceLoader.exists(BASE+name+".glb","PackedScene"):return false
	return true

func setup(city:Node3D,level:int,memory_manager:Node=null,economy_mode:=false)->bool:
	if _ready_art:return true
	if not available() or not is_instance_valid(city.interior_runtime):return false
	name="ValdenburgFortifications"
	quality=clampi(level,0,3)
	_budget=memory_manager;economy=economy_mode and is_instance_valid(_budget)
	# North: four full modules, original 24 m skyline coverage.
	for x in [-9.,-3.,3.,9.]:
		_wall("FortWall",Vector3(x,0.,WALL_Z_N),6.)
	# South: 2+2 unscaled modules, exactly 4.8m portal gap.
	for x in [-9.,9.]:_wall("FortWall",Vector3(x,0.,WALL_Z_S),6.)
	for x in [-4.2,4.2]:_wall("FortWallShort",Vector3(x,0.,WALL_Z_S),3.6)
	for z in [WALL_Z_N,WALL_Z_S]:
		_tower("TowerHalfTimber",Vector3(-9.9,0.,z+.12),0. if z==WALL_Z_S else PI)
		_tower("TowerStone",Vector3(9.9,0.,z+.12),0. if z==WALL_Z_S else PI)
	# Gate origin is on the existing wall line, not in the tavern.
	var at:=Vector3(0.,city.surface_height(0.,WALL_Z_S),WALL_Z_S)
	gate_root=Node3D.new();gate_root.name="SouthGate";add_child(gate_root);gate_root.position=at
	_add_art("Gate",gate_root,Vector3.ZERO,0.)
	# An open rectangular clearance fits inside the visual round arch.
	# Jambs and upper structure are static; the two leaves are separate.
	for sign_ in [-1.,1.]:_block(gate_root,Vector3(sign_*2.0,1.55,0.),Vector3(.80,3.10,2.4))
	# Stepped conservative arch envelope. Each segment starts above
	# the highest point of the visible arch in that horizontal interval.
	for ix in range(8):
		var x:float=-1.60+(float(ix)+.5)*.4
		var nearest:=maxf(0.,absf(x)-.20)
		var lower:=PASS_HEIGHT+sqrt(maxf(0.,OPEN_HALF*OPEN_HALF-nearest*nearest))
		_block(gate_root,Vector3(x,(lower+6.)*.5,0.),Vector3(.4,6.-lower,2.4))
	# Whole leaf visual uses hinge-local +X; the opposite leaf is rotated π.
	for i in range(2):
		var pivot:=Node3D.new()
		pivot.name="GateLeft" if i==0 else "GateRight"
		gate_root.add_child(pivot)
		pivot.position=Vector3(-OPEN_HALF if i==0 else OPEN_HALF,0.,0.)
		pivot.rotation.y=0. if i==0 else PI
		_add_art("GateLeaf",pivot,Vector3.ZERO,0.)
		var b:=StaticBody3D.new()
		b.name="LeafCollision";b.collision_layer=1;b.collision_mask=0
		pivot.add_child(b)
		var cs:=CollisionShape3D.new();var shape:=BoxShape3D.new()
		shape.size=Vector3(LEAF_WIDTH,PASS_HEIGHT,.19)
		cs.shape=shape;cs.position=Vector3(LEAF_WIDTH*.5,PASS_HEIGHT*.5,0.)
		b.add_child(cs)
		gate_leaves.append(pivot);gate_bodies.append(b)
		var key:="south-gate-left" if i==0 else "south-gate-right"
		city.interior_runtime.register_door(key,"городские ворота",pivot,b,LEAF_WIDTH,PASS_HEIGHT,PI*.49 if i==0 else -PI*.49,1.,"south-city-gate")
		# Preserve access to the former open exterior route on old saves.
		var row:Dictionary=city.interior_runtime.fixtures[key]
		row.open=true;row.target=row.opened;pivot.rotation.y=float(row.opened)
	# Low seed PackedScenes were shared only during instantiation; the low Mesh refs
	# live on each visual. No economy registry keeps high PackedScenes.
	_low_seeds.clear()
	if economy:_loaded.clear()
	_ready_art=true
	return true

func _scene(id:String)->PackedScene:
	if not _loaded.has(id):_loaded[id]=load(BASE+id+".glb") as PackedScene
	return _loaded[id]

func _add_art(id:String,parent:Node3D,at:Vector3,angle:float)->Node3D:
	var art:Node3D
	var streamed:=economy and id!="GateLeaf"
	if streamed:
		# Keep interactive leaves as original resident art. Closed wall/tower modules
		# and the gate arch are purely visual and safe to stream under stable roots.
		art=EconomyArt.new()
		art.name=id+"_"+str(arts.size())
		art.building_type=StringName(id)
		var low_path:=BASE+id+"_LOD1.glb"
		if not _low_seeds.has(id):_low_seeds[id]=load(low_path) as PackedScene
		if art.configure(_budget,BASE+id+".glb",low_path,quality,true,_low_seeds[id]):
			parent.add_child(art)
			if not art.low_ready:
				parent.remove_child(art);art.free();art=null
		else:art.free();art=null
	if not is_instance_valid(art):
		art=BuildingArt.new()
		art.name=id+"_"+str(arts.size())
		art.building_type=StringName(id)
		art.model=_scene(id)
		var low:=id+"_LOD1"
		if ResourceLoader.exists(BASE+low+".glb","PackedScene"):art.low_model=_scene(low)
		art.quality_level=quality
		parent.add_child(art)
	art.position=at;art.rotation.y=angle
	art.apply_quality(quality)
	arts.append(art)
	pieces[id]=int(pieces.get(id,0))+1
	return art

func _wall(id:String,at:Vector3,width:float)->void:
	var art:=_add_art(id,self,at+Vector3.DOWN*.08,PI if at.z==WALL_Z_S else 0.0)
	# Grounded rigid envelope for the old horizon silhouette; individual
	# stone bevels, battlements and surface seams are rendering geometry.
	_block(art,Vector3(0.,1.82,0.),Vector3(width,3.64,1.20))

func _tower(id:String,at:Vector3,angle:float)->void:
	var art:=_add_art(id,self,at+Vector3.DOWN*.08,angle)
	_block(art,Vector3(0.,2.8,0.),Vector3(3.02,5.6,2.86) if id=="TowerHalfTimber" else Vector3(3.18,5.6,2.92))

func _block(parent:Node3D,at:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new()
	b.name="FortCollision"+str(blockers.size())
	b.collision_layer=1;b.collision_mask=0
	parent.add_child(b);b.position=at
	var shape:=BoxShape3D.new();shape.size=size
	var c:=CollisionShape3D.new();c.shape=shape;b.add_child(c)
	blockers.append(b)
	return b

func apply_quality(level:int)->void:
	quality=clampi(level,0,3)
	for art in arts:art.apply_quality(quality)

func update_distance(eye:Vector3)->void:
	for art in arts:art.update_distance(eye)

func stats()->Dictionary:
	var high:=0;var low:=0;var unique:=0;var streamed:=0;var resident_high:=0
	var seen:Dictionary={}
	for art in arts:
		if art.has_method("triangle_count"):
			var n:=int(art.triangle_count(false))
			if art.has_method("economy_stats"):streamed+=1
			if is_instance_valid(art.visual):resident_high+=1
			high+=n;low+=int(art.triangle_count(true)) if is_instance_valid(art.low_visual) else n
			if n>0 and not seen.has(art.building_type):unique+=n;seen[art.building_type]=true
	return {"pieces":pieces.duplicate(),"instances":arts.size(),"streamed_instances":streamed,"resident_high_instances":resident_high,"high_triangles":high,"low_triangles":low,"unique_high_triangles":unique,"static_collision":blockers.size(),"gate_leaves":gate_leaves.size()}

func legacy_safe_position(p:Vector3)->Vector3:
	# Old versions' horizon walls were visual only. If an old save was
	# inside a newly solid wall, move only that conflicting position to
	# its nearest interior pavement instead of loading inside masonry.
	if p.y>5.6:return p
	for z in [WALL_Z_N,WALL_Z_S]:
		var inward:=1. if z==WALL_Z_N else -1.
		if absf(p.z-z)<1.9 and absf(absf(p.x)-9.9)<1.86:
			p.z=z+inward*2.0
		elif p.y<3.64 and absf(p.x)<12.32 and absf(p.z-z)<.95:
			if z==WALL_Z_S and absf(p.x)<OPEN_HALF-.36:continue
			p.z=z+inward*1.03
	return p
