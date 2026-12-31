extends RefCounted
## Analytical two-link arm geometry. All lengths are taken from the imported
## animated skeleton; no cosmetic stretch or extra bones.
const MARGIN:=.008
const EPS:=.00001
static func solve(a:Vector3,b:Vector3,c:Vector3,target:Vector3,pole_hint:Vector3=Vector3.ZERO)->Dictionary:
	if not a.is_finite() or not b.is_finite() or not c.is_finite() or not target.is_finite():return {}
	var ab:=b-a
	var bc:=c-b
	var lu:=ab.length()
	var ll:=bc.length()
	var d:=target-a
	var dist:=d.length()
	if minf(lu,ll)<.02 or dist<absf(lu-ll)+MARGIN or dist>lu+ll-MARGIN:return {}
	var axis:=d/dist
	var pole:=pole_hint-axis*pole_hint.dot(axis)
	if pole.length_squared()<EPS:pole=ab-axis*ab.dot(axis)
	if pole.length_squared()<EPS:return {}
	pole=pole.normalized()
	var x:=(lu*lu-ll*ll+dist*dist)/(2.0*dist)
	var y:=sqrt(maxf(0.0,lu*lu-x*x))
	var elbow:=a+axis*x+pole*y
	return {"elbow":elbow,"wrist":target,"upper_length":lu,"lower_length":ll}
