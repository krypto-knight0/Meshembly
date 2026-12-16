extends Node3D

const Roster := preload("res://scripts/roster.gd")
const Motion := preload("res://scripts/idle.gd")
var cover := MeshInstance3D.new()
var follow := 0.0
var action := 0
var paused := false
var picking := false
var rate := 1.0
var supported := 0
var editing := false
var edit_blend := 0.
var pivot := Node3D.new()
var camera := Camera3D.new()
var turn := -0.35
var pan := 0.
var zoom := 0.0:
	set(value):
		zoom = clampf(value,0.,1.)
		if zoom==0.: pan = 0.
var library := false
var blend := 0.0
var framing := 0.0
var fit := 1.0
var character: Node3D
var actor_mesh: MeshInstance3D
var contact := ShaderMaterial.new()
var blink_time := -2.4
var last_blink := 0.0
var lighting := Vector4.ONE
var face_lighting := preload("res://scripts/mmd.gd").FACE_DEFAULT
var face_materials: Array[ShaderMaterial] = []
var head_index := -1
var hair_shadows := false
var mask_view: SubViewport
var mask_camera: Camera3D
var mask_actor: MeshInstance3D
var secondary: Motion.Secondary
const RigidFit := preload("res://scripts/rigid_fit.gd")
var rigid := RigidFit.new()
var hidden_bones := {}
var vertex_groups := {}
var surface_offsets := PackedInt32Array()
var hidden_pixels := PackedByteArray()
var visibility_map: ImageTexture


func _ready():
	add_child(pivot)
	_lights(self)
	add_child(camera)
	camera.fov = 20
	camera.current = true
	camera.cull_mask = 1
	RenderingServer.frame_pre_draw.connect(_sync_mask)
	var shadows := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	shadows.mesh = quad
	shadows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadows.extra_cull_margin = 32
	contact.shader = preload("res://art/contact.gdshader")
	contact.render_priority = -100
	if OS.has_feature("mobile"): contact.set_shader_parameter("taps",5)
	shadows.material_override = contact
	add_child(shadows)
	pivot.add_child(cover)
	var panel := QuadMesh.new()
	panel.size = Vector2(1.04,0.95)
	cover.mesh = panel
	cover.position = Vector3(-0.14,0.50,0.56)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://art/cover.gdshader")
	cover.material_override = glass
	cover.visible = false
	display(Roster.model(0))
	_process(0)

func _lights(parent: Node):
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CANVAS if parent == self else Environment.BG_COLOR
	env.environment.background_canvas_max_layer = -1
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("d4e2ff")
	env.environment.ambient_light_energy = 0.68
	parent.add_child(env)
	_sun(parent,Vector3(-0.5,0.7,1.0), Color("ffefe1"),0.86)
	_sun(parent,Vector3(1,0.28,-0.55),Color("ffbf80"),2.05)
	_sun(parent,Vector3(-1,0.45,-0.85),Color("91caff"),1.5)

func _sun(parent: Node, direction: Vector3, tint: Color, power: float):
	var light := DirectionalLight3D.new()
	light.light_color = tint
	light.light_energy = power
	light.basis = Basis.looking_at(-direction)
	parent.add_child(light)

func play(index: int):
	if index < 0 or index >= supported: return
	action = index
	Motion.play(character,index)
	paused = false
	set_rate(rate)
	cover.visible = index==9

func set_rate(value: float):
	rate = value
	if supported:
		var player: AnimationPlayer = character.get_node("Preview")
		player.speed_scale = 0 if paused or picking else rate

# Bone picking temporarily suspends playback without changing the player's
# own pause state. Camera gestures still work and the overlays follow them.
func hold_pose(enabled: bool):
	picking = enabled
	set_rate(rate)

func toggle_pause():
	paused = not paused
	set_rate(rate)

func _model(mesh: ArrayMesh) -> Node3D:
	var actor := MeshInstance3D.new()
	actor.mesh = mesh
	var box := mesh.get_aabb()
	var factor := 1.7 / box.size.y
	actor.scale = Vector3.ONE * factor
	actor.position = -Vector3(box.get_center().x,box.position.y,0) * factor
	if mesh.has_meta("rig"):
		return preload("res://scripts/idle.gd").attach(actor,mesh.get_meta("rig"))
	return actor

func display(mesh: ArrayMesh):
	if actor_mesh: rigid.release(actor_mesh.mesh)
	rigid = RigidFit.new()
	hidden_bones = {}
	vertex_groups.clear()
	surface_offsets.clear()
	hidden_pixels.clear()
	visibility_map = null
	if mask_view:
		contact.set_shader_parameter("contact_mask",null)
		mask_view.queue_free()
		mask_view = null
		mask_actor = null
	if character:
		pivot.remove_child(character)
		character.queue_free()
	character = _model(mesh)
	secondary = character.get_node_or_null("Secondary")
	lighting = Vector4.ONE
	contact.set_shader_parameter("strength",0.29)
	contact.set_shader_parameter("reach",.008 if mesh.has_meta("tailored") else .051)
	actor_mesh = character.get_node("Rig").get_child(0) if mesh.has_meta("rig") else character
	face_materials.clear()
	head_index = character.get_node("Rig").find_bone("Head") if mesh.has_meta("rig") else -1
	var faces: PackedInt32Array = PackedInt32Array([0]) if mesh.has_meta("tailored") else mesh.get_meta("face_surfaces",PackedInt32Array())
	for i in faces:
		# The portrait viewport shares the mesh but has a different camera.
		var face: ShaderMaterial = mesh.surface_get_material(i).duplicate()
		if mesh.has_meta("tailored"): actor_mesh.material_override = face
		else: actor_mesh.set_surface_override_material(i,face)
		face_materials.append(face)
	blink_time = -randf_range(1.5,3.4)
	blink(0.0)
	pivot.add_child(character)
	set_hair_shadows(false)
	supported = Motion.available(mesh)
	cover.visible = false
	action = 0
	paused = false
	set_rate(rate)
	fit = 1.0
	if mesh and not mesh.has_meta("rig"):
		var box := mesh.get_aabb()
		fit = clampf(box.size.x / box.size.y / 0.78,1,2.5)
	reset()
	pivot.rotation.y = turn
	set_face_lighting(preload("res://scripts/mmd.gd").FACE_DEFAULT)

func reset():
	turn = -0.18 if library else -0.35
	zoom = 0

func drag(delta: Vector2):
	turn += delta.x*.009
	if zoom>0.:
		# One screen of dragging moves the model by the current view height.
		var span := 2.*camera.position.z*tan(deg_to_rad(camera.fov*.5))
		pan = clampf(pan+delta.y*span/(900.*zoom),-1.26-follow,.11)

func set_lighting(value: Vector4):
	lighting = value
	contact.set_shader_parameter("strength",value.w*0.29)
	for i in actor_mesh.mesh.get_surface_count():
		var material: ShaderMaterial = actor_mesh.get_active_material(i)
		material.set_shader_parameter("exposure",value.x)
		material.set_shader_parameter("shade_depth",value.y)
		material.set_shader_parameter("rim_power",value.z)

# Scene depth alone cannot tell a bang from a collar. Draw material IDs
# on a private camera layer, sharing the live skeleton and blend shape.
func _make_mask():
	mask_view = SubViewport.new()
	mask_view.disable_3d = false
	mask_view.transparent_bg = true
	mask_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(mask_view)
	mask_camera = Camera3D.new()
	mask_camera.cull_mask = 2
	mask_camera.environment = Environment.new()
	mask_camera.environment.background_mode = Environment.BG_COLOR
	mask_view.add_child(mask_camera)
	var mesh := actor_mesh.mesh
	var hair: PackedInt32Array = mesh.get_meta("hair_surfaces",PackedInt32Array())
	var face: PackedInt32Array = mesh.get_meta("face_features",PackedInt32Array())
	mask_actor = MeshInstance3D.new()
	mask_actor.mesh = mesh
	mask_actor.layers = 2
	mask_actor.skin = actor_mesh.skin
	mask_actor.skeleton = NodePath("../..") if head_index>=0 else NodePath()
	mask_actor.custom_aabb = actor_mesh.custom_aabb
	mask_actor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in mesh.get_surface_count():
		var source: ShaderMaterial = mesh.surface_get_material(i)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://art/contact_mask.gdshader")
		if mesh.has_meta("tailored"):
			mat.set_shader_parameter("tailored",true)
		else:
			mat.set_shader_parameter("diffuse",source.get_shader_parameter("diffuse"))
			mat.set_shader_parameter("opacity",source.get_shader_parameter("tint").a)
		if visibility_map:
			mat.set_shader_parameter("vertex_base",surface_offsets[i])
			mat.set_shader_parameter("hidden_vertices",visibility_map)
		mat.set_shader_parameter("category",Vector2.DOWN if i in hair else (Vector2.RIGHT if i in face else Vector2.ZERO))
		if mesh.has_meta("tailored"): mask_actor.material_override = mat
		else: mask_actor.set_surface_override_material(i,mat)
	actor_mesh.add_child(mask_actor)
	contact.set_shader_parameter("contact_mask",mask_view.get_texture())

# Build the inverse skin index only on the first hide. This retains the
# source mesh, material slots and all blink shapes, even for empty surfaces.
func _index_vertices():
	var size := _skin_index(actor_mesh.mesh,secondary.data,vertex_groups,surface_offsets)
	hidden_pixels.resize(size)

static func _skin_index(mesh: Mesh, bones: Array, groups: Dictionary, offsets: PackedInt32Array) -> int:
	var offset := 0
	var original: Dictionary = mesh.get_meta("original_skin",{})
	var by_index := []
	for bone in bones:
		var group := PackedInt32Array()
		by_index.append(group)
		if bone.has("key"): groups[bone.key] = group
	for i in mesh.get_surface_count():
		offsets.append(offset)
		var arrays := mesh.surface_get_arrays(i)
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		# Hiding continues to refer to the authored bones on a fitted strap.
		if original.has(i):
			joints = original[i][0]
			weights = original[i][1]
		for j in joints.size():
			if weights[j]<=0. or joints[j]<=0: continue
			by_index[joints[j]].append(offset+(j>>2))
		offset += arrays[Mesh.ARRAY_VERTEX].size()
	return ceili(offset/1024.)*1024

static func _mask_image(groups: Dictionary, keys: Dictionary, pixels: PackedByteArray) -> Image:
	pixels.fill(0)
	for key in keys:
		if groups.has(key):
			for vertex in groups[key]: pixels[vertex] = 255
	return Image.create_from_data(1024,pixels.size()/1024,false,Image.FORMAT_R8,pixels)

func set_hidden_bones(keys: Dictionary):
	if not secondary or keys==hidden_bones: return
	if surface_offsets.is_empty(): _index_vertices()
	hidden_bones = {}
	for bone in secondary.data:
		if not bone.has("key") or not keys.has(bone.key): continue
		hidden_bones[bone.key] = true
	if hidden_bones:
		var image := _mask_image(vertex_groups,hidden_bones,hidden_pixels)
		if visibility_map: visibility_map.update(image)
		else: visibility_map = ImageTexture.create_from_image(image)
	else: visibility_map = null
	for i in surface_offsets.size():
		var materials := [actor_mesh.get_active_material(i)]
		if actor_mesh.get_surface_override_material(i) and not actor_mesh.mesh.has_meta("tailored"):
			materials.append(actor_mesh.mesh.surface_get_material(i))
		if mask_actor: materials.append(mask_actor.get_active_material(i))
		for mat in materials:
			mat.set_shader_parameter("vertex_base",surface_offsets[i] if visibility_map else -1)
			mat.set_shader_parameter("hidden_vertices",visibility_map)

func can_filter_hair() -> bool:
	return actor_mesh.mesh.has_meta("tailored") or actor_mesh.mesh.has_meta("hair_surfaces")

func set_hair_shadows(enabled: bool):
	hair_shadows = enabled
	var filter := not enabled and can_filter_hair()
	if filter and not mask_view: _make_mask()
	if mask_view: mask_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if filter else SubViewport.UPDATE_DISABLED
	contact.set_shader_parameter("filter_hair",filter)

func _sync_mask():
	if not mask_view or mask_view.render_target_update_mode==SubViewport.UPDATE_DISABLED: return
	var size := Vector2(get_viewport().get_texture().get_size())
	mask_view.size = Vector2i((size*minf(1.,900./size.y)).round())
	mask_camera.global_transform = camera.global_transform
	mask_camera.projection = camera.projection
	mask_camera.size = camera.size
	mask_camera.fov = camera.fov
	if mask_actor.mesh.get_blend_shape_count(): mask_actor.set_blend_shape_value(0,last_blink)

func set_face_lighting(value: Vector4):
	face_lighting = value
	for material in face_materials:
		material.set_shader_parameter("face_style",Vector3(value.x,value.y,value.z))
		if actor_mesh.mesh.has_meta("tailored"):
			material.set_shader_parameter("face_angle",deg_to_rad(value.w))
	update_face_light()

func update_face_light():
	if face_materials.is_empty() or actor_mesh.mesh.has_meta("tailored"): return
	var orientation := actor_mesh.global_basis.orthonormalized()
	if head_index>=0:
		var rig: Skeleton3D = actor_mesh.get_parent()
		orientation *= rig.get_bone_global_pose(head_index).basis.orthonormalized()
	var key := Vector3(-0.46,0.68,0.81).rotated(Vector3.UP,deg_to_rad(face_lighting.w))
	var local := orientation.transposed()*(camera.global_basis*key)
	var angle := atan2(local.x,local.z)/PI
	for material in face_materials: material.set_shader_parameter("head_turn",angle)

func blink(value: float):
	last_blink = value
	if actor_mesh.mesh.get_blend_shape_count():
		actor_mesh.set_blend_shape_value(0,value)
	elif actor_mesh.mesh.has_meta("style"):
		for i in actor_mesh.mesh.get_surface_count():
			actor_mesh.get_active_material(i).set_shader_parameter("blink",value)
		if actor_mesh.mesh.has_meta("tailored"):
			var rig: Skeleton3D = actor_mesh.get_parent()
			var lid := rig.find_bone("LashSlide")
			if lid>=0:
				# The lashes sweep forward over the curved eye before touching down.
				var arc := Vector3(0.,-.024,.0018+.009*(1.-value))*value
				rig.set_bone_pose_position(lid,rig.get_bone_rest(lid).origin+arc)

func _expressions(dt: float):
	blink_time += dt
	if blink_time>=0:
		var eyelid := smoothstep(0,0.067,blink_time)*(1.0-smoothstep(0.104,0.218,blink_time))
		if eyelid != last_blink: blink(eyelid)
		if blink_time>0.22: blink_time = -randf_range(2.5,5.8)

func _process(dt):
	if not picking: _expressions(dt)
	var speed := 1.0 - exp(-10.0*dt)
	blend = lerpf(blend,float(library),speed)
	framing = lerpf(framing,zoom,speed)
	pivot.rotation.y = lerp_angle(pivot.rotation.y, turn, 1.0-exp(-18.0*dt))
	update_face_light()
	var full := Vector3(-0.27,0.795,6.39 * fit)
	var drop := 0.0
	if action in [2,8,9]:
		var rig: Skeleton3D = character.get_node("Rig")
		var head := rig.find_bone("Head")
		drop = (rig.get_bone_global_pose(head).origin.y-rig.get_bone_global_rest(head).origin.y)*character.scale.y
	follow = lerpf(follow,drop,speed)
	var close := Vector3(-0.12,maxf(.18,1.44+follow+pan),1.98)
	camera.position = Vector3(-0.025,1.25,3.18).lerp(full.lerp(close,framing),blend)
	edit_blend = lerpf(edit_blend,float(editing),speed)
	camera.position.x = lerpf(camera.position.x,.04,edit_blend)

func portrait(mesh: ArrayMesh, hidden: Dictionary = {}) -> ImageTexture:
	var vp := SubViewport.new()
	vp.size = Vector2i(240,240)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.msaa_3d = Viewport.MSAA_2X
	add_child(vp)
	var studio := Node3D.new()
	vp.add_child(studio)
	var model := _model(mesh)
	# The roster portrait has a resting skeleton and always uses open lids.
	if mesh.has_meta("tailored"):
		var portrait_mesh: MeshInstance3D = model.get_node("Rig").get_child(0)
		var still: ShaderMaterial = mesh.surface_get_material(0).duplicate()
		still.set_shader_parameter("blink",0.)
		if hidden:
			# Portraits are also generated for operators off stage on startup.
			var groups := {}
			var pixels := PackedByteArray()
			pixels.resize(_skin_index(mesh,model.get_node("Secondary").data,groups,PackedInt32Array()))
			still.set_shader_parameter("vertex_base",0)
			still.set_shader_parameter("hidden_vertices",ImageTexture.create_from_image(_mask_image(groups,hidden,pixels)))
		portrait_mesh.material_override = still
	studio.add_child(model)
	studio.rotation.y = 0.13
	_lights(vp)
	var lens := Camera3D.new()
	lens.fov = 19
	lens.position = Vector3(0,1.488,1.48)
	vp.add_child(lens)
	await RenderingServer.frame_post_draw
	var photo := ImageTexture.create_from_image(vp.get_texture().get_image())
	vp.queue_free()
	return photo
