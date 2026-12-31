extends RefCounted
## Existing terrain vertex mask and room classification are authoritative.
## CharacterBody3D is still the sole locomotion/collision owner. Only rate of
## acceleration/braking changes, never the input direction or max gait speed.
const Terrain=preload("res://assets/environment/terrain/terrain.gd")
var traction:=1.0
var target:=1.0
var material:="stone"
var cooldown:=0.0
var last_point:=Vector3.INF
static func profile(zone:StringName,local_point:Vector3,weather:float)->Dictionary:
	if zone==&"tavern" or zone==&"cottage" or zone==&"noblemanor":return {"material":"wood","traction":1.0}
	if zone!=&"exterior":return {"material":"stone","traction":1.0}
	var weight:Color=Terrain._weights(local_point.x,local_point.z)
	var stone:=clampf(weight.r,0.,1.)
	var edge:=clampf(weight.g,0.,1.)
	var moisture:=clampf(weather,0.,1.)*clampf(.35+weight.b*.65,0.,1.)
	var dry:=lerpf(1.0,.95,edge*(1.-stone))
	# Keep braking responsive even in the worst existing rain depression.
	var wet_loss:=lerpf(.23,.095,stone)*moisture
	return {"material":"stone" if stone>.5 else ("grass" if edge>.5 else ("mud" if moisture>.45 else "earth")),"traction":clampf(dry-wet_loss,.74,1.)}
func tick(world:Node3D,at:Vector3,weather:float,dt:float)->void:
	cooldown-=dt
	if cooldown<=0. or not last_point.is_finite() or at.distance_squared_to(last_point)>.16:
		cooldown=.12;last_point=at
		var zone:StringName=world.lighting_zone_at(at+Vector3.UP*.9)
		var data:=profile(zone,world.to_local(at),weather)
		target=float(data.traction);material=str(data.material)
	traction=lerpf(traction,target,1.-exp(-10.*maxf(dt,0.)))
func reset()->void:
	traction=1.;target=1.;cooldown=0.;last_point=Vector3.INF
