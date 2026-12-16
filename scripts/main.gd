extends Node3D

const Motion := preload("res://scripts/idle.gd")
const AT_EASE := 1
var portrait_pose := AT_EASE
const Roster := preload("res://scripts/roster.gd")
const Reader := preload("res://scripts/mmd.gd")
var library_path := "user://library.cfg"
var cache_root := "user://models"
var labels := {}
var lights := {}
var face_lights := {}
var tuning := {}
const Dynamics := preload("res://scripts/secondary.gd")
var light_dirty := false
var save_delay := 0.0
var portrait_pending := ""
var rename_dialog := preload("res://scripts/library_dialog.gd").new()
var name_field := LineEdit.new()
var fingers := {}
var stage := preload("res://scripts/stage.gd").new()
var hud := preload("res://scripts/hud.gd").new()
var paths := PackedStringArray(Roster.IDS)
var portrait_id := Roster.DEFAULT_ID
var restoring_portrait := false
var shade := ShaderMaterial.new()
var backdrop_material := ShaderMaterial.new()
var picker := FileDialog.new()
var web_picker := preload("res://scripts/web_picker.gd").new()
var archive_dialog := preload("res://scripts/archive_dialog.gd").new()
var exit_dialog := preload("res://scripts/library_dialog.gd").new()
var confirm := preload("res://scripts/library_dialog.gd").new()
var worker := Thread.new()
var reader: Reader
var platform := preload("res://scripts/platform.gd").new()
var pending := ""
var removing := -1
var dragging := false
var bone_press := Vector2.INF
var bone_target := -1
var motion := Vector2.ZERO
var message_id := 0


func _ready():
	get_window().min_size = Vector2i(960,540)
	var bg := CanvasLayer.new()
	bg.layer = -1
	add_child(bg)
	var backdrop := ColorRect.new()
	backdrop.size = Vector2(1600,900)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_material.shader = preload("res://art/studio.gdshader")
	backdrop.material = backdrop_material
	bg.add_child(backdrop)
	bg.add_child(platform)
	platform.stage = stage
	add_child(stage)
	var ui := CanvasLayer.new()
	ui.layer = 2
	add_child(ui)
	var fade := ColorRect.new()
	fade.size = Vector2(1600,900)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.shader = preload("res://art/fade.gdshader")
	fade.material = shade
	ui.add_child(fade)
	ui.add_child(hud)
	hud.navigate.connect(_toggle)
	hud.light_changed.connect(_lighting)
	hud.face_changed.connect(_lighting.bind(true))
	hud.physics_changed.connect(_physics_changed)
	hud.bones.visibility_changed.connect(func():
		if stage.is_inside_tree(): stage.hold_pose(hud.bones.is_visible_in_tree()))
	hud.bones.edited.connect(func(changes):
		hud.update_cloth_labels()
		_store_tuning("bones",changes,{}))
	hud.bones.rigid_changed.connect(func(keys):
		stage.rigid.configure(stage,keys)
		_store_tuning("rigid",stage.rigid.enabled,{}))
	hud.bones.hide_changed.connect(func(keys):
		stage.set_hidden_bones(keys)
		_store_tuning("hidden",stage.hidden_bones,{})
		portrait_pending = paths[hud.selected])
	# Refresh once on leaving the editor, after any rapid group edits.
	hud.bones.hidden.connect(func():
		if portrait_pending and is_inside_tree() and DisplayServer.get_name()!="headless":
			_portrait.call_deferred(portrait_pending,stage.actor_mesh.mesh)
		portrait_pending = "")
	hud.smoothing_changed.connect(_smoothing_changed)
	hud.hair_shadow_changed.connect(_shadow_changed)
	hud.choose.connect(_select)
	hud.browse.connect(_pick)
	hud.forget.connect(_ask_remove)
	hud.rename_requested.connect(_ask_rename)
	hud.reset_view.connect(stage.reset)
	hud.preview.connect(_select_clip)
	hud.hair_arms_changed.connect(func(on):
		if stage.secondary and not hud.busy:
			stage.secondary.hair_arms = on
			_store_tuning("hair_arms",on,false))
	hud.pause_requested.connect(func():
		stage.toggle_pause()
		_sync_motion())
	hud.speed_requested.connect(func():
		stage.set_rate(0.5 if stage.rate == 1.0 else (1.5 if stage.rate == 0.5 else 1.0))
		_sync_motion())
	_sync_motion()
	picker.title = "Import MMD character"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.filters = PackedStringArray(["*.pmx,*.pmd,*.zip,*.rar ; MMD characters"])
	picker.use_native_dialog = true
	picker.file_selected.connect(_import)
	picker.canceled.connect(hud.clear_import_highlight)
	add_child(picker)
	if OS.has_feature("web"):
		web_picker.selected.connect(_import)
		web_picker.failed.connect(_notice)
	ui.add_child(archive_dialog)
	archive_dialog.setup(hud)
	archive_dialog.chosen.connect(_choose_archive)
	ui.add_child(confirm)
	confirm.setup(hud)
	ui.add_child(exit_dialog)
	exit_dialog.setup(hud,null,true)
	exit_dialog.confirmed.connect(func(): get_tree().quit())
	confirm.confirmed.connect(_remove)
	ui.add_child(rename_dialog)
	rename_dialog.setup(hud,name_field)
	rename_dialog.confirmed.connect(_rename)
	get_window().files_dropped.connect(_drop)
	_restore()
	_sync()
	_resume_portrait()
	if DisplayServer.get_name() != "headless":
		_portraits()

func _portraits():
	for i in Roster.COUNT:
		var mesh := Roster.model(i)
		if mesh: await _portrait(paths[i],mesh)

# Only explicit taps in Poses change the pending portrait choice. Restoring a
# model, entering Viewer or trying a movement clip must leave it alone.
func _select_clip(index: int):
	if index in Motion.PAGES[0] and index < stage.supported:
		hud.portrait_pose = index
	_preview(index)

func _preview(index: int):
	stage.play(index)
	hud.follow_clip(stage.action,stage.supported)
	_sync_motion()

func _lighting(value: Vector4, face := false):
	if hud.busy: return
	var key := paths[hud.selected]
	var settings := face_lights if face else lights
	if value==(Reader.FACE_DEFAULT if face else Vector4.ONE): settings.erase(key)
	else: settings[key] = value
	if face: stage.set_face_lighting(value)
	else: stage.set_lighting(value)
	light_dirty = true
	save_delay = 0.25

func _store_tuning(key: String, value: Variant, standard: Variant):
	var path := paths[hud.selected]
	var settings: Dictionary = tuning.get(path,{})
	if value==standard: settings.erase(key)
	else: settings[key] = value
	if settings.is_empty(): tuning.erase(path)
	else: tuning[path] = settings
	light_dirty = true
	save_delay = 0.25

func _physics_changed(kind: String, value: Vector4):
	if hud.busy or not stage.secondary: return
	if kind=="flow":
		stage.secondary.hair_flow = value
		_store_tuning(kind,value,Dynamics.FLOW_DEFAULT)
	elif kind=="custom":
		stage.secondary.custom_settings = value
		_store_tuning(kind,value,Dynamics.CUSTOM_DEFAULT)
	elif kind=="hair":
		stage.secondary.hair_settings = value
		_store_tuning(kind,value,Dynamics.HAIR_DEFAULT)
	else:
		stage.secondary.cloth_settings = value
		_store_tuning(kind,value,Dynamics.CLOTH_DEFAULT)

func _smoothing_changed(value: float):
	if hud.busy or not stage.secondary: return
	stage.secondary.fold_smoothing = value
	_store_tuning("smoothing",value,Dynamics.SMOOTH_DEFAULT)

func _shadow_changed(enabled: bool):
	if hud.busy: return
	stage.set_hair_shadows(enabled)
	_store_tuning("hair_shadows",enabled,false)

func _sync_motion():
	hud.available = stage.supported
	hud.action = stage.action
	hud.rate = stage.rate
	hud.paused = stage.paused
	hud.refresh()

func _restore():
	var config := ConfigFile.new()
	if config.load(library_path) != OK: return
	var choice = config.get_value("library","portrait",Roster.DEFAULT_ID)
	if choice is String: portrait_id = choice
	var saved_pose = config.get_value("library","pose","")
	if saved_pose is String:
		var index := Motion.ACTIONS.find(saved_pose)
		if index in Motion.PAGES[0]: portrait_pose = index
	var saved = config.get_value("library","paths",PackedStringArray())
	if saved is PackedStringArray:
		for file in saved:
			if file.is_absolute_path() and file.get_extension().to_lower() in ["pmx","pmd","zip","rar"] and file not in paths:
				paths.append(file)
	for i in paths.size():
		var file:=paths[i]
		var fallback:String=Roster.NAMES[i] if i<Roster.COUNT else file.get_file().get_basename().replace("_"," ")
		var label=config.get_value("names",file.sha256_text(),fallback)
		if label is String and not label.strip_edges().is_empty() and (i>=Roster.COUNT or label!=fallback): labels[file]=label
		_restore_settings(config,file)
		if i<Roster.COUNT: continue
		var image_path := _photo_path(file)
		if FileAccess.file_exists(image_path):
			var img := Image.load_from_file(image_path)
			if img: hud.portraits[file] = ImageTexture.create_from_image(img)

func _restore_settings(config: ConfigFile, file: String):
	var value = config.get_value("lighting",file.sha256_text(),Vector4.ONE)
	if value is Vector4 and value.is_finite() and value!=Vector4.ONE:
		lights[file] = value.clamp(Vector4(0.55,0,0,0),Vector4(1.45,2,2,2))
	var face = config.get_value("face_lighting",file.sha256_text(),Reader.FACE_DEFAULT)
	if face is Vector4 and face.is_finite() and face!=Reader.FACE_DEFAULT:
		face_lights[file] = face.clamp(Reader.FACE_MIN,Reader.FACE_MAX)
	var settings = config.get_value("tuning",file.sha256_text(),{})
	if settings is Dictionary:
		var entry := {}
		for kind in ["hair","cloth"]:
			var v = settings.get(kind)
			if v is Vector4 and v.is_finite():
				entry[kind] = v.clamp(Dynamics.HAIR_MIN,Dynamics.HAIR_MAX) if kind=="hair" else v.clamp(Dynamics.CLOTH_MIN,Dynamics.CLOTH_MAX)
		var flow = settings.get("flow")
		if flow is Vector4 and flow.is_finite():
			entry.flow = flow.clamp(Dynamics.FLOW_MIN,Dynamics.FLOW_MAX)
		var custom = settings.get("custom")
		if custom is Vector4 and custom.is_finite():
			entry.custom = custom.clamp(Dynamics.CUSTOM_MIN,Dynamics.CUSTOM_MAX)
		if settings.get("bones") is Dictionary: entry.bones = settings.bones
		if settings.get("hidden") is Dictionary: entry.hidden = settings.hidden
		if settings.get("rigid") is Dictionary: entry.rigid = settings.rigid
		if settings.get("hair_shadows",false) is bool and settings.get("hair_shadows",false):
			entry.hair_shadows = true
		if settings.get("hair_arms") is bool and settings.hair_arms: entry.hair_arms = true
		var smoothing = settings.get("smoothing")
		if smoothing is float and is_finite(smoothing):
			entry.smoothing = clampf(smoothing,0.,1.)
		if entry: tuning[file] = entry

func _resume_portrait():
	var index := paths.find(portrait_id)
	if index < 0:
		_fallback_portrait()
	elif index >= Roster.COUNT:
		# Reuse the normal reader. Keep the default off screen
		# until the imported character is ready or loading fails.
		restoring_portrait = true
		stage.pivot.visible = false
		_import(portrait_id)
	elif index != 0:
		_select(index)
	else:
		# Stage already loaded the default rig on startup.
		_apply_settings()
		_portrait_pose()

func _portrait_pose():
	hud.portrait_pose = portrait_pose
	_preview(portrait_pose if stage.supported>portrait_pose else 0)

func _fallback_portrait():
	portrait_id = Roster.DEFAULT_ID
	restoring_portrait = false
	stage.pivot.visible = true
	hud.failed = -1
	_select(0)
	_notice("Saved character unavailable. Showing "+hud.names[0]+".")
	_save()

func _save():
	light_dirty = false
	var config := ConfigFile.new()
	config.set_value("library","paths",paths.slice(Roster.COUNT))
	config.set_value("library","portrait",portrait_id)
	config.set_value("library","pose",Motion.ACTIONS[portrait_pose])
	for file in paths:
		if labels.has(file): config.set_value("names",file.sha256_text(),labels[file])
		if lights.has(file): config.set_value("lighting",file.sha256_text(),lights[file])
		if face_lights.has(file): config.set_value("face_lighting",file.sha256_text(),face_lights[file])
		if tuning.has(file): config.set_value("tuning",file.sha256_text(),tuning[file])
	if config.save(library_path) != OK:
		_notice("Could not save library changes.")

func _photo_path(path: String) -> String:
	return "user://"+path.sha256_text()+".png"

func _portrait(path: String, mesh: ArrayMesh):
	var photo := await stage.portrait(mesh,tuning.get(path,{}).get("hidden",{}))
	if path not in paths: return
	hud.portraits[path] = photo
	if path not in Roster.IDS:
		photo.get_image().save_png(_photo_path(path))
	hud.refresh()

func _sync():
	hud.names = PackedStringArray(Roster.NAMES)
	hud.keys = paths.duplicate()
	for i in Roster.COUNT:
		hud.names[i] = labels.get(paths[i],Roster.NAMES[i])
	for i in range(Roster.COUNT,paths.size()):
		hud.names.append(labels.get(paths[i],"Character"))
	hud.refresh(true)

func _toggle():
	if hud.busy: return
	hud.panel.hide()
	if light_dirty: _save()
	fingers.clear()
	dragging = false
	hud.library = not hud.library
	hud.animations_open = false
	stage.library = hud.library
	if hud.library:
		hud.portrait_pose = portrait_pose
		if stage.supported: _preview(0)
	else:
		stage.set_rate(1)
		if portrait_id != paths[hud.selected] or portrait_pose != hud.portrait_pose:
			portrait_id = paths[hud.selected]
			portrait_pose = hud.portrait_pose
			_save()
		_portrait_pose()
	stage.reset()
	hud.failed = -1
	_notice("")
	hud.refresh()
	if hud.library: hud.reveal(hud.selected)
	hud.modulate.a = 0.0
	create_tween().tween_property(hud,"modulate:a",1,0.22)

func _pick():
	hud.clear_import_highlight()
	if hud.busy: return
	if OS.has_feature("web"):
		web_picker.open()
	else:
		picker.popup_centered_ratio(0.75)

func _drop(files: PackedStringArray):
	if files.size() == 0 or hud.busy or confirm.visible or rename_dialog.visible or exit_dialog.visible: return
	if not hud.library: _toggle()
	for path in files:
		if path.get_extension().to_lower() in ["pmx","pmd","zip","rar"]:
			_import(path)
			return
	_notice("Drop a PMX, PMD, ZIP or RAR file.")

func _select(index: int):
	if hud.busy: return
	if index < Roster.COUNT:
		var mesh := Roster.model(index)
		if not mesh:
			if not hud.library and index != 0:
				_fallback_portrait()
			else:
				_notice("Character model unavailable.")
			return
		hud.failed = -1
		hud.selected = index
		_notice("")
		_display(mesh)
		hud.reveal(index)
	else:
		_import(paths[index])

func _display(mesh: ArrayMesh):
	var previous := stage.action
	hud.panel.hide()
	stage.display(mesh)
	_apply_settings()
	if not hud.library:
		_portrait_pose()
		return
	if previous < stage.supported: stage.play(previous)
	hud.follow_clip(stage.action,stage.supported)
	_sync_motion()

func _apply_settings():
	var lighting: Vector4 = lights.get(paths[hud.selected],Vector4.ONE)
	var face: Vector4 = face_lights.get(paths[hud.selected],Reader.FACE_DEFAULT)
	stage.set_lighting(lighting)
	stage.set_face_lighting(face)
	var settings: Dictionary = tuning.get(paths[hud.selected],{})
	stage.set_hair_shadows(settings.get("hair_shadows",false))
	if stage.secondary:
		if settings.has("bones"): stage.secondary.configure(settings.bones)
		if settings.has("hidden"): stage.set_hidden_bones(settings.hidden)
		if settings.has("rigid"): stage.rigid.configure(stage,settings.rigid)
		stage.secondary.custom_settings = settings.get("custom",Dynamics.CUSTOM_DEFAULT)
		stage.secondary.hair_arms = settings.get("hair_arms",false)
		stage.secondary.hair_settings = settings.get("hair",Dynamics.HAIR_DEFAULT)
		stage.secondary.hair_flow = settings.get("flow",Dynamics.FLOW_DEFAULT)
		stage.secondary.cloth_settings = settings.get("cloth",Dynamics.CLOTH_DEFAULT)
		stage.secondary.fold_smoothing = settings.get("smoothing",Dynamics.SMOOTH_DEFAULT)
	hud.load_settings(lighting,face,stage)

func _import(path: String):
	if hud.busy: return
	hud.clear_import_highlight()
	pending = path.replace("\\","/").simplify_path()
	hud.failed = -1
	hud.busy = true
	dragging = false
	_notice("Loading " + str(labels.get(pending,pending.get_file())) + "…",false)
	hud.refresh()
	reader = Reader.new()
	_run_import(reader.read.bind(pending,cache_root))

# The single-threaded Web export has no worker threads. Present the loading
# overlay before parsing, including when reopening a cached character.
func _run_import(task: Callable):
	if OS.has_feature("web"):
		await RenderingServer.frame_post_draw
		_finish(task.call())
	elif worker.start(task) != OK:
		_finish({"error":"Unable to start model import."})

func _choose_archive(path: String):
	if not path:
		hud.clear_import_highlight()
		reader = null
		web_picker.clear()
		hud.busy = false
		if restoring_portrait: _fallback_portrait()
		else:
			_notice("")
			hud.refresh()
		return
	_notice("Loading "+path.get_file()+"…",false)
	_run_import(reader.select_model.bind(path,cache_root))

func _finish(result: Dictionary):
	hud.clear_import_highlight()
	if result.has("choices"):
		_notice("")
		archive_dialog.open(result.choices)
		return
	reader = null
	web_picker.clear()
	hud.busy = false
	var index := paths.find(pending)
	if "error" in result:
		if restoring_portrait:
			_fallback_portrait()
			return
		hud.failed = index
		_notice(result.error)
		hud.refresh()
		return
	# Upgrade path-only entries from the first Windows prototype on selection.
	if index > 0 and result.path != pending:
		if portrait_id == pending: portrait_id = result.path
		labels[result.path] = labels.get(pending,result.title)
		for settings in [lights,face_lights,tuning]:
			if settings.has(pending):
				settings[result.path] = settings[pending]
				settings.erase(pending)
		labels.erase(pending)
		paths[index] = result.path
	pending = result.path
	index = paths.find(pending)
	if index < 0:
		index = paths.size()
		paths.append(pending)
		labels[pending] = result.title
	hud.selected = index
	_display(result.mesh)
	stage.pivot.visible = true
	restoring_portrait = false
	_notice("" if result.warnings.is_empty() else "Missing texture: " + result.warnings[0] + "   /   Check the model folder.")
	_sync()
	_save()
	hud.reveal(index)
	if DisplayServer.get_name() != "headless":
		_portrait(pending,result.mesh)

func _ask_rename():
	if hud.busy or hud.failed>=0: return
	hud.close_panel()
	rename_dialog.open(hud.selected)

func _rename():
	var value := name_field.text.strip_edges()
	if value.is_empty() or hud.busy: return
	if hud.selected<Roster.COUNT and value==Roster.NAMES[hud.selected]:
		labels.erase(paths[hud.selected])
	else:
		labels[paths[hud.selected]] = value
	rename_dialog.hide()
	_sync()
	_save()
	hud.reveal(hud.selected)

func _ask_remove(index: int):
	if index < Roster.COUNT or hud.busy: return
	removing = index
	confirm.open(index)

func _remove():
	confirm.hide()
	var path := paths[removing]
	if portrait_id == path: portrait_id = Roster.DEFAULT_ID
	labels.erase(path)
	lights.erase(path)
	face_lights.erase(path)
	tuning.erase(path)
	if path.get_base_dir() == cache_root and path.get_extension() == "zip" and path.get_basename().get_file().length() == 64:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	hud.portraits.erase(path)
	if FileAccess.file_exists(_photo_path(path)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_photo_path(path)))
	paths.remove_at(removing)
	if removing == hud.selected:
		hud.selected = 0
		_display(Roster.model(0))
	elif hud.selected > removing:
		hud.selected -= 1
	hud.failed = -1
	_notice("")
	_sync()
	_save()

func _notice(value: String, timed := true):
	message_id += 1
	var token := message_id
	hud.message = value
	hud.queue_redraw()
	if value and timed:
		await get_tree().create_timer(6.0).timeout
		if token == message_id:
			hud.message = ""
			hud.queue_redraw()

func _process(dt):
	if light_dirty:
		save_delay -= dt
		if save_delay<=0: _save()
	if worker.is_started() and not worker.is_alive():
		_finish(worker.wait_to_finish())
	var point := get_viewport().get_mouse_position()/Vector2(1600,900)
	motion = motion.lerp((point-Vector2.ONE*0.5).limit_length(0.7)*0.01,1.0-exp(-4*dt))
	backdrop_material.set_shader_parameter("offset",motion)
	shade.set_shader_parameter("library",stage.blend)
	backdrop_material.set_shader_parameter("library",stage.blend)
	var center := lerpf(.46,.57,stage.blend)
	backdrop_material.set_shader_parameter("focus_x",lerpf(center,.49,stage.edit_blend))
	stage.editing = hud.panel.visible and hud.physics_open
	platform.modulate.a = stage.blend * (1.0 - smoothstep(0.0,0.1,stage.framing))

func _request_exit():
	fingers.clear()
	dragging = false
	bone_press = Vector2.INF
	exit_dialog.open_exit()

func _input(event):
	if event is InputEventKey and event.keycode==KEY_ESCAPE and event.pressed and not event.echo:
		if not (picker.visible or confirm.visible or rename_dialog.visible or archive_dialog.visible or exit_dialog.visible or hud.busy):
			get_viewport().set_input_as_handled()
			if OS.has_feature("web"):
				if hud.panel.visible or hud.animation_panel.visible: hud.close_panel()
				elif hud.library: _toggle()
			else:
				_request_exit()
			return
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		if hud.reset_button.has_focus() and not hud.reset_button.get_global_rect().has_point(event.position):
			hud.reset_button.release_focus()
	if event is InputEventScreenTouch and not event.pressed: fingers.erase(event.index)
	if hud.busy or not hud.library or picker.visible or confirm.visible or rename_dialog.visible or exit_dialog.visible: return
	var limit := 1040 if hud.panel.visible and hud.physics_open else 1170
	if event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION: return
	if hud.bones.is_visible_in_tree():
		# Capture at press so a moving target cannot change during the tap.
		if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):
			if event.pressed:
				var double: bool = event.double_tap if event is InputEventScreenTouch else event.double_click
				bone_press = event.position if fingers.is_empty() and not double else Vector2.INF
				bone_target = hud.bones.hit(bone_press) if bone_press.is_finite() else -1
			elif bone_press.is_finite():
				if bone_target>0 and event.position.distance_to(bone_press)<9. and not event.canceled:
					hud.bones.pick(bone_target)
				bone_press = Vector2.INF
				dragging = false
		elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and event.position.distance_to(bone_press)>9.:
			bone_press = Vector2.INF
	else: bone_press = Vector2.INF
	if event is InputEventScreenTouch and event.pressed and event.position.x > 500 and event.position.x < limit and event.position.y<792:
		fingers[event.index] = event.position
		if event.double_tap: stage.reset()
	if event is InputEventScreenDrag and fingers.has(event.index):
		if fingers.size() == 2:
			var other: Vector2 = fingers.values()[1 if fingers.keys()[0] == event.index else 0]
			var before: float = other.distance_to(fingers[event.index])
			stage.zoom = clampf(stage.zoom+(other.distance_to(event.position)-before)/550.0,0,1)
		elif fingers.size() == 1:
			stage.drag(event.relative)
		fingers[event.index] = event.position

func _unhandled_input(event):
	if hud.busy or picker.visible or confirm.visible or rename_dialog.visible or exit_dialog.visible: return
	if event.device == InputEvent.DEVICE_ID_EMULATION and event is InputEventMouse: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ENTER, KEY_SPACE:
				if not hud.library: _toggle()
			KEY_LEFT, KEY_RIGHT:
				if hud.library and paths.size() > 1:
					_select(posmod(hud.selected+(1 if event.keycode == KEY_RIGHT else -1),paths.size()))
			KEY_F11:
				var win := get_window()
				win.mode = Window.MODE_WINDOWED if win.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	if not hud.library: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if event.double_click: stage.reset()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			stage.zoom = clampf(stage.zoom + (0.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.12),0,1)
	if event is InputEventMouseMotion and dragging:
		dragging = (event.button_mask & MOUSE_BUTTON_MASK_LEFT)!=0
		if dragging:
			stage.drag(event.relative)

func _exit_tree():
	if light_dirty: _save()
	if worker.is_started(): worker.wait_to_finish()
