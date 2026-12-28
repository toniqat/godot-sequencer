@tool
extends RefCounted
## Sequence files in the project (DESIGN_EDITOR 2.1): tells a CineSequence file from other resources
## without loading it, and the texts the inspector header shows. Editor only, no class_name.

const CLASS := "CineSequence"
const EXTENSIONS := ["tres", "res"]
## File dialog filter. The first extension is added to a name typed without one.
const FILTER := "*.tres, *.res"
const ICON_PATH := "res://addons/cine_sequencer/cine_sequence.svg"

# Binary resource header (core/io/resource_format_binary.cpp).
const _FLAG_HAS_SCRIPT_CLASS := 8
const _MAX_STRING := 1024


## True when the file holds a CineSequence. Reads the header only (a compressed .res is loaded).
static func is_sequence_file(path: String) -> bool:
	if not EXTENSIONS.has(path.get_extension().to_lower()):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 4:
		return false
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic == "RSRC":
		return _binary_script_class(f) == CLASS
	if magic == "RSCC":
		return load(path) is CineSequence
	f.seek(0)
	var head := f.get_line()
	return head.begins_with("[gd_resource") and head.contains("script_class=\"%s\"" % CLASS)


static func _binary_script_class(f: FileAccess) -> String:
	f.big_endian = f.get_32() != 0
	f.get_32()   # 64 bit reals
	f.get_32()   # engine major
	f.get_32()   # engine minor
	f.get_32()   # format version
	_read_string(f)   # native type
	f.get_64()   # import metadata offset
	var flags := f.get_32()
	f.get_64()   # uid
	return _read_string(f) if flags & _FLAG_HAS_SCRIPT_CLASS else ""


static func _read_string(f: FileAccess) -> String:
	var n := f.get_32()
	if n == 0 or n > _MAX_STRING:
		return ""
	return f.get_buffer(n).get_string_from_utf8()


## The folder a new file goes to for the paths selected in the FileSystem dock.
static func folder_of(paths: PackedStringArray) -> String:
	if paths.is_empty():
		return "res://"
	var p := paths[0]
	return p if p.ends_with("/") or DirAccess.dir_exists_absolute(p) else p.get_base_dir()


## "5.00 s, 30 fps, 3 bindings, 7 tracks"
static func summary(seq: CineSequence) -> String:
	var all := seq.all_bindings()
	var tracks := seq.master_tracks.size()
	for b in all:
		tracks += b.tracks.size()
	return "%.2f s, %d fps, %s, %s" % [seq.length, seq.fps, _count(all.size(), "binding"), _count(tracks, "track")]


static func _count(n: int, what: String) -> String:
	return "%d %s%s" % [n, what, "" if n == 1 else "s"]


## The icon of sequence files, null until the editor has imported it.
static func icon() -> Texture2D:
	return load(ICON_PATH) as Texture2D if ResourceLoader.exists(ICON_PATH) else null
