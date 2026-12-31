extends Node3D
## Valdenburg master ground: source-photo relief, continuous terrain, safe
## foundation grades, real concave collision, separate weather-driven water.
const Landmarks=preload("res://assets/landmarks/landmark_layout.gd")
const SURFACE := preload("terrain_surface.gdshader")
const WATER := preload("terrain_water.gdshader")
const HEIGHT := preload("textures/stone-height.jpg")
const MAPS := {
	"stone_color":preload("textures/stone-color.jpg"),
	"stone_normal":preload("textures/stone-normal.jpg"),
	"stone_arm":preload("textures/stone-arm.jpg"),
	"soil_color":preload("textures/soil-color.jpg"),
	"soil_normal":preload("textures/soil-normal.jpg"),
	"soil_arm":preload("textures/soil-arm.jpg"),
	"edge_color":preload("textures/edge-color.jpg"),
	"edge_normal":preload("textures/edge-normal.jpg"),
	"edge_arm":preload("textures/edge-arm.jpg"),
}
# Selected small rain depressions clear of doorways, quest props and building bases.
const BASINS := [
	Vector3(-2.20,-2.62,0.70), Vector3(1.53,-5.62,0.82),
	Vector3(-1.22,-7.53,0.68), Vector3(1.35,-10.16,0.66),
	Vector3(4.22,0.73,0.60)
]
var _height_img: Image
var _material: ShaderMaterial
var _water_material: ShaderMaterial
var _water_root: Node3D
var _quality := 1
var _wetness := 0.12
var _applied_wetness:=NAN
var mesh_triangles := 0
var mesh_chunks := 0

static func _smooth(a:float,b:float,v:float)->float:
	var t:=clampf((v-a)/maxf(b-a,0.00001),0.0,1.0)
	return t*t*(3.0-2.0*t)

static func _rect_mask(x:float,z:float,xmin:float,xmax:float,zmin:float,zmax:float,feather:float)->float:
	return _smooth(xmin-feather,xmin,x)*(1.0-_smooth(xmax,xmax+feather,x))*_smooth(zmin-feather,zmin,z)*(1.0-_smooth(zmax,zmax+feather,z))

static func _inside_grade(x:float,z:float)->float:
	# Foundations and tested indoor floor are not lifted by terrain.
	var inn := _rect_mask(x,z,-4.75,4.75,2.48,12.05,.48)
	var warehouse := _rect_mask(x,z,-3.65,3.65,-20.15,-13.21,.38)
	var houses := _rect_mask(absf(x),z,5.75,11.7,-15.0,3.4,.42)
	var gate := maxf(_rect_mask(x,z,-12.5,12.5,15.55,17.05,.6),_rect_mask(x,z,-12.5,12.5,-24.60,-23.05,.6))
	var civic:=0.0
	for site in Landmarks.SITES:
		var r:=Landmarks.grade_bounds(site)
		civic=maxf(civic,_rect_mask(x,z,r.position.x,r.end.x,r.position.y,r.end.y,.48))
	return maxf(maxf(inn,warehouse),maxf(maxf(houses,gate),civic))

static func _stone_weight(x:float,z:float)->float:
	# Irregular edge against side alley, worn foot track, and warehouse threshold.
	var width := 3.80 + 0.29*sin(z*.56) + 0.17*sin(z*1.29)
	var cross := 1.0-_smooth(width,width+1.20,absf(x))
	var path := _smooth(-13.30,-12.0,z)*(1.0-_smooth(1.9,2.48,z))
	var worn := .93 + .07*sin(x*1.8-z*.62)*sin(z*.95+x*.37)
	return clampf(cross*path*worn*(1.0-_inside_grade(x,z)),0.0,1.0)

static func _basin_weight(x:float,z:float)->float:
	var p:= Vector2(x,z)
	var w:=0.0
	for i in range(BASINS.size()):
		var b: Vector3=BASINS[i]
		var offset:=p-Vector2(b.x,b.y)
		offset.y/=0.68+0.07*float(i%3)
		var d:=offset.length()/b.z
		w=maxf(w,1.0-_smooth(.36,1.15,d))
	return w

static func _outer_relief(x:float,z:float)->float:
	# Out beyond the tested town strip, shallow slopes and drainage furrows,
	# not an artificial uniform hill. Stay level under the actual shells.
	var outside:=maxf(_smooth(11.9,19.5,absf(x)),_smooth(19.0,27.0,absf(z+3.0)))
	var ridge:=.29*sin(x*.285+z*.12)+.19*cos(z*.31-x*.095)+.11*sin(z*.62+x*.32)
	var gully:float=-.22*exp(-pow((z+17.5+x*.20)*.4,2.0))
	return outside*(ridge+gully+.12)

func _photo_relief(x:float,z:float)->float:
	if _height_img==null or _height_img.is_empty(): return 0.0
	var u:=fposmod(x*.5,1.0)*float(_height_img.get_width()-1)
	var v:=fposmod(-z*.5,1.0)*float(_height_img.get_height()-1)
	var xi:=floori(u)
	var yi:=floori(v)
	var xr:=mini(xi+1,_height_img.get_width()-1)
	var yr:=mini(yi+1,_height_img.get_height()-1)
	var a:=lerpf(_height_img.get_pixel(xi,yi).r,_height_img.get_pixel(xr,yi).r,u-float(xi))
	var b:=lerpf(_height_img.get_pixel(xi,yr).r,_height_img.get_pixel(xr,yr).r,u-float(xi))
	return (lerpf(a,b,v-float(yi))-.36)*.034

func ground_height(x:float,z:float)->float:
	var pin:=_inside_grade(x,z)
	var stone:=_stone_weight(x,z)
	var center:=.005+.008*sin(x*.73+z*.52)+.004*cos(z*.93-x*.52)
	# Keep authored actor waypoints near ground, cap maximum irregular pavement
	# to centimetres. Ridge and ditch relief larger only outside urban strip.
	var y:=center+_photo_relief(x,z)*stone+_outer_relief(x,z)
	y-=.031*_basin_weight(x,z)*(1.0-pin)
	return lerpf(y,-.010,pin)

static func _weights(x:float,z:float)->Color:
	var stone:=_stone_weight(x,z)
	var side:=_smooth(3.2,5.8,absf(x))
	var natural:=.52+.22*sin(x*.68+z*.50)+.13*cos(z*.73+x*.57)
	var edge:=clampf(side*natural+.18*_smooth(11.7,18.0,absf(x)),0.0,.90)
	var wet:=clampf(.55*_basin_weight(x,z)+.24*side+.10*sin(z*.56+x*.49)+.13,0.0,1.0)
	edge*=1.0-_inside_grade(x,z)*.7
	return Color(stone,edge,wet,1.0)

static func _axis(edges:PackedFloat32Array,steps:PackedFloat32Array)->Array[PackedFloat32Array]:
	var result: Array[PackedFloat32Array]=[]
	for i in range(edges.size()-1):
		var length:=edges[i+1]-edges[i]
		var count:=ceili(length/steps[i])
		var seg:=PackedFloat32Array()
		for j in range(count+1):
			seg.append(lerpf(edges[i],edges[i+1],float(j)/float(count)))
		result.append(seg)
	return result

func _chunk(xs:PackedFloat32Array,zs:PackedFloat32Array,key:String)->void:
	var v:=PackedVector3Array()
	var n:=PackedVector3Array()
	var uv:=PackedVector2Array()
	var colors:=PackedColorArray()
	var tangent:=PackedFloat32Array()
	var indices:=PackedInt32Array()
	for z in zs:
		for x in xs:
			var y:=ground_height(x,z)
			# Analytic slope sampled consistently at chunk edges.
			var dx:=(ground_height(x+.055,z)-ground_height(x-.055,z))/.11
			var dz:=(ground_height(x,z+.055)-ground_height(x,z-.055))/.11
			var normal:=Vector3(-dx,1,-dz).normalized()
			var t:=Vector3(1,dx,0).normalized()
			v.append(Vector3(x,y,z))
			n.append(normal)
			uv.append(Vector2(x*.5,-z*.5))
			colors.append(_weights(x,z))
			tangent.append_array(PackedFloat32Array([t.x,t.y,t.z,1.0]))
	var nx:=xs.size()
	for iz in range(zs.size()-1):
		for ix in range(nx-1):
			var a:=iz*nx+ix
			indices.append_array(PackedInt32Array([a,a+1,a+nx,a+1,a+nx+1,a+nx]))
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=v
	arrays[Mesh.ARRAY_NORMAL]=n
	arrays[Mesh.ARRAY_TANGENT]=tangent
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,_material)
	var view:=MeshInstance3D.new()
	view.name="GroundChunk_"+key
	view.mesh=mesh
	# Surface receives shadows. Centimetric paving does not need to cast
	# expensive full-terrain directional shadow geometry.
	view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
	var body:=StaticBody3D.new()
	body.name="GroundCollision_"+key
	var shape:=mesh.create_trimesh_shape()
	shape.backface_collision=true
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	body.add_child(collider)
	add_child(body)
	mesh_triangles+=int(indices.size()/3.0)
	mesh_chunks+=1

func _create_water()->void:
	_water_root=Node3D.new()
	_water_root.name="ShallowRainPools"
	add_child(_water_root)
	for i in range(BASINS.size()):
		var b: Vector3=BASINS[i]
		var aspect:=.68+.07*float(i%3)
		var v:=PackedVector3Array([Vector3(b.x,-.012,b.y)])
		var normals:=PackedVector3Array([Vector3.UP])
		var uv:=PackedVector2Array([Vector2(.5,.5)])
		var tangents:=PackedFloat32Array([1,0,0,-1])
		var indices:=PackedInt32Array()
		const SIDES:=30
		# Water surface is horizontal, inside the actual depressed terrain.
		for j in range(SIDES):
			var a:=TAU*float(j)/float(SIDES)
			var r:=.57+.057*sin(a*3.0+float(i))+.035*sin(a*7.0-float(i)*1.3)
			var offset:=Vector2(cos(a),sin(a))*r
			v.append(Vector3(b.x+offset.x*b.z,-.012,b.y+offset.y*b.z*aspect))
			normals.append(Vector3.UP)
			tangents.append_array(PackedFloat32Array([1,0,0,-1]))
			uv.append(Vector2(.5,.5)+offset/.66*.5)
			indices.append_array(PackedInt32Array([0,j+1,(j+1)%SIDES+1]))
		var ar:Array=[]
		ar.resize(Mesh.ARRAY_MAX)
		ar[Mesh.ARRAY_VERTEX]=v
		ar[Mesh.ARRAY_NORMAL]=normals
		ar[Mesh.ARRAY_TANGENT]=tangents
		ar[Mesh.ARRAY_TEX_UV]=uv
		ar[Mesh.ARRAY_INDEX]=indices
		var m:=ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,ar)
		m.surface_set_material(0,_water_material)
		var instance:=MeshInstance3D.new()
		instance.name="RainPool"+str(i)
		instance.mesh=m
		instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_water_root.add_child(instance)

func build(quality:int=1)->void:
	if mesh_chunks>0: return
	_height_img=HEIGHT.get_image()
	if _height_img!=null and _height_img.is_compressed(): _height_img.decompress()
	_material=ShaderMaterial.new()
	_material.shader=SURFACE
	for k in MAPS: _material.set_shader_parameter(k,MAPS[k])
	_water_material=ShaderMaterial.new()
	_water_material.shader=WATER
	var prepared:=load("res://assets/environment/terrain/terrain_baked.scn") as PackedScene if ResourceLoader.exists("res://assets/environment/terrain/terrain_baked.scn") else null
	if prepared!=null and not "--bake-terrain" in OS.get_cmdline_user_args():
		var baked:=prepared.instantiate()
		add_child(baked)
		for child in baked.get_children():
			if child is MeshInstance3D:
				child.material_override=_material
				mesh_triangles+=int(child.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()/3.0)
				mesh_chunks+=1
	else:
		# One continuous rectangular heightfield with more samples through
		# the town, fewer beyond the walls. Chunk borders share every coordinate.
		var blocks_x:=_axis(PackedFloat32Array([-21,-6,0,6,21]),PackedFloat32Array([.6,.15,.15,.6]))
		var blocks_z:=_axis(PackedFloat32Array([-28,-13.4,-5.5,2.45,12,22]),PackedFloat32Array([.60,.15,.15,.45,.60]))
		for iz in range(blocks_z.size()):
			for ix in range(blocks_x.size()):
				_chunk(blocks_x[ix],blocks_z[iz],str(ix)+"_"+str(iz))
	_create_water()
	apply_quality(quality)
	set_wetness(_wetness)
	print("TERRAIN_BUILD_OK chunks=",mesh_chunks," triangles=",mesh_triangles," pools=",BASINS.size())

## Offline editor-only bake; textures/materials are assigned once at runtime.
func save_bake(path:String)->Error:
	var root:=Node3D.new()
	root.name="GroundChunkCache"
	for child in get_children():
		if not (str(child.name).begins_with("GroundChunk_") or str(child.name).begins_with("GroundCollision_")):
			continue
		var copy:=child.duplicate()
		root.add_child(copy)
		copy.owner=root
		if copy is MeshInstance3D:
			copy.mesh=copy.mesh.duplicate()
			copy.mesh.surface_set_material(0,null)
			copy.material_override=null
		for nested in copy.get_children(): nested.owner=root
	var scene:=PackedScene.new()
	var result:=scene.pack(root)
	if result==OK: result=ResourceSaver.save(scene,path,ResourceSaver.FLAG_COMPRESS)
	root.free()
	return result

func apply_quality(level:int)->void:
	_quality=clampi(level,0,3)
	if _material!=null: _material.set_shader_parameter("quality_level",_quality)
	# Water is translucent and uses only five tiny static fan meshes.
	# Suppress transparent surfaces on Low, but retain wet soil.
	if is_instance_valid(_water_root):
		_water_root.visible=_quality>0

func set_wetness(value:float)->void:
	_wetness=clampf(value,0.0,1.0)
	if _wetness==_applied_wetness:return
	if _material!=null: _material.set_shader_parameter("weather_wetness",_wetness)
	if _water_material!=null: _water_material.set_shader_parameter("weather_wetness",_wetness)
	if _material!=null and _water_material!=null:_applied_wetness=_wetness

func water_visible()->bool:
	return is_instance_valid(_water_root) and _water_root.visible

func pool_count()->int:
	return _water_root.get_child_count() if is_instance_valid(_water_root) else 0
