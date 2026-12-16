extends RefCounted
## Random access to individual RAR entries. No extraction to filesystem,
## no external tools, and no archive-supplied executable filters.
var error := ""
var file: FileAccess
var records := {}
var header: PackedByteArray
var cursor := 0
var legacy := false
var crc_table := PackedInt64Array()
var names := PackedStringArray()
var expanded := 0
const MAX_ITEM := 128*1024*1024
const MAX_TOTAL := 384*1024*1024

func _crc(bytes: PackedByteArray) -> int:
	var c := 0xffffffff
	for b in bytes: c = crc_table[(c^b)&255]^(c>>8)
	return c^0xffffffff

func _num() -> int:
	var n := 0
	for i in 9:
		if cursor>=header.size(): break
		var b := header[cursor]
		cursor += 1
		n |= (b&127)<<(7*i)
		if b<128: return n
	error = "Invalid RAR header."
	return 0

func _record(label: String, stored: int, size: int, compressed: bool, checksum: int):
	if stored>MAX_ITEM or size>MAX_ITEM or size>MAX_TOTAL-expanded:
		error = "RAR exceeds the 128 MB file or 384 MB unpacked limit."
		return
	expanded += size
	if label in records or label.is_empty() or label.length()>1024:
		error = "Duplicate or invalid RAR filename."
		return
	records[label] = [file.get_position(),stored,size,compressed,checksum]
	names.append(label)

func _modern() -> int:
	if file.get_length()-file.get_position()<6: return -1
	var check := file.get_32()
	var start := file.get_position()
	header = file.get_buffer(4)
	cursor = 0
	var count := _num()
	if error or count<2 or count>1024*1024: return -1
	file.seek(start)
	header = file.get_buffer(count+cursor)
	if header.size()!=count+cursor or _crc(header)!=check: return -1
	var kind := _num()
	var flags := _num()
	var extra := _num() if flags&1 else 0
	var stored := _num() if flags&2 else 0
	if error or flags&24 or extra>count: return -1
	if kind==5: return -2
	if kind==4:
		error = "Encrypted RAR files are unsupported."
		return -1
	if kind==1 and _num()&5:
		error = "Use a single-volume non-solid RAR or ZIP."
		return -1
	if kind!=2: return stored
	var attrs := _num()
	var size := _num()
	_num()
	if attrs&2: cursor += 4
	var checksum := -1
	if attrs&4:
		if cursor+4>header.size(): return -1
		checksum = header.decode_u32(cursor)
		cursor += 4
	var codec := _num()
	_num()
	var n := _num()
	if error or attrs&8 or n<=0 or n>4096 or cursor+n>header.size()-extra: return -1
	if attrs&1: return stored
	var label := header.slice(cursor,cursor+n).get_string_from_utf8()
	cursor = header.size()-extra
	while cursor<header.size():
		var span := _num()
		if error or span<=0 or span>header.size()-cursor: return -1
		var end := cursor+span
		var tag := _num()
		if error or cursor>end: return -1
		if tag==1 or tag==5:
			error = "Encrypted or linked RAR entries are unsupported."
			return -1
		cursor = end
	if (codec&127)!=0 and codec&896:
		error = "Unsupported RAR compression version. Please use a non-solid RAR5 or ZIP."
		return -1
	_record(label,stored,size,(codec&896)!=0,checksum)
	return stored

func _legacy() -> int:
	var pos := file.get_position()
	if file.get_length()-pos<7: return -1
	var check := file.get_16()
	var kind := file.get_8()
	var flags := file.get_16()
	var count := file.get_16()
	if count<7: return -1
	file.seek(pos)
	header = file.get_buffer(count)
	if header.size()!=count or _crc(header.slice(2))&65535!=check: return -1
	if kind==0x7b: return -2
	if kind==0x73 and flags&0x89: return -1
	if flags&0x8000 and count<11: return -1
	var stored := header.decode_u32(7) if flags&0x8000 else 0
	if kind!=0x74: return stored
	if count<32 or flags&0x417: return -1
	if (flags&224)==224: return stored
	var n := header.decode_u16(26)
	if 32+n>count: return -1
	var label := header.slice(32,32+n).get_string_from_ascii()
	if flags&512:
		var raw := header.slice(32,32+n)
		var split := raw.find(0)
		label = raw.get_string_from_utf8() if split<0 else raw.slice(0,split).get_string_from_ascii()
	if header[25]!=48 and header[24] not in [29,36]: return -1
	_record(label,stored,header.decode_u32(11),header[25]!=48,header.decode_u32(16))
	return stored

func open(input: FileAccess):
	file = input
	file.seek(0)
	var sig := file.get_buffer(8)
	if sig.hex_encode().begins_with("526172211a0700"):
		legacy = true
		file.seek(7)
	elif sig.hex_encode()!="526172211a070100":
		error = "Invalid RAR signature."
		return
	for i in 256:
		var v := i
		for j in 8: v = (v>>1)^(0xedb88320 if v&1 else 0)
		crc_table.append(v)
	for i in 4096:
		if legacy and file.get_position()==file.get_length(): return
		var skip := _legacy() if legacy else _modern()
		if error or skip==-2: return
		if skip<0 or skip>file.get_length()-file.get_position(): break
		file.seek(file.get_position()+skip)
	error = "Invalid or unsupported RAR. Use a non-solid, unencrypted RAR or ZIP."

func read_file(label: String) -> PackedByteArray:
	if error or not records.has(label): return []
	var item: Array = records[label]
	file.seek(item[0])
	var bytes := file.get_buffer(item[1])
	if item[3]:
		var decoder := preload("res://scripts/rar_lz.gd").new()
		bytes = decoder.unpack(bytes,item[2],legacy)
		error = decoder.error
	if bytes.size()!=item[2] or (item[4]>=0 and _crc(bytes)!=item[4]):
		if not error: error = "Corrupt or unsupported RAR entry. Please use ZIP."
		return []
	return bytes
