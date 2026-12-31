extends Control
## Small frame time graph; explicit refresh only, no _process().
const Iron:=preload("res://ui/core/iron_theme.gd")
var _samples:=PackedFloat64Array()
var _range_ms:=33.333

func set_samples(values:PackedFloat64Array)->void:
	_samples=values
	_range_ms=33.333
	for value in values:_range_ms=maxf(_range_ms,value)
	# Scale up to 250ms. Longer frames are clipped on chart, retained in stats.
	_range_ms=clampf(ceilf(_range_ms/16.667)*16.667,33.333,250.0)
	queue_redraw()

func _draw()->void:
	var area:=Rect2(Vector2(4,4),Vector2(maxf(size.x-8,1),maxf(size.y-8,1)))
	draw_rect(area,Color("#121410dc"))
	for guide:float in [16.667,33.333]:
		if guide>_range_ms:continue
		var y:=area.end.y-guide/_range_ms*area.size.y
		draw_line(Vector2(area.position.x,y),Vector2(area.end.x,y),Color("#59574b"),1.0)
	if _samples.size()>1:
		var points:=PackedVector2Array()
		points.resize(_samples.size())
		for i in _samples.size():
			var x:=area.position.x+float(i)/float(_samples.size()-1)*area.size.x
			var y:=area.end.y-clampf(_samples[i]/_range_ms,0,1)*area.size.y
			points[i]=Vector2(x,y)
		draw_polyline(points,Iron.BRASS,1.3,true)
	draw_string(Iron.SANS,Vector2(area.position.x+5,area.position.y+13),"%.0f мс / кадр" % _range_ms,HORIZONTAL_ALIGNMENT_LEFT,-1,11,Iron.MUTED)
