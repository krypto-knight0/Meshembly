extends RefCounted
## Optional single-bone skinning for individual accessory pieces. The selected
## bones retain all of their animation and secondary motion. Only blends change.
const Straps := preload("res://scripts/strap_fit.gd")
const STRIDE := 16 # MMD surfaces use four uint16 indices and four unorm16 weights.
var enabled := {}
var counts := {}
var cache := {}

func _read(mesh: ArrayMesh,surface: int,sim) -> Dictionary:
	var arrays := mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var skin: PackedByteArray = RenderingServer.mesh_get_surface(mesh.get_rid(),surface).skin_data
	if skin.size()!=points.size()*STRIDE: return {}
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var pieces := []
	for part in Straps.parts(points,arrays[Mesh.ARRAY_INDEX],sim.height,8192):
		var influence := {}
		var fitted := false
		for v in part.vertices:
			for j in range(v*4,v*4+4):
				if weights[j]<=0.: continue
				var id := joints[j]
				if id>=sim.data.size():
					fitted = true # Keep the automatic leg fit.
					break
				influence[id] = influence.get(id,0.)+weights[j]
			if fitted: break
		if fitted or influence.is_empty(): continue
		var primary: int = influence.keys()[0]
		for id in influence:
			if influence[id]>influence[primary]: primary = id
		pieces.append({"vertices":part.vertices,"weights":influence,"primary":primary,"owner":-1})
	return {"skin":skin,"pieces":pieces}

func _apply(mesh: ArrayMesh,surface: int,selected: Dictionary):
	var entry: Dictionary = cache[surface]
	if not entry: return
	var bytes: PackedByteArray = entry.skin.duplicate()
	var changed := false
	for part in entry.pieces:
		var owner := -1
		var total := 0.
		for id in part.weights:
			if not selected.has(id): continue
			total += part.weights[id]
			if owner<0 or part.weights[id]>part.weights[owner]: owner = id
		# A trace of weight at a seam must not lock the neighboring outfit.
		if owner!=part.primary and total<part.vertices.size()*.49999: owner = -1
		if owner!=part.owner: changed = true
		part.owner = owner
		if owner<0: continue
		for v in part.vertices:
			bytes.encode_u64(v*STRIDE,owner)
			bytes.encode_u64(v*STRIDE+8,65535)
	if changed: mesh.surface_update_skin_region(surface,0,bytes)

func configure(stage,keys: Dictionary):
	var mesh: ArrayMesh = stage.actor_mesh.mesh
	var sim = stage.secondary
	var selected := {}
	var next := {}
	for i in range(1,sim.data.size()):
		var key: String = sim.data[i].key
		if keys.has(key):
			selected[i] = key
			next[key] = true
	if next==enabled: return
	if stage.surface_offsets.is_empty(): stage._index_vertices()
	# Load topology only for materials actually touched by the edit.
	var touched := {}
	for key in stage.vertex_groups:
		if enabled.has(key)==next.has(key): continue
		var group: PackedInt32Array = stage.vertex_groups[key]
		var at := 0
		while at<group.size():
			var s: int = stage.surface_offsets.bsearch(group[at],false)-1
			touched[s] = true
			if s+1==stage.surface_offsets.size(): break
			at = group.bsearch(stage.surface_offsets[s+1])
	enabled = next
	for s in touched:
		if not cache.has(s): cache[s] = _read(mesh,s,sim)
		_apply(mesh,s,selected)
	counts.clear()
	for entry in cache.values():
		if not entry: continue
		for part in entry.pieces:
			if part.owner<0: continue
			var key: String = selected[part.owner]
			counts[key] = counts.get(key,0)+1

# Retain topology across toggles while the same character is on display.
func release(mesh: ArrayMesh):
	if enabled:
		for s in cache:
			var entry: Dictionary = cache[s]
			if entry: mesh.surface_update_skin_region(s,0,entry.skin)
	cache.clear()
	counts.clear()
	enabled = {}
