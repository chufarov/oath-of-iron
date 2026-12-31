extends Node3D
## Ground floor of the merchant's house, matched to the actual imported arch.
## Local +Z faces the street; world placement (8.5, 0, -5.9), yaw -PI/2.
## Root scene owns E interaction and light director; these methods own real pivots.
const ROOM_PATH := "res://assets/interiors/merchant/MerchantRoom.glb"
const ROOM_LOW_PATH := "res://assets/interiors/merchant/MerchantRoom_LOD1.glb"
const RoomStreamer := preload("res://optimization/room_visual_streamer.gd")
const CHEST := preload("res://assets/interiors/merchant/MerchantChest.glb")
const CHEST_LID := preload("res://assets/interiors/merchant/MerchantChestLid.glb")
const LEFT := preload("res://assets/interiors/merchant/DoorLeft.glb")
const RIGHT := preload("res://assets/interiors/merchant/DoorRight.glb")
const FLOOR_Y := 0.19
const ENTRY_LOCAL := Vector3(-1.48,1.12,2.50)
const CHEST_LOCAL := Vector3(1.20,.70,-1.48)
const CANDLES_LOCAL := [Vector3(-1.10,1.362,-1.42),Vector3(1.84,1.335,.85)]
@export var door_open := false
@export var chest_open := false
var left_pivot: Node3D
var right_pivot: Node3D
var lid_pivot: Node3D
var room_visual: Node3D
var chest_body: Node3D
var door_tween: Tween
var chest_tween: Tween
var physical_shapes: Array[CollisionShape3D] = []
var _room_budget:Node
var _room_economy:=false
var _room_quality:=2

func configure_room_streaming(manager:Node,economy:bool,level:int)->void:
    if is_inside_tree():return
    _room_budget=manager
    _room_economy=economy
    _room_quality=level

func _ready() -> void:
    if _room_economy and is_instance_valid(_room_budget):
        var candidate:=RoomStreamer.new()
        if candidate.configure(_room_budget,"merchant",ROOM_PATH,ROOM_LOW_PATH,_room_quality):
            candidate.name="MerchantRoomArt"
            add_child(candidate)
            if candidate.ready_ok:room_visual=candidate
            else:candidate.free()
        else:candidate.free()
    if not is_instance_valid(room_visual):
        room_visual=(load(ROOM_PATH) as PackedScene).instantiate() as Node3D
        room_visual.name="MerchantRoomArt"
        add_child(room_visual)
    # Continuous structural floor and true exterior arch. No filled house box.
    static_box(self,"FinishedFloor",Vector3(0,.085,0.06),Vector3(4.79,.21,4.19))
    static_box(self,"WestWall",Vector3(-2.56,1.61,0),Vector3(.34,3.10,4.60))
    static_box(self,"EastWall",Vector3(2.56,1.61,0),Vector3(.34,3.10,4.60))
    static_box(self,"RearWall",Vector3(0,1.61,-2.16),Vector3(5.2,3.10,.33))
    static_box(self,"LeftEntryJamb",Vector3(-2.46,1.60,2.17),Vector3(.48,3.1,.34))
    static_box(self,"RightFrontWall",Vector3(.99,1.60,2.17),Vector3(3.43,3.1,.34))
    static_box(self,"EntryLintel",Vector3(-1.48,2.73,2.17),Vector3(1.48,.78,.34))
    static_box(self,"UpperCeiling",Vector3(0,3.015,0),Vector3(4.84,.16,4.10))
    create_entry_ramp()
    # Actual furniture extents, static coherent collision volumes.
    static_box(self,"ShopCounter",Vector3(.86,.59,.9),Vector3(2.33,.80,.83))
    static_box(self,"WritingDesk",Vector3(-.62,.625,-1.24),Vector3(1.56,.87,.82))
    static_box(self,"DeskChair",Vector3(-.62,.48,-1.80),Vector3(.47,.58,.48))
    static_box(self,"SideShelves",Vector3(2.06,1.3,-.57),Vector3(.67,2.24,2.36))
    static_box(self,"WestBench",Vector3(-2.08,.41,-.52),Vector3(.36,.44,1.12))
    static_box(self,"TextileBaleA",Vector3(-1.95,.335,-1.49),Vector3(.46,.29,.38))
    static_box(self,"TextileBaleB",Vector3(-1.37,.335,-1.73),Vector3(.46,.29,.38))
    # Two door leaves are exact separated geometry from the original façade.
    left_pivot=Node3D.new()
    left_pivot.name="DoorLeftPivot"
    left_pivot.position=Vector3(-2.18,.19,2.112)
    add_child(left_pivot)
    left_pivot.add_child(LEFT.instantiate())
    static_box(left_pivot,"LeftLeafCollision",Vector3(.348,1.025,0),Vector3(.696,2.05,.085))
    right_pivot=Node3D.new()
    right_pivot.name="DoorRightPivot"
    right_pivot.position=Vector3(-.78,.19,2.112)
    add_child(right_pivot)
    right_pivot.add_child(RIGHT.instantiate())
    static_box(right_pivot,"RightLeafCollision",Vector3(-.348,1.025,0),Vector3(.696,2.05,.085))
    chest_body=Node3D.new()
    chest_body.name="HollowMerchantChest"
    chest_body.position=Vector3(1.20,FLOOR_Y,-1.48)
    add_child(chest_body)
    chest_body.add_child(CHEST.instantiate())
    static_box(chest_body,"ChestPhysicalBase",Vector3(0,.26,0),Vector3(.94,.52,.60))
    lid_pivot=Node3D.new()
    lid_pivot.name="MerchantChestHinge"
    lid_pivot.position=Vector3(0,.51,-.29)
    chest_body.add_child(lid_pivot)
    lid_pivot.add_child(CHEST_LID.instantiate())
    set_door_open(door_open,false)
    set_chest_open(chest_open,false)
    apply_quality(_room_quality if _room_economy else 2)

func static_box(parent:Node3D,key:String,at:Vector3,size:Vector3) -> CollisionShape3D:
    var body: StaticBody3D
    if key.contains("LeafCollision"):
        var moving := AnimatableBody3D.new()
        moving.sync_to_physics=false
        body=moving
    else:
        body=StaticBody3D.new()
    body.name=key
    body.collision_layer=1
    body.collision_mask=0
    body.position=at
    var c:=CollisionShape3D.new()
    var shape:=BoxShape3D.new()
    shape.size=size
    c.shape=shape
    body.add_child(c)
    parent.add_child(body)
    physical_shapes.append(c)
    return c

func create_entry_ramp() -> void:
    var body:=StaticBody3D.new()
    body.name="SlopedStoneThreshold"
    body.collision_layer=1
    body.collision_mask=0
    var shape:=ConvexPolygonShape3D.new()
    shape.points=PackedVector3Array([
        Vector3(-2.20,.032,2.88),Vector3(-.76,.032,2.88),
        Vector3(-.76,.19,2.15),Vector3(-2.20,.19,2.15),
        Vector3(-2.20,-.03,2.88),Vector3(-.76,-.03,2.88),
        Vector3(-.76,-.03,2.15),Vector3(-2.20,-.03,2.15)])
    var c:=CollisionShape3D.new()
    c.shape=shape
    body.add_child(c)
    add_child(body)
    physical_shapes.append(c)

func set_door_open(value:bool, animated:=true) -> void:
    door_open=value
    if not is_instance_valid(left_pivot) or not is_instance_valid(right_pivot):return
    if door_tween!=null and door_tween.is_valid():door_tween.kill()
    var a:=PI*.50 if value else 0.0
    if animated:
        door_tween=create_tween().set_parallel(true)
        door_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
        door_tween.tween_property(left_pivot,"rotation:y",a,.43)
        door_tween.tween_property(right_pivot,"rotation:y",-a,.43)
    else:
        left_pivot.rotation.y=a
        right_pivot.rotation.y=-a

func toggle_door() -> bool:
    set_door_open(not door_open)
    return door_open

func set_chest_open(value:bool, animated:=true) -> void:
    chest_open=value
    if not is_instance_valid(lid_pivot):return
    if chest_tween!=null and chest_tween.is_valid():chest_tween.kill()
    var a:float=-1.52 if value else 0.0
    if animated:
        chest_tween=create_tween()
        chest_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
        chest_tween.tween_property(lid_pivot,"rotation:x",a,.43)
    else:
        lid_pivot.rotation.x=a

func toggle_chest() -> bool:
    set_chest_open(not chest_open)
    return chest_open

func entry_world() -> Vector3:return to_global(ENTRY_LOCAL)
func chest_world() -> Vector3:return to_global(CHEST_LOCAL)
func candle_world_positions() -> Array[Vector3]:
    var result:Array[Vector3]=[]
    for p in CANDLES_LOCAL:result.append(to_global(p))
    return result

func contains_global(point:Vector3) -> bool:
    var p:=to_local(point)
    return absf(p.x)<2.50 and p.z>-2.11 and p.z<2.10 and p.y>=-.15 and p.y<3.12

func apply_quality(level:int) -> void:
    for part in find_children("*","MeshInstance3D",true,false):
        var mi:=part as MeshInstance3D
        mi.lod_bias=[.46,.75,1.0,1.3][clampi(level,0,3)]
        mi.visibility_range_end=27.0
        mi.visibility_range_end_margin=3.0
        # The room's solid surfaces must occlude light and cast real shadows.
        mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    if is_instance_valid(room_visual) and room_visual.has_meta("static_room_stream"):
        room_visual.apply_quality(level)
