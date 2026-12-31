extends RefCounted
## Pure 60 Hz simulation. Caller owns animation, inputs, NPC decision-making,
## and collision; only an externally confirmed contact can damage anyone.

const HZ := 60
const DT := 1.0 / HZ
const BUFFER_TICKS := 9
const PARRY_TICKS := 9 # Ages 0..9: last sample is 150 ms, next is ~167 ms.
const MAX_VALUE := 100
const DODGE_COST := 18
const SIDES := ["player", "opponent"]
const DIRECTIONS := ["left", "right", "high"]
const LIGHT := {"windup": 13, "active": 13, "recovery": 17, "cost": 16, "damage": 22, "pressure": 24}
const HEAVY := {"windup": 22, "active": 16, "recovery": 26, "cost": 29, "damage": 34, "pressure": 39}
const HEAVY_MIN_CHARGE := 18
const HEAVY_MAX_CHARGE := 48

var _tick := 0
var _carry := 0.0
var _serial := 0
var _events: Array[Dictionary] = []
var _fighters: Dictionary = {
	"player": _make_fighter(),
	"opponent": _make_fighter()
}

static func _make_fighter() -> Dictionary:
	return {
		"state": "idle", "since": 0, "until": 0, "stamina": 100, "health": 100,
		"posture": 0, "guard_held": false, "guard_since": -100, "direction": "",
		"heavy": false, "released": false, "swing_id": 0, "spent": false, "buffer": {},
		"stamina_ready": 0, "posture_ready": 0
	}

func advance(delta: float) -> int:
	if not is_finite(delta) or delta <= 0.0:
		return 0
	_carry += minf(delta, 0.25)
	var count := 0
	while _carry + 1e-10 >= DT:
		_carry -= DT
		if _carry < 0:
			_carry = 0.0
		step()
		count += 1
	return count

func step() -> void:
	_tick += 1
	for side in SIDES:
		var f: Dictionary = _fighters[side]
		if f.state == "defeat":
			continue
		if not f.buffer.is_empty() and _tick > f.buffer.expires:
			f.buffer.clear()
		match f.state:
			"windup":
				if _tick >= f.until and (not f.heavy or f.released or _tick >= f.since + HEAVY_MAX_CHARGE):
					_enter(side, "active", _profile(f).active)
			"active":
				if _tick >= f.until:
					_enter(side, "recovery", _profile(f).recovery)
			"recovery", "stagger":
				if _tick >= f.until:
					_enter(side, "guard" if f.guard_held else "idle")
					if f.guard_held:
						f.guard_since = _tick - PARRY_TICKS - 1
					_flush(side)
		if f.state in ["idle", "guard"]:
			if _tick >= f.stamina_ready and _tick % (4 if f.guard_held else 2) == 0:
				f.stamina = mini(MAX_VALUE, f.stamina + 1)
			if _tick >= f.posture_ready and _tick % 3 == 0:
				f.posture = maxi(0, f.posture - 1)

func request_attack(side: String, direction: String, heavy: bool = false) -> bool:
	if not _fighters.has(side) or direction not in DIRECTIONS or not _live():
		return false
	var f: Dictionary = _fighters[side]
	if f.state in ["idle", "guard"]:
		return _start(side, direction, heavy, false)
	if f.state not in ["windup", "active", "recovery"] or not f.buffer.is_empty():
		return false
	f.buffer = {"direction": direction, "heavy": heavy, "released": false, "expires": _tick + BUFFER_TICKS}
	return true

func release_attack(side: String) -> bool:
	if not _fighters.has(side) or not _live():
		return false
	var f: Dictionary = _fighters[side]
	if not f.buffer.is_empty() and f.buffer.heavy and not f.buffer.released:
		f.buffer.released = true
		return true
	if f.state != "windup" or not f.heavy or f.released:
		return false
	f.released = true
	# A charged move never skips its minimum tell. Held longer = longer windup.
	f.until = maxi(f.since + HEAVY_MIN_CHARGE + 4, _tick + 1)
	return true

func guard(side: String, held: bool) -> bool:
	if not _fighters.has(side) or not _live():
		return false
	var f: Dictionary = _fighters[side]
	if f.guard_held == held:
		return false
	f.guard_held = held
	if held and f.state == "idle":
		f.guard_since = _tick
		_enter(side, "guard")
	elif not held and f.state == "guard":
		_enter(side, "idle")
	return true

# Grant and spend for one world-authoritative dodge. No immunity or teleport;
# caller must own movement/collision and call once for an actual dodge request.
func try_dodge(side: String) -> bool:
	if not _fighters.has(side) or not _live():
		return false
	var f: Dictionary = _fighters[side]
	if f.state not in ["idle", "guard"] or f.stamina < DODGE_COST:
		return false
	f.stamina -= DODGE_COST
	f.stamina_ready = _tick + 30
	_events.append({"type": "dodge", "side": side, "tick": _tick})
	return true

func contact(attacker: String, defender: String, swing_id: int, confirmed: bool, guard_contact: bool = true) -> String:
	if not confirmed or not _live() or not _fighters.has(attacker) or not _fighters.has(defender) or attacker == defender:
		return "rejected"
	var a: Dictionary = _fighters[attacker]
	var d: Dictionary = _fighters[defender]
	if a.state != "active" or a.swing_id != swing_id or a.spent:
		return "rejected"
	a.spent = true
	var profile := _profile(a)
	var outcome := "hit"
	if guard_contact and d.state == "guard" and d.stamina > 0 and _tick - d.guard_since <= PARRY_TICKS:
		outcome = "parry"
		d.stamina = maxi(0, d.stamina - 4)
		d.stamina_ready = _tick + 22
		_add_posture(attacker, 35)
		if a.state != "stagger":
			_stagger(attacker, 24)
	elif guard_contact and d.state == "guard" and d.stamina > 0:
		outcome = "block"
		d.stamina = maxi(0, d.stamina - (16 if a.heavy else 10))
		d.stamina_ready = _tick + 24
		_add_posture(defender, int(profile.pressure))
		if d.stamina == 0 and d.state != "stagger":
			_stagger(defender, 34)
	else:
		d.health = maxi(0, d.health - int(profile.damage))
		if d.health == 0:
			d.guard_held = false
			d.buffer.clear()
			a.buffer.clear()
			_enter(defender, "defeat")
		else:
			_add_posture(defender, int(profile.pressure) + 10)
	_events.append({"type": "contact", "tick": _tick, "result": outcome, "attacker": attacker, "defender": defender, "swing_id": swing_id})
	return outcome

func _live() -> bool:
	return _fighters.player.state != "defeat" and _fighters.opponent.state != "defeat"

func _add_posture(side: String, amount: int) -> void:
	var f: Dictionary = _fighters[side]
	f.posture = mini(MAX_VALUE, f.posture + amount)
	f.posture_ready = _tick + 42
	if f.posture >= MAX_VALUE:
		_stagger(side, 38)
		f.posture = 45

func _stagger(side: String, ticks: int) -> void:
	var f: Dictionary = _fighters[side]
	f.buffer.clear()
	_enter(side, "stagger", ticks)

func _profile(fighter: Dictionary) -> Dictionary:
	return HEAVY if fighter.heavy else LIGHT

func _enter(side: String, state: String, ticks: int = 0) -> void:
	var f: Dictionary = _fighters[side]
	f.state = state
	f.since = _tick
	f.until = _tick + ticks
	_events.append({"type": "state", "side": side, "state": state, "tick": _tick, "swing_id": f.swing_id})

func _start(side: String, direction: String, heavy: bool, released: bool) -> bool:
	var f: Dictionary = _fighters[side]
	var profile: Dictionary = HEAVY if heavy else LIGHT
	if f.stamina < int(profile.cost):
		return false
	f.stamina -= int(profile.cost)
	f.stamina_ready = _tick + 30
	f.direction = direction
	f.heavy = heavy
	f.released = released
	f.spent = false
	_serial += 1
	f.swing_id = _serial
	_enter(side, "windup", profile.windup)
	return true

func _flush(side: String) -> void:
	var f: Dictionary = _fighters[side]
	if f.buffer.is_empty():
		return
	var buffered: Dictionary = f.buffer
	f.buffer = {}
	if _live():
		_start(side, buffered.direction, buffered.heavy, buffered.released)

func view(side: String) -> Dictionary:
	return _fighters[side].duplicate(true) if _fighters.has(side) else {}

func snapshot() -> Dictionary:
	return {"tick": _tick, "fighters": _fighters.duplicate(true)}

func drain_events() -> Array[Dictionary]:
	var out := _events
	_events = []
	return out
