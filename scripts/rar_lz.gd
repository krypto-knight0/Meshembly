extends RefCounted
## Bounded RAR5 and RAR 2.9 LZ bitstream reader for individual archive entries.
## Canonical Huffman codes are expanded to a direct table so PNG and JPEG
## literals need just one lookup. Low four bits hold the consumed bit count.
var stream: PackedByteArray
var bit := 0
var limit := 0
var error := ""
var old := false
var sizes := PackedByteArray()
var codes := PackedInt32Array()
var distance := PackedInt32Array()
var tails := PackedInt32Array()
var lengths := PackedInt32Array()
var low := 0
var repeats := 0
var filters := []

func _read(width: int) -> int:
	if bit+width>limit:
		error = "Truncated RAR bitstream."
		return 0
	var x := 0
	while width>0:
		var take := mini(width,8-(bit&7))
		x = (x<<take) | ((stream[bit>>3]>>(8-(bit&7)-take))&((1<<take)-1))
		bit += take
		width -= take
	return x

func _table(lens: PackedByteArray) -> PackedInt32Array:
	var table := PackedInt32Array()
	table.resize(32768)
	var next := 0
	for width in range(1,16):
		var span := 1<<(15-width)
		for symbol in lens.size():
			if lens[symbol]!=width: continue
			if next+span>32768:
				error = "Invalid RAR code table."
				return table
			var pair := (symbol<<4)|width
			for j in range(next,next+span): table[j] = pair
			next += span
	return table

func _symbol(table: PackedInt32Array) -> int:
	if error or bit>=limit:
		error = "Truncated RAR code."
		return 0
	var i := bit>>3
	var x := (stream[i]<<16)|(stream[i+1]<<8)|stream[i+2]
	var pair := table[(x>>(9-(bit&7)))&32767]
	bit += pair&15
	if not pair or bit>limit: error = "Invalid RAR symbol."
	return pair>>4

func _tables() -> bool:
	var reuse := false
	if old:
		if _read(1):
			error = "RAR PPM compression is unsupported. Please use ZIP."
			return false
		reuse = _read(1)!=0
		repeats = 0
		low = 0
	var meta := PackedByteArray()
	while meta.size()<20 and not error:
		var width := _read(4)
		var run := _read(4) if width==15 else 0
		if run: meta.resize(meta.size()+run+2)
		else: meta.append(width)
	if error: return false
	var decoder := _table(meta.slice(0,20))
	var n := 404 if old else 430
	var lens := PackedByteArray()
	while lens.size()<n and not error:
		var v := _symbol(decoder)
		if v<16:
			if reuse and sizes: v = (v+sizes[lens.size()])&15
			lens.append(v)
		else:
			var count := 11+_read(7) if v&1 else 3+_read(3)
			if v<18 and lens.is_empty(): return false
			var fill := lens[-1] if v<18 else 0
			for i in mini(count,n-lens.size()): lens.append(fill)
	if error: return false
	sizes = lens
	var a := 299 if old else 306
	var b := 359 if old else 370
	var c := 376 if old else 386
	codes = _table(lens.slice(0,a))
	distance = _table(lens.slice(a,b))
	tails = _table(lens.slice(b,c))
	lengths = _table(lens.slice(c))
	return error.is_empty()

func _length(slot: int) -> int:
	if slot<8: return slot+2
	var bits := (slot>>2)-1
	return 2+((4+(slot&3))<<bits)+_read(bits)

func _distance() -> int:
	var slot := _symbol(distance)
	if slot<4: return slot+1
	var width := (slot>>1)-1
	var base := (2+(slot&1))<<width
	if old and slot>=34:
		width = 16 if slot<48 else 18
		base = (131072+(slot-34)*65536) if slot<48 else (1048576+(slot-48)*262144)
	if width<4: return base+1+_read(width)
	base += _read(width-4)<<4
	if repeats:
		repeats -= 1
	else:
		var nibble := _symbol(tails)
		if nibble==16: repeats = 15
		else: low = nibble
	return base+low+1

func _number() -> int:
	var n := 0
	for j in 1+_read(2): n |= _read(8)<<(8*j)
	return n

func _filter(at: int, size: int) -> bool:
	var start := at+_number()
	var count := _number()
	var mode := _read(3)
	if mode!=0:
		error = "Unsupported RAR filter. Please use ZIP."
		return false
	if filters.size()>=4096 or count<=0 or start+count>size: return false
	if filters and start<filters[-1].end: return false
	filters.append({"start":start,"end":start+count,"channels":1+_read(5)})
	return true

func unpack(raw: PackedByteArray, size: int, legacy: bool) -> PackedByteArray:
	old = legacy
	var output := PackedByteArray()
	if output.resize(size)!=OK: return []
	var recent := PackedInt32Array([0,0,0,0])
	var length := 0
	var cursor := 0
	var offset := 0
	var last := false
	var blocks := 0
	stream = raw
	stream.resize(raw.size()+3)
	while not last:
		blocks += 1
		if blocks>4096 or offset>=raw.size(): return []
		if old:
			limit = raw.size()*8
			bit = offset*8
			if not _tables(): return []
			last = true
		else:
			var flags := stream[offset]
			var width := 1+((flags>>3)&3)
			if width>3 or offset+2+width>raw.size(): return []
			var check := flags^0x5a^stream[offset+1]
			var count := 0
			for j in width:
				var v := stream[offset+2+j]
				count |= v<<(8*j)
				check ^= v
			if check or not count: return []
			bit = (offset+2+width)*8
			offset = (bit>>3)+count
			if offset>raw.size(): return []
			limit = offset*8-7+(flags&7)
			last = (flags&64)!=0
			if flags&128 and not _tables(): return []
		if codes.is_empty(): return []
		var repeat_code := 258 if old else 257
		while bit<limit:
			var i := bit>>3
			var x := (stream[i]<<16)|(stream[i+1]<<8)|stream[i+2]
			var pair := codes[(x>>(9-(bit&7)))&32767]
			bit += pair&15
			if not pair or bit>limit: return []
			var sym := pair>>4
			if sym<256:
				if cursor>=size: return []
				output[cursor] = sym
				cursor += 1
				continue
			if sym==256:
				if old:
					if _read(1):
						offset = (bit+7)>>3
						last = false
					break
				if not _filter(cursor,size) or error: return []
				continue
			if old and sym==257:
				error = "RAR virtual machine filters are unsupported. Please use ZIP."
				return []
			if sym!=repeat_code:
				var slot := sym-repeat_code-1
				var index := 3
				var back := 0
				if slot<4:
					index = slot
					back = recent[index]
					length = _length(_symbol(lengths))
				elif old and sym<271:
					var k := sym-263
					back = 1+int([0,4,8,16,32,64,128,192][k])+_read([2,2,3,4,5,6,6,6][k])
					length = 2
				else:
					length = _length(sym-271)+1 if old else _length(sym-262)
					back = _distance()
					if not old and back>256: length += 1
					if back>8192 or (old and back==8192): length += 1
					if back>262144 or (old and back==262144): length += 1
				for j in range(index,0,-1): recent[j] = recent[j-1]
				recent[0] = back
			var source := cursor-recent[0]
			if error or source<0 or source>=cursor or cursor+length>size: return []
			for j in length: output[cursor+j] = output[source+j]
			cursor += length
	if cursor!=size or error: return []
	for f in filters:
		var deltas := output.slice(f.start,f.end)
		var index := 0
		for channel in f.channels:
			var value := 0
			for i in range(f.start+channel,f.end,f.channels):
				value = (value-deltas[index])&255
				output[i] = value
				index += 1
	return output
