extends SceneTree
const World=preload("res://world.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;printerr("INN_DOOR_FAIL ",label)
func _initialize()->void:call_deferred("run")
func ray(city:Node3D)->Dictionary:
	return city.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(.45,1.1,1.4),Vector3(.45,1.1,3.90),1))
func run()->void:
	var city:=World.new()
	root.add_child(city)
	await city.assemble(1,false)
	for i in range(4):await physics_frame
	var r:Node3D=city.interior_runtime
	check(r.fixtures.has("inn-door") and r.fixtures.has("inn-door-right"),"both actual leaves")
	var left:Dictionary=r.fixtures["inn-door"]
	var right:Dictionary=r.fixtures["inn-door-right"]
	check(left.group==right.group and left.open and right.open,"default open group")
	var empty:Array[Vector3]=[]
	var hit:=ray(city)
	check(hit.is_empty() or hit.collider not in [left.body,right.body],"open passage")
	check(r.toggle("inn-door",empty),"close grouped leaves")
	for i in range(45):
		r.advance(1./60.,empty)
		await physics_frame
	hit=ray(city)
	check(not hit.is_empty() and hit.collider==right.body,"closed real leaf collision")
	var blocked:Array[Vector3]=[Vector3(.40,.05,2.7)]
	check(not r.toggle("inn-door",blocked) and not left.open,"blocked sweep refused")
	var npc:Array[Vector3]=[Vector3(0,.05,1.1)]
	check(city.inn_door.auto_open_for(npc,npc),"approaching NPC requests safe opening")
	for i in range(45):
		r.advance(1./60.,npc)
		await physics_frame
	hit=ray(city)
	check(left.open and right.open and (hit.is_empty() or hit.collider not in [left.body,right.body]),"reopen actual passage")
	print("INN_DOOR_RESULT ",checks-failures,"/",checks)
	city.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
