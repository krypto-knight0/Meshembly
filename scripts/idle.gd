extends RefCounted
const Secondary := preload("res://scripts/secondary.gd")
const Fingers := preload("res://scripts/fingers.gd")
const ACTIONS := ["Relaxed","At ease","Crouch","Lean","Easy walk","Brisk walk","Run","Sprint","Sneak","Cover","Lookout","On comms"]
const PAGES := [[0,1,3,10,11,2],[4,5,6,7,8,9]]
const PAGE_NAMES := ["POSES","MOVEMENT"]
const ALIASES := {
	"Hips":["下半身","hips","lowerbody","pelvis"],
	"LeftThigh":["左足","leftleg","leftupleg","thighl","legl"],
	"LeftShin":["左ひざ","左膝","leftknee","leftlowerleg","kneel","calfl"],
	"LeftFoot":["左足首","leftankle","leftfoot","footl","anklel"],
	"RightThigh":["右足","rightleg","rightupleg","thighr","legr"],
	"RightShin":["右ひざ","右膝","rightknee","rightlowerleg","kneer","calfr"],
	"RightFoot":["右足首","rightankle","rightfoot","footr","ankler"],
	"Spine02":["上半身","upperbody","spine","spine01"],
	"Spine01":["上半身2","上半身２","upperbody2","spine1","spine02","chest"],
	"Spine":["上半身3","上半身３","upperbody3","spine2","spine03","upperchest"],
	"LeftShoulder":["左肩","leftshoulder","shoulderl","claviclel"],
	"LeftArm":["左腕","leftarm","leftupperarm","arml","upperarml"],
	"LeftForeArm":["左ひじ","左肘","leftforearm","leftelbow","elbowl","lowerarml"],
	"LeftHand":["左手首","lefthand","leftwrist","wristl","handl"],
	"RightShoulder":["右肩","rightshoulder","shoulderr","clavicler"],
	"RightArm":["右腕","rightarm","rightupperarm","armr","upperarmr"],
	"RightForeArm":["右ひじ","右肘","rightforearm","rightelbow","elbowr","lowerarmr"],
	"RightHand":["右手首","righthand","rightwrist","wristr","handr"],
	"neck":["首","neck","neck01"],"Head":["頭","head"]
}

static func normalize_name(value: String) -> String:
	return value.to_lower().trim_prefix("mixamorig:").replace(" ","").replace("_","").replace(".","").replace("-","")

static func rig(names: Dictionary, origins: PackedVector3Array, parents: PackedInt32Array, joints: PackedInt32Array, weights: PackedFloat32Array, drivers: Dictionary = {}, labels := PackedStringArray(), translations := PackedStringArray()) -> Array:
	var ids := {}
	var by_bone := {}
	var copies := {}
	for label in ALIASES:
		var aliases: Array = ALIASES[label].duplicate()
		# Semi-standard MMD rigs often put all leg weights on a parallel
		# deform chain. Keep the controls and D bones on the same palette.
		if label.ends_with("Thigh") or label.ends_with("Shin") or label.ends_with("Foot"):
			for base in ALIASES[label]:
				aliases.append(base+"d")
				aliases.append(base+"Ｄ")
		for alias in aliases:
			if names.has(alias) and not by_bone.has(names[alias]):
				if not ids.has(label):
					ids[label] = names[alias]
					by_bone[names[alias]] = label
				elif alias not in ALIASES[label]:
					copies[names[alias]] = ids[label]
	if not ids.has("Head") or not (ids.has("Spine02") or ids.has("Spine01")):
		if labels.is_empty(): return []
		ids.clear()
	var bones := [{"name":"Anchor","origin":Vector3.ZERO,"parent":-1,"stance":Quaternion.IDENTITY}]
	var remap := {}
	for label in ids:
		var id: int = ids[label]
		var parent := parents[id]
		var base := 0
		for depth in 64:
			if parent < 0 or parent >= parents.size(): break
			if remap.has(parent):
				base = remap[parent]
				break
			parent = parents[parent]
		if base == 0 and label.begins_with("Spine") and ids.has("Hips"): base = remap[ids.Hips]
		var stance: Quaternion = bones[base].stance
		if label in ["LeftArm","RightArm"]:
			var elbow: String = label.replace("Arm","ForeArm")
			if ids.has(elbow):
				var axis := origins[ids[elbow]] - origins[id]
				var angle := clampf(deg_to_rad(73) - atan2(-axis.y,absf(axis.x)),0,1.35)
				stance = Quaternion(Vector3.BACK,-signf(axis.x)*angle)
		remap[id] = bones.size()
		bones.append({"name":label,"parent":base,"origin":origins[id],"stance":stance})
	# Resolve exact rotation copies before walking the hierarchy so that
	# accessories and toe bones attached to a deform bone follow it as well.
	for id in copies:
		if not remap.has(copies[id]): continue
		remap[id] = remap[copies[id]]
	for id in drivers:
		if remap.has(id): continue
		var source: int = drivers[id]
		for depth in 64:
			if remap.has(source):
				remap[id] = remap[source]
				break
			if not drivers.has(source): break
			source = drivers[source]
	Fingers.retain(bones,remap,names,origins,parents,ids)
	var animated := bones.size()
	var primary := ids.values()
	for id in remap:
		var index: int = remap[id]
		if id in primary or bones[index].has("digit"): bones[index].source = id
	Secondary.retain(bones,remap,names,origins,parents,joints,weights)
	if labels:
		_expand(bones,animated,remap,origins,parents,labels,translations)
	var palette := PackedInt32Array()
	palette.resize(parents.size())
	for i in parents.size():
		var id := i
		for depth in 64:
			if id < 0 or id >= parents.size(): break
			if remap.has(id):
				palette[i] = remap[id]
				break
			id = parents[id]
	var moving := false
	for base in range(0,joints.size(),4):
		var total := 0.0
		for j in range(base,base+4):
			var id := joints[j]
			joints[j] = palette[id] if id >= 0 and id < palette.size() else 0
			total += weights[j]
			if joints[j] > 0 and weights[j] > 0: moving = true
		if total < 0.00001:
			joints[base] = 0
			weights[base] = 1
		else:
			for j in range(base,base+4): weights[j] /= total
	return bones if moving else []

# Give each source bone a stable identity, even when its name repeats. Keep
# the existing animation order, then add other joints parent before child.
# Rotation copies get a separate bind pivot under their animation driver.
static func _expand(bones: Array, animated: int, remap: Dictionary, origins: PackedVector3Array, parents: PackedInt32Array, labels: PackedStringArray, translations: PackedStringArray):
	var automatic := {}
	var copies := {}
	for id in remap:
		var index: int = remap[id]
		if index>=animated: automatic[id] = bones[index].kind
		elif bones[index].source!=id: copies[id] = index
	bones.resize(animated)
	remap.clear()
	for i in range(1,animated):
		remap[bones[i].source] = i
	for id in parents.size():
		if remap.has(id): continue
		var path := []
		var at := id
		var parent := 0
		for depth in 128:
			if at<0 or at>=parents.size() or at in path: break
			if remap.has(at):
				parent = remap[at]
				break
			path.push_front(at)
			if copies.has(at):
				parent = copies[at]
				break
			at = parents[at]
		for joint in path:
			var kind: String = automatic.get(joint,"")
			var chained: bool = parent>=animated and kind==bones[parent].kind
			remap[joint] = bones.size()
			bones.append({"source":joint,"name":"Joint%d"%joint,"kind":kind,
				"parent":parent,"origin":origins[joint],"root":bones[parent].root if chained else origins[joint]})
			parent = remap[joint]
	for i in range(1,bones.size()):
		var b: Dictionary = bones[i]
		b.label = labels[b.source] if labels[b.source] else "Bone %d"%b.source
		b.alias = translations[b.source]
		b.key = str(b.source)+"|"+b.label
		b.tip = -1
	for i in range(1,bones.size()):
		var p: Dictionary = bones[bones[i].parent]
		if p.has("tip") and p.tip<0 and p.origin.distance_squared_to(bones[i].origin)>.000001:
			p.tip = i

static func attach(actor: MeshInstance3D, bones: Array) -> Node3D:
	var root := Node3D.new()
	root.transform = actor.transform
	actor.transform = Transform3D.IDENTITY
	var skeleton := Skeleton3D.new()
	skeleton.name = "Rig"
	root.add_child(skeleton)
	skeleton.add_child(actor)
	for i in bones.size():
		var bone: Dictionary = bones[i]
		skeleton.add_bone(bone.name)
		if i == 0: continue
		skeleton.set_bone_parent(i,bone.parent)
		skeleton.set_bone_rest(i,Transform3D(Basis.IDENTITY,bone.origin-bones[bone.parent].origin))
	var pivots: Array = actor.mesh.get_meta("strap_pivots",[])
	for i in pivots.size():
		var id := skeleton.add_bone("StrapPivot%d"%i)
		skeleton.set_bone_parent(id,pivots[i].leg)
	skeleton.reset_bone_poses()
	actor.skeleton = NodePath("..")
	actor.skin = skeleton.create_skin_from_rest_transforms()
	actor.custom_aabb = actor.mesh.get_aabb().grow(actor.mesh.get_aabb().size.y*0.48)
	var player := AnimationPlayer.new()
	player.name = "Preview"
	root.add_child(player)
	player.add_animation_library("preview",AnimationLibrary.new())
	if available(actor.mesh): play(root,0)
	if bones.back().has("kind") or bones.back().has("label"):
		var dynamics := Secondary.new()
		dynamics.name = "Secondary"
		dynamics.strap_pivots = pivots
		dynamics.setup(skeleton,bones,actor.mesh.get_aabb().size.y)
		root.add_child(dynamics)
	return root

static func available(mesh: ArrayMesh) -> int:
	if not mesh or not mesh.has_meta("rig"): return 0
	var names := []
	for b in mesh.get_meta("rig"): names.append(b.name)
	if "Head" not in names: return 0
	for side in ["Left","Right"]:
		for part in ["Thigh","Shin","Foot"]:
			if side+part not in names: return 1
	return ACTIONS.size() if "Hips" in names else 1

static func play(root: Node3D, action: int):
	var player: AnimationPlayer = root.get_node("Preview")
	var mesh: ArrayMesh = root.get_node("Rig").get_child(0).mesh
	var lib := player.get_animation_library("preview")
	var key := "clip%d" % action
	if not lib.has_animation(key):
		var clip := preload("res://scripts/original.gd").new().build(mesh,action)
		Fingers.animate(clip,mesh.get_meta("rig"),action)
		lib.add_animation(key,clip)
	player.play("preview/"+key,0.14 if player.is_playing() else 0.0)
	player.advance(0.0)
