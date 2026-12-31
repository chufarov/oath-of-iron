extends Node3D
## Four unique authored civic buildings with real ground-floor walkable volumes.
## One static collision body per building, no per-prop update. Visual LOD
## shares the exact invariant collision hulls across both mesh budgets.
const Layout=preload("res://assets/landmarks/landmark_layout.gd")
const Art=preload("res://assets/architecture/building_art.gd")
const EconomyArt=preload("res://optimization/landmark_memory_art.gd")
const BASE:="res://assets/landmarks/"
var sites:Dictionary={}
var arts:Array[Node3D]=[]
var detail_multiplier:=1.0
var economy:=false

static func available()->bool:
	for site in Layout.SITES:
		var id:=String(site.id)
		for suffix in ["","_LOD1"]:
			if not ResourceLoader.exists(BASE+id+suffix+".glb","PackedScene"):return false
		if not FileAccess.file_exists(BASE+id+"_collision.json"):return false
	return true

static func _vector(raw:Variant)->Vector3:
	if not raw is Array or raw.size()!=3:return Vector3.INF
	if not (raw[0] is float or raw[0] is int) or not (raw[1] is float or raw[1] is int) or not (raw[2] is float or raw[2] is int):return Vector3.INF
	return Vector3(float(raw[0]),float(raw[1]),float(raw[2]))

func setup(level:int,memory_manager:Node=null,economy_mode:=false)->bool:
	if not sites.is_empty():return false
	name="CivicLandmarks"
	economy=economy_mode and is_instance_valid(memory_manager)
	if not available():return false
	for site in Layout.SITES:
		var id:=String(site.id)
		var col:Variant=JSON.parse_string(FileAccess.get_file_as_string(BASE+id+"_collision.json"))
		if not col is Array or col.is_empty() or col.size()>180:return false
		var art:Node3D
		if economy:
			art=EconomyArt.new()
			art.name=id;art.building_type=StringName(id)
			if not art.configure(memory_manager,BASE+id+".glb",BASE+id+"_LOD1.glb",level):art.free();return false
			add_child(art)
			if not art.low_ready:return false
		else:
			art=Art.new()
			art.name=id;art.building_type=StringName(id)
			art.model=load(BASE+id+".glb") as PackedScene
			art.low_model=load(BASE+id+"_LOD1.glb") as PackedScene
			art.quality_level=level
			add_child(art)
		art.position=site.at;art.rotation.y=float(site.yaw)
		art.apply_quality(level)
		var body:=StaticBody3D.new()
		body.name="SolidArchitecture"
		body.collision_layer=1
		body.collision_mask=0
		art.add_child(body)
		for row in col:
			if not row is Dictionary:return false
			var center:=_vector(row.get("center"))
			var size:=_vector(row.get("size"))
			if not center.is_finite() or not size.is_finite() or minf(size.x,minf(size.y,size.z))<=0. or size.length()>30. or center.length()>20.:return false
			var shape:=BoxShape3D.new()
			shape.size=size
			var collider:=CollisionShape3D.new()
			collider.name=str(row.get("name","Solid")).validate_node_name()
			collider.shape=shape
			body.add_child(collider,true)
			collider.position=center
		# Optional low-threshold approach, a triangle collider matching the
		# slope built into the authored model. Not a vertical step-up box.
		var ramp_path:=BASE+id+"_entry_ramp.json"
		if FileAccess.file_exists(ramp_path):
			var ramp:Variant=JSON.parse_string(FileAccess.get_file_as_string(ramp_path))
			if not _add_ramp(body,ramp):return false
		arts.append(art)
		sites[id]={"site":site,"art":art,"body":body,"colliders":body.get_child_count()}
	print("LANDMARKS_BUILD_OK ",stats())
	return sites.size()==Layout.SITES.size()

func _add_ramp(body:StaticBody3D,ramp:Variant)->bool:
	if not ramp is Dictionary:return false
	var a:=_vector(ramp.get("outer_left"));var b:=_vector(ramp.get("outer_right"));var c:=_vector(ramp.get("inner_left"));var d:=_vector(ramp.get("inner_right"))
	if not a.is_finite() or not b.is_finite() or not c.is_finite() or not d.is_finite():return false
	if a.distance_to(b)<.8 or a.distance_to(c)<.12:return false
	var mesh:=ConvexPolygonShape3D.new()
	# Closed, shallow wedge below the modeled upper surface. No version-
	# specific backface behavior; static and continuous with flat terrain.
	mesh.points=PackedVector3Array([a,b,c,d,a-Vector3.UP*.06,b-Vector3.UP*.06,c-Vector3.UP*.06,d-Vector3.UP*.06])
	var collider:=CollisionShape3D.new();collider.name="ThresholdRamp";collider.shape=mesh;body.add_child(collider)
	return true

func apply_quality(level:int)->void:
	for art in arts:art.apply_quality(level)

func update_distance(eye:Vector3)->void:
	# Landmark detail is useful when actually approached. Preserve high detail
	# in rooms and at close eye distance; use authored silhouette LOD from the
	# old quarter instead of rendering tiled roofs and furniture at full cost.
	for art in arts:
		var limit:float=[0.,12.,16.,24.][art.quality_level]*detail_multiplier
		if economy:art.update_economy_distance(eye,limit)
		else:
			var d:float=art.global_position.distance_to(eye)
			art.set_low(art.quality_level==0 or d>limit+(-1.5 if art.low_active else 1.5))

func stats()->Dictionary:
	var out:Dictionary={}
	for id in sites:
		var row:Dictionary=sites[id]
		var art:Node3D=row.art
		out[id]={"high":art.triangle_count(false),"low":art.triangle_count(true),"collision_shapes":row.colliders}
	return out

func valid()->bool:
	if sites.size()!=Layout.SITES.size():return false
	for id in sites:
		var row:Dictionary=sites[id]
		var art:Node3D=row.art
		if not is_instance_valid(art.low_visual) or art.triangle_count(true)<=0 or int(row.colliders)<4:return false
		if economy:
			if not art.low_ready:return false
		elif not is_instance_valid(art.visual) or art.triangle_count(false)<1500 or art.triangle_count(true)>=art.triangle_count(false):return false
	return true

func zone_at(point:Vector3)->StringName:
	for id in sites:
		var row:Dictionary=sites[id]
		var p:Vector3=row.art.to_local(point)
		var half:Vector2=row.site.size*.5
		if absf(p.x)<half.x-.22 and absf(p.z)<half.y-.14 and p.y>=-.08 and p.y<3.2:return StringName(String(id).to_lower())
	return &""

func marker_rows()->Array[Dictionary]:
	var out:Array[Dictionary]=[]
	for id in sites:
		var site:Dictionary=sites[id].site
		out.append({"id":id,"title":site.title,"caption":site.caption,"point":Vector2(site.at.x,site.at.z)})
	return out

func legacy_safe_position(point:Vector3)->Vector3:
	# Only migration for older saves that were standing in an added building.
	# Caller performs a true overlap check before moving anyone.
	for id in sites:
		var row:Dictionary=sites[id]
		var p:Vector3=row.art.to_local(point)
		var half:Vector2=row.site.size*.5
		if absf(p.x)<half.x+.25 and absf(p.z)<half.y+.25 and p.y<3.3:
			return row.art.to_global(Vector3(0.,0.,half.y+(.46 if id=="Church" else .80)))
	return point
