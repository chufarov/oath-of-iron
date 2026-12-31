extends Node3D
## Grounded vegetation for the playable Valdenburg quarter. Does not alter
## existing terrain, NPC routes, or gameplay locations. No per-plant process.
## Build once; update shared wind uniforms and distance LOD at low frequency.

const Landmarks=preload("res://assets/landmarks/landmark_layout.gd")
const FOLIAGE_SHADER := preload("res://assets/environment/vegetation/foliage.gdshader")
const ATLAS := preload("res://assets/environment/vegetation/botanical_atlas.png")
const BASE := "res://assets/environment/vegetation/"
const GRASS_SCENE := preload("res://assets/environment/vegetation/Grass.glb")
const VARIANTS := {
    "Oak":[preload("res://assets/environment/vegetation/Oak.glb"),preload("res://assets/environment/vegetation/Oak_LOD1.glb")],
    "Linden":[preload("res://assets/environment/vegetation/Linden.glb"),preload("res://assets/environment/vegetation/Linden_LOD1.glb")],
    "Shrub":[preload("res://assets/environment/vegetation/Shrub.glb"),preload("res://assets/environment/vegetation/Shrub_LOD1.glb")],
}
var height_query: Callable
var foliage: ShaderMaterial
var shrub_foliage: ShaderMaterial
var grass_foliage: ShaderMaterial
var woody: Array[Dictionary] = []
var grass_chunks: Array[MultiMeshInstance3D] = []
var quality_level := 1
var _wind_clock := 0.0
var _pending_weather := 0.0
var _built := false
var _applied_strength:=NAN
var _applied_speed:=NAN
var _grass_mesh:Mesh

func surface_height(x: float, z: float) -> float:
    return float(height_query.call(x,z)) if height_query.is_valid() else 0.0

func make_foliage(mode := 0) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    m.shader = FOLIAGE_SHADER
    m.set_shader_parameter("botanical",ATLAS)
    m.set_shader_parameter("grass_mode",1.0 if mode==2 else 0.0)
    m.set_shader_parameter("shrub_mode",1.0 if mode==1 else 0.0)
    return m

func style_model(model: Node3D, mat: ShaderMaterial, quality: int, nearby: bool) -> void:
    for n in model.find_children("*","MeshInstance3D",true,false):
        var mesh := n as MeshInstance3D
        if mesh.name.contains("CanopyCards"):
            mesh.material_override = mat
            mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality>=3 and nearby else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            mesh.extra_cull_margin = 0.30
        else:
            mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if nearby else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build(ground: Callable = Callable()) -> void:
    if _built: return
    _built = true
    height_query = ground
    foliage = make_foliage(0)
    shrub_foliage = make_foliage(1)
    grass_foliage = make_foliage(2)
    # The street is x=-5.4..5.4, residences occupy x=±6..11, tavern x±4.6,
    # arrival z=7.5. Keep central routes, stall access, warehouse and doors open.
    # Small street-side linden, courtyard oak, behind residences larger silhouettes.
    put_woody("Linden",Vector2(-3.90,.85),0.54,-0.52,true)
    put_woody("Oak",Vector2(3.90,1.22),0.53,1.40,true)
    put_woody("Linden",Vector2(-12.4,3.8),1.01,2.25,false)
    put_woody("Oak",Vector2(14.20,-.60),1.13,-1.7,false)
    put_woody("Oak",Vector2(-13.1,-13.3),1.08,-0.50,false)
    put_woody("Linden",Vector2(13.45,-15.0),0.97,0.5,false)
    put_woody("Oak",Vector2(-6.9,-25.1),1.14,0.95,false)
    put_woody("Linden",Vector2(6.7,18.3),1.04,2.30,false)
    for spec in [
        Vector3(-5.72,0.64,2.78),Vector3(-5.64,0.75,.41),
        Vector3(5.62,0.68,3.18),Vector3(5.81,.68,.03),
        Vector3(-11.5,.9,3.1),Vector3(11.9,1.12,-4.0),
        Vector3(-12.4,.86,-9.6),Vector3(12.2,1.10,-14.5),
        Vector3(-6.65,.66,-15.4),Vector3(6.67,.67,-15.5)]:
        put_woody("Shrub",Vector2(spec.x,spec.z),spec.y,spec.x*.6,false)
    # Foundation seams and patches of worn verge. Four courtyard tufts near
    # trees; no grass carpet in the central paved traffic or indoor floors.
    var sites: Array[Vector3] = [
        Vector3(-5.54,0.64,2.6),Vector3(-5.62,.45,.65),
        Vector3(5.52,.68,2.85),Vector3(5.63,.37,.45),
        Vector3(-5.68,.37,-3.45),Vector3(5.68,.37,-4.85),
        Vector3(-5.79,.30,-10.0),Vector3(5.9,.35,-11.4),
        Vector3(-6.5,.69,-14.9),Vector3(6.47,.66,-15.1),
        Vector3(-11.45,1.05,-10.25),Vector3(12.2,1.3,1.1),
        Vector3(-12.8,1.5,-11.5),Vector3(12.8,1.4,-12.7),
        Vector3(-11.72,1.4,12.4),Vector3(12.7,1.8,8.2)]
    var rng := RandomNumberGenerator.new()
    rng.seed = 702195
    var clusters := {}
    for site in sites:
        # Seeded clumps and short dispersal tails instead of uniform grid.
        for i in range(24 if absf(site.x)<8.0 else 34):
            var a := rng.randf_range(0.0,TAU)
            var rr: float = pow(rng.randf(),1.7)*site.y
            var point := Vector2(site.x+cos(a)*rr*.63,site.z+sin(a)*rr)
            if absf(point.x)<5.36: continue
            if Landmarks.inside_footprint(point,.12):continue
            if absf(point.x)<6.0 and point.y<0.0 and point.y>-12.0 and rr>.3: continue
            var key := Vector2i(floori(point.x/7.0),floori(point.y/7.0))
            if not clusters.has(key): clusters[key] = []
            var ht := surface_height(point.x,point.y)
            var factor := rng.randf_range(.43,.88)
            var transform_ := Transform3D(Basis(Vector3.UP,rng.randf_range(0.0,TAU)).scaled_local(Vector3(factor,rng.randf_range(.35,.76),factor)),Vector3(point.x,ht-.012,point.y))
            var color := Color(0.78+rng.randf()*.22,0.77+rng.randf()*.23,.66+rng.randf()*.30)
            clusters[key].append([transform_,color])
    for key in clusters:
        create_grass_chunk(key,clusters[key])
    apply_quality(quality_level)

func put_woody(species: String, at: Vector2, factor: float, heading: float, solid: bool) -> void:
    var model := Node3D.new()
    model.name = species + "Verge"
    add_child(model)
    model.position = Vector3(at.x,surface_height(at.x,at.y)-.025,at.y)
    model.rotation.y = heading
    model.scale = Vector3.ONE*factor
    var high := (VARIANTS[species][0] as PackedScene).instantiate() as Node3D
    var low := (VARIANTS[species][1] as PackedScene).instantiate() as Node3D
    high.name = "High"
    low.name = "Low"
    model.add_child(high)
    model.add_child(low)
    var mat := shrub_foliage if species=="Shrub" else foliage
    style_model(high,mat,quality_level,solid)
    style_model(low,mat,quality_level,false)
    # Only the two accessible street trees need trunk collision. Outlying
    # silhouettes remain outside the playable street, shrubs not blocking paths.
    if solid:
        var body := StaticBody3D.new()
        body.name = "TreeTrunkCollision"
        var shape := CylinderShape3D.new()
        shape.height = 2.4
        shape.radius = .30 if species=="Oak" else .23
        var collider := CollisionShape3D.new()
        collider.position.y = shape.height*.5
        collider.shape=shape
        body.add_child(collider)
        model.add_child(body)
    woody.append({"root":model,"high":high,"low":low,"near":solid,"species":species,"lod":-1})

func create_grass_chunk(key: Vector2i, data: Array) -> void:
    var gmesh:Mesh=_grass_mesh
    if gmesh==null:
        var exemplar:=GRASS_SCENE.instantiate() as Node3D
        for part in exemplar.find_children("*","MeshInstance3D",true,false):
            gmesh=(part as MeshInstance3D).mesh
            break
        exemplar.free()
        if gmesh==null:return
        if not gmesh.resource_local_to_scene:_grass_mesh=gmesh
    # GLTF source has rooted three crossed cards; override texture once.
    var chunk := MultiMeshInstance3D.new()
    chunk.name = "GrassPatch_%s_%s" % [key.x,key.y]
    var multi := MultiMesh.new()
    multi.transform_format=MultiMesh.TRANSFORM_3D
    multi.use_colors=true
    multi.mesh=gmesh
    multi.instance_count=data.size()
    for i in range(data.size()):
        multi.set_instance_transform(i,data[i][0])
        multi.set_instance_color(i,data[i][1])
    chunk.multimesh=multi
    chunk.material_override=grass_foliage
    chunk.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    chunk.visibility_range_end=23.0
    chunk.visibility_range_end_margin=3.0
    chunk.extra_cull_margin=.20
    add_child(chunk)
    grass_chunks.append(chunk)

func apply_quality(level: int) -> void:
    quality_level=clampi(level,0,3)
    if not _built: return
    for entry in woody:
        entry.lod=-1
        style_model(entry.high,shrub_foliage if entry.species=="Shrub" else foliage,quality_level,entry.near)
        choose_lod(entry,quality_level<2 or not entry.near)
    var fraction := [0.23,0.58,0.87,1.0][quality_level] as float
    for g in grass_chunks:
        g.multimesh.visible_instance_count=maxi(1,roundi(g.multimesh.instance_count*fraction))
        g.visibility_range_end=[12.0,18.0,24.0,29.0][quality_level]
    # The lightest mode still shows wind, reduced amplitude and no canopy shadow.
    update_wind(_pending_weather)

func choose_lod(entry: Dictionary, low: bool) -> void:
    var target := 1 if low else 0
    if entry.lod==target: return
    entry.high.visible=not low
    entry.low.visible=low
    entry.lod=target

func update_wind(weather: float) -> void:
    _pending_weather=clampf(weather,0.0,1.0)
    var strength := lerpf(.20,.87,_pending_weather)*(0.65 if quality_level==0 else 1.0)
    var speed := lerpf(.80,1.72,_pending_weather)
    if strength==_applied_strength and speed==_applied_speed:return
    for mat in [foliage,shrub_foliage,grass_foliage]:
        if mat==null: continue
        if strength!=_applied_strength:mat.set_shader_parameter("wind_strength",strength)
        if speed!=_applied_speed:mat.set_shader_parameter("wind_speed",speed)
    if foliage!=null and shrub_foliage!=null and grass_foliage!=null:
        _applied_strength=strength
        _applied_speed=speed

func tick_wind(weather: float, camera_position: Vector3, delta := 0.10) -> void:
    if not _built: return
    _wind_clock += delta
    _pending_weather=clampf(weather,0.0,1.0)
    if _wind_clock<.35: return
    _wind_clock=0.0
    update_wind(_pending_weather)
    for entry in woody:
        var dist := (entry.root as Node3D).global_position.distance_to(camera_position)
        var cut := [0.0,8.5,13.0,19.5][quality_level] as float
        var low := quality_level==0 or dist>cut+(-1.0 if entry.lod==1 else 1.0)
        choose_lod(entry,low)

func get_diagnostics() -> Dictionary:
    var grass_count := 0
    for g in grass_chunks: grass_count+=g.multimesh.instance_count
    return {"woody_count":woody.size(),"grass_instances":grass_count,"grass_chunks":grass_chunks.size(),"quality":quality_level,"wind_weather":_pending_weather}
