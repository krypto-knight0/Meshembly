extends Node
## Lightweight secondary motion for skinned MMD strands and garment panels.
## All positions are in the imported skeleton's coordinates, before display scaling.
const HAIR := ["hair","ponytail","braid","twintail","髪","毛先","ポニー","テール","おさげ","三つ編"]
const CLOTH := ["skirt","coat","jacket","dress","cape","cloak","mantle","pifeng","披风","披風","cloth","スカート","コート","ジャケット","マント","裾","ワンピース"]
const LIMIT := 192
const HAIR_HELPERS := 128
const HAIR_DEFAULT := Vector4(0,1,1,1)
# Upper strand swing, wave delay, tip damping and arm contact strength.
const FLOW_DEFAULT := Vector4(.85,.65,.64,1.)
const FLOW_MIN := Vector4.ZERO
const FLOW_MAX := Vector4(2.,1.,1.,2.)
const HAIR_MIN := Vector4(0,0,0.5,0)
const HAIR_MAX := Vector4(1,2,1.6,1.5)
const CLOTH_DEFAULT := Vector4(1,1,0.38,0.38)
const CLOTH_MIN := Vector4(0,0.65,0,0)
const CLOTH_MAX := Vector4(2,1.6,1,1)
const SMOOTH_DEFAULT := 0.56
# Amount of inertial motion, rebound, response speed and maximum travel.
const CUSTOM_DEFAULT := Vector4(1,.48,1,.35)
const CUSTOM_MIN := Vector4(0,0,.35,0)
const CUSTOM_MAX := Vector4(2,1,2,1)
const MODES := ["","hair","cloth","custom"]
var custom_settings := CUSTOM_DEFAULT
var overrides := {}
var strap_pivots := []
var springs := PackedInt32Array()
var active := PackedInt32Array()
var chain := PackedByteArray()
var source: Array

# Run once while building the compact palette, before remapping vertex indices.
# Look at both original and translated names, including aliases on a chain root.
static func retain(bones: Array, remap: Dictionary, names: Dictionary, origins: PackedVector3Array, parents: PackedInt32Array, joints: PackedInt32Array, weights: PackedFloat32Array):
	var tags := {}
	var strand_names := {}
	for label in names:
		for word in HAIR:
			if word in label:
				var id: int = names[label]
				tags[id] = "hair"
				strand_names[id] = label.trim_suffix("end").rstrip("0123456789０１２３４５６７８９")
				break
		for word in CLOTH:
			if word in label:
				tags[names[label]] = "cloth"
				break
	if tags.is_empty(): return
	var used := {}
	for i in joints.size():
		if weights[i] > 0.001: used[joints[i]] = true
	var unit := 0.0
	var head := 0.0
	for bone in bones:
		if bone.name == "Head": head = bone.origin.y
		if bone.name == "Hips": unit = bone.origin.y
	unit = absf(head-unit)
	if unit < 0.0001: return
	# A final pivot can steer the last weighted joint without owning any
	# vertices. Follow only a continuation of the same named strand.
	var ends := used.duplicate()
	for id in strand_names:
		if id<0 or id>=parents.size() or used.has(id): continue
		var p := parents[id]
		if p>=0 and p<parents.size() and strand_names.get(p,"")==strand_names[id] and origins[p].distance_to(origins[id])>.0001*unit:
			ends[id] = true
	var paths := []
	for end in ends:
		if remap.has(end): continue
		var at: int = end
		var path := []
		var kind := ""
		for depth in 32:
			if at<0 or at>=parents.size() or remap.has(at): break
			path.push_front(at)
			if tags.has(at): kind = tags[at]
			at = parents[at]
		if kind.is_empty() or not remap.has(at): continue
		var base: int = remap[at]
		var label: String = bones[base].name
		if kind == "hair" and label not in ["Head","neck"]: continue
		var shoulder := label in ["LeftArm","RightArm","LeftShoulder","RightShoulder"]
		if kind == "cloth" and not shoulder and label not in ["Hips","Spine","Spine01","Spine02"]: continue
		while not path.is_empty() and not tags.has(path[0]): path.pop_front()
		if path.size()<2: continue
		var drop: float = origins[path.front()].y-origins[end].y
		# A cape may be authored spread across outstretched arms. Its outside
		# strips can be almost horizontal, but still have long weighted chains.
		if shoulder:
			drop = origins[path.front()].distance_to(origins[end])
			if drop < 0.55*unit: continue
		if kind=="hair":
			# Short locks beside the face often curve sideways. Require real
			# skin influence on the path, even for an unweighted end marker.
			if not path.any(func(id): return used.has(id)): continue
			if strand_names.has(end) and strand_names.get(path.front(),"")==strand_names[end]:
				if drop<-.04*unit: continue
				drop = maxf(drop,origins[path.front()].distance_to(origins[end]))
				if drop<.075*unit: continue
			elif drop<.18*unit: continue
		elif drop<.18*unit: continue
		if drop>4*unit: continue
		paths.append({"kind":kind,"path":path,"base":base,"drop":drop})
	# Prioritize long, visible chains when an unusually complex file hits the cap.
	paths.sort_custom(func(a,b): return a.drop>b.drop)
	# Keep a separate allowance for helper pivots so adding intermediate
	# joints does not displace weighted hair or cloth on dense imports.
	var remaining := LIMIT
	var helpers := HAIR_HELPERS
	for item in paths:
		var parent: int = item.base
		for id in item.path:
			if remap.has(id):
				parent = remap[id]
				continue
			if not used.has(id) and id!=item.path.front():
				if item.kind!="hair" or helpers==0: continue
				if origins[id].distance_to(bones[parent].origin)<unit*.0001: continue
				helpers -= 1
			else:
				if remaining==0: break
				remaining -= 1
			var idx := bones.size()
			remap[id] = idx
			bones.append({"name":"Drape%d"%idx,"origin":origins[id],"parent":parent,
				"anchor":item.base,"kind":item.kind,"child":-1,"root":origins[item.path.front()]})
			if bones[parent].has("kind") and bones[parent].child<0: bones[parent].child = idx
			parent = idx

var rig: Skeleton3D
var data: Array
var first: int
var height: float
var waist: float
var part := {}
var points := PackedVector3Array()
var last_local := PackedVector3Array()
var speeds := PackedVector3Array()
var poses: Array[Transform3D] = []
var simulation_order := PackedInt32Array()
var back_panels := PackedInt32Array()
var last_yaw := 0.0
var initialized := false
var hair_settings := HAIR_DEFAULT
var hair_arms := false
var hair_pairs: Array[Vector2i] = []
var contact_weight := PackedFloat32Array()
var hair_flow := FLOW_DEFAULT
var wave := PackedVector3Array()
var previous_head := Vector3.ZERO
var previous_heading := 0.
var segment_fraction := PackedFloat32Array()
var cloth_settings := CLOTH_DEFAULT
var fold_smoothing := SMOOTH_DEFAULT
var links: Array[Vector2i] = []
var garment := PackedInt32Array()
var sleeve := PackedInt32Array()
var has_hair := false
var has_cloth := false
var has_cape := false
var strand_position := PackedFloat32Array()

func setup(skeleton: Skeleton3D, bones: Array, scale_height: float):
	rig = skeleton
	source = bones
	# Built-in skeletons have unique joint names. Keep these as stable
	# save keys even when a later model revision reorders the joints.
	if bones.size()>1 and not bones[1].has("key"):
		source = bones.duplicate(true)
		for i in range(1,source.size()):
			var b: Dictionary = source[i]
			b.key = b.name
			b.source = i
			b.label = b.name.capitalize()
			b.alias = ""
			b.tip = -1
			var p: Dictionary = source[b.parent]
			if b.parent>0 and p.tip<0 and p.origin.distance_squared_to(b.origin)>.000001:
				p.tip = i
	height = maxf(scale_height,.0001)
	first = bones.size()
	poses.resize(first)
	points.resize(first)
	last_local.resize(first)
	speeds.resize(first)
	for i in bones.size():
		if bones[i].has("kind"):
			first = i
			break
		part[bones[i].name] = i
	if not part.has("Head"): part.Head = 0
	configure({})

func _reset_offsets(indices: PackedInt32Array):
	for i in indices:
		rig.set_bone_pose_position(i,rig.get_bone_rest(i).origin)
		if i>=first: rig.set_bone_pose_rotation(i,Quaternion.IDENTITY)

func configure(changes: Dictionary):
	# Rebuild assignments immediately, even while the animation is paused.
	_reset_offsets(active)
	data = source.duplicate(true)
	overrides = {}
	initialized = false
	has_cloth = false
	has_hair = false
	has_cape = false
	for list in [links,garment,sleeve,back_panels,simulation_order,active,springs]: list.clear()
	chain.resize(data.size())
	chain.fill(0)
	strand_position.resize(data.size())
	strand_position.fill(0)
	wave.resize(data.size())
	wave.fill(Vector3.ZERO)
	segment_fraction.resize(data.size())
	segment_fraction.fill(0.)
	for i in range(1,data.size()):
		var b: Dictionary = data[i]
		var key: String = b.get("key",b.name)
		var original: String = b.get("kind","")
		var choice = changes.get(key,original)
		if choice in MODES and choice!=original: overrides[key] = choice
		b.kind = overrides.get(key,original)
		if b.kind=="": continue
		active.append(i)
		if i<first or b.kind=="custom":
			springs.append(i)
			continue
		# Unweighted helpers frequently alternate with deform joints. Keep
		# them on the rig, bridging passive gaps in the simulation only.
		var p: int = b.parent
		while p>=first and data[p].kind=="": p = data[p].parent
		b.parent = p
		chain[i] = int(p>=first and data[p].kind==b.kind)
		b.anchor = data[p].anchor if chain[i] else p
		b.root = data[p].root if chain[i] else b.origin
		b.child = -1
		if chain[i] and data[p].child<0: data[p].child = i
	var bones := data
	if not part.has("Hips"): part["Hips"] = part.get("Spine02",part.get("Spine01",0))
	var pelvis: Vector3 = bones[part.Hips].origin
	waist = pelvis.y
	# Measure arc length along retained joints. Normalize by the furthest
	# descendant so the same slider works on short braids and long tails.
	strand_position.resize(bones.size())
	for i in range(first,bones.size()):
		var parent: int = bones[i].parent
		if chain[i]:
			strand_position[i] = strand_position[parent]+bones[i].origin.distance_to(bones[parent].origin)
	var lengths := strand_position.duplicate()
	for i in range(bones.size()-1,first-1,-1):
		var parent: int = bones[i].parent
		if not bones[i].kind in ["hair","cloth"]: continue
		if chain[i]: lengths[parent] = maxf(lengths[parent],lengths[i])
		strand_position[i] /= maxf(0.00001,lengths[i])
		if bones[i].kind=="hair":
			has_hair = true
		else:
			has_cloth = true
			garment.append(i)
			if bones[i].has("sleeve"): sleeve.append(i)
			if bones[i].root.y>waist+height*0.095: has_cape = true
	for i in range(first,bones.size()):
		if chain[i]:
			segment_fraction[i] = maxf(0.,strand_position[i]-strand_position[bones[i].parent])
	# A waist or shoulder garment is typically a set of separate vertical
	# strips. Link close neighbours across the grain on matching rows.
	garment.reverse() # The length pass above visits tips before their roots.
	var rows := PackedInt32Array()
	rows.resize(bones.size())
	for i in garment:
		var parent: int = bones[i].parent
		if not chain[i]: continue
		rows[i] = rows[parent]+1
		var rest: Vector3 = bones[i].origin
		var tangent: Vector3 = (rest-bones[parent].origin).normalized()
		for j in garment:
			if j>=i or rows[i]!=rows[j] or bones[i].root==bones[j].root: continue
			var span: Vector3 = rest-bones[j].origin
			if span.length()>height*.085 or absf(span.dot(tangent))>span.length()*.62: continue
			if bones[i].root.distance_to(bones[j].root)>height*.054: continue
			links.append(Vector2i(i,j))
	# Cloth collides with the legs first. The back of the resulting garment
	# becomes a moving surface for strands lying over it.
	for kind in ["cloth","hair"]:
		for i in range(first,bones.size()):
			if bones[i].kind != kind: continue
			simulation_order.append(i)
			if kind=="cloth" and bones[i].origin.z < pelvis.z-0.026*height:
				back_panels.append(i)
	hair_pairs.clear()
	contact_weight.clear()
	process_priority = 5

func _process(dt: float):
	if not rig.is_inside_tree(): return
	step(dt,rig.global_basis.orthonormalized().get_euler().y)

func _behind_cloth(p: Vector3) -> Vector3:
	# Overlapping ellipsoids bridge spaces between neighboring panel bones.
	var radius := 0.093*height
	for idx in back_panels:
		var d := points[idx]-p
		var r2 := d.x*d.x+1.5*d.y*d.y
		if r2 >= radius*radius: continue
		p.z = minf(p.z,points[idx].z-0.68*sqrt(radius*radius-r2))
	return p

func _outside(point: Vector3, a: Vector3, b: Vector3, radius: float, bias: Vector3) -> Vector3:
	var axis := b-a
	var centre := a+axis*clampf(axis.dot(point-a)/maxf(axis.length_squared(),0.000001),0,1)
	var away := point-centre
	if away.length_squared()>=radius*radius: return point
	var normal := (away+bias*radius*0.45).normalized()
	return centre+normal*radius

func _arms() -> Array:
	var arms := []
	for side in ["Left","Right"]:
		if not part.has(side+"ForeArm") or not part.has(side+"Hand"): continue
		var elbow := poses[part[side+"ForeArm"]].origin
		var wrist := poses[part[side+"Hand"]].origin
		if part.has(side+"Arm"):
			arms.append([poses[part[side+"Arm"]].origin,elbow,.044*height])
		arms.append([elbow,wrist,.036*height])
		var tip := wrist+(wrist-elbow).normalized()*.083*height
		if part.has(side+"Middle3"):
			tip = poses[part[side+"Middle3"]].origin
		arms.append([wrist,tip,.035*height])
	return arms

# Use a consistent side of the arm for the whole lock. A radial response
# flips at the centre of the elbow and sends adjacent locks opposite ways.
func _hair_contact(i: int, p: Vector3, previous: Vector3, arms: Array, freedom: float, back: bool) -> Vector3:
	var shift := Vector3.ZERO
	var depth := -1. if back else 1.
	var span := p.distance_to(previous)
	var proximity := 0.
	for arm in arms:
		var radius: float = arm[2]+height*.025
		var near := Geometry3D.get_closest_point_to_segment(p,arm[0],arm[1])
		var distance := p.distance_to(near)
		proximity = maxf(proximity,1.-smoothstep(1.45,2.85,distance/radius))
		if distance>radius*1.65+span: continue
		var link := Geometry3D.get_closest_points_between_segments(previous,p,arm[0],arm[1])
		var gap: Vector3 = link[0]-link[1]
		# Ease towards the torso as a bent elbow sweeps back. Never pull
		# an outer lock around the far side of the elbow.
		var inward := clampf((poses[part.Hips].origin.x-near.x)/(.08*height),-1.,1.)
		var normal := Vector3(inward*.58,0.,depth).normalized()
		var along := gap.dot(normal)
		var cross2 := maxf(0.,gap.length_squared()-along*along)
		var r2 := radius*radius
		if cross2>=r2: continue
		var falloff := (1.-smoothstep(.56,1.,cross2/r2))*(1.-smoothstep(1.,1.65,gap.length()/radius))
		var push := normal*maxf(0.,sqrt(r2-cross2)-along)*falloff
		if push.length_squared()>shift.length_squared(): shift = push
	contact_weight[i] *= proximity
	return p+shift.limit_length(height*.04)*freedom

# Connect parallel locks at similar heights in the bind pose. Limit separation
# across the hair, but let it compress freely at the inside of an elbow.
func _link_hair():
	contact_weight.resize(data.size())
	contact_weight.fill(0.)
	var locks := []
	for i in simulation_order:
		if data[i].kind!="hair" or not chain[i]: continue
		var b: Dictionary = data[i]
		var tangent: Vector3 = (b.origin-data[b.parent].origin).normalized()
		for j in locks:
			var other: Dictionary = data[j]
			if b.anchor!=other.anchor or b.root==other.root: continue
			var span: Vector3 = b.origin-other.origin
			if span.length_squared()>height*height*.0036 or absf(span.dot(tangent))>height*.016: continue
			if tangent.dot((other.origin-data[other.parent].origin).normalized())<.68: continue
			hair_pairs.append(Vector2i(i,j))
		locks.append(i)

func _fit_hair():
	for pair in hair_pairs:
		var i := pair.x
		var j := pair.y
		var gain := minf(contact_weight[i],contact_weight[j])
		if gain<=0.: continue
		var span := points[i]-points[j]
		var bound: float = data[i].origin.distance_to(data[j].origin)*1.06
		var excess := span-span.limit_length(bound)
		points[i] -= excess*(.45*gain)
		points[j] += excess*(.45*gain)
	# Distribute a sharp bend along the strand before limiting extension.
	# Work on displacements to preserve authored waves and uneven spacing.
	# A displaced parent can stretch the next link outside the contact
	# area, so enforce length all the way to the tip in parent-first order.
	for i in simulation_order:
		if not chain[i] or data[i].kind!="hair": continue
		var gain := contact_weight[i]
		var b: Dictionary = data[i]
		var parent: int = b.parent
		var child: int = b.child
		var length: float = b.origin.distance_to(data[parent].origin)
		if length<.0001: continue
		if gain>0. and child>=0:
			var along: float = length/(length+b.origin.distance_to(data[child].origin))
			var baseline: Vector3 = data[parent].origin.lerp(data[child].origin,along)
			var target: Vector3 = points[parent].lerp(points[child],along)+poses[b.anchor].basis*(b.origin-baseline)
			points[i] = points[i].lerp(target,.46*gain)
		var offset := points[i]-points[parent]
		var distance := clampf(offset.length(),length*.87,length*lerpf(1.1,1.025,gain))
		if offset.is_zero_approx():
			offset = poses[b.anchor].basis*(b.origin-data[parent].origin)
		points[i] = points[parent]+offset.normalized()*distance

func _fit_garment(legs: Array,hips: Vector3,arms: Array,dt: float):
	for iteration in 2:
		# Resist collapse and inversion across each pair of strips. Unlike
		# averaging positions, this retains a gap between adjacent layers.
		for link in links:
			var i := link.x
			var j := link.y
			var span: Vector3 = data[i].origin-data[j].origin
			var normal := span.normalized()
			var compression := span.length()*.90-normal.dot(points[i]-points[j])
			if compression>0.:
				var change := normal*minf(compression*.34,height*.012)*fold_smoothing
				points[i] += change
				points[j] -= change
		for i in garment:
			var b: Dictionary = data[i]
			if not chain[i]: continue
			var p := points[i]
			var shoulder: bool = b.root.y>waist+height*.095
			var side := signf(b.origin.x)
			# A cape sits over the shoulder. For a waist garment the arm
			# lies outside it, so keep the fabric on the inside of the hand.
			for arm in arms:
				var near := Geometry3D.get_closest_point_to_segment(p,arm[0],arm[1])
				var d := p-near
				var radius: float = arm[2]
				if d.length_squared()>radius*radius*2.25: continue
				var outward := Vector3(side,0,-.48) if shoulder else Vector3(-side,0,-.29)
				if shoulder:
					var above := smoothstep(-.04,.04,(near.y-hips.y)/height)
					if b.root.z<data[part.Hips].origin.z-.045*height: above = 0.
					outward = Vector3.FORWARD.lerp(outward,above)
				var bias := outward.normalized()
				var gap := d.dot(bias)
				var cross2 := d.length_squared()-gap*gap
				if cross2<radius*radius:
					# Fade grazing contacts out continuously. A hard cutoff
					# here moved an entire jacket strip in a single frame.
					var weight := 1.-smoothstep(.67,1.,cross2/(radius*radius))
					weight *= 1.-smoothstep(.86,1.49,d.length()/radius)
					p += bias*clampf(sqrt(radius*radius-cross2)-gap,0.,.018*height)*weight
			# Limit stretch after the lateral corrections. Legs get the final
			# projection when there isn't enough space between thigh and palm.
			var length: float = b.origin.distance_to(data[b.parent].origin)
			var offset := p-points[b.parent]
			p = points[b.parent]+offset.limit_length(length*1.13)
			# A bent elbow can push through during the length correction.
			# Give the last pass room to slide tangentially around the palm.
			if iteration==1:
				# Smooth the contact correction relative to the animated root,
				# without delaying the garment when the whole character moves.
				if initialized:
					var carry := poses[b.anchor]*last_local[i]
					var change := p-carry
					var response := lerpf(19.,62.,smoothstep(.004,.048,change.length()/height))
					p = carry.lerp(p,1.-exp(-response*dt))
				for arm in arms:
					var clearance: float = arm[2]*.81
					var near := Geometry3D.get_closest_point_to_segment(p,arm[0],arm[1])
					var delta := p-near
					if delta.length_squared()<clearance*clearance:
						var slide := Vector3(side if shoulder else -side,0,-1)
						var depth := clearance-delta.length()
						p = near+(delta+slide*depth*.4).normalized()*clearance
			var bias := Vector3(side*.4,0,-1 if b.origin.z<data[part.Hips].origin.z else 1)
			for leg in legs:
				var near := Geometry3D.get_closest_point_to_segment(p,leg[0],leg[1])
				var radius: float = leg[2]*cloth_settings.y
				if not shoulder and leg[2]>.06*height:
					# Extra room above mid-thigh so pressure from a palm can't
					# drive the fabric through the top of the leg.
					var high := 1.-smoothstep(.055,.20,near.distance_to(leg[0])/height)
					radius += .011*height*high*cloth_settings.y
				var d := p-near
				if d.length_squared()<radius*radius:
					p = near+(d+.16*(radius-d.length())*bias).normalized()*radius
					if not shoulder and iteration==1:
						# Where the two capsules overlap, slide around the
						# thigh instead of sandwiching the panel inside a hand.
						var normal := (p-near).normalized()
						for arm in arms:
							var gap := p-Geometry3D.get_closest_point_to_segment(p,arm[0],arm[1])
							var minimum := height*.022
							if gap.length_squared()>=minimum*minimum: continue
							var along := gap.slide(normal)
							if along.length()<height*.002: along = Vector3.FORWARD.slide(normal)
							p += along.normalized()*(minimum-gap.length())*1.1
							p = near+(p-near).normalized()*radius
			# A second leg can push the panel back into the palm. Resolve
			# tight hand contacts along the surface of the nearest thigh.
			if iteration==1 and not shoulder:
				for arm in arms:
					var gap := p-Geometry3D.get_closest_point_to_segment(p,arm[0],arm[1])
					var minimum := height*.021
					if gap.length_squared()>=minimum*minimum: continue
					var away := gap.normalized()
					for leg in legs:
						var centre := Geometry3D.get_closest_point_to_segment(p,leg[0],leg[1])
						var normal := (p-centre).normalized()
						if p.distance_to(centre)>leg[2]*cloth_settings.y+.014*height or away.dot(normal)>=0.: continue
						var tangent := away.slide(normal)
						if tangent.length_squared()<.01: tangent = Vector3.FORWARD.slide(normal)
						away = tangent.normalized()
					p += away*(minimum-gap.length())*1.25
			points[i] = p
			if iteration==1: last_local[i] = poses[b.anchor].affine_inverse()*p

# Local translation springs also work for terminal joints with no child
# direction and animated body joints whose rotation belongs to the clip.
func _spring(i: int,turn: float,h: float,steps: int):
	var b: Dictionary = data[i]
	var parent := rig.get_bone_global_pose(b.parent)
	var goal := rig.get_bone_global_pose(i).origin
	var amount := custom_settings.x
	var drag := lerpf(1.,.21,custom_settings.y)
	var frequency := 16.*custom_settings.z
	var travel := .082*custom_settings.w
	if b.kind=="hair":
		amount = hair_settings.y*(1.-hair_settings.x)
		drag = lerpf(.35,1.,hair_flow.z)
		frequency = 14.*hair_settings.z
		travel = .033
	elif b.kind=="cloth":
		amount = cloth_settings.x
		drag = lerpf(.65,.91,fold_smoothing)
		frequency = 19.
		travel = .024
	var p := points[i] if initialized else goal
	var v := speeds[i] if initialized else Vector3.ZERO
	# Follow body motion and rotation in model space with a soft travel limit.
	p = p.rotated(Vector3.UP,-turn*.75)
	for sub in steps:
		v += ((goal-p)*frequency*frequency-v*2.*drag*frequency)*h
		p += v*h
	speeds[i] = v.limit_length(height*1.5)
	points[i] = goal+(p-goal).limit_length(height*.12)
	var offset := ((p-goal)*amount).limit_length(height*travel)
	rig.set_bone_pose_position(i,parent.affine_inverse()*(goal+offset))

# Keep the yoke over the animated sleeve. Each column has an outward
# direction running from the outside arm around to the back of the coat.
# Slide the cloth to the outer wall of each capsule in that direction, so
# the arm can't cross between two cloth samples in a single frame.
func _sleeve_contact(i:int, uv:Vector2):
	var arm:=poses[part.LeftArm]
	var chest:=poses[data[i].anchor]
	var upper:=arm.origin
	var elbow:=poses[part.LeftForeArm].origin
	var wrist:=poses[part.LeftHand].origin
	var seam:Vector3=arm*(data[i].origin-data[part.LeftArm].origin)
	var influence:=(1.-smoothstep(.065,.31,uv.y))*(1.-smoothstep(.21,.53,uv.x))
	var p:=points[i].lerp(seam,influence)
	var angle:=smoothstep(.07,.58,uv.x)*1.57
	var normal:=chest.basis*Vector3(cos(angle),0,-sin(angle))
	for k in 2:
		var a:=elbow if k else upper
		var b:=wrist if k else elbow
		var axis:=b-a
		var flat:=axis.slide(normal)
		var t:=clampf((p-a).dot(flat)/maxf(flat.length_squared(),.000001),0.,1.)
		var d:=p-a-axis*t
		# A near-horizontal forearm passes between rows of the cape.
		# Reserve extra clearance for the straight spans between joints.
		var lateral:=smoothstep(.45,.86,axis.normalized().dot(chest.basis.x))
		var r:=height*(.054+.009*lateral if k else .05)
		var tangent:=d.slide(normal).length()
		var clearance:=sqrt(maxf(0.,r*r-tangent*tangent))
		var edge:=1.-smoothstep(r*.89,r*1.48,tangent)
		var lift:=maxf(0.,clearance-d.dot(normal))*edge
		p+=normal*lift
	# Sew the upper edge under the pauldron, independently of the spring.
	# Constraining this edge after collision avoids lifting it off the pad.
	if uv.y==0.:
		var harness:Vector3=chest*(data[i].origin-data[data[i].anchor].origin)
		p=seam.lerp(harness,smoothstep(.29,.54,uv.x))
	points[i]=p
	last_local[i]=chest.affine_inverse()*p

# Fit the trailing panel to the posed back of the pleated skirt. Use
# overlapping curved bounds so the hem slides smoothly between samples.
func _skirt_contact():
	var hip:int=part.Hips
	if not data[hip].has("skirt_contact"): return
	var fit:Array=data[hip].skirt_contact
	var rest:PackedVector3Array=fit[0]
	var folds:PackedInt32Array=fit[1]
	var blend:PackedFloat32Array=fit[2]
	var skirt:=PackedVector3Array()
	skirt.resize(rest.size())
	for k in rest.size():
		var b:=folds[k]
		var base:Vector3=poses[hip]*(rest[k]-data[hip].origin)
		var pleat:Vector3=poses[b]*(rest[k]-data[b].origin)
		skirt[k]=base.lerp(pleat,blend[k])
	var gap:=.022*height
	var radius:=.055*height
	var local_hip:=poses[hip].affine_inverse()
	for i in sleeve:
		var uv:Vector2=data[i].sleeve
		if uv.y<.22: continue
		var p:=points[i]
		# In a crouch the raised thigh can sweep into the side panel.
		# Slide that section out to the side instead of behind the knee.
		if uv.x<.46 and uv.y>.48:
			var local:=local_hip*p/height
			var flare:=smoothstep(.02,.11,-local.y)
			var clearance:=.086+.055*flare-.94*local.z*local.z
			var strength:=smoothstep(.48,.69,uv.y)*(1.-smoothstep(.27,.46,uv.x))
			p+=poses[hip].basis.x*height*strength*maxf(0.,clearance-local.x)
		var bound:=p.z
		if uv.x<.29:
			points[i]=p
			last_local[i]=poses[data[i].anchor].affine_inverse()*p
			continue
		for q in skirt:
			if q.z-gap>=bound: continue
			var dx:=p.x-q.x
			var dy:=p.y-q.y
			bound=minf(bound,q.z-gap+(dx*dx+dy*dy)/radius)
		p.z=lerpf(p.z,bound,smoothstep(.29,.48,uv.x)*smoothstep(.22,.39,uv.y))
		points[i]=p
		last_local[i]=poses[data[i].anchor].affine_inverse()*p

func _fit_sleeve():
	for i in sleeve: _sleeve_contact(i,data[i].sleeve)
	# Relax isolated kinks along each column. Neighbors share the
	# correction and the stitched root stays on the shoulder.
	for pass_index in 2:
		for i in sleeve:
			var b:Dictionary=data[i]
			if not chain[i] or b.child<0: continue
			var midpoint:Vector3=(points[b.parent]+points[b.child])*.5
			var adjust:Vector3=(midpoint-points[i]).limit_length(height*.024)
			var outward:=poses[b.anchor].basis.x
			var gain:=.50 if adjust.dot(outward)>0. else .32
			# Retain the clearance gained in a tight elbow bend.
			var elbow:=poses[part.LeftForeArm].origin
			var da:=points[i].distance_to(Geometry3D.get_closest_point_to_segment(points[i],poses[part.LeftArm].origin,elbow))
			var db:=points[i].distance_to(Geometry3D.get_closest_point_to_segment(points[i],elbow,poses[part.LeftHand].origin))
			gain*=smoothstep(.041,.062,minf(da,db)/height)
			points[i]+=gain*adjust
			last_local[i]=poses[b.anchor].affine_inverse()*points[i]
	_skirt_contact()

func step(delta: float, yaw: float):
	# Follow the current animation in the same frame. A bounded semi-implicit
	# spring carries momentum through a turn and settles when dragging stops.
	var dt := clampf(delta,0.001,0.05)
	var turn := clampf(angle_difference(last_yaw,yaw),-dt*9,dt*9) if initialized else 0.0
	last_yaw = yaw
	var steps := ceili(dt*90)
	var h := dt/steps
	if active.is_empty():
		if strap_pivots: preload("res://scripts/strap_fit.gd").follow(self,dt)
		return
	# Animation tracks rotate the humanoid joints. A spring only offsets
	# their local translation, so pausing cannot feed an offset back into itself.
	for i in springs: rig.set_bone_pose_position(i,rig.get_bone_rest(i).origin)
	for i in springs: _spring(i,turn,h,steps)
	for i in first: poses[i] = rig.get_bone_global_pose(i)
	var hips := poses[part.Hips].origin
	var head := poses[part.Head].origin
	var heading := poses[part.Head].basis.get_euler().y
	# A broad fall of hair needs a shared rear direction. In a low pose
	# a radial capsule alone can split neighbouring guides around the torso.
	var lean:=clampf(atan2(head.z-hips.z,maxf(head.y-hips.y,.001)),0.,1.2)
	var follow_back:=smoothstep(.12,.49,lean)
	var back_frame:=Basis(Vector3.RIGHT,lean*.58)
	var drive := Vector3.ZERO
	if initialized:
		var velocity := ((head-previous_head)/dt).limit_length(height*1.2)
		var spin := (turn+.58*angle_difference(previous_heading,heading))/dt
		drive = Vector3(velocity.x,clampf(spin,-10.,10.),velocity.z)
	previous_heading = heading
	previous_head = head
	var legs := []
	var lift := Vector2.ZERO
	for side in ["Left","Right"]:
		if not part.has(side+"Thigh") or not part.has(side+"Shin"): continue
		var a := poses[part[side+"Thigh"]].origin
		var b := poses[part[side+"Shin"]].origin
		legs.append([a,b,0.063*height])
		if part.has(side+"Foot"):
			var foot := poses[part[side+"Foot"]].origin
			legs.append([b,foot,0.047*height])
			# A raised heel sweeps the fabric on that side back and up.
			var raised := smoothstep(0.08,0.28,(foot.y-data[part[side+"Foot"]].origin.y)/height)
			lift[0 if side=="Left" else 1] = raised*smoothstep(0.08,0.24,(hips.z-foot.z)/height)
	var arms := _arms() if has_cloth or hair_arms else []
	var push_hair := has_hair and hair_arms and hair_flow.w>0. and not arms.is_empty()
	if push_hair and contact_weight.is_empty(): _link_hair()
	var fitted := false
	for i in simulation_order:
		var bone: Dictionary = data[i]
		var hair: bool = bone.kind=="hair"
		if hair and has_cloth and not fitted:
			_fit_garment(legs,hips,arms,dt)
			# Hair collision needs the corrected cape, too.
			if not sleeve.is_empty(): _fit_sleeve()
			fitted = true
		var base: int = bone.anchor
		if base>=first: poses[base] = rig.get_bone_global_pose(base)
		var rest: Vector3 = bone.origin
		var anchored: Vector3 = poses[base]*(rest-data[base].origin)
		var root: Vector3 = bone.root
		var shoulder := not hair and root.y > waist+height*0.095
		var pin: float = minf(root.y,data[part.Head].origin.y+height*0.062) if hair else waist
		var drop := maxf(0.0,(pin-rest.y)/height)
		if shoulder: drop = root.distance_to(rest)/height
		var flex := smoothstep(0.0,0.205 if hair else 0.32,drop)
		# High ponytails can travel behind the head before dropping below
		# the neck. Let that section trail a turn while keeping its root fixed.
		if hair and rest.z<data[part.Head].origin.z-height*0.035:
			flex = maxf(flex,0.46*smoothstep(0.0,0.133,root.distance_to(rest)/height))
		var hang := smoothstep(0.0,0.15,drop)
		if hair:
			# A root stays attached. The first free link can rotate it even
			# if that link is horizontal or just above the neck.
			var u := strand_position[i]
			var free := smoothstep(hair_settings.x,hair_settings.x+.07,u)
			var upper := (1.-smoothstep(.20,.75,u))*hair_flow.x
			var span := root.distance_to(rest)/height
			var bend := .53*upper*smoothstep(0.,.052,span)
			flex = clampf(flex+(1.-flex)*bend,0.,1.)*free
			hang *= free
			# Send turn and head motion down each strand with a delay
			# proportional to link length. Varying joint counts still give
			# comparable root-to-tip timing. Re-pin above the chosen start.
			if not initialized or not chain[i] or free<=0. or hair_flow.y==0.:
				wave[i] = drive
			else:
				var delay := .42*hair_flow.y*segment_fraction[i]
				var follow := dt/(dt+delay)
				wave[i] = wave[i].lerp(wave[bone.parent],follow)
		# Explicit assignments can be a single joint or an upper ponytail
		# segment. Give even a horizontal root some inertia on a turn.
		if overrides.has(bone.get("key","")):
			var freedom := 1.-smoothstep(.78,1.,hair_settings.x) if hair else 1.
			flex = maxf(flex,(.15 if hair else .21)*freedom)
		var upright: Vector3 = (head if hair else hips)+(rest-data[part.Head if hair else part.Hips].origin)
		if shoulder and not chain[i]:
			# In MMD bind space negative X is the character's right. Lift the
			# outside seam and carry its descendants with it, fading at the neck.
			var side := signf(root.x)
			var pad := cloth_settings.z if side<0 else cloth_settings.w
			pad *= height*smoothstep(0.018,0.092,absf(root.x)/height)
			anchored += Vector3(side*0.016,0.036,-0.006)*pad
		if shoulder and chain[i]:
			# Preserve strip length while folding the spread of the bind pose
			# down from each animated attachment. Clear the back during a lean.
			var segment: Vector3 = rest-data[bone.parent].origin
			var fall := Vector3(segment.x*lerpf(.20,.75,fold_smoothing),-segment.length(),segment.z*lerpf(.34,.71,fold_smoothing))
			upright = points[bone.parent]+fall.normalized()*segment.length()
			var back := hips.z-height*0.092
			if root.z<data[part.Hips].origin.z and upright.z>back:
				upright.z = lerpf(upright.z,back,smoothstep(0.0,0.14,drop))
			# Keep the outside edge over the moving upper arm. Apply only
			# near the shoulder, so raising an elbow doesn't lift the hem.
			var side := signf(root.x)
			var arm := "Left" if side>0 else "Right"
			if part.has(arm+"Arm") and part.has(arm+"ForeArm"):
				var socket := poses[part[arm+"Arm"]].origin
				var elbow := poses[part[arm+"ForeArm"]].origin
				var pad := cloth_settings.z if side<0 else cloth_settings.w
				var edge := smoothstep(.048,.102,absf(root.x)/height)*(1.-smoothstep(.09,.24,drop))
				var rim := socket.lerp(elbow,clampf(drop*6.,0.,1.))
				var gap := height*(.024+.035*pad)
				upright.x += side*maxf(0.,side*(rim.x-upright.x)+gap)*edge
			hang = 1.0
		elif not hair:
			# Bias the lower hem toward gravity instead of extending the torso lean.
			upright.z = lerpf(upright.z,hips.z,0.27*flex)
			if not has_cape:
				var spread := cloth_settings.z if rest.x<0 else cloth_settings.w
				upright.x += signf(rest.x)*(spread-0.38)*height*0.09*flex
			var sweep := lerpf(lift.y,lift.x,smoothstep(-0.07,0.07,rest.x/height))
			sweep *= flex*smoothstep(0,0.10,(hips.z-upright.z)/height)
			upright += Vector3(0,0.045,-0.092)*sweep*height
		var goal := anchored.lerp(upright,hang*(0.82 if hair else (1.0 if shoulder else 0.98)))
		var sheet:=hair and bone.has("back_fall") and follow_back>0.
		if sheet:
			var drape:Vector3=head+back_frame*(rest-data[part.Head].origin)
			var length_blend:=smoothstep(.06,.26,drop)
			drape.z-=.035*height*length_blend
			drape.y=lerpf(drape.y,upright.y,.58*length_blend)
			goal=goal.lerp(drape,follow_back*hang)
		var p := points[i] if initialized else goal
		var v := speeds[i] if initialized else Vector3.ZERO
		var response := lerpf(36.0,10.0 if hair else 17.0,flex)
		if hair: response = minf(response*hair_settings.z,42.0)
		var drag := lerpf(.65,.91,fold_smoothing)
		if hair:
			var damping := lerpf(.32,1.08,hair_flow.z)
			drag = lerpf(.72,damping,smoothstep(.12,.9,strand_position[i]))
		var sway := hair_settings.y if hair else cloth_settings.x
		var lag := -turn*flex*.42*sway
		if hair:
			lag = -wave[i].y*dt*flex*.88*sway
			var travel := drive-wave[i]
			p += Vector3(travel.x,0,travel.z)*dt*flex*minf(sway,1.)
		p = p.rotated(Vector3.UP,lag)
		for sub in steps:
			v += ((goal-p)*(response*response)-v*(2.0*drag*response))*h
			p += v*h
		var limit := height*flex*(0.21 if hair else 0.093)*minf(sway,1.35)
		p = goal+(p-goal).limit_length(limit)
		if push_hair and hair: contact_weight[i] = 0.
		if hang>0.0:
			var bias := Vector3(rest.x,0,rest.z).normalized()
			if hair:
				var clearance := height*(0.094+0.072*smoothstep(0.22,0.47,drop))*hair_settings.w
				if sheet:
					# Keep even the outer waves behind the moving elbows. The
					# constraint acts only on depth, leaving lateral sway free.
					var depth:=back_frame.z.dot(p-head)
					var limit_z:=-minf(clearance,height*.109)*smoothstep(.0,.12,drop)
					p-=back_frame.z*maxf(0.,depth-limit_z)*follow_back*hang
				p = p.lerp(_outside(p,hips,head,clearance,bias),hang*(1.-follow_back if sheet else 1.))
				if push_hair and chain[i]:
					var push := hang*(1.-exp(-42.*hair_flow.w*dt))
					contact_weight[i] = hang*minf(hair_flow.w,1.)
					p = _hair_contact(i,p,points[bone.parent],arms,push,root.z<data[part.Head].origin.z)
				if rest.z < data[part.Head].origin.z-0.02*height:
					p = p.lerp(_behind_cloth(p),hang)
			else:
				for leg in legs:
					p = p.lerp(_outside(p,leg[0],leg[1],leg[2]*cloth_settings.y,bias),hang)
		if chain[i]:
			var parent: int = bone.parent
			var offset := p-points[parent]
			var length := rest.distance_to(data[parent].origin)
			if length>0.0001:
				# Limit kinks at the scalp. A moving link can swing freely
				# inside a cone around its animated rest direction.
				if hair and flex>0. and strand_position[i]<.43:
					var neutral: Vector3 = poses[base].basis*(rest-data[parent].origin)
					var bound := lerpf(.45,1.48,smoothstep(.0,.43,strand_position[i]))
					var angle := neutral.angle_to(offset)
					if angle>bound and offset.length_squared()>.000001:
						offset = neutral.slerp(offset,bound/angle)
				p = points[parent]+offset.normalized()*clampf(offset.length(),length*0.90,length*1.10)
		points[i] = p
		speeds[i] = v.limit_length(height*1.6)
	if has_cloth and not fitted:
		_fit_garment(legs,hips,arms,dt)
		if not sleeve.is_empty(): _fit_sleeve()
	if push_hair: _fit_hair()
	# Align each joint to its next simulated point. Converting the result
	# back to local space keeps the original bind matrices and vertex weights.
	for i in simulation_order:
		var bone: Dictionary = data[i]
		var parent: int = bone.parent
		var child: int = bone.child
		var basis := poses[parent].basis
		if child>=0:
			var rest_dir: Vector3 = data[child].origin-bone.origin
			var bent := points[child]-points[i]
			if rest_dir.length_squared()>0.000001 and bent.length_squared()>0.000001:
				var follow := poses[bone.anchor].basis
				if bone.kind=="cloth" and bone.root.y > waist+height*0.095:
					follow = Basis.IDENTITY
				var swing := Quaternion((follow*rest_dir).normalized(),bent.normalized())
				basis = Basis(swing)*follow
		# The shared fall uses neighbouring guide weights. Keep their
		# orientations coherent as well so a sharp local bend does not
		# twist a wide ribbon through the next one.
		if bone.has("back_fall") and follow_back>0.:
			var blend:=follow_back*smoothstep(.10,.43,strand_position[i])
			basis=basis.slerp(back_frame,blend*.94)
		if initialized and bone.kind=="cloth" and child>=0:
			var old := rig.get_bone_pose_rotation(i)
			var target := (poses[parent].basis.inverse()*basis).get_rotation_quaternion()
			basis = poses[parent].basis*Basis(old.slerp(target,1.-exp(-27.*dt)).normalized())
		if bone.has("sleeve"):
			# The mesh interpolates adjacent rows directly. A shared basis
			# avoids curling a midpoint back inside the sleeve.
			basis=poses[bone.anchor].basis
		poses[i] = Transform3D(basis,points[i])
		var local := poses[parent].affine_inverse()*poses[i]
		var direct: int = source[i].parent
		if parent!=direct: local.origin -= source[direct].origin-source[parent].origin
		rig.set_bone_pose_position(i,local.origin)
		rig.set_bone_pose_rotation(i,local.basis.get_rotation_quaternion())
	if strap_pivots: preload("res://scripts/strap_fit.gd").follow(self,dt)
	initialized = true
