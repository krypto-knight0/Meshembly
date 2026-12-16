extends RefCounted
## A wrap with repeated solid trims needs different skinning from a skirt.
## Inspect only compact, cloth-weighted materials around the upper legs.
## Private thigh-space pivots leave the imported rig and editable IDs intact.
var pivots := []
var original := {}
var thighs := []
var hips := -1
var rig: Array
var height: float

func _init(bones: Array, vertices: PackedVector3Array):
	rig = bones
	for i in bones.size():
		if bones[i].name=="Hips": hips = i
		if bones[i].name in ["LeftThigh","RightThigh"]: thighs.append(i)
	if hips<0 or thighs.is_empty(): return
	var lo := vertices[0].y
	var hi := lo
	for v in vertices:
		lo = minf(lo,v.y)
		hi = maxf(hi,v.y)
	height = hi-lo

static func _root(parent: PackedInt32Array,i: int) -> int:
	while parent[i]!=i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i

# Weld UV seams for connectivity only. The render mesh keeps every UV split.
static func parts(points: PackedVector3Array,faces: PackedInt32Array,scale_height: float,limit := 1024) -> Array:
	var parent := PackedInt32Array()
	parent.resize(points.size())
	var seams := {}
	for i in points.size():
		var key := Vector3i((points[i]*(1e6/scale_height)).round())
		if not seams.has(key): seams[key] = i
		parent[i] = seams[key]
	for i in range(0,faces.size(),3):
		var a := _root(parent,faces[i])
		parent[_root(parent,faces[i+1])] = a
		parent[_root(parent,faces[i+2])] = a
	var groups := {}
	for i in points.size():
		var id := _root(parent,i)
		if not groups.has(id):
			if groups.size()>=limit: return []
			groups[id] = {"vertices":PackedInt32Array(),"box":AABB(points[i],Vector3.ZERO)}
		var g: Dictionary = groups[id]
		g.vertices.append(i)
		g.box = g.box.expand(points[i])
	return groups.values()

func fit(surface: int,points: PackedVector3Array,faces: PackedInt32Array,joints: PackedInt32Array,weights: PackedFloat32Array):
	if height<.0001 or points.size()<120 or points.size()>120000: return
	var hip_y: float = rig[thighs[0]].origin.y
	var lower := 0
	for i in points.size():
		var d := (points[i].y-hip_y)/height
		if d>.145 or d<-.315: return
		if d<-.055:
			for j in range(i*4,i*4+4):
				if weights[j]>.05 and rig[joints[j]].get("kind","")=="cloth":
					lower += 1
					break
	if lower<points.size()*.12: return
	var components := parts(points,faces,height)
	for leg in thighs:
		var socket: Vector3 = rig[leg].origin
		var side := signf(socket.x)
		var groups := {}
		var strip := false
		var candidates := []
		for part in components:
			var box: AABB = part.box
			var center := box.get_center()
			if side*center.x<=height*.012 or box.position.x*box.end.x<0.: continue
			var delta := (center-socket)/height
			if absf(delta.x)>.11 or absf(delta.z)>.135: continue
			candidates.append(part)
			if box.size.y>.095*height and box.size.z>.072*height and box.end.y>hip_y-.03*height:
				strip = true
			var n: int = part.vertices.size()
			if n<16 or delta.y>-.01 or delta.y<-.235: continue
			if box.size.length()>.085*height or box.size.length()<.012*height: continue
			if not groups.has(n): groups[n] = []
			groups[n].append(part)
		if not strip: continue
		# A row must curve around one thigh, with at least four matching
		# islands. Reject flat trims, isolated buckles and full skirts.
		var anchors := []
		var largest := 0
		for n in groups:
			var row: Array = groups[n]
			if n<=largest or row.size()<4 or row.size()>48: continue
			var extent := AABB(row[0].box.get_center(),Vector3.ZERO)
			for p in row: extent = extent.expand(p.box.get_center())
			if extent.size.z<height*.072 or extent.size.x<height*.018: continue
			anchors = row
			largest = n
		if anchors.is_empty() or rig.size()+pivots.size()+anchors.size()>65535: continue
		if not original.has(surface):
			original[surface] = [joints.duplicate(),weights.duplicate()]
		_bind(points,joints,weights,leg,anchors,candidates)

func _bind(points: PackedVector3Array,joints: PackedInt32Array,weights: PackedFloat32Array,leg: int,anchors: Array,parts: Array):
	var socket: Vector3 = rig[leg].origin
	var base := rig.size()+pivots.size()
	var centers := PackedVector3Array()
	for a in anchors:
		var center: Vector3 = a.box.get_center()
		centers.append(center)
		var influence := {}
		for v in a.vertices:
			for j in range(v*4,v*4+4):
				if weights[j]>0.:
					var key := joints[j]
					influence[key] = influence.get(key,0.)+weights[j]/a.vertices.size()
		var radial := Vector3(center.x-socket.x,0,center.z-socket.z).normalized()
		pivots.append({"leg":leg,"influence":influence,"radial":radial,"center":center})
	for p in parts:
		var box: AABB = p.box
		var middle := box.get_center()
		var solid := box.size.length()<height*.088
		var closest := _pair(middle,centers)
		var near := int(closest.x)
		if solid and centers[near].distance_to(middle)<height*.021:
			# All vertices of a detail (including separate trim islands)
			# receive exactly one transform. Its dimensions cannot change.
			for v in p.vertices: _assign(joints,weights,v,base+near,0,0.,0,0.)
		else:
			for v in p.vertices:
				var pos: Vector3 = points[v] if not solid else middle
				var attach := smoothstep(-.032,.041,(pos.y-socket.y)/height)
				var pair := _pair(pos,centers) if not solid else closest
				_assign(joints,weights,v,base+int(pair.x),base+int(pair.y),pair.z*(1.-attach),hips,attach)

static func _assign(j: PackedInt32Array,w: PackedFloat32Array,v: int,a: int,b: int,wb: float,c: int,wc: float):
	var i := v*4
	j[i] = a
	j[i+1] = b
	j[i+2] = c
	j[i+3] = 0
	w[i] = 1.-wb-wc
	w[i+1] = wb
	w[i+2] = wc
	w[i+3] = 0.

static func _pair(p: Vector3,centers: PackedVector3Array) -> Vector3:
	var a := 0
	var b := 0
	var d1 := INF
	var d2 := INF
	for i in centers.size():
		var d := p.distance_squared_to(centers[i])
		if d<d1:
			b = a
			d2 = d1
			a = i
			d1 = d
		elif d<d2:
			b = i
			d2 = d
	var span := centers[b]-centers[a]
	var t := clampf((p-centers[a]).dot(span)/maxf(1e-12,span.length_squared()),0.,1.)
	return Vector3(a,b,t)

static func follow(sim,dt: float):
	var rig: Skeleton3D = sim.rig
	for index in sim.strap_pivots.size():
		var p: Dictionary = sim.strap_pivots[index]
		var inverse := rig.get_bone_global_pose(p.leg).affine_inverse()
		var offset := Vector3.ZERO
		var cloth := 0.
		for i in p.influence:
			if not sim.data[i].get("kind",""): continue
			var local := inverse*rig.get_bone_global_pose(i).origin
			var bind: Vector3 = sim.data[i].origin-sim.data[p.leg].origin
			offset += (local-bind)*float(p.influence[i])
			cloth += p.influence[i]
		# Allow fabric to slip along the leg but limit inward travel. Large
		# thigh rotations are already carried by the pivot's parent.
		var normal: Vector3 = p.radial
		var h: float = sim.height
		var gap: float = h*(.005+.038*(sim.cloth_settings.y-1.))*cloth
		var slide := (offset.slide(normal)*.26).limit_length(.009*h*cloth)
		var goal: Vector3 = slide+normal*(gap+clampf(offset.dot(normal)*.22,-.002*h,.006*h)*cloth)
		var id: int = sim.data.size()+index
		var t := 1.-exp(-24.*dt) if sim.initialized else 1.
		rig.set_bone_pose_position(id,rig.get_bone_pose_position(id).lerp(goal,t))
