extends RefCounted
## Read collision-authoritative contacts after the player's move_and_slide.
## No second body move, no NPC impulse or invented information from afar.
const Perception=preload("res://npc/perception_memory.gd")
const HERO_MASS:=78.
const Impact=preload("res://physics/character_impact.gd")
var body_impact:=Impact.new()
var time:=0.
var cooldowns:Dictionary={}
var events:=0
var last_event:Dictionary={}
func update(dt:float,body:CharacterBody3D,pre_slide:Vector3,world:Node3D)->Dictionary:
	time+=maxf(dt,0.)
	if not body_impact.active.is_empty():body_impact.prune()
	if not is_instance_valid(body) or not is_instance_valid(world):return {}
	var strongest:Dictionary={}
	for i in range(body.get_slide_collision_count()):
		var c:=body.get_slide_collision(i)
		var n:=c.get_normal()
		# Floors, small stair/ground contacts and slopes are not body impacts.
		if absf(n.y)>.45:continue
		var impact:=maxf(0.,-Vector3(pre_slide.x,0.,pre_slide.z).dot(n))
		if impact<.8:continue
		var other:=c.get_collider() as CollisionObject3D
		if not is_instance_valid(other):continue
		var actor:=other.get_parent() as Node3D
		var id:=str(actor.get_meta("npc_id","")) if is_instance_valid(actor) else ""
		if not id.is_empty() and (other.collision_layer&2)!=0:
			# Only an actual physical encounter is known to the involved NPC.
			# Memory is bounded in the existing system. Incidental brushes are
			# not penalized as crime; only a strong collision irritates.
			if not world.life.ready or not world.life.states.has(id):continue
			if time<float(cooldowns.get(id,-1.)):continue
			cooldowns[id]=time+2.2
			var state:Dictionary=world.life.states[id]
			var severe:=impact>2.65
			Perception.record(state,"body_contact","player","Наёмник сильно толкнул меня." if severe else "Наёмник задел меня при встрече.",world.life.minute,1.,.32 if severe else .12)
			if severe:Perception.relationship(state,"player",-.025,world.life.minute)
			events+=1
			var reduced_mass:=HERO_MASS*70./(HERO_MASS+70.)
			var event:Dictionary={"npc_id":id,"position":c.get_position(),"normal":n,"speed":impact,"impulse_estimate":reduced_mass*impact,"severe":severe}
			body_impact.react(actor,event)
			if strongest.is_empty() or impact>float(strongest.speed):strongest=event
	if not strongest.is_empty():last_event=strongest
	return strongest
func reset()->void:
	time=0.;cooldowns.clear();last_event.clear();body_impact.reset()
