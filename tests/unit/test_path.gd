extends "res://tests/test_base.gd"
## Path Follow track (RUNTIME 3.7): ratio and meter units, a bent path, orientation (yaw, path,
## keep, face +z, turn), offset in the path frame, the speed written to a property (under the node
## too), the ease weight blending from the captured value, restore, seek == play, validation.

const DT := 1.0 / 30.0

var walker: Node3D
var anim: Node3D
var path: Path3D


func before_each() -> void:
	walker = add_node(Node3D.new(), "Walker")
	anim = Node3D.new()
	anim.name = "Anim"
	walker.add_child(anim)
	path = add_node(Path3D.new(), "Route")
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(10, 0, 0))


func _seq(from := 0.0, to := 1.0, opts := {}) -> CineSequence:
	var b := CineBuilder.new(2.0, 30)
	var w := b.possess("walker", {path = "Walker"})
	var r := b.possess("route", {path = "Route"})
	b.path_follow(w, r, 0.0, 2.0, from, to, opts)
	return b.build()


func _sec(seq: CineSequence) -> CineSection:
	return seq.bindings[0].tracks[0].sections[0]


func test_ratio_and_meters() -> void:
	var p := make_player(_seq())
	p.seek(1.0)
	near_v3(walker.global_position, Vector3(5, 0, 0), 1e-3, "ratio: half way")
	p.stop()
	var q := make_player(_seq(0.0, 4.0, {units = "meters"}))
	q.seek(1.0)
	near_v3(walker.global_position, Vector3(2, 0, 0), 1e-3, "meters: 2 m")
	q.seek(2.0)
	near_v3(walker.global_position, Vector3(4, 0, 0), 1e-3, "meters: 4 m")
	q.stop()
	path.curve.add_point(Vector3(10, 0, 10))
	var r := make_player(_seq())
	r.seek(2.0)
	near_v3(walker.global_position, Vector3(10, 0, 10), 1e-3, "the end of a bent path")
	r.stop()


func test_orientation() -> void:
	var seq := _seq()
	var p := make_player(seq)
	p.seek(1.0)
	near_v3(-walker.global_basis.z, Vector3(1, 0, 0), 1e-3, "yaw: -Z along the path")
	p.stop()
	_sec(seq).params["face"] = "+z"
	p.seek(1.0)
	near_v3(walker.global_basis.z, Vector3(1, 0, 0), 1e-3, "face +z")
	p.stop()
	_sec(seq).params["face"] = "-z"
	_sec(seq).ensure_channel(&"turn").add_key(0.0, 90.0)
	p.seek(1.0)
	near_v3(-walker.global_basis.z, Vector3(0, 0, -1), 1e-3, "turn 90 degrees left")
	p.stop()
	# A sloped path: "path" tilts with it, "yaw" stays upright.
	path.curve.set_point_position(1, Vector3(10, 10, 0))
	_sec(seq).channels.erase(&"turn")
	_sec(seq).params["orient"] = "path"
	p.seek(1.0)
	ok(absf(walker.global_basis.y.dot(Vector3.UP)) < 0.99, "path: tilted")
	p.stop()
	_sec(seq).params["orient"] = "yaw"
	p.seek(1.0)
	near_v3(walker.global_basis.y, Vector3.UP, 1e-3, "yaw: upright")
	p.stop()
	walker.rotation_degrees = Vector3(0, 30, 0)
	_sec(seq).params["orient"] = "keep"
	p.seek(1.0)
	near(walker.rotation_degrees.y, 30.0, 1e-3, "keep: own rotation")
	p.stop()


func test_offset_in_path_frame() -> void:
	var seq := _seq()
	_sec(seq).ensure_channel(&"offset.x").add_key(0.0, 1.0)
	_sec(seq).ensure_channel(&"offset.y").add_key(0.0, 0.5)
	var p := make_player(seq)
	p.seek(1.0)
	# Facing +X with Y up, the frame's x axis (right) is +Z.
	var right := walker.global_basis.x
	near_v3(walker.global_position, Vector3(5, 0.5, 0) + right * 1.0, 1e-3, "offset along the frame")
	near(right.dot(Vector3(0, 0, 1)), 1.0, 1e-3, "right of +X travel is +Z")
	p.stop()


func test_speed_property() -> void:
	var seq := _seq(0.0, 1.0, {speed_property = "Anim:position:x", speed_scale = 0.5})
	var p := make_player(seq)
	p.seek(1.0)
	near(anim.position.x, 2.5, 1e-3, "5 m/s times 0.5 under the node")
	p.stop()
	var q := make_player(_seq(0.0, 4.0, {units = "meters", speed_property = "position:y"}))
	q.seek(1.0)
	near(walker.position.y, 2.0, 1e-3, "a property of the node itself, written after the transform (2 m/s)")
	q.stop()


func test_ease_weight_and_restore() -> void:
	walker.position = Vector3(0, 0, 4)
	var seq := _seq()
	var s := _sec(seq)
	s.ease_in = 1.0
	seq.bindings[0].tracks[0].completion = CineTrack.Completion.RESTORE
	var p := make_player(seq)
	p.seek(0.5)
	# Weight 0.5 between the captured place (0, 0, 4) and the path at 0.25 (2.5, 0, 0).
	near_v3(walker.global_position, Vector3(1.25, 0, 2), 1e-3, "blended from the captured value")
	p.seek(0.5)
	near_v3(walker.global_position, Vector3(1.25, 0, 2), 1e-3, "the same again (not from the last frame)")
	p.stop()
	near_v3(walker.global_position, Vector3(0, 0, 4), 1e-4, "restored")


func test_seek_equals_play() -> void:
	path.curve.add_point(Vector3(10, 0, 10))
	var seq := _seq(0.0, 1.0, {speed_property = "Anim:position:x"})
	_sec(seq).ease_in = 0.5
	var p := make_player(seq)
	p.play()
	var frames: Array = []
	while p.is_playing():
		p.advance(DT)
		frames.append([p.time, walker.global_transform, anim.position.x])
	# The same start: the captured value is the blend base.
	walker.transform = Transform3D.IDENTITY
	anim.position = Vector3.ZERO
	var q := make_player(seq)
	var worst := 0.0
	for f in frames:
		q.seek(f[0])
		worst = maxf(worst, walker.global_transform.origin.distance_to(f[1].origin))
		worst = maxf(worst, absf(anim.position.x - f[2]))
	near(worst, 0.0, 1e-5, "seek == play")
	q.stop()


func test_validation() -> void:
	var tr := CinePathTrack.new()
	var s := CineSection.make(0.0, 1.0)
	tr.add_section(s)
	eq(tr.validate(s, null).size(), 1, "no path binding")
	ok(CineRegistry.track_info("Path").get("order", 0) < 0, "registered, before project tracks")
	eq(tr.type_name(), "Path", "type name")


func test_editor_add_track_defaults() -> void:
	var ur := UndoRedo.new()
	var seq := _seq()
	var cmd = preload("res://addons/cine_sequencer/editor/commands.gd").new(ur, seq)
	var tr: CineTrack = cmd.add_track(seq.bindings[0], "Path")
	ok(tr is CinePathTrack, "Path Follow from the Add menu name")
	var s: CineSection = tr.sections[0]
	eq(str(s.params.get("orient", "")), "yaw", "default orient")
	eq(str(s.params.get("units", "")), "ratio", "default units")
	ur.free()
