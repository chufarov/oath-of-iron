extends RefCounted

const DATA = preload("contract_data.gd")
const VERSION := 1
const MAX_STEPS := 8192
const MAX_MINUTES := 10080
const REPUTATION_KEYS := ["reliability", "conscience", "discretion"]
const FACTION_KEYS := ["nobility", "townsfolk", "guild", "watch"]

var _s: Dictionary = {
	"phase": "locked", "outcome": "", "prologue_result": "", "witness": "",
	"money": 0, "terms": "regular", "agreed_price": 28, "advance": 0,
	"reward_due": 0, "reward_claimed": false, "elapsed": 0,
	"evidence": {}, "flags": {}, "pending": [],
	"reputation": {"reliability": 0, "conscience": 0, "discretion": 0},
	"factions": {"nobility": 0, "townsfolk": 0, "guild": 0, "watch": 0},
}
var _steps: Array = []

func offer(prologue_result: String, witness: String) -> bool:
	if _s.phase != "locked" or prologue_result not in ["proof", "deal"] or witness not in ["named", "protected"]:
		return false
	_s.phase = "offered"
	_s.prologue_result = prologue_result
	_s.witness = witness
	_s.money = 18 if prologue_result == "proof" else 12
	_s.evidence["sealed_letter"] = DATA.EVIDENCE.sealed_letter.duplicate(true)
	if witness == "named":
		_s.evidence["marta_testimony"] = DATA.EVIDENCE.marta_testimony.duplicate(true)
	_steps.append(["offer", prologue_result, witness])
	return true

func negotiate(mode: String) -> bool:
	if _s.phase != "offered" or not DATA.TERMS.has(mode) or _steps.size() >= MAX_STEPS - 16:
		return false
	if mode == "higher" and _s.prologue_result != "proof" and _s.witness != "named":
		return false
	_s.terms = mode
	_s.agreed_price = DATA.TERMS[mode].price
	_steps.append(["negotiate", mode])
	return true

func accept() -> bool:
	if _s.phase != "offered":
		return false
	_s.phase = "active"
	_s.advance = DATA.TERMS[_s.terms].advance
	_s.money += _s.advance
	_steps.append(["accept"])
	return true

func decline() -> bool:
	if _s.phase != "offered":
		return false
	_finish("declined")
	_steps.append(["decline"])
	return true

func record_evidence(id: String) -> bool:
	if _s.phase != "active" or not DATA.EVIDENCE.has(id) or _s.evidence.has(id):
		return false
	if id == "marta_testimony" and _s.witness != "named":
		return false
	_s.evidence[id] = DATA.EVIDENCE[id].duplicate(true)
	_steps.append(["record_evidence", id])
	return true

func available_outcomes() -> Array[String]:
	var result: Array[String] = []
	if _s.phase != "active":
		return result
	result.assign(["killed", "failed"])
	if _s.evidence.has("poet_manuscript") or _s.evidence.has("porter_testimony"):
		result.append("protect")
	var corroborated: bool = _s.evidence.has("marta_testimony") or _s.evidence.has("porter_testimony")
	if _s.evidence.has("collector_ledger") and _s.evidence.has("poet_manuscript") and corroborated:
		result.append("expose")
	if _s.evidence.has("poet_manuscript") and (_s.evidence.has("collector_ledger") or corroborated):
		result.append("deal")
	return result

# Only the game world may assert confirmed for an event it actually observed.
# UI buttons must never construct a poet_death event or call resolve("killed", ...) directly.
func resolve(outcome: String, proof_of_action: Dictionary) -> bool:
	if outcome not in available_outcomes() or proof_of_action.size() != 3:
		return false
	var rule: Dictionary = DATA.OUTCOMES[outcome]
	if not proof_of_action.get("confirmed") is bool or not proof_of_action.confirmed:
		return false
	var actor_matches: bool = proof_of_action.get("actor") == rule.actor or (outcome == "expose" and proof_of_action.get("actor") == "ger")
	if not (actor_matches and proof_of_action.get("event") == rule.event) and not (outcome == "failed" and proof_of_action.get("actor") == "baron" and proof_of_action.get("event") == "abandoned"):
		return false
	_finish(outcome)
	_steps.append(["resolve", outcome, proof_of_action.duplicate(true)])
	return true

func _finish(outcome: String) -> void:
	var rule: Dictionary = DATA.OUTCOMES[outcome]
	_s.phase = "resolved"
	_s.outcome = outcome
	if outcome == "killed":
		_s.reward_due = maxi(_s.agreed_price - _s.advance, 0)
	else:
		_s.reward_due = int(rule.pay)
	for i in REPUTATION_KEYS.size():
		_s.reputation[REPUTATION_KEYS[i]] += rule.reputation[i]
	for i in FACTION_KEYS.size():
		_s.factions[FACTION_KEYS[i]] += rule.factions[i]
	_s.pending.append({"at": _s.elapsed + int(rule.after), "id": rule.consequence})

func claim_reward() -> int:
	if _s.phase != "resolved" or _s.reward_claimed or _s.reward_due <= 0:
		return 0
	_s.reward_claimed = true
	_s.money += _s.reward_due
	_steps.append(["claim_reward"])
	return _s.reward_due

func tick(game_minutes: int) -> Array[String]:
	var applied: Array[String] = []
	if _s.phase != "resolved" or _s.pending.is_empty() or game_minutes <= 0 or game_minutes > MAX_MINUTES:
		return applied
	_s.elapsed += game_minutes
	for pending in _s.pending.duplicate():
		if pending.at <= _s.elapsed:
			_s.pending.erase(pending)
			_s.flags[pending.id] = true
			applied.append(pending.id)
	if not _steps.is_empty() and _steps.back()[0] == "tick":
		var previous: int = _steps.back()[1]
		if previous + game_minutes <= MAX_MINUTES:
			_steps.back()[1] += game_minutes
			return applied
	_steps.append(["tick", game_minutes])
	return applied

func objective() -> String:
	match _s.phase:
		"locked": return "Завершите пролог Вальденбурга."
		"offered": return "Обсудите цену с бароном или откажитесь."
		"active": return "Найдите Иво. Сверьте письмо, показания и городские счета."
		"resolved":
			if _s.reward_due > 0 and not _s.reward_claimed:
				return "Получите расчёт за «Цену чернил»: %s грошей." % _s.reward_due
			return str(DATA.OUTCOMES[_s.outcome].summary) if _s.pending.is_empty() else "Поручение закрыто. Город ещё не знает, чем всё кончилось."
	return ""

func snapshot() -> Dictionary:
	var result := _s.duplicate(true)
	result["version"] = VERSION
	result["steps"] = _steps.duplicate(true)
	return result

func restore(saved: Dictionary) -> bool:
	var steps = saved.get("steps")
	if typeof(saved.get("version")) != TYPE_INT or saved.version != VERSION or not steps is Array or steps.size() > MAX_STEPS:
		return false
	# Validate by replaying in an isolated state, then compare every derived field.
	# Nothing is copied until the entire snapshot has passed.
	var candidate = get_script().new()
	for step in steps:
		if not step is Array or step.is_empty() or not step[0] is String:
			return false
		var ok := false
		match step[0]:
			"offer":
				ok = step.size() == 3 and step[1] is String and step[2] is String and candidate.offer(step[1], step[2])
			"negotiate":
				ok = step.size() == 2 and step[1] is String and candidate.negotiate(step[1])
			"accept":
				ok = step.size() == 1 and candidate.accept()
			"decline":
				ok = step.size() == 1 and candidate.decline()
			"record_evidence":
				ok = step.size() == 2 and step[1] is String and candidate.record_evidence(step[1])
			"resolve":
				ok = step.size() == 3 and step[1] is String and step[2] is Dictionary and candidate.resolve(step[1], step[2])
			"claim_reward":
				ok = step.size() == 1 and candidate.claim_reward() > 0
			"tick":
				if step.size() == 2 and step[1] is int:
					var before: int = candidate._s.elapsed
					candidate.tick(step[1])
					ok = candidate._s.elapsed > before
		if not ok:
			return false
	if candidate.snapshot() != saved:
		return false
	_s = candidate._s
	_steps = candidate._steps
	return true
