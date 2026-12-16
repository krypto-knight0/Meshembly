extends RefCounted

# Stable save IDs. The first operator is also the fallback for retired IDs.
const DEFAULT_ID := "vesper"
const NAMES := ["Vesper","Selene","Tempo","Aster","Delta","Gale"]
const IDS := [DEFAULT_ID,"selene","tempo","aster","delta","gale"]
const COUNT := 6

static func model(index: int) -> ArrayMesh:
	var path: String = "res://art/operators/"+IDS[index]+".res"
	if not ResourceLoader.exists(path): return null
	var mesh := load(path) as ArrayMesh
	if not mesh or mesh.get_surface_count()==0: return null
	if not mesh.surface_get_material(0):
		var atlas := Image.new()
		if atlas.load_webp_from_buffer(mesh.get_meta("atlas"))!=OK: return null
		atlas.generate_mipmaps()
		var material := ShaderMaterial.new()
		material.shader = preload("res://art/uniform.gdshader")
		material.set_shader_parameter("tailored",mesh.has_meta("tailored"))
		material.set_shader_parameter("selene",IDS[index]=="selene")
		material.set_shader_parameter("delta",IDS[index]=="delta")
		material.set_shader_parameter("gale",IDS[index]=="gale")
		material.set_shader_parameter("field_suit",IDS[index] in ["aster","gale","tempo"])
		material.set_shader_parameter("atlas",ImageTexture.create_from_image(atlas))
		mesh.surface_set_material(0,material)
	return mesh
