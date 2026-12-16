extends Control
## A modal on the same logical canvas as Viewer, with its own focus loop.
signal confirmed
var ui
var field: LineEdit
var accept: Button
var cancel: Button
var card := Control.new()
var character := ""
var origin_label := ""
var portrait: Texture2D
var exiting := false
var deleting := false
var compact := false
var mobile := OS.has_feature("mobile")

func setup(hud,entry: LineEdit = null,exit_menu := false):
	exiting = exit_menu
	ui = hud
	set_process(false)
	field = entry
	deleting = field==null and not exiting
	size = Vector2(1600,900)
	mouse_filter = MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	hide()
	draw.connect(func(): draw_rect(Rect2(Vector2.ZERO,size),Color("030b16ba")))
	card.size = Vector2(606,338)
	card.position = (size-card.size)*.5
	card.draw.connect(_paint)
	add_child(card)
	cancel = ui._button(card,Rect2(28,251,203,60),"Cancel",hide,_action.bind(false))
	accept = ui._button(card,Rect2(242,251,336,60),"Exit viewer" if exiting else ("Remove" if deleting else "Save name"),_submit,_action.bind(true))
	if field:
		field.position = Vector2(28,148)
		field.size = Vector2(550,63)
		field.max_length = 32
		field.placeholder_text = "Character name"
		field.add_theme_font_override("font",ui.regular)
		field.add_theme_font_size_override("font_size",26)
		field.add_theme_color_override("caret_color",ui.ACCENT)
		field.add_theme_color_override("selection_color",Color("47617a"))
		field.add_theme_color_override("font_selected_color",ui.WHITE)
		for state in ["normal","focus"]:
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color("1a2d40")
			bg.content_margin_left = 16
			bg.content_margin_right = 14
			bg.border_width_bottom = 3
			bg.border_color = ui.ACCENT if state=="focus" else ui.DIM
			field.add_theme_stylebox_override(state,bg)
		field.text_changed.connect(func(_v): _validate())
		field.text_submitted.connect(func(_v): _submit())
		card.add_child(field)
	var loop := [cancel,accept] if not field else [field,cancel,accept]
	for i in loop.size():
		var c: Control = loop[i]
		c.focus_next = c.get_path_to(loop[(i+1)%loop.size()])
		c.focus_previous = c.get_path_to(loop[i-1])
	visibility_changed.connect(func():
		set_process(visible and mobile and field!=null)
		ui.process_mode = Node.PROCESS_MODE_DISABLED if visible else Node.PROCESS_MODE_INHERIT)

func open_exit():
	show()
	cancel.grab_focus()
	card.queue_redraw()

func open(index: int):
	character = ui.names[index]
	origin_label = ui.Roster.NAMES[index].to_upper() if index<ui.Roster.COUNT else "IMPORTED CHARACTER"
	portrait = ui.portraits.get(ui.keys[index])
	if field:
		field.text = character
		_layout_name(_available_height() if mobile else size.y)
		_validate()
	show()
	card.queue_redraw()
	if field:
		field.grab_focus()
		field.select_all()
	else: cancel.grab_focus()

func _process(_dt):
	_layout_name(_available_height())

func _available_height() -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return size.y
	var keyboard := DisplayServer.virtual_keyboard_get_height()
	if keyboard<=0: return size.y
	var top := DisplayServer.window_get_size().y-keyboard
	var local := get_viewport().get_screen_transform().affine_inverse()*Vector2(0,top)
	return clampf(local.y,1.,size.y)

func _layout_name(available: float):
	# Mobile keyboards can report their height several frames after focus.
	# Keep full-size touch targets until even the compact card cannot fit.
	compact = mobile
	card.size.y = 238 if compact else 338
	field.position.y = 70 if compact else 148
	accept.position.y = 158 if compact else 251
	cancel.position.y = accept.position.y
	var factor := clampf((available-16.)/card.size.y,.01,1.)
	card.scale = Vector2.ONE*factor
	card.position.x = (size.x-card.size.x*factor)*.5
	card.position.y = clampf((available-card.size.y*factor)*.5,0.,24.) if mobile else (size.y-card.size.y)*.5

func _validate():
	accept.disabled = field.text.strip_edges().is_empty()
	card.queue_redraw()

func _submit():
	if not visible or accept.disabled: return
	hide()
	confirmed.emit()

# Consume the entire backdrop tap so it cannot also select a character.
func _gui_input(event):
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):
		accept_event()
		var local: Vector2 = card.get_transform().affine_inverse()*event.position
		if not event.pressed and not event.canceled and not Rect2(Vector2.ZERO,card.size).has_point(local):
			hide()

func _input(event):
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		hide()

func _paint():
	var tint: Color = Color("ff947e") if deleting else ui.ACCENT
	card.draw_rect(Rect2(Vector2(6,8),card.size),Color("00000055"))
	card.draw_rect(Rect2(Vector2.ZERO,card.size),Color("0c1928"))
	card.draw_rect(Rect2(Vector2.ZERO,card.size),ui.RULE,false,1)
	card.draw_rect(Rect2(0,0,102,5),tint)
	if exiting:
		ui._text(card,"MESHEMBLY",28,48,18,tint,ui.mono)
		ui._text(card,"EXIT VIEWER?",28,96,42,ui.WHITE,ui.title)
		ui._line(card,28,121,578,121)
		for i in 3: ui._line(card,548+i*11,46,554+i*11,34,tint,3)
		ui._text(card,"Close Meshembly?",28,179,26,ui.WHITE,ui.regular,540)
		ui._text(card,"Tap outside to cancel." if mobile else "Press Esc or tap outside to cancel.",28,216,19,ui.DIM,ui.regular,540)
		return
	if compact:
		ui._text(card,"RENAME CHARACTER",28,46,30,tint,ui.title,425)
		ui._text(card,"%d / 32"%field.text.length(),498,45,18,ui.DIM,ui.mono)
		return
	var x := 28
	if portrait:
		card.draw_rect(Rect2(28,26,76,76),Color("374a60"))
		card.draw_texture_rect(portrait,Rect2(28,26,76,76),false)
		card.draw_rect(Rect2(28,26,76,76),ui.RULE,false,1)
		x = 125
	ui._text(card,"LIBRARY   /   "+origin_label,x,48,17,tint,ui.mono,415)
	ui._text(card,"REMOVE FROM LIBRARY?" if deleting else "RENAME CHARACTER",x,92,37,ui.WHITE,ui.title,445)
	ui._line(card,28,121,578,121)
	for i in 3: ui._line(card,548+i*11,46,554+i*11,34,tint,3)
	if deleting:
		ui._text(card,character,28,158,26,ui.WHITE,ui.title,540)
		ui._text(card,"This removes the cached model and its saved settings.",28,195,20,ui.DIM,ui.regular,548)
		ui._text(card,"Your original files stay where they are.",28,221,20,ui.DIM,ui.regular,548)
	else:
		ui._text(card,"%d / 32"%field.text.length(),506,234,16,ui.DIM,ui.mono)

func _action(b: Button, hot: bool, primary: bool):
	var fill := Color("415366") if hot else Color("203145")
	if primary:
		fill = (Color("ffac99") if hot else Color("ff947e")) if deleting else (Color("b4fbea") if hot else ui.ACCENT)
	if b.disabled: fill = Color("243344")
	b.draw_rect(Rect2(Vector2.ZERO,b.size),fill)
	var label := ("REMOVE" if deleting else "SAVE NAME") if primary else "CANCEL"
	if primary and exiting: label = "EXIT VIEWER"
	var width: float = ui.title.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,23).x
	ui._text(b,label,(b.size.x-width)/2,39,23,ui.INK if primary and not b.disabled else ui.WHITE,ui.title)
