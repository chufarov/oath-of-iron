extends RefCounted
## Independent visual overrides. Values are sparse; -1 restores profile.
## No texture copies, gameplay state, collision, clocks, NPC budget or
## memory policy is modified. Profiles still control base geometry.
const PATH:="user://graphics_controls.cfg"
const MAXIMUM:={"shadows":3,"lighting":3,"reflections":3,"vegetation":3,"distance":3,"msaa":2,"anisotropy":4,"particles":2,"secondary":1}
const LABELS:={"shadows":"Тени","lighting":"Освещение","reflections":"Отражения","vegetation":"Растительность","distance":"Детали вдали (LOD)","msaa":"Сглаживание","anisotropy":"Анизотропия текстур","particles":"Искры в бою","secondary":"Динамика кошеля"}
const VALUES:={"msaa":["Выкл.","MSAA 2×","MSAA 4×"],"anisotropy":["Выкл.","2×","4×","8×","16×"],"particles":["Выкл.","Мало","Полные"],"secondary":["Выкл.","Вкл."]}
const QUALITY_LABELS:=["Низко","Средне","Высоко","Ультра"]
var overrides:Dictionary={}
var _default_anisotropy:=-1
var _default_lod_threshold:=-1.0

func snapshot()->Dictionary:
	return overrides.duplicate(true)

func value(key:String)->int:
	return int(overrides.get(key,-1))

func replace_snapshot(input:Variant)->void:
	overrides.clear()
	if not input is Dictionary:return
	for key in MAXIMUM:
		var raw:Variant=input.get(key,-1)
		if raw is int or (raw is float and is_finite(raw) and float(int(raw))==raw):
			var n:=int(raw)
			if n>=0 and n<=int(MAXIMUM[key]):overrides[key]=n

func load_values(path:String=PATH)->void:
	var cfg:=ConfigFile.new()
	cfg.load(path)
	var values:Dictionary={}
	for key in MAXIMUM:values[key]=cfg.get_value("overrides",key,-1)
	replace_snapshot(values)

func save_values(path:String=PATH)->bool:
	var cfg:=ConfigFile.new()
	for key in overrides:cfg.set_value("overrides",key,overrides[key])
	# Explicit format marker permits an empty override set to reset settings.
	cfg.set_value("meta","version",1)
	return cfg.save(path)==OK

func cycle(key:String)->void:
	if not MAXIMUM.has(key):return
	var next:=value(key)+1
	if next>int(MAXIMUM[key]):overrides.erase(key)
	else:overrides[key]=next

func label(key:String)->String:
	var n:=value(key)
	var values:Array=VALUES.get(key,QUALITY_LABELS)
	return str(LABELS.get(key,key))+": "+("По профилю" if n<0 else str(values[n]))

func apply(game:Node)->void:
	var city:Variant=game.city
	var v:=game.get_viewport()
	# Existing lighting preset is the base owner; its optional budgets are
	# applied before final MSAA so lighting changes cannot undo AA.
	city.light_director.apply_graphics_detail(value("shadows"),value("lighting"),value("reflections"))
	city.apply_cinematic_detail(game.perf_settings.profile=="cinematic")
	if is_instance_valid(city.quarter_green):
		city.quarter_green.apply_quality(value("vegetation") if value("vegetation")>=0 else game.quality)
	var dist:=value("distance")
	if dist>=0:
		var factor:float=[0.6,1.0,1.35,1.75][dist]
		for art in city.architecture_art:art.distance_multiplier=factor
		for art in city.residence_set.arts:art.distance_multiplier=factor
		if is_instance_valid(city.fortifications):
			for art in city.fortifications.arts:art.distance_multiplier=factor
		if is_instance_valid(city.landmarks):city.landmarks.detail_multiplier=factor
	# Native screen-coverage threshold remains independently effective even
	# where Low forces the authored low-detail mesh at all distances.
	if _default_lod_threshold<0.:_default_lod_threshold=v.mesh_lod_threshold
	v.mesh_lod_threshold=_default_lod_threshold if dist<0 else float([2.0,1.0,.65,.38][dist])
	if _default_anisotropy<0:_default_anisotropy=v.anisotropic_filtering_level
	v.anisotropic_filtering_level=_default_anisotropy if value("anisotropy")<0 else value("anisotropy")
	if value("msaa")>=0:
		v.use_taa=false
		v.msaa_3d=value("msaa")
	# Sparks and pouch dynamics are cosmetic only. Preserve ability to play
	# the duel, hit resolution, physics and movement on every choice.
	game.duel.set_particle_quality(value("particles") if value("particles")>=0 else 2)
	game.secondary_motion.set_enabled(value("secondary")!=0)
