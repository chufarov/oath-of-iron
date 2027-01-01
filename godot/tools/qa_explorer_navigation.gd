extends SceneTree
# Normal title -> new journey -> intro -> gameplay, real key/pad event paths.
# Run only with isolated XDG data/config. Story progression fixture is explicit.
var good := 0
var bad := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    print(("PASS " if ok else "FAIL ") + label)
    if ok: good += 1
    else: bad += 1

func frames(n: int = 4) -> void:
    for i in range(n): await process_frame

func key(k: Key) -> void:
    var e := InputEventKey.new()
    e.keycode = k
    e.physical_keycode = k
    e.pressed = true
    Input.parse_input_event(e)
    await frames()
    e = e.duplicate()
    e.pressed = false
    Input.parse_input_event(e)
    await frames()

func pad(k: JoyButton) -> void:
    var e := InputEventJoypadButton.new()
    e.button_index = k
    e.pressed = true
    Input.parse_input_event(e)
    await frames()
    e = e.duplicate()
    e.pressed = false
    Input.parse_input_event(e)
    await frames()

func capture(label: String) -> void:
    if "--capture" not in OS.get_cmdline_user_args() or DisplayServer.get_name()=="headless": return
    await frames(2)
    await RenderingServer.frame_post_draw
    var image := root.get_texture().get_image()
    var target := "user://"+label+".png"
    check(image.save_png(target)==OK,"actual screenshot "+label)
    print("CAPTURE ",ProjectSettings.globalize_path(target)," ",image.get_size())

func header_fits(p:Control)->bool:
    var rect:Rect2=p.get_global_rect()
    var controls:Array=[p.shell,p.body,p.tab_map,p.tab_journal,p.tab_contracts,close_button(p),p.title_label,p.chapter_label,p.footer_label]
    if is_instance_valid(p.map_canvas):controls.append(p.map_canvas)
    for control in controls:
        if not is_instance_valid(control):return false
        var bounds:Rect2=control.get_global_rect()
        if bounds.position.x<rect.position.x-1 or bounds.end.x>rect.end.x+1 or bounds.position.y<rect.position.y-1 or bounds.end.y>rect.end.y+1:
            print("OVERFLOW ",control.name," ",bounds," viewport ",rect)
            return false
    return true

func check_captions(p:Control,label:String) -> void:
    var canvas:Control=p.map_canvas
    var before:Array=canvas.pins.duplicate(true)
    var old_zoom:float=canvas.zoom
    var old_pan:Vector2=canvas.pan
    var old_id:String=canvas.active_pin
    var clean:=true
    var nonempty:=true
    var counts:Array[int]=[]
    for z in [0.82,1.0,1.9,3.8]:
        for pan in [Vector2.ZERO,Vector2(35,-25),Vector2(-35,25)]:
            canvas.zoom=z
            canvas.pan=pan
            var captions:Array=canvas.layout_captions()
            counts.append(captions.size())
            nonempty=nonempty and captions.size()>0
            clean=clean and captions==canvas.layout_captions()
            for i in range(captions.size()):
                var a:Rect2=captions[i].rect
                for j in range(i):
                    clean=clean and not a.intersects(captions[j].rect)
    canvas.zoom=1.9
    canvas.pan=Vector2.ZERO
    var site:Dictionary={}
    for pin in canvas.pins:
        if pin.id=="warehouse":site=pin;break
    if not site.is_empty():
        canvas.select_at(canvas.world_to_canvas(site.point))
    check(clean and nonempty,"nonoverlapping deterministic captions "+label+" counts="+str(counts))
    check(canvas.pins==before and not site.is_empty() and canvas.active_pin=="warehouse","all markers and click selection retained "+label)
    canvas.zoom=old_zoom
    canvas.pan=old_pan
    canvas.active_pin=old_id
    canvas.queue_redraw()

func close_button(panel: Control) -> Button:
    for b in panel.find_children("*", "Button", true, false):
        if b.text.ends_with("Закрыть"): return b
    return null

func run() -> void:
    change_scene_to_file("res://boot.tscn")
    await frames(6)
    var boot: Node = current_scene
    check(root.gui_get_focus_owner() == boot.start_button, "normal title")
    await key(KEY_ENTER)
    var deadline := Time.get_ticks_msec() + 60000
    while (current_scene == boot or not is_instance_valid(current_scene) or current_scene.get("loading") != false) and Time.get_ticks_msec() < deadline:
        await process_frame
    var game: Node = current_scene
    if not is_instance_valid(game) or game == boot or game.get("loading") != false:
        check(false, "load completed")
        quit(2)
        return
    await frames(15)
    check(game.opened, "authored intro")
    await key(KEY_ENTER)
    check(not game.opened and is_instance_valid(game.hero_controller), "normal gameplay")
    if "--capture-only" in OS.get_cmdline_user_args():
        # Short software-renderer run through the same actual game entry.
        # Full functional and layout assertions run separately headless.
        game.controls.set_key("map",KEY_G)
        game.controls.set_key("journal",KEY_T)
        await key(KEY_G)
        await capture("stage56_map")
        await pad(JOY_BUTTON_RIGHT_SHOULDER)
        await capture("stage56_journal")
        await pad(JOY_BUTTON_RIGHT_SHOULDER)
        await capture("stage56_contracts")
        await key(KEY_ESCAPE)
        game.controls.set_key("map",KEY_PAGEDOWN)
        game.controls.set_key("journal",KEY_PAGEUP)
        game.controls.set_key("pause",KEY_BACKSPACE)
        game.prefs.scale=1.25
        game.apply_ui_prefs()
        await key(KEY_PAGEDOWN)
        check(header_fits(game.explorer_panel),"actual map layout at 125%")
        await capture("stage56_map_125")
        await key(KEY_PAGEUP)
        check(header_fits(game.explorer_panel),"actual journal layout at 125%")
        await capture("stage56_journal_125")
        print("EXPLORER_VISUAL ",good,"/",good+bad)
        await game.prepare_audio_shutdown(true)
        quit(0 if bad==0 else 1)
        return
    await key(KEY_M)
    var p: Control = game.explorer_panel
    check(is_instance_valid(p) and p.is_open() and p.active_mode == "map", "M opens map")
    check(root.gui_get_focus_owner() == p.map_canvas, "map focus")
    check_captions(p,"100%")
    var map_instance: int = p.map_canvas.get_instance_id()
    await key(KEY_EQUAL)
    var zoom: float = p.map_canvas.zoom
    check(zoom > 1.0, "real keyboard zoom")
    await key(KEY_M)
    check(p.map_canvas.get_instance_id() == map_instance, "same map shortcut preserves canvas")
    check(is_equal_approx(p.map_canvas.zoom, zoom), "map zoom preserved")
    await pad(JOY_BUTTON_RIGHT_SHOULDER)
    check(p.active_mode == "journal", "RB map to journal")
    if p.active_mode != "journal": await key(KEY_J)
    check(p.is_open() and root.gui_get_focus_owner() != null, "journal receives focus")
    await pad(JOY_BUTTON_RIGHT_SHOULDER)
    check(p.active_mode == "contracts", "RB journal to contracts")
    if p.active_mode != "contracts": p.open_contracts() # isolate next transition baseline
    check(root.gui_get_focus_owner() != null and game.opened, "contracts focus and modal state")
    await pad(JOY_BUTTON_RIGHT_SHOULDER)
    check(p.active_mode == "map", "RB wraps contracts to map")
    if p.active_mode != "map": await key(KEY_M)
    check(is_equal_approx(p.map_canvas.zoom, zoom), "zoom survives switching tabs")
    await pad(JOY_BUTTON_LEFT_SHOULDER)
    check(p.active_mode == "contracts", "LB wraps map to contracts")
    if p.active_mode != "contracts": p.open_contracts()
    await pad(JOY_BUTTON_LEFT_SHOULDER)
    check(p.active_mode == "journal", "LB contracts to journal")
    if p.active_mode != "journal": await key(KEY_J)
    await pad(JOY_BUTTON_LEFT_SHOULDER)
    check(p.active_mode == "map", "LB journal to map")
    await pad(JOY_BUTTON_B)
    check(not p.is_open() and not game.opened, "B closes and resumes")
    await pad(JOY_BUTTON_DPAD_RIGHT)
    check(p.is_open() and p.active_mode == "journal", "gamepad existing journal shortcut")
    await pad(JOY_BUTTON_START)
    check(not p.is_open() and not game.opened, "Start closes")
    check(game.controls.set_key("map", KEY_G) and game.controls.set_key("journal", KEY_T) and game.controls.set_key("pause", KEY_U), "custom keyboard bindings")
    await key(KEY_G)
    check(p.is_open() and p.active_mode == "map", "remapped map opens")
    check(p.tab_map.text.begins_with("G") and p.tab_journal.text.begins_with("T"), "live remapped map/journal captions")
    await capture("stage56_map")
    var cb := close_button(p)
    check(is_instance_valid(cb) and cb.text.contains("U") and cb.text.contains("Esc"), "remapped close and fallback captions")
    await key(KEY_T)
    check(p.active_mode == "journal", "remapped journal switches")
    await capture("stage56_journal")
    await key(KEY_U)
    check(not p.is_open() and not game.opened, "remapped pause closes")
    await key(KEY_G)
    await key(KEY_ESCAPE)
    check(not p.is_open() and not game.opened, "Escape fallback still closes")
    # Seed a legitimate completed first chapter through existing story methods,
    # then use actual journal focus and key events to select a previous record.
    game.accept("proof")
    game.tale.take_ledger()
    game.finish("proof")
    game.resume()
    await key(KEY_T)
    check(p.records.size() == 2 and p.selected_record == "ink", "current task selected on entering from world")
    if p.records.size() == 2:
        var old: Button = p.journal_buttons.get_child(0)
        old.grab_focus()
        await key(KEY_ENTER)
        check(p.selected_record == "debt", "read completed task via real Enter")
        await key(KEY_G)
        await key(KEY_T)
        check(p.selected_record == "debt", "journal selection survives tab switch")
        var journal_instance: int = p.journal_buttons.get_instance_id()
        await key(KEY_T)
        check(p.journal_buttons.get_instance_id() == journal_instance and p.selected_record == "debt", "same journal shortcut preserves selection")
        await key(KEY_ESCAPE)
        await key(KEY_T)
        check(p.selected_record == "ink", "new opening prioritizes active task")
    await key(KEY_ESCAPE)
    check(game.controls.set_key("map", KEY_M) and game.controls.set_key("journal", KEY_J) and game.controls.set_key("pause", KEY_ESCAPE), "restore controls")
    check(not p.is_open() and not game.opened, "no modal left on final return")
    # Exercise long legal key names at the supported maximum UI scale.
    check(game.controls.set_key("map", KEY_PAGEDOWN) and game.controls.set_key("journal", KEY_PAGEUP) and game.controls.set_key("pause", KEY_BACKSPACE), "long shortcut names")
    game.prefs.scale=1.25
    game.apply_ui_prefs()
    for resolution in [Vector2i(1280,720),Vector2i(1366,768),Vector2i(1920,1080),Vector2i(2560,1440)]:
        if "--capture" in OS.get_cmdline_user_args() and resolution != Vector2i(1280,720): continue
        root.size=resolution
        await frames(4)
        await key(KEY_PAGEDOWN)
        check(header_fits(p),"map header fits "+str(resolution)+" at 125%")
        check_captions(p,str(resolution)+" 125%")
        if resolution==Vector2i(1280,720):await capture("stage56_map_125")
        await key(KEY_PAGEUP)
        check(header_fits(p),"journal header fits "+str(resolution)+" at 125%")
        await key(KEY_ESCAPE)
    game.prefs.scale=1.0
    game.apply_ui_prefs()
    check(game.controls.set_key("map",KEY_M) and game.controls.set_key("journal",KEY_J) and game.controls.set_key("pause",KEY_ESCAPE),"restore before shutdown")
    print("EXPLORER_NAV ", good, "/", good+bad)
    await game.prepare_audio_shutdown(true)
    quit(0 if bad == 0 else 1)
