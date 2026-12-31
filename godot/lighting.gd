extends Node3D
## Single owner for world lighting. This controller uses relative light energies to
## preserve the project's authored materials in both Compatibility and Forward+.
## SDFGI is reserved for Forward+/Ultra; all other modes use a controlled sky fill
## and (on Forward+) screen-space effects. No invisible generic fill lights.

const SKY_SHADER := preload("res://atmosphere_sky.gdshader")

@export_group("Clock and weather")
@export_range(0.0, 24.0, 0.05) var start_hour := 15.0
@export_range(1.0, 180.0, 0.25) var day_length_minutes := 36.0
@export var advance_clock := true
@export_range(0.0, 1.0, 0.01) var start_overcast := 0.12
@export_range(0.1, 20.0, 0.1) var weather_transition_seconds := 5.0
@export_range(0.1, 20.0, 0.1) var time_transition_seconds := 4.0
@export_range(25.0, 75.0, 1.0) var peak_solar_elevation := 52.0
@export_range(-65.0, -15.0, 1.0) var midnight_solar_elevation := -35.0
@export_range(-180.0, 180.0, 1.0) var afternoon_azimuth := -111.0
@export_group("Sun and moon")
@export_range(0.1, 4.0, 0.01) var peak_sun_energy := 1.20
@export_range(0.0, 0.3, 0.005) var moon_energy := 0.067
@export_range(0.1, 2.0, 0.01) var sun_diameter_degrees := 0.53
@export_range(0.1, 3.0, 0.01) var moon_diameter_degrees := 0.55
@export var midday_sun := Color("#fff1da")
@export var horizon_sun := Color("#ffc18a")
@export var moon_tint := Color("#a5bde6")
@export_group("Reflective sky fill and camera")
@export var day_fill := Color("#c4d5e8")
@export var night_fill := Color("#8295c4")
@export var interior_fill := Color("#cdbca8")
@export_range(0.0, 1.5, 0.01) var ambient_day := 0.53
@export_range(0.0, 0.6, 0.01) var ambient_night := 0.10
@export_range(0.0, 1.0, 0.01) var indoor_fill_ratio := 0.48
@export_range(0.1, 3.0, 0.01) var exterior_exposure := 1.00
@export_range(0.1, 3.0, 0.01) var interior_exposure := 1.19
@export_range(0.0, 3.0, 0.01) var night_exposure := 0.92
@export_range(0.1, 8.0, 0.1) var adaptation_seconds := 1.25
@export var use_auto_exposure_forward := true
@export_group("Air, haze, mist")
@export_range(0.0, 0.03, 0.0001) var clear_fog_density := 0.0030
@export_range(0.0, 0.06, 0.0001) var overcast_fog_density := 0.013
@export_range(0.0, 0.04, 0.0001) var morning_mist_density := 0.0055
@export_range(0.0, 0.045, 0.0001) var volumetric_density := 0.0105
@export_range(0.0, 1.0, 0.01) var fog_inside_ratio := 0.22
@export_group("Scalable shading")
@export_enum("Low", "Medium", "High", "Ultra") var quality_level := 1
@export var directional_atlas_sizes := PackedInt32Array([1024, 2048, 4096, 4096])
@export var positional_atlas_sizes := PackedInt32Array([512, 1024, 2048, 4096])
@export var sun_shadow_distances := PackedFloat32Array([19.0, 29.0, 47.0, 65.0])
@export var local_light_budgets := PackedInt32Array([4, 7, 10, 14])
@export var local_shadow_budgets := PackedInt32Array([0, 2, 3, 5])
@export_range(0.02, 0.30, 0.01) var directional_shadow_bias := 0.065
@export_range(0.1, 3.0, 0.05) var directional_normal_bias := 0.90
@export_range(0.03, 0.5, 0.005) var ultra_gi_cell_size := 0.17
@export_range(1, 5, 1) var ultra_gi_cascades := 3
@export_range(0.0, 1.0, 0.01) var ultra_gi_bounce := 0.36
@export var enable_ultra_sdfgi := true
@export var enable_volumetric_high := true
@export_range(0.05, 0.5, 0.01) var flicker_strength := 0.075
@export_range(0.05, 2.0, 0.01) var local_fade_seconds := 0.26
@export_range(0.0, 20.0, 0.1) var local_cull_margin := 3.5
@export_group("Optional scene references")
@export var world_environment_path: NodePath
@export var sun_path: NodePath

var _world_environment: WorldEnvironment
var _env: Environment
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _sky: Sky
var _atmosphere: ShaderMaterial
var _attributes: CameraAttributesPractical
var _forward := false
var _mobile := false
var _hour := 15.0
var _time_transition_active := false
var _time_from := 15.0
var _time_delta := 0.0
var _time_blend_elapsed := 0.0
var _weather := 0.0
var _weather_target := 0.0
var _zone: StringName = &"exterior"
var _inside_mix := 0.0
var _clock_elapsed := 0.0
var _sky_elapsed := 0.0
var _budget_elapsed := 0.0
var _flicker_elapsed := 0.0
var _fire_time := 0.0
var _local_lights: Array[Dictionary] = []
var _last_daylight := 1.0
var _initialized := false
# -1 inherits the overall profile. Independent detail settings only affect
# render budgets, never clock, weather, local fixture state or NPC simulation.
var _shadow_override := -1
var _light_override := -1
var _reflection_override := -1

func shadow_quality()->int:return quality_level if _shadow_override<0 else _shadow_override
func illumination_quality()->int:return quality_level if _light_override<0 else _light_override
func reflection_quality()->int:return quality_level if _reflection_override<0 else _reflection_override

func apply_graphics_detail(shadow:int, light:int, reflection:int)->void:
	var next_shadow:=clampi(shadow,-1,3)
	var next_light:=clampi(light,-1,3)
	var next_reflection:=clampi(reflection,-1,3)
	if next_shadow==_shadow_override and next_light==_light_override and next_reflection==_reflection_override:return
	_shadow_override=next_shadow
	_light_override=next_light
	_reflection_override=next_reflection
	apply_quality(quality_level)

func _ready() -> void:
	if not world_environment_path.is_empty() and not sun_path.is_empty():
		var we := get_node_or_null(world_environment_path) as WorldEnvironment
		var sunlight := get_node_or_null(sun_path) as DirectionalLight3D
		if we != null and sunlight != null: setup(we, sunlight)


func setup(we: WorldEnvironment, sunlight: DirectionalLight3D) -> void:
	_world_environment = we
	_env = we.environment
	if _env == null:
		_env = Environment.new()
		we.environment = _env
	_sun = sunlight
	var method := RenderingServer.get_current_rendering_method()
	_forward = method == "forward_plus"
	_mobile = method == "mobile"
	_hour = fposmod(start_hour, 24.0)
	_weather = start_overcast
	_weather_target = _weather
	if not is_instance_valid(_moon):
		_moon = DirectionalLight3D.new()
		_moon.name = "Moon"
		add_child(_moon)
	_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_sun.light_angular_distance = sun_diameter_degrees
	_moon.light_angular_distance = moon_diameter_degrees
	_moon.light_color = moon_tint
	_moon.light_specular = 0.32
	_moon.light_bake_mode = Light3D.BAKE_DYNAMIC
	_sun.light_bake_mode = Light3D.BAKE_DYNAMIC
	_sun.light_indirect_energy = 1.0
	_moon.light_indirect_energy = 0.65
	_sun.light_volumetric_fog_energy = 0.9
	_moon.light_volumetric_fog_energy = 0.48
	_atmosphere = ShaderMaterial.new()
	_atmosphere.shader = SKY_SHADER
	_sky = Sky.new()
	_sky.sky_material = _atmosphere
	_sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.sky = _sky
	_env.background_mode = Environment.BG_SKY
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_sky_contribution = 0.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 2.0
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_sky_affect = 0.20
	_env.fog_height = 0.10
	_env.fog_height_density = 0.0
	_env.fog_aerial_perspective = 0.20
	_env.fog_sun_scatter = 0.18
	_attributes = CameraAttributesPractical.new()
	_world_environment.camera_attributes = _attributes
	_attributes.exposure_multiplier = 1.0
	_attributes.auto_exposure_enabled = false
	_attributes.auto_exposure_scale = 0.42
	_attributes.auto_exposure_speed = 0.75
	_attributes.auto_exposure_min_sensitivity = 60.0
	_attributes.auto_exposure_max_sensitivity = 220.0
	_initialized = true
	apply_quality(quality_level)
	_update_atmosphere(true)


func _preset_int(values: PackedInt32Array, fallback: int, level:int=-1) -> int:
	var q:=quality_level if level<0 else level
	if values.size() > q: return maxi(0, values[q])
	return fallback

func _preset_float(values: PackedFloat32Array, fallback: float, level:int=-1) -> float:
	var q:=quality_level if level<0 else level
	if values.size() > q: return maxf(0.0, values[q])
	return fallback

func apply_quality(level: int) -> void:
	quality_level = clampi(level,0,3)
	if not _initialized: return
	var sq:=shadow_quality()
	var lq:=illumination_quality()
	var rq:=reflection_quality()
	var advanced := _forward and lq >= 2
	var ultra := _forward and lq == 3
	var reflection_ultra:=_forward and rq==3
	var shadow_resolution := _preset_int(directional_atlas_sizes,2048,sq)
	var shadow_distance := _preset_float(sun_shadow_distances,29.0,sq)
	var shadow_mode := DirectionalLight3D.SHADOW_ORTHOGONAL if sq == 0 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if sq == 1 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	var filter_quality := RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if sq <= 1 else (RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if sq == 2 else RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	# Atlas is resized only on preset switches, never on a frame tick.
	# RenderingServer may ignore settings for unsupported rendering methods.
	RenderingServer.directional_shadow_atlas_set_size(maxi(shadow_resolution,512), true)
	if _forward or _mobile:
		RenderingServer.directional_soft_shadow_filter_set_quality(filter_quality)
		RenderingServer.positional_soft_shadow_filter_set_quality(filter_quality)
	for light: DirectionalLight3D in [_sun,_moon]:
		light.directional_shadow_mode = shadow_mode
		light.directional_shadow_max_distance = shadow_distance
		light.directional_shadow_split_1 = 0.12
		light.directional_shadow_split_2 = 0.28
		light.directional_shadow_split_3 = 0.56
		light.directional_shadow_blend_splits = sq >= 1
		light.directional_shadow_fade_start = 0.82
		light.directional_shadow_pancake_size = 12.0
		light.shadow_bias = directional_shadow_bias
		light.shadow_normal_bias = directional_normal_bias
		light.shadow_blur = 0.85
		light.shadow_contact_shadows_allow = _forward and sq>=2
	_sky.radiance_size = Sky.RADIANCE_SIZE_32 if rq == 0 else (Sky.RADIANCE_SIZE_64 if rq < 3 else Sky.RADIANCE_SIZE_128)
	_atmosphere.set_shader_parameter("cloud_detail", 0.0 if lq == 0 else (0.55 if lq == 1 else 1.0))
	_env.ssao_enabled = advanced
	_env.ssao_radius = 1.15
	_env.ssao_intensity = 1.25
	_env.ssao_power = 1.35
	_env.ssao_detail = 0.36
	_env.ssao_light_affect = 0.0
	_env.ssao_ao_channel_affect = 0.12
	# Ultra's SDFGI supplies out-of-screen indirect lighting. SSIL is a cheaper
	# alternative in High, not stacked with active SDFGI.
	_env.sdfgi_enabled = ultra and enable_ultra_sdfgi
	_env.sdfgi_use_occlusion = true
	_env.sdfgi_read_sky_light = true
	_env.sdfgi_cascades = ultra_gi_cascades
	_env.sdfgi_min_cell_size = ultra_gi_cell_size
	_env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	_env.sdfgi_bounce_feedback = ultra_gi_bounce
	_env.sdfgi_energy = 0.86
	_env.sdfgi_normal_bias = 1.0
	_env.sdfgi_probe_bias = 1.12
	_env.ssil_enabled = advanced and not _env.sdfgi_enabled
	_env.ssil_radius = 2.8
	_env.ssil_intensity = 0.58
	_env.ssil_sharpness = 0.95
	_env.ssr_enabled = _forward and rq>=2
	_env.ssr_max_steps = 48 if rq<=2 else 72
	_env.ssr_fade_in = 0.12
	_env.ssr_fade_out = 1.7
	_env.ssr_depth_tolerance = 0.17
	if _forward:
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH if ultra else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, not ultra,0.5,2,18.0,75.0)
		RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true,0.5,2,15.0,45.0)
		RenderingServer.environment_set_ssr_half_size(not reflection_ultra)
		RenderingServer.environment_set_ssr_roughness_quality(RenderingServer.ENV_SSR_ROUGHNESS_QUALITY_MEDIUM if reflection_ultra else RenderingServer.ENV_SSR_ROUGHNESS_QUALITY_LOW)
		if _env.sdfgi_enabled:
			RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_16)
			RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_20_FRAMES)
			RenderingServer.environment_set_sdfgi_frames_to_update_light(RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_8_FRAMES)
	_env.volumetric_fog_enabled = ultra or (advanced and enable_volumetric_high)
	_env.volumetric_fog_anisotropy = 0.43
	_env.volumetric_fog_length = 43.0 if lq == 2 else 62.0
	_env.volumetric_fog_albedo = Color("#d2dbe4")
	_env.volumetric_fog_gi_inject = 0.68
	_env.volumetric_fog_ambient_inject = 0.10
	_env.volumetric_fog_temporal_reprojection_enabled = true
	_env.volumetric_fog_temporal_reprojection_amount = 0.9
	if _forward and _env.volumetric_fog_enabled:
		RenderingServer.environment_set_volumetric_fog_volume_size(48 if lq == 2 else 80, 48 if lq == 2 else 80)
	_env.glow_enabled = advanced
	_env.glow_hdr_threshold = 1.6
	_env.glow_hdr_scale = 1.20
	_env.glow_intensity = 0.19
	_env.glow_strength = 0.80
	_env.glow_bloom = 0.0
	_env.glow_normalized = true
	_attributes.auto_exposure_enabled = advanced and use_auto_exposure_forward
	var viewport := get_viewport()
	if viewport != null:
		viewport.use_taa = _forward and quality_level>=2
		viewport.msaa_3d = Viewport.MSAA_DISABLED if (_forward and quality_level>=2) or quality_level <= 1 else Viewport.MSAA_2X
		viewport.positional_shadow_atlas_size = maxi(512,_preset_int(positional_atlas_sizes,1024,sq))
		viewport.positional_shadow_atlas_16_bits = true
	_budget_elapsed = 1.0
	_update_atmosphere(true)


func set_time(hour: float, immediate := true) -> void:
	var target := fposmod(hour,24.0)
	if immediate or not _initialized:
		_time_transition_active = false
		_hour = target
		if _initialized: _update_atmosphere(true)
		return
	_time_from = _hour
	_time_delta = wrapf(target-_time_from,-12.0,12.0)
	_time_blend_elapsed = 0.0
	_time_transition_active = true

func get_time() -> float: return _hour

func set_weather(value: float, immediate := true) -> void:
	_weather_target = clampf(value,0.0,1.0)
	if immediate:
		_weather = _weather_target
		if _initialized: _update_atmosphere(true)

func get_weather() -> float: return _weather

func set_zone(value: StringName) -> void:
	# Illuminants belong to physical rooms/outdoor street. A cross-wall source
	# can be visible only if it has a local shadow allocation.
	if _zone == value: return
	_zone = value
	_budget_elapsed = 1.0

func set_interior(inside: bool) -> void:
	set_zone(&"tavern" if inside else &"exterior")

func register_local(light: Light3D, flicker := true, zone: StringName = &"exterior") -> void:
	if not is_instance_valid(light): return
	for entry in _local_lights:
		if entry.light == light: return
	var reach := 5.0
	if light is OmniLight3D: reach = (light as OmniLight3D).omni_range
	elif light is SpotLight3D: reach = (light as SpotLight3D).spot_range
	var base_energy := light.light_energy
	_local_lights.append({"light":light, "base":base_energy, "reach":reach, "flicker":flicker,
		"zone":zone,"phase":float(light.get_instance_id()%1009)*0.037,
		"fade":0.0, "target":0.0, "shadow":false,"enabled":true})
	light.shadow_bias = 0.044
	light.shadow_normal_bias = 0.78
	light.shadow_blur = 0.9
	light.light_size = 0.05 if flicker else 0.10
	light.light_volumetric_fog_energy = 0.32 if flicker else 0.70
	light.light_indirect_energy = 0.80
	light.light_bake_mode = Light3D.BAKE_DYNAMIC
	light.shadow_enabled = false
	light.light_energy = 0.0
	light.visible = false
	_budget_elapsed = 1.0

func set_local_enabled(light:Light3D,enabled:bool)->bool:
	for entry in _local_lights:
		if entry.light!=light:continue
		entry.enabled=enabled
		if not enabled:
			entry.fade=0.0
			entry.target=0.0
			entry.shadow=false
			light.light_energy=0.0
			light.visible=false
			light.shadow_enabled=false
		_budget_elapsed=1.0
		return true
	return false

func _budget_locals(camera_at: Vector3) -> void:
	# Remove destroyed nodes and sort only at a slow cadence, not every frame.
	for index in range(_local_lights.size()-1,-1,-1):
		if not is_instance_valid(_local_lights[index].light):
			_local_lights.remove_at(index)
	var eligible: Array[Dictionary] = []
	var allow_shadow := _preset_int(local_shadow_budgets,2,shadow_quality()) > 0
	for entry in _local_lights:
		var light := entry.light as Light3D
		entry.target = 0.0
		entry.shadow = false
		if not bool(entry.get("enabled",true)):continue
		var distance := light.global_position.distance_to(camera_at)
		var adjacent: bool = entry.zone != _zone
		# Outside lights in another room are culled unless near enough to
		# justify a shadow allocation. Low uses strict zones (no wall bleed).
		if distance <= float(entry.reach) + local_cull_margin and (not adjacent or (allow_shadow and distance < float(entry.reach)+0.65)):
			eligible.append({"score":distance + (5.0 if adjacent else 0.0), "entry":entry, "cross_zone":adjacent})
	eligible.sort_custom(func(a:Dictionary,b:Dictionary) -> bool: return float(a.score)<float(b.score))
	var budget := _preset_int(local_light_budgets,7,illumination_quality())
	var shadows := _preset_int(local_shadow_budgets,2,shadow_quality())
	var count := 0
	for candidate in eligible:
		if count >= budget: break
		var entry: Dictionary = candidate.entry
		if candidate.cross_zone and shadows <= 0: continue
		entry.target = 1.0
		entry.shadow = shadows > 0
		if entry.shadow: shadows -= 1
		count += 1
	for entry in _local_lights:
		var light := entry.light as Light3D
		# Cross-zone transitions suppress shadow-less illumination immediately.
		if entry.zone != _zone and not entry.shadow:
			entry.fade = 0.0
			light.light_energy = 0.0
			light.visible = false
		if light.shadow_enabled!=entry.shadow:light.shadow_enabled=entry.shadow
		var contacts:bool=_forward and shadow_quality()>=2 and entry.shadow
		if light.shadow_contact_shadows_allow!=contacts:light.shadow_contact_shadows_allow=contacts

func tick(delta: float, camera_position: Vector3) -> void:
	if not _initialized: return
	if _time_transition_active:
		_time_blend_elapsed += delta
		var stage := clampf(_time_blend_elapsed / maxf(0.1,time_transition_seconds),0.0,1.0)
		_hour = fposmod(_time_from + _time_delta*smoothstep(0.0,1.0,stage),24.0)
		if stage >= 1.0: _time_transition_active = false
	elif advance_clock:
		_hour = fposmod(_hour + delta*24.0/maxf(60.0,day_length_minutes*60.0),24.0)
	var weather_step := delta/maxf(0.1,weather_transition_seconds)
	_weather = move_toward(_weather,_weather_target,weather_step)
	var mix_step := delta/maxf(0.1,adaptation_seconds)
	_inside_mix = move_toward(_inside_mix,0.0 if _zone==&"exterior" else 1.0,mix_step)
	_clock_elapsed += delta
	_sky_elapsed += delta
	_budget_elapsed += delta
	_flicker_elapsed += delta
	_fire_time = fposmod(_fire_time+delta,1000.0)
	var sky_interval := 1.0 if illumination_quality() == 0 else (0.65 if illumination_quality() == 1 else 0.45)
	if _clock_elapsed >= 0.14:
		_clock_elapsed = 0.0
		var update_sky := _sky_elapsed >= sky_interval or _time_transition_active
		if update_sky: _sky_elapsed = 0.0
		_update_atmosphere(update_sky)
	if _budget_elapsed >= 0.24:
		_budget_elapsed = 0.0
		_budget_locals(camera_position)
	if _flicker_elapsed >= 0.075:
		var step := _flicker_elapsed
		_flicker_elapsed = 0.0
		for entry in _local_lights:
			var light := entry.light as Light3D
			if not is_instance_valid(light): continue
			entry.fade = move_toward(float(entry.fade), float(entry.target), step/maxf(0.05,local_fade_seconds))
			if float(entry.fade)==0.0 and light.light_energy==0.0 and not light.visible:continue
			var flick := 1.0
			if entry.flicker:
				var p := _fire_time + float(entry.phase)
				flick += flicker_strength*(sin(p*7.1)*0.55 + sin(p*11.4)*0.28 + sin(p*2.6)*0.17)
			light.light_energy = float(entry.base)*float(entry.fade)*flick
			var visible_now:bool=entry.fade>0.01
			if light.visible!=visible_now:light.visible=visible_now


func _update_atmosphere(update_sky: bool) -> void:
	var amplitude := (peak_solar_elevation-midnight_solar_elevation)*0.5
	var altitude_degrees := (peak_solar_elevation+midnight_solar_elevation)*0.5 + cos((_hour-12.0)*TAU/24.0)*amplitude
	var yaw := afternoon_azimuth + (_hour-15.0)*15.0
	_sun.rotation_degrees = Vector3(-altitude_degrees,yaw,0.0)
	_moon.rotation_degrees = Vector3(altitude_degrees,yaw+180.0,0.0)
	var daylight := smoothstep(-9.0,4.0,altitude_degrees)
	_last_daylight = daylight
	var sun_factor := smoothstep(-1.0,25.0, altitude_degrees)
	var twilight := (1.0-smoothstep(1.0,23.0,absf(altitude_degrees)))*daylight
	var direct_energy := peak_sun_energy*sun_factor*lerpf(1.0,0.26,_weather)
	_sun.light_energy = direct_energy
	_sun.light_color = horizon_sun.lerp(midday_sun,smoothstep(3.0,30.0,altitude_degrees)).lerp(Color("#e0e5e9"),_weather*0.68)
	_moon.light_energy = moon_energy*(1.0-daylight)*smoothstep(0.0,8.0,-altitude_degrees)*lerpf(1.0,0.32,_weather)
	_sun.visible = direct_energy > 0.001
	_moon.visible = _moon.light_energy > 0.001
	# The sky/ambient remains even when no directional shadow is needed.
	# Only one directional light casts shadows, avoiding duplicate atlas work.
	_sun.shadow_enabled = _sun.visible and altitude_degrees >= 0.0
	_moon.shadow_enabled = _moon.visible and altitude_degrees < 0.0 and shadow_quality() > 0
	var ambient := lerpf(ambient_night,ambient_day,daylight)
	ambient *= lerpf(1.0,1.12,_weather*daylight)
	var gi_scale := 0.78 if _env.sdfgi_enabled else 1.0
	ambient *= lerpf(1.0,indoor_fill_ratio,_inside_mix)*gi_scale
	# Interior ambient is deliberately modest; local fixtures and GI carry rooms.
	_env.ambient_light_color = night_fill.lerp(day_fill,daylight).lerp(interior_fill,_inside_mix*0.24*daylight)
	_env.ambient_light_energy = ambient
	var dawn := exp(-pow((_hour-5.8)/1.8,2.0))
	var mist := (lerpf(clear_fog_density,overcast_fog_density,_weather) + morning_mist_density*dawn) * lerpf(1.0,fog_inside_ratio,_inside_mix)
	_env.fog_enabled = mist > 0.0001
	_env.fog_density = mist
	_env.fog_light_color = Color("#8295b0").lerp(Color("#b8c5d0"),daylight).lerp(Color("#c0c6c8"),_weather*0.38)
	_env.fog_light_energy = lerpf(0.44,0.92,daylight)
	_env.volumetric_fog_density = volumetric_density*(1.0+_weather*0.55+dawn*0.5)*lerpf(1.0,0.40,_inside_mix)
	if _attributes.auto_exposure_enabled:
		_env.tonemap_exposure = lerpf(night_exposure,exterior_exposure,daylight)
	else:
		var outside := lerpf(night_exposure,exterior_exposure,daylight)
		var inside := lerpf(night_exposure*1.12,interior_exposure,daylight)
		_env.tonemap_exposure = lerpf(outside,inside,_inside_mix)
	if update_sky:
		_atmosphere.set_shader_parameter("sun_direction",_sun.global_transform.basis.z.normalized())
		_atmosphere.set_shader_parameter("moon_direction",_moon.global_transform.basis.z.normalized())
		_atmosphere.set_shader_parameter("sun_tint",_sun.light_color)
		_atmosphere.set_shader_parameter("daylight",daylight)
		_atmosphere.set_shader_parameter("overcast",_weather)
		_atmosphere.set_shader_parameter("twilight",twilight)

func get_status() -> Dictionary:
	var visible_locals := 0
	var shadow_locals := 0
	for entry in _local_lights:
		if is_instance_valid(entry.light) and entry.light.visible:
			visible_locals += 1
			if entry.light.shadow_enabled: shadow_locals += 1
	return {"hour":_hour,"weather":_weather,"zone":_zone,"quality":quality_level,
		"renderer":RenderingServer.get_current_rendering_method(),"forward_plus":_forward,
		"sun_energy":_sun.light_energy if _sun != null else 0.0,
		"moon_energy":_moon.light_energy if _moon != null else 0.0,
		"exposure":_env.tonemap_exposure if _env != null else 0.0,
		"sdfgi":_env.sdfgi_enabled if _env != null else false,
		"daylight":_last_daylight,"local_active":visible_locals,"local_shadows":shadow_locals}
