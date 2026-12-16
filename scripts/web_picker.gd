extends RefCounted
## Browser file inputs supply bytes instead of a path. Keep the source in
## the in-memory filesystem until the reader finishes choosing a variant.
signal selected(path: String)
signal failed(message: String)

const Cache := preload("res://scripts/model_cache.gd")
var input
var reader
var change_callback
var load_callback
var error_callback
var path := ""

func open():
	if reader: return
	if not input:
		input = JavaScriptBridge.get_interface("document").createElement("input")
		input.type = "file"
		input.accept = ".zip,.rar,.pmx,.pmd"
		change_callback = JavaScriptBridge.create_callback(_changed)
		load_callback = JavaScriptBridge.create_callback(_loaded)
		error_callback = JavaScriptBridge.create_callback(_failed)
		input.onchange = change_callback
	input.value = ""
	input.click()

func _changed(_args):
	if not input.files.length: return
	var file = input.files.item(0)
	if file.size > Cache.MAX_TOTAL:
		failed.emit("Package exceeds 384 MiB.")
		return
	var filename := str(file.name).get_file().validate_filename()
	if filename.get_extension().to_lower() not in ["zip","rar","pmx","pmd"]:
		failed.emit("Choose a PMX, PMD, ZIP or RAR file.")
		return
	path = OS.get_temp_dir().path_join(filename)
	reader = JavaScriptBridge.create_object("FileReader")
	reader.onload = load_callback
	reader.onerror = error_callback
	reader.readAsArrayBuffer(file)

func _loaded(_args):
	var bytes := JavaScriptBridge.js_buffer_to_packed_byte_array(reader.result)
	var stream := FileAccess.open(path,FileAccess.WRITE)
	if not stream or not stream.store_buffer(bytes):
		_failed([])
		return
	stream.close()
	reader = null
	selected.emit(path)

func _failed(_args):
	clear()
	failed.emit("Could not read the selected file.")

func clear():
	reader = null
	if path and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	path = ""
