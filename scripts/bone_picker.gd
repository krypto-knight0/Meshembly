extends Control
## The list paints only visible rows, even on rigs with thousands of helpers.
signal edited(overrides: Dictionary)
signal hide_changed(keys: Dictionary)
signal rigid_changed(keys: Dictionary)
const RIGID := 5
const MINT := Color("8ce6b4")
var rigid
var rigid_button: Button
const MODES := preload("res://scripts/secondary.gd").MODES
const HIDE := 4
const NAMES := ["OFF","HAIR","CLOTH","CUSTOM","HIDE"]
const COLORS := [Color("b6c7d7"),Color("53d9da"),Color("a6b1ff"),Color("ffbc48"),Color("ff9986")]
const ROW := 51
const X := 190
const CELL := 55
var ui
var sim
var camera: Camera3D
var query := LineEdit.new()
var filter: Button
var mode := -1
var matches := PackedInt32Array()
var order := PackedInt32Array()
var chosen := {}
var focus := -1
var hovered := -1
var rows := Control.new()
var list := preload("res://scripts/drag_list.gd").new()
var hidden_keys := {}
var overlay := Control.new()
var reset_pending := false
var pins := PackedVector2Array()
var ends := PackedVector2Array()
var depths := PackedFloat32Array()

func build(hud):
	ui = hud
	size = Vector2(470,437)
	query.placeholder_text = "Find bone by name or ID"
	for state in ["normal","focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("1a2c3e")
		style.content_margin_left = 11
		style.border_width_bottom = 2
		style.border_color = ui.ACCENT if state=="focus" else Color("405466")
		query.add_theme_stylebox_override(state,style)
	query.add_theme_color_override("font_placeholder_color",ui.DIM)
	query.clear_button_enabled = true
	query.size = Vector2(327,45)
	query.add_theme_font_size_override("font_size",19)
	query.text_changed.connect(func(_t): _filter())
	add_child(query)
	filter = ui._button(self,Rect2(335,0,135,45),"Filter by assignment",_cycle,_filter_btn)
	ui._button(self,Rect2(0,53,102,43),"Select results",_all,ui._panel_button.bind("SELECT ALL"))
	ui._button(self,Rect2(107,53,76,43),"Clear selection",_clear,ui._panel_button.bind("CLEAR"))
	for m in NAMES.size():
		var button: Button = ui._button(self,Rect2(X+m*CELL,53,CELL-3,43),NAMES[m],_apply.bind(m),_bulk_btn.bind(m))
		button.tooltip_text = "Hide or show vertices weighted to selected bones" if m==HIDE else "Set selected bones to "+NAMES[m].to_lower()
	# Keep existing touch targets and use the free space in the footer.
	rigid_button = ui._button(self,Rect2(163,439,144,48),"Rigid",_toggle_rigid,_rigid_button)
	rigid_button.tooltip_text = "Keep accessory pieces in shape as their bones move. Tap again to undo."
	rigid_button.disabled = true
	list.position = Vector2(0,101)
	list.size = Vector2(480,306)
	add_child(list)
	rows.mouse_filter = MOUSE_FILTER_IGNORE
	rows.draw.connect(_draw_rows)
	list.add_child(rows)
	list.tapped.connect(_tap)
	list.get_v_scroll_bar().value_changed.connect(func(_y): rows.queue_redraw())
	ui.add_child(overlay)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.position = Vector2(496,92)
	overlay.size = Vector2(542,697)
	overlay.clip_contents = true
	overlay.draw.connect(_draw_overlay)
	visibility_changed.connect(_visibility)
	_visibility()

func _visibility():
	overlay.visible = is_visible_in_tree()
	set_process(overlay.visible)
	reset_pending = false
	if not overlay.visible: query.release_focus()
	ui.defaults.queue_redraw()

func bind(stage):
	sim = stage.secondary
	rigid = stage.rigid
	camera = stage.camera
	_clear()
	query.clear()
	mode = -1
	hidden_keys = stage.hidden_bones.duplicate()
	order.clear()
	if not sim: return
	for i in range(1,sim.data.size()): order.append(i)
	var sorted := Array(order)
	sorted.sort_custom(func(a,b): return sim.data[a].source<sim.data[b].source)
	order = PackedInt32Array(sorted)
	pins.resize(sim.data.size())
	ends.resize(sim.data.size())
	depths.resize(sim.data.size())
	_filter()

func _cycle():
	mode = -1 if mode==RIGID else mode+1
	_filter()

func _filter(top := true):
	if not sim: return
	matches.clear()
	var text := query.text.strip_edges().to_lower()
	for i in order:
		var b: Dictionary = sim.data[i]
		if mode==RIGID:
			if not rigid.enabled.has(b.key): continue
		elif mode==HIDE:
			if not hidden_keys.has(b.key): continue
		elif mode>=0 and b.kind!=MODES[mode]: continue
		if text and text not in (b.label+" "+b.alias+" "+b.name+" "+str(b.source)).to_lower(): continue
		matches.append(i)
	rows.custom_minimum_size = Vector2(465,ROW*matches.size())
	list.stop()
	if top: list.scroll_vertical = 0
	filter.queue_redraw()
	rows.queue_redraw()
	queue_redraw()

func _clear():
	chosen.clear()
	focus = -1
	_changed()

func _all():
	for i in matches: chosen[i] = true
	if matches: focus = matches[0]
	_changed()

func _changed():
	rigid_button.disabled = chosen.is_empty()
	reset_pending = false
	ui.defaults.queue_redraw()
	rows.queue_redraw()
	queue_redraw()
	for c in get_children():
		if c is Button: c.queue_redraw()

func _select(i: int):
	if chosen.has(i):
		chosen.erase(i)
		focus = chosen.keys().back() if chosen else -1
	else:
		chosen[i] = true
		focus = i
	_changed()

func _tap(point: Vector2):
	var index := floori(point.y/ROW)
	if index<0 or index>=matches.size(): return
	var i := matches[index]
	if point.x<X:
		_select(i)
	else:
		chosen[i] = true
		focus = i
		_apply(clampi(int((point.x-X)/CELL),0,HIDE),i)

func _apply(m: int, single := -1):
	if not chosen: return
	var targets := [single] if single>=0 else chosen.keys()
	if m==HIDE:
		var reveal := targets.all(func(i): return hidden_keys.has(sim.data[i].key))
		for i in targets:
			if reveal: hidden_keys.erase(sim.data[i].key)
			else: hidden_keys[sim.data[i].key] = true
		hide_changed.emit(hidden_keys.duplicate())
		_changed()
		_filter(false)
		return
	var changes: Dictionary = sim.overrides.duplicate()
	for i in targets:
		changes[sim.data[i].key] = MODES[m]
	sim.configure(changes)
	edited.emit(sim.overrides.duplicate())
	_changed()
	_filter(false)

func restore():
	if not reset_pending:
		reset_pending = true
		ui.defaults.queue_redraw()
		queue_redraw()
		return
	hidden_keys.clear()
	hide_changed.emit({})
	rigid_changed.emit({})
	sim.configure({})
	edited.emit({})
	_clear()
	_filter()

func _all_rigid() -> bool:
	return not chosen.is_empty() and chosen.keys().all(func(i): return rigid.enabled.has(sim.data[i].key))

func _toggle_rigid():
	if not chosen: return
	var keys: Dictionary = rigid.enabled.duplicate()
	var release := _all_rigid()
	for i in chosen:
		var key: String = sim.data[i].key
		if release: keys.erase(key)
		else: keys[key] = true
	rigid_changed.emit(keys)
	_changed()
	_filter(false)

func _cube(canvas: Control,p: Vector2,r: float,ink: Color):
	var a := Vector2(.87,.5)*r
	var b := Vector2(-.87,.5)*r
	var h := Vector2.UP*r
	canvas.draw_polyline(PackedVector2Array([p+h,p-b,p+a,p-h,p+b,p-a,p+h]),ink,1.7,true)
	canvas.draw_polyline(PackedVector2Array([p-a,p,p-b]),ink,1.7,true)
	canvas.draw_line(p,p-h,ink,1.7,true)

func _rigid_button(b: Button,hot: bool):
	var on := _all_rigid()
	var ink: Color = ui.INK if on else (ui.DIM if b.disabled else MINT)
	b.draw_rect(Rect2(Vector2.ZERO,b.size),MINT if on else (Color("405466") if hot and not b.disabled else Color("203145")))
	_cube(b,Vector2(25,24),12,ink)
	ui._text(b,"RIGID",47,31,21,ink,ui.title)
	if on: b.draw_polyline(PackedVector2Array([Vector2(109,24),Vector2(115,30),Vector2(127,17)]),ink,2.4,true)

func _filter_btn(b: Button, hot: bool):
	var label: String = ["ALL","OFF","HAIR","CLOTH","CUSTOM","HIDDEN","RIGID"][mode+1]
	ui._panel_button(b,hot,label+"  ›")

func _bulk_btn(b: Button,hot: bool,m: int):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("455669") if hot else Color("203043"))
	var label: String = NAMES[m]
	if m==HIDE and chosen and chosen.keys().all(func(i): return hidden_keys.has(sim.data[i].key)): label = "SHOW"
	var px := 14 if m==3 else 16
	ui._text(b,label,(b.size.x-ui.title.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)/2,28,px,COLORS[m] if chosen else ui.DIM,ui.title,52)

func _icon(p: Vector2,m: int,on: bool):
	var ink: Color = ui.INK if on else Color("91a6ba")
	if on: rows.draw_rect(Rect2(p-Vector2(24,19),Vector2(48,38)),COLORS[m])
	match m:
		0:
			rows.draw_arc(p,10,0,TAU,24,ink,2,true)
			rows.draw_line(p+Vector2(-7,7),p+Vector2(7,-7),ink,2,true)
		1:
			for dx in [-6,0,6]:
				var line := PackedVector2Array()
				for n in 15: line.append(p+Vector2(dx+2.5*sin(n*.41),n*1.6-11))
				rows.draw_polyline(line,ink,2,true)
		2:
			rows.draw_polyline(PackedVector2Array([p+Vector2(-10,-10),p+Vector2(10,-10),p+Vector2(7,7),p+Vector2(-1,11),p+Vector2(-12,7),p+Vector2(-10,-10)]),ink,2,true)
			rows.draw_line(p+Vector2(-3,-9),p+Vector2(-5,7),ink,2,true)
			rows.draw_line(p+Vector2(4,-9),p+Vector2(2,8),ink,2,true)
		3:
			var wire := PackedVector2Array([p+Vector2(0,-13)])
			for n in 6: wire.append(p+Vector2(9 if n%2 else -9,n*4-10))
			wire.append(p+Vector2(0,13))
			rows.draw_polyline(wire,ink,2,true)
		HIDE:
			for side in [-1.,1.]:
				var curve := PackedVector2Array()
				for j in 17: curve.append(p+Vector2(j*1.7-13.6,side*8.*sin(j*PI/16.)))
				rows.draw_polyline(curve,ink,2,true)
			rows.draw_circle(p,3.6,ink)
			if on: rows.draw_line(p-Vector2(11,12),p+Vector2(11,12),ink,2.5,true)

func _draw_rows():
	if not sim: return
	if matches.is_empty(): ui._text(rows,"No matching bones",12,36,20,ui.DIM)
	var start := list.scroll_vertical/ROW
	for n in range(start,mini(start+8,matches.size())):
		var i := matches[n]
		var b: Dictionary = sim.data[i]
		var y := n*ROW
		var on := chosen.has(i)
		if on or n%2: rows.draw_rect(Rect2(0,y,465,ROW-1),Color("334961") if on else Color("18293a"))
		if on: rows.draw_rect(Rect2(0,y,4,ROW-1),ui.ACCENT)
		ui._text(rows,b.label,12,y+22,19,ui.ACCENT if on else ui.WHITE,ui.regular,X-18)
		var extra: String = b.alias if b.alias and b.alias!=b.label else (b.name if i<sim.first else "")
		var solid: bool = rigid.enabled.has(b.key)
		ui._text(rows,"#%03d  "%b.source+extra,12,y+42,15,ui.DIM,ui.mono,X-45 if solid else X-18)
		if solid: _cube(rows,Vector2(X-19,y+36),8,MINT)
		for m in NAMES.size():
			var enabled: bool = hidden_keys.has(b.key) if m==HIDE else b.kind==MODES[m]
			_icon(Vector2(X+CELL*m+CELL/2,y+25),m,enabled)

func _draw():
	if not sim: return
	var caption := "%d selected  /  %d results"%[chosen.size(),matches.size()] if chosen else "Tap a name or the model to select bones"
	if chosen:
		var pieces := 0
		var marked := 0
		for i in chosen:
			var key: String = sim.data[i].key
			if rigid.enabled.has(key): marked += 1
			pieces += rigid.counts.get(key,0)
		if marked:
			var detail := "1 piece" if pieces==1 else "%d pieces"%pieces
			caption = "%d selected  /  %d rigid  /  %s"%[chosen.size(),marked,detail if pieces else "No matching pieces"]
	if reset_pending: caption = "Reset all assignments to import defaults?"
	ui._text(self,caption,1,431,18,ui.ACCENT if chosen or reset_pending else ui.DIM,ui.regular,464)

func _process(_dt):
	if not is_instance_valid(sim): return
	var rig: Skeleton3D = sim.rig
	var transform := rig.global_transform
	var inverse := overlay.get_global_transform_with_canvas().affine_inverse()
	var view := camera.global_transform.affine_inverse()
	for i in order:
		var world: Vector3 = transform*rig.get_bone_global_pose(i).origin
		pins[i] = inverse*camera.unproject_position(world)
		depths[i] = -(view*world).z
	for i in order:
		var b: Dictionary = sim.data[i]
		var tip: int = b.tip
		ends[i] = pins[tip] if tip>0 else pins[i]
		if tip<0 and b.parent>0: ends[i] += (pins[i]-pins[b.parent]).limit_length(17.)*.65
	hovered = -1
	var mouse := overlay.get_local_mouse_position()
	if not OS.has_feature("mobile") and Rect2(Vector2.ZERO,overlay.size).has_point(mouse): hovered = _nearest(mouse)
	elif list.get_global_rect().has_point(get_global_mouse_position()):
		var n := floori(rows.get_local_mouse_position().y/ROW)
		if n>=0 and n<matches.size(): hovered = matches[n]
	overlay.queue_redraw()

func _nearest(pos: Vector2) -> int:
	var best := -1
	var score := INF
	# Prefer the near surface at overlaps, and the pivot over a passing link.
	for i in matches:
		if depths[i]<=0.: continue
		var distance := minf(pins[i].distance_to(pos),Geometry2D.get_closest_point_to_segment(pos,pins[i],ends[i]).distance_to(pos)+3.)
		if distance>21.: continue
		var value := distance+depths[i]*32.
		if chosen.has(i) and distance<8.: value -= 6.
		if value<score:
			score = value
			best = i
	return best

func hit(global: Vector2) -> int:
	var pos := overlay.get_global_transform_with_canvas().affine_inverse()*global
	if not Rect2(Vector2.ZERO,overlay.size).has_point(pos): return -1
	return _nearest(pos)

func pick(i: int):
	if not i in matches:
		query.clear()
		mode = -1
		_filter()
	_select(i)
	list.stop()
	var index := matches.find(i)
	await get_tree().process_frame
	if is_visible_in_tree(): list.scroll_vertical = maxi(0,index*ROW-2*ROW)

func _draw_overlay():
	if not is_instance_valid(sim): return
	for i in matches:
		var b: Dictionary = sim.data[i]
		overlay.draw_circle(pins[i],3,Color("132437bd"))
		overlay.draw_circle(pins[i],1.9,COLORS[HIDE if hidden_keys.has(b.key) else MODES.find(b.kind)])
	for i in chosen: _shape(i,ui.ACCENT)
	if hovered>0 and not chosen.has(hovered): _shape(hovered,Color("7ffbff"))
	var index := hovered if hovered>0 else focus
	if focus>0 and hovered>0 and pins[focus].distance_to(pins[hovered])<12.: index = focus
	if index<1: return
	var b: Dictionary = sim.data[index]
	var text: String = "#%03d  "%b.source+b.label
	var width := minf(245.,ui.regular.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+25.)
	var pin := pins[index]
	var pos := Vector2(8 if pin.x>overlay.size.x*.5 else overlay.size.x-width-8,clampf(pin.y-51,10,overlay.size.y-46))
	var tint: Color = ui.ACCENT if chosen.has(index) else Color("7ffbff")
	overlay.draw_line(pin,pos+Vector2(width*.5,18),tint,1.4,true)
	overlay.draw_rect(Rect2(pos,Vector2(width,35)),ui.INK)
	overlay.draw_rect(Rect2(pos,Vector2(3,35)),tint)
	ui._text(overlay,text,pos.x+11,pos.y+24,18,tint,ui.regular,width-16)

func _shape(i: int,color: Color):
	var p := pins[i]
	var q := ends[i]
	var d := (q-p).normalized()
	var side := d.orthogonal()*5.
	if p.distance_to(q)>7.:
		var mid := p.lerp(q,.30)
		overlay.draw_colored_polygon(PackedVector2Array([p,mid+side,q,mid-side]),Color(color,.64))
		overlay.draw_polyline(PackedVector2Array([p,mid+side,q,mid-side,p]),color,1.5,true)
	overlay.draw_circle(p,6.,ui.INK)
	overlay.draw_circle(p,4.,color)
