extends RefCounted
const PATH:="user://journey.cfg"
const IMAGE:="user://journey.jpg"

static func path()->String:
	if "--bench-soak-gameplay" in OS.get_cmdline_user_args():return "user://qa-stage41-soak-journey.cfg"
	if "--smoke-landmarks" in OS.get_cmdline_user_args():return "user://qa-smoke-landmarks-journey.cfg"
	if "--smoke-fortifications" in OS.get_cmdline_user_args():return "user://qa-smoke-fortifications-journey.cfg"
	if "--smoke-contract" in OS.get_cmdline_user_args() or "--record-contract" in OS.get_cmdline_user_args():return "user://qa-smoke-contract-journey.cfg"
	if "--smoke-npc" in OS.get_cmdline_user_args():return "user://qa-smoke-npc-journey.cfg"
	if "--smoke-physics" in OS.get_cmdline_user_args():return "user://qa-smoke-physics-journey.cfg"
	if "--smoke-interaction" in OS.get_cmdline_user_args():return "user://qa-smoke-interaction-journey.cfg"
	return "user://qa-smoke-journey.cfg" if "--smoke-ui" in OS.get_cmdline_user_args() else PATH

static func image_path()->String:
	return "user://qa-stage41-soak-journey.jpg" if "--bench-soak-gameplay" in OS.get_cmdline_user_args() else IMAGE

static func exists()->bool:
	return read().size()>0

# Validate both files independently; a readable ConfigFile is not necessarily
# a usable checkpoint. Never try to load a leftover, uncommitted .tmp.
static func checkpoint()->Dictionary:
	var primary:=_read_file(path())
	if not primary.is_empty():return {"data":primary,"recovered":false}
	var backup:=_read_file(path()+".bak")
	return {"data":backup,"recovered":not backup.is_empty()}

static func read()->Dictionary:
	return checkpoint().data

static func _read_file(file:String)->Dictionary:
	if not FileAccess.file_exists(file):return {}
	var cfg:=ConfigFile.new()
	if cfg.load(file)!=OK or cfg.get_value("save","version",0)!=1:return {}
	var data:Variant=cfg.get_value("save","data",{})
	if not data is Dictionary:return {}
	return data if _valid(data) else {}

static func _valid(d:Dictionary)->bool:
	for key in ["route","result","witness"]:
		if not d.get(key,null) is String:return false
	for key in ["ledger","promise","lead","letter"]:
		if not d.get(key,null) is bool:return false
	for key in ["yaw","pitch","seconds","weather","hour","landmark_layout"]:
		if d.has(key):
			var n:Variant=d[key]
			if not (n is int or n is float) or not is_finite(float(n)):return false
	if d.get("seconds",0)<0:return false
	for key in ["fixtures","interaction_world","ink_contract"]:
		if d.has(key) and not d[key] is Dictionary:return false
	for row in d.get("fixtures",{}).values():
		if not row is Dictionary:return false
		var angle:Variant=row.get("angle",0)
		if not (angle is int or angle is float) or not is_finite(float(angle)):return false
	if not d.get("route","") in ["","proof","deal"] or not d.get("result","") in ["","proof","deal"]:return false
	if not d.get("witness","") in ["","named","protected"]:return false
	if not d.get("position",null) is Vector3:return false
	var p:Vector3=d.position
	if not p.is_finite() or absf(p.x)>30.0 or absf(p.z)>32.0 or p.y < -1.0 or p.y > 4.0:return false
	if d.get("result","")!="" and d.result!=d.route:return false
	if d.get("lead",false) and d.get("result","")=="":return false
	if d.get("letter",false) and not d.get("lead",false):return false
	if d.get("witness","")!="" and not d.get("letter",false):return false
	if d.get("result","")=="proof" and not d.get("ledger",false):return false
	if d.get("result","")=="deal" and not d.get("promise",false):return false
	return true

static func write(data:Dictionary)->bool:
	if not _valid(data):return false
	var cfg:=ConfigFile.new()
	cfg.set_value("save","version",1)
	cfg.set_value("save","data",data)
	var temp:=path()+".tmp"
	# Stage and deserialize before rotating the last valid checkpoint.
	if cfg.save(temp)!=OK or _read_file(temp).is_empty():return false
	var dest:=ProjectSettings.globalize_path(path())
	var tmp:=ProjectSettings.globalize_path(temp)
	var backup:=dest+".bak"
	# Only a known-good primary may replace the recovery slot. If an
	# interrupted write left no valid primary, keep the existing backup.
	if not _read_file(path()).is_empty():
		if DirAccess.rename_absolute(dest,backup)!=OK:return false
	# If publishing fails after rotation, the backup remains loadable.
	# Godot's file rename replaces an existing file at its destination.
	if DirAccess.rename_absolute(tmp,dest)!=OK:return false
	return true
