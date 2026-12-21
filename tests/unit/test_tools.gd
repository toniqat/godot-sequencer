extends "res://tests/test_base.gd"
## cine_tools (docs/TOOLS.md 3, 4): recording data, recorder, fixed step dump, golden diff, and the
## golden regression of the standard sequence.

const Fx := preload("res://tests/fixtures.gd")
const Recording := preload("res://addons/cine_tools/recorder/recording.gd")
const Recorder := preload("res://addons/cine_tools/recorder/recorder.gd")
const Dump := preload("res://addons/cine_tools/golden/dump.gd")
const Diff := preload("res://addons/cine_tools/golden/diff.gd")
const GOLDEN := "res://tests/golden/standard.golden.json"


## The standard sequence dumped in steps of 1/30 s, gate opened 30 frames after it is reached:
## the same playback as the test scene run with --fixed-fps 30 (tests/run_golden.gd).
func _dump_standard() -> RefCounted:
	Fx.make_nodes(tree.root)
	var p := make_player(load("res://tests/sequences/standard.tres"))
	return Dump.dump_player(p, "standard", Fx.record_sources(tree.root, p), {gate_delay = 30})


func test_dump_matches_golden() -> void:
	var golden := Recording.load_json(GOLDEN)
	ok(golden != null, "golden exists (tests/run_golden.gd -- --update)")
	if golden == null:
		return
	var rec := _dump_standard()
	eq(rec.frames, golden.frames, "frame count")
	var r := Diff.compare(golden, rec)
	ok(r.ok, "within tolerance\n" + Diff.format_report(r, false))
	# The in-process dump and the real frame recording are the same computation.
	var exact := Diff.compare(golden, rec, Diff.exact_opts())
	ok(exact.ok, "identical to the scene recording\n" + Diff.format_report(exact, false))


func test_dump_is_deterministic() -> void:
	var a := _dump_standard()
	for c in tree.root.get_children():  # freed now: the second run binds the same node names
		tree.root.remove_child(c)
		c.free()
	var b := _dump_standard()
	ok(Diff.compare(a, b, Diff.exact_opts()).ok, "two dumps identical")
	var names: Array = []
	for e in a.events:
		names.append(e.name)
	eq(names, ["hello", "at_gate", "gate:wait", "pickup"], "events and gate marks in order")


func test_diff_catches_changes() -> void:
	var a := _dump_standard()
	var b := Recording.from_dict(JSON.parse_string(a.to_json()))
	ok(Diff.compare(a, b, Diff.exact_opts()).ok, "JSON round trip is exact")

	# 2 cm off for three frames -> fail, with the range reported.
	var pos: Array = b.sources.box1.channels.pos
	for f in [40, 41, 42]:
		pos[f] = [pos[f][0] + 0.02, pos[f][1], pos[f][2]]
	var r := Diff.compare(a, b)
	ok(not r.ok, "2 cm fails")
	var ch: Dictionary = r.channels.filter(func(c): return c.key == "box1.pos")[0]
	eq(ch.ranges, [[40, 42]], "frames over tolerance")
	eq(ch.frame, 40, "frame of the largest error")
	ok(Diff.compare(a, b, {tol_pos = 0.03}).ok, "within a wider tolerance")
	ok(Diff.compare(a, b, {ignore = ["box1.*"]}).ok, "ignored channel")

	# Rotation: 1 degree fails, 0.2 degree passes (default 0.5).
	for deg in [1.0, 0.2]:
		var c := Recording.from_dict(JSON.parse_string(a.to_json()))
		var q: Array = c.sources.camera.channels.rot[100]
		var qq := (Quaternion(q[0], q[1], q[2], q[3]) * Quaternion(Vector3.UP, deg_to_rad(deg))).normalized()
		c.sources.camera.channels.rot[100] = [qq.x, qq.y, qq.z, qq.w]
		var rr := Diff.compare(a, c)
		eq(rr.ok, deg < 0.5, "camera rotation off by %.1f deg" % deg)
		var rot: Dictionary = rr.channels.filter(func(x): return x.key == "camera.rot")[0]
		near(rot.max, deg, 0.02, "measured angle")

	# Events: one frame late passes, two frames fail, a missing event fails.
	for shift in [1, 2]:
		var d := Recording.from_dict(JSON.parse_string(a.to_json()))
		d.events[3].frame += shift
		eq(Diff.compare(a, d).ok, shift <= 1, "event %d frame(s) late" % shift)
	var e := Recording.from_dict(JSON.parse_string(a.to_json()))
	e.events.pop_back()
	var re := Diff.compare(a, e)
	ok(not re.ok and str(re.problems).contains("pickup"), "missing event reported")

	# Fewer frames fail unless aligned by markers.
	var f := Recording.from_dict(JSON.parse_string(a.to_json()))
	f.frames -= 1
	for s in f.sources.values():
		for c in s.channels.values():
			c.pop_back()
	ok(not Diff.compare(a, f).ok, "frame count differs")


func test_diff_align_markers() -> void:
	# A 1D walk whose middle segment (between "go" and "stop") takes longer in b.
	var a := Recording.new("walk", 30)
	var b := Recording.new("walk", 30)
	a.add_source("hero", "transform")
	b.add_source("hero", "transform")
	_walk(a, 10, 20, 10)
	_walk(b, 10, 30, 10)
	ok(not Diff.compare(a, b).ok, "unaligned fails")
	var r := Diff.compare(a, b, {align = "markers"})
	ok(r.ok, "aligned by markers\n" + Diff.format_report(r, false))


func test_diff_align_tail_is_one_to_one() -> void:
	# After the last marker time runs 1:1: a recording that holds its end state one frame longer
	# (a tween reporting finished one step late) passes, a tail that moves differently fails.
	var a := Recording.new("walk", 30)
	var b := Recording.new("walk", 30)
	a.add_source("hero", "transform")
	b.add_source("hero", "transform")
	_walk(a, 10, 20, 10)
	_walk(b, 10, 30, 10)
	a.put("hero", {"pos": Vector3(4, 0, 0)})
	a.end_frame()
	var r := Diff.compare(a, b, {align = "markers"})
	ok(r.ok, "extra end frame\n" + Diff.format_report(r, false))
	var c := Recording.new("walk", 30)
	c.add_source("hero", "transform")
	_walk(c, 10, 30, 0)
	for i in 10:  # moves on after "stop": stretching the tail would hide this
		c.put("hero", {"pos": Vector3(4.0 + 0.002 * i * i, 0, 0)})
		c.end_frame()
	ok(not Diff.compare(a, c, {align = "markers"}).ok, "different tail fails")


func _walk(r: RefCounted, idle: int, walk: int, rest: int) -> void:
	for i in idle:
		r.put("hero", {"pos": Vector3.ZERO})
		r.end_frame()
	r.mark("go")
	for i in walk:
		r.put("hero", {"pos": Vector3(4.0 * float(i) / float(walk), 0, 0)})
		r.end_frame()
	r.mark("stop")
	for i in rest:
		r.put("hero", {"pos": Vector3(4, 0, 0)})
		r.end_frame()


func test_reference_sequence() -> void:
	var rec := _dump_standard()
	var seq: CineSequence = rec.to_sequence()
	near(seq.length, (rec.frames - 1) / 30.0, 1e-9, "length")
	eq(seq.master_tracks.size(), rec.sources.size(), "one Reference track per source (no node paths here)")
	var box1: CineReferenceTrack = null
	for t in seq.master_tracks:
		if t.display_name == "box1":
			box1 = t
	ok(box1 != null and box1.sampler == &"transform", "track per source with its sampler")
	var t := 100.0 / 30.0
	var v := box1.sample_all(t)
	var pos: Vector3 = rec.value("box1", "pos", 100)
	near_v3(Vector3(v[&"loc.x"], v[&"loc.y"], v[&"loc.z"]), pos, 1e-5, "loc channels")
	var q: Quaternion = rec.value("box1", "rot", 100)
	var b := Basis.from_euler(Vector3(v[&"rot.x"], v[&"rot.y"], v[&"rot.z"]) * (PI / 180.0))
	near(absf(b.get_rotation_quaternion().dot(q)), 1.0, 1e-6, "rot channels (euler degrees)")
	ok(seq.master_tracks.any(func(x): return x.display_name == "light_color" \
			and x.sections[0].channels.has(&"light_color.r")), "color channels split")
	# Saved and loaded like any sequence; apply = true drives a node through the binding path.
	var path := "user://cine_test/ref.tres"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	eq(ResourceSaver.save(seq, path), OK, "saved")
	ok(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) is CineSequence, "loaded")


func test_reference_binding_applies() -> void:
	var rec := Recording.new("r", 30)
	rec.add_source("box", "transform", "Box")
	for i in 31:
		rec.put("box", {"pos": Vector3(i / 10.0, 0, 0), "rot": Quaternion(Vector3.UP, deg_to_rad(i * 6.0)),
				"scale": Vector3.ONE})
		rec.end_frame()
	var seq: CineSequence = rec.to_sequence()
	var tr: CineReferenceTrack = seq.find_binding(&"box").tracks[0]
	tr.apply = true
	var box: Node3D = add_node(Node3D.new(), "Box")
	var p := make_player(seq)
	p.seek(0.5)
	near_v3(box.global_position, Vector3(1.5, 0, 0), 1e-4, "position from the recording")
	near(box.rotation_degrees.y, 90.0, 1e-3, "rotation from the recording")


func test_recorder_gating_and_frames() -> void:
	var r: Node = Recorder.new()
	var n: Node3D = add_node(Node3D.new(), "N")
	ok(not r.begin("x", [{name = "n", target = n, sampler = "transform"}]), "disabled by default")
	r.enabled = true
	r.manual = true
	r.write_json = false
	r.write_ref = false
	r.set("_only", PackedStringArray(["wanted"]))
	ok(not r.wants("other") and r.wants("wanted"), "--cine-record filter")
	expect_error("(sampler 'no_such_sampler')")
	expect_error("no usable sources for 'wanted'")
	ok(not r.begin("wanted", [{name = "n", target = n, sampler = "no_such_sampler"}]), "bad sampler rejected")
	ok(r.begin("wanted", [{name = "n", target = n, sampler = "transform"},
			["e", func(): return n, "property:position:x"]], {frames = 3}), "begins")
	for i in 5:
		n.position.x = i
		r.step()
	ok(not r.is_recording(), "stopped after the frame limit")
	eq(r.recording.frames, 3, "three frames")
	eq(r.recording.sources.e.channels["position:x"], [0.0, 1.0, 2.0], "indexed property through a callable target")
	r.free()
