extends RefCounted
## Runtime MMD display mesh reader. Only the geometry, material and bone
## sections are needed. No mod code, shaders or animation files are executed.


const MAX_PIXELS := 64 * 1024 * 1024
const MAX_VERTICES := 600000
const WIDTHS := [1, 2, 4]
const FACE_DEFAULT := Vector4(1,0.8,0.16,0)
const FACE_MIN := Vector4(0,0,0,-180)
const FACE_MAX := Vector4(1,2,1,180)

var error := ""
var warnings := PackedStringArray()
var data: PackedByteArray
var pos := 0
var utf8 := false
var vi := 2
var ti := 1
var bi := 2
var mi := 1
var morph_index := 1
var rigid_index := 1
var blink_offsets := {}

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var joints := PackedInt32Array()
var weights := PackedFloat32Array()
var indices := PackedInt32Array()
var surfaces: Array[Dictionary] = []
var textures := {}
var pixels := 0
var map_limit := 4096
const Idle := preload("res://scripts/idle.gd")
var bones := []
var sjis: PackedByteArray

var files := preload("res://scripts/model_cache.gd").new()
func read(path: String, cache_root := "") -> Dictionary:
	data = files.open(path)
	if files.choices.size()>1 and not files.error: return {"choices":files.choices}
	return _parse(cache_root)

func select_model(name: String, cache_root: String) -> Dictionary:
	data = files.select_model(name)
	return _parse(cache_root)

func _parse(cache_root: String) -> Dictionary:
	if files.error: return {"error":files.error}
	if data.size() < 32: return {"error":"Invalid model data."}
	var magic := data.slice(0, 4).get_string_from_ascii()
	var pmx := magic == "PMX "
	if pmx:
		pos = 4
		var version := _float()
		if not (is_equal_approx(version, 2.0) or is_equal_approx(version, 2.1)) or _int(1) != 8:
			return {"error":"Expected a PMX 2.0 or 2.1 model."}
	elif magic.begins_with("Pmd"):
		pos = 283
		sjis = FileAccess.get_file_as_bytes("res://art/cp932.bin")
	else:
		return {"error":"Choose an unpacked PMX or PMD model."}
	var extra := 0
	if pmx:
		utf8 = _int(1) == 1
		extra = _int(1)
		vi = _int(1)
		ti = _int(1)
		mi = _int(1)
		bi = _int(1)
		morph_index = _int(1)
		rigid_index = _int(1)
		if extra > 4 or vi not in WIDTHS or ti not in WIDTHS or bi not in WIDTHS or mi not in WIDTHS or morph_index not in WIDTHS or rigid_index not in WIDTHS:
			return {"error":"Invalid PMX header."}
		for i in 4:
			_string()
	_read_vertices(pmx, extra)
	if not error:
		_read_faces(pmx)
	if not error:
		_read_rig(pmx)
	if error:
		return {"error":error}
	if pos<data.size():
		_read_blink(pmx)
		# Optional facial data must not prevent a valid display mesh loading.
		if error: blink_offsets.clear()
		error = ""
	var mesh := _build_mesh()
	if files.error: return {"error":files.error}
	if mesh.get_surface_count() == 0 or mesh.get_aabb().size.y < 0.0001:
		return {"error":"Model has no visible geometry."}
	var saved := files.store_model(data,cache_root)
	if not saved: return {"error":"Could not cache model. Check free storage."}
	return {"mesh":mesh, "warnings":warnings, "path":saved, "title":files.model.get_file().get_basename().replace("_"," ")}

func _int(size: int = 4, signed_value := false) -> int:
	var offset := pos
	pos += size
	if pos > data.size():
		error = "Truncated model data."
		return 0
	match size:
		1: return data.decode_s8(offset) if signed_value else data[offset]
		2: return data.decode_s16(offset) if signed_value else data.decode_u16(offset)
		_: return data.decode_s32(offset) if signed_value else data.decode_u32(offset)

func _float() -> float:
	pos += 4
	if pos > data.size():
		error = "Truncated model data."
		return 0
	var value := data.decode_float(pos-4)
	if not is_finite(value) or absf(value) > 1000000:
		error = "Invalid model coordinates."
		return 0
	return value

func _vector() -> Vector3:
	return Vector3(_float(), _float(), -_float())

func _string() -> String:
	var length := _int()
	if length > 1048576 or pos + length > data.size() or (not utf8 and length % 2):
		error = "Invalid PMX text field."
		return ""
	var bytes := data.slice(pos, pos + length)
	pos += length
	return bytes.get_string_from_utf8() if utf8 else bytes.get_string_from_utf16()

# PMD uses fixed-width, null-padded Japanese Windows text.
func _legacy(length: int) -> String:
	var stop := pos + length
	var result := ""
	while pos < stop and not error:
		var c := _int(1)
		if c == 0: break
		if c < 128:
			result += String.chr(c)
		elif c >= 161 and c <= 223:
			result += String.chr(c + 65216)
		elif pos < stop:
			var row := c - 129 if c < 160 else c - 224 + 31
			var col := _int(1) - 64
			var at := (row * 189 + col) * 2
			if at >= 0 and at + 2 <= sjis.size():
				result += String.chr(sjis.decode_u16(at))
	pos = stop
	return result

func _read_vertices(pmx: bool, extra: int):
	var count := _int()
	if count < 3 or count > MAX_VERTICES or pos + count * 32 > data.size():
		error = "Invalid or oversized vertex list."
		return
	joints.resize(count * 4)
	weights.resize(count * 4)
	for i in count:
		vertices.append(_vector())
		normals.append(_vector().normalized())
		uvs.append(Vector2(_float(), _float()))
		pos += extra * 16
		var kind := _int(1) if pmx else 1
		if kind > 4:
			error = "Unknown PMX vertex weighting."
			return
		var n: int = [1,2,4,2,4][kind]
		var base := i * 4
		for j in n:
			joints[base+j] = _int(bi, pmx)
		if n == 4:
			for j in 4: weights[base+j] = clampf(_float(), 0, 1)
		elif n == 2:
			weights[base] = clampf(_float() if pmx else _int(1) * 0.01, 0, 1)
			weights[base+1] = 1 - weights[base]
		else:
			weights[base] = 1
		if kind == 3: pos += 36
		pos += 4 if pmx else 1
		if error: return

func _read_faces(pmx: bool):
	var count := _int()
	if count < 3 or count % 3 or count > 3600000 or pos + vi * count > data.size():
		error = "Invalid or oversized triangle list."
		return
	for i in count:
		var idx := _int(vi)
		if idx >= vertices.size():
			error = "Invalid triangle index."
			return
		indices.append(idx)
	var names := PackedStringArray()
	if pmx:
		var files := _int()
		if files > 4096:
			error = "Too many texture files."
			return
		for i in files: names.append(_string())
	var materials := _int()
	if materials > 1024:
		error = "Too many materials."
		return
	var start := 0
	for i in materials:
		var label := ""
		if pmx:
			label = _string()+" "+_string()
		var diffuse := Color(_float(), _float(), _float(), _float())
		var texture := ""
		if pmx:
			pos += 49
			var id := _int(ti, true)
			if id >= 0 and id < names.size(): texture = names[id]
			pos += ti + 1
			var shared := _int(1)
			pos += 1 if shared else ti
			_string()
		else:
			pos += 30
		var length := _int()
		if not pmx:
			texture = _legacy(20).get_slice("*",0)
			if texture.get_extension().to_lower() in ["sph","spa"]: texture = ""
		if error or length % 3 or start + length > count:
			error = "Invalid material range."
			return
		if diffuse.a > 0.001 and length:
			surfaces.append({"start":start,"end":start+length,"color":diffuse,"file":texture,"label":label})
		start += length
	if start != count: error = "Incomplete material list."

# Map the standard MMD hierarchy and original weights to the preview rig.
# Models without these joints stay in their original pose.
func _read_rig(pmx: bool):
	var count := _int(4 if pmx else 2)
	if count > 65535:
		error = "Invalid bone count."
		return
	var names := {}
	var labels := PackedStringArray()
	var translations := PackedStringArray()
	var origins := PackedVector3Array()
	var parents := PackedInt32Array()
	var drivers := {}
	for i in count:
		if pmx:
			labels.append(_string().strip_edges())
			translations.append(_string().strip_edges())
			names[Idle.normalize_name(labels[i])] = i
			var alias := Idle.normalize_name(translations[i])
			if alias and not names.has(alias): names[alias] = i
			origins.append(_vector())
			parents.append(_int(bi,true))
			pos += 4
			var flags := _int(2)
			pos += bi if flags & 1 else 12
			if flags & 768:
				var source := _int(bi,true)
				var influence := _float()
				if flags & 256 and is_equal_approx(influence,1.0) and source >= 0 and source < count:
					drivers[i] = source
			if flags & 1024: pos += 12
			if flags & 2048: pos += 24
			if flags & 8192: pos += 4
			if flags & 32:
				pos += bi + 8
				var links := _int()
				if links > 4096:
					error = "Invalid IK chain."
					return
				for link in links:
					pos += bi
					if _int(1): pos += 24
		else:
			labels.append(_legacy(20).strip_edges())
			translations.append("")
			names[Idle.normalize_name(labels[i])] = i
			parents.append(_int(2))
			pos += 5
			origins.append(_vector())
		if error or pos > data.size():
			error = "Incomplete bone data."
			return
	bones = Idle.rig(names, origins, parents, joints, weights, drivers, labels, translations)

func _read_blink(pmx: bool):
	var base := PackedInt32Array()
	if not pmx:
		var chains := _int(2)
		for chain in chains:
			pos += 4
			var links := _int(1)
			pos += 6+links*2
	var sizes := [morph_index+4,vi+12,bi+28,vi+16,vi+16,vi+16,vi+16,vi+16,mi+113,morph_index+4,rigid_index+25]
	var count := _int(4 if pmx else 2)
	var partial := {}
	for i in mini(count,4096):
		var label := Idle.normalize_name(_string() if pmx else _legacy(20))
		var alias := Idle.normalize_name(_string()) if pmx else ""
		var kind := 1
		if pmx:
			pos += 1
			kind = _int(1)
		var entries := _int()
		var is_base := not pmx and _int(1)==0
		if error or kind>=sizes.size(): return
		var stride: int = sizes[kind] if pmx else 16
		if pos+entries*stride>data.size(): return
		var both := false
		var single := false
		for key in [label,alias]:
			if key in ["まばたき","瞬き","blink","eyeclose","eyesclose","eyesclosed","eyeblink","目閉じ"]: both = true
			if key in ["blinkl","blinkr","eyeblinkleft","eyeblinkright","まばたき左","まばたき右"]: single = true
		if kind!=1 or (not both and not single and not is_base) or entries>vertices.size():
			pos += entries*stride
			continue
		for j in entries:
			var idx := _int(vi if pmx else 4)
			if is_base:
				base.append(idx)
				pos += 12
				continue
			var delta := _vector()
			if not pmx: idx = base[idx] if idx<base.size() else -1
			if idx<0 or idx>=vertices.size(): continue
			if both: blink_offsets[idx] = delta
			else: partial[idx] = delta
		if not blink_offsets.is_empty(): return
	blink_offsets = partial

func _texture(name: String) -> Texture2D:
	if name.is_empty(): return null
	var path := name.replace("\\","/").simplify_path()
	if textures.has(path): return textures[path]
	textures[path] = null
	var ext := path.get_extension().to_lower()
	if ext in ["png","jpg","jpeg","bmp","tga","webp"]:
		var bytes := files.texture(path)
		var image := Image.new()
		var status := ERR_FILE_UNRECOGNIZED
		if bytes.size():
			match ext:
				"png": status = image.load_png_from_buffer(bytes)
				"jpg","jpeg": status = image.load_jpg_from_buffer(bytes)
				"bmp": status = image.load_bmp_from_buffer(bytes)
				"tga": status = image.load_tga_from_buffer(bytes)
				"webp": status = image.load_webp_from_buffer(bytes)
		if status == OK and not image.is_empty():
			var size := image.get_size()
			if maxi(size.x,size.y)>map_limit:
				var scale := float(map_limit)/maxi(size.x,size.y)
				image.resize(maxi(1,roundi(size.x*scale)),maxi(1,roundi(size.y*scale)),Image.INTERPOLATE_BILINEAR)
			pixels += image.get_width() * image.get_height()
			image.generate_mipmaps()
			textures[path] = ImageTexture.create_from_image(image)
			return textures[path]
	warnings.append(name)
	return null

# PMD lacks labels, and PMX editors often give a split face a placeholder
# name. In either case check the texture and the geometry together.
func _face_projection(surface: Dictionary, points: PackedVector3Array) -> PackedVector2Array:
	var uv := PackedVector2Array()
	var label: String = surface.label.to_lower().strip_edges()
	var file: String = surface.file.replace("\\","/").get_file().get_basename().to_lower()
	var unnamed := not label or label.begins_with("新規材質") or label.begins_with("material")
	var hint := file if unnamed else label
	for word in ["eye","brow","lash","mouth","tongue","hair","mask","shadow","blush","teeth","瞳","目","眉","髪","口","睫","頬","影","舌","眼"]:
		if word in hint: return uv
	var skin := false
	for word in ["face","head","顔","頭","脸","臉","かお","フェイス"]:
		if word in hint: skin = true
	if not skin or points.size()<24: return uv
	var bounds := AABB(points[0],Vector3.ZERO)
	for p in points: bounds = bounds.expand(p)
	var width := bounds.size.x
	if width<0.0001 or bounds.size.y<width*0.68 or bounds.size.y>width*1.85 or bounds.size.z<width*0.22: return uv
	for bone in bones:
		if bone.name=="Head":
			if bounds.get_center().distance_to(bone.origin)>width*0.85: return uv
			break
	# Map the bind pose onto a symmetric face plane. The UVs stay attached
	# through skinning and blinking, independent of the diffuse atlas layout.
	var centre := Vector2(bounds.get_center().x,bounds.position.y+width*0.53)
	for p in points: uv.append((Vector2(p.x,p.y)-centre)*(2.0/width))
	return uv

func _build_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var straps := preload("res://scripts/strap_fit.gd").new(bones,vertices)
	# Allocate a share to every distinct diffuse map before decoding the
	# first one. Keep the original files in the portable cache at full quality.
	var paths := {}
	var body_tint := 0.
	for surface in surfaces:
		if surface.label.strip_edges().to_lower() in ["body","体","身体","肌"]:
			var c: Color = surface.color
			if is_equal_approx(c.r,c.g) and is_equal_approx(c.g,c.b): body_tint = c.r
		if surface.file: paths[surface.file.replace("\\","/").simplify_path()] = true
	var mobile := OS.has_feature("mobile")
	var budget := MAX_PIXELS/2 if mobile else MAX_PIXELS
	map_limit = mini(2048 if mobile else 4096,floori(sqrt(float(budget)/maxi(1,paths.size()))/64)*64)
	var face_surfaces := PackedInt32Array()
	var hair_surfaces := PackedInt32Array()
	var features := PackedInt32Array()
	if blink_offsets:
		mesh.add_blend_shape("Blink")
		mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for surface in surfaces:
		var points := PackedVector3Array()
		var directions := PackedVector3Array()
		var coords := PackedVector2Array()
		var faces := PackedInt32Array()
		var skin_indices := PackedInt32Array()
		var skin_weights := PackedFloat32Array()
		var lookup := {}
		var offsets := PackedVector3Array()
		for j in range(surface.start, surface.end):
			var id := indices[j]
			if not lookup.has(id):
				lookup[id] = points.size()
				points.append(vertices[id])
				if blink_offsets: offsets.append(vertices[id]+blink_offsets.get(id,Vector3.ZERO))
				directions.append(normals[id])
				coords.append(uvs[id])
				if bones:
					for k in range(4*id,4*id+4):
						skin_indices.append(joints[k])
						skin_weights.append(weights[k])
			faces.append(lookup[id])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = directions
		arrays[Mesh.ARRAY_TEX_UV] = coords
		var projection := _face_projection(surface,points)
		if projection:
			arrays[Mesh.ARRAY_TEX_UV2] = projection
			face_surfaces.append(mesh.get_surface_count())
			features.append(mesh.get_surface_count())
		else:
			var label := (str(surface.label)+" "+str(surface.file).replace("\\","/").get_file()).to_lower()
			for word in ["hair","bangs","braid","ponytail","髪","前髮","髮","头发","发丝","ヘア"]:
				if word in label:
					hair_surfaces.append(mesh.get_surface_count())
					break
			for word in ["eye","lash","brow","mouth","瞳","眉","目","睫","眼"]:
				if word in label:
					features.append(mesh.get_surface_count())
					break
		arrays[Mesh.ARRAY_INDEX] = faces
		if bones:
			straps.fit(mesh.get_surface_count(),points,faces,skin_indices,skin_weights)
			arrays[Mesh.ARRAY_BONES] = skin_indices
			arrays[Mesh.ARRAY_WEIGHTS] = skin_weights
		var shapes: Array[Array] = []
		if blink_offsets:
			var shape := []
			shape.resize(Mesh.ARRAY_MAX)
			shape[Mesh.ARRAY_VERTEX] = offsets
			shape[Mesh.ARRAY_NORMAL] = directions
			shapes.append(shape)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,shapes)
		var material := ShaderMaterial.new()
		material.shader = preload("res://art/operator.gdshader")
		if projection: material.set_shader_parameter("mmd_face",true)
		var tint: Color = surface.color
		# Some combined PMX exports mix the editor's gray 0.8 multiplier
		# on the face with untinted body maps. Keep intentional colored tints.
		if projection and is_equal_approx(body_tint,1.) and tint.is_equal_approx(Color(.8,.8,.8,1)):
			tint = Color(.98,.87,.88,1.)
		material.set_shader_parameter("tint",tint)
		material.set_shader_parameter("diffuse",_texture(surface.file))
		mesh.surface_set_material(mesh.get_surface_count()-1,material)
	if straps.pivots:
		mesh.set_meta("strap_pivots",straps.pivots)
		mesh.set_meta("original_skin",straps.original)
	if bones:
		mesh.set_meta("rig",bones)
		# Sample the garment near the palm in bind space. Using the outer
		# decile avoids fitting the wrist to a single stray vertex.
		for b in bones:
			if b.name!="RightThigh": continue
			var h := mesh.get_aabb().size.y
			if h<.0001: break
			var widths := PackedFloat32Array()
			for v in vertices:
				var d: Vector3 = (v-b.origin)/h
				if d.x<-.01 and d.x>-.12 and absf(d.y-.05)<.014 and absf(d.z)<.032:
					widths.append(-d.x)
			if widths.size()>=12:
				widths.sort()
				mesh.set_meta("hip_width",clampf(widths[int(.9*widths.size())]+.016,.048,.101))
			break
	if face_surfaces: mesh.set_meta("face_surfaces",face_surfaces)
	if hair_surfaces and face_surfaces:
		mesh.set_meta("hair_surfaces",hair_surfaces)
		mesh.set_meta("face_features",features)
	return mesh



