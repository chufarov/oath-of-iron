extends RefCounted
## Compact procedural character meshes: one opaque vertex-colour surface per moving joint.
const SEG := 16
const Citizens = preload("res://assets/characters/citizens/citizen_registry.gd")
const INNKEEPER_SCENE = preload("res://assets/characters/innkeeper/Innkeeper.tscn")
var quality_level := 1
var qa_legacy_citizens := false # Explicit CI comparison only; never ordinary play.
# Fallback-only legacy material/media must not be pinned by the script in the normal city.
const RUPRECHT_RIG_PATH = "res://assets/characters/ruprecht.glb"
const GERD_SKIN_PATH = "res://assets/characters/gerd-skin.jpg"
const RUPRECHT_SKIN_PATH = "res://assets/characters/ruprecht-skin.jpg"
const BROWN_EYES_PATH = "res://assets/characters/eye-brown.jpg"
const CLOTH_COLOR_PATH = "res://assets/characters/wool-color.jpg"
const CLOTH_NORMAL_PATH = "res://assets/characters/wool-normal.jpg"
const HOSE_COLOR_PATH = "res://assets/characters/hose-color.jpg"
const BOOT_COLOR_PATH = "res://assets/characters/boot-color.jpg"
var natural_materials: Dictionary = {}
var painted := StandardMaterial3D.new()

func _init() -> void:
	painted.vertex_color_use_as_albedo=true
	painted.vertex_color_is_srgb=true
	painted.roughness=.88
	painted.cull_mode=BaseMaterial3D.CULL_DISABLED

class MeshDraft:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()

	# Ring format: y, half-width, half-depth, centre Z.
	func shape(at: Vector3, rings: Array, pigment: Color, sides: int = 16, squareness: float = 1.0) -> void:
		var first := v.size()
		for j in range(rings.size()):
			var r: Array=rings[j]
			var below: Array=rings[maxi(0,j-1)]
			var above: Array=rings[mini(j+1,rings.size()-1)]
			var height: float=maxf(float(above[0]-below[0]),.004)
			var dx: float=(above[1]-below[1])/height
			var dz: float=(above[2]-below[2])/height
			var shift: float=(above[3]-below[3])/height
			for i in range(sides):
				var t := TAU*float(i)/sides
				var x := cos(t)
				var z := sin(t)
				var u := signf(x)*pow(absf(x),squareness)
				var w := signf(z)*pow(absf(z),squareness)
				v.append(at+Vector3(u*r[1],r[0],w*r[2]+r[3]))
				n.append(Vector3(x,clampf(-dx*x*x-dz*z*z-shift*z,-3,3),z).normalized())
				var wear := .025*sin(float(i*7+j*13))+.014*cos(float(i*4+j*9))
				c.append(pigment.lightened(wear) if wear>0 else pigment.darkened(-wear))
		for j in range(rings.size()-1):
			for i in range(sides):
				var x := first+j*sides+i
				var q := first+j*sides+(i+1)%sides
				idx.append_array(PackedInt32Array([x,q,x+sides,q+sides,x+sides,q]))

	func egg(at: Vector3, half: Vector3, pigment: Color, sides: int = 12) -> void:
		shape(at,[[-half.y,.0007,.0007,0],[-half.y*.80,half.x*.60,half.z*.60,0],[-half.y*.43,half.x*.90,half.z*.90,0],
			[0,half.x,half.z,0],[half.y*.51,half.x*.86,half.z*.86,0],[half.y*.82,half.x*.58,half.z*.58,0],[half.y,.0007,.0007,0]],pigment,sides)

	func slab(at: Vector3, half: Vector3, pigment: Color) -> void:
		shape(at,[[-half.y,.001,.001,0],[-half.y,half.x*.87,half.z*.86,0],[-half.y*.88,half.x,half.z,0],
			[half.y*.88,half.x,half.z,0],[half.y,half.x*.87,half.z*.86,0],[half.y,.001,.001,0]],pigment,8,.35)

	# Curved cloth panel. Rows carry width, front depth and small seam irregularities.
	func apron_panel(at: Vector3, rows: Array, pigment: Color) -> void:
		var first := v.size()
		const SPACING := 10
		for j in range(rows.size()):
			var r: Array=rows[j]
			for i in range(SPACING+1):
				var t := float(i)*2.0/SPACING-1.0
				var crease := .008*cos(t*13.0+j*.66)*(1.0-absf(t)*.32)
				var hem := absf(t)*.022 if j==0 else .004*sin(t*7.0)
				v.append(at+Vector3(t*r[1],r[0]+hem,r[2]+t*t*.061+crease))
				n.append(Vector3(t*.64,.025*cos(t*9.0),-1.0).normalized())
				var wear := .061*cos(t*12.0+j*.66)-(.1 if i==0 or i==SPACING else 0.0)
				c.append(pigment.lightened(wear) if wear>0 else pigment.darkened(-wear))
		for j in range(rows.size()-1):
			for i in range(SPACING):
				var k := first+j*(SPACING+1)+i
				var l := k+SPACING+1
				idx.append_array(PackedInt32Array([k,k+1,l,l,k+1,l+1]))

	func finish(parent: Node3D, mat: Material) -> void:
		var mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=v
		arrays[Mesh.ARRAY_COLOR]=c
		arrays[Mesh.ARRAY_NORMAL]=n
		arrays[Mesh.ARRAY_INDEX]=idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var draw := MeshInstance3D.new()
		draw.mesh=mesh
		draw.material_override=mat
		parent.add_child(draw)

func joint(parent: Node3D, at: Vector3) -> Node3D:
	var part := Node3D.new()
	parent.add_child(part)
	part.position=at
	return part

# Imported authored models drive a shared skeletal interface. Proxy joints keep
# interaction targeting and existing procedural body animation backwards-compatible.
func natural_material(key: String, role: String) -> StandardMaterial3D:
	var cache_key := role if key=="skin" else key
	if natural_materials.has(cache_key):
		return natural_materials[cache_key]
	var m := StandardMaterial3D.new()
	m.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	match key:
		"skin":
			m.resource_name="Photo skin "+role
			m.albedo_texture=load(GERD_SKIN_PATH) if role=="innkeeper" else load(RUPRECHT_SKIN_PATH)
			m.roughness=.60
		"eyes":
			m.resource_name="Brown eyes"
			m.albedo_texture=load(BROWN_EYES_PATH)
			m.roughness=.31
		"hose", "boot":
			m.resource_name="Worn textile and leather "+key
			m.albedo_texture=load(HOSE_COLOR_PATH) if key=="hose" else load(BOOT_COLOR_PATH)
			m.roughness=.85
		_:
			m.resource_name="Photographic woven cloth"
			m.albedo_texture=load(CLOTH_COLOR_PATH)
			m.normal_texture=load(CLOTH_NORMAL_PATH)
			m.normal_enabled=true
			m.normal_scale=.56
			m.vertex_color_use_as_albedo=true
			m.vertex_color_is_srgb=false
			m.roughness=.86
	m.cull_mode=BaseMaterial3D.CULL_DISABLED
	natural_materials[cache_key]=m
	return m

func apply_natural_materials(art: Node3D, role: String) -> void:
	for node in art.find_children("*","MeshInstance3D",true,false):
		var mi := node as MeshInstance3D
		for i in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(i)
			if not is_instance_valid(mat): continue
			var mat_name := mat.resource_name
			if mat_name.begins_with("Portrait skin"):
				mi.set_surface_override_material(i,natural_material("skin",role))
			elif mat_name.begins_with("Textured eyes"):
				mi.set_surface_override_material(i,natural_material("eyes",role))
			elif mat_name.begins_with("Hose leather photograph"):
				mi.set_surface_override_material(i,natural_material("hose",role))
			elif mat_name.begins_with("Boot leather photograph"):
				mi.set_surface_override_material(i,natural_material("boot",role))
			elif mat_name.begins_with("Wool and leather"):
				mi.set_surface_override_material(i,natural_material("cloth",role))

# Every authored resident uses the established 57-joint controller. Keep
# identity, head proxy and actor root separate from imported art/LOD.
func authored_citizen(parent:Node3D,at:Vector3,face:float,role:String,identity:String,art:Node3D)->Node3D:
	var body:=joint(parent,at)
	body.rotation.y=face
	body.set_meta("rest",face)
	body.set_meta("role",role)
	body.set_meta("citizen_identity",identity if not identity.is_empty() else role)
	body.set_meta("innkeeper_controller",art)
	body.add_child(art)
	body.set_meta("rig",art.get_character_skeleton())
	var info:Dictionary=Citizens.profile(role,identity)
	var height:float=float(info.get("eye",1.56))
	if art.get_character_skeleton()!=null:
		var eye:Vector3=art.get_eye_world_position()
		var local:=body.to_local(eye)
		if local.y>1.2 and local.y<1.85:height=local.y
	var marker:=joint(body,Vector3(0,height,0))
	body.set_meta("head",marker)
	body.set_meta("arms",[])
	body.set_meta("legs",[])
	art.visual_changed.connect(func(_lod,skel):
		body.set_meta("rig",skel)
		var eye:Vector3=art.get_eye_world_position()
		var local:=body.to_local(eye)
		if local.y>1.2 and local.y<1.85: marker.position.y=local.y)
	return body

func rigged_citizen(parent: Node3D, at: Vector3, face: float, role: String) -> Node3D:
	var body := joint(parent,at)
	body.rotation.y=face
	body.set_meta("rest",face)
	body.set_meta("role",role)
	if role=="innkeeper":
		var inn := INNKEEPER_SCENE.instantiate() as Node3D
		inn.initial_lod=2 if quality_level==0 else (1 if quality_level==1 else 0)
		inn.minimum_lod=inn.initial_lod
		inn.use_distance_lod=true
		inn.lod_distances=Vector3(7,14,25) if quality_level==0 else Vector3(8,17,32)
		body.set_meta("innkeeper_controller",inn)
		body.add_child(inn)
		body.set_meta("rig",inn.get_character_skeleton())
		inn.visual_changed.connect(func(_lod,skel): body.set_meta("rig",skel))
		body.set_meta("head",joint(body,Vector3(0,1.565,.007)))
		body.set_meta("arms",[])
		body.set_meta("legs",[])
		return body
	var source := load(RUPRECHT_RIG_PATH) as PackedScene
	var art := source.instantiate() as Node3D
	body.add_child(art)
	apply_natural_materials(art,role)
	var rigs := art.find_children("*","Skeleton3D",true,false)
	if rigs.size()!=1:
		push_error("Missing expected character skeleton: "+role)
		return body
	var rig := rigs[0] as Skeleton3D
	body.set_meta("rig",rig)
	var head := joint(body,Vector3(0,1.565,.007))
	var arms: Array[Node3D]=[]
	var legs: Array[Node3D]=[]
	for side in [-1,1]:
		arms.append(joint(body,Vector3(side*.225,1.302,.008)))
		legs.append(joint(body,Vector3(side*.118,.77,0)))
	body.set_meta("head",head)
	body.set_meta("arms",arms)
	body.set_meta("legs",legs)
	var bones := {}
	for name_ in ["head","upper_arm.L","upper_arm.R","forearm.L","forearm.R","thigh.L","thigh.R","shin.L","shin.R"]:
		var id := rig.find_bone(name_)
		if id<0:
			push_error("Missing rig bone: "+name_)
		else:
			var inverse := rig.get_bone_global_rest(id).basis.inverse()
			bones[name_]=[id,(inverse*Vector3.RIGHT).normalized(),(inverse*Vector3.UP).normalized()]
	body.set_meta("rig_bones",bones)
	sync_rig(body)
	return body

func rig_rotate(rig: Skeleton3D, bones: Dictionary, name_: String, angle: float, vertical := false) -> void:
	if not bones.has(name_): return
	var info: Array=bones[name_]
	rig.set_bone_pose_rotation(info[0],Quaternion(info[2 if vertical else 1],angle))

func sync_rig(actor: Node3D, movement := 0.0, phase := 0.0, active := false) -> void:
	if actor.has_meta("innkeeper_controller"): return
	if not actor.has_meta("rig"): return
	var rig := actor.get_meta("rig") as Skeleton3D
	var bones: Dictionary=actor.get_meta("rig_bones")
	var head := actor.get_meta("head") as Node3D
	var arms: Array=actor.get_meta("arms")
	var legs: Array=actor.get_meta("legs")
	rig_rotate(rig,bones,"head",head.rotation.y,true)
	for i in range(2):
		var tag := "L" if i==0 else "R"
		var side := -1.0 if i==0 else 1.0
		rig_rotate(rig,bones,"upper_arm."+tag,arms[i].rotation.x)
		rig_rotate(rig,bones,"thigh."+tag,legs[i].rotation.x)
		rig_rotate(rig,bones,"forearm."+tag,.20+(.32+.20*sin(phase*.82) if active and i==1 else absf(sin(phase))*movement*.18))
		rig_rotate(rig,bones,"shin."+tag,-maxf(0.0,side*sin(phase))*movement*.43)

func figure(parent: Node3D, at: Vector3, coat_hex: String, hat_hex: String, skin_hex: String, face: float, role: String, identity := "") -> Node3D:
	var imported:=Citizens.create(role,identity,quality_level) if not qa_legacy_citizens else null
	if is_instance_valid(imported):
		return authored_citizen(parent,at,face,role,identity,imported)
	if role in ["innkeeper","collector"]:
		return rigged_citizen(parent,at,face,role)
	var body := joint(parent,at)
	body.rotation.y=face
	body.set_meta("rest",face)
	body.set_meta("role",role)
	var coat := Color(coat_hex)
	var hat := Color(hat_hex)
	var skin := Color(skin_hex)
	var boot := Color("#392d27")
	var hide_ := Color("#49342a")
	var linen := Color("#b2a08a")
	var iron := Color("#5d6466")
	var brass := Color("#aa8352")
	var broad := 1.12 if role in ["innkeeper","watch"] else (.86 if role=="vendor" else 1.0)
	var chin := .10 if role in ["innkeeper","collector"] else .087
	var hair := Color("#44352e")
	if role=="innkeeper": hair=Color("#654b3e")
	if role=="watch": hair=Color("#8f7965")
	if role=="porter": hair=Color("#5f493e")
	var chest := MeshDraft.new()
	chest.shape(Vector3.ZERO,[[.68,.17*broad,.117,0],[.71,.245*broad,.153,0],[.84,.224*broad,.155,.01],
		[.96,.171*broad,.131,.004],[1.08,.182*broad,.150,0],[1.21,.227*broad,.154,0],
		[1.33,.233*broad,.13,.005],[1.41,.108,.103,.015],[1.429,.052,.059,.014]],coat,SEG,.78)
	chest.shape(Vector3.ZERO,[[.921,.173*broad,.138,-.008],[.925,.188*broad,.145,-.008],[.971,.179*broad,.145,-.006],[.977,.170*broad,.139,-.004]],hide_,SEG,.74)
	chest.slab(Vector3(.03,.951,-.153),Vector3(.048,.025,.013),brass)
	chest.slab(Vector3(.03,.951,-.167),Vector3(.026,.013,.008),hide_)
	chest.shape(Vector3.ZERO,[[1.359,.063,.062,0],[1.38,.074,.068,0],[1.433,.072,.064,.005],[1.468,.067,.058,.014]],skin,14)
	chest.slab(Vector3(0,1.365,-.074),Vector3(.084,.028,.029),linen)
	if role in ["vendor","innkeeper","porter"]:
		var apron := Color("#826550") if role=="innkeeper" else Color("#675b48")
		if role=="vendor": apron=Color("#9a856c")
		chest.apron_panel(Vector3(.007,0,-.041),[[.641,.192*broad,-.155],[.707,.2*broad,-.174],
			[.812,.194*broad,-.174],[.935,.166*broad,-.159],[1.041,.149*broad,-.154],
			[1.183,.142*broad,-.164],[1.309,.119*broad,-.137]],apron)
		for x in [-.110,.113]:
			chest.slab(Vector3(x*broad,1.337,-.108),Vector3(.022,.064,.031),apron.darkened(.12))
		chest.apron_panel(Vector3(.071,0,-.063),[[.775,.039,-.157],[.824,.05,-.164],[.861,.059,-.156]],apron.darkened(.12))
		if role=="porter":
			chest.egg(Vector3(.045,1.02,.205),Vector3(.25,.344,.17),Color("#8b795f"),16)
			chest.egg(Vector3(.066,1.36,.211),Vector3(.080,.072,.062),Color("#a59273"),12)
			for k in range(7):
				chest.slab(Vector3(-.15+k*.037,1.331-k*.052,-.155),Vector3(.059,.034,.015),hide_)
	elif role=="watch":
		chest.slab(Vector3(0,1.16,-.144),Vector3(.157,.176,.025),iron)
		chest.slab(Vector3(0,1.15,-.171),Vector3(.027,.124,.011),Color("#8b634b"))
		chest.slab(Vector3(0,1.204,-.184),Vector3(.069,.024,.009),Color("#8b634b"))
	else:
		chest.slab(Vector3(-.018,1.152,-.145),Vector3(.016,.148,.014),coat.darkened(.32))
		for i in range(4):
			chest.egg(Vector3(.013,1.062+i*.055,-.157),Vector3(.018,.012,.008),brass,8)
	chest.finish(body,painted)
	var arms: Array[Node3D]=[]
	var legs: Array[Node3D]=[]
	for side_ in [-1,1]:
		var side := float(side_)
		var arm := joint(body,Vector3(side*.225*broad,1.302,.008))
		arm.rotation.z=side*.09
		var sleeve := MeshDraft.new()
		sleeve.shape(Vector3.ZERO,[[-.448,.049,.043,-.043],[-.377,.054,.054,-.032],
			[-.250,.071,.061,-.012],[-.157,.081,.069,.004],[-.073,.089,.092,.008],[.035,.068,.071,.006],[.056,.004,.004,0]],coat.darkened(.07),14)
		sleeve.shape(Vector3.ZERO,[[-.447,.05,.045,-.045],[-.445,.058,.054,-.045],[-.390,.057,.055,-.035],[-.385,.053,.051,-.032]],hide_,12)
		sleeve.egg(Vector3(0,-.483,-.047),Vector3(.046,.070,.035),skin,12)
		sleeve.egg(Vector3(-side*.039,-.463,-.063),Vector3(.019,.038,.019),skin.darkened(.05),8)
		if role=="watch":
			sleeve.egg(Vector3(0,-.066,.015),Vector3(.093,.126,.099),iron,12)
		sleeve.finish(arm,painted)
		arms.append(arm)
		var leg := joint(body,Vector3(side*.119*broad,.77,0))
		var trouser := coat.darkened(.44) if role=="watch" else Color("#4c443a")
		var boot_mesh := MeshDraft.new()
		boot_mesh.shape(Vector3.ZERO,[[-.597,.065,.060,0],[-.49,.072,.069,.005],[-.34,.080,.079,-.014],
			[-.195,.089,.099,0],[-.021,.096,.105,0],[.038,.059,.055,0]],trouser,14)
		boot_mesh.shape(Vector3.ZERO,[[-.737,.066,.079,-.018],[-.600,.068,.069,.005],[-.488,.079,.077,.004],
			[-.475,.081,.080,.005],[-.45,.077,.078,.003]],boot,12)
		boot_mesh.shape(Vector3.ZERO,[[-.768,.001,.001,-.078],[-.767,.089,.137,-.078],[-.731,.094,.145,-.078],
			[-.68,.09,.133,-.071],[-.641,.065,.077,-.02],[-.63,.02,.025,.00]],boot,14,.64)
		boot_mesh.shape(Vector3.ZERO,[[-.764,.091,.143,-.078],[-.742,.098,.148,-.078],[-.735,.092,.142,-.078]],Color("#2b2321"),14,.64)
		boot_mesh.finish(leg,painted)
		legs.append(leg)
	var head := joint(body,Vector3(0,1.565,.007))
	body.set_meta("head",head)
	body.set_meta("arms",arms)
	body.set_meta("legs",legs)
	var features := MeshDraft.new()
	features.shape(Vector3.ZERO,[[-.143,.012,.018,-.015],[-.126,chin*.59,.082,-.018],[-.086,chin,.100,-.008],
		[-.035,.118,.12,.004],[.020,.115,.126,.008],[.078,.109,.114,.013],
		[.125,.088,.095,.013],[.154,.003,.003,.016]],skin,20,.89)
	for side_ in [-1,1]:
		var side := float(side_)
		features.egg(Vector3(side*.113,-.014,.016),Vector3(.023,.042,.026),skin.darkened(.07),10)
		features.egg(Vector3(side*.060,.007,-.103),Vector3(.033,.016,.011),skin.darkened(.13),12)
		features.egg(Vector3(side*.059,.004,-.114),Vector3(.021,.0074,.006),Color("#ad9685"),12)
		features.egg(Vector3(side*.058,.004,-.121),Vector3(.0071,.0077,.0038),Color("#3e3a32"),10)
		features.egg(Vector3(side*.058,.026,-.111),Vector3(.037,.011,.011),hair,10)
		features.egg(Vector3(side*.025,-.049,-.137),Vector3(.018,.017,.02),skin.darkened(.07),10)
	features.egg(Vector3(0,-.018,-.114),Vector3(.023,.057,.023),skin.lightened(.08),14)
	features.egg(Vector3(0,-.041,-.137),Vector3(.027,.025,.027),skin.lightened(.04),14)
	features.egg(Vector3(0,-.085,-.106),Vector3(.048,.011,.012),skin.darkened(.39),14)
	features.egg(Vector3(0,-.094,-.105),Vector3(.039,.01,.012),skin.darkened(.16),12)
	if role in ["innkeeper","collector","porter"]:
		var beard := hair.darkened(.13)
		features.shape(Vector3.ZERO,[[-.172,.022,.028,-.035],[-.141,.053,.067,-.051],[-.112,.079,.084,-.037],
			[-.098,.089,.084,-.024],[-.09,.086,.080,-.017]],beard,18)
		for side_ in [-1,1]:
			var side := float(side_)
			features.egg(Vector3(side*.021,-.077,-.117),Vector3(.031,.01,.013),beard,10)
	if role=="vendor":
		features.shape(Vector3.ZERO,[[-.135,.121,.113,.035],[-.096,.123,.119,.039],[.028,.137,.129,.027],
			[.118,.117,.120,.009],[.176,.068,.076,.010],[.189,.002,.002,.01]],linen,22)
		# The outer coif stops behind the face: separate cloth strips shape the opening.
		for side_ in [-1,1]:
			var side := float(side_)
			features.egg(Vector3(side*.108,-.042,-.067),Vector3(.023,.098,.035),linen.darkened(.06),10)
		features.egg(Vector3(0,.092,-.088),Vector3(.114,.064,.053),linen,18)
	elif role=="watch":
		features.shape(Vector3.ZERO,[[.044,.134,.141,.008],[.048,.148,.152,.004],[.068,.145,.153,.004],
			[.101,.129,.139,.009],[.165,.091,.096,.019],[.199,.035,.038,.016],[.207,.002,.002,.016]],iron,22)
	else:
		var cap_height := .19 if role=="collector" else .159
		features.shape(Vector3.ZERO,[[.072,.111,.117,.002],[.078,.139,.145,-.012],[.099,.137,.140,-.007],
			[.128,.130,.128,.004],[cap_height,.094,.10,.011],[cap_height+.02,.002,.002,.012]],hat,20,.86)
		if role=="innkeeper":
			features.shape(Vector3.ZERO,[[.081,.138,.154,-.025],[.09,.140,.158,-.029],[.098,.137,.148,-.021]],hat.darkened(.23),20)
	features.finish(head,painted)
	return body


