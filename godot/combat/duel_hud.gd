extends Control
## Thin, read-only presentation for the fictional duel. Add below modal menus.
## See DUEL_HUD.md for the event contract.

const TEXT := Color("#e8e2d4")
const MUTED := Color("#c2b9a5")
const BRASS := Color("#b49a67")
const RULE := Color("#59574b")
const HEALTH := Color("#99585a")
const STAMINA := Color("#8e9b71")
const POISE := Color("#bb9b69")
const TRACK := Color("#1b1b18e6")
const DIRECTIONS := ["high", "left", "right", "low", "center"]
const SLOTS := [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.ZERO]
const FEEDBACK := {"parry": "Парирование", "stagger": "Потеря устойчивости", "target_stagger": "Противник потерял устойчивость"}

var _display_scale := 1.0
var _reduced_motion := false
var _opponent_name := ""
var _active := false
var _suppressed := false
var _font_override: Font
var _numbers := {}
var _direction := -1
var _notice := ""
var _notice_left := 0.0
var _last_notice := ""
var _last_event: Variant = null

func _ready() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    focus_mode = Control.FOCUS_NONE
    process_mode = Node.PROCESS_MODE_ALWAYS
    resized.connect(queue_redraw)
    set_process(false)
    _sync()

func configure(options: Dictionary = {}) -> void:
    if options.has("ui_scale"):
        _display_scale = clampf(_number(options.ui_scale, 1.0), 0.75, 1.75)
    if options.has("reduced_motion"):
        _reduced_motion = bool(options.reduced_motion)
    if options.get("opponent_name") is String or options.get("opponent_name") is StringName:
        _opponent_name = str(options.opponent_name).strip_edges()
    if options.get("font") is Font:
        _font_override = options.font
    if options.has("suppressed"):
        _suppressed = bool(options.suppressed)
        _sync()
    queue_redraw()

func show_duel(initial: Dictionary = {}) -> void:
    if not _active:
        _numbers.clear()
        _direction = -1
        _notice = ""
        _notice_left = 0.0
        _last_notice = ""
        _last_event = null
    _active = true
    update_view(initial)
    _sync()

func hide_duel() -> void:
    _active = false
    _notice_left = 0.0
    _notice = ""
    _sync()

func update_view(view: Dictionary) -> void:
    if not _active:
        return
    for key in ["player_health", "player_stamina", "player_poise", "target_health", "target_stamina", "target_poise"]:
        if view.has(key):
            _numbers[key] = clampf(_number(view[key], _numbers.get(key, 0.0)), 0.0, 1.0)
    if view.has("direction"):
        var val: Variant = view.direction
        _direction = DIRECTIONS.find(str(val)) if val is String or val is StringName else int(_number(val, -1))
        if _direction not in range(SLOTS.size()):
            _direction = -1
    if view.has("feedback"):
        var feedback := str(view.feedback)
        var identifier: Variant = view.get("feedback_id")
        if feedback.is_empty() or feedback == "none":
            _last_notice = ""
        elif FEEDBACK.has(feedback):
            var fresh: bool = identifier != _last_event if identifier != null else feedback != _last_notice
            if fresh:
                _last_event = identifier
                _last_notice = feedback
                _notice = FEEDBACK[feedback]
                _notice_left = 1.35
                _sync()
    queue_redraw()

func _sync() -> void:
    visible = _active and not _suppressed
    set_process(visible and _notice_left > 0.0)
    queue_redraw()

func _process(delta: float) -> void:
    _notice_left = maxf(0.0, _notice_left - delta)
    if _notice_left == 0.0:
        _notice = ""
        set_process(false)
    queue_redraw()

func _number(value: Variant, fallback: float) -> float:
    return float(value) if (value is int or value is float) and is_finite(float(value)) else fallback

func layout_for(viewport_size: Vector2) -> Dictionary:
    # Fit the 16:9 safe area first, then the accessibility scale. Don't spread gauges on ultrawide.
    var fit := minf(viewport_size.x / 1280.0, viewport_size.y / 720.0)
    var s := clampf(fit * _display_scale, 0.25, maxf(0.25, fit * 1.75))
    var margin := clampf(viewport_size.y * 0.12, 12.0, 110.0)
    var safe_width := minf(viewport_size.x * 0.92, viewport_size.y * 16.0 / 9.0)
    var rail_width := minf(160.0 * s, safe_width * 0.31)
    var center := viewport_size.x * 0.5
    return {
        "scale": s,
        "safe": Rect2((viewport_size.x - safe_width) * 0.5, 0, safe_width, viewport_size.y),
        "target": Rect2(center - rail_width * 0.5, margin, rail_width, 32.0 * s),
        "player": Rect2(center - rail_width * 0.5, viewport_size.y - margin - 31.0 * s, rail_width, 31.0 * s),
        "aim": Vector2(center, viewport_size.y * 0.5),
        "feedback": Vector2(center, viewport_size.y * 0.5 + 65.0 * s),
    }

func _draw() -> void:
    if not _active or _suppressed or size.x < 32 or size.y < 32:
        return
    var g := layout_for(size)
    var s: float = g.scale
    var player: Rect2 = g.player
    var target: Rect2 = g.target
    var aim: Vector2 = g.aim
    var feedback: Vector2 = g.feedback
    for i in range(3):
        var key: String = ["player_health", "player_stamina", "player_poise"][i]
        _draw_bar(player.position + Vector2(0, i * 10 * s), player.size.x, s, key, [HEALTH, STAMINA, POISE][i])
    for i in range(3):
        var key: String = ["target_health", "target_stamina", "target_poise"][i]
        _draw_bar(target.position + Vector2(0, i * 8 * s), target.size.x, s, key, [HEALTH, STAMINA, POISE][i])
    if not _opponent_name.is_empty():
        _draw_centered(_opponent_name, Vector2(aim.x, target.position.y - 10.0 * s), 13.0 * s, MUTED, g.safe.size.x * 0.9)
    for i in range(SLOTS.size()):
        var d: Vector2 = SLOTS[i]
        var at := aim + d * 22.0 * s
        var accent := i == _direction
        if d == Vector2.ZERO:
            draw_arc(at, 3.3 * s, 0.0, TAU, 16, BRASS if accent else Color(MUTED, 0.58), maxf(1.0, (1.8 if accent else 1.0) * s), true)
            continue
        draw_line(at - d * 3.0 * s, at + d * (7.0 if accent else 2.0) * s, BRASS if accent else Color(MUTED, 0.58), maxf(1.0, (2.1 if accent else 1.0) * s), true)
    if not _notice.is_empty():
        var alpha := clampf(_notice_left / 0.22, 0.0, 1.0) if not _reduced_motion else 1.0
        _draw_centered(_notice, feedback, 14.0 * s, Color(TEXT, alpha), g.safe.size.x * 0.9)

func _draw_bar(at: Vector2, width: float, scale_: float, key: String, tint: Color) -> void:
    if not _numbers.has(key):
        return
    var height := maxf(2.0, 3.0 * scale_)
    var bar := Rect2(at, Vector2(width, height))
    draw_rect(bar, TRACK)
    var filled := width * float(_numbers[key])
    if filled > 0.0:
        draw_rect(Rect2(at, Vector2(filled, height)), tint)
    draw_rect(bar, Color(RULE, 0.45), false, 1.0)

func _draw_centered(value: String, at: Vector2, font_size: float, tint: Color, max_width: float) -> void:
    var font := _font_override if _font_override else get_theme_default_font()
    var font_px := maxi(9, roundi(font_size))
    var clipped := value
    while clipped.length() > 2 and font.get_string_size(clipped, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x > max_width:
        clipped = clipped.left(clipped.length() - (2 if clipped.ends_with("…") else 1)) + "…"
    var w := font.get_string_size(clipped, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x
    var pos := at - Vector2(w * 0.5, 0.0)
    draw_string_outline(font, pos, clipped, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, 3, Color(0.06, 0.06, 0.055, tint.a * 0.94))
    draw_string(font, pos, clipped, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, tint)
