extends RefCounted
## Model identity is separate from quest role. Marta and Agnes deliberately
## share the historical "vendor" gameplay role but never a visual identity.
const BASE := "res://assets/characters/citizens/"
const PROFILE := {
	"baron":{"model":"Otto","label":"Отто фон Вальдек","eye":1.65},
	"poet":{"model":"Matthias","label":"Маттиас Келлер","eye":1.60},
	"collector":{"model":"Ruprecht","label":"Рупрехт","eye":1.58},
	"vendor": {"model":"Marta","label":"Марта","eye":1.48},
	"watch":{"model":"Guard","label":"Городская стража","eye":1.64},
	"porter":{"model":"Porter","label":"Лукас","eye":1.59},
	"cooper":{"model":"Cooper","label":"Ханнес","eye":1.61},
	"baker":{"model":"Agnes","label":"Агнес","eye":1.47},
}

static func profile(role:String,identity:String="")->Dictionary:
	var key:=identity if PROFILE.has(identity) else role
	return PROFILE.get(key,{})

static func path_for(role:String,identity:String="")->String:
	var info:=profile(role,identity)
	if info.is_empty():return ""
	return BASE+String(info.model)+".tscn"

static func create(role:String,identity:String,quality:int)->Node3D:
	var path:=path_for(role,identity)
	if path.is_empty() or not ResourceLoader.exists(path,"PackedScene"):return null
	var info:Dictionary=profile(role,identity)
	if not ResourceLoader.exists(BASE+String(info.model)+".glb","PackedScene"):return null
	if not ResourceLoader.exists(BASE+String(info.model)+"_LOD1.glb","PackedScene"):return null
	var packed:=load(path) as PackedScene
	if packed==null:return null
	var controller:=packed.instantiate() as Node3D
	var max_lod:int=controller.get_max_lod()
	controller.initial_lod=mini(max_lod,2 if quality==0 else (1 if quality==1 else 0))
	controller.minimum_lod=controller.initial_lod
	controller.use_distance_lod=true
	controller.lod_distances=Vector3(7,14,25) if quality==0 else Vector3(8,17,32)
	return controller
