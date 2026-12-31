extends SceneTree

const DUEL = preload("duel_state.gd")
const LIGHT_WINDUP: int = DUEL.LIGHT.windup
const LIGHT_ACTIVE: int = DUEL.LIGHT.active
const LIGHT_TOTAL: int = DUEL.LIGHT.windup + DUEL.LIGHT.active + DUEL.LIGHT.recovery
const HEAVY_WINDUP: int = DUEL.HEAVY.windup
const HEAVY_POST_WINDUP: int = DUEL.HEAVY.active + DUEL.HEAVY.recovery
var failures := 0

func _initialize() -> void:
	check(LIGHT_ACTIVE == 13 and DUEL.HEAVY.active == 16 and LIGHT_TOTAL < DUEL.HZ, "cadence contract for animation and physics")
	test_timing()
	test_contacts()
	test_body_contact_and_dodge()
	test_charge_buffer()
	test_posture_and_defeat()
	test_render_cadence()
	print("Duel state: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(0 if failures == 0 else 1)

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func at_ticks(duel, ticks: int) -> void:
	for i in ticks:
		duel.step()

func test_timing() -> void:
	for age in [0, 9, 10, 12]:
		var d = DUEL.new()
		check(d.request_attack("player", "left"), "request light")
		at_ticks(d, LIGHT_WINDUP - age)
		check(d.guard("opponent", true), "guard on edge")
		at_ticks(d, age)
		check(not d.guard("opponent", true), "holding guard cannot refresh timing")
		var result: String = d.contact("player", "opponent", d.view("player").swing_id, true)
		check(result == ("parry" if age <= 9 else "block"), "guard result at age=%d" % age)
		check(d.view("opponent").health == 100, "guards prevent health damage")
		check(d.contact("player", "opponent", d.view("player").swing_id, true) == "rejected", "defended swing cannot be repeated")
		check(d.view("opponent").stamina == (96 if age <= 9 else 90), "guard stamina cost")
		if age <= 9:
			check(d.view("player").state == "stagger", "parry interrupts attacker")

func test_contacts() -> void:
	var d = DUEL.new()
	check(not d.request_attack("player", "invalid") and not d.request_attack("other", "high"), "unknown input rejected")
	check(not d.guard("other", true) and not d.release_attack("player"), "invalid guard and release")
	check(d.request_attack("player", "high"), "start attack")
	var id: int = d.view("player").swing_id
	check(d.view("player").stamina == 84, "attack spends stamina once")
	check(d.contact("player", "opponent", id, true) == "rejected", "windup has no contact")
	at_ticks(d, LIGHT_WINDUP)
	check(d.view("opponent").health == 100, "active timer alone does not hit")
	check(d.contact("player", "opponent", id, false) == "rejected", "no external confirmation")
	check(d.contact("player", "opponent", id + 1, true) == "rejected", "other swing cannot contact")
	check(d.contact("player", "player", id, true) == "rejected", "self rejected")
	check(d.contact("player", "opponent", id, true) == "hit", "confirmed event accepted")
	check(d.contact("player", "opponent", id, true) == "rejected", "duplicate accepted once")
	check(d.view("opponent").health == 78, "deterministic damage")
	at_ticks(d, LIGHT_ACTIVE)
	check(d.contact("player", "opponent", id, true) == "rejected", "recovery cannot contact")
	var events: Array = d.drain_events()
	check(events.filter(func(event): return event.type == "contact").size() == 1 and d.drain_events().is_empty(), "events drain once")

func test_body_contact_and_dodge() -> void:
	var d = DUEL.new()
	d.request_attack("player", "left")
	at_ticks(d, LIGHT_WINDUP)
	d.guard("opponent", true)
	var id: int = d.view("player").swing_id
	check(d.contact("player", "opponent", id, true, false) == "hit", "body bypasses uncontacted guard")
	check(d.view("opponent").health == 78 and d.view("opponent").stamina == 100, "bypass takes damage without paying for a block")
	check(d.contact("player", "opponent", id, true, true) == "rejected", "body hit consumes guard contact opportunity")
	d = DUEL.new()
	d.request_attack("player", "left")
	at_ticks(d, LIGHT_WINDUP)
	d.guard("opponent", true)
	check(d.contact("player", "opponent", d.view("player").swing_id, true, true) == "parry", "verified guard contact preserves timed parry")
	d = DUEL.new()
	check(not d.try_dodge("unknown"), "unknown fighter cannot dodge")
	check(d.try_dodge("player") and d.view("player").stamina == 82, "dodge grant charges 18")
	d.request_attack("player", "left")
	check(not d.try_dodge("player") and d.view("player").stamina == 66, "windup cannot dodge")
	at_ticks(d, LIGHT_WINDUP)
	check(d.try_dodge("opponent"), "idle defender can dodge")
	check(d.contact("player", "opponent", d.view("player").swing_id, true, false) == "hit", "dodge grants no fake immunity")
	for i in 4:
		check(d.try_dodge("opponent"), "available stamina permits a grant")
	check(not d.try_dodge("opponent"), "insufficient stamina blocks dodge")

func test_charge_buffer() -> void:
	var d = DUEL.new()
	check(d.request_attack("player", "right", true), "starts heavy")
	at_ticks(d, 12)
	check(d.release_attack("player") and not d.release_attack("player"), "release edge")
	at_ticks(d, DUEL.BUFFER_TICKS)
	check(d.view("player").state == "windup", "minimum heavy tell holds")
	d.step()
	check(d.view("player").state == "active", "heavy becomes active at minimum windup")
	d = DUEL.new()
	check(d.request_attack("player", "right", true), "restarts heavy")
	at_ticks(d, DUEL.HEAVY_MAX_CHARGE - 1)
	check(d.view("player").state == "windup", "charged hold delays activation")
	d.step()
	check(d.view("player").state == "active", "maximum charge auto-releases")

	d = DUEL.new()
	check(d.request_attack("player", "left"), "buffer test starts light")
	at_ticks(d, LIGHT_TOTAL - DUEL.BUFFER_TICKS) # Last accepted tick.
	check(d.request_attack("player", "right", true), "one buffered input")
	check(not d.request_attack("player", "high"), "cannot replace occupied buffer")
	check(d.release_attack("player"), "release reaches buffered heavy")
	at_ticks(d, DUEL.BUFFER_TICKS)
	check(d.view("player").state == "windup" and d.view("player").direction == "right" and d.view("player").released, "buffer consumed in time")
	d = DUEL.new()
	d.request_attack("player", "left")
	at_ticks(d, LIGHT_TOTAL - DUEL.BUFFER_TICKS - 1) # One tick too early.
	d.request_attack("player", "right")
	at_ticks(d, DUEL.BUFFER_TICKS + 1)
	check(d.view("player").state == "idle", "expired buffer not consumed")

	d = DUEL.new()
	for i in 3:
		check(d.request_attack("player", "high", true), "heavy available before exhaustion")
		d.release_attack("player")
		at_ticks(d, HEAVY_WINDUP + HEAVY_POST_WINDUP)
	check(not d.request_attack("player", "high", true), "stamina gates new attack")
	at_ticks(d, 46)
	check(d.request_attack("player", "high", true), "stamina recovers")

func test_posture_and_defeat() -> void:
	var d = DUEL.new()
	for i in 3:
		check(d.request_attack("player", "left"), "parry series begins")
		at_ticks(d, LIGHT_WINDUP)
		d.guard("opponent", true)
		check(d.contact("player", "opponent", d.view("player").swing_id, true) == "parry", "parry series contact")
		if i < 2:
			d.guard("opponent", false)
			at_ticks(d, 24)
	check(d.view("player").posture == 45 and d.view("player").until - d.view("player").since == 38, "posture break uses long stagger")
	d = DUEL.new()
	for i in 3:
		check(d.request_attack("opponent", "high", true), "both sides can use same rules")
		d.release_attack("opponent")
		at_ticks(d, HEAVY_WINDUP)
		check(d.contact("opponent", "player", d.view("opponent").swing_id, true) == "hit", "enemy contact")
		at_ticks(d, HEAVY_POST_WINDUP)
	check(d.view("player").state == "defeat" and d.view("player").health == 0, "defeat at zero health")
	check(not d.request_attack("player", "left") and not d.guard("opponent", true), "no actions after defeat")

func run_render_cadence(hz: int) -> Dictionary:
	var d = DUEL.new()
	check(d.advance(-1.0) == 0 and d.advance(0.0) == 0 and d.advance(INF) == 0, "invalid delta dropped")
	for second in 12:
		var side := "player" if second % 2 == 0 else "opponent"
		if second % 3 == 0:
			d.request_attack(side, "left", true)
		else:
			d.request_attack(side, "right")
		for frame in hz:
			d.advance(1.0 / float(hz))
			if (frame + 1) * 2 == hz and second % 3 == 0:
				d.release_attack(side)
		check(d.snapshot().tick == (second + 1) * 60, "60-Hz count at render %d" % hz)
	return {"state": d.snapshot(), "events": d.drain_events()}

func test_render_cadence() -> void:
	var standard := run_render_cadence(60)
	for hz in [30, 90, 120, 144]:
		check(run_render_cadence(hz) == standard, "identical state and events at %d Hz render" % hz)
