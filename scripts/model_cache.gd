extends RefCounted
## A portable model consists of the original PMX/PMD and its referenced
## diffuse textures. User-supplied archive paths never become disk paths.
const MAX_FILE := 128 * 1024 * 1024
const MAX_TOTAL := 384 * 1024 * 1024
var source := ""
var model := ""
var folder := ""
var archive: ZIPReader
const Rar := preload("res://scripts/rar_reader.gd")
var rar: Rar
var choices := PackedStringArray()
var entries := {}
var payload := {}
var error := ""
var total := 0

func open(path: String) -> PackedByteArray:
	source = path
	var file := FileAccess.open(path,FileAccess.READ)
	if not file:
		error = "Model missing or inaccessible. Select the file again."
		return []
	var size := file.get_length()
	if size < 32 or size > MAX_TOTAL:
		error = "Invalid or oversized model package."
		return []
	var magic := file.get_32()
	if magic==0x21726152:
		rar = Rar.new()
		rar.open(file)
		if rar.error:
			error = rar.error
			return []
		return _index(rar.names)
	if magic==0x04034b50:
		if not _bounded_zip(file):
			error = "Choose a standard ZIP under 384 MB unpacked, without encryption."
			return []
		archive = ZIPReader.new()
		if archive.open(path) != OK:
			error = "Could not open the ZIP file."
			return []
		return _index(archive.get_files())
	model = source.get_file().uri_decode().get_file()
	folder = path.get_base_dir()
	if size > MAX_FILE:
		error = "Model exceeds 128 MB."
		return []
	file.seek(0)
	return file.get_buffer(size)

func _index(items: PackedStringArray) -> PackedByteArray:
	for item in items:
		var name := item.replace("\\","/").trim_prefix("./")
		if name.begins_with("__MACOSX/") or name.ends_with("/"): continue
		if name.is_absolute_path() or ":" in name or ".." in name.split("/") or name.length()>1024: continue
		name = name.simplify_path()
		var key := name.to_lower()
		if entries.has(key):
			error = "Duplicate archive path. Give each file a unique name."
			return []
		entries[key] = item
		if name.get_extension().to_lower() in ["pmx","pmd"]: choices.append(name)
	choices.sort()
	if choices.is_empty(): error = "No PMX or PMD found inside this archive."
	if choices.size()!=1: return []
	return select_model(choices[0])

func select_model(name: String) -> PackedByteArray:
	if name not in choices:
		error = "Selected model is unavailable."
		return []
	model = name
	folder = model.get_base_dir()
	return _entry(entries[model.to_lower()])

func _entry(name: String) -> PackedByteArray:
	if rar:
		var bytes := rar.read_file(name)
		if rar.error: error = rar.error
		return bytes
	return archive.read_file(name)

# Check central-directory sizes before ZIPReader allocates entry buffers.
func _bounded_zip(file: FileAccess) -> bool:
	var length := file.get_length()
	file.seek(maxi(length-65557,0))
	var tail := file.get_buffer(length-file.get_position())
	for i in range(tail.size()-22,-1,-1):
		if tail.decode_u32(i) != 0x06054b50: continue
		var count := tail.decode_u16(i+10)
		var position := tail.decode_u32(i+16)
		if count > 4096 or position >= length: return false
		var expanded := 0
		for index in count:
			if position+46 > length: return false
			file.seek(position)
			var header := file.get_buffer(46)
			if header.size()!=46 or header.decode_u32(0)!=0x02014b50 or header.decode_u16(8)&1: return false
			var size := header.decode_u32(24)
			expanded += size
			if size > MAX_FILE or expanded > MAX_TOTAL: return false
			position += 46 + header.decode_u16(28) + header.decode_u16(30) + header.decode_u16(32)
		return position == length-tail.size()+i
	return false

func texture(path: String) -> PackedByteArray:
	if path.is_absolute_path() or ":" in path or path.length() > 1024: return []
	var bytes := PackedByteArray()
	if archive or rar:
		# Variants often share ../Texture. Resolve within the archive only and
		# preserve that layout in the cache so PMX references still work.
		path = folder.path_join(path).simplify_path() if folder else path
		if ".." in path.split("/") or path.length()>1024: return []
		var key := path.to_lower()
		if entries.has(key):
			path = entries[key].replace("\\","/").simplify_path()
			if payload.has(path): return payload[path]
			bytes = _entry(entries[key])
	else:
		if ".." in path.split("/"): return []
		var local := folder
		for part in path.split("/"):
			var dir := DirAccess.open(local)
			if not dir or dir.is_link(part): return []
			local = local.path_join(part)
		var file := FileAccess.open(local,FileAccess.READ)
		if file and file.get_length() <= MAX_FILE and total+file.get_length() <= MAX_TOTAL:
			bytes = file.get_buffer(file.get_length())
	if not bytes.is_empty():
		total += bytes.size()
		payload[path] = bytes
	return bytes

func store_model(data: PackedByteArray, cache_root: String) -> String:
	if not cache_root or source.begins_with(cache_root+"/"): return source
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_root)) != OK: return ""
	var key := (source+"|"+model).sha256_text()
	var path := cache_root.path_join(key+".zip")
	var writer := ZIPPacker.new()
	if writer.open(path+".tmp",ZIPPacker.APPEND_CREATE) != OK: return ""
	var entry := "model.pmx" if data[0]==80 and data[1]==77 else "model.pmd"
	if (archive or rar) and folder: entry = folder.path_join(entry)
	payload[entry] = data
	var success := true
	for name in payload:
		if writer.start_file(name) != OK or writer.write_file(payload[name]) != OK or writer.close_file() != OK:
			success = false
			break
	if writer.close() != OK: success = false
	var dest := ProjectSettings.globalize_path(path)
	if success and DirAccess.rename_absolute(dest+".tmp",dest) == OK: return path
	DirAccess.remove_absolute(dest+".tmp")
	return ""
