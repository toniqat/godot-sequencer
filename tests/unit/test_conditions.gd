extends "res://tests/test_base.gd"
## Conditions (RUNTIME 4.9, CineCondition): track, section and row conditions (all flags hold,
## invert), branches as overlapping sections, flags from the dictionary or flag_fn, once per
## playback or every frame (refresh_conditions), seek == play, Event keys and skip events, Camera
## Cut sections, a Sub section's child (its gates too), hold sections; the editor commands with
## undo, row conditions following a deleted row, text form, flags_of.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const DT := 1.0 / 30.0

var a: Node3D
var events: Array = []


func before_each() -> void:
	a = add_node(Node3D.new(), "A")
	events = []


## A Transform track on A with one section per row: row 0 moves to x = 1, row 1 to x = 2.
func _branch_seq() -> CineSequence:
	var b := CineBuilder.new(2.0, 30)
	var box := b.possess("box", {path = "A"})
	var tr := CineTransformTrack.new()
	tr.use_origin = false
	for row in 2:
		var s := CineSection.make(0.0, 2.0)
		s.row = row
		var c := s.ensure_channel(&"loc.x")
		c.add_key(0.0, 0.0)
		c.add_key(2.0, row + 1.0)
		tr.add_section(s)
	box.tracks.append(tr)
	b.event(1.0, &"ping")
	return b.build()


func _track(seq: CineSequence) -> CineTrack:
	return seq.bindings[0].tracks[0]


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.event.connect(func(n, _args): events.append(n))
	return p


func test_text_form() -> void:
	var c := CineCondition.make(" a , !b,, !!c ", true)
	eq(CineCondition.to_text(c), "a, !b, c", "parsed and written back")
	eq(c.every_frame, true, "every frame kept")
	eq(CineCondition.make("  "), {}, "empty text: no condition")
	ok(CineCondition.is_empty({}), "empty")
	var read := func(n): return n == &"a"
	ok(CineCondition.holds(CineCondition.make("a"), read), "a holds")
	ok(not CineCondition.holds(CineCondition.make("a, b"), read), "all must hold")
	ok(CineCondition.holds(CineCondition.make("a, !b"), read), "inverted")


func test_section_branches() -> void:
	var seq := _branch_seq()
	var tr := _track(seq)
	CineBuilder.condition(tr.sections[0], "rich")
	CineBuilder.condition(tr.sections[1], "!rich")
	var p := _player(seq)
	p.seek(2.0)
	near(a.position.x, 2.0, 1e-6, "flag off: the !rich section")
	p.stop()
	p.flags = {"rich": true}
	p.seek(2.0)
	near(a.position.x, 1.0, 1e-6, "flag on: the rich section")
	p.stop()
	p.flags = {}
	p.flag_fn = func(n): return n == &"rich"
	p.seek(1.0)
	near(a.position.x, 0.5, 1e-6, "flag_fn wins over the dictionary")
	p.stop()


func test_track_and_row_conditions() -> void:
	var seq := _branch_seq()
	var tr := _track(seq)
	CineBuilder.row_condition(tr, 1, "hard")
	var p := _player(seq)
	p.seek(2.0)
	near(a.position.x, 1.0, 1e-6, "row 1 off: row 0 alone")
	p.stop()
	p.flags = {"hard": true}
	p.seek(2.0)
	near(a.position.x, 1.5, 1e-6, "both rows: mixed")
	p.stop()
	CineBuilder.condition(tr, "hard, !easy")
	p.flags = {"hard": true, "easy": true}
	a.position = Vector3(9, 0, 0)
	p.seek(2.0)
	near(a.position.x, 9.0, 1e-6, "track off: nothing written")
	p.stop()
	eq(CineCondition.flags_of(seq), PackedStringArray(["easy", "hard"]), "flags_of")


func test_once_or_every_frame() -> void:
	var seq := _branch_seq()
	var tr := _track(seq)
	CineBuilder.condition(tr.sections[1], "late")
	var p := _player(seq)
	p.play()
	p.advance(0.5)
	p.flags = {"late": true}
	p.advance(DT)
	var x := 0.5 + DT
	near(a.position.x, x * 0.5, 1e-6, "read once: row 1 stays off")
	p.refresh_conditions()
	p.advance(DT)
	x += DT
	near(a.position.x, (x * 0.5 + x) * 0.5, 1e-6, "refresh reads the flag again")
	p.stop()
	tr.sections[1].condition = CineCondition.make("late", true)
	p.flags = {}
	p.play()
	p.advance(0.5)
	near(a.position.x, 0.25, 1e-6, "every frame: off")
	p.flags = {"late": true}
	p.advance(DT)
	x = 0.5 + DT
	near(a.position.x, (x * 0.5 + x) * 0.5, 1e-6, "every frame: on at once")
	p.stop()


func test_seek_equals_play() -> void:
	var seq := _branch_seq()
	CineBuilder.condition(_track(seq).sections[0], "!rich")
	CineBuilder.condition(_track(seq).sections[1], "rich")
	var p := _player(seq)
	p.flags = {"rich": true}
	p.play()
	var played: Array = []
	while p.is_playing():
		p.advance(DT)
		played.append([p.time, a.position.x])
	var q := _player(seq)
	q.flags = {"rich": true}
	var worst := 0.0
	for f in played:
		q.seek(f[0])
		worst = maxf(worst, absf(a.position.x - f[1]))
	near(worst, 0.0, 1e-9, "seek == play")


func test_events_and_skip() -> void:
	var seq := _branch_seq()
	var ev: CineEventTrack = null
	for t in seq.master_tracks:
		if t is CineEventTrack:
			ev = t
	ev.sections[0].items[0]["on_skip"] = true
	CineBuilder.condition(ev.sections[0], "talk")
	var p := _player(seq)
	p.play()
	while p.is_playing():
		p.advance(DT)
	eq(events.size(), 0, "conditional event off")
	p.play()
	p.skip()
	eq(events.size(), 0, "skip leaves it out too")
	p.flags = {"talk": true}
	p.play()
	p.skip()
	eq(events, [&"ping"], "on: fires on skip")


func test_camera_cut_section() -> void:
	var b := CineBuilder.new(2.0, 30)
	var c1 := b.spawn_camera("c1")
	var c2 := b.spawn_camera("c2")
	b.transform(c1).pos_key(0.0, Vector3(1, 0, 0))
	b.transform(c2).pos_key(0.0, Vector3(2, 0, 0))
	b.cut(0.0, c1)
	var second := b.cut(1.0, c2)
	CineBuilder.condition(second.section, "alt")
	var seq := b.build()
	# The first cut reaches the end, the second (later start) wins while it plays.
	for t in seq.master_tracks:
		if t is CineCameraCutTrack:
			t.sections[0].end = 2.0
	var cam: Camera3D = add_node(Camera3D.new(), "Out")
	var p := _player(seq)
	p.output_camera = cam
	p.seek(1.5)
	near(cam.global_position.x, 1.0, 1e-5, "cut off: the first camera goes on")
	p.stop()
	p.flags = {"alt": true}
	p.seek(1.5)
	near(cam.global_position.x, 2.0, 1e-5, "cut on")
	p.stop()


func test_sub_section_and_gates() -> void:
	var cb := CineBuilder.new(1.0, 30)
	var box := cb.possess("box", {path = "A"})
	cb.transform(box).pos_key(0.0, Vector3(5, 0, 0))
	cb.marker(&"wait", 0.5, CineMarker.Kind.GATE)
	var child := cb.build()
	var pb := CineBuilder.new(2.0, 30)
	var s := pb.sub(0.0, 1.0, child)
	CineBuilder.condition(s, "show")
	var seq := pb.build()
	var p := _player(seq)
	var reached: Array = []
	p.gate_reached.connect(func(g): reached.append(g))
	p.play()
	for i in 90:
		p.advance(DT)
	ok(not p.is_playing(), "off: the child's gate does not hold")
	eq(reached.size(), 0, "no gate reached")
	near(a.position.x, 0.0, 1e-6, "child not played")
	p.flags = {"show": true}
	p.play()
	for i in 30:
		p.advance(DT)
	eq(reached, [&"wait"], "on: the child's gate holds")
	near(a.position.x, 5.0, 1e-6, "child played")
	p.stop()


func test_hold_section_condition() -> void:
	var seq := _branch_seq()
	var tr := _track(seq)
	var s: CineSection = tr.sections[0]
	s.end = 1.0
	s.hold_until_done = true
	s.hold_gate = &"line"
	CineBuilder.condition(s, "speak")
	var p := _player(seq)
	p.play()
	for i in 60:
		p.advance(DT)
	ok(p.time > 1.5, "off: no hold")
	p.stop()
	p.flags = {"speak": true}
	p.play()
	for i in 60:
		p.advance(DT)
	near(p.time, 1.0, 1e-6, "on: holds at its end")
	p.stop()


func test_commands_with_undo() -> void:
	var ur := UndoRedo.new()
	var seq := _branch_seq()
	var cmd := Commands.new(ur, seq)
	var tr := _track(seq)
	var s: CineSection = tr.sections[1]
	cmd.set_condition(s, CineCondition.make("a"))
	eq(CineCondition.to_text(s.condition), "a", "section condition")
	cmd.set_condition(tr, CineCondition.make("!b", true))
	eq(tr.condition.every_frame, true, "track condition")
	cmd.set_row_condition(tr, 1, CineCondition.make("c"))
	eq(CineCondition.to_text(CineCondition.row_condition(tr, 1)), "c", "row condition")
	ur.undo()
	ok(tr.row_conditions.is_empty(), "undo row")
	ur.undo()
	ok(tr.condition.is_empty(), "undo track")
	ur.undo()
	ok(s.condition.is_empty(), "undo section")
	# Row conditions follow their rows when a row above is deleted.
	tr.settings["lanes"] = 3
	var s3 := CineSection.make(0.0, 1.0)
	s3.row = 2
	tr.add_section(s3)
	tr.row_conditions = {1: CineCondition.make("one"), 2: CineCondition.make("two")}
	cmd.remove_lane(tr, 1)
	eq(CineCondition.to_text(CineCondition.row_condition(tr, 1)), "two", "row 2 moved up with its condition")
	ok(CineCondition.row_condition(tr, 2).is_empty(), "nothing left at 2")
	eq(s3.row, 1, "its section too")
	ur.undo()
	eq(CineCondition.to_text(CineCondition.row_condition(tr, 1)), "one", "undo")
	var copy := Commands.copy_track(tr)
	copy.row_conditions[1]["all"].clear()
	eq(CineCondition.to_text(CineCondition.row_condition(tr, 1)), "one", "a copied track has its own conditions")
	ur.free()


func test_save_load() -> void:
	var seq := _branch_seq()
	var tr := _track(seq)
	CineBuilder.condition(tr, "x")
	CineBuilder.condition(tr.sections[0], "!y", true)
	CineBuilder.row_condition(tr, 1, "z")
	var path := "user://_cond_test.tres"
	ResourceSaver.save(seq, path)
	var back := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
	var t2 := _track(back)
	eq(CineCondition.to_text(t2.condition), "x", "track")
	eq(CineCondition.to_text(t2.sections[0].condition), "!y", "section")
	eq(t2.sections[0].condition.every_frame, true, "every frame")
	eq(CineCondition.to_text(CineCondition.row_condition(t2, 1)), "z", "row")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
