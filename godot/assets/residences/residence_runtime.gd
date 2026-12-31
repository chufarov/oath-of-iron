extends RefCounted
## Closed, authored residential shells keep the exact preexisting footprint
## collision and positional contract. The two playable houses and inn are
## deliberately excluded from this registry.
const BASE:="res://assets/residences/"
const Art=preload("res://assets/architecture/building_art.gd")
const EconomyArt=preload("res://optimization/landmark_memory_art.gd")
const SITES:=[
	{"id":"EastHomeA","at":Vector3(8.3,0.,.7),"size":Vector3(5.2,4.7,4.9),"angle":-PI*.5},
	{"id":"WestHomeA","at":Vector3(-8.3,0.,-5.7),"size":Vector3(5.0,4.6,5.4),"angle":PI*.5},
	{"id":"WestHomeB","at":Vector3(-8.7,0.,-12.1),"size":Vector3(4.8,4.0,5.2),"angle":PI*.5},
	{"id":"EastHomeB","at":Vector3(8.6,0.,-12.0),"size":Vector3(4.8,4.1,4.9),"angle":-PI*.5}
]
var arts:Array[Node3D]=[]
var collision_shells:Array[Node3D]=[]
var used:Dictionary={}
static func available()->bool:
	for site in SITES:
		for suffix in ["","_LOD1"]:
			if not ResourceLoader.exists(BASE+String(site.id)+suffix+".glb","PackedScene"):return false
	return true

func build(world:Node3D,x:float,z:float,w:float,d:float,h:float,level:int)->bool:
	for site in SITES:
		var at:Vector3=site.at
		if not is_equal_approx(x,at.x) or not is_equal_approx(z,at.z):continue
		if site.size.distance_to(Vector3(w,h,d))>.001 or used.has(site.id):return false
		var art:Node3D
		if world.economy_visuals and is_instance_valid(world.memory_manager):
			art=EconomyArt.new()
			art.name=site.id;art.building_type=StringName(site.id)
			if art.configure(world.memory_manager,BASE+String(site.id)+".glb",BASE+String(site.id)+"_LOD1.glb",level):
				world.add_child(art)
				if not art.low_ready:
					world.remove_child(art);art.free();art=null
			else:art.free();art=null
		if not is_instance_valid(art):
			art=Art.new()
			art.name=site.id
			art.building_type=StringName(site.id)
			art.model=load(BASE+String(site.id)+".glb") as PackedScene
			art.low_model=load(BASE+String(site.id)+"_LOD1.glb") as PackedScene
			if art.model==null or art.low_model==null:art.free();return false
			art.quality_level=level
			world.add_child(art)
		art.position=at;art.rotation.y=float(site.angle)
		art.apply_quality(level)
		arts.append(art)
		used[site.id]=true
		# Exactly the same world-sized closed shell used by the old house.
		var shell:Node3D=world.box(at+Vector3.UP*h*.5,Vector3(w,h,d),world.paint("766f61"),true)
		shell.name=String(site.id)+"CollisionShell";shell.hide()
		collision_shells.append(shell)
		return true
	return false

func apply_quality(level:int)->void:
	for art in arts:art.apply_quality(level)

func update_distance(eye:Vector3)->void:
	for art in arts:art.update_distance(eye)

func valid()->bool:
	if arts.size()!=4 or collision_shells.size()!=4:return false
	for art in arts:
		if not is_instance_valid(art.low_visual) or art.triangle_count(true)<=0:return false
		if art.has_method("economy_stats"):
			if not art.low_ready:return false
		elif not is_instance_valid(art.visual) or art.triangle_count(false)<1000 or art.triangle_count(true)>=art.triangle_count(false):return false
	return true

func stats()->Dictionary:
	var out:Dictionary={}
	for art in arts:out[String(art.building_type)]={"high":art.triangle_count(false),"low":art.triangle_count(true),"high_meshes":art.meshes.size(),"low_meshes":art.low_meshes.size(),"streamed":art.has_method("economy_stats"),"high_resident":is_instance_valid(art.visual)}
	return out
