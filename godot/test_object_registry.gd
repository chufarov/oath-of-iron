extends SceneTree
const Registry=preload("res://interaction/object_registry.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;printerr("REGISTRY_FAIL ",label)
func _initialize()->void:call_deferred("run")
func run()->void:
	var r:=Registry.new()
	check(Registry.valid_id("inn_spare_tankard") and Registry.valid_id("inn-chest"),"stable IDs")
	check(not Registry.valid_id("../inn") and not Registry.valid_id("Inn") and not Registry.valid_id(""),"strict IDs")
	check(r.register_container("inn-chest","ger",2,"Сундук"),"chest")
	check(r.register_container("hero-bag","hero",1,"Сумка"),"bag")
	check(r.register_container("side-shelf","ger",1),"shelf")
	check(not r.register_container("inn-chest","ger",8),"duplicate container")
	check(not r.register_container("bad","ger",-1),"negative capacity")
	check(r.register_item("inn_spare_tankard","Запасная кружка","ger","inn-chest","tankard"),"actual item")
	check(r.register_item("test_item","Тестовая вещь","ger","inn-chest","test"),"second test item")
	check(not r.register_item("inn_spare_tankard","Дубль","ger","side-shelf","tankard"),"duplicate item refused")
	check(not r.register_item("overfull","Тест","ger","inn-chest","test"),"capacity on registration")
	check(not r.register_item("unknown","Тест","ger","unknown","test"),"unknown container")
	check(not r.reserve("unknown","hero"),"unknown reservation")
	check(r.reserve("inn-chest","hero") and r.reserve("inn-chest","hero"),"same actor reservation idempotent")
	check(not r.reserve("inn_spare_tankard","ger"),"container reserve blocks other actor")
	check(not r.release("inn-chest","ger"),"cannot release other reservation")
	check(r.release("inn-chest","hero"),"release owner")
	check(r.reserve("inn_spare_tankard","hero") and not r.reserve("inn-chest","ger"),"item reserve blocks foreign container")
	check(not r.transfer("inn_spare_tankard","inn-chest","hero-bag","ger"),"foreign transfer blocked")
	check(r.transfer("inn_spare_tankard","inn-chest","hero-bag","hero"),"atomic transfer")
	check(r.count("inn-chest")==1 and r.count("hero-bag")==1 and r.item("inn_spare_tankard").owner=="ger","single location original owner")
	var before:=r.snapshot()
	check(not r.transfer("test_item","inn-chest","hero-bag","hero") and r.snapshot()==before,"capacity rollback")
	check(not r.transfer("inn_spare_tankard","inn-chest","side-shelf","hero") and r.snapshot()==before,"wrong source rollback")
	check(not r.transfer("inn_spare_tankard","hero-bag","hero-bag","hero"),"same container")
	check(r.release_actor("hero")==1 and r.reserved_by("inn_spare_tankard").is_empty(),"cancel releases actor reservation")
	var view:=r.contents("hero-bag")
	view[0].owner="hero"
	check(r.item("inn_spare_tankard").owner=="ger","contents deep copy")
	var external:=r.snapshot();external.locations.inn_spare_tankard="side-shelf"
	check(r.location_of("inn_spare_tankard")=="hero-bag","snapshot deep copy")
	var malformed:=before.duplicate(true);malformed.locations.test_item="hero-bag"
	check(not r.restore(malformed) and r.snapshot()==before,"overcapacity malformed restore rollback")
	malformed=before.duplicate(true);malformed.locations.erase("test_item");malformed.locations.fake="inn-chest"
	check(not r.restore(malformed) and r.snapshot()==before,"unknown ID rejected")
	malformed=before.duplicate(true);malformed.locations.test_item="missing-container"
	check(not r.restore(malformed) and r.snapshot()==before,"unknown location rejected")
	malformed=before.duplicate(true);malformed.version=999
	check(not r.restore(malformed) and r.snapshot()==before,"schema rejected")
	check(r.transfer("inn_spare_tankard","hero-bag","inn-chest","hero") and r.count("inn-chest")==2,"return object")
	check(r.reserve("inn-chest","hero"),"live transient reservation")
	var decoded:Variant=JSON.parse_string(JSON.stringify(before))
	check(r.restore(decoded) and r.snapshot()==before and r.reserved_by("inn-chest").is_empty(),"persist JSON roundtrip clears stale reserve")
	print("REGISTRY_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
