extends RefCounted
const Resolver=preload("res://interaction/resolver.gd")
const Carry=preload("res://interaction/physical_carry.gd")
const Grip=preload("res://interaction/hand_grip.gd")
const Registry=preload("res://interaction/object_registry.gd")
const Perception=preload("res://npc/perception_memory.gd")
const TANKARD=preload("res://assets/tavern/tankard.glb")
const CHEST:="inn-chest"
const BAG:="hero-bag"
const STOCK:="inn_spare_tankard"
var resolver:=Resolver.new()
var carry:=Carry.new()
var hand:=Grip.new()
var registry:=Registry.new()
var game:Node3D
var world:Node3D
var hero:CharacterBody3D
var actor:Node3D
var stock:Node3D
var ready:=false
var grip_ready:=false
var phase:="idle"
var phase_time:=0.
var pending_id:=""
var pending_pose:=Transform3D.IDENTITY
var previous:=""
var container_open:=false
var status:=""
var status_time:=0.
var carry_blocked:=false
var lifting:=false

func setup(host:Node3D)->void:
	game=host
	world=host.city
	hero=host.hero
	actor=host.hero_controller
	carry.setup(world,hero)
	grip_ready=is_instance_valid(actor) and hand.configure(actor)
	if is_instance_valid(world.interior_runtime) and world.interior_runtime.fixtures.has(CHEST):
		registry.register_container(CHEST,"ger",4,"Сундук припасов")
		registry.register_container(BAG,"hero",8,"Дорожная сумка")
		registry.register_item(STOCK,"Запасная деревянная кружка","ger",CHEST,"tankard")
		stock=world.place_model(TANKARD,"InnStockTankard",Vector3(3.72,.19,10.0),0.)
		stock.hide()
	ready=true

func eye()->Vector3:return game.hero_eye()
func view()->Vector3:return Vector3(0,sin(game.pitch),-cos(game.pitch)).rotated(Vector3.UP,game.yaw)
func set_status(message:String)->void:
	status=message
	status_time=2.1
	game.last_prompt=""

func is_holding()->bool:return not carry.held_id().is_empty()
func motion_locked()->bool:return phase in ["align_pick","reach_pick","align_place","reach_place"] or carry_blocked
func can_save()->bool:return phase=="idle" and carry.can_save_state()

func actor_body(node:Node3D)->CollisionObject3D:
	if not is_instance_valid(node):return null
	for child in node.get_children():
		if child is CollisionObject3D:return child
	return null

func choose_target()->String:
	if not ready:return ""
	if phase in ["align_pick","reach_pick","align_place","reach_place"]:return "interaction_busy"
	if is_holding():return "held_tankard"
	var candidates:Array=[]
	for entry in [[world.ger,"ger"],[world.rup,"rup"],[world.vendor,"vendor"],[world.watch,"watch"],[world.ink.actor("baron"),"baron"],[world.ink.actor("poet"),"poet"],[game.duel.actor,"trainer"]]:
		var a:Node3D=entry[0]
		if not is_instance_valid(a) or not a.visible:continue
		candidates.append({"id":entry[1],"position":(a.get_meta("head") as Node3D).global_position,"body":actor_body(a),"reach":2.4,"priority":.015,"min_dot":.18})
	for row in world.locals:
		var a:Node3D=row.actor
		if not a.visible:continue
		candidates.append({"id":str(row.key),"position":(a.get_meta("head") as Node3D).global_position,"body":actor_body(a),"reach":2.15,"min_dot":.18})
	if world.lead_letter.visible:
		candidates.append({"id":"letter","position":world.lead_letter.global_position+Vector3.UP*.13,"body":actor_body(world.lead_letter),"reach":2.1,"priority":.06})
	if game.tale.route=="proof" and not game.tale.ledger:
		candidates.append({"id":"ledger","position":world.ledger.global_position+Vector3.UP*.18,"body":actor_body(world.ledger),"reach":2.12,"priority":.06})
	if game.campaign.ledger_available():
		candidates.append({"id":"ink_ledger","position":world.ledger.global_position+Vector3.UP*.18,"body":actor_body(world.ledger),"reach":2.12,"priority":.06})
	if is_instance_valid(world.interior_runtime):
		for key in world.interior_runtime.fixtures:
			var row:Dictionary=world.interior_runtime.fixtures[key]
			candidates.append({"id":str(key),"position":world.interior_runtime.fixture_point(row),"body":row.body,"reach":2.35,"min_dot":.18})
	for id in world.interactive_candles:
		var row:Dictionary=world.interactive_candles[id]
		candidates.append({"id":id,"position":row.position,"reach":1.7,"min_dot":.70,"priority":.02})
	var mug:=carry.target(eye(),view())
	if not mug.is_empty():
		var node:=carry.get_node(mug)
		if is_instance_valid(node):
			var pick_body:CollisionObject3D=carry.dynamics.body(mug) if carry.is_dynamic(mug) else node.get_node_or_null("CarryQueryBody")
			candidates.append({"id":mug,"position":node.global_position+node.global_basis.y*.085,"body":pick_body,"reach":2.0,"min_dot":.65,"priority":.06})
	var excluded:Array[RID]=[hero.get_rid()]
	previous=resolver.choose(world.get_world_3d().direct_space_state,eye(),view(),game.camera,candidates,excluded,previous)
	return previous

func label(id:String)->String:
	if status_time>0. and not status.is_empty():return status
	if id=="interaction_busy":return "Взаимодействие…  Esc — отменить"
	if id=="held_tankard":return "Поставить · Деревянная кружка"
	if id.begins_with("tankard_"):
		return "Взять · Деревянная кружка" if carry.can_standing_pickup(id) else "Деревянная кружка · низко или на боку"
	if world.interactive_candles.has(id):
		return "Погасить свечу" if world.interactive_candles[id].lit else "Зажечь свечу"
	return ""

func begin_pickup(id:String)->bool:
	if not grip_ready or is_holding() or phase!="idle" or not carry.list_ids().has(id):return false
	if not carry.can_standing_pickup(id):
		set_status("Захват лежащего предмета пока недоступен")
		return false
	var node:=carry.get_node(id)
	if not is_instance_valid(node):return false
	if game.crouched:
		set_status("Выпрямитесь, чтобы взять кружку")
		return false
	if game.locomotion.actual_planar_speed>.35:
		set_status("Остановитесь, чтобы взять предмет")
		return false
	if not hand.has_method("request_grab"):return false
	pending_pose=node.global_transform
	pending_id=id
	phase="align_pick"
	phase_time=0.
	return true

func begin_placement()->bool:
	if not is_holding() or phase!="carry":return false
	var target:Variant=carry.placement_target(eye(),view(),2.0,true)
	if not target is Transform3D:
		set_status("Направьте взгляд на свободную поверхность")
		return false
	pending_pose=target
	pending_id=carry.held_id()
	phase="align_place"
	lifting=false
	phase_time=0.
	return true

func release_item()->bool:
	if not is_holding() or phase!="carry" or carry_blocked or lifting:return false
	var node:=carry.get_node(carry.held_id())
	var position:=node.global_position
	var linear:Vector3=game.locomotion.actual_velocity*0.35
	linear.y=0.
	linear=linear.limit_length(.65)
	if not carry.release_dynamic(linear,Vector3.ZERO):
		set_status("Здесь отпускать предмет небезопасно")
		return false
	hand.release()
	phase="idle"
	pending_id=""
	carry_blocked=false
	_record_witness("mug_dropped","Уронил кружку в трактире.",position)
	set_status("Кружка отпущена")
	return true

func interrupt()->void:
	if not ready:return
	if phase in ["align_pick","reach_pick"]:
		hand.release();phase="idle";pending_id=""
	elif phase in ["align_place","reach_place"]:
		hand.resume_carry();phase="carry";pending_id=""
	if container_open:
		registry.release_actor("hero")
		container_open=false
	game.last_prompt=""

func tick(dt:float)->void:
	if not ready:return
	carry.tick_dynamics(dt)
	if status_time>0.:
		status_time=maxf(0.,status_time-dt)
		if status_time==0.:game.last_prompt=""
	sync_stock()
	if not grip_ready:return
	phase_time+=dt
	if phase in ["align_pick","align_place"]:
		var offset:=pending_pose.origin-actor.global_position
		var required:=wrapf(atan2(-offset.x,-offset.z)-atan2(.16,maxf(Vector2(offset.x,offset.z).length(),.18)),-PI,PI)
		# Orient only for a deliberate reach. Standing free camera remains independent.
		actor.rotation.y=lerp_angle(actor.rotation.y,required,1.-exp(-12.*dt))
		if absf(angle_difference(actor.rotation.y,required))<.055 or phase_time>.35:
			if phase=="align_place":
				# Orient the handle like the calibrated right hand, not like
				# the camera/body-relative carry rest from another angle.
				pending_pose.basis=Basis(Vector3.UP,required-2.0808)
			if hand.request_grab(pending_pose):
				phase="reach_pick" if phase=="align_pick" else "reach_place"
				phase_time=0.
			else:
				var putting:=is_holding()
				if putting:hand.resume_carry()
				else:hand.release()
				phase="carry" if putting else "idle"
				pending_id=""
				set_status("Подойдите ближе к предмету или поверхности")
	hand.update(dt)
	if phase=="reach_pick":
		if hand.reach_complete(.025):
			if carry.pickup(pending_id,eye(),hand.get_holder_transform()):
				hand.hold()
				phase="carry"
				phase_time=0.
				lifting=true
				_record_witness("mug_moved","Передвинул кружку в трактире.",pending_pose.origin)
			else:
				hand.release()
				phase="idle"
				set_status("Не удалось безопасно взять предмет")
			pending_id=""
		elif phase_time>1.5:
			interrupt()
			set_status("Кисть не достаёт до предмета")
	if is_holding():
		# The physics module is authoritative. A held mug is never reparented
		# under camera or skeleton and cannot be pushed through a wall.
		var holder_pose:=hand.get_holder_transform()
		if lifting and phase=="carry" and phase_time<.18:
			# During the initial lift retain the supported mug orientation;
			# the hand is within the calibrated reach tolerance. Avoid a
			# rotation sweep into the tabletop before clearance exists.
			holder_pose.basis=pending_pose.basis
			holder_pose.origin.x=pending_pose.origin.x
			holder_pose.origin.z=pending_pose.origin.z
		else:lifting=false
		var result:Dictionary=carry.tick(holder_pose,dt)
		carry_blocked=str(result.get("status",""))=="blocked"
		if str(result.get("status",""))=="released":
			hand.release()
			phase="idle"
			carry_blocked=false
		elif phase=="reach_place" and hand.reach_complete(.025):
			if carry.place_at(pending_pose,eye()):
				hand.release()
				phase="idle"
				carry_blocked=false
				_record_witness("mug_placed","Поставил кружку на поверхность.",pending_pose.origin)
				set_status("Кружка поставлена")
			elif phase_time>1.3:
				hand.resume_carry();phase="carry"
				set_status("Убедитесь, что поверхность свободна")
		elif phase=="reach_place" and phase_time>1.6:
			hand.resume_carry();phase="carry"
			set_status("Кисть не достаёт до поверхности")
	else:carry_blocked=false

func sync_stock()->void:
	if not is_instance_valid(stock):return
	var row:Dictionary=world.interior_runtime.fixtures.get(CHEST,{})
	var open_now:bool=not row.is_empty() and bool(row.open) and absf(float((row.pivot as Node3D).rotation.x)-float(row.opened))<.25
	stock.visible=open_now and registry.location_of(STOCK)==CHEST

func chest_accessible()->bool:
	if not registry.has_container(CHEST):return false
	var row:Dictionary=world.interior_runtime.fixtures[CHEST]
	if not bool(row.open) or absf(float((row.pivot as Node3D).rotation.x)-float(row.opened))>.15:return false
	return eye().distance_to(row.at)<2.35 and choose_target()==CHEST

func reserve_chest()->bool:
	if not chest_accessible() or not registry.reserve(CHEST,"hero"):return false
	container_open=true
	return true

func transfer_spare(to_bag:bool)->bool:
	if not container_open or not chest_accessible():return false
	var src:=CHEST if to_bag else BAG
	var dst:=BAG if to_bag else CHEST
	if not registry.transfer(STOCK,src,dst,"hero"):return false
	sync_stock()
	_record_witness("chest_transfer","Взял запасную кружку из сундука." if to_bag else "Вернул запасную кружку.",stock.global_position)
	return true

func _record_witness(kind:String,detail:String,position:Vector3)->void:
	if not world.life.ready:return
	for id in world.life.actors:
		var observer:Node3D=world.life.actors[id]
		if not is_instance_valid(observer) or not observer.visible:continue
		var head:Node3D=observer.get_meta("head")
		var delta:=position-head.global_position
		if delta.length()>4.5 or delta.length()<.05:continue
		if (-head.global_basis.z).dot(delta.normalized())<.2:continue
		if not Perception.line_of_sight(world,head.global_position,position+Vector3.UP*.10):continue
		if not Perception.line_of_sight(world,head.global_position,eye()):continue
		Perception.record(world.life.states[id],kind,"player",detail,world.life.minute,.95,.32)

func source_for(id:String)->Node3D:
	if id=="held_tankard":return carry.get_node(carry.held_id())
	if id.begins_with("tankard_"):return carry.get_node(id)
	if id=="letter":return world.lead_letter
	if id=="ledger":return world.ledger
	if id==STOCK:return stock
	return null

func snapshot()->Dictionary:
	var lights:Dictionary={}
	for id in world.interactive_candles:lights[id]=bool(world.interactive_candles[id].lit)
	return {"version":1,"carry":carry.save_state(),"inventory":registry.snapshot(),"candles":lights}

func restore(data:Variant)->bool:
	if not data is Dictionary or int(data.get("version",0))!=1:return false
	if not data.get("carry") is Dictionary or not data.get("inventory") is Dictionary or not data.get("candles") is Dictionary:return false
	if data.candles.size()!=world.interactive_candles.size():return false
	for k in world.interactive_candles:
		if not data.candles.has(k) or not data.candles[k] is bool:return false
	var old:=registry.snapshot()
	if not registry.restore(data.inventory):return false
	if not carry.restore_state(data.carry):
		registry.restore(old);return false
	for id in data.candles:world.set_candle(id,bool(data.candles[id]))
	if grip_ready:hand.release()
	phase="idle"
	sync_stock()
	return true
