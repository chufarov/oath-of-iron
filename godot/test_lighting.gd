extends SceneTree
# Standalone renderer-independent regression test of the actual director.
# Run: godot --headless --path godot --script res://test_lighting.gd
# Forward+ headless verifies property assignment/gating, not visual/GPU correctness.
const Lighting = preload("res://lighting.gd")

var checked := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_test")

func check(condition: bool, label: String) -> void:
	checked += 1
	print(("PASS " if condition else "FAIL ") + label)
	if not condition: failures += 1

func _test() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment=Environment.new()
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	world.add_child(sun)
	var l := Lighting.new()
	world.add_child(l)
	l.advance_clock=false
	l.setup(we,sun)
	var e := we.environment
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	for i in range(4):
		l.apply_quality(i)
		l.set_time(13.0,true)
		l.set_weather(0.0,true)
		var clear: float = l.get_status().sun_energy
		l.set_weather(1.0,true)
		var rain: float = l.get_status().sun_energy
		check(clear>0.8 and rain<clear*0.40, "sun/cloud response preset "+str(i))
		l.set_weather(0.0,true)
		l.set_time(0.0,true)
		check(l.get_status().sun_energy<0.01 and l.get_status().moon_energy>0.01,"night sources preset "+str(i))
		check(e.sdfgi_enabled == (forward and i==3), "GI availability preset "+str(i))
		check(not (e.sdfgi_enabled and e.ssil_enabled), "GI not stacked preset "+str(i))
		check(e.ssao_enabled == (forward and i>=2) and e.ssr_enabled == (forward and i>=2), "postprocess gate preset "+str(i))
		check(root.use_taa == (forward and i>=2), "TAA gate preset "+str(i))
		check(sun.directional_shadow_max_distance<=65.1,"shadow range bounded preset "+str(i))
	l.set_time(23.0,true)
	l.set_time(1.0,false)
	l.tick(2.0,Vector3.ZERO)
	check(absf(wrapf(l.get_time(),-12.0,12.0))<0.08,"time transition crosses midnight continuously")
	l.tick(2.1,Vector3.ZERO)
	check(absf(l.get_time()-1.0)<0.02,"time transition target")
	l.set_weather(0.0,true)
	l.set_weather(1.0,false)
	l.tick(2.5,Vector3.ZERO)
	check(l.get_weather()>0.45 and l.get_weather()<0.55,"weather interpolation")
	l.tick(2.5,Vector3.ZERO)
	check(l.get_weather()>0.99,"weather target")
	l.set_weather(0.0,true)
	l.set_time(13.0,true)
	l.apply_quality(0)
	for i in range(12):
		var lamp:=OmniLight3D.new()
		lamp.omni_range=6.0
		world.add_child(lamp)
		lamp.position.x=float(i)*0.3
		l.register_local(lamp,true,&"tavern" if i%2==0 else &"exterior")
	l.set_zone(&"tavern")
	for i in range(20): l.tick(0.10,Vector3.ZERO)
	check(l.get_status().local_active==4 and l.get_status().local_shadows==0,"low local budget + zone suppression")
	var indoor := e.ambient_light_energy
	l.set_zone(&"exterior")
	for i in range(20): l.tick(0.10,Vector3.ZERO)
	check(e.ambient_light_energy>indoor*1.5,"interior fill reduction and adaptation")
	l.apply_quality(2)
	for i in range(20): l.tick(0.10,Vector3.ZERO)
	check(l.get_status().local_active<=10 and l.get_status().local_shadows<=3,"high local/shadow budget")
	for i in range(20): l.tick(0.10,Vector3(0,0,80))
	check(l.get_status().local_active==0,"distance culling")
	check(not e.sdfgi_enabled,"High uses screen-space GI not SDFGI")
	print("LIGHTING_CHECKS ",checked-failures,"/",checked," renderer=",RenderingServer.get_current_rendering_method())
	world.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
