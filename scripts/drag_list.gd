extends ScrollContainer
## Defer activation until release so a short flick inside a large tile
## cannot also select it.
signal tapped(local: Vector2)
var origin := Vector2.ZERO
var start := 0.
var offset := 0.
var velocity := 0.
var previous := 0.
var stamp := 0
var held := false
var finger := -1
var sliding := false

func _ready():
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	visibility_changed.connect(stop)
	get_window().focus_exited.connect(stop)

func stop():
	held = false
	sliding = false
	velocity = 0.

func _move(value: float):
	var bar := get_v_scroll_bar()
	offset = clampf(value,0.,maxf(0.,bar.max_value-bar.page))
	if offset!=value: velocity = 0.
	scroll_vertical = roundi(offset)

func _process(dt: float):
	if held or is_zero_approx(velocity): return
	if absf(velocity)<16. or absi(scroll_vertical-roundi(offset))>1:
		stop()
		return
	var damp := exp(-6.6*dt)
	_move(offset+velocity*(1.-damp)/6.6)
	velocity *= damp

func _input(event):
	if not is_visible_in_tree(): return
	# Handle raw touch to distinguish a drag from a tap even on a button.
	# Ignore its generated mouse copy in the list, but keep the scrollbar native.
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if not touch and not event is InputEventMouse: return
	var pos: Vector2 = get_global_transform_with_canvas().affine_inverse()*event.position
	var inside := Rect2(Vector2.ZERO,size).has_point(pos)
	var now := Time.get_ticks_usec()
	if not touch and event.device==InputEvent.DEVICE_ID_EMULATION:
		if held or (inside and not get_v_scroll_bar().get_rect().has_point(pos)):
			get_viewport().set_input_as_handled()
		return
	if touch and held and event.index!=finger: return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.pressed and inside: stop()
		if not touch and event.button_index!=MOUSE_BUTTON_LEFT: return
		if event.pressed:
			var bar := get_v_scroll_bar()
			if not inside or (bar.visible and bar.get_rect().has_point(pos)): return
			finger = event.index if touch else -1
			origin = pos
			start = scroll_vertical
			previous = pos.y
			stamp = now
			held = true
		elif held:
			held = false
			if not event.canceled and not sliding and inside and origin.distance_to(pos)<10.:
				tapped.emit(pos+Vector2(0,scroll_vertical))
			if now-stamp>92000: velocity = 0.
		else: return
	elif held and (event is InputEventMouseMotion or event is InputEventScreenDrag):
		if absf(pos.y-origin.y)>=8.: sliding = true
		if sliding:
			var elapsed := clampf((now-stamp)*.000001,.008,.12)
			var sample := clampf((previous-pos.y)/elapsed,-2750.,2750.)
			velocity = lerpf(velocity,sample,1.-exp(-24.*elapsed))
			_move(start+origin.y-pos.y)
			previous = pos.y
			stamp = now
	else: return
	get_viewport().set_input_as_handled()
