extends Control
const Iron:=preload("res://ui/core/iron_theme.gd")
var direction:=0.0
var marker:=INF
func set_bearing(yaw:float,bearing:float=INF)->void:
	var angle:=wrapf(-rad_to_deg(yaw),0.,360.)
	if absf(angle_difference(deg_to_rad(direction),deg_to_rad(angle)))<.003 and marker==bearing:return
	direction=angle
	marker=bearing
	queue_redraw()
func _draw()->void:
	var mid:=size.x*.5
	var span:=size.x*.46
	draw_line(Vector2(mid-span,24),Vector2(mid+span,24),Color(0,0,0,.7),3.)
	draw_line(Vector2(mid-span,24),Vector2(mid+span,24),Color("#989489a0"),1.)
	var names:=["С","В","Ю","З"]
	for i in range(24):
		var a:=float(i)*15.
		var delta:=wrapf(a-direction,-180.,180.)
		if absf(delta)>65.:continue
		var x:=mid+delta/65.*span
		draw_line(Vector2(x,24),Vector2(x,29. if posmod(i,6)==0 else 27.),Iron.MUTED,1.)
		if posmod(i,6)==0:
			var n:String=names[posmod(int(i/6),4)]
			draw_string(Iron.SANS,Vector2(x-5,17),n,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Iron.TEXT)
	draw_circle(Vector2(mid,24),2.5,Iron.BRASS)
	if is_finite(marker):
		var d:=wrapf(marker-direction,-180.,180.)
		var x:=mid+clampf(d/65.,-1.,1.)*span
		draw_colored_polygon(PackedVector2Array([Vector2(x,31),Vector2(x+4,35),Vector2(x,39),Vector2(x-4,35)]),Iron.BRASS)
