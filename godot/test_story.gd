extends SceneTree
const Story = preload("res://story.gd")

func _init() -> void:
	var a = Story.new()
	var b = Story.new()
	var checks := [
		not a.take_ledger(),
		not a.settle("deal"),
		a.accept("proof"),
		not a.accept("deal"),
		not a.settle("proof"),
		a.take_ledger(),
		not a.take_ledger(),
		not a.settle("deal"),
		a.settle("proof"),
		not a.settle("proof"),
		a.objective().begins_with("18"),
		b.accept("deal"),
		not b.take_ledger(),
		b.settle("deal"),
		b.objective().begins_with("12"),
		not Story.new().start_lead(),
		not a.read_letter(),
		not a.choose_witness("named"),
		a.start_lead(),
		not a.start_lead(),
		a.objective().contains("ящик"),
		a.read_letter(),
		not a.read_letter(),
		not a.choose_witness("invalid"),
		a.choose_witness("named"),
		not a.choose_witness("protected"),
		a.objective().contains("записаны"),
		b.start_lead(),
		b.read_letter(),
		b.choose_witness("protected"),
		b.objective().contains("скрыто")
	]
	var passed := not checks.has(false)
	print("Story checks: ", checks.count(true), "/", checks.size())
	quit(0 if passed else 1)
