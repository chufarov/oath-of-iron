extends SceneTree

const CONTRACT = preload("ink_contract.gd")
const SAVE_PATH := "user://test_ink_contract.save"
var bad := 0

func _initialize() -> void:
	_run()

func verify(ok: bool, label: String) -> void:
	if not ok:
		bad += 1
		push_error(label)

func world_proof(event: String, actor: String) -> Dictionary:
	return {"event": event, "actor": actor, "confirmed": true}

func active(result: String = "proof", witness: String = "named"):
	var instance = CONTRACT.new()
	verify(instance.offer(result, witness), "offer accepted after prologue")
	verify(instance.accept(), "start contract")
	return instance

func _run() -> void:
	var c = CONTRACT.new()
	verify(not c.offer("", "named") and not c.offer("proof", "") and not c.accept(), "prologue gate")
	verify(c.restore(c.snapshot()), "locked roundtrip")
	verify(c.offer("deal", "protected") and c.snapshot().money == 12, "deal funds carry")
	verify(not c.offer("proof", "named"), "offer single entry")
	verify(not c.negotiate("higher") and c.negotiate("advance"), "protected deal price limits")
	verify(c.accept() and not c.accept() and c.snapshot().money == 20, "advance paid exactly once")
	verify(not c.decline() and not c.record_evidence("marta_testimony"), "no active refusal or disclosure of protected witness")
	verify(not c.record_evidence("made_up") and c.record_evidence("watch_rumor") and not c.record_evidence("watch_rumor"), "evidence whitelist and uniqueness")
	verify(c.snapshot().evidence.watch_rumor.reliability == "unverified", "rumor labeled")
	verify(not c.resolve("killed", {}) and not c.resolve("killed", world_proof("safe_exit", "poet")), "no text-only killed")
	verify(not c.resolve("killed", world_proof("poet_death", "baron")), "wrong target")
	verify(not c.resolve("killed", {"event": "poet_death", "actor": "poet", "confirmed": 1}), "proof needs typed true")
	verify(c.resolve("killed", world_proof("poet_death", "poet")), "killed with actor event")
	verify(c.claim_reward() == 18 and c.claim_reward() == 0 and c.snapshot().money == 38, "contract remainder and idempotence")
	verify(not c.resolve("failed", world_proof("poet_missing", "poet")), "terminal result single")
	verify(c.tick(-1).is_empty() and c.tick(26).is_empty() and c.tick(18).is_empty(), "delayed consequence")
	var before: Dictionary = c.snapshot()
	var copy = CONTRACT.new()
	verify(copy.restore(before) and copy.snapshot() == before, "restoring before delayed event")
	verify(copy.tick(1) == ["collector_returns"] and copy.tick(1).is_empty(), "exact deadline, no replay")
	verify(copy.snapshot().flags.has("collector_returns"), "consequence flag persisted")
	var edited := before.duplicate(true)
	edited.money += 1
	verify(not copy.restore(edited) and copy.snapshot().flags.has("collector_returns"), "tamper reject atomically")
	edited = before.duplicate(true)
	edited.steps.append(["tick", "1"])
	verify(not copy.restore(edited), "bad shape reject")
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_var(copy.snapshot())
	file = null
	file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	var loaded = CONTRACT.new()
	verify(loaded.restore(file.get_var()) and loaded.snapshot() == copy.snapshot(), "Godot Variant save/load")
	file = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

	c = active("proof", "protected")
	var expose := world_proof("publish_record", "ger")
	verify(c.snapshot().money == 18, "proof funds carry")
	verify(c.record_evidence("collector_ledger") and c.record_evidence("poet_manuscript") and c.record_evidence("watch_rumor"), "collect evidence")
	verify(not c.resolve("expose", expose), "rumor cannot stand in for direct witness")
	verify(c.record_evidence("porter_testimony") and c.resolve("expose", expose) and c.claim_reward() == 14, "protected Marta expose via porter")
	verify(c.tick(30) == ["watch_opens_inquiry"], "investigation delay")
	c = active()
	verify(c.record_evidence("poet_manuscript") and c.resolve("protect", world_proof("safe_exit", "poet")) and c.claim_reward() == 8, "rescue path")
	verify(c.tick(45) == ["poet_writes_from_exile"], "exile sequel")
	c = active()
	verify(c.record_evidence("poet_manuscript") and c.resolve("deal", world_proof("baron_agreement", "baron")) and c.claim_reward() == 18, "deal using named witness")
	verify(c.tick(60) == ["baron_suspends_collection"], "deal changes collection")
	c = CONTRACT.new()
	verify(c.offer("proof", "named") and c.negotiate("higher") and c.snapshot().agreed_price == 34 and c.decline(), "negotiation and refusal")
	verify(c.claim_reward() == 0 and c.tick(60) == ["patron_hires_rival"], "refusal consequences")
	c = active()
	verify(c.resolve("failed", world_proof("poet_missing", "poet")) and c.claim_reward() == 0, "fail-forward resolution")
	verify(c.tick(45) == ["watch_searches_for_poet"], "fail-forward sequel")
	c = active()
	verify(c.resolve("failed", world_proof("abandoned", "baron")) and c.restore(c.snapshot()), "explicit abandonment and replay")
	print("Ink contract: ", "PASS" if bad == 0 else "FAIL (%d)" % bad)
	quit(0 if bad == 0 else 1)
