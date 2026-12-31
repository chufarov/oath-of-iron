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

static func read()->Dictionary:
	var cfg:=ConfigFile.new()
	var result:=cfg.load(path())
	if result!=OK and FileAccess.file_exists(path()+".bak"):result=cfg.load(path()+".bak")
	if result!=OK or int(cfg.get_value("save","version",0))!=1:return {}
	var data:Variant=cfg.get_value("save","data",{})
	if not data is Dictionary:return {}
	var d:Dictionary=data
	if not d.get("route","") in ["","proof","deal"] or not d.get("result","") in ["","proof","deal"]:return {}
	if not d.get("witness","") in ["","named","protected"]:return {}
	if not d.get("position",null) is Vector3:return {}
	var p:Vector3=d.position
	if not p.is_finite() or absf(p.x)>30.0 or absf(p.z)>32.0 or p.y < -1.0 or p.y > 4.0:return {}
	if d.get("result","")!="" and d.result!=d.route:return {}
	if d.get("lead",false) and d.get("result","")=="":return {}
	if d.get("letter",false) and not d.get("lead",false):return {}
	if d.get("witness","")!="" and not d.get("letter",false):return {}
	if d.get("result","")=="proof" and not d.get("ledger",false):return {}
	if d.get("result","")=="deal" and not d.get("promise",false):return {}
	return d

static func write(data:Dictionary)->bool:
	var cfg:=ConfigFile.new()
	cfg.set_value("save","version",1)
	cfg.set_value("save","data",data)
	var temp:=path()+".tmp"
	if cfg.save(temp)!=OK:return false
	var dest:=ProjectSettings.globalize_path(path())
	var tmp:=ProjectSettings.globalize_path(temp)
	var backup:=dest+".bak"
	if FileAccess.file_exists(path()):
		if FileAccess.file_exists(path()+".bak"):DirAccess.remove_absolute(backup)
		if DirAccess.rename_absolute(dest,backup)!=OK:return false
	if DirAccess.rename_absolute(tmp,dest)!=OK:
		if FileAccess.file_exists(path()+".bak"):DirAccess.rename_absolute(backup,dest)
		return false
	if FileAccess.file_exists(path()+".bak"):DirAccess.remove_absolute(backup)
	return true
