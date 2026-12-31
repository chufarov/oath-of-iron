extends RefCounted
## Authored corridor graph, registry and collision-authoritative resident step.
## No NavigationServer map bake, body replacement, teleports, or quest changes.
## Existing StaticBody children move with actors; layer 1 world collision is
## independently probed by a slightly conservative capsule.
const WORLD_MASK:=1
const FOOT_RADIUS:=.265
const PLAYER_SPACE:=.72
const NPC_SPACE:=.61
const ARRIVE_RADIUS:=.11
const SEGMENT_LENGTH:=.62
const GRAPH_REACH:=3.15
var world:Node3D
var _capsule:=CapsuleShape3D.new()
var _overlap:=PhysicsShapeQueryParameters3D.new()
var _motion:=PhysicsShapeQueryParameters3D.new()
var _spots:Dictionary={}
var _owners:Dictionary={}
var _reservation:Dictionary={}
var _movement:Dictionary={}
var _nodes:Array[Vector3]=[]
var _adjacency:Array[Array]=[]
var _edge_cache:Dictionary={}
var _virtual:Array[Dictionary]=[]
var _initialized:=false
var _edge_jobs:Array[Vector2i]=[]
var _warm_cursor:=0
var _routing_budget_us:=-1


func setup(host:Node3D)->void:
	world=host
	_capsule.radius=FOOT_RADIUS
	_capsule.height=1.62
	for query in [_overlap,_motion]:
		query.shape=_capsule
		query.collision_mask=WORLD_MASK
		query.collide_with_bodies=true
		query.collide_with_areas=false
		query.margin=.008
	_spots.clear()
	_owners.clear()
	_reservation.clear()
	_movement.clear()
	_nodes.clear()
	_adjacency.clear()
	_edge_cache.clear()
	_edge_jobs.clear()
	_warm_cursor=0
	_routing_budget_us=-1
	_virtual.clear()
	_register_spots()
	_register_corridors()
	_initialized=true

func _local_foot(x:float,z:float)->Vector3:
	# The existing walkable inn floor is physically at .055 m. Its open
	# doorway is a shallow threshold, rather than a terrain-height teleport.
	var y:=float(world.call("surface_height",x,z))+.02 if world.has_method("surface_height") else .02
	if absf(x)<4.42 and z>2.70 and z<11.62:y=.055
	elif absf(x)<1.02 and z>=2.40 and z<=2.70:y=lerpf(y,.055,(z-2.40)/.30)
	return Vector3(x,y,z)

func _pt(x:float,z:float)->Vector3:
	return world.to_global(_local_foot(x,z))

func _ground(point:Vector3)->Vector3:
	var p:=world.to_local(point)
	return _pt(p.x,p.z)

func _spot(key:String,role:String,action:String,x:float,z:float,heading:Variant=null)->void:
	_spots[key]={"key":key,"owner_role":role,"action":action,"position":_pt(x,z),"facing":heading}

func _register_spots()->void:
	# Story-relevant residents remain within a short walk of their established
	# interaction anchor. No fabricated private dwelling or work animation.
	_spot("ger.work","ger","work",2.75,5.51,PI)
	_spot("ger.work_alt","ger","work",3.30,5.51,PI)
	_spot("ger.supplies","ger","supplies",3.42,4.79,PI*.5)
	_spot("ger.break","ger","break",3.46,5.53,-PI*.5)
	_spot("ger.rest","ger","rest",3.48,4.18,-PI*.5)
	_spot("ger.social","ger","social",2.26,5.52,null)
	_spot("ger.meal","ger","meal",3.28,5.42,PI)
	_spot("vendor.work","vendor","work",3.65,-1.1,0.)
	_spot("vendor.supplies","vendor","supplies",3.17,-1.22,0.)
	_spot("vendor.break","vendor","break",4.45,-.70,0.)
	_spot("vendor.shelter","vendor","shelter",3.98,-1.20,0.)
	_spot("vendor.social","vendor","social",2.91,-.76,null)
	_spot("vendor.meal","vendor","meal",4.13,-.65,0.)
	_spot("vendor.rest","vendor","rest",4.63,-.82,null)
	_spot("watch.patrol","watch","patrol",-3.25,-4.32,null)
	_spot("watch.patrol_gate","watch","patrol",-2.72,-4.10,null)
	_spot("watch.work","watch","work",-2.72,-4.10,PI*.5)
	_spot("watch.break","watch","break",-3.25,-3.40,PI*.5)
	_spot("watch.social","watch","social",-2.25,-4.92,null)
	_spot("watch.meal","watch","meal",-2.86,-3.70,null)
	_spot("watch.rest","watch","rest",-3.18,-3.84,null)
	_spot("rup.work","rup","work",2.02,-15.73,PI*.5)
	_spot("rup.supplies","rup","supplies",1.58,-17.15,PI*.5)
	_spot("rup.break","rup","break",2.13,-16.90,null)
	_spot("rup.rest","rup","rest",1.54,-15.08,null)
	_spot("rup.meal","rup","meal",1.78,-16.34,null)
	# Existing local residents' workplaces, safe alternative waypoints and
	# nearby market/rest places. "Meal" is a standing destination only:
	# director must use a supported animation, not claim actual food.
	_spot("porter.work","porter","work",-1.1,-10.1,null)
	_spot("porter.supplies","porter","supplies",-.2,-11.2,0.)
	_spot("porter.load","porter","work",-4.05,-10.15,null)
	_spot("porter.break","porter","break",-2.90,-9.37,null)
	_spot("porter.meal","porter","meal",-2.20,-7.32,null)
	_spot("porter.social","porter","social",-.96,-6.90,null)
	_spot("porter.shelter","porter","shelter",.36,-14.72,0.)
	_spot("cooper.work","cooper","work",4.85,-9.6,PI*.5)
	_spot("cooper.supplies","cooper","supplies",4.51,-10.31,-PI*.5)
	_spot("cooper.break","cooper","break",4.69,-7.0,null)
	_spot("cooper.social","cooper","social",4.23,-6.20,null)
	_spot("cooper.meal","cooper","meal",2.45,-7.25,null)
	_spot("cooper.rest","cooper","rest",4.56,-8.36,null)
	_spot("baker.work","baker","work",-4.3,-6.02,PI)
	_spot("baker.supplies","baker","supplies",-4.12,-8.60,-PI*.5)
	_spot("baker.break","baker","break",-4.55,-7.58,null)
	_spot("baker.meal","baker","meal",-2.62,-7.02,null)
	_spot("baker.social","baker","social",-3.45,-6.65,null)
	_spot("baker.rest","baker","rest",-4.30,-9.02,null)
	# Capacity-one shared destinations for actual common areas. Shelter spots
	# sit under the real tavern ceiling, off the open entrance passage;
	# social spots are adjacent standing places, not fabricated seats.
	_spot("shared.inn_shelter_w","locals_shared","shelter",-1.55,3.35,null)
	_spot("shared.inn_shelter_e","locals_shared","shelter",1.42,3.10,null)
	_spot("shared.market_social_w","locals_shared","social",-2.20,-6.55,null)
	_spot("shared.market_social_e","locals_shared","social",-.95,-6.55,null)
	# Real decorative objects sometimes intentionally have no gameplay
	# collider. Conservative planar footprints keep pedestrians out of art.
	# Do not create physical objects; these are planning-only keep-outs.
	for row in [[-5.04,-5.22,.44],[5.15,-2.36,.44],[-5.01,-9.7,.44],[5.55,-5.15,.44],[-4.02,2.13,.44],[-4.91,-8.8,.29],[5.40,-9.22,.32],[5.50,-10.65,.48],[-4.83,10.65,.65],[-3.85,11.0,.32],[-3.2,11.02,.32],[3.8,-11.55,.32],[4.43,-11.25,.32]]:
		_virtual.append({"point":Vector2(row[0],row[1]),"radius":float(row[2])+FOOT_RADIUS})

func spots_for(actor_key:String)->Array[String]:
	var result:Array[String]=[]
	for key in _spots:
		var role:=String(_spots[key].owner_role)
		if role==actor_key or (role=="locals_shared" and actor_key in ["porter","cooper","baker"]):result.append(String(key))
	return result

func get_spot(key:String)->Dictionary:
	return _spots[key].duplicate() if _spots.has(key) else {}

func available(actor:Node3D,key:String)->bool:
	if not is_instance_valid(actor) or not _spots.has(key):return false
	var occupied:=int(_owners.get(key,0))
	return occupied==0 or occupied==actor.get_instance_id() or not is_instance_id_valid(occupied)

func can_stand(actor:Node3D,position:Vector3)->bool:
	if not _initialized or not is_instance_valid(actor):return false
	var foot:=_ground(position)
	return absf(foot.y-position.y)<.25 and _visual_clear(foot,foot) and _overlaps(foot).is_empty()

func reserve(actor:Node3D,key:String)->bool:
	if not is_instance_valid(actor) or not _spots.has(key):return false
	var id:=actor.get_instance_id()
	var occupied:=int(_owners.get(key,0))
	if occupied!=0 and occupied!=id and is_instance_id_valid(occupied):return false
	# Only release a previous slot after the new reservation is confirmed.
	var former:=String(_reservation.get(id,""))
	if not former.is_empty() and former!=key and int(_owners.get(former,0))==id:
		_owners.erase(former)
	_owners[key]=id
	_reservation[id]=key
	return true

func release(actor:Node3D)->void:
	if not is_instance_valid(actor):return
	var id:=actor.get_instance_id()
	var key:=String(_reservation.get(id,""))
	if not key.is_empty() and int(_owners.get(key,0))==id:_owners.erase(key)
	_reservation.erase(id)

func cancel(actor:Node3D)->void:
	if is_instance_valid(actor):_movement.erase(actor.get_instance_id())

func debug_route(actor:Node3D)->PackedVector3Array:
	if not is_instance_valid(actor):return PackedVector3Array()
	var state:Dictionary=_movement.get(actor.get_instance_id(),{})
	if state.is_empty():return PackedVector3Array()
	var path:PackedVector3Array=state.path
	return path.duplicate()

func _add_node(at:Vector3)->int:
	for i in range(_nodes.size()):
		if _nodes[i].distance_squared_to(at)<.0225:return i
	_nodes.append(at)
	_adjacency.append([])
	return _nodes.size()-1

func _link(a:int,b:int)->void:
	if a==b:return
	if b not in _adjacency[a]:_adjacency[a].append(b)
	if a not in _adjacency[b]:_adjacency[b].append(a)

func _register_corridors()->void:
	# Explicit pedestrian lanes, not a featureless grid. At each junction,
	# candidate visibility connections are bounded to local corridors and must
	# pass the actual capsule sweep against world geometry before graph use.
	var lanes:Array=[
		[Vector2(0,-12.1),Vector2(0,-10.1),Vector2(0,-8.0),Vector2(0,-6.0),Vector2(0,-4.),Vector2(0,-2.),Vector2(0,0.),Vector2(0,1.8),Vector2(0,2.85),Vector2(0,4.),Vector2(0,5.55),Vector2(0,7.50),Vector2(0,9.3)],
		[Vector2(-2.25,-11.2),Vector2(-2.25,-9.5),Vector2(-2.25,-7.2),Vector2(-2.25,-5.65),Vector2(-2.25,-3.3),Vector2(-2.25,-1.2),Vector2(-2.25,.8)],
		[Vector2(2.1,-11.),Vector2(2.1,-8.4),Vector2(2.1,-6.1),Vector2(2.1,-4.8),Vector2(2.1,-3.),Vector2(2.1,-.8),Vector2(2.1,1.)],
		[Vector2(4.12,-10.65),Vector2(4.12,-8.2),Vector2(4.12,-6.2)],
		[Vector2(-4.2,-10.65),Vector2(-4.2,-8.50),Vector2(-4.2,-6.1)],
		[Vector2(0,-12.1),Vector2(0,-13.3),Vector2(0,-14.5),Vector2(1.4,-15.6),Vector2(1.4,-17.6)],
		[Vector2(0,5.55),Vector2(1.,5.55),Vector2(2.15,5.55),Vector2(3.30,5.55),Vector2(3.45,4.75),Vector2(3.48,4.18)]
	]
	for lane in lanes:
		var prev:=-1
		for p in lane:
			var i:=_add_node(_pt(p.x,p.y))
			if prev>=0:_link(prev,i)
			prev=i
	for key in _spots:_add_node(_spots[key].position)
	for i in range(_nodes.size()):
		for j in range(i+1,_nodes.size()):
			if _nodes[i].distance_squared_to(_nodes[j])<=GRAPH_REACH*GRAPH_REACH:_link(i,j)
	for i in range(_adjacency.size()):
		for j in _adjacency[i]:
			if i<int(j):_edge_jobs.append(Vector2i(i,j))

## Call once per director physics tick; only planning cost consumes budget.
## Individual physics queries cannot be preempted, so this is a soft cap.
func begin_tick(budget_usec:=1600)->void:
	_routing_budget_us=maxi(0,budget_usec)

## Optional background edge certification. Call after ordinary movement from
## physics, never in startup before colliders enter the space.
func warmup(max_edges:=2,budget_usec:=500)->bool:
	if not _initialized:return false
	if _routing_budget_us==0:return false
	var start:=Time.get_ticks_usec()
	var checks:=0
	while _warm_cursor<_edge_jobs.size() and checks<max_edges:
		if Time.get_ticks_usec()-start>=budget_usec:break
		var pair:=_edge_jobs[_warm_cursor]
		_warm_cursor+=1
		var key:="%d:%d"%[pair.x,pair.y]
		if _edge_cache.has(key):continue
		_edge(pair.x,pair.y)
		checks+=1
	return _warm_cursor>=_edge_jobs.size()

func _plane(point:Vector3)->Vector2:
	var p:=world.to_local(point)
	return Vector2(p.x,p.z)

static func _distance_segment(p:Vector2,a:Vector2,b:Vector2)->float:
	var d:=b-a
	var t:=clampf((p-a).dot(d)/d.length_squared(),0.,1.) if d.length_squared()>.000001 else 0.
	return p.distance_to(a+d*t)

func _visual_clear(a:Vector3,b:Vector3)->bool:
	var u:=_plane(a)
	var v:=_plane(b)
	for item in _virtual:
		var p:Vector2=item.point
		var r:float=item.radius
		var start_dist:=u.distance_to(p)
		if _distance_segment(p,u,v)<r:
			# A legacy spawn inside a decorative footprint may only move outward.
			if start_dist<r and v.distance_to(p)>start_dist+.0001 and (v-u).dot(u-p)>0.:continue
			return false
	return true

func _probe_at(feet:Vector3)->Vector3:return feet+Vector3.UP*.87

func _overlaps(feet:Vector3)->Array[Dictionary]:
	_overlap.transform=Transform3D(Basis.IDENTITY,_probe_at(feet))
	_overlap.motion=Vector3.ZERO
	return world.get_world_3d().direct_space_state.intersect_shape(_overlap,8)

func _physical_segment(a:Vector3,b:Vector3,start_certified:=false)->bool:
	if not start_certified and not _overlaps(a).is_empty():return false
	_motion.transform=Transform3D(Basis.IDENTITY,_probe_at(a))
	_motion.motion=_probe_at(b)-_probe_at(a)
	var result:=world.get_world_3d().direct_space_state.cast_motion(_motion)
	return result.size()>=2 and result[0]>=.999 and _overlaps(b).is_empty()

func _clear_path(a:Vector3,b:Vector3)->bool:
	if not _visual_clear(a,b):return false
	var length:=Vector2(a.x-b.x,a.z-b.z).length()
	var count:=maxi(1,int(ceil(length/SEGMENT_LENGTH)))
	var start:=_ground(a)
	if not _overlaps(start).is_empty():return false
	for i in range(1,count+1):
		var next:=_ground(a.lerp(b,float(i)/float(count)))
		if absf(next.y-start.y)>.28 or not _physical_segment(start,next,true):return false
		start=next
	return true

func _edge(a:int,b:int)->bool:
	var key:="%d:%d"%[mini(a,b),maxi(a,b)]
	if not _edge_cache.has(key):_edge_cache[key]=_clear_path(_nodes[a],_nodes[b])
	return bool(_edge_cache[key])

func _escape_start(actor:Node3D,target:Vector3)->Vector3:
	# Existing invisible guard begins partly inside the old booth's physical
	# counter. Recover only by a small, outward sweep toward a verified free
	# endpoint; never relocate through another solid or teleport.
	var feet:=_ground(actor.global_position)
	var original:=_overlaps(feet)
	if original.is_empty():return feet
	# Guard's legacy pose at (-3.6,-4.6) intersects the existing bakery
	# counter. Permit only its known outward quadrant and no general recovery
	# through arbitrary walls; invalid saved locations are rejected instead.
	var local:=world.to_local(feet)
	if actor.get_meta("role","")!="watch" or Vector2(local.x+3.6,local.z+4.6).length()>.40:
		return Vector3.INF
	var original_ids:Dictionary={}
	for hit in original:original_ids[hit.rid]=true
	var best:=Vector3.INF
	var best_score:=INF
	for length in [.28,.42,.58,.72]:
		for i in range(16):
			var angle:=TAU*float(i)/16.
			if cos(angle)<-.001 or sin(angle)<-.001:continue
			var endpoint:=_ground(feet+Vector3(cos(angle)*length,0,sin(angle)*length))
			if not _visual_clear(feet,endpoint) or not _overlaps(endpoint).is_empty():continue
			var known:=true
			for j in range(1,7):
				for hit in _overlaps(_ground(feet.lerp(endpoint,float(j)/6.))):
					if not original_ids.has(hit.rid):known=false
				if not known:break
			if not known:continue
			var score:float=length+endpoint.distance_to(target)*.15
			if score<best_score:
				best_score=score
				best=endpoint
		if best!=Vector3.INF:break
	return best

func find_path(actor:Node3D,target:Vector3)->PackedVector3Array:
	if not _initialized or not is_instance_valid(actor):return PackedVector3Array()
	var start:=_ground(actor.global_position)
	var finish:=_ground(target)
	if not _overlaps(finish).is_empty():return PackedVector3Array()
	if not _overlaps(start).is_empty():
		var escape:=_escape_start(actor,finish)
		if escape==Vector3.INF:return PackedVector3Array()
		# Return only the explicit escape waypoint. Once clear, advance will
		# compute the full graph path instead of sweeping from inside a solid.
		return PackedVector3Array([escape])
	if _clear_path(start,finish):return PackedVector3Array([finish])
	# Dijkstra over lazily certified authored links, plus temporary start and
	# target visibility connectors. The graph is fixed, not a patrol loop.
	var n:=_nodes.size()
	var dist:=PackedFloat64Array()
	dist.resize(n)
	dist.fill(INF)
	var prev:=PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var visited:=PackedByteArray()
	visited.resize(n)
	var nearest:Array[int]=[]
	for i in range(n):
		if start.distance_to(_nodes[i])<=GRAPH_REACH+1.:nearest.append(i)
	nearest.sort_custom(func(a:int,b:int):return start.distance_squared_to(_nodes[a])<start.distance_squared_to(_nodes[b]))
	for i in nearest.slice(0,10):
		if _clear_path(start,_nodes[i]):dist[i]=start.distance_to(_nodes[i])
	var best:=-1
	var best_total:=INF
	for _iteration in range(n):
		var current:=-1
		var best_estimate:=INF
		for i in range(n):
			var estimate:=dist[i]+_nodes[i].distance_to(finish)
			if visited[i]==0 and estimate<best_estimate:
				current=i
				best_estimate=estimate
		if current<0 or best_estimate>=best_total:break
		var current_distance:=dist[current]
		visited[current]=1
		var finish_dist:=_nodes[current].distance_to(finish)
		if finish_dist<=GRAPH_REACH+1. and current_distance+finish_dist<best_total and _clear_path(_nodes[current],finish):
			best=current
			best_total=current_distance+finish_dist
		for adjacent in _adjacency[current]:
			var neighbour:int=adjacent
			if visited[neighbour]!=0:continue
			var cost:=current_distance+_nodes[current].distance_to(_nodes[neighbour])
			if cost<dist[neighbour] and _edge(current,neighbour):
				dist[neighbour]=cost
				prev[neighbour]=current
	if best<0:return PackedVector3Array()
	var path:=PackedVector3Array([finish])
	var cursor:=best
	while cursor>=0:
		path.insert(0,_nodes[cursor])
		cursor=prev[cursor]
	# Remove unnecessary close/line-of-sight corners while maintaining
	# collision certification. No diagonal shortcut through architecture.
	var simplified:=PackedVector3Array()
	var anchor:=start
	var index:=0
	while index<path.size():
		var far:=index
		for k in range(index+1,path.size()):
			if not _clear_path(anchor,path[k]):break
			far=k
		if anchor.distance_to(path[far])>.05:simplified.append(path[far])
		anchor=path[far]
		index=far+1
	return simplified

# Production route planning is time sliced. Diagnostic find_path remains
# synchronous for validation scripts; advance never calls it for a long route.
func _new_plan(start:Vector3,finish:Vector3)->Dictionary:
	var n:=_nodes.size()
	var distances:=PackedFloat64Array();distances.resize(n);distances.fill(INF)
	var previous:=PackedInt32Array();previous.resize(n);previous.fill(-1)
	var visited:=PackedByteArray();visited.resize(n)
	var candidates:Array[int]=[]
	for i in range(n):
		if start.distance_to(_nodes[i])<=GRAPH_REACH+1.:candidates.append(i)
	candidates.sort_custom(func(a:int,b:int):return start.distance_squared_to(_nodes[a])<start.distance_squared_to(_nodes[b]))
	return {"phase":"direct","start":start,"finish":finish,"dist":distances,"prev":previous,"visited":visited,"candidates":candidates.slice(0,10),"connect":0,"current":-1,"edge":-1,"best":-1,"total":INF}

func _build_planned_path(plan:Dictionary)->PackedVector3Array:
	var cursor:=int(plan.best)
	if cursor<0:return PackedVector3Array()
	var path:=PackedVector3Array([plan.finish])
	var previous:PackedInt32Array=plan.prev
	while cursor>=0:
		path.insert(0,_nodes[cursor])
		cursor=previous[cursor]
	# Only remove duplicated/near-zero vertices. Each retained link was
	# certified; do not make a costly unbudgeted arbitrary shortcut.
	var cleaned:=PackedVector3Array()
	var anchor:Vector3=plan.start
	for p in path:
		if anchor.distance_to(p)>.045:
			cleaned.append(p)
			anchor=p
	return cleaned

func _plan_slice(plan:Dictionary,actor:Node3D)->Dictionary:
	if _routing_budget_us==0:return {"done":false}
	var started:=Time.get_ticks_usec()
	var allotment:=900 if _routing_budget_us<0 else mini(900,_routing_budget_us)
	var finish:Vector3=plan.finish
	var start:Vector3=plan.start
	var distances:PackedFloat64Array=plan.dist
	var previous:PackedInt32Array=plan.prev
	var visited:PackedByteArray=plan.visited
	var done:=false
	var result:=PackedVector3Array()
	var work:=0
	while not done and work<12 and (work==0 or Time.get_ticks_usec()-started<allotment):
		work+=1
		match String(plan.phase):
			"direct":
				if not _overlaps(finish).is_empty():done=true;break
				if not _overlaps(start).is_empty():
					var escape:=_escape_start(actor,finish)
					if escape!=Vector3.INF:result=PackedVector3Array([escape])
					done=true;break
				# Nearby common activities don't wait for graph work. Long
				# activities use certified corridors rather than one long cast.
				if start.distance_to(finish)<=GRAPH_REACH and _clear_path(start,finish):
					result=PackedVector3Array([finish]);done=true;break
				plan.phase="connect"
			"connect":
				var candidates:Array=plan.candidates
				var i:=int(plan.connect)
				if i>=candidates.size():plan.phase="search";continue
				var node:int=candidates[i]
				plan.connect=i+1
				if _clear_path(start,_nodes[node]):distances[node]=start.distance_to(_nodes[node])
			"search":
				var current:=int(plan.current)
				if current<0:
					var estimate:=INF
					for i in range(_nodes.size()):
						var f:=distances[i]+_nodes[i].distance_to(finish)
						if visited[i]==0 and f<estimate:
							estimate=f;current=i
					if current<0 or estimate>=float(plan.total):
						done=true
						plan.prev=previous
						result=_build_planned_path(plan)
						break
					visited[current]=1
					plan.current=current
					plan.edge=-1
				var edge_index:=int(plan.edge)
				if edge_index<0:
					plan.edge=0
					var finish_dist:=_nodes[current].distance_to(finish)
					if finish_dist<=GRAPH_REACH+1. and distances[current]+finish_dist<float(plan.total) and _clear_path(_nodes[current],finish):
						plan.best=current
						plan.total=distances[current]+finish_dist
					continue
				if edge_index>=_adjacency[current].size():
					plan.current=-1
					continue
				var neighbour:int=_adjacency[current][edge_index]
				plan.edge=edge_index+1
				if visited[neighbour]!=0:continue
				var cost:=distances[current]+_nodes[current].distance_to(_nodes[neighbour])
				if cost<distances[neighbour] and _edge(current,neighbour):
					distances[neighbour]=cost
					previous[neighbour]=current
	plan.dist=distances
	plan.prev=previous
	plan.visited=visited
	if _routing_budget_us>=0:_routing_budget_us=maxi(0,_routing_budget_us-(Time.get_ticks_usec()-started))
	return {"done":done,"path":result}

func _personal_clear(a:Vector3,b:Vector3,actor:Node3D,player:Vector3,others:Array)->bool:
	var u:=Vector2(a.x,a.z)
	var v:=Vector2(b.x,b.z)
	if player!=Vector3.INF:
		var p:=Vector2(player.x,player.z)
		if _distance_segment(p,u,v)<PLAYER_SPACE:
			if not (u.distance_to(p)<PLAYER_SPACE and v.distance_to(p)>u.distance_to(p)+.0001 and (v-u).dot(u-p)>0.):return false
	for other in others:
		if not is_instance_valid(other) or other==actor or not (other is Node3D) or not other.visible:continue
		var p:=Vector2(other.global_position.x,other.global_position.z)
		if _distance_segment(p,u,v)<NPC_SPACE:
			if not (u.distance_to(p)<NPC_SPACE and v.distance_to(p)>u.distance_to(p)+.0001 and (v-u).dot(u-p)>0.):return false
	return true

func _result(status:String,velocity:=Vector3.ZERO,reason:="")->Dictionary:
	return {"status":status,"velocity":velocity,"speed":Vector2(velocity.x,velocity.z).length(),"reason":reason}

func _detour(a:Vector3,destination:Vector3,actor:Node3D,player:Vector3,others:Array)->Vector3:
	var toward:=destination-a
	toward.y=0.
	if toward.length_squared()<.001:return Vector3.INF
	toward=toward.normalized()
	var lateral:=toward.cross(Vector3.UP)
	# Pure lateral/backward choices are essential when already at the
	# edge of someone else's personal radius: a forward sidestep can still
	# initially move toward that person although its endpoint is clear.
	for distance in [.85,1.20,1.55]:
		for shift in [0.,-.25,.25]:
			for side in [1.,-1.]:
				var alternate:=_ground(a+lateral*side*distance+toward*shift)
				if _visual_clear(a,alternate) and _personal_clear(a,alternate,actor,player,others) and _personal_clear(alternate,destination,actor,player,others) and _clear_path(a,alternate) and _clear_path(alternate,destination):
					return alternate
	return Vector3.INF

func _escape_step_clear(a:Vector3,b:Vector3)->bool:
	var before:=_overlaps(a)
	if before.is_empty():return _physical_segment(a,b)
	var known:Dictionary={}
	for hit in before:known[hit.rid]=true
	for hit in _overlaps(b):
		if not known.has(hit.rid):return false
	# Only used along a precomputed, sampled escape waypoint.
	return true

func advance(actor:Node3D,target:Vector3,speed:float,dt:float,player_position:Vector3,others:Array)->Dictionary:
	if not _initialized or not is_instance_valid(actor) or dt<=0. or speed<=0.:return _result("blocked",Vector3.ZERO,"invalid")
	var safe_dt:=minf(dt,.10)
	var id:=actor.get_instance_id()
	var here:=_ground(actor.global_position)
	var destination:=_ground(target)
	if Vector2(here.x-destination.x,here.z-destination.z).length()<=ARRIVE_RADIUS:
		_movement.erase(id)
		return _result("arrived")
	var state:Dictionary=_movement.get(id,{})
	if state.is_empty() or (state.target as Vector3).distance_squared_to(destination)>.0225:
		state={"target":destination,"path":PackedVector3Array(),"index":0,"retry":0.,"escape":false,"blocked":0.,"planner":{}}
		_movement[id]=state
	state.retry=maxf(0.,float(state.retry)-safe_dt)
	var path:PackedVector3Array=state.path
	if path.is_empty() or int(state.index)>=path.size():
		if float(state.retry)>0.:return _result("blocked",Vector3.ZERO,"retry")
		var planner:Dictionary=state.planner
		if planner.is_empty():
			state.escape=not _overlaps(here).is_empty()
			planner=_new_plan(here,destination)
			state.planner=planner
		var slice:=_plan_slice(planner,actor)
		if not bool(slice.done):return _result("blocked",Vector3.ZERO,"planning")
		state.planner={}
		path=slice.path
		state.path=path
		state.index=0
		if path.is_empty():
			state.retry=.75+float(id%7)*.035
			return _result("blocked",Vector3.ZERO,"no_static_route")
	var waypoint:Vector3=path[int(state.index)]
	if Vector2(here.x-waypoint.x,here.z-waypoint.z).length()<=.075:
		state.index=int(state.index)+1
		if int(state.index)>=path.size():
			state.path=PackedVector3Array()
			return _result("moving",Vector3.ZERO,"replan")
		waypoint=path[int(state.index)]
	var horizontal:=Vector2(waypoint.x-here.x,waypoint.z-here.z)
	var step_distance:=minf(horizontal.length(),speed*safe_dt)
	var direction:=horizontal.normalized()
	var proposed:=_ground(here+Vector3(direction.x*step_distance,0.,direction.y*step_distance))
	var physics_ok:bool=_escape_step_clear(here,proposed) if bool(state.escape) else _physical_segment(here,proposed)
	var personal_ok:=_personal_clear(here,proposed,actor,player_position,others)
	if not physics_ok or not personal_ok or not _visual_clear(here,proposed):
		state.blocked=float(state.blocked)+safe_dt
		if float(state.blocked)>.35 and float(state.retry)<=0.:
			if personal_ok and not physics_ok:
				# Static obstacle changed (e.g. shutter): invalidate conservative
				# graph certificates before re-search. Never open a door implicitly.
				_edge_cache.clear()
				_warm_cursor=0
				state.path=PackedVector3Array()
				state.planner={}
			elif not bool(state.escape):
				# A stationary resident may occupy an intermediate graph node.
				# Skip that node only when a later certified destination has
				# a freshly tested clear segment or safe lateral bypass.
				var routed:=false
				var first:=int(state.index)
				var last:=mini(path.size()-1,first+2)
				for future in range(last,first-1,-1):
					var next:Vector3=path[future]
					if _personal_clear(here,next,actor,player_position,others) and _clear_path(here,next):
						state.index=future
						routed=true
						break
					var side:=_detour(here,next,actor,player_position,others)
					if side!=Vector3.INF:
						path.insert(future,side)
						state.path=path
						state.index=future
						routed=true
						break
				if not routed:state.path=PackedVector3Array()
			state.retry=.32+float(id%5)*.045
			state.blocked=0.
		return _result("blocked",Vector3.ZERO,"personal_space" if not personal_ok else "solid_clearance")
	# The sole transform write is a checked, speed-limited horizontal step.
	# Ground corrections follow actual terrain/inn floor, not destination Y.
	var previous:=actor.global_position
	actor.global_position=proposed
	var velocity:Vector3=(actor.global_position-previous)/safe_dt
	if Vector2(velocity.x,velocity.z).length_squared()>.0025:
		var heading:=atan2(-velocity.x,-velocity.z)
		actor.rotation.y=lerp_angle(actor.rotation.y,heading,1.-exp(-5.*safe_dt))
	state.blocked=0.
	if bool(state.escape) and _overlaps(proposed).is_empty():
		state.escape=false
		state.path=PackedVector3Array()
	return _result("moving",velocity)
