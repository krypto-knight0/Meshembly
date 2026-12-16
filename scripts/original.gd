extends RefCounted
## Original looping poses. All targets are in unscaled model space, +Z forward.
## Solve once per clip and rig, then let AnimationPlayer interpolate and blend.
const LENGTHS := [7.6,8.4,5.4,7.2,1.14,0.91,.755,.628,1.44,4.25,8.2,6.8]
# Shorter stance phase and a free-flight interval on either side of passing.
const RUN := [
	Vector3(.60,.006,-.08),Vector3(.32,0,0),Vector3(.04,0,.01),Vector3(-.24,.002,.04),
	Vector3(-.52,.014,.19),Vector3(-.79,.041,.54),Vector3(-.97,.094,.86),Vector3(-1.02,.153,1.02),
	Vector3(-.91,.196,1.04),Vector3(-.62,.214,.98),Vector3(-.23,.20,.83),Vector3(.18,.164,.62),
	Vector3(.59,.123,.38),Vector3(.85,.085,.12),Vector3(.97,.048,-.08),Vector3(.86,.022,-.15)]
# One cycle from heel strike to heel strike, including double support.
# Forward position, ankle lift, foot pitch. Cubic interpolation across wrap.
const STEP := [
	Vector3(.94,.006,-.16),Vector3(.76,0,0),Vector3(.55,0,0),Vector3(.34,0,0),
	Vector3(.13,0,0),Vector3(-.08,0,0),Vector3(-.29,0,0),Vector3(-.5,.002,.025),
	Vector3(-.71,.011,.15),Vector3(-.89,.028,.39),Vector3(-.98,.055,.63),Vector3(-.85,.078,.68),
	Vector3(-.45,.076,.52),Vector3(.09,.052,.27),Vector3(.63,.029,.01),Vector3(.94,.016,-.16)]
var bones: Array
var ids := {}
var height: float
var style: int
var locomotion: bool
var walking: bool
var brisk: bool
var running: bool
var low: bool
var peek: float
var waist_garment := false
var hip_pose := false
const LOOKOUT_PITCH:=.46
var toe_lift:=0.
var hip_width := 0.
var palm_axis := Vector3.ZERO
var palms := {}
var face := Vector3.ZERO
var grip_length := 0.
var clasp_height := 0.
var thumb_axis := Vector3.ZERO
var rotation: Array[Quaternion] = []
var origin: Array[Vector3] = []
var targets := {}
var phase: float
var breath: float
var sway: float
var swing: float
var glance: float

func build(mesh: ArrayMesh, index: int) -> Animation:
	hip_pose = index==3
	style = index
	locomotion = style in [4,5,6,7,8]
	walking = style in [4,5]
	running = style in [6,7]
	low = style in [2,8,9]
	brisk = style in [5,7]
	bones = mesh.get_meta("rig")
	height = mesh.get_aabb().size.y
	var clip := Animation.new()
	clip.length = LENGTHS[style]
	clip.loop_mode = Animation.LOOP_LINEAR
	for i in bones.size():
		if bones[i].has("kind") or bones[i].has("digit"): break
		ids[bones[i].name] = i
		var track := clip.add_track(Animation.TYPE_ROTATION_3D if i else Animation.TYPE_POSITION_3D)
		clip.track_set_path(track,NodePath("Rig:"+bones[i].name))
	if style==10 and ids.has("LeftFoot"):
		toe_lift=_heel_raise(mesh)
	if style in [1,10,11]:
		for b in bones:
			if b.name not in ["RightMiddle1","LeftMiddle1"] or not b.has("bend"): continue
			var hand := "LeftHand" if b.left else "RightHand"
			var palm: Vector3 = b.origin-_rest(hand)
			var axis := palm.normalized()
			var hinge: Vector3 = b.bend.slide(axis).normalized()
			if not axis.is_zero_approx() and not hinge.is_zero_approx():
				palms[hand] = Basis(axis,hinge.cross(axis),hinge)
				if style==1 and b.left:
					grip_length = clampf(palm.length()/height,.032,.062)
	if style==1 and ids.has_all(["LeftHand","RightArm","RightForeArm","RightHand"]):
		# Both arms share a single contact point, even when the shoulders roll.
		var reach := _rest("RightArm").distance_to(_rest("RightForeArm"))+_rest("RightForeArm").distance_to(_rest("RightHand"))
		clasp_height = _rest("RightArm").y-reach*.785
	if hip_pose and ids.has("RightHand"):
		hip_width = mesh.get_meta("hip_width",0.)
		var tips := {}
		for b in bones:
			if b.has("digit"): tips[b.name] = b.origin
		if tips.has_all(["RightMiddle1","RightIndex1","RightLittle1"]):
			palm_axis = (tips.RightMiddle1-_rest("RightHand")).normalized()
			thumb_axis = (tips.RightIndex1-tips.RightLittle1).slide(palm_axis).normalized()
			if tips.has_all(["RightThumb1","RightThumb3"]) and not thumb_axis.is_zero_approx():
				# Abduct the thumb towards the index side of the palm. Folding
				# it straight back cancels the metacarpal on short PMX thumbs.
				var bind := Basis(palm_axis,thumb_axis,palm_axis.cross(thumb_axis))
				var local: Vector3 = bind*Vector3(.73,.56,-.38).normalized()
				var axis: Vector3 = (tips.RightThumb3-tips.RightThumb1).normalized()
				if not axis.is_zero_approx():
					clip.set_meta("thumb_open",Quaternion(axis,local.normalized()))
	for bone in bones:
		if ids.has("Hips") and bone.get("kind","")=="cloth" and bone.root.y<_rest("Hips").y+height*.095 and bone.root.y-bone.origin.y>height*.18:
			waist_garment = true
			break
	rotation.resize(ids.size())
	origin.resize(ids.size())
	var frames := 40 if locomotion else roundi(clip.length*16)
	for frame in frames:
		phase = float(frame)/frames
		var t := phase*clip.length
		_pose()
		clip.position_track_insert_key(0,t,origin[0])
		for i in range(1,ids.size()):
			var local := rotation[bones[i].parent].inverse()*rotation[i]
			clip.rotation_track_insert_key(i,t,local.normalized())
	return clip

func _rest(label: String) -> Vector3:
	return bones[ids[label]].origin

func _turn(pitch: float, yaw: float, roll: float) -> Quaternion:
	return Quaternion(Vector3.UP,yaw)*Quaternion(Vector3.BACK,roll)*Quaternion(Vector3.RIGHT,pitch)

func _step(u: float) -> Vector3:
	var curve := RUN if running else STEP
	var v := fposmod(u,1.)*curve.size()
	var j := int(v)
	return curve[j].cubic_interpolate(curve[(j+1)%16],curve[(j+15)%16],curve[(j+2)%16],v-j)

func _aim(label: String, bind: Vector3, direction: Vector3) -> Quaternion:
	var q: Quaternion = bones[ids[label]].stance
	if bind.length_squared()<1e-9 or direction.length_squared()<1e-9: return q
	return Quaternion((q*bind).normalized(),direction.normalized())*q

# Analytic two-link IK. A pole selects the outward elbow or forward knee.
func _reach(a: String,b: String,c: String,start: Vector3,end: Vector3,pole: Vector3):
	var upper := _rest(b)-_rest(a)
	var lower := _rest(c)-_rest(b)
	var delta := end-start
	var axis := delta.normalized()
	var length := clampf(delta.length(),absf(upper.length()-lower.length())+.00001,upper.length()+lower.length())
	var along := (upper.length_squared()-lower.length_squared()+length*length)/(2.*length)
	var bend := sqrt(maxf(0.,upper.length_squared()-along*along))
	var elbow := axis*along+pole.slide(axis).normalized()*bend
	targets[a] = _aim(a,upper,elbow)
	targets[b] = _aim(b,lower,axis*length-elbow)

# Compute the lift once per clip from the support point of the pitched
# sole. Ankle origins and toe lengths differ considerably among imports.
func _heel_raise(mesh:ArrayMesh)->float:
	var id:int=ids.LeftFoot
	# PMX shoes can be skinned to a toe or a rotation copy beneath the ankle.
	var follows:=PackedByteArray()
	follows.resize(bones.size())
	for j in bones.size():
		var parent:int=bones[j].parent
		if j==id or (parent>=0 and follows[parent]): follows[j]=1
	var pivot:=_rest("LeftFoot")
	var rot:=Quaternion(Vector3.RIGHT,LOOKOUT_PITCH)
	var flat:=INF
	var pitched:=INF
	for i in mesh.get_surface_count():
		var a:=mesh.surface_get_arrays(i)
		if a[Mesh.ARRAY_BONES]==null: continue
		var js:PackedInt32Array=a[Mesh.ARRAY_BONES]
		var ws:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		var vs:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		for j in js.size():
			if ws[j]<.5 or js[j]>=follows.size() or not follows[js[j]]: continue
			var p:=vs[j/4]-pivot
			if p.length()>height*.22: continue
			flat=minf(flat,p.y)
			pitched=minf(pitched,(rot*p).y)
	if is_inf(flat): return height*.026
	return clampf(flat-pitched,0.,height*.085)

func _legs():
	if not ids.has_all(["Hips","LeftThigh","RightThigh","LeftShin","RightShin","LeftFoot","RightFoot"]):
		origin[0] = Vector3.ZERO
		return
	var offset := Vector3.ZERO
	if running:
		offset.x = height*(.009 if brisk else .013)*sin(phase*TAU+.54)
		offset.y = height*(-.019-.020*cos(phase*TAU*2.-1.47) if brisk else -.010-.029*cos(phase*TAU*2.-1.47))
	elif low:
		# Balance over the insteps. Lower proportionally to the legs so long
		# and short rigs reach a similar squat without moving the soles.
		var leg := _rest("LeftThigh").y-_rest("LeftFoot").y
		offset = Vector3(.011*sway+.008, .004*breath, -.068+.003*sway)*height
		offset.y -= leg*.495
		if style==8:
			# Shift over the support foot just before the passing foot lifts.
			offset.x = height*.031*sin(phase*TAU+.19)
			offset.y = leg*(-.435-.014*cos(phase*TAU*2.-.6))
			offset.z = height*(-.060+.004*sin(phase*TAU*2.))
		elif style==9:
			offset += Vector3(.036*peek, .028*peek, .008*peek)*height
	elif locomotion:
		offset.x = height*(.016 if brisk else .020)*sin(phase*TAU+.10)
		# Accept weight just after heel contact, then rise over the
		# supporting leg. The reach limit below keeps both soles grounded.
		offset.y = height*(-.011-.009*cos(phase*TAU*2.-1.11))
	else:
		offset.x = height*(sway*.019+(.008 if style==0 else -.006))
		if style==10:
			offset.x = height*(-.031+.008*sway)
			offset.z = height*(-.012+.005*breath)
		if style==11: offset.x = height*(-.024+.015*sway)
		offset.y = height*(-.006+.0014*breath-.001*sway*sway)
		if style==10: offset.y-=height*.012
		if hip_pose: offset.x = height*(-.052+.009*sway)
	var hips: Vector3 = _rest("Hips") if ids.has("Hips") else Vector3.ZERO
	var pelvis: Quaternion = targets.Hips
	var feet := {}
	var sockets := {}
	for side in [1.,-1.]:
		var key := "Left" if side>0 else "Right"
		var hip := _rest(key+"Thigh")
		var knee := _rest(key+"Shin")
		var ankle := _rest(key+"Foot")
		var socket := hips+pelvis*(hip-hips)
		var length := hip.distance_to(knee)+knee.distance_to(ankle)
		var step := _step(phase+(0. if side>0 else .5)) if locomotion else Vector3.ZERO
		var spread: float = .008 if locomotion else .024
		var stagger := 0.
		if style<4:
			spread = [.024,.027,.021,.029][style]
			stagger = [.029,-.01,.042,.045][style]
		if style==10:
			spread = .024
			stagger = -.143 if side>0. else -.051
			if side>0.:
				step.z=LOOKOUT_PITCH
				step.y=toe_lift/height
		if style==11:
			spread = .031
			stagger = .028
		if style==9:
			spread = .021
			stagger = .042
		if style==8:
			spread = .005
			step.y *= .43
			step.z *= .32
		var foot := Vector3(hip.x+side*spread*height,ankle.y+step.y*height,hip.z+side*stagger*height)
		if walking or running:
			# Feet travel on narrow parallel tracks. Allow a little extra
			# room for the passing shoe only while it is off the ground.
			var half_width := absf(_rest("LeftThigh").x-_rest("RightThigh").x)*.28
			var track := clampf(half_width/height,.028,.034)
			if running: track *= .91 if brisk else .94
			foot.x = hips.x+side*height*(track+.005*smoothstep(.01,.06,step.y))
		var stride := .39 if brisk else .318
		if running: stride = .53 if brisk else .445
		if style==8: stride = .185
		foot.z += step.x*length*stride
		var toe_out := .064 if locomotion else .115
		if running: toe_out = .035
		if low: toe_out = .12 if style==8 else .21
		targets[key+"Foot"] = _turn(step.z,side*toe_out,0.)
		feet[key] = foot
		sockets[key] = socket
		# Limit pelvis height using the more extended leg. This keeps the
		# support ankle planted even on short-legged or wide-stance models.
		var planar := Vector2(socket.x+offset.x-foot.x,socket.z+offset.z-foot.z)
		var reach := sqrt(maxf(0.,length*length*.998-planar.length_squared()))
		offset.y = minf(offset.y,foot.y+reach-socket.y)
	origin[0] = offset
	for key in feet:
		var side := 1. if key=="Left" else -1.
		var knee_out := -.045 if walking else .16
		if running: knee_out = -.021
		if low: knee_out = .083 if style==8 else .167
		_reach(key+"Thigh",key+"Shin",key+"Foot",sockets[key]+offset,feet[key],Vector3(side*knee_out,0,1))

# The head can come after the arms in the skeleton. Follow the spine from
# the root using this frame's targets before solving either arm.
func _joint_position(label:String) -> Vector3:
	var i: int = ids[label]
	var pos := origin[0]
	while i>0:
		var parent: int = bones[i].parent
		var q: Quaternion = targets.get(bones[parent].name,Quaternion.IDENTITY)
		pos += q*(bones[i].origin-bones[parent].origin)
		i = parent
	return pos

func _palm(hand: String, fore: Vector3, direction: Vector3, inward: Vector3, roll: float):
	var axis := direction.normalized()
	if palms.has(hand):
		var normal := inward.slide(axis).normalized()
		var frame := Basis(axis,normal,axis.cross(normal))
		targets[hand] = (frame*palms[hand].transposed()).orthonormalized().get_rotation_quaternion()
	else:
		targets[hand] = Quaternion(axis,roll)*_aim(hand,fore,axis)

# A shortest arc from a lowered arm to a raised one passes near 180
# degrees. Small wrist changes there can spin the cuff around its axis.
# Carry the idle outside of the sleeve along the bend with a second axis.
func _raised_forearm(label:String,bind:Vector3):
	var idle:Quaternion=bones[ids[label]].stance
	var down:Vector3=(idle*bind).normalized()
	var up:Vector3=(targets[label]*bind).normalized()
	if down.is_zero_approx() or up.is_zero_approx(): return
	var outer:=Vector3.RIGHT.slide(down).normalized()
	var facing:=Vector3.RIGHT.slide(up).normalized()
	if outer.is_zero_approx() or facing.is_zero_approx(): return
	var rest:=Basis(down,outer,down.cross(outer))
	var lifted:=Basis(up,facing,up.cross(facing))
	targets[label]=(lifted*rest.transposed()).orthonormalized().get_rotation_quaternion()*idle

func _arm(key: String,start: Vector3):
	var a := key+"Arm"
	var b := key+"ForeArm"
	var c := key+"Hand"
	if not ids.has(b) or not ids.has(c): return
	var side := 1. if key=="Left" else -1.
	var arm := _rest(b)-_rest(a)
	var fore := _rest(c)-_rest(b)
	var broad := absf(arm.normalized().x)
	var coat := .018 if bones[ids[a]].stance.get_angle()<.66 else 0.
	var wrist := Vector3.ZERO
	if style==10 and side<0:
		# Shade the eyes while scanning. Follow the gaze through the sweep
		# and leave space ahead of the brow for bangs and headwear.
		var head: Quaternion = targets.Head
		wrist=face+head*Vector3(-.064,.079+.002*breath,.108)*height
		_reach(a,b,c,start,wrist,Vector3(-1.,-.37,.78))
		_raised_forearm(b,fore)
		_palm(c,fore,head*Vector3(1.,.165,.13),head*Vector3(0.,-1.,-.3),-.8)
	elif style==10:
		# Keep the elbow near the ribs, reaching out from the forearm.
		# Lift the knuckles while keeping the palm toward the ground.
		var chest:Quaternion=targets.Spine
		var sweep:=.045*sway+.045*glance
		targets[a]=_aim(a,arm,chest*Vector3(.49+sweep,-.91,.235))
		targets[b]=_aim(b,fore,chest*Vector3(.74+sweep,-.67,.62))
		# Carry the wrist along the forearm. The fingers finish the upward arc.
		_palm(c,fore,Vector3(1.,-.325+.035*breath,.50+sweep),Vector3(-.12,-1.,.14),1.3)
	elif style==11 and side>0:
		# Two fingertips at the earpiece, elbow down and out.
		var head: Quaternion = targets.Head
		wrist = face+head*Vector3(.094+.003*breath,-.013,.042)*height
		_reach(a,b,c,start,wrist,Vector3(.64,-.82,.78))
		_raised_forearm(b,fore)
		_palm(c,fore,head*Vector3(-.32,.93,-.26),head*Vector3(-1.,0.,0.),.4)
	elif hip_pose and side<0:
		var hip: Vector3 = _rest("Hips")+targets.Hips*(_rest(key+"Thigh")-_rest("Hips"))+origin[0]
		# Seat the heel of the palm above the outside of the pelvis. Aim the
		# metacarpals around the waist, then roll the palm towards the body.
		var rise := clampf((_rest("Hips").y-_rest("RightThigh").y)/height*.50+.034,.066,.086)
		var width := .067 if waist_garment else (.039 if palm_axis.is_zero_approx() else .053)
		if hip_width>0.: width = hip_width+(.014 if waist_garment else .002)
		var reach_bias := smoothstep(1.05,1.42,fore.length()/maxf(.0001,arm.length()))
		rise -= .014*reach_bias
		wrist = hip+targets.Hips*Vector3(-width,rise+.0015*breath,.002 if waist_garment else -.006)*height
		# A bulky jacket pushes the wrist outside the shoulder line. In
		# that case bias the elbow farther back so it can still drop.
		var spread := smoothstep(.025,.082,(start.x-wrist.x)/height)
		wrist.z += .009*height*reach_bias
		_reach(a,b,c,start,wrist,Vector3(-1.+.16*spread,-.87,-.69-.22*spread+.038*breath))
		var direction: Vector3 = targets.Hips*Vector3(.19 if palm_axis.is_zero_approx() else .093,-.68,.74).normalized()
		if palm_axis.is_zero_approx() or thumb_axis.is_zero_approx():
			targets[c] = _aim(c,fore,direction)
		else:
			var up: Vector3 = (targets.Hips*Vector3(-.12,1.,0.)).slide(direction).normalized()
			var bind := Basis(palm_axis,thumb_axis,palm_axis.cross(thumb_axis))
			var hand := Basis(direction,up,direction.cross(up))
			targets[c] = (hand*bind.transposed()).orthonormalized().get_rotation_quaternion()
	elif running:
		var drive := -side*swing
		var angle := drive*(.86 if brisk else .71)-.39
		var bend := 1.54+.19*drive+.075*sin(phase*TAU*2.-.8)
		var across := .05+.30*drive
		targets[a] = _aim(a,arm,Vector3(side*(.26-.11*drive),-cos(angle),sin(angle)))
		targets[b] = _aim(b,fore,Vector3(-side*across,-cos(angle+bend),sin(angle+bend)))
		targets[c] = _aim(c,fore,Vector3(-side*across,-cos(angle+bend-.12),sin(angle+bend-.12)))
	elif low:
		# Let the forearms counterbalance the deeper hip fold. Stagger the
		# wrists with the feet and keep the hands clear of the rising knees.
		var angle := -.16+side*.17+.025*breath
		var fore_angle := 1.76+side*.14+.028*sway
		if style==8:
			angle = -.13-.29*side*swing
			fore_angle = 1.78-.22*side*swing
		elif style==9:
			angle += .14*side*peek
			fore_angle += .21*peek
		targets[a] = _aim(a,arm,Vector3(side*.30,-cos(angle),sin(angle)))
		targets[b] = _aim(b,fore,Vector3(-side*.30,-cos(fore_angle),sin(fore_angle)))
		targets[c] = _aim(c,fore,Vector3(-side*.25,.065+.14*side,1.))
	elif style==1 and clasp_height!=0.:
		var pelvis: Quaternion = targets.Hips
		# Leave room for the gripping palm between the wrist and the back.
		var depth := .142 if waist_garment else .112
		wrist = _rest("Hips")+origin[0]+pelvis*Vector3(-.01,0.,-depth)*height
		wrist.y = clasp_height+origin[0].y+height*.002*breath
		if side<0:
			var down: Vector3 = pelvis*Vector3(.52,-1.,-.18).normalized()
			# The right hand hangs loose with its palm facing behind the body.
			_palm(c,fore,down,pelvis*Vector3.FORWARD,-2.47)
		else:
			# Approach the other wrist from the body side. The thumb runs
			# up the forearm and the fingers hook out around the far edge.
			var along := Vector3(-.84,-.54,0.).normalized()
			var normal := Vector3.FORWARD
			var reach := grip_length*.68 if grip_length>0. else .048
			wrist -= pelvis*(along*reach+normal*.024)*height
			_palm(c,fore,pelvis*along,pelvis*normal,1.84)
		_reach(a,b,c,start,wrist,Vector3(side*1.1,-1.,-.45))
	else:
		var drive := -side*swing if locomotion else .055*sin(phase*TAU*2.+side)+side*.058
		var angle := drive-.115
		var bend := .24+.045*breath
		var spread := .24+.056*broad+.028*side*sway+coat*3.
		if walking:
			# Let the elbow flex on the forward swing and open behind the hip.
			angle = drive*(.43 if brisk else .31)-(.15 if brisk else .095)
			bend = (.43 if brisk else .275)+.11*drive
			spread -= .055+.035*maxf(0.,drive)
		var upper := Vector3(side*spread,-cos(angle),sin(angle))
		var lower := Vector3(side*(.22 if waist_garment else .088),-cos(angle+bend),sin(angle+bend))
		targets[a] = _aim(a,arm,upper)
		targets[b] = _aim(b,fore,lower)
		var trail := angle+.49*bend-.075*sin(phase*TAU)*side
		targets[c] = _aim(c,fore,Vector3(-side*.02,-cos(trail),sin(trail)))

func _pose():
	var u := phase*TAU
	breath = sin(2.*u-.36)+.18*sin(4.*u+.2)
	sway = sin(u-.6)+.18*sin(2.*u+.3)
	glance = smoothstep(.09,.21,phase)-smoothstep(.32,.49,phase)-.74*(smoothstep(.58,.69,phase)-smoothstep(.78,.94,phase))
	peek = 0.
	if style==9:
		peek = smoothstep(.15,.40,phase)*(1.-smoothstep(.56,.82,phase))
	swing = cos(u+(.66 if running else -.27))
	var yaw := .068*sway if not locomotion else -.118*cos(u)
	var roll := -.041*sway if not locomotion else .055*sin(u-.19)
	var chest := -.085*sway if not locomotion else (.18 if brisk else .135)*swing
	var lean := .04+.022*breath if not locomotion else (.115 if brisk else .065)+.016*sin(2.*u)
	var tilt := .042*sway if not locomotion else -.054*sin(u-.45)
	if hip_pose:
		roll = -.116-.016*sway
		tilt = .108+.024*sway
		chest += .132
		yaw = -.08+.035*sway
		lean += .024
	if walking:
		# Oppose shoulder and pelvis rotation through heel strike. Keep the
		# head steadier than the chest as weight passes over the stance foot.
		yaw = -(.156 if brisk else .137)*cos(u+.08)
		chest = (.232 if brisk else .188)*cos(u-.20)
		roll = .038*sin(u-.12)
		tilt = -.042*sin(u-.31)
	elif low:
		lean = .78+.022*breath-.095*peek
		tilt = -.04*sway-.27*peek
		yaw = -.105+.025*sway
		chest = .13-.048*sway+.12*peek
		if style==8:
			lean = .74+.022*sin(2.*u-.45)
			roll = .042*sin(u-.1)
			tilt = -.054*sin(u-.3)
			yaw = -.106*cos(u+.06)
			chest = .155*swing
	elif running:
		chest = (.34 if brisk else .27)*swing
		yaw = -(.216 if brisk else .18)*cos(u+.9)
		roll = .049*sin(u+.48)
		lean = (.625 if brisk else .29)+.034*sin(2.*u-.55)
		tilt = -.072*sin(u+.27)
	elif style==10:
		yaw = .13+.027*sway
		roll = .086+.013*sway
		chest = -.14+.045*sway
		lean = .335+.024*breath+.03*glance
		tilt = -.07+.018*sway
	elif style==11:
		yaw = -.116+.038*sway
		roll = -.052+.018*sway
		chest = .089+.06*glance
		lean = .035+.021*breath
		tilt = -.045+.014*breath
	elif style==1:
		lean = -.028+.014*breath
		yaw = .044+.028*sway
		chest = -.055-.036*sway
		roll *= .5
		tilt *= .5
	targets.Hips = _turn(.13 if style==10 else 0.,yaw,roll)
	# Hinge at the waist in crouch, then straighten the upper back.
	targets.Spine02 = _turn(lean*(.96 if low or style==10 else .38),lerpf(yaw,chest,.4),lerpf(roll,tilt,.55))
	targets.Spine01 = _turn(lean*(1. if low or style==10 else .75),lerpf(yaw,chest,.83),tilt*.8)
	targets.Spine = _turn(lean*(.87 if low else 1.),chest,tilt)
	var look := chest*.25+(.046*sin(u+.6) if locomotion else glance*(.48 if style==1 else .32))
	var nod := .013*sin(2.*u-.8) if locomotion else .047*sin(2.*u+.55)-.028*glance
	if style==10:
		look = -.06+.42*glance
		nod = -.056+.022*breath+.028*glance
	if style==11:
		look = -.17+.14*glance
		nod = .027+.034*breath+.04*sin(4.*u)*maxf(0.,glance)
	if running: nod += .105 if brisk else .079
	if style==9: look = .48*peek+.05*sway
	targets.neck = _turn(lean*.5+nod*.5,lerpf(chest,look,.55),tilt*.65)
	targets.Head = _turn(nod,look,.015*sin(u) if locomotion else -.053*glance-.027*sway)
	if style==11: targets.Head = _turn(nod,look,-.109+.025*sway)
	for side in [1.,-1.]:
		var shrug := .025*sin(2.*u-.45) if not locomotion else .018*sin(2.*u)
		targets[("Left" if side>0 else "Right")+"Shoulder"] = _turn(lean,chest,tilt+side*shrug)
	if style==10:
		targets.RightShoulder = _turn(lean,chest+.14,tilt-.085)
		targets.LeftShoulder = _turn(lean,chest-.025,tilt-.02)
	if hip_pose:
		# Retract the clavicle a little as the elbow moves behind the waist.
		targets.RightShoulder = _turn(lean,chest-.20,tilt+.075)
	_legs()
	if style in [10,11]: face = _joint_position("Head")
	rotation[0] = Quaternion.IDENTITY
	for i in range(1,ids.size()):
		var bone: Dictionary = bones[i]
		var parent: int = bone.parent
		var name: String = bone.name
		origin[i] = origin[parent]+rotation[parent]*(bone.origin-bones[parent].origin)
		if name in ["LeftArm","RightArm"]: _arm(name.trim_suffix("Arm"),origin[i])
		if bone.has("driver"):
			rotation[i] = rotation[parent].slerp(rotation[bone.driver],bone.get("follow",.5))
		else:
			rotation[i] = targets.get(name,bone.stance)
