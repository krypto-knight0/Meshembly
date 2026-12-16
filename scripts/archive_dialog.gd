extends Control
## One choice per import. Rows use the member path, never just the basename.
signal chosen(path: String)
var ui
var items := PackedStringArray()
var selected := 0
var card := Control.new()
var list := preload("res://scripts/drag_list.gd").new()
var rows := Control.new()
const ROW := 78

func setup(hud):
	ui = hud
	hide()
	size = Vector2(1600,900)
	mouse_force_pass_scroll_events = false
	draw.connect(func(): draw_rect(Rect2(Vector2.ZERO,size),Color("030b16bf")))
	card.size = Vector2(732,550)
	card.position = (size-card.size)*.5
	card.draw.connect(_paint)
	add_child(card)
	list.position = Vector2(28,123)
	list.size = Vector2(676,ROW*4)
	list.tapped.connect(func(at):
		var index := floori(at.y/ROW)
		if index<items.size(): _select(index))
	list.get_v_scroll_bar().value_changed.connect(func(_v): rows.queue_redraw())
	card.add_child(list)
	rows.mouse_filter = MOUSE_FILTER_IGNORE
	rows.draw.connect(_draw_rows)
	list.add_child(rows)
	var cancel: Button = ui._button(card,Rect2(28,461,214,60),"Cancel",close,ui._panel_button.bind("CANCEL"))
	var accept: Button = ui._button(card,Rect2(256,461,448,60),"Import selected model",_accept,_draw_import)
	cancel.focus_next = cancel.get_path_to(accept)
	cancel.focus_previous = cancel.focus_next
	accept.focus_next = accept.get_path_to(cancel)
	accept.focus_previous = accept.focus_next

func open(paths: PackedStringArray):
	items = paths
	selected = 0
	card.size.y = 238+mini(items.size(),4)*ROW
	card.position.y = (900-card.size.y)/2.
	list.size.y = mini(items.size(),4)*ROW
	rows.custom_minimum_size = Vector2(656,items.size()*ROW)
	for child in card.get_children():
		if child is Button: child.position.y = card.size.y-89
	ui.process_mode = Node.PROCESS_MODE_DISABLED
	show()
	list.scroll_vertical = 0
	card.queue_redraw()
	rows.queue_redraw()

func _finish(path: String):
	hide()
	ui.process_mode = Node.PROCESS_MODE_INHERIT
	chosen.emit(path)

func close(): _finish("")
func _accept(): _finish(items[selected])

func _select(index: int):
	selected = clampi(index,0,items.size()-1)
	list.stop()
	list.scroll_vertical = clampi(list.scroll_vertical,maxi(0,(selected+1)*ROW-int(list.size.y)),selected*ROW)
	rows.queue_redraw()

func _input(event):
	if not visible or not event is InputEventKey or not event.pressed: return
	match event.keycode:
		KEY_UP: _select(selected-1)
		KEY_DOWN: _select(selected+1)
		KEY_ESCAPE: close()
		KEY_ENTER,KEY_KP_ENTER:
			if get_viewport().gui_get_focus_owner() is Button and is_ancestor_of(get_viewport().gui_get_focus_owner()): return
			_accept()
		_: return
	get_viewport().set_input_as_handled()

func _paint():
	card.draw_rect(Rect2(Vector2(5,8),card.size),Color("00000055"))
	card.draw_rect(Rect2(Vector2.ZERO,card.size),Color("0c1928"))
	card.draw_rect(Rect2(Vector2.ZERO,card.size),ui.RULE,false,1)
	card.draw_rect(Rect2(0,0,102,5),ui.ACCENT)
	ui._text(card,"IMPORT MMD   /   %d MODELS"%items.size(),28,39,17,ui.ACCENT,ui.mono)
	ui._text(card,"CHOOSE A MODEL",28,80,36,ui.WHITE,ui.title)
	ui._text(card,"Only the selected model and its textures will be saved.",28,107,19,ui.DIM)

func _draw_rows():
	var start := list.scroll_vertical/ROW
	for i in range(start,mini(items.size(),start+6)):
		var y := i*ROW
		var active := i==selected
		var path := items[i]
		var folder := path.get_base_dir()
		rows.draw_rect(Rect2(0,y,655,ROW-6),Color("263e54") if active else Color("172839"))
		rows.draw_rect(Rect2(1,y+1,653,ROW-8),ui.ACCENT if active else ui.RULE,false,2 if active else 1)
		rows.draw_arc(Vector2(28,y+36),10,0,TAU,24,ui.ACCENT if active else ui.DIM,2,true)
		if active: rows.draw_circle(Vector2(28,y+36),5,ui.ACCENT)
		ui._text(rows,path.get_file(),54,y+31,23,ui.ACCENT if active else ui.WHITE,ui.title,584)
		ui._text(rows,folder if folder else "Archive root",54,y+56,17,ui.DIM,ui.mono,584)

func _draw_import(b: Button,hot: bool):
	b.draw_rect(Rect2(Vector2.ZERO,b.size),Color("b4fbea") if hot else ui.ACCENT)
	ui._text(b,"IMPORT SELECTED",133,39,23,ui.INK,ui.title)
