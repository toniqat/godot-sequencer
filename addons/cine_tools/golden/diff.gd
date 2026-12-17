extends SceneTree
## Compares two recordings (docs/TOOLS.md 4). Headless CLI:
##
##   godot --headless --path . -s res://addons/cine_tools/golden/diff.gd -- <golden> <new>
##         [--tol-pos 0.01] [--tol-deg 0.5] [--tol-fov 0.1] [--tol-value 0.001] [--tol-event 1]
##         [--ignore "hero.skirt*,cam.fov"] [--align markers] [--exact] [--quiet]
##
## Paths may be res://, user:// or file system paths. Exit code 0 when everything is within
## tolerance, 1 when not, 2 when a file cannot be read. Library use (tests): compare() and
## format_report().
##
## Tolerances by channel type: vec3 position-like channels use tol_pos (distance), "scale" and
## other vectors / colors tol_value (largest component), quaternions tol_deg (rotation angle),
## "fov" tol_fov, other floats tol_value, strings must match. Events are matched by name in order
## of occurrence and may differ by tol_event frames.
##
## --align markers: frames between events present in both recordings are mapped linearly onto
## each other, so a segment of different length (a nav walk) is compared by its proportion (the
## new recording is interpolated between frames).
## --ignore: comma separated "source.channel" patterns (* and ? wildcards).
## --exact: every tolerance 1e-9 and events on the same frame (determinism check). Not 0: Godot's
## JSON reader does not always give back the last bit of a 17 digit number.

const Recording := preload("res://addons/cine_tools/recorder/recording.gd")

const DEFAULTS := {
	"tol_pos": 0.01, "tol_deg": 0.5, "tol_fov": 0.1, "tol_value": 0.001, "tol_event": 1,
	"ignore": [], "align": "",
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var files: Array = []
	var opts := DEFAULTS.duplicate(true)
	var quiet := false
	var i := 0
	while i < args.size():
		var a: String = args[i]
		var val: String = args[i + 1] if i + 1 < args.size() else ""
		match a:
			"--tol-pos", "--tol-deg", "--tol-fov", "--tol-value":
				opts[a.substr(2).replace("-", "_")] = float(val)
				i += 1
			"--tol-event":
				opts.tol_event = int(val)
				i += 1
			"--ignore":
				opts.ignore = Array(val.split(",", false))
				i += 1
			"--align":
				opts.align = val
				i += 1
			"--exact":
				opts.merge(exact_opts(), true)
			"--quiet":
				quiet = true
			_:
				files.append(a)
		i += 1
	if files.size() != 2:
		printerr("usage: -s res://addons/cine_tools/golden/diff.gd -- <golden> <new> [options]")
		quit(2)
		return
	var recs: Array = []
	for f in files:
		var r := Recording.load_json(_res_path(f))
		if r == null:
			printerr("diff: cannot read %s" % f)
			quit(2)
			return
		recs.append(r)
	var report := compare(recs[0], recs[1], opts)
	print(format_report(report, not quiet))
	quit(0 if report.ok else 1)


static func exact_opts() -> Dictionary:
	return {"tol_pos": 1e-9, "tol_deg": 1e-9, "tol_fov": 1e-9, "tol_value": 1e-9, "tol_event": 0}


static func _res_path(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return p
	return p.replace("\\", "/")


## Compares recording b against the reference a. Returns
## { ok, frames_a, frames_b, channels: [{key, type, tol, max, frame, ok, ranges}], problems: [String] }
## (ranges: [[first, last], ...] frames of a over tolerance).
static func compare(a: RefCounted, b: RefCounted, opts := {}) -> Dictionary:
	var o := DEFAULTS.duplicate(true)
	o.merge(opts, true)
	var report := {"ok": true, "frames_a": a.frames, "frames_b": b.frames, "fps": a.fps,
			"channels": [], "problems": []}
	if a.fps != b.fps:
		report.problems.append("fps differs: %d vs %d" % [a.fps, b.fps])
	var map := _frame_map(a, b, o)
	if o.align != "markers" and a.frames != b.frames:
		report.problems.append("frame count differs: %d vs %d (compared the first %d)"
				% [a.frames, b.frames, mini(a.frames, b.frames)])
	var names: Array = a.sources.keys()
	for n in b.sources.keys():
		if not names.has(n):
			names.append(n)
	for sn in names:
		if not a.sources.has(sn) or not b.sources.has(sn):
			if not _ignored(sn + ".*", o.ignore) and not _ignored(sn, o.ignore):
				report.problems.append("source '%s' only in %s" % [sn, "golden" if a.sources.has(sn) else "new"])
			continue
		var sa: Dictionary = a.sources[sn]
		var sb: Dictionary = b.sources[sn]
		var chans: Array = sa.channels.keys()
		for c in sb.channels.keys():
			if not chans.has(c):
				chans.append(c)
		for ch in chans:
			var key := "%s.%s" % [sn, ch]
			if _ignored(key, o.ignore):
				continue
			if not sa.channels.has(ch) or not sb.channels.has(ch):
				report.problems.append("channel '%s' only in %s" % [key, "golden" if sa.channels.has(ch) else "new"])
				continue
			report.channels.append(_compare_channel(key, ch, sa, sb, map, o))
	_compare_events(a, b, map, o, report)
	for c in report.channels:
		if not c.ok:
			report.ok = false
	if not report.problems.is_empty():
		report.ok = false
	return report


## frame of a -> frame of b, fractional when aligned (Array indexed by frame of a; -1 = none).
static func _frame_map(a: RefCounted, b: RefCounted, o: Dictionary) -> Array:
	var map: Array = []
	map.resize(a.frames)
	if o.align != "markers":
		for f in a.frames:
			map[f] = float(f) if f < b.frames else -1.0
		return map
	var anchors: Array = [[0, 0]]
	for pair in _event_pairs(a, b):
		var last: Array = anchors.back()
		if pair[0] > last[0] and pair[1] > last[1] and pair[0] < a.frames - 1 and pair[1] < b.frames - 1:
			anchors.append(pair)
	# Between anchors frames map by proportion. After the last anchor time runs 1:1 again (the
	# end is not an event: a recording that ends a frame later, because a tween reports finished
	# one step after it reached its end value, must not stretch the tail). Frames past the end of
	# b compare with b's last frame, its final state.
	var k := 0
	var last_b := float(b.frames - 1)
	for f in a.frames:
		while k < anchors.size() - 1 and f >= anchors[k + 1][0]:
			k += 1
		var a0: int = anchors[k][0]
		var b0: int = anchors[k][1]
		if k == anchors.size() - 1:
			map[f] = minf(float(b0 + f - a0), last_b)
			continue
		var a1: int = anchors[k + 1][0]
		var b1: int = anchors[k + 1][1]
		map[f] = b0 + float(f - a0) * float(b1 - b0) / float(a1 - a0)
	return map


## [[frame in a, frame in b], ...] for events matched by name and occurrence, sorted by a.
static func _event_pairs(a: RefCounted, b: RefCounted) -> Array:
	var by_name := {}
	for e in b.events:
		if not by_name.has(e.name):
			by_name[e.name] = []
		by_name[e.name].append(e.frame)
	var used := {}
	var pairs: Array = []
	for e in a.events:
		var i: int = used.get(e.name, 0)
		used[e.name] = i + 1
		var lst: Array = by_name.get(e.name, [])
		if i < lst.size():
			pairs.append([e.frame, lst[i]])
	pairs.sort_custom(func(x, y): return x[0] < y[0])
	return pairs


static func _compare_events(a: RefCounted, b: RefCounted, map: Array, o: Dictionary, report: Dictionary) -> void:
	var count_a := {}
	var count_b := {}
	for e in a.events:
		count_a[e.name] = count_a.get(e.name, 0) + 1
	for e in b.events:
		count_b[e.name] = count_b.get(e.name, 0) + 1
	for n in count_a:
		if count_a[n] != count_b.get(n, 0):
			report.problems.append("event '%s': %d in golden, %d in new" % [n, count_a[n], count_b.get(n, 0)])
	for n in count_b:
		if not count_a.has(n):
			report.problems.append("event '%s': 0 in golden, %d in new" % [n, count_b[n]])
	for p in _event_pairs(a, b):
		var fa: int = p[0]
		var expected: int = roundi(map[fa]) if fa < map.size() and map[fa] >= 0.0 else fa
		if absi(p[1] - expected) > int(o.tol_event):
			report.problems.append("event at golden frame %d moved to frame %d (expected %d +- %d)"
					% [fa, p[1], expected, int(o.tol_event)])


static func _compare_channel(key: String, ch: String, sa: Dictionary, sb: Dictionary, map: Array, o: Dictionary) -> Dictionary:
	var type_name: String = sa.types.get(ch, "float")
	var type_b: String = sb.types.get(ch, "float")
	var tol := _tolerance(ch, type_name, o)
	var res := {"key": key, "type": type_name, "tol": tol, "max": 0.0, "frame": 0, "ok": true, "ranges": []}
	if type_name != type_b:
		res.ok = false
		res.max = INF
		res.ranges.append([0, 0])
		return res
	var arr_a: Array = sa.channels[ch]
	var arr_b: Array = sb.channels[ch]
	var run_start := -1
	for f in map.size():
		var g: float = map[f]
		if g < 0.0 or g > arr_b.size() - 1 or f >= arr_a.size():
			continue
		var err := _error(arr_a[f], _at(arr_b, g, type_name), type_name)
		if err > res.max:
			res.max = err
			res.frame = f
		var over := err > tol
		if over and run_start < 0:
			run_start = f
		elif not over and run_start >= 0:
			res.ranges.append([run_start, f - 1])
			run_start = -1
	if run_start >= 0:
		res.ranges.append([run_start, map.size() - 1])
	res.ok = res.ranges.is_empty()
	return res


static func _tolerance(ch: String, type_name: String, o: Dictionary) -> float:
	match type_name:
		"quat":
			return o.tol_deg
		"vec3":
			return o.tol_value if ch.contains("scale") else o.tol_pos
		"string":
			return 0.0
	if ch == "fov" or ch.ends_with(".fov"):
		return o.tol_fov
	return o.tol_value


## Value of a JSON channel array at a fractional frame: linear between frames (normalized lerp for
## quaternions, with the sign fixed), the earlier value for strings.
static func _at(arr: Array, g: float, type_name: String) -> Variant:
	var i := floori(g)
	var u := g - i
	if u < 1e-9 or i + 1 >= arr.size():
		return arr[mini(i, arr.size() - 1)]
	var va: Variant = arr[i]
	var vb: Variant = arr[i + 1]
	if va == null or vb == null or type_name == "string":
		return va
	if va is Array:
		var sgn := 1.0
		if type_name == "quat":
			var d := 0.0
			for k in 4:
				d += float(va[k]) * float(vb[k])
			sgn = -1.0 if d < 0.0 else 1.0
		var out: Array = []
		for k in va.size():
			out.append(lerpf(float(va[k]), sgn * float(vb[k]), u))
		return out
	return lerpf(float(va), float(vb), u)


## Error between two JSON values: distance, angle in degrees, largest component or mismatch.
static func _error(va: Variant, vb: Variant, type_name: String) -> float:
	if va == null or vb == null:
		return 0.0 if va == vb else INF
	match type_name:
		"vec3":
			return Vector3(va[0], va[1], va[2]).distance_to(Vector3(vb[0], vb[1], vb[2]))
		"quat":
			return _quat_angle_deg(va, vb)
		"string":
			return 0.0 if str(va) == str(vb) else 1.0
		"vec2", "color":
			var m := 0.0
			for i in mini(va.size(), vb.size()):
				m = maxf(m, absf(float(va[i]) - float(vb[i])))
			return m
	return absf(float(va) - float(vb))


## Rotation angle between two quaternions given as [x, y, z, w], in 64 bit floats (Quaternion is
## 32 bit, and acos near 1 loses most digits): 4 * atan2(|a - b|, |a + b|) with b on a's side.
static func _quat_angle_deg(va: Array, vb: Array) -> float:
	var na := 0.0
	var nb := 0.0
	var dot := 0.0
	for i in 4:
		na += float(va[i]) * float(va[i])
		nb += float(vb[i]) * float(vb[i])
		dot += float(va[i]) * float(vb[i])
	na = sqrt(na)
	nb = sqrt(nb)
	if na == 0.0 or nb == 0.0:
		return INF
	var sgn := -1.0 if dot < 0.0 else 1.0
	var diff := 0.0
	var sum := 0.0
	for i in 4:
		var x := float(va[i]) / na
		var y := sgn * float(vb[i]) / nb
		diff += (x - y) * (x - y)
		sum += (x + y) * (x + y)
	return rad_to_deg(4.0 * atan2(sqrt(diff), sqrt(sum)))


static func _ignored(key: String, patterns: Array) -> bool:
	for p in patterns:
		if key.match(str(p)):
			return true
	return false


## Human readable report. verbose: one line per channel; otherwise only failures.
static func format_report(r: Dictionary, verbose := true) -> String:
	var lines: PackedStringArray = []
	var fps := float(maxi(int(r.get("fps", 30)), 1))
	lines.append("frames: golden %d, new %d" % [r.frames_a, r.frames_b])
	for c in r.channels:
		if not verbose and c.ok:
			continue
		var unit := " deg" if c.type == "quat" else ""
		var line := "  %-4s %-28s max %.6f%s at frame %d (%.3f s), tol %s" % ["ok" if c.ok else "FAIL",
				c.key, c.max, unit, c.frame, c.frame / fps, str(c.tol)]
		if not c.ok:
			var parts: PackedStringArray = []
			for rg in c.ranges.slice(0, 8):
				parts.append("%d-%d" % rg if rg[0] != rg[1] else str(rg[0]))
			line += "\n         over tolerance at frames " + ", ".join(parts) + (" ..." if c.ranges.size() > 8 else "")
		lines.append(line)
	for p in r.problems:
		lines.append("  FAIL " + p)
	lines.append("result: " + ("PASS" if r.ok else "FAIL"))
	return "\n".join(lines)
