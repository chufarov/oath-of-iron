extends PanelContainer
## Read-only view. Contract state, availability and spoilers are owned by the manager.

const IronTheme := preload("res://ui/core/iron_theme.gd")
const EMPTY := "В книге пока нет доступных контрактов."
var scroller: ScrollContainer
var entries: VBoxContainer

func render(view: Dictionary) -> void:
    if is_instance_valid(scroller):
        remove_child(scroller)
        scroller.queue_free()
    scroller = ScrollContainer.new()
    scroller.name = "ContractScroll"
    scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroller.follow_focus = true
    scroller.focus_mode = Control.FOCUS_ALL
    scroller.gui_input.connect(_scroll_keys)
    add_child(scroller)
    var margins := MarginContainer.new()
    margins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for side in ["top", "bottom", "left", "right"]:
        margins.add_theme_constant_override("margin_" + side, 18)
    scroller.add_child(margins)
    entries = VBoxContainer.new()
    entries.add_theme_constant_override("separation", 8)
    margins.add_child(entries)
    if view.is_empty() or view.get("visible", true) == false:
        _line(entries, EMPTY, 17, IronTheme.MUTED)
        return
    var state := _text(view.get("state_label", view.get("state", "")))
    if not state.is_empty():
        _line(entries, state.to_upper(), 13, IronTheme.BRASS, true)
    _line(entries, _text(view.get("title", "Контракт")), 27, IronTheme.TEXT, true)
    var summary := _text(view.get("summary", ""))
    if not summary.is_empty():
        _line(entries, summary, 16, IronTheme.TEXT)
    var details := _section("Условия")
    _field(details, "Наниматель", view.get("client"))
    _field(details, "Цель", view.get("target"))
    _field(details, "Вознаграждение", view.get("payment"), true)
    _field(details, "Аванс", view.get("advance"), true)
    _field(details, "В кошеле", view.get("funds"), true)
    if details.get_child_count() == 1:
        details.hide()
    _values("Репутация", view.get("reputation"))
    _values("Отношения с фракциями", view.get("factions"))
    _evidence(view.get("evidence"))
    _list("Принятые решения", view.get("decisions"))
    var result := _text(view.get("outcome", ""))
    if not result.is_empty():
        _line(_section("Итог"), result, 16, IronTheme.TEXT)
    _list("Проявившиеся последствия", view.get("consequences"), true)

func _scroll_keys(event: InputEvent) -> void:
    if not event is InputEventKey or not event.pressed:
        return
    var step := 44
    match event.keycode:
        KEY_UP: scroller.scroll_vertical -= step
        KEY_DOWN: scroller.scroll_vertical += step
        KEY_PAGEUP: scroller.scroll_vertical -= maxi(step, int(scroller.size.y) - step)
        KEY_PAGEDOWN: scroller.scroll_vertical += maxi(step, int(scroller.size.y) - step)
        KEY_HOME: scroller.scroll_vertical = 0
        KEY_END: scroller.scroll_vertical = int(scroller.get_v_scroll_bar().max_value)
        _: return
    scroller.accept_event()

func _line(inset: VBoxContainer, value: String, font_size: int, color: Color, heading := false) -> Label:
    var label := IronTheme.label(font_size, color, heading)
    label.text = value
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    inset.add_child(label)
    return label

func _section(caption: String) -> VBoxContainer:
    var group := VBoxContainer.new()
    group.add_theme_constant_override("separation", 5)
    entries.add_child(group)
    var heading := VBoxContainer.new()
    heading.add_theme_constant_override("separation", 7)
    group.add_child(heading)
    heading.add_child(HSeparator.new())
    _line(heading, caption.to_upper(), 13, IronTheme.BRASS, true)
    return group

func _text(value: Variant) -> String:
    if value is String or value is StringName or value is int or value is float:
        return str(value).strip_edges()
    if value is Dictionary:
        return _text(value.get("label", value.get("text", value.get("title", value.get("name", "")))))
    return ""

func _field(group: VBoxContainer, caption: String, value: Variant, coins := false) -> void:
    var body := _text(value)
    if body.is_empty():
        return
    if coins and (value is int or value is float):
        body += " гр."
    _line(group, caption + ": " + body, 15, IronTheme.TEXT)

func _values(caption: String, values: Variant) -> void:
    if not values is Dictionary or values.is_empty():
        return
    var group := _section(caption)
    for name in values:
        _field(group, str(name), values[name])

func _list(caption: String, events: Variant, disclosure_guard := false) -> void:
    if not events is Array:
        return
    var displayed: Array[String] = []
    for item in events:
        # The API must only expose actual events. Refuse explicitly pending rows as well.
        if disclosure_guard and item is Dictionary and (item.get("triggered", true) == false or item.get("pending", false) == true):
            continue
        var line := _text(item)
        if not line.is_empty():
            displayed.append(line)
    if displayed.is_empty():
        return
    var group := _section(caption)
    for line in displayed:
        _line(group, "• " + line, 16, IronTheme.TEXT)

func _evidence(evidence: Variant) -> void:
    if not evidence is Array or evidence.is_empty():
        return
    var by_category := {}
    for item in evidence:
        if not item is Dictionary:
            continue
        var label := _text(item.get("title", item.get("label", item.get("name", ""))))
        if label.is_empty():
            continue
        var category := _text(item.get("category", ""))
        if category.is_empty():
            category = "Прочее"
        if not by_category.has(category):
            by_category[category] = []
        by_category[category].append(item)
    if by_category.is_empty():
        return
    var group := _section("Собранные улики")
    for category in by_category:
        _line(group, category, 15, IronTheme.BRASS, true)
        for item: Dictionary in by_category[category]:
            _line(group, "• " + _text(item.get("title", item.get("label", item.get("name", "")))), 16, IronTheme.TEXT)
            var source := _text(item.get("source", ""))
            var confidence := _text(item.get("confidence", ""))
            var annotation := PackedStringArray()
            if not source.is_empty():
                annotation.append("Источник: " + source)
            if not confidence.is_empty():
                annotation.append("Достоверность: " + confidence)
            if not annotation.is_empty():
                _line(group, " · ".join(annotation), 14, IronTheme.MUTED)
