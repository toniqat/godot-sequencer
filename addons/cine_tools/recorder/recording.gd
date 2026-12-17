@tool
extends RefCounted
## One recording: per frame samples of named sources plus the frames where events happened.
## Saved as a golden JSON (docs/TOOLS.md 4.2) or turned into a CineSequence of Reference tracks
## (TOOLS 3.3). No class_name (export excluded folder): preload this script.
##
## JSON:
##   { "name": "pickup", "fps": 30, "frames": 412,
##     "sources": { "hero": { "sampler": "transform", "path": "Hero",
##         "types": { "pos": "vec3", "rot": "quat" },
##         "channels": { "pos": [[x, y, z], ...], "rot": [[x, y, z, w], ...] } } },
##     "events": [ { "frame": 301, "name": "pickup" } ] }

const TYPE_NAMES := {
	TYPE_FLOAT: "float", TYPE_INT: "float", TYPE_BOOL: "float", TYPE_STRING: "string",
	TYPE_STRING_NAME: "string", TYPE_VECTOR2: "vec2", TYPE_VECTOR3: "vec3", TYPE_QUATERNION: "quat",
	TYPE_COLOR: "color",
}

var name := ""
var fps := 30
## Number of frames recorded.
var frames := 0
## source name -> {sampler: String, path: String, types: {channel: type}, channels: {channel: Array}}
var sources: Dictionary = {}
## [{frame: int, name: String}] in recording order.
var events: Array = []


func _init(recording_name := "", rec_fps := 30) -> void:
	name = recording_name
	fps = rec_fps


func add_source(source_name: String, sampler_name: String, path := "") -> void:
	sources[source_name] = {"sampler": sampler_name, "path": path, "types": {}, "channels": {}}


## Stores one frame of a source. Channels missing in an earlier frame are filled with the first
## value seen so every channel array is frames long. Call end_frame() after every source.
func put(source_name: String, values: Dictionary) -> void:
	var src: Dictionary = sources[source_name]
	for ch in values:
		var key := String(ch)
		var v: Variant = values[ch]
		var type_name: String = TYPE_NAMES.get(typeof(v), "")
		if type_name == "":
			continue
		if not src.channels.has(key):
			src.types[key] = type_name
			var arr: Array = []
			for i in frames:
				arr.append(_to_json_value(v, type_name))
			src.channels[key] = arr
		src.channels[key].append(_to_json_value(v, src.types[key]))


## Closes a frame: pads channels that got no value this frame with their previous value.
func end_frame() -> void:
	frames += 1
	for s in sources.values():
		for ch in s.channels:
			var arr: Array = s.channels[ch]
			while arr.size() < frames:
				arr.append(arr.back() if not arr.is_empty() else null)


func mark(event_name: String, frame: int = -1) -> void:
	events.append({"frame": frames if frame < 0 else frame, "name": event_name})


## Value of a channel at a frame as a Godot value (Vector3, Quaternion, float, ...).
func value(source_name: String, channel: String, frame: int) -> Variant:
	var src: Dictionary = sources[source_name]
	return from_json_value(src.channels[channel][frame], src.types[channel])


func duration() -> float:
	return float(maxi(frames - 1, 0)) / float(fps)


# --- JSON ---------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"name": name, "fps": fps, "frames": frames, "sources": sources, "events": events}


## JSON text with one sample per line (readable diffs in version control).
func to_json() -> String:
	var L: PackedStringArray = ["{"]
	L.append('\t"name": %s,' % _js(name))
	L.append('\t"fps": %d,' % fps)
	L.append('\t"frames": %d,' % frames)
	L.append('\t"sources": {')
	var snames: Array = sources.keys()
	for si in snames.size():
		var src: Dictionary = sources[snames[si]]
		L.append('\t\t%s: {' % _js(snames[si]))
		L.append('\t\t\t"sampler": %s,' % _js(src.sampler))
		L.append('\t\t\t"path": %s,' % _js(src.path))
		L.append('\t\t\t"types": %s,' % _js(src.types))
		L.append('\t\t\t"channels": {')
		var cnames: Array = src.channels.keys()
		for ci in cnames.size():
			L.append('\t\t\t\t%s: [' % _js(cnames[ci]))
			var arr: Array = src.channels[cnames[ci]]
			for i in arr.size():
				L.append('\t\t\t\t\t%s%s' % [_js(arr[i]), "," if i < arr.size() - 1 else ""])
			L.append('\t\t\t\t]%s' % ("," if ci < cnames.size() - 1 else ""))
		L.append('\t\t\t}')
		L.append('\t\t}%s' % ("," if si < snames.size() - 1 else ""))
	L.append('\t},')
	L.append('\t"events": [')
	for i in events.size():
		L.append('\t\t%s%s' % [_js(events[i]), "," if i < events.size() - 1 else ""])
	L.append('\t]')
	L.append("}")
	return "\n".join(L) + "\n"


static func _js(v: Variant) -> String:
	return JSON.stringify(v, "", false, true)


func save_json(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json())
	f.close()
	return OK


static func from_dict(d: Dictionary) -> RefCounted:
	var r = load("res://addons/cine_tools/recorder/recording.gd").new(str(d.get("name", "")), int(d.get("fps", 30)))
	r.frames = int(d.get("frames", 0))
	var srcs: Dictionary = d.get("sources", {})
	for sn in srcs:
		var s: Dictionary = srcs[sn]
		var types: Dictionary = s.get("types", {})
		var channels: Dictionary = s.get("channels", {})
		for ch in channels:
			if not types.has(ch):
				types[ch] = _guess_type(channels[ch])
		r.sources[sn] = {"sampler": str(s.get("sampler", "")), "path": str(s.get("path", "")),
				"types": types, "channels": channels}
	for e in d.get("events", []):
		r.events.append({"frame": int(e.get("frame", 0)), "name": str(e.get("name", ""))})
	return r


## Loads a golden JSON. Returns null (and prints why) when the file is missing or malformed.
static func load_json(path: String) -> RefCounted:
	if not FileAccess.file_exists(path):
		push_error("recording: no file %s" % path)
		return null
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("recording: %s is not a recording JSON" % path)
		return null
	return from_dict(data)


static func _guess_type(arr: Array) -> String:
	for v in arr:
		if v is Array:
			return {2: "vec2", 3: "vec3", 4: "quat"}.get(v.size(), "float")
		if v is String:
			return "string"
		if v != null:
			return "float"
	return "float"


static func _to_json_value(v: Variant, type_name: String) -> Variant:
	match type_name:
		"vec2":
			return [v.x, v.y]
		"vec3":
			return [v.x, v.y, v.z]
		"quat":
			return [v.x, v.y, v.z, v.w]
		"color":
			return [v.r, v.g, v.b, v.a]
		"string":
			return str(v)
	return float(v)


static func from_json_value(v: Variant, type_name: String) -> Variant:
	if v == null:
		return null
	match type_name:
		"vec2":
			return Vector2(v[0], v[1])
		"vec3":
			return Vector3(v[0], v[1], v[2])
		"quat":
			return Quaternion(v[0], v[1], v[2], v[3])
		"color":
			return Color(v[0], v[1], v[2], v[3])
		"string":
			return str(v)
	return float(v)


# --- Reference sequence -------------------------------------------------------------------------

## A CineSequence holding one Reference track per source, one linear key per frame. Sources with
## a node path become possessables (lookup path); the others go to master tracks. "pos" / "rot" /
## "scale" are stored as the Transform channels (loc.*, rot.* in unwrapped euler degrees,
## scale.*) so a Reference track with apply = true drives the node. Other channels keep their name
## with .x / .y / .z / .w (.r / .g / .b / .a) suffixes.
func to_sequence() -> CineSequence:
	var seq := CineSequence.new()
	seq.fps = fps
	seq.length = maxf(duration(), 1.0 / float(fps))
	seq.authored = false
	for sn in sources:
		var src: Dictionary = sources[sn]
		var track := CineReferenceTrack.new()
		track.display_name = sn
		track.sampler = StringName(src.sampler)
		var sec := CineSection.make(0.0, seq.length)
		track.add_section(sec)
		for ch in src.channels:
			_bake_channel(sec, ch, src.types[ch], src.channels[ch])
		if src.path != "":
			var b := CineBinding.make(StringName(sn))
			b.name = sn
			b.lookup = {"path": src.path}
			b.add_track(track)
			seq.bindings.append(b)
		else:
			seq.master_tracks.append(track)
	seq.ensure_ids()
	return seq


func _bake_channel(sec: CineSection, ch: String, type_name: String, arr: Array) -> void:
	var dt := 1.0 / float(fps)
	if type_name == "string":
		var c := sec.ensure_channel(StringName(ch), CineChannel.ValueType.STRING)
		var last := ""
		for i in arr.size():
			var s := str(arr[i]) if arr[i] != null else ""
			if i == 0 or s != last:
				c.add_key(i * dt, s, CineChannel.Interp.CONSTANT)
				last = s
		return
	var names: Array
	var rows: Array = []  # per frame Array of floats
	if ch == "rot" and type_name == "quat":
		names = ["rot.x", "rot.y", "rot.z"]
		var prev := Vector3.ZERO
		for i in arr.size():
			var q: Quaternion = from_json_value(arr[i], type_name)
			var e := Basis(q).get_euler() * (180.0 / PI)
			if i > 0:
				e = Vector3(_unwrap(prev.x, e.x), _unwrap(prev.y, e.y), _unwrap(prev.z, e.z))
			prev = e
			rows.append([e.x, e.y, e.z])
	else:
		var base := "loc" if ch == "pos" else ch
		var suffixes: Array = {"vec2": ["x", "y"], "vec3": ["x", "y", "z"], "quat": ["x", "y", "z", "w"],
				"color": ["r", "g", "b", "a"]}.get(type_name, [])
		names = []
		for s in suffixes:
			names.append(base + "." + s)
		if names.is_empty():
			names = [ch]
		for v in arr:
			rows.append(v if v is Array else [float(v) if v != null else 0.0])
	for k in names.size():
		var c := sec.ensure_channel(StringName(names[k]))
		for i in rows.size():
			c.add_key(i * dt, float(rows[i][k]), CineChannel.Interp.LINEAR)


static func _unwrap(prev: float, cur: float) -> float:
	return cur + 360.0 * roundf((prev - cur) / 360.0)
