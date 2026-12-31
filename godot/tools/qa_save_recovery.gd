extends SceneTree
# Only run in an isolated profile, never a player's real save folder.
const Save=preload("res://ui/core/progress_save.gd")
var good:=0
var bad:=0
func _initialize()->void:
	run.call_deferred()
func check(ok:bool,label:String)->void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok:good+=1
	else:bad+=1
func write_raw(file:String,data:Dictionary,version:int=1)->void:
	var cfg:=ConfigFile.new()
	cfg.set_value("save","version",version)
	cfg.set_value("save","data",data)
	assert(cfg.save(file)==OK)
func raw_data(file:String)->Dictionary:
	var cfg:=ConfigFile.new()
	if not FileAccess.file_exists(file) or cfg.load(file)!=OK:return {}
	return cfg.get_value("save","data",{})
func clear(file:String)->void:
	if FileAccess.file_exists(file):assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(file))==OK)
func run()->void:
	var qa_root:=OS.get_environment("OATH_QA_SAVE_ROOT").rstrip("/")
	if not OS.get_cmdline_user_args().has("--qa-save-recovery") or qa_root.is_empty() or not qa_root.get_file().begins_with("qa-save-recovery-") or not ProjectSettings.globalize_path("user://").begins_with(qa_root+"/"):
		print("QA requires an isolated qa-save-recovery-* XDG data profile and OATH_QA_SAVE_ROOT")
		quit(2)
		return
	var path:=Save.path()
	var backup:=path+".bak"
	var tmp:=path+".tmp"
	for p in [path,backup,tmp]:clear(p)
	var a:Dictionary={"position":Vector3(1,0,2),"route":"","result":"","witness":"","ledger":false,"promise":false,"lead":false,"letter":false,"seconds":12.0,"objective":"A","fixtures":{}}
	var b:=a.duplicate(true)
	b.position=Vector3(3,0,4)
	b.objective="B"
	check(Save.read().is_empty(),"empty profile")
	check(Save.write(a) and Save.read()==a,"first write")
	check(Save.write(b) and Save.read()==b,"second write reads latest")
	check(FileAccess.file_exists(backup),"previous checkpoint retained")
	check(Save.write(a) and Save.read()==a and raw_data(backup)==b,"third write rotates to immediate predecessor")
	check(Save.write(b) and Save.read()==b,"restore latest fixture")
	write_raw(backup,a) # Reproduce fallback on baseline independently of retention.
	write_raw(path,b,99)
	check(Save.read()==a,"unsupported primary version falls back")
	var broken:=b.duplicate(true)
	broken.erase("promise")
	write_raw(path,broken)
	check(Save.read()==a,"missing required story field falls back")
	broken=b.duplicate(true);broken.position=Vector3(999,0,0)
	write_raw(path,broken)
	check(Save.read()==a,"out-of-bounds primary falls back")
	broken=b.duplicate(true);broken.fixtures=[]
	write_raw(path,broken)
	check(Save.read()==a,"malformed fixture container falls back")
	clear(path)
	check(Save.read()==a,"interrupted rename falls back")
	write_raw(tmp,b)
	check(Save.read()==a,"uncommitted staging file ignored")
	clear(tmp)
	write_raw(path,b)
	check(not Save.write(broken) and Save.read()==b,"invalid input cannot replace valid save")
	write_raw(path,broken)
	write_raw(backup,a)
	check(Save.write(b) and Save.read()==b and FileAccess.file_exists(backup),"new save after recovery preserves valid backup")
	clear(path)
	check(Save.read()==a,"recovery backup was not overwritten with invalid primary")
	write_raw(path,b)
	write_raw(backup,a)
	check(DirAccess.make_dir_absolute(ProjectSettings.globalize_path(tmp))==OK,"blocked staging fixture")
	check(not Save.write(a) and Save.read()==b,"staging failure leaves latest valid primary")
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))==OK,"remove staging fixture")
	check(Save.read()==b,"primary continues after failure")
	clear(backup)
	check(DirAccess.make_dir_absolute(ProjectSettings.globalize_path(backup))==OK,"blocked backup rotation fixture")
	check(not Save.write(a) and Save.read()==b,"rotation failure leaves primary")
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))==OK,"remove rotation fixture")
	clear(path)
	write_raw(backup,broken)
	check(Save.read().is_empty(),"invalid backup never loaded")
	for p in [path,backup,tmp]:clear(p)
	print("SAVE_RECOVERY ",good,"/",good+bad)
	quit(0 if bad==0 else 1)
