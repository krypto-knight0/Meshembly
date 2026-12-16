extends RefCounted
## Keep the native finger weights and animate local hinge angles. Derive the
## curl plane from each hand, so it follows wrist rotations and mirrored rigs.
const DIGITS := ["Thumb","Index","Middle","Ring","Little"]
const LABELS := [["親指","thumb"],["人指","人差指","人差し指","index"],["中指","middle"],["薬指","藥指","ring"],["小指","little","pinky"]]

static func retain(bones: Array, remap: Dictionary, names: Dictionary, origins: PackedVector3Array, parents: PackedInt32Array, hands: Dictionary):
	var labels := {}
	for label in names:
		var key: String = label
		for n in 4: key = key.replace("０１２３"[n],str(n))
		labels[key] = names[label]
	for side in ["Left","Right"]:
		if not hands.has(side+"Hand"): continue
		var wrist: int = hands[side+"Hand"]
		var jp := "左" if side=="Left" else "右"
		var prefix: String = side.to_lower()
		var chains := []
		for digit in 5:
			var ids := []
			for n in 4:
				for alias in LABELS[digit]:
					var part: String = alias+str(n)
					for key in [jp+part,prefix+part,prefix+"hand"+part,part+prefix[0],prefix[0]+part]:
						if not labels.has(key): continue
						var id: int = labels[key]
						if remap.has(id) or id in ids: continue
						var parent := parents[id]
						for depth in 6:
							if parent==wrist or parent<0 or parent>=parents.size(): break
							parent = parents[parent]
						if parent==wrist: ids.append(id)
			chains.append(ids.slice(0,3))
		var hinge := Vector3.FORWARD
		if chains[1] and chains[4]:
			hinge = (origins[chains[4][0]]-origins[chains[1][0]]).normalized()
		if side=="Right": hinge = -hinge
		if hinge.is_zero_approx(): continue
		for digit in 5:
			var chain: Array = chains[digit]
			if chain.size()<2: continue
			var parent: int = remap[wrist]
			for j in chain.size():
				var id: int = chain[j]
				var k := mini(j,chain.size()-2)
				var axis := (origins[chain[k+1]]-origins[chain[k]]).normalized()
				var bend := hinge.slide(axis).normalized()
				if digit==0 and chains[1]:
					bend = axis.cross(origins[chains[1][0]]-origins[id]).normalized()
				if bend.is_zero_approx(): break
				remap[id] = bones.size()
				bones.append({"name":side+DIGITS[digit]+str(j+1),"parent":parent,"origin":origins[id],
					"digit":digit,"segment":j,"bend":bend,"left":side=="Left"})
				parent = remap[id]

static func animate(clip: Animation, bones: Array, action: int):
	var fan:=Vector3.ZERO
	if action==10:
		for b in bones:
			if b.name=="LeftMiddle1" and b.has("bend"):
				var finger:Vector3=b.origin-bones[b.parent].origin
				fan=b.bend.cross(finger).normalized()
				break
	for bone in bones:
		if not bone.has("digit"): continue
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track,NodePath("Rig:"+bone.name))
		var digit: int = bone.digit
		var segment: int = bone.segment
		var strength: float = [.47,.78,.91,1.03,1.14][digit]
		var joint: float = [.72,1.06,.64][segment] if digit else [.58,.83,.62][segment]
		for frame in 24:
			var t := frame/24.
			var wave := sin(t*TAU+float(digit)*.19-segment*.14+(0. if bone.left else PI))
			var curl := .42+.07*wave
			match action:
				4,5: curl = .47+.105*wave
				6,7: curl = .89+.10*wave
				2,8,9: curl = .52+.09*wave
				1: curl = (1.36 if digit else .84) if bone.left else .32+.035*wave
				10:
					if digit==0: curl = .21 if bone.left else .48
					elif bone.left:
						# Extend most at the knuckle. Stagger the four arcs and
						# soften the last joint so the tips never hook upward.
						var lift:float=[0.,1.,.94,.83,.72][digit]
						curl=([-.40,-.096,.045][segment]*lift+.012*wave)/(joint*strength)
					elif segment==0: curl = -.095+.018*wave
					else: curl = [.0,.08,.09,.12,.16][digit]+.014*wave
				11:
					if bone.left: curl = [.51,.14,.18,.53,.69][digit]+.022*wave
				3:
					if not bone.left:
						# Let the index lie loose while the outer fingers drape
						# a little farther around the hip. Keep the thumb soft.
						curl = [.46,.245,.29,.345,.405][digit]+.015*wave
						if digit and segment==0: curl *= .83
			var angle := curl*joint*strength
			var q := Quaternion(bone.bend,angle)
			if action==10 and bone.left and segment==0 and not fan.is_zero_approx():
				var angle_out:float=[.23,.19,.035,-.105,-.265][digit]
				q=Quaternion(fan,angle_out*(1.+.06*wave))*q
			if action==3 and not bone.left and digit==0 and segment==0:
				# Hold the thumb apart without stretching the web of the hand.
				q = clip.get_meta("thumb_open",Quaternion.IDENTITY)*q
			clip.rotation_track_insert_key(track,t*clip.length,q)
