extends RefCounted
## Approximate SI masses/physical response profiles for actual gameplay props.
## These are tuned game physics parameters, not measured laboratory coefficients.
## Static geometry receives a PhysicsMaterial only where the source collision
## shape and material identity are known. Render PBR is independent.
const PROFILES:Dictionary={
	"oak_tankard":{"mass":.38,"friction":.58,"bounce":.09,"rough":true,"absorbent":true,"linear_damp":.24,"angular_damp":.95,"density_hint":700.},
	"oak_table":{"mass":28.,"friction":.67,"bounce":.035,"rough":true,"absorbent":true,"linear_damp":.10,"angular_damp":.20,"density_hint":700.},
	"oak_plank":{"mass":7.,"friction":.64,"bounce":.025,"rough":true,"absorbent":true,"linear_damp":.10,"angular_damp":.20,"density_hint":700.},
	"stone":{"mass":5.,"friction":.72,"bounce":.06,"rough":true,"absorbent":true,"linear_damp":.06,"angular_damp":.10,"density_hint":2400.},
	"forged_iron":{"mass":1.2,"friction":.37,"bounce":.16,"rough":false,"absorbent":false,"linear_damp":.04,"angular_damp":.09,"density_hint":7800.},
	"earthenware":{"mass":.65,"friction":.53,"bounce":.075,"rough":false,"absorbent":true,"linear_damp":.09,"angular_damp":.18,"density_hint":1900.},
	"leather":{"mass":.45,"friction":.79,"bounce":.025,"rough":true,"absorbent":true,"linear_damp":.20,"angular_damp":.28,"density_hint":850.},
	"linen":{"mass":.25,"friction":.86,"bounce":.01,"rough":true,"absorbent":true,"linear_damp":.35,"angular_damp":.42,"density_hint":150.},
	"wet_ground":{"mass":1.,"friction":.48,"bounce":.0,"rough":true,"absorbent":true,"linear_damp":.25,"angular_damp":.35,"density_hint":1600.}
}

static func profile(key:String)->Dictionary:
	return PROFILES.get(key,PROFILES["oak_tankard"]).duplicate()

static func material(key:String)->PhysicsMaterial:
	var p:=profile(key)
	var m:=PhysicsMaterial.new()
	m.resource_name="Physical "+key
	m.friction=float(p.friction)
	m.bounce=float(p.bounce)
	m.rough=bool(p.rough)
	m.absorbent=bool(p.absorbent)
	return m

static func apply_rigid(body:RigidBody3D,key:String)->void:
	var p:=profile(key)
	body.mass=float(p.mass)
	body.physics_material_override=material(key)
	body.linear_damp_mode=RigidBody3D.DAMP_MODE_REPLACE
	body.angular_damp_mode=RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp=float(p.linear_damp)
	body.angular_damp=float(p.angular_damp)
	body.continuous_cd=true
	body.can_sleep=true

static func apply_static(body:StaticBody3D,key:String)->void:
	body.physics_material_override=material(key)
