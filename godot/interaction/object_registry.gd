extends RefCounted
const SCHEMA_VERSION:=1
var _containers:Dictionary={}
var _items:Dictionary={}
var _locations:Dictionary={}
var _reserved:Dictionary={}
var last_error:=""
static func valid_id(id:String)->bool:
	if id.is_empty() or id.length()>64:return false
	for i in range(id.length()):
		var c:=id.unicode_at(i)
		var letter:=c>=97 and c<=122
		var digit:=c>=48 and c<=57
		if not letter and not digit and not (i>0 and (c==45 or c==95)):return false
	return id.unicode_at(0)>=97 and id.unicode_at(0)<=122
func _fail(reason:String)->bool:
	last_error=reason
	return false
func register_container(id:String,owner:String,capacity:int,label:String="")->bool:
	if not valid_id(id) or not valid_id(owner) or capacity<0 or capacity>1024:return _fail("invalid_definition")
	if _containers.has(id) or _items.has(id):return _fail("duplicate_id")
	_containers[id]={"id":id,"owner":owner,"capacity":capacity,"label":label}
	last_error=""
	return true
func register_item(id:String,label:String,owner:String,container:String,kind:String)->bool:
	if not valid_id(id) or not valid_id(owner) or not valid_id(kind) or label.strip_edges().is_empty() or label.length()>128:return _fail("invalid_definition")
	if _items.has(id) or _containers.has(id):return _fail("duplicate_id")
	if not _containers.has(container):return _fail("unknown_container")
	if count(container)>=int(_containers[container].capacity):return _fail("capacity")
	_items[id]={"id":id,"label":label,"owner":owner,"kind":kind}
	_locations[id]=container
	last_error=""
	return true
func has_container(id:String)->bool:return _containers.has(id)
func has_item(id:String)->bool:return _items.has(id)
func count(container:String)->int:
	var n:=0
	for id in _locations:
		if _locations[id]==container:n+=1
	return n
func location_of(id:String)->String:return String(_locations.get(id,""))
func item(id:String)->Dictionary:
	if not _items.has(id):return {}
	var row:Dictionary=_items[id].duplicate(true)
	row.container=location_of(id)
	return row
func container_info(id:String)->Dictionary:
	if not _containers.has(id):return {}
	var row:Dictionary=_containers[id].duplicate(true)
	row.occupied=count(id)
	return row
func contents(container:String)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	if not _containers.has(container):return result
	var ids:Array=_locations.keys()
	ids.sort()
	for id in ids:
		if _locations[id]==container:result.append(item(String(id)))
	return result
func reserved_by(id:String)->String:return String(_reserved.get(id,""))
func _blocked(id:String,actor:String)->bool:
	var holder:=reserved_by(id)
	return not holder.is_empty() and holder!=actor
func reserve(id:String,actor:String)->bool:
	if not valid_id(actor) or (not _items.has(id) and not _containers.has(id)):return _fail("unknown_reservation")
	if _blocked(id,actor):return _fail("reserved")
	if _items.has(id):
		if _blocked(location_of(id),actor):return _fail("reserved")
	else:
		for item_id in _locations:
			if _locations[item_id]==id and _blocked(String(item_id),actor):return _fail("reserved")
	_reserved[id]=actor
	last_error=""
	return true
func release(id:String,actor:String)->bool:
	if not _reserved.has(id) or reserved_by(id)!=actor:return _fail("reservation_owner")
	_reserved.erase(id)
	last_error=""
	return true
func release_actor(actor:String)->int:
	var released:=0
	for id in _reserved.keys():
		if _reserved[id]==actor:_reserved.erase(id);released+=1
	return released
func can_transfer(id:String,src:String,dst:String,actor:String)->bool:
	if not valid_id(actor) or not _items.has(id) or not _containers.has(src) or not _containers.has(dst):return _fail("unknown_transfer")
	if src==dst:return _fail("same_container")
	if location_of(id)!=src:return _fail("wrong_source")
	if _blocked(id,actor) or _blocked(src,actor) or _blocked(dst,actor):return _fail("reserved")
	if count(dst)>=int(_containers[dst].capacity):return _fail("capacity")
	last_error=""
	return true
func transfer(id:String,src:String,dst:String,actor:String)->bool:
	# Ownership is deliberately immutable; observed social consequences live outside this module.
	if not can_transfer(id,src,dst,actor):return false
	_locations[id]=dst
	return true
func snapshot()->Dictionary:
	return {"version":SCHEMA_VERSION,"locations":_locations.duplicate(true)}
func restore(data:Variant)->bool:
	if not data is Dictionary:return _fail("invalid_snapshot")
	if data.size()!=2 or not data.has("version") or not data.has("locations"):return _fail("invalid_snapshot")
	var version:Variant=data.version
	if typeof(version) not in [TYPE_INT,TYPE_FLOAT] or float(version)!=float(SCHEMA_VERSION):return _fail("schema_version")
	if not data.locations is Dictionary:return _fail("invalid_snapshot")
	var incoming:Dictionary=data.locations
	if incoming.size()!=_items.size():return _fail("item_set_changed")
	var candidate:Dictionary={}
	var totals:Dictionary={}
	for id in incoming:
		if typeof(id)!=TYPE_STRING or not _items.has(id):return _fail("unknown_item")
		var where:Variant=incoming[id]
		if typeof(where)!=TYPE_STRING or not _containers.has(where):return _fail("unknown_container")
		totals[where]=int(totals.get(where,0))+1
		if int(totals[where])>int(_containers[where].capacity):return _fail("capacity")
		candidate[id]=where
	for id in _items:
		if not candidate.has(id):return _fail("item_set_changed")
	_locations=candidate
	_reserved.clear()
	last_error=""
	return true
