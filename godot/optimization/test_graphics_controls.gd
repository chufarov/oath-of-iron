extends SceneTree
const Controls=preload("res://optimization/graphics_controls.gd")
const Lighting=preload("res://lighting.gd")
const Vegetation=preload("res://assets/environment/vegetation/vegetation.gd")
const Secondary=preload("res://physics/secondary_motion.gd")
const Duel=preload("res://combat/duel_controller.gd")
var count:=0
var failed:=0
class P extends RefCounted:
	var profile:String="cinematic"
class FakeArt extends Node:
	var distance_multiplier:=1.0
class FakeLandmark extends Node:
	var detail_multiplier:=1.0
class FakeResidences extends Node:
	var arts:Array=[]
class TestCity extends Node3D:
	var light_director:Node
	var quarter_green:Node
	var architecture_art:Array=[]
	var residence_set:=FakeResidences.new()
	var fortifications:Node
	var landmarks:=FakeLandmark.new()
	func apply_cinematic_detail(enabled:bool)->void:
		var factor:=1.5 if enabled else 1.0
		for art in architecture_art:art.distance_multiplier=factor
		landmarks.detail_multiplier=factor
		if enabled and RenderingServer.get_current_rendering_method()=="gl_compatibility":get_viewport().msaa_3d=Viewport.MSAA_4X
class TestGame extends Node3D:
	var city:=TestCity.new()
	var quality:=2
	var perf_settings:=P.new()
	var secondary_motion:=Secondary.new()
	var duel:=Duel.new()

func check(ok:bool,what:String)->void:
	count+=1
	if not ok:failed+=1
	print(("PASS " if ok else "FAIL ")+what)
func _initialize()->void:
	call_deferred("run")
func run()->void:
	var c:=Controls.new()
	c.replace_snapshot({"anisotropy":4,"unknown":0,"shadows":3,"msaa":8,"particles":1,"lighting":2.5,"secondary":0})
	check(c.snapshot()=={"anisotropy":4,"shadows":3,"particles":1,"secondary":0},"validated snapshot")
	check(c.save_values("user://graphics_test.cfg"),"save")
	var c2:=Controls.new()
	c2.load_values("user://graphics_test.cfg")
	check(c2.snapshot()==c.snapshot(),"load persisted independent controls")
	var g:=TestGame.new();root.add_child(g);g.add_child(g.city)
	g.city.add_child(g.city.landmarks);g.city.add_child(g.city.residence_set)
	var art:=FakeArt.new();g.city.add_child(art);g.city.architecture_art.append(art)
	var we:=WorldEnvironment.new();g.city.add_child(we)
	var sun:=DirectionalLight3D.new();g.city.add_child(sun)
	var light:=Lighting.new();g.city.add_child(light);light.setup(we,sun);g.city.light_director=light
	var veg:=Vegetation.new();g.city.add_child(veg);veg.build();g.city.quarter_green=veg
	light.apply_quality(2)
	g.city.apply_cinematic_detail(true)
	c.replace_snapshot({"shadows":0,"lighting":1,"reflections":0,"vegetation":0,"distance":3,"msaa":1,"anisotropy":4,"particles":0,"secondary":0})
	var total:int=veg.get_diagnostics().grass_instances
	c.apply(g)
	check(sun.directional_shadow_max_distance==19. and root.positional_shadow_atlas_size==512,"shadow atlas/distribution")
	check(light.illumination_quality()==1 and light.reflection_quality()==0 and light.shadow_quality()==0,"independent lighting detail")
	check(we.environment.sky.radiance_size==Sky.RADIANCE_SIZE_32,"reflection radiance real")
	check(veg.quality_level==0 and veg.get_diagnostics().grass_instances==total,"vegetation density without removal")
	check(is_equal_approx(art.distance_multiplier,1.75) and is_equal_approx(root.mesh_lod_threshold,.38),"LOD distance real")
	check(root.msaa_3d==Viewport.MSAA_2X and not root.use_taa,"explicit MSAA")
	check(root.anisotropic_filtering_level==Viewport.ANISOTROPY_16X,"anisotropic sampler")
	check(g.duel.particle_quality==0 and not g.secondary_motion.enabled,"cosmetic secondary disable")
	light.tick(.3,Vector3.ZERO)
	check(sun.directional_shadow_max_distance==19.,"shadow survives tick")
	c.replace_snapshot({});light.apply_quality(2);c.apply(g)
	check(sun.directional_shadow_max_distance==47.0 and veg.quality_level==2,"reset restores preset subsystems")
	check(is_equal_approx(art.distance_multiplier,1.5),"reset restores cinematic distance")
	check(g.duel.particle_quality==2 and g.secondary_motion.enabled,"reset cosmetics")
	g.queue_free()
	await process_frame
	print("GRAPHICS_OVERRIDES_TEST %d/%d"%[count-failed,count])
	quit(1 if failed>0 else 0)
