extends RefCounted
## Footprints in real metres, new civic quarter behind the existing houses.
## Model origin is at the centre of its ground level, local +Z faces the entrance.
const SITES:=[
	{"id":"Church","title":"Приходская церковь","at":Vector3(-16.0,0.,-5.7),"size":Vector2(7.0,8.5),"yaw":PI*.5,"caption":"Неф и алтарная часть доступны; колокольня закрыта."},
	{"id":"Rathaus","title":"Ратуша","at":Vector3(16.,0.,-7.2),"size":Vector2(6.5,7.0),"yaw":-PI*.5,"caption":"Открытый зал первого этажа городской ратуши."},
	{"id":"NobleManor","title":"Дворянская усадьба","at":Vector3(-15.8,0.,7.8),"size":Vector2(7.,6.5),"yaw":PI*.5,"caption":"Приёмная первого этажа дворянского дома."},
	{"id":"Forge","title":"Кузница","at":Vector3(15.7,0.,6.),"size":Vector2(6.,5.5),"yaw":-PI*.5,"caption":"Крытая мастерская с открытым входом."}
]
static func bounds(site:Dictionary)->Rect2:
	var p:Vector3=site.at
	var s:Vector2=site.size
	var ext:=Vector2(s.y,s.x)*.5
	return Rect2(Vector2(p.x,p.z)-ext,ext*2.)
static func grade_bounds(site:Dictionary)->Rect2:
	var r:=bounds(site).grow(.12)
	# A short flat landing connects the actual entrance to the existing lane.
	# Keep the rear foundation footprint intact; do not grade the central road.
	if float(site.yaw)>0:r.size.x+=.85
	else:r.position.x-=.85;r.size.x+=.85
	return r
static func inside_footprint(p:Vector2,margin:=0.)->bool:
	for site in SITES:
		if bounds(site).grow(margin).has_point(p):return true
	return false
