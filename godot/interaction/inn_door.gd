extends RefCounted
const LEAF := preload("res://assets/interiors/cottage/CottageDoor.glb")
const KEY_LEFT := "inn-door"
const KEY_RIGHT := "inn-door-right"
const WIDTH := .998
const HEIGHT := 2.185
const HINGE_X := 1.005
const HINGE_Y := .055
const HINGE_Z := 2.53
var host:Node3D
var runtime:Node3D
var holder:Node3D
func setup(world:Node3D)->bool:
	if not is_instance_valid(world) or not is_instance_valid(world.interior_runtime):return false
	if world.qa_legacy_interiors:return false
	host=world
	runtime=world.interior_runtime
	if runtime.fixtures.has(KEY_LEFT) or runtime.fixtures.has(KEY_RIGHT):return runtime.fixtures.has(KEY_LEFT) and runtime.fixtures.has(KEY_RIGHT)
	holder=Node3D.new()
	holder.name="InnDoubleOakDoor"
	world.add_child(holder)
	_leaf(KEY_LEFT,1.0,-HINGE_X,PI*.5)
	_leaf(KEY_RIGHT,-1.0,HINGE_X,-PI*.5)
	return true
func _leaf(key:String,sign_:float,x:float,open_angle:float)->void:
	var pivot:=Node3D.new()
	pivot.name="InnDoorLeft" if sign_>0. else "InnDoorRight"
	holder.add_child(pivot)
	pivot.position=Vector3(x,HINGE_Y,HINGE_Z)
	var body:=AnimatableBody3D.new()
	body.name="DoorPhysicalLeaf"
	body.sync_to_physics=false
	body.collision_layer=1
	body.collision_mask=0
	pivot.add_child(body)
	var visual:=LEAF.instantiate() as Node3D
	visual.transform=Transform3D(Basis(Vector3(sign_*WIDTH/.916,0,0),Vector3(0,HEIGHT/1.858,0),Vector3(0,0,-1.)),Vector3.ZERO)
	body.add_child(visual)
	var shape:=BoxShape3D.new()
	shape.size=Vector3(WIDTH,HEIGHT,.072)
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	collider.position=Vector3(sign_*WIDTH*.5,HEIGHT*.5,0.)
	body.add_child(collider)
	runtime.register_door(key,"дверь трактира",pivot,body,WIDTH,HEIGHT,open_angle,sign_,KEY_LEFT)
	var row:Dictionary=runtime.fixtures[key]
	pivot.rotation.y=float(row.opened)
	row.open=true
	row.target=float(row.opened)

func auto_open_for(npc_positions:Array[Vector3],all_actors:Array[Vector3])->bool:
	if not is_instance_valid(runtime) or not runtime.fixtures.has(KEY_LEFT):return false
	if bool(runtime.fixtures[KEY_LEFT].open):return false
	for actor in npc_positions:
		var p:=host.to_local(actor)
		if absf(p.x)<1.25 and p.z>0.85 and p.z<4.2:return runtime.toggle(KEY_LEFT,all_actors)
	return false
