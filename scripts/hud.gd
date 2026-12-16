extends Control
## 1600 x 900 logical coordinates. Controls own hit testing and keyboard focus.
const Roster := preload("res://scripts/roster.gd")
const Motion := preload("res://scripts/idle.gd")
const Reader := preload("res://scripts/mmd.gd")
signal preview(index: int)
signal hair_arms_changed(enabled: bool)
signal pause_requested
signal speed_requested
signal navigate
signal choose(index: int)
signal browse
signal forget(index: int)
signal reset_view
signal rename_requested
signal light_changed(value: Vector4)
signal face_changed(value: Vector4)
signal physics_changed(kind: String, value: Vector4)
signal smoothing_changed(value: float)
signal hair_shadow_changed(enabled: bool)
const Dynamics := preload("res://scripts/secondary.gd")
const TAB_LABELS := ["MODEL","FACE","HAIR","CLOTH","CUSTOM","BONES"]
const DragList := preload("res://scripts/drag_list.gd")
var physics_btn: Button
var physics_open := false
var bones := preload("res://scripts/bone_picker.gd").new()
var done: Button
var has_face := false
const HAIR_ROWS := [8,21,9,22,10,23,11,24]
const DEFAULTS := [Vector4.ONE,Reader.FACE_DEFAULT,Dynamics.HAIR_DEFAULT,Dynamics.CLOTH_DEFAULT,Dynamics.CUSTOM_DEFAULT,Dynamics.FLOW_DEFAULT]
const MINIMUM := [Vector4(0.55,0,0,0),Reader.FACE_MIN,Dynamics.HAIR_MIN,Dynamics.CLOTH_MIN,Dynamics.CUSTOM_MIN,Dynamics.FLOW_MIN]
const MAXIMUM := [Vector4(1.45,2,2,2),Reader.FACE_MAX,Dynamics.HAIR_MAX,Dynamics.CLOTH_MAX,Dynamics.CUSTOM_MAX,Dynamics.FLOW_MAX]
var animation_panel := Control.new()
var animation_btn: Button
var animation_done: Button
var animations_open := false
var portrait_pose := 1
var page := 0
var page_tabs: Array[Button] = []
var arms_button: Button
var light_btn: Button
var panel := Control.new()
var sliders: Array[HSlider] = []
var settings_page := 0
var shadow_button: Button
var can_filter := false
var light_tabs: Array[Button] = []
var defaults: Button

const ACCENT := Color("7bf2d7")
const WHITE := Color("f5f8fc")
const DIM := Color("b6c7d7")
const INK := Color("101628")
const RULE := Color(0.8,0.9,1,0.20)
const DARK := Color(0.068,0.097,0.168,0.91)
var title := _font("Segoe UI",700)
var regular := _font("Segoe UI",500)
var mono := _font("Consolas",600)
var portraits := {}
var keys := PackedStringArray(Roster.IDS)
var names := PackedStringArray(Roster.NAMES)
var available := 0
var action := 0
var rate := 1.0
var paused := false
var moves: Array[Button] = []
var pause_btn: Button
var speed_btn: Button
var selected := 0
var library := false
var roster := VBoxContainer.new()
var scroll := DragList.new()
var status := Control.new()
var message := "":
	set(value):
		message = value
		status.visible = not message.is_empty()
		status.queue_redraw()
const IMPORT_TIP := "Select a PMX, PMD, ZIP or RAR. Choose a model if the archive contains several."
var ignore_import_hover := false
var busy := false
const LOGO := preload("res://art/meshembly.svg")
var home_button: Button
var back_button: Button
var import_button: Button
var reset_button: Button
var remove_button: Button
var rename_button: Button
var failed := -1
var audio := AudioStreamPlayer.new()

func _font(family: String, weight: int, stretch := 100) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = [family,"Segoe UI","Arial","Roboto","Noto Sans"]
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	font.font_weight = weight
	font.font_stretch = stretch
	return font

func _ready():
	# A short, quiet pair of decaying tones for control feedback.
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(5200)
	for i in 2600:
		var t := i/22050.0
		var value := sin(TAU*740*t)*exp(-54*t) + 0.52*sin(TAU*1110*t)*exp(-37*t)
		data.encode_s16(i*2,roundi(value*2850*minf(1,t*500)))
	sound.data = data
	audio.stream = sound
	audio.max_polyphony = 3
	add_child(audio)
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(1600,900)
	home_button = _button(self, Rect2(1195,741,337,99), "Open viewer", navigate.emit, _open_viewer)
	back_button = _button(self, Rect2(62,47,66,57), "Save and return to portrait", navigate.emit, _back)
	import_button = _button(self, Rect2(68,741,410,76), "Import MMD", browse.emit, _import)
	import_button.mouse_exited.connect(func():
		ignore_import_hover = false
		import_button.tooltip_text = IMPORT_TIP)
	import_button.tooltip_text = IMPORT_TIP
	reset_button = _button(self, Rect2(988,799,125,48), "Reset view",reset_view.emit,_reset)
	remove_button = _button(self, Rect2(1192,785,333,54), "Remove from library", _remove, _remove_label)
	rename_button = _button(self,Rect2(1192,717,75,57),"Rename",rename_requested.emit,_rename_icon)
	rename_button.tooltip_text = "Rename character"
	animation_btn = _button(self,Rect2(1278,717,75,57),"Animations",toggle_animations,_animation_icon)
	animation_btn.tooltip_text = "Preview animations and adjust playback"
	physics_btn = _button(self,Rect2(1364,717,75,57),"Physics",toggle_physics,_physics_icon)
	physics_btn.tooltip_text = "Edit hair, cloth and custom bone physics"
	light_btn = _button(self,Rect2(1450,717,75,57),"Lighting",toggle_lighting,_sun)
	light_btn.tooltip_text = "Adjust model lighting and face shadows"
	_make_animations()
	back_button.tooltip_text = "Save character and pose to portrait"
	scroll.position = Vector2(68,190)
	scroll.size = Vector2(424,537)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	roster.add_theme_constant_override("separation",6)
	scroll.add_child(roster)
	scroll.tapped.connect(_tap_item.bind(roster))
	_make_panel()
	# Draw last inside the HUD, above tab labels but below modal dialogs.
	status.position = Vector2(512,25)
	status.size = Vector2(760,62)
	status.mouse_filter = MOUSE_FILTER_IGNORE
	status.draw.connect(_draw_status)
	status.hide()
	add_child(status)
	refresh(true)

func _tap_item(at: Vector2, container: Container):
	for b in container.get_children():
		if b.get_rect().has_point(at-Vector2(container.position.x,0)) and not b.disabled:
			if not OS.has_feature("mobile"): b.grab_focus()
			b.pressed.emit()
			return

func _remove():
	forget.emit(failed if failed > 0 else selected)

func _button(parent: Control, bounds: Rect2, label: String, action: Callable, paint: Callable) -> Button:
	var b := Button.new()
	b.name = label
	b.accessibility_name = label
	b.position = bounds.position
	b.custom_minimum_size = bounds.size
	b.size = bounds.size
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for style in ["normal","hover","pressed","disabled","focus","hover_pressed"]:
		b.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	b.pressed.connect(func(): audio.play())
	b.pressed.connect(action)
	b.draw.connect(func(): paint.call(b,b.is_hovered() or b.has_focus()))
	parent.add_child(b)
	return b

func refresh(rebuild := false):
	home_button.visible = not library and not busy
	reset_button.visible = library
	reset_button.disabled = busy
	back_button.visible = library
	scroll.visible = library
	import_button.visible = library
	remove_button.visible = library and (selected >= Roster.COUNT or failed > 0) and not busy
	rename_button.visible = library and failed < 0 and not busy
	light_btn.visible = rename_button.visible
	physics_btn.visible = rename_button.visible and is_instance_valid(bones.sim)
	physics_btn.queue_redraw()
	if not light_btn.visible: panel.hide()
	light_btn.queue_redraw()
	reset_button.position.x = 890 if panel.visible and physics_open else 988
	animation_btn.visible = library and available>0
	animation_btn.disabled = busy
	animation_panel.visible = library and animations_open and available>0
	animation_btn.queue_redraw()
	animation_panel.queue_redraw()
	animation_done.disabled = busy
	var full := available==Motion.ACTIONS.size()
	for i in page_tabs.size():
		var tab := page_tabs[i]
		tab.visible = full
		tab.disabled = busy
		tab.queue_redraw()
	if not full: page = 0
	for i in moves.size():
		var slot: int = Motion.PAGES[page].find(i)
		moves[i].visible = i < available and slot>=0
		if moves[i].visible:
			var pitch := 66
			moves[i].position = Vector2(15+(slot%2)*171,61+(slot/2)*pitch)
			moves[i].size = Vector2(162 if full else 333,pitch-8)
		moves[i].disabled = busy
		moves[i].queue_redraw()
	for b in [pause_btn,speed_btn]:
		b.disabled = busy
		b.queue_redraw()
	if rebuild:
		for row in roster.get_children():
			roster.remove_child(row)
			row.queue_free()
		for i in names.size():
			_button(roster,Rect2(0,0,408,84),"Character %d" % (i+1),choose.emit.bind(i),_row.bind(i))
	for row in roster.get_children():
		row.disabled = busy
		row.queue_redraw()
	for b in [back_button,import_button,remove_button]:
		b.disabled = busy
		b.queue_redraw()
	queue_redraw()

func reveal(index: int):
	scroll.stop()
	await get_tree().process_frame
	if index < roster.get_child_count():
		scroll.ensure_control_visible(roster.get_child(index))

func _text(c: CanvasItem, value: String, x: float, y: float, px: int, color := WHITE, font: Font = regular, max_width := 1500):
	var face := font
	if font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > max_width:
		px = maxi(15,int(px * max_width / font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x))
		if face.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > max_width:
			while value.length() > 1 and face.get_string_size(value+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > max_width:
				value = value.left(-1)
			value += "…"
	c.draw_string(face,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,max_width,px,color)

func _poly(c: CanvasItem, xy: Array, color: Color):
	var p := PackedVector2Array()
	for i in range(0,xy.size(),2): p.append(Vector2(xy[i],xy[i+1]))
	c.draw_colored_polygon(p,color)

func _line(c: CanvasItem, x: float,y: float,xx: float,yy: float,color := RULE,width := 1.0):
	c.draw_line(Vector2(x,y),Vector2(xx,yy),color,width,true)

func _box(c: CanvasItem, rect: Rect2, fill: Color, radius := 12, border := Color.TRANSPARENT):
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	if border.a > 0:
		style.set_border_width_all(2)
		style.border_color = border
	c.draw_style_box(style,rect)

func _open_viewer(b: Button, hot: bool):
	_box(b,Rect2(Vector2.ZERO,b.size),Color("b4fbea") if hot else ACCENT,18)
	_text(b,"Open viewer",33,62,36,INK,title,245)
	var x := 291 if hot else 286
	_line(b,x-15,50,x+15,50,INK,3)
	for side in [-1,1]: _line(b,x+15,50,x+2,50+side*13,INK,3)

func _back(b: Button, hot: bool):
	_box(b,Rect2(Vector2.ZERO,b.size),ACCENT if hot else DARK,12,RULE)
	var ink := INK if hot else WHITE
	_line(b,16,28,50,28,ink,3)
	_line(b,16,28,30,14,ink,3)
	_line(b,16,28,30,42,ink,3)

func _row(b: Button, hot: bool, index: int):
	var on := selected == index
	var fill := Color("243f49") if on else (Color("27354b") if hot else DARK)
	_box(b,Rect2(Vector2.ZERO,b.size),fill,14,ACCENT if on else (DIM if hot else Color.TRANSPARENT))
	_box(b,Rect2(9,7,70,70),Color("394760"),10)
	if portraits.has(keys[index]):
		b.draw_texture_rect(portraits[keys[index]],Rect2(9,7,70,70),false)
	_text(b,names[index],103,52,30,ACCENT if on else WHITE,title,248)
	if on:
		b.draw_circle(Vector2(375,42),12,ACCENT,true,-1,true)
		_line(b,369,42,373,46,INK,2.5)
		_line(b,373,46,381,38,INK,2.5)

func _clip_button(b: Button, hot: bool, index: int):
	var on := index == action
	b.draw_rect(Rect2(Vector2.ZERO,b.size),ACCENT if on else (Color("32485c") if hot else DARK))
	if not on: b.draw_rect(Rect2(Vector2.ZERO,b.size),WHITE if hot else RULE,false,1)
	var mid := floorf(b.size.y*.5)
	if on: _poly(b,[10,mid-5,17,mid,10,mid+5],INK)
	_text(b,Motion.ACTIONS[index].to_upper(),24,mid+8,24,INK if on else WHITE,title,126)
	if index==portrait_pose:
		var x := b.size.x-11
		_poly(b,[x-5,11,x,6,x+5,11,x,16],INK if on else ACCENT)

func _pause_button(b: Button, hot: bool):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("32485c") if hot else DARK)
	if paused: _poly(b,[20,17,36,27,20,37],ACCENT)
	else:
		for i in 2: b.draw_rect(Rect2(19+10*i,18,5,19),ACCENT)
	_text(b,"RESUME" if paused else "PAUSE",54,36,22,WHITE,title,124)

func _speed_button(b: Button, hot: bool):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("32485c") if hot else DARK)
	_text(b,"%.1f×" % rate,37,36,24,WHITE,mono)

func clear_import_highlight():
	import_button.release_focus()
	ignore_import_hover = import_button.is_hovered() or import_button.get_rect().has_point(get_local_mouse_position())
	if ignore_import_hover: import_button.tooltip_text = ""
	import_button.queue_redraw()

func _import(b: Button, hot: bool):
	if b.disabled or (not b.has_focus() and (ignore_import_hover or OS.has_feature("mobile"))): hot = false
	_box(b,Rect2(0,0,410,76),Color("b4fbea") if hot else ACCENT,14)
	_line(b,29,38,55,38,INK,3)
	_line(b,42,25,42,51,INK,3)
	_text(b,"IMPORT MMD" if not busy else "LOADING…",69,47,26,INK,title,158)
	if not busy: _text(b,"PMX PMD ZIP RAR",241,44,16,INK,mono,155)

func _reset(b: Button, hot: bool):
	_box(b,Rect2(0,0,125,48),ACCENT if hot else DARK,12,RULE)
	_text(b,"RESET",32,32,21,INK if hot else WHITE,title,82)

func _tool_color(b: Button,hot: bool,active: bool) -> Color:
	var hover := hot and not OS.has_feature("mobile")
	_box(b,Rect2(Vector2.ZERO,b.size),ACCENT if active else (Color("32485c") if hover else DARK),12,RULE)
	return INK if active else (WHITE if hover else ACCENT)

func _rename_icon(b: Button, hot: bool):
	var ink := _tool_color(b,hot,false)
	_poly(b,[22,43,24,34,43,15,50,22,31,41],ink)
	_poly(b,[45,13,49,9,56,16,52,20],ink)
	_line(b,35,44,54,44,ink,2)

func _animation_icon(b: Button, hot: bool):
	var ink := _tool_color(b,hot,animation_panel.visible)
	# Clapperboard with a play triangle.
	var x := 75 if b.size.x>100 else 0
	b.draw_rect(Rect2(x+20,23,35,21),ink,false,2.5)
	_poly(b,[x+19,15,x+53,9,x+54,16,x+20,22],ink)
	for j in 3:
		var at := x+24+j*10
		_line(b,at,15-2*j,at+5,21-2*j, ACCENT if animation_panel.visible else INK,2)
	_poly(b,[x+34,27,x+34,40,x+45,33],ink)
	if x: _text(b,"ANIMATIONS",144,37,24,ink,title)

func _make_animations():
	animation_panel.position = Vector2(1177,331)
	animation_panel.size = Vector2(363,378)
	add_child(animation_panel)
	animation_panel.draw.connect(func():
		_box(animation_panel,Rect2(Vector2.ZERO,animation_panel.size),Color("101a2ef7"),14)
		if available<Motion.ACTIONS.size():
			_text(animation_panel,"ANIMATION",15,41,20,DIM,mono)
			_text(animation_panel,"%02d / %02d"%[action+1,available],263,41,18,ACCENT,mono))
	for i in Motion.ACTIONS.size():
		moves.append(_button(animation_panel,Rect2(15,61,162,58),Motion.ACTIONS[i],preview.emit.bind(i),_clip_button.bind(i)))
	for i in Motion.PAGES.size():
		page_tabs.append(_button(animation_panel,Rect2(15+171*i,10,162,46),Motion.PAGE_NAMES[i],_flip.bind(i),_page.bind(i)))
	pause_btn = _button(animation_panel,Rect2(15,261,193,51),"Play or pause",pause_requested.emit,_pause_button)
	speed_btn = _button(animation_panel,Rect2(217,261,131,51),"Change speed",speed_requested.emit,_speed_button)
	animation_done = _button(animation_panel,Rect2(15,321,333,48),"Done",close_panel,_panel_button.bind("DONE"))

func _remove_label(b: Button, hot: bool):
	b.draw_rect(Rect2(0,0,333,54), Color("643c3a") if hot else DARK)
	_text(b,"REMOVE BROKEN LINK" if failed > 0 else "REMOVE FROM LIBRARY",24,35,21,WHITE if hot else DIM,title)

func _brand():
	var x := 148 if library else 68
	var size := 64 if library else 82
	draw_texture_rect(LOGO,Rect2(x,43,size,size),false)
	_text(self,"Meshembly",x+size+14,87 if library else 86,40 if library else 47,WHITE,title,245)
	if not library: _text(self,"CHARACTER VIEWER",x+size+16,116,19,ACCENT,mono)

func _identity(x: int, y: int, width: int):
	var clip: String = Motion.ACTIONS[action] if available else "Static model"
	var source := "BUILT-IN" if selected < Roster.COUNT else "IMPORTED"
	_text(self,source,x,y,19,ACCENT,mono)
	_text(self,names[selected],x-3,y+77 if library else y+100,77 if library else 108,WHITE,title,width)
	var baseline := y+135 if library else y+170
	_line(self,x,baseline-33,x+width,baseline-33)
	if available and not paused:
		_poly(self,[x,baseline-16,x+13,baseline-8,x,baseline],ACCENT)
	else:
		for i in 2: draw_rect(Rect2(x+i*8,baseline-16,4,16),ACCENT)
	_text(self,clip,x+25,baseline,24,WHITE,regular,width-34)

func _draw():
	_brand()
	if not library:
		if not busy: _identity(70,651,405)
		return
	_text(self,"Model library",68,169,31,WHITE,title)
	_text(self,"%02d" % names.size(),435,168,23,ACCENT,mono)
	if not (panel.visible and physics_open): _identity(1192,151,333)
	var hint := "Pinch to zoom" if OS.has_feature("mobile") else "Scroll to zoom"
	var hint_x := 539 if panel.visible and physics_open else 630
	_box(self,Rect2(hint_x-12,799,357,48),DARK,12)
	_text(self,"Drag to rotate or pan   /   "+hint,hint_x,830,20,WHITE,regular,336)
	if OS.has_feature("mobile") or OS.has_feature("web"):
		_text(self,"Use ZIP or RAR to include textures.",69,851,19,DIM)

func _draw_status():
	status.draw_rect(Rect2(Vector2.ZERO,status.size),Color("0c1928"))
	status.draw_rect(Rect2(0,0,4,62),ACCENT)
	_text(status,message,27,39,22,WHITE,regular,702)


func follow_clip(index: int, count: int):
	if count!=Motion.ACTIONS.size():
		page = 0
		return
	for i in Motion.PAGES.size():
		if index in Motion.PAGES[i]: page = i

func _flip(index: int):
	page = index
	refresh()

func _page(b: Button, hot: bool,index: int):
	var on := index==page
	var text: String = Motion.PAGE_NAMES[index]
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("32485c") if hot or on else DARK)
	b.draw_string(title,Vector2(0,31),text,HORIZONTAL_ALIGNMENT_CENTER,b.size.x,22,ACCENT if on else WHITE)
	_line(b,0,45,b.size.x,45,ACCENT if on else RULE,3 if on else 1)

func _sun(b: Button, hot: bool):
	var ink := _tool_color(b,hot,panel.visible and not physics_open)
	var p := b.size*0.5
	b.draw_arc(p,8,0,TAU,32,ink,3,true)
	for i in 8:
		var v := Vector2.RIGHT.rotated(i*TAU/8)
		b.draw_line(p+v*12,p+v*19,ink,3,true)

func _physics_icon(b: Button, hot: bool):
	var ink := _tool_color(b,hot,panel.visible and physics_open)
	var wire := PackedVector2Array([Vector2(37,10),Vector2(37,15)])
	for i in 6: wire.append(Vector2(49 if i%2 else 25,16+5*i))
	wire.append(Vector2(37,43))
	wire.append(Vector2(37,47))
	b.draw_polyline(wire,ink,3,true)
	for y in [10,47]: b.draw_circle(Vector2(37,y),3.5,ink)

func toggle_animations():
	animations_open = not animation_panel.visible
	panel.hide()
	refresh()

func close_panel():
	animations_open = false
	panel.hide()
	refresh()

func toggle_lighting():
	if panel.visible and not physics_open: close_panel()
	else: _light_page(0)

func toggle_physics():
	if panel.visible and physics_open: close_panel()
	else: _light_page(2)

func _make_panel():
	panel.position = Vector2(1177,342)
	panel.size = Vector2(363,359)
	panel.hide()
	add_child(panel)
	panel.draw.connect(_draw_lighting)
	for i in TAB_LABELS.size():
		light_tabs.append(_button(panel,Rect2(12+i*85,3,75,40),TAB_LABELS[i],_light_page.bind(i),_draw_light_tab.bind(i)))
	shadow_button = _button(panel,Rect2(16,246,331,40),"Hair shadows on face",_toggle_shadows,_draw_shadow_switch)
	shadow_button.toggle_mode = true
	shadow_button.hide()
	arms_button = _button(panel,Rect2(16,452,468,45),"Arm contact",_toggle_arms,_draw_arms)
	arms_button.toggle_mode = true
	arms_button.hide()
	for index in 25:
		var slot := index-1 if index>16 else index
		var i := slot%4
		var group := slot/4
		var slider := HSlider.new()
		slider.position = Vector2(19,73+i*59)
		slider.size = Vector2(325,27)
		slider.min_value = 0. if index==16 else MINIMUM[group][i]
		slider.max_value = 1. if index==16 else MAXIMUM[group][i]
		slider.step = 1.0 if index==7 else 0.01
		slider.value = Dynamics.SMOOTH_DEFAULT if index==16 else DEFAULTS[group][i]
		slider.visible = group==0
		slider.accessibility_name = ["Exposure","Shadow depth","Rim light","Contact shadows",
			"Anime blend","Face shadow depth","Edge softness","Light direction",
			"Sway start","Hair sway","Spring stiffness","Body clearance",
			"Cloth sway","Leg clearance","Right shoulder lift","Left shoulder lift","Fold smoothing",
			"Motion strength","Bounce","Settle speed","Travel limit",
			"Upper swing","Wave delay","Tip damping","Arm push"][index]
		if index in HAIR_ROWS:
			slider.tooltip_text = {
				8:"Lower to move the hair closer to the roots.",
				9:"Overall swing during movement and turns.",
				10:"How quickly strands spring back.",
				11:"Distance to keep from the torso. Zero disables body clearance.",
				21:"Let the upper links bend more while the attachment stays fixed.",
				22:"How long a turn takes to reach the ends.",
				23:"Increase to reduce bounce at the ends.",
				24:"Strength of contact when Arms push hair is on."}[index]
		if index==16: slider.tooltip_text = "Increase to spread neighbouring panels and reduce bunching"
		for key in ["slider","grabber_area","grabber_area_highlight"]:
			var track := StyleBoxFlat.new()
			track.bg_color = Color("405466") if key=="slider" else ACCENT
			track.content_margin_top = 3
			track.content_margin_bottom = 3
			slider.add_theme_stylebox_override(key,track)
		slider.value_changed.connect(_update_light)
		panel.add_child(slider)
		sliders.append(slider)
	defaults = _button(panel,Rect2(16,296,153,48),"Defaults",_defaults,_panel_button.bind("DEFAULTS"))
	done = _button(panel,Rect2(194,296,153,48),"Done",close_panel,_panel_button.bind("DONE"))
	panel.add_child(bones)
	bones.position = Vector2(15,104)
	bones.build(self)
	bones.hide()

func _panel_button(b: Button, hot: bool, label: String):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),ACCENT if hot or label=="DONE" else Color("334659"))
	if b==defaults and settings_page==5: label = "CONFIRM" if bones.reset_pending else "RESET BONES"
	var px := 17 if b.size.x<120 and b!=animation_done else 21
	var w := minf(b.size.x-10,title.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)
	_text(b,label,(b.size.x-w)/2,b.size.y*.5+px*.34,px,INK if hot or label=="DONE" else WHITE,title,int(b.size.x-8))

func _defaults():
	if settings_page==5:
		bones.restore()
		return
	for i in 4: sliders[_start()+i].set_value_no_signal(DEFAULTS[settings_page][i])
	if settings_page==3: sliders[16].set_value_no_signal(Dynamics.SMOOTH_DEFAULT)
	if arms_button.visible:
		for i in 4: sliders[21+i].set_value_no_signal(Dynamics.FLOW_DEFAULT[i])
		arms_button.set_pressed_no_signal(false)
		_toggle_arms()
	if shadow_button.visible:
		shadow_button.set_pressed_no_signal(false)
		_toggle_shadows()
	_update_light(1.0)

func _toggle_arms():
	sliders[24].editable = arms_button.button_pressed
	panel.queue_redraw()
	hair_arms_changed.emit(arms_button.button_pressed)
	arms_button.queue_redraw()

func _draw_arms(b: Button,hot: bool):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("334659") if hot else Color("203244"))
	_text(b,"Arms push hair",12,30,20,WHITE)
	_text(b,"ON" if b.button_pressed else "OFF",398,30,19,ACCENT if b.button_pressed else DIM,mono)

func _toggle_shadows():
	hair_shadow_changed.emit(shadow_button.button_pressed)
	shadow_button.queue_redraw()

func _draw_shadow_switch(b: Button, hot: bool):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("334659") if hot else Color("203244"))
	_text(b,"Hair shadows on face",10,27,19,WHITE)
	_text(b,"ON" if b.button_pressed else "OFF",275,27,19,ACCENT if b.button_pressed else DIM,mono)

func _draw_light_tab(b: Button, hot: bool, index: int):
	var active := index==settings_page
	var ink := ACCENT if active else (WHITE if hot else DIM)
	var label: String = TAB_LABELS[index]
	_text(b,label,(b.size.x-mono.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x)/2,28,20,ink,mono)
	_line(b,0,38,b.size.x,38,ACCENT if active else RULE,3 if active else 1)

func _start() -> int:
	return 17 if settings_page==4 else settings_page*4

func _light_page(index: int):
	animations_open = false
	settings_page = index
	physics_open = index>=2
	panel.position = Vector2(1040,97) if physics_open else Vector2(1177,342)
	panel.size = Vector2(500,602) if physics_open else Vector2(363,359)
	bones.visible = index==5
	panel.show()
	arms_button.visible = index==2
	shadow_button.visible = index==1 and can_filter
	var width := 117. if physics_open else (169. if has_face else 338.)
	for i in light_tabs.size():
		var tab := light_tabs[i]
		tab.visible = i>=2 if physics_open else (i==0 or (i==1 and has_face))
		tab.position = Vector2(15+(i-2)*118,51) if physics_open else Vector2(12+i*170,3)
		tab.size.x = width
		tab.queue_redraw()
	defaults.position = Vector2(15,543) if physics_open else Vector2(16,296)
	done.position = Vector2(332,543) if physics_open else Vector2(194,296)
	defaults.queue_redraw()
	for i in sliders.size():
		sliders[i].visible = index!=5 and i>=_start() and i<_start()+(5 if index==3 else 4)
		if index==2:
			var slot := HAIR_ROWS.find(i)
			sliders[i].visible = slot>=0
			if slot>=0:
				sliders[i].position = Vector2(19+slot%2*240,153+slot/2*81)
				sliders[i].size.x = 220
			continue
		sliders[i].position.x = 19
		var row := i-_start()
		sliders[i].position.y = 159+row*(75 if index==3 else 79) if physics_open else (70+row*49 if shadow_button.visible else 73+row*59)
		sliders[i].size.x = 460 if physics_open else 325
	panel.queue_redraw()
	refresh()

func load_settings(value: Vector4, face: Vector4, stage):
	var sim = stage.secondary
	bones.bind(stage)
	var values := [value,face,sim.hair_settings if sim else Dynamics.HAIR_DEFAULT,sim.cloth_settings if sim else Dynamics.CLOTH_DEFAULT]
	for i in 16: sliders[i].set_value_no_signal(values[i/4][i%4])
	sliders[16].set_value_no_signal(sim.fold_smoothing if sim else Dynamics.SMOOTH_DEFAULT)
	for i in 4: sliders[17+i].set_value_no_signal(sim.custom_settings[i] if sim else Dynamics.CUSTOM_DEFAULT[i])
	can_filter = stage.can_filter_hair()
	has_face = not stage.face_materials.is_empty()
	shadow_button.set_pressed_no_signal(stage.hair_shadows)
	arms_button.set_pressed_no_signal(sim!=null and sim.hair_arms)
	sliders[24].editable = arms_button.button_pressed
	for i in 4: sliders[21+i].set_value_no_signal(sim.hair_flow[i] if sim else Dynamics.FLOW_DEFAULT[i])
	settings_page = 0
	physics_open = false
	update_cloth_labels()

func update_cloth_labels():
	var cape: bool = bones.sim!=null and bones.sim.has_cape
	sliders[14].accessibility_name = "Right shoulder lift" if cape else "Right hem spread"
	sliders[15].accessibility_name = "Left shoulder lift" if cape else "Left hem spread"

func _update_light(_value: float):
	var first := _start()
	var value := Vector4(sliders[first].value,sliders[first+1].value,sliders[first+2].value,sliders[first+3].value)
	match settings_page:
		0: light_changed.emit(value)
		1: face_changed.emit(value)
		2:
			physics_changed.emit("hair",value)
			physics_changed.emit("flow",Vector4(sliders[21].value,sliders[22].value,sliders[23].value,sliders[24].value))
		4: physics_changed.emit("custom",value)
		3:
			physics_changed.emit("cloth",value)
			smoothing_changed.emit(sliders[16].value)
	panel.queue_redraw()

func _draw_lighting():
	_box(panel,Rect2(Vector2.ZERO,panel.size),Color("101a2ef7"),14)
	if physics_open:
		_text(panel,"PHYSICS",16,35,24,ACCENT,title)
		_text(panel,names[selected].to_upper(),141,34,19,DIM,mono,335)
		_line(panel,16,46,482,46)
		if settings_page==5: return
		var group: String = ["hair","cloth","custom"][settings_page-2]
		var count := 0
		for i in bones.sim.active:
			if bones.sim.data[i].kind==group: count += 1
		_text(panel,"%d bones   /   Assign more in Bones"%count,20,522,19,DIM,regular,450)
	if settings_page==2:
		for i in HAIR_ROWS:
			var control := sliders[i]
			var p := control.position
			var caption := "%d%%"%roundi(control.value*100.) if control.editable else "OFF"
			_text(panel,control.accessibility_name,p.x,p.y-6,19,WHITE if control.editable else DIM,regular,164)
			_text(panel,caption,p.x+172,p.y-6,18,ACCENT if control.editable else DIM,mono,51)
		return
	for i in (5 if settings_page==3 else 4):
		var slider := sliders[i+_start()]
		var y := slider.position.y-4
		var value := "%d°"%roundi(slider.value) if settings_page==1 and i==3 else "%d%%"%roundi(slider.value*100)
		_text(panel,slider.accessibility_name,18,y,20,WHITE)
		_text(panel,value,416 if physics_open else 283,y,18,ACCENT,mono)
