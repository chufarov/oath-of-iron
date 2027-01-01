extends Control
## Карта и летопись читают существующие world.gd/story.gd.
## Не создают квестов, денег, маркеров противников или путей вне пролога.
signal closed

const IronTheme := preload("res://ui/core/iron_theme.gd")
const ContractPanel := preload("res://ui/journal/contract_panel.gd")
const MAP_TITLE := "Карта земель"
const JOURNAL_TITLE := "Дневник поручений"
const INK := Color("#403126")
const PAPER := Color("#d5bc8a")
const PAPER_EDGE := Color("#a88b5d")
const MAP_GOLD := Color("#93622a")

class AtlasCanvas extends Control:
    signal pin_selected(data: Dictionary)
    signal personal_changed(active: bool, point: Vector2)

    const LIMIT := Rect2(-21.0,-24.60,42.0,42.15)
    const MAP_SERIF := preload("res://ui/fonts/NotoSerif-Regular.ttf")
    const MAP_CENTER := Vector2(0,-3.525)
    const INK_DARK := Color("#403126")
    const INK_LIGHT := Color(0.25,0.17,0.10,0.47)
    const PAPER_BASE := Color("#d5bc8a")
    const PAPER_LIGHT := Color("#e5cfa5")
    const PAPER_DARK := Color("#ba9d6f")
    const ROOF_COLOR := Color(0.31,0.20,0.11,0.13)
    const WALL_COLOR := Color(0.25,0.16,0.09,0.21)
    const MARK_COLOR := Color("#7d402a")
    const GOAL_COLOR := Color("#86591b")
    const PLAYER_COLOR := Color("#244e4b")
    var zoom := 1.0
    var pan := Vector2.ZERO
    var dragging := false
    var press_at := Vector2.ZERO
    var pan_at_press := Vector2.ZERO
    var moved := false
    var pins: Array[Dictionary] = []
    var player_position := Vector2.ZERO
    var player_yaw := 0.0
    var active_pin := ""
    var personal_set := false
    var personal_position := Vector2.ZERO
    var cursor_map := Vector2.ZERO
    var parchment_dots := PackedVector2Array()
    var parchment_alpha := PackedFloat32Array()

    func _init() -> void:
        focus_mode=Control.FOCUS_ALL
        clip_contents=true
        mouse_default_cursor_shape=Control.CURSOR_DRAG
        custom_minimum_size=Vector2(350,220)
        var rng:=RandomNumberGenerator.new()
        rng.seed=146317
        for i in range(940):
            parchment_dots.append(Vector2(rng.randf(),rng.randf()))
            parchment_alpha.append(rng.randf_range(.016,.052))

    func _ready() -> void:
        resized.connect(queue_redraw)

    func scale_factor() -> float:
        var usable:=size-Vector2(96,66)
        return maxf(2.0,minf(usable.x/LIMIT.size.x,usable.y/LIMIT.size.y))*zoom

    func world_to_canvas(point: Vector2) -> Vector2:
        return size*.5+pan+(point-MAP_CENTER)*scale_factor()

    func canvas_to_world(point: Vector2) -> Vector2:
        return MAP_CENTER+(point-size*.5-pan)/scale_factor()

    func clamp_pan() -> void:
        # Keep a generous margin for labels without ever losing the district.
        var span:=LIMIT.size*scale_factor()*.5
        var allowed:=Vector2(maxf(size.x*.35,span.x+size.x*.16),maxf(size.y*.35,span.y+size.y*.16))
        pan.x=clampf(pan.x,-allowed.x,allowed.x)
        pan.y=clampf(pan.y,-allowed.y,allowed.y)

    func reset_view() -> void:
        zoom=1.0
        pan=Vector2.ZERO
        queue_redraw()

    func center_on_player() -> void:
        pan=-(player_position-MAP_CENTER)*scale_factor()
        clamp_pan()
        queue_redraw()

    func change_zoom(multiplier: float, anchor: Vector2) -> void:
        var keep:=canvas_to_world(anchor)
        zoom=clampf(zoom*multiplier,.82,3.8)
        pan=anchor-size*.5-(keep-MAP_CENTER)*scale_factor()
        clamp_pan()
        queue_redraw()

    func set_data(new_pins: Array[Dictionary], at: Vector2, heading: float) -> void:
        pins=new_pins
        player_position=at
        player_yaw=heading
        queue_redraw()

    func set_personal(point: Vector2) -> void:
        personal_position=Vector2(clampf(point.x,LIMIT.position.x,LIMIT.end.x),clampf(point.y,LIMIT.position.y,LIMIT.end.y))
        personal_set=true
        active_pin="personal"
        personal_changed.emit(true,personal_position)
        pin_selected.emit({"id":"personal","name":"Моя отметка","detail":"Личная отметка на плане квартала. Не является поручением и не меняет сюжет.","point":personal_position,"kind":"personal"})
        queue_redraw()

    func clear_personal() -> void:
        if not personal_set:return
        personal_set=false
        if active_pin=="personal":
            active_pin=""
            pin_selected.emit({})
        personal_changed.emit(false,personal_position)
        queue_redraw()

    func select_at(canvas_point:Vector2) -> void:
        var best:Dictionary={}
        var best_distance:=19.0
        # The current objective is checked first and retains precedence on ties.
        for pin in pins:
            var at:Vector2=pin.get("point",Vector2.ZERO)
            var distance:=world_to_canvas(at).distance_to(canvas_point)
            if distance<best_distance:
                best_distance=distance
                best=pin
        if personal_set:
            var distance:=world_to_canvas(personal_position).distance_to(canvas_point)
            if distance<best_distance:
                best={"id":"personal","name":"Моя отметка","detail":"Личная отметка на плане квартала. Не является поручением и не меняет сюжет.","point":personal_position,"kind":"personal"}
        if best.is_empty():
            active_pin=""
            pin_selected.emit({})
        else:
            active_pin=str(best.get("id",""))
            pin_selected.emit(best)
        queue_redraw()

    func _gui_input(event:InputEvent) -> void:
        if event is InputEventMouseButton:
            var b:=event as InputEventMouseButton
            match b.button_index:
                MOUSE_BUTTON_WHEEL_UP:
                    if b.pressed:change_zoom(1.16,b.position)
                    accept_event()
                MOUSE_BUTTON_WHEEL_DOWN:
                    if b.pressed:change_zoom(1.0/1.16,b.position)
                    accept_event()
                MOUSE_BUTTON_RIGHT:
                    if b.pressed:
                        grab_focus()
                        var point:=canvas_to_world(b.position)
                        if LIMIT.has_point(point):set_personal(point)
                    accept_event()
                MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
                    if b.pressed:
                        grab_focus()
                        dragging=true
                        press_at=b.position
                        pan_at_press=pan
                        moved=false
                    else:
                        if dragging and not moved and b.button_index==MOUSE_BUTTON_LEFT:select_at(b.position)
                        dragging=false
                    accept_event()
        elif event is InputEventMouseMotion:
            var m:=event as InputEventMouseMotion
            cursor_map=canvas_to_world(m.position)
            if dragging:
                moved=moved or m.position.distance_to(press_at)>3.0
                pan=pan_at_press+m.position-press_at
                clamp_pan()
                queue_redraw()
                accept_event()
        elif event is InputEventKey and event.pressed:
            var key:=event as InputEventKey
            match key.physical_keycode:
                KEY_LEFT:pan.x+=42
                KEY_RIGHT:pan.x-=42
                KEY_UP:pan.y+=42
                KEY_DOWN:pan.y-=42
                KEY_EQUAL,KEY_KP_ADD:change_zoom(1.16,size*.5)
                KEY_MINUS,KEY_KP_SUBTRACT:change_zoom(1.0/1.16,size*.5)
                KEY_HOME:reset_view()
                KEY_END:center_on_player()
                KEY_DELETE:clear_personal()
                _:return
            clamp_pan()
            queue_redraw()
            accept_event()

    func paper_line(a:Vector2,b:Vector2,col:Color,width:=1.0) -> void:
        draw_line(world_to_canvas(a),world_to_canvas(b),col,width,true)

    func map_rect(r:Rect2) -> Rect2:
        return Rect2(world_to_canvas(r.position),r.size*scale_factor())

    func outline_polygon(points:PackedVector2Array,col:Color,width:=1.0) -> void:
        var ends:=points.duplicate()
        ends.append(points[0])
        draw_polyline(ends,col,width,true)

    func roof(cx:float,cz:float,w:float,d:float,featured:bool=false) -> void:
        var r:=map_rect(Rect2(cx-w*.5,cz-d*.5,w,d))
        var s:=scale_factor()
        var line_width:=clampf(s*.075,1.0,2.1)
        draw_rect(Rect2(r.position+Vector2(2,2),r.size),Color(0.20,0.14,0.08,.12),true)
        draw_rect(r,ROOF_COLOR if not featured else Color(0.45,0.29,0.13,.22),true)
        draw_rect(r,INK_DARK,false,line_width)
        var ridge:=r.position+Vector2(r.size.x*.47,0)
        draw_line(ridge+Vector2(0,2),ridge+Vector2(0,r.size.y-2),INK_LIGHT,line_width,true)
        var step:=maxf(3.0,s*.40)
        var y:=r.position.y+2.0
        while y<r.end.y-2.0:
            var a:=Vector2(r.position.x+2,y)
            var tip:=Vector2(ridge.x,minf(y+step*.60,r.end.y-2))
            draw_line(a,tip,Color(0.31,.20,.11,.21),.8,true)
            draw_line(tip,Vector2(r.end.x-2,y),Color(0.31,.20,.11,.21),.8,true)
            y+=step
        if featured:
            draw_rect(r.grow(-2.0),Color(0.52,.32,.11,.47),false,1.0)

    func wall(z:float) -> void:
        var r:=map_rect(Rect2(-12.0,z-.625,24.0,1.25))
        draw_rect(r,WALL_COLOR,true)
        draw_rect(r,INK_DARK,false,1.8)
        for i in range(13):
            var x:float=-11.45+i*1.9
            var cap:=map_rect(Rect2(x-.44,z-.745,.88,1.49))
            draw_rect(cap,Color(.31,.22,.11,.20),true)
            draw_rect(cap,INK_LIGHT,false,.8)
        for x in [-9.9,9.9]:
            var t:=map_rect(Rect2(float(x)-1.56,z-1.45,3.12,2.90))
            draw_rect(t,PAPER_DARK,true)
            draw_rect(t,INK_DARK,false,1.5)
            draw_line(t.position+Vector2(2,2),t.end-Vector2(2,2),INK_LIGHT,1.,true)
            draw_line(Vector2(t.end.x-2,t.position.y+2),Vector2(t.position.x+2,t.end.y-2),INK_LIGHT,1.,true)

    func pin_shape(at:Vector2,kind:String,selected:bool) -> void:
        match kind:
            "objective":
                var rad:=10.0 if selected else 8.5
                var diamond:=PackedVector2Array([at+Vector2(0,-rad),at+Vector2(rad,0),at+Vector2(0,rad),at+Vector2(-rad,0)])
                draw_colored_polygon(diamond,Color("#d8b260"))
                outline_polygon(diamond,GOAL_COLOR,2.1)
                draw_circle(at,2.3,GOAL_COLOR)
            "personal":
                draw_circle(at,7.2,Color("#cba471"))
                draw_arc(at,7.2,0.0,TAU,24,MARK_COLOR,1.7,true)
                draw_line(at+Vector2(-4,0),at+Vector2(4,0),MARK_COLOR,1.5,true)
                draw_line(at+Vector2(0,-4),at+Vector2(0,4),MARK_COLOR,1.5,true)
            "well":
                draw_circle(at,6.6,PAPER_LIGHT)
                draw_arc(at,6.2,0.0,TAU,24,INK_DARK,1.6,true)
                draw_arc(at,3.5,0.0,TAU,18,INK_DARK,1.0,true)
            "market":
                var r:=Rect2(at-Vector2(7,5),Vector2(14,10))
                draw_rect(r,PAPER_LIGHT,true)
                draw_rect(r,INK_DARK,false,1.4)
                draw_line(r.position+Vector2(5,0),r.position+Vector2(5,10),INK_DARK,1.,true)
                draw_line(r.position+Vector2(9,0),r.position+Vector2(9,10),INK_DARK,1.,true)
            _:
                var pts:=PackedVector2Array([at+Vector2(-6,4),at+Vector2(-6,-3),at+Vector2(0,-8),at+Vector2(6,-3),at+Vector2(6,4)])
                draw_colored_polygon(pts,PAPER_LIGHT)
                outline_polygon(pts,INK_DARK,1.4)
                draw_line(at+Vector2(0,4),at+Vector2(0,0),INK_DARK,1.4,true)
        if selected:
            draw_arc(at,12.5,0.0,TAU,28,GOAL_COLOR,1.5,true)

    func ink_text(at:Vector2,value:String,font_size:int=13,align_center:=false) -> void:
        var f:=get_theme_default_font()
        var w:=f.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x if align_center else 0.0
        # Each cartographic caption has a narrow paper halo for roof legibility.
        var p:=at-Vector2(w*.5,0)
        draw_string_outline(f,p,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,4,Color(.84,.72,.52,.93))
        draw_string(f,p,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,INK_DARK)

    # Small, deterministic screen-space layout for the schematic map.
    # Pins and hit testing are independent; only text may be omitted when
    # zoom/accessible UI scale leave no clear space. Selected pin goes first.
    func caption_rect(at:Vector2,value:String,font_size:int) -> Rect2:
        var f:=get_theme_default_font()
        var width:=f.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
        var ascent:=f.get_ascent(font_size)
        return Rect2(at-Vector2(width*.5,ascent),Vector2(width,ascent+f.get_descent(font_size))).grow(3.0)

    func _place_caption(out:Array[Dictionary],occupied:Array[Rect2],value:String,font_size:int,points:Array[Vector2]) -> void:
        var frame:=Rect2(Vector2(20,20),size-Vector2(40,40))
        for at in points:
            var bounds:=caption_rect(at,value,font_size)
            if not frame.encloses(bounds):continue
            if occupied.any(func(r:Rect2)->bool:return r.intersects(bounds)):continue
            occupied.append(bounds)
            out.append({"text":value,"font_size":font_size,"at":at,"rect":bounds})
            return

    func _place_pin_caption(out:Array[Dictionary],occupied:Array[Rect2],pin:Dictionary) -> void:
        var value:=str(pin.get("short",""))
        if value.is_empty() or str(pin.get("kind",""))=="objective":return
        var at:=world_to_canvas(pin.get("point",Vector2.ZERO))
        var offset:Vector2=pin.get("caption_offset",Vector2(0,-13))
        var half_width:=get_theme_default_font().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x*.5
        var points:Array[Vector2]=[at+offset,at+Vector2(0,-16),at+Vector2(0,26),at+Vector2(half_width+15,4),at+Vector2(-half_width-15,4)]
        _place_caption(out,occupied,value,13,points)

    func layout_captions() -> Array[Dictionary]:
        var out:Array[Dictionary]=[]
        var occupied:Array[Rect2]=[]
        # Reserve real symbols, compass and scale annotations.
        for pin in pins:
            var at:=world_to_canvas(pin.get("point",Vector2.ZERO))
            var radius:=14.0 if str(pin.get("id",""))==active_pin else 10.0
            occupied.append(Rect2(at-Vector2.ONE*radius,Vector2.ONE*radius*2.0))
        var hero_at:=world_to_canvas(player_position)
        occupied.append(Rect2(hero_at-Vector2.ONE*13.0,Vector2.ONE*26.0))
        if personal_set:
            var pp:=world_to_canvas(personal_position)
            occupied.append(Rect2(pp-Vector2.ONE*10.0,Vector2.ONE*20.0))
        occupied.append(Rect2(Vector2(size.x-86,16),Vector2(60,79)))
        occupied.append(Rect2(Vector2(24,size.y-60),Vector2(5.0*scale_factor()+16,40)))
        occupied.append(Rect2(Vector2(size.x-103,size.y-47),Vector2(85,30)))
        if zoom<1.20 and pan.length()<30.0 and world_to_canvas(Vector2(LIMIT.position.x,0)).x>195.0:
            occupied.append(Rect2(Vector2(31,28),Vector2(153,54)))
        for pin in pins:
            if str(pin.get("id",""))==active_pin:_place_pin_caption(out,occupied,pin)
        if personal_set and (zoom>1.3 or active_pin=="personal"):
            var at:=world_to_canvas(personal_position)
            _place_caption(out,occupied,"Моя метка",12,[at+Vector2(0,-16),at+Vector2(0,25)])
        for pin in pins:
            if str(pin.get("id",""))!=active_pin:_place_pin_caption(out,occupied,pin)
        if zoom>=.98:
            _place_caption(out,occupied,"Северная стена",12,[world_to_canvas(Vector2(0,-22.45))])
            _place_caption(out,occupied,"Южная стена",12,[world_to_canvas(Vector2(0,15.10))])
            _place_caption(out,occupied,"РЫНОЧНЫЙ РЯД",12,[world_to_canvas(Vector2(0,-8.7))])
        return out

    func _draw() -> void:
        draw_rect(Rect2(Vector2.ZERO,size),PAPER_BASE,true)
        for i in range(14):
            var t:=float(i)/13.
            var a:=.022*(1.0-t)
            draw_rect(Rect2(Vector2(i,i),size-Vector2(i*2,i*2)),Color(.26,.17,.07,a),false,2.0)
        for i in range(parchment_dots.size()):
            var p:=parchment_dots[i]*size
            draw_circle(p,0.48+(i%3)*.18,Color(.23,.15,.07,parchment_alpha[i]))
        draw_rect(Rect2(Vector2(15,15),size-Vector2(30,30)),Color(.31,.20,.10,.55),false,1.2)
        draw_rect(Rect2(Vector2(20,20),size-Vector2(40,40)),Color(.31,.20,.10,.27),false,1.0)
        # Mark the actual paved street envelope from the old paving bounds.
        # Edges are diagrammatic rather than fake navigable paths or contour data.
        var street:=map_rect(Rect2(-5.65,-13.12,11.38,15.95))
        draw_rect(street,Color(.26,.20,.12,.08),true)
        draw_rect(street,Color(.26,.20,.12,.29),false,1.1)
        var row_step:=maxf(4.0,scale_factor()*.57)
        var row:=0
        var yy:=street.position.y+row_step
        while yy<street.end.y:
            draw_line(Vector2(street.position.x+1,yy),Vector2(street.end.x-1,yy),Color(.31,.25,.13,.105),.7,true)
            var xx:=street.position.x+row_step*(1.0 if row%2==0 else .5)
            while xx<street.end.x:
                draw_line(Vector2(xx,yy),Vector2(xx,minf(yy+row_step,street.end.y)),Color(.31,.25,.13,.085),.65,true)
                xx+=row_step*1.5
            yy+=row_step
            row+=1
        # Six residences, actual positions and footprints specified by world.gd.
        roof(-8.5,.3,4.8,4.9,true)
        roof(8.3,.7,5.2,4.9)
        roof(-8.3,-5.7,5.0,5.4)
        roof(8.5,-5.9,4.6,5.4,true)
        roof(-8.7,-12.1,4.8,5.2)
        roof(8.6,-12.0,4.8,4.9)
        roof(0,7.20,9.30,9.30,true)
        roof(0,-16.65,7.0,6.70,true)
        roof(-16.0,-5.7,8.5,7.0,true)
        roof(16.0,-7.2,7.0,6.5,true)
        roof(-15.8,7.8,6.5,7.0,true)
        roof(15.7,6.0,5.5,6.0,true)
        wall(-23.8)
        wall(16.3)
        # Real market stalls and well. Stall glyphs represent actual footprints.
        for booth in [Vector2(-4.50,-5.0),Vector2(4.35,-2.0)]:
            var r:=map_rect(Rect2(booth-Vector2(.99,.78),Vector2(1.98,1.56)))
            draw_rect(r,Color(.53,.33,.15,.15),true)
            draw_rect(r,INK_LIGHT,false,1.0)
            for i in range(1,6,2):
                draw_rect(Rect2(r.position+Vector2(r.size.x*i/7.,0),Vector2(r.size.x/7.,r.size.y)),Color(.35,.20,.11,.24))
        # All existing map symbols remain visible and interactive.
        for pin in pins:
            var p:Vector2=pin.get("point",Vector2.ZERO)
            var selected:=active_pin==str(pin.get("id",""))
            var kind:=str(pin.get("kind","site"))
            var at:=world_to_canvas(p)
            pin_shape(at,kind,selected)
        if personal_set:
            var pp:=world_to_canvas(personal_position)
            pin_shape(pp,"personal",active_pin=="personal")
        # Player is authoritative CharacterBody3D position, projected x/z.
        var hero_at:=world_to_canvas(player_position)
        var heading:=Vector2(-sin(player_yaw),-cos(player_yaw))
        var side:=Vector2(-heading.y,heading.x)
        var arrow:=PackedVector2Array([hero_at+heading*10.,hero_at-heading*5.+side*5.,hero_at-heading*2.,hero_at-heading*5.-side*5.])
        draw_circle(hero_at,11.0,Color(.83,.79,.60,.83))
        draw_arc(hero_at,10.8,0.,TAU,28,PLAYER_COLOR,1.5,true)
        draw_colored_polygon(arrow,PLAYER_COLOR)
        outline_polygon(arrow,Color("#213b37"),1.1)
        for label in layout_captions():
            ink_text(label.at,label.text,label.font_size,true)
        # North rose is a fixed annotation over the paper, not fake terrain.
        if zoom<1.20 and pan.length()<30.0 and world_to_canvas(Vector2(LIMIT.position.x,0)).x>195.0:
            draw_string(MAP_SERIF,Vector2(35,51),"Вальденбург",HORIZONTAL_ALIGNMENT_LEFT,-1,20,INK_DARK)
            draw_string(MAP_SERIF,Vector2(38,70),"План торгового ряда",HORIZONTAL_ALIGNMENT_LEFT,-1,11,INK_DARK)
            draw_line(Vector2(36,80),Vector2(178,80),INK_LIGHT,.8,true)
        var compass:=Vector2(size.x-56,63)
        draw_circle(compass,28,Color(.84,.74,.54,.88))
        draw_arc(compass,24,0.,TAU,40,INK_LIGHT,1.1,true)
        draw_line(compass-Vector2(21,0),compass+Vector2(21,0),INK_LIGHT,1.0,true)
        var n_arrow:=PackedVector2Array([compass+Vector2(0,-20),compass+Vector2(5,5),compass+Vector2(0,2),compass+Vector2(-5,5)])
        draw_colored_polygon(n_arrow,INK_DARK)
        draw_line(compass+Vector2(0,5),compass+Vector2(0,20),INK_LIGHT,1.2,true)
        ink_text(compass+Vector2(0,-30),"С",15,true)
        # Ground scale is measured in world units. Not a real-world distance.
        var bar:=5.0*scale_factor()
        var base:=Vector2(32,size.y-32)
        draw_rect(Rect2(base-Vector2(8,28),Vector2(bar+16,40)),Color(.84,.74,.54,.88),true)
        draw_line(base,base+Vector2(bar,0),INK_DARK,2.0,true)
        for k in [0.,.5,1.]:
            draw_line(base+Vector2(bar*k,-4),base+Vector2(bar*k,4),INK_DARK,1.3,true)
        ink_text(base+Vector2(bar*.5,-9),"5 м",12,true)
        ink_text(Vector2(size.x-100,size.y-28),"%d%%"%roundi(zoom*100.),12,true)

var game: Node
var map_canvas: AtlasCanvas
var shell: PanelContainer
var title_label: Label
var chapter_label: Label
var mode_label: Label
var tab_map: Button
var tab_journal: Button
var tab_contracts: Button
var exit_btn: Button
var body: HBoxContainer
var footer_label: Label
var map_side: VBoxContainer
var pin_name: Label
var pin_description: Label
var map_goal: Label
var mark_button: Button
var journal_buttons: VBoxContainer
var journal_details: VBoxContainer
var journal_scroll: ScrollContainer
var active_mode := "map"
var selected_record := "debt"
var records: Array[Dictionary]=[]
var built := false
var journal_seen := false
var personal_has := false
var personal_point := Vector2.ZERO
var map_pan_saved := Vector2.ZERO
var map_zoom_saved := 1.0

func setup(owner_game:Node) -> void:
    game=owner_game
    if built:return
    built=true
    theme=IronTheme.build()
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter=Control.MOUSE_FILTER_STOP
    var blackout:=ColorRect.new()
    blackout.color=Color(.055,.042,.034,.93)
    blackout.mouse_filter=Control.MOUSE_FILTER_STOP
    add_child(blackout)
    blackout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shell=PanelContainer.new()
    shell.mouse_filter=Control.MOUSE_FILTER_STOP
    add_child(shell)
    shell.anchor_left=.045
    shell.anchor_right=.955
    shell.anchor_top=.048
    shell.anchor_bottom=.952
    shell.offset_left=0
    shell.offset_right=0
    shell.offset_top=0
    shell.offset_bottom=0
    var margin:=MarginContainer.new()
    for side in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+side,17)
    shell.add_child(margin)
    var layout:=VBoxContainer.new()
    layout.add_theme_constant_override("separation",10)
    margin.add_child(layout)
    var heading:=HBoxContainer.new()
    heading.add_theme_constant_override("separation",14)
    layout.add_child(heading)
    var text_col:=VBoxContainer.new()
    text_col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    text_col.add_theme_constant_override("separation",1)
    heading.add_child(text_col)
    chapter_label=IronTheme.label(13,IronTheme.BRASS,true)
    chapter_label.text="ВАЛЬДЕНБУРГ  /  ПРОЛОГ"
    text_col.add_child(chapter_label)
    title_label=IronTheme.label(28,IronTheme.TEXT,true)
    title_label.text=MAP_TITLE
    text_col.add_child(title_label)
    # Keep one row when it fits; long remapped key names at 125% may
    # require a second row. Never let the close button escape the viewport.
    var tabs := HFlowContainer.new()
    tabs.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    tabs.size_flags_stretch_ratio=4.0
    tabs.alignment=FlowContainer.ALIGNMENT_END
    tabs.add_theme_constant_override("h_separation",8)
    tabs.add_theme_constant_override("v_separation",6)
    heading.add_child(tabs)
    tab_map=button("M  ·  Карта",func():open_map())
    tabs.add_child(tab_map)
    tab_journal=button("J  ·  Дневник",func():open_journal())
    tabs.add_child(tab_journal)
    tab_contracts=button("Контракты",open_contracts)
    tabs.add_child(tab_contracts)
    exit_btn=button("Esc  ·  Закрыть",close)
    tabs.add_child(exit_btn)
    for tab in [tab_map,tab_journal,tab_contracts,exit_btn]:
        tab.add_theme_font_size_override("font_size",16)
        tab.custom_minimum_size=Vector2(100,38)
    layout.add_child(HSeparator.new())
    body=HBoxContainer.new()
    body.size_flags_vertical=Control.SIZE_EXPAND_FILL
    body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    body.add_theme_constant_override("separation",15)
    layout.add_child(body)
    layout.add_child(HSeparator.new())
    footer_label=IronTheme.label(13,IronTheme.MUTED,false)
    footer_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    layout.add_child(footer_label)
    hide()

func button(caption:String,callback:Callable) -> Button:
    var b:=Button.new()
    b.text=caption
    b.custom_minimum_size=Vector2(112,38)
    b.pressed.connect(callback)
    return b

func toolbar_button(caption:String,callback:Callable) -> Button:
    var b:=button(caption,callback)
    b.add_theme_font_size_override("font_size",16)
    b.custom_minimum_size=Vector2(44,38)
    return b

func text_label(value:String,size_:int,col:Color,heading:=false) -> Label:
    var l:=IronTheme.label(size_,col,heading)
    l.text=value
    l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    return l

func wipe_body() -> void:
    if is_instance_valid(map_canvas):
        personal_has=map_canvas.personal_set
        personal_point=map_canvas.personal_position
        map_pan_saved=map_canvas.pan
        map_zoom_saved=map_canvas.zoom
        map_canvas=null
    for node in body.get_children():
        body.remove_child(node)
        node.queue_free()

func open_map() -> void:
    if not built or (visible and active_mode=="map"):
        return
    active_mode="map"
    refresh_heading(MAP_TITLE)
    wipe_body()
    create_map_body()
    footer_label.text="Колесо мыши / + − · масштаб     Перетащить / стрелки · перемещение     ПКМ · личная метка     Home · весь квартал"
    footer_label.text+="    LB / RB · разделы    B · закрыть"
    show()
    map_canvas.grab_focus()

func open_journal() -> void:
    if not built or (visible and active_mode=="journal"):
        return
    active_mode="journal"
    refresh_heading(JOURNAL_TITLE)
    wipe_body()
    records=get_journal_records()
    if not records.any(func(r:Dictionary)->bool:return str(r.get("id",""))==selected_record):
        selected_record="debt"
    # Prioritize the active task once per visit. Switching tabs should
    # preserve a previously selected record within the current visit.
    if not journal_seen:
        for r in records:
            if str(r.get("status",""))=="В работе" or str(r.get("status",""))=="Доступно":
                selected_record=str(r.get("id","debt"))
    journal_seen=true
    create_journal_body()
    footer_label.text="Выберите поручение, чтобы прочитать ход расследования. Карта отмечает только текущую известную цель."
    footer_label.text+="    LB / RB · разделы    B · закрыть"
    show()
    for child in journal_buttons.get_children():
        if str(child.get_meta("record_id",""))==selected_record:
            (child as Button).grab_focus()
            break

func open_contracts() -> void:
    if not built or (visible and active_mode=="contracts"):
        return
    active_mode="contracts"
    refresh_heading("Контракты")
    chapter_label.text="ВАЛЬДЕНБУРГ  /  КНИГА КОНТРАКТОВ"
    wipe_body()
    var panel := ContractPanel.new()
    panel.name = "ContractPanel"
    panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
    body.add_child(panel)
    panel.render(_contract_view())
    footer_label.text="Колесо мыши / ↑ ↓ · прокрутка     Page Up / Page Down · по страницам"
    footer_label.text+="    LB / RB · разделы    B · закрыть"
    show()
    panel.scroller.grab_focus()

func _contract_view() -> Dictionary:
    if not is_instance_valid(game):
        return {}
    if game.has_method("contract_journal_view"):
        var from_game: Variant = game.call("contract_journal_view")
        return from_game if from_game is Dictionary else {}
    var manager: Node = get_tree().get_first_node_in_group("contract_manager")
    if is_instance_valid(manager) and manager.has_method("journal_view"):
        var view: Variant = manager.call("journal_view")
        return view if view is Dictionary else {}
    return {}

func refresh_heading(label_text:String) -> void:
    # Keyboard shortcuts are configurable: display the same live binding
    # which the gameplay input router uses, including Escape fallback.
    var map_key := OS.get_keycode_string(game.controls.get_key("map"))
    var journal_key := OS.get_keycode_string(game.controls.get_key("journal"))
    var pause_key := OS.get_keycode_string(game.controls.get_key("pause"))
    tab_map.text=map_key+"  ·  Карта"
    tab_journal.text=journal_key+"  ·  Дневник"
    exit_btn.text=("Esc" if game.controls.get_key("pause")==KEY_ESCAPE else "Esc / "+pause_key)+"  ·  Закрыть"
    var s:=snapshot()
    chapter_label.text="ВАЛЬДЕНБУРГ  /  ЧЕРНИЛА И КРОВЬ" if bool(s.lead_started) else "ВАЛЬДЕНБУРГ  /  ПРОЛОГ"
    title_label.text=label_text
    tab_map.modulate=IronTheme.BRASS if active_mode=="map" else Color.WHITE
    tab_journal.modulate=IronTheme.BRASS if active_mode=="journal" else Color.WHITE
    tab_contracts.modulate=IronTheme.BRASS if active_mode=="contracts" else Color.WHITE

# The left/right shoulder buttons are dedicated tab navigation only
# while this explorer is open. D-pad and keyboard focus remain available.
func cycle_page(step:int) -> void:
    if not visible:return
    var modes := ["map", "journal", "contracts"]
    match modes[posmod(modes.find(active_mode)+step,modes.size())]:
        "map":open_map()
        "journal":open_journal()
        "contracts":open_contracts()

func close() -> void:
    if not visible:return
    journal_seen=false
    hide()
    closed.emit()

func is_open() -> bool:
    return visible

func create_map_body() -> void:
    var map_frame:=VBoxContainer.new()
    map_frame.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    map_frame.size_flags_vertical=Control.SIZE_EXPAND_FILL
    map_frame.add_theme_constant_override("separation",7)
    body.add_child(map_frame)
    map_canvas=AtlasCanvas.new()
    map_canvas.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    map_canvas.size_flags_vertical=Control.SIZE_EXPAND_FILL
    map_frame.add_child(map_canvas)
    map_canvas.pan=map_pan_saved
    map_canvas.zoom=map_zoom_saved
    map_canvas.personal_set=personal_has
    map_canvas.personal_position=personal_point
    var bar:=HFlowContainer.new()
    bar.add_theme_constant_override("h_separation",8)
    bar.add_theme_constant_override("v_separation",6)
    map_frame.add_child(bar)
    bar.add_child(toolbar_button("−",func():map_canvas.change_zoom(1.0/1.16,map_canvas.size*.5)))
    bar.add_child(toolbar_button("+",func():map_canvas.change_zoom(1.16,map_canvas.size*.5)))
    bar.add_child(toolbar_button("Весь квартал",func():map_canvas.reset_view()))
    bar.add_child(toolbar_button("Где я",func():map_canvas.center_on_player()))
    mark_button=toolbar_button("Убрать метку",func():map_canvas.clear_personal())
    mark_button.disabled=not personal_has
    bar.add_child(mark_button)
    var right:=PanelContainer.new()
    right.custom_minimum_size.x=270
    right.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    right.size_flags_stretch_ratio=.48
    right.size_flags_vertical=Control.SIZE_EXPAND_FILL
    body.add_child(right)
    var sc:=ScrollContainer.new()
    sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    sc.size_flags_vertical=Control.SIZE_EXPAND_FILL
    right.add_child(sc)
    var margin:=MarginContainer.new()
    margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    for s in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+s,13)
    sc.add_child(margin)
    map_side=VBoxContainer.new()
    map_side.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    map_side.add_theme_constant_override("separation",9)
    margin.add_child(map_side)
    map_side.add_child(text_label("ПЛАН КВАРТАЛА",15,IronTheme.BRASS,true))
    map_side.add_child(text_label("Показаны только улицы и постройки, существующие в прологе. Север соответствует северу игрового мира.",14,IronTheme.MUTED))
    map_side.add_child(HSeparator.new())
    map_side.add_child(text_label("Текущая цель",15,IronTheme.BRASS,true))
    map_goal=text_label(objective_text(),16,IronTheme.TEXT)
    map_side.add_child(map_goal)
    map_side.add_child(HSeparator.new())
    pin_name=text_label("Выберите знак на карте",17,IronTheme.TEXT,true)
    map_side.add_child(pin_name)
    pin_description=text_label("Нажмите на постройку или отметку, чтобы узнать своё местоположение. Личная метка не является заданием.",14,IronTheme.MUTED)
    map_side.add_child(pin_description)
    map_side.add_child(HSeparator.new())
    map_side.add_child(text_label("УСЛОВНЫЕ ЗНАКИ",14,IronTheme.BRASS,true))
    add_legend("Вы и направление взгляда",Color("#436d64"))
    add_legend("Текущая известная цель",Color("#bf943f"))
    add_legend("Постройка / место",Color("#ae9471"))
    add_legend("Личная отметка",Color("#97563d"))
    map_canvas.pin_selected.connect(on_pin_selected)
    map_canvas.personal_changed.connect(on_personal_changed)
    map_canvas.set_data(map_markers(),player_map_position(),player_heading())

func add_legend(value:String,col:Color) -> void:
    var row:=HBoxContainer.new()
    row.add_theme_constant_override("separation",9)
    map_side.add_child(row)
    var swatch:=ColorRect.new()
    swatch.color=col
    swatch.custom_minimum_size=Vector2(10,10)
    swatch.size_flags_vertical=Control.SIZE_SHRINK_CENTER
    row.add_child(swatch)
    row.add_child(text_label(value,13,IronTheme.TEXT))

func on_personal_changed(value:bool,p:Vector2) -> void:
    personal_has=value
    personal_point=p
    if is_instance_valid(mark_button):mark_button.disabled=not value

func on_pin_selected(data:Dictionary) -> void:
    if not is_instance_valid(pin_name):return
    if data.is_empty():
        pin_name.text="Выберите знак на карте"
        pin_description.text="Постройки отмечены по их действительным координатам."
        return
    pin_name.text=str(data.get("name","Место"))
    var detail:=str(data.get("detail",""))
    if data.has("point"):
        var p:Vector2=data.point
        var delta:=p-player_map_position()
        detail+="\n\nДо вас по прямой: %d м." % roundi(delta.length())
    pin_description.text=detail

func snapshot() -> Dictionary:
    var s:Dictionary={"route":"","ledger":false,"result":"","lead_started":false,"letter_read":false,"witness_choice":"","promise":false}
    if not is_instance_valid(game):return s
    var story:Variant=game.get("tale")
    if story is Object and is_instance_valid(story):
        for key in ["route","ledger","result","lead_started","letter_read","witness_choice"]:
            s[key]=story.get(key)
    s.promise=bool(game.get("promise"))
    return s

func objective_text() -> String:
    if is_instance_valid(game) and game.has_method("contract_objective"):
        var ink: String=game.contract_objective()
        if not ink.is_empty():return ink
    if not is_instance_valid(game):return "Поговорите с Гердом в общем зале"
    var s:=snapshot()
    if bool(s.promise) and str(s.result).is_empty():return "Отнесите Герду обещание Рупрехта"
    var story:Variant=game.get("tale")
    if story is Object and story.has_method("objective"):return str(story.call("objective"))
    return "Поговорите с Гердом в общем зале"

func world_point(key:String,fallback:Vector2) -> Vector2:
    if not is_instance_valid(game):return fallback
    var city:Variant=game.get("city")
    if not (city is Node) or not is_instance_valid(city):return fallback
    var node:Variant=city.get(key)
    if node is Node3D and is_instance_valid(node) and node.is_inside_tree():
        var pos:Vector3=node.global_position
        return Vector2(pos.x,pos.z)
    return fallback

func player_map_position() -> Vector2:
    if is_instance_valid(game):
        var hero:Variant=game.get("hero")
        if hero is Node3D and is_instance_valid(hero):
            var p:Vector3=hero.global_position if hero.is_inside_tree() else hero.position
            return Vector2(p.x,p.z)
    return Vector2(0,7.5)

func player_heading() -> float:
    return float(game.get("yaw")) if is_instance_valid(game) else 0.0

func pin(id:String,name_:String,short_:String,at:Vector2,kind:String,desc:String,offset:=Vector2(0,-12)) -> Dictionary:
    return {"id":id,"name":name_,"short":short_,"point":at,"kind":kind,"detail":desc,"caption_offset":offset}

func get_active_marker() -> Dictionary:
    if is_instance_valid(game) and game.has_method("contract_map_target"):
        var ink:Node3D=game.contract_map_target()
        if is_instance_valid(ink):return pin("objective","Цена чернил","",Vector2(ink.global_position.x,ink.global_position.z),"objective",objective_text())
    var s:=snapshot()
    if not str(s.witness_choice).is_empty():return {}
    var target_at:=Vector2(2.75,5.51)
    var where:="Общий зал трактира"
    if bool(s.letter_read):
        target_at=world_point("vendor",Vector2(3.65,-1.1))
        where="Марта, правый прилавок"
    elif bool(s.lead_started):
        target_at=world_point("lead_letter",Vector2(4.35,-4.17))
        where="Ящик за правым прилавком"
    elif not str(s.result).is_empty():
        target_at=world_point("vendor",Vector2(3.65,-1.1))
        where="Рыночный ряд, Марта"
    elif str(s.route)=="proof" and not bool(s.ledger):
        target_at=world_point("ledger",Vector2(-2.05,-17.34))
        where="Долговая книга на старом складе"
    elif str(s.route)=="deal" and not bool(s.promise):
        target_at=world_point("rup",Vector2(2.02,-15.73))
        where="Рупрехт у склада"
    else:
        target_at=world_point("ger",Vector2(2.75,5.51))
    return pin("objective",where,"",target_at,"objective",objective_text())

func map_markers() -> Array[Dictionary]:
    var out:Array[Dictionary]=[]
    var active:=get_active_marker()
    if not active.is_empty():out.append(active)
    if is_instance_valid(game) and game.has_method("duel_map_target"):
        var mentor:Node3D=game.duel_map_target()
        if is_instance_valid(mentor):out.append(pin("training","Учебный двор","Дитрих",Vector2(mentor.global_position.x,mentor.global_position.z),"site","За трактиром. Учебный поединок на мечах.",Vector2(0,14)))
    if is_instance_valid(game) and game.has_method("fortification_map_target"):
        var gate:Node3D=game.fortification_map_target()
        if is_instance_valid(gate):out.append(pin("citygate","Южные городские ворота","",Vector2(gate.global_position.x,gate.global_position.z),"site","Двустворчатые ворота Вальденбурга.",Vector2(12,12)))
    if is_instance_valid(game) and game.has_method("landmark_map_rows"):
        for row in game.landmark_map_rows():
            var short:String="Церковь" if row.id=="Church" else ("Усадьба" if row.id=="NobleManor" else str(row.title))
            out.append(pin(str(row.id),str(row.title),short,row.point,"site",str(row.caption),Vector2(0,-13)))
    out.append(pin("inn","У Чёрного Кабана","Трактир",Vector2(0,7.2),"site","Трактир Герда, общий зал. Начальная точка пролога.",Vector2(0,23)))
    out.append(pin("craft","Дом ремесленника","Ремесленник",Vector2(-8.5,.30),"site","Доступен оборудованный первый этаж с рабочими предметами.",Vector2(0,-14)))
    out.append(pin("merchant","Купеческий дом","Купец",Vector2(8.5,-5.9),"site","Торговый зал, кабинет и сундук на оборудованном первом этаже.",Vector2(0,-14)))
    out.append(pin("warehouse","Старый склад","Склад",Vector2(0,-16.65),"site","Каменный склад за рыночным рядом, северная часть квартала.",Vector2(0,-15)))
    out.append(pin("market","Рыночный ряд","Рынок",Vector2(4.35,-2.0),"market","Правый прилавок Марты и торговая площадка.",Vector2(0,-13)))
    out.append(pin("bakery","Левый прилавок","",Vector2(-4.5,-5.0),"market","Торговый прилавок на западной стороне ряда."))
    out.append(pin("well","Колодец","Колодец",Vector2(-5.31,-11.80),"well","Колодец у северной части рыночного ряда.",Vector2(-4,-12)))
    return out

func task(value:String,status:String) -> Dictionary:
    return {"text":value,"status":status}

func get_journal_records() -> Array[Dictionary]:
    var s:=snapshot()
    var route:=str(s.route)
    var result:=str(s.result)
    var has_result:=not result.is_empty()
    var debt:Dictionary={
        "id":"debt","number":"I","title":"Долг трактирщика",
        "status":"Доступно" if route.is_empty() else ("Завершено" if has_result else "В работе"),
        "summary":"В общем зале Чёрного Кабана вас ждёт Герд. Выслушайте хозяина трактира.",
        "tasks":[],"notes":[],"reward":""
    }
    debt.tasks.append(task("Поговорить с Гердом в общем зале","done" if not route.is_empty() else "current"))
    if route=="proof":
        debt.summary="Герд просит принести долговую книгу со старого склада: поборы затронули торговый ряд."
        debt.tasks.append(task("Прочесть долговую книгу на старом складе","done" if bool(s.ledger) else "current"))
        debt.tasks.append(task("Передать долговую книгу Герду","done" if has_result else ("current" if bool(s.ledger) else "pending")))
        debt.reward="Получено по сюжету: 18 грошей" if has_result else "Обещано Гердом: 18 грошей"
        if bool(s.ledger):
            debt.notes.append("В книге записаны долги четырёх лавок. Печать — башня над волной. В самой нижней строке рукой Рупрехта: «Половину сдать сборщику».")
        if has_result:
            debt.notes.append("Герд передал дело караулу. На площади появилась городская стража; Рупрехт покинул склад.")
    elif route=="deal":
        debt.summary="Герд согласился на тихий уговор: Рупрехт должен оставить в покое весь торговый ряд."
        debt.tasks.append(task("Найти Рупрехта у старого склада и договориться","done" if bool(s.promise) or has_result else "current"))
        debt.tasks.append(task("Отнести Герду обещание Рупрехта","done" if has_result else ("current" if bool(s.promise) else "pending")))
        debt.reward="Получено по сюжету: 12 грошей" if has_result else "Обещано Гердом: 12 грошей"
        if bool(s.promise) or has_result:
            debt.notes.append("Рупрехт утверждает, что половину поборов забирает сборщик. Он согласился уйти сегодня.")
        if has_result:
            debt.notes.append("Рупрехт ушёл, но печать осталась. Марта закрывает прилавок раньше — опасность ещё не миновала.")
    var out:Array[Dictionary]=[debt]
    if has_result:
        var finished:=not str(s.witness_choice).is_empty()
        var lead:Dictionary={
            "id":"ink","number":"II","title":"Чернила и кровь",
            "status":"Завершено" if finished else ("В работе" if bool(s.lead_started) else "Доступно"),
            "summary":"После расчёта с Рупрехтом стоит узнать, о чём говорят на рыночной площади.",
            "tasks":[],"notes":[],"reward":""
        }
        lead.tasks.append(task("Поговорить с Мартой на рыночном ряду","done" if bool(s.lead_started) else "current"))
        if bool(s.lead_started):
            lead.summary="Марта заметила письмо на ящике за своей лавкой. Печать похожа на ту, что была на расписках."
            lead.tasks.append(task("Проверить ящик за правым прилавком","done" if bool(s.letter_read) else "current"))
        if bool(s.letter_read):
            lead.tasks.append(task("Показать письмо Марте и решить, приложить ли её показания","done" if finished else "current"))
            lead.notes.append("Письмо с печатью башни над волной требует собрать недостачу с ряда до вечернего звона. Затем отправить поэта Иво к северным воротам.")
            lead.notes.append("Это зацепка из прочитанного письма, не отдельное доступное поручение.")
        if str(s.witness_choice)=="named":
            lead.notes.append("Марта отдала письмо Герду и позволила записать своё имя. У караула появился свидетель, но имя Марты теперь известно.")
        elif str(s.witness_choice)=="protected":
            lead.notes.append("Письмо передано Герду без подписи. Караулу придётся искать писаря без свидетеля, зато имя Марты осталось скрытым.")
        if finished:lead.notes.append("Пролог завершён. Письмо ведёт к поэту Иво.")
        out.append(lead)
    return out

func create_journal_body() -> void:
    var list_panel:=PanelContainer.new()
    list_panel.custom_minimum_size.x=282
    list_panel.size_flags_vertical=Control.SIZE_EXPAND_FILL
    body.add_child(list_panel)
    var list_margin:=MarginContainer.new()
    for side in ["left","right","top","bottom"]:list_margin.add_theme_constant_override("margin_"+side,12)
    list_panel.add_child(list_margin)
    # The task list scrolls instead of expanding beyond the screen
    # at larger accessibility scales or when more chapters are available.
    var list_scroll:=ScrollContainer.new()
    list_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    list_scroll.follow_focus=true
    list_margin.add_child(list_scroll)
    var list_col:=VBoxContainer.new()
    list_col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list_col.add_theme_constant_override("separation",9)
    list_scroll.add_child(list_col)
    list_col.add_child(text_label("ПОРУЧЕНИЯ  /  %d"%records.size(),15,IronTheme.BRASS,true))
    list_col.add_child(HSeparator.new())
    journal_buttons=VBoxContainer.new()
    journal_buttons.add_theme_constant_override("separation",8)
    list_col.add_child(journal_buttons)
    list_col.add_child(HSeparator.new())
    list_col.add_child(text_label("Текущая цель",14,IronTheme.BRASS,true))
    list_col.add_child(text_label(objective_text(),15,IronTheme.TEXT))
    var detail_panel:=PanelContainer.new()
    detail_panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    detail_panel.size_flags_vertical=Control.SIZE_EXPAND_FILL
    body.add_child(detail_panel)
    journal_scroll=ScrollContainer.new()
    journal_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    journal_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
    detail_panel.add_child(journal_scroll)
    var detail_margin:=MarginContainer.new()
    detail_margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    for side in ["left","right","top","bottom"]:detail_margin.add_theme_constant_override("margin_"+side,22)
    journal_scroll.add_child(detail_margin)
    journal_details=VBoxContainer.new()
    journal_details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    journal_details.add_theme_constant_override("separation",11)
    detail_margin.add_child(journal_details)
    rebuild_journal_buttons()
    show_record(selected_record)

func rebuild_journal_buttons() -> void:
    for old in journal_buttons.get_children():
        journal_buttons.remove_child(old)
        old.queue_free()
    for item in records:
        var id:=str(item.get("id",""))
        var caption:="%s.  %s\n%s"%[str(item.number),str(item.title),str(item.status)]
        var b:=button(caption,func():select_record(id))
        b.set_meta("record_id",id)
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.custom_minimum_size.y=72
        b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        b.modulate=IronTheme.BRASS if id==selected_record else Color.WHITE
        journal_buttons.add_child(b)

func select_record(id:String) -> void:
    selected_record=id
    for node in journal_buttons.get_children():
        var b:=node as Button
        b.modulate=IronTheme.BRASS if str(b.get_meta("record_id",""))==id else Color.WHITE
    show_record(id)

func show_record(id:String) -> void:
    for old in journal_details.get_children():
        journal_details.remove_child(old)
        old.queue_free()
    var record:Dictionary={}
    for candidate in records:
        if str(candidate.id)==id:
            record=candidate
            break
    if record.is_empty():return
    journal_details.add_child(text_label("ГЛАВА  "+str(record.number)+"   /   "+str(record.status).to_upper(),14,IronTheme.BRASS,true))
    journal_details.add_child(text_label(str(record.title),27,IronTheme.TEXT,true))
    journal_details.add_child(text_label(str(record.summary),17,IronTheme.TEXT))
    if not str(record.reward).is_empty():
        journal_details.add_child(text_label(str(record.reward),15,IronTheme.BRASS,true))
    journal_details.add_child(HSeparator.new())
    journal_details.add_child(text_label("ХОД ПОРУЧЕНИЯ",15,IronTheme.BRASS,true))
    for entry in record.tasks:
        var row:=HBoxContainer.new()
        row.add_theme_constant_override("separation",10)
        journal_details.add_child(row)
        var status:=str(entry.status)
        var status_name:="ГОТОВО" if status=="done" else ("ЦЕЛЬ" if status=="current" else "ДАЛЕЕ")
        var state_col:=Color("#87a28a") if status=="done" else (IronTheme.BRASS if status=="current" else IronTheme.MUTED)
        var flag:=text_label(status_name,12,state_col,true)
        flag.custom_minimum_size.x=78
        flag.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
        row.add_child(flag)
        row.add_child(text_label(str(entry.text),16,IronTheme.TEXT if status!="pending" else IronTheme.MUTED))
    if not (record.notes as Array).is_empty():
        journal_details.add_child(HSeparator.new())
        journal_details.add_child(text_label("ЗАПИСИ И УЛИКИ",15,IronTheme.BRASS,true))
        for note in record.notes:
            journal_details.add_child(text_label(str(note),16,IronTheme.TEXT))
    journal_scroll.scroll_vertical=0
