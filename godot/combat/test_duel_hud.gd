extends SceneTree
var failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_test")

func _require(test: bool, clue: String) -> void:
    if not test:
        failures.append(clue)

func _test() -> void:
    var scene := Control.new()
    root.add_child(scene)
    var hud = load("res://combat/duel_hud.gd").new()
    scene.add_child(hud)
    _require(not hud.visible and hud.mouse_filter == Control.MOUSE_FILTER_IGNORE and hud.focus_mode == Control.FOCUS_NONE, "initial/modal safety")
    hud.configure({"opponent_name":"Эталонный соперник"})
    hud.show_duel({"player_health": 0.75, "player_stamina": 0.45, "player_poise": 0.9, "target_health": 0.65, "target_stamina": 0.2, "target_poise": 0.3})
    for viewport_size in [Vector2(1280,720), Vector2(2560,1080), Vector2(3440,1440), Vector2(3840,2160)]:
        scene.size = viewport_size
        await process_frame
        await process_frame
        _require(hud.size.is_equal_approx(viewport_size), "actual full rect %s" % str(hud.size))
        for scale_ in [0.75, 1.0, 1.25, 1.75]:
            hud.configure({"ui_scale":scale_})
            var layout: Dictionary = hud.layout_for(viewport_size)
            _require(layout.safe.encloses(layout.player) and layout.safe.encloses(layout.target), "layout bounds")
            _require(layout.player.position.y > layout.feedback.y and layout.aim.y > layout.target.end.y, "elements overlap")
            hud.queue_redraw()
            await process_frame
    for i in range(5):
        hud.update_view({"direction": hud.DIRECTIONS[i]})
        _require(hud._direction == i, "direction label " + str(i))
    hud.update_view({"direction": "bad", "target_health":20, "target_stamina":-3, "target_poise": NAN})
    _require(hud._direction == -1 and hud._numbers.target_health == 1 and hud._numbers.target_stamina == 0 and hud._numbers.target_poise == 0.3, "invalid telemetry")
    hud.update_view({"feedback":"parry", "feedback_id":1})
    _require(hud._notice == "Парирование", "parry")
    hud._process(0.5)
    var before: float = hud._notice_left
    hud.update_view({"feedback":"parry", "feedback_id":1})
    _require(is_equal_approx(hud._notice_left, before), "duplicate event restarted")
    hud.update_view({"feedback":"target_stagger", "feedback_id":2})
    _require(hud._notice == "Противник потерял устойчивость", "foe stagger")
    hud.configure({"suppressed":true})
    _require(not hud.visible and not hud.is_processing(), "menu not suppressed")
    hud.configure({"suppressed":false,"reduced_motion":true})
    _require(hud.visible and hud.is_processing(), "did not restore after menu")
    hud._process(1.5)
    _require(hud._notice.is_empty() and not hud.is_processing(), "notice did not expire")
    hud.hide_duel()
    _require(not hud.visible, "end did not hide")
    hud.show_duel()
    _require(hud._numbers.is_empty() and hud._notice.is_empty() and hud._direction == -1, "stale duel data")
    print("DUEL_HUD_RESOLUTION_AND_EVENTS failures=", failures)
    quit(0 if failures.is_empty() else 1)
