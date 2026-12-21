extends "res://tests/test_base.gd"
## Stage 7 subsequences (DESIGN_RUNTIME 5): Sub / Shot sections (time mapping with clip_in, rate,
## loop), seek == play, child events and gates by the parent's clock, binding_map, offset, cycle
## refusal, shot camera cuts, takes, restore of child tracks.

const DT := 1.0 / 30.0

var a: Node3D
var b: Node3D
var out_cam: Camera3D
var events: Array = []


func before_each() -> void:
	a = add_node(Node3D.new(), "A")
	b = add_node(Node3D.new(), "B")
	out_cam = add_node(Camera3D.new(), "OutCam")
	events = []


func _child(length := 2.0) -> CineSequence:
	var cb := CineBuilder.new(length, 30)
	var box := cb.possess("box", {path = "A"})
	cb.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(length, Vector3(length, 0, 0))
	cb.event(0.5, &"child_ping")
	return cb.build()


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.output_camera = out_cam
	p.event.connect(func(n, args): events.append([n, p.time]))
	return p


func _play_through(p: CinePlayer, open_gates := true) -> Array:
	var frames: Array = []
	if open_gates:
		p.gate_reached.connect(func(g): p.open_gate(g))
	p.play()
	frames.append([p.time, a.position, b.position, out_cam.global_transform])
	var guard := 0
	while p.is_playing() and guard < 2000:
		p.advance(DT)
		frames.append([p.time, a.position, b.position, out_cam.global_transform])
		guard += 1
	return frames


func test_sub_time_mapping() -> void:
	var pb := CineBuilder.new(4.0, 30)
	pb.sub(1.0, 3.0, _child())
	var p := _player(pb.build())
	p.seek(2.0)
	near(a.position.x, 1.0, 1e-6, "child time = t - start")
	p.seek(0.5)
	near(a.position.x, 1.0, 1e-6, "before the section: no evaluation (keeps the last value)")
	p.stop()
	var pb2 := CineBuilder.new(4.0, 30)
	pb2.sub(0.0, 2.0, _child(), {clip_in = 0.5, rate = 0.5})
	var p2 := _player(pb2.build())
	p2.seek(1.0)
	near(a.position.x, 1.0, 1e-6, "clip_in + (t - start) * rate")
	p2.seek(2.0)
	near(a.position.x, 1.5, 1e-6, "rate applied")
	p2.stop()


func test_sub_held_end_and_loop() -> void:
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(0.0, 4.0, _child(1.0))
	var p := _player(pb.build())
	p.seek(3.0)
	near(a.position.x, 1.0, 1e-6, "past the child's end: held")
	p.stop()
	var pl := CineBuilder.new(5.0, 30)
	pl.sub(0.0, 3.0, _child(1.0), {loop = true})
	var p2 := _player(pl.build())
	p2.seek(2.25)
	near(a.position.x, 0.25, 1e-6, "loop wraps by the child's length")
	p2.stop()
	events.clear()
	var p3 := _player(pl.build())
	_play_through(p3)
	var pings := events.filter(func(e): return e[0] == &"child_ping")
	eq(pings.size(), 3, "a looped child's event fires once per pass")
	if pings.size() == 3:
		near(pings[0][1], 0.5, DT, "first pass")
		near(pings[1][1], 1.5, DT, "second pass")
		near(pings[2][1], 2.5, DT, "third pass")


func test_sub_seek_equals_play_and_events() -> void:
	var pb := CineBuilder.new(4.0, 30)
	var own := pb.possess("own", {path = "B"})
	pb.transform(own).pos_key(0.0, Vector3.ZERO).pos_key(4.0, Vector3(0, 4, 0))
	pb.sub(1.0, 3.0, _child())
	var seq := pb.build()
	a.position = Vector3.ZERO
	var frames := _play_through(_player(seq))
	var pings := events.filter(func(e): return e[0] == &"child_ping")
	eq(pings.size(), 1, "child event once")
	if pings.size() == 1:
		near(pings[0][1], 1.5, DT, "at parent time start + 0.5")
	# Inside the section (outside it a section without extrapolation is not evaluated, root or child).
	for i in [30, 31, 45, 60, 89, 90]:
		# The scene as it was at play start (before the section the child node is not evaluated).
		a.position = Vector3.ZERO
		b.position = Vector3.ZERO
		var p := _player(seq)
		p.seek(frames[i][0])
		near_v3(a.position, frames[i][1], 1e-6, "child node at frame %d" % i)
		near_v3(b.position, frames[i][2], 1e-6, "parent node at frame %d" % i)
		p.stop()


func test_child_gate_stops_parent() -> void:
	var cb := CineBuilder.new(2.0, 30)
	var box := cb.possess("box", {path = "A"})
	cb.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(2, 0, 0))
	cb.marker(&"wait", 1.0, CineMarker.Kind.GATE)
	var pb := CineBuilder.new(4.0, 30)
	pb.sub(1.0, 3.0, cb.build())
	var p := _player(pb.build())
	var reached: Array = []
	p.gate_reached.connect(func(g): reached.append([g, p.time]))
	p.play()
	for i in 120:
		p.advance(DT)
	eq(reached.size(), 1, "gate reached once")
	if reached.size() == 1:
		eq(reached[0][0], &"wait", "the child's gate")
		near(reached[0][1], 2.0, 1e-6, "at parent time 2.0")
	near(p.time, 2.0, 1e-6, "parent time held")
	p.open_gate(&"wait")
	p.advance(DT)
	ok(p.time > 2.0, "goes on after the gate opens")
	p.skip()


func test_binding_map_and_offset() -> void:
	var cb := CineBuilder.new(2.0, 30)
	var actor := cb.possess("actor", {path = "Missing"})
	cb.transform(actor).pos_key(0.0, Vector3(1, 0, 0)).pos_key(2.0, Vector3(1, 0, 0))
	var child := cb.build()
	var pb := CineBuilder.new(2.0, 30)
	pb.possess("hero", {path = "B"})
	pb.sub(0.0, 2.0, child, {binding_map = {"actor": "hero"}, offset = Transform3D(Basis(), Vector3(10, 0, 0))})
	var p := _player(pb.build())
	p.seek(1.0)
	near_v3(b.global_position, Vector3(11, 0, 0), 1e-6, "the mapped child binding drives the parent's node, under origin * offset")
	near_v3(a.position, Vector3.ZERO, 1e-6, "nothing else moved")
	ok(not p.context().targets.has(StringName("%s@0/actor" % p.sequence.master_tracks[0].id)), "a mapped binding has no own target")
	p.stop()


func test_scoped_bindings_and_restore() -> void:
	# Parent and child both animate "A" with a restore track; their track ids are the same ("t1").
	var cb := CineBuilder.new(2.0, 30)
	var cbox := cb.possess("box", {path = "B"})
	cb.transform(cbox).pos_key(0.0, Vector3(0, 5, 0)).pos_key(2.0, Vector3(0, 7, 0))
	var child := cb.build()
	child.bindings[0].tracks[0].completion = CineTrack.Completion.RESTORE
	var pb := CineBuilder.new(2.0, 30)
	var pbox := pb.possess("box", {path = "A"})
	pb.transform(pbox).pos_key(0.0, Vector3(3, 0, 0)).pos_key(2.0, Vector3(4, 0, 0))
	pb.sub(0.0, 2.0, child)
	var seq := pb.build()
	seq.bindings[0].tracks[0].completion = CineTrack.Completion.RESTORE
	eq(seq.bindings[0].tracks[0].id, child.bindings[0].tracks[0].id, "same track id in both")
	a.position = Vector3(-1, 0, 0)
	b.position = Vector3(0, -1, 0)
	var p := _player(seq)
	p.seek(1.0)
	near_v3(a.position, Vector3(3.5, 0, 0), 1e-6, "parent's box")
	near_v3(b.position, Vector3(0, 6, 0), 1e-6, "child's box (same binding id, scoped)")
	var sid := StringName("%s@0/box" % seq.master_tracks[0].id)
	ok(p.context().targets.get(sid) == b, "child binding under its scoped id")
	p.stop()
	near_v3(a.position, Vector3(-1, 0, 0), 1e-6, "parent's track restored")
	near_v3(b.position, Vector3(0, -1, 0), 1e-6, "child's track restored with its own captured value")


func test_cycle_refused() -> void:
	var x := CineSequence.new()
	x.length = 2.0
	var y := CineSequence.new()
	y.length = 2.0
	var xb := CineBuilder.new(2.0, 30)
	xb.sequence = x
	xb.sub(0.0, 2.0, y)
	var yb := CineBuilder.new(2.0, 30)
	yb.sequence = y
	ok(not CineSubTrack.has_cycle(x), "no cycle yet")
	ok(CineSubTrack.would_cycle(y, x), "adding x to y would cycle")
	ok(CineSubTrack.would_cycle(x, x), "itself")
	yb.sub(0.0, 2.0, x)
	ok(CineSubTrack.has_cycle(x), "cycle found")
	expect_error("plays itself through a Sub / Shot track: skipped")
	var ev := CineEvaluator.new(x)
	eq(ev.scopes.size(), 1, "the evaluator stops at the repeat (x > y, not y > x again)")
	y.master_tracks.clear()   # break the reference cycle so the resources are freed


func test_shot_cuts_and_takes() -> void:
	var parent_cam := add_node(Camera3D.new(), "ParentCam")
	parent_cam.position = Vector3(0, 0, 50)
	var shot_cam := add_node(Camera3D.new(), "ShotCam")
	shot_cam.position = Vector3(0, 0, 7)
	var alt_cam := add_node(Camera3D.new(), "AltCam")
	alt_cam.position = Vector3(0, 0, 9)
	var make_take := func(path: String) -> CineSequence:
		var cb := CineBuilder.new(2.0, 30)
		var c := cb.possess("cam", {path = path})
		cb.cut(0.0, c)
		return cb.build()
	var t1: CineSequence = make_take.call("ShotCam")
	var t2: CineSequence = make_take.call("AltCam")
	var pb := CineBuilder.new(6.0, 30)
	var pc := pb.possess("pcam", {path = "ParentCam"})
	pb.cut(0.0, pc)
	pb.shot(2.0, 4.0, t1)
	pb.sub(4.0, 6.0, t1)
	var p := _player(pb.build())
	p.seek(1.0)
	near(out_cam.global_position.z, 50.0, 1e-6, "parent cut before the shot")
	p.seek(3.0)
	near(out_cam.global_position.z, 7.0, 1e-6, "the shot's cut drives the output")
	eq(p.context().camera_binding, StringName("%s@0/cam" % p.sequence.find_master("Shot").id), "cut signal id is scoped")
	p.seek(5.0)
	near(out_cam.global_position.z, 50.0, 1e-6, "a plain Sub does not output its child's cuts")
	p.stop()
	var pt := CineBuilder.new(4.0, 30)
	pt.shot(0.0, 4.0, null, {takes = [t1, t2], take_index = 1})
	var p2 := _player(pt.build())
	p2.seek(1.0)
	near(out_cam.global_position.z, 9.0, 1e-6, "take_index picks the take")
	eq(CineSubTrack.sequence_of(p2.sequence.find_master("Shot").sections[0]), t2, "sequence_of follows the take")
	p2.stop()


func test_editor_sub_commands_and_takes() -> void:
	var Commands = load("res://addons/cine_sequencer/editor/commands.gd")
	var ur := UndoRedo.new()
	var dir := "user://_take_test"
	DirAccess.make_dir_recursive_absolute(dir)
	var shot := _child()
	ResourceSaver.save(shot, dir + "/shot_a.tres")
	shot.take_over_path(dir + "/shot_a.tres")
	var pb := CineBuilder.new(4.0, 30)
	var s := pb.shot(0.0, 2.0, shot)
	var seq := pb.build()
	var cmd = Commands.new(ur, seq)
	# Cycle guard.
	ok(not cmd.set_sub_sequence(s, seq), "a sequence cannot play itself")
	eq(CineSubTrack.sequence_of(s), shot, "unchanged")
	# take_path numbering.
	eq(Commands.take_path("res://a/shot.tres", func(p): return false), "res://a/shot_t02.tres", "first take file")
	eq(Commands.take_path("res://a/shot_t02.tres", func(p): return false), "res://a/shot_t03.tres", "counts on")
	eq(Commands.take_path("res://a/shot.tres", func(p): return p.ends_with("_t02.tres")), "res://a/shot_t03.tres", "skips used")
	var t2: CineSequence = cmd.new_take(s)
	ok(t2 != null and t2 != shot, "new take made")
	ok(FileAccess.file_exists(dir + "/shot_a_t02.tres"), "saved next to the take")
	eq((s.params.takes as Array).size(), 2, "two takes")
	eq(int(s.params.take_index), 1, "switched to it")
	eq(CineSubTrack.sequence_of(s), t2, "plays the new take")
	cmd.switch_take(s, 0)
	eq(CineSubTrack.sequence_of(s), shot, "switch")
	ur.undo()
	eq(CineSubTrack.sequence_of(s), t2, "undo switch")
	cmd.delete_take(s, 1)
	eq((s.params.takes as Array).size(), 1, "deleted")
	eq(CineSubTrack.sequence_of(s), shot, "back to the remaining take")
	cmd.delete_take(s, 0)
	eq((s.params.takes as Array).size(), 1, "the last take stays")
	ur.undo()
	ur.undo()
	ok(not s.params.has("takes") or (s.params.takes as Array).is_empty(), "undo the new take")
	eq(CineSubTrack.sequence_of(s), shot, "the original again")
	ur.free()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func test_preview_focus_time_mapping() -> void:
	var Preview = load("res://addons/cine_sequencer/editor/preview.gd")
	var inner := _child(2.0)
	var mid_b := CineBuilder.new(3.0, 30)
	var s2 := mid_b.sub(1.0, 3.0, inner, {rate = 2.0})
	var mid := mid_b.build()
	var pb := CineBuilder.new(6.0, 30)
	var s1 := pb.sub(2.0, 5.0, mid, {clip_in = 0.5})
	var pv = Preview.new()
	pv.focus = [s1, s2]
	# root 3.0 -> mid 0.5 + 1.0 = 1.5 -> inner (1.5 - 1.0) * 2 = 1.0
	near(pv.from_root(3.0), 1.0, 1e-9, "root to child")
	near(pv.to_root(1.0), 3.0, 1e-9, "child to root")
	near(pv.from_root(0.0), 0.0, 1e-9, "before the section: clamped to its start")
	var sig_a: String = Preview.signature(pb.build())
	inner.bindings[0].tracks.append(CineVisibilityTrack.new())
	ok(Preview.signature(pb.sequence) != sig_a, "a child's structure is in the session signature")
