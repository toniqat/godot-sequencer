extends "res://tests/test_base.gd"
## Stage 8 time editing (DESIGN_EDITOR 5.1): split, trim, ripple, insert / delete time, key time
## scale, align. Each is one undo step.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


## A sequence with one Property track on a binding; sections given as [start, end] pairs.
func _seq(spans: Array) -> CineSequence:
	var seq := CineSequence.new()
	seq.length = 6.0
	var b := CineBinding.make(&"box", CineBinding.Kind.POSSESS)
	var tr := CinePropertyTrack.new()
	tr.property = "position:x"
	b.tracks.append(tr)
	seq.bindings.append(b)
	for sp in spans:
		tr.sections.append(CineSection.make(sp[0], sp[1]))
	seq.ensure_ids()
	return seq


func _tr(seq: CineSequence) -> CineTrack:
	return seq.bindings[0].tracks[0]


func test_split_keeps_the_curve() -> void:
	var seq := _seq([[0.0, 4.0]])
	var s: CineSection = _tr(seq).sections[0]
	var c := s.ensure_channel(&"value")
	c.add_key(0.0, 0.0, CineChannel.Interp.CUBIC)
	c.add_key(1.0, 3.0, CineChannel.Interp.CUBIC)
	c.add_key(2.5, -1.0, CineChannel.Interp.CUBIC)
	c.add_key(4.0, 2.0, CineChannel.Interp.LINEAR)
	s.add_item({"t": 0.5})
	s.add_item({"t": 3.0})
	var ref: Array = []
	for k in 41:
		ref.append(c.sample(k * 0.1))
	var cmd = Commands.new(ur, seq)
	var r: CineSection = cmd.split_section(s, 1.7)
	ok(r != null, "split")
	eq(_tr(seq).sections.size(), 2, "two sections")
	near(s.end, 1.7, 1e-9, "left ends at the cut")
	near(r.start, 1.7, 1e-9, "right starts there")
	near(r.clip_in, 1.7, 1e-9, "content stays in place")
	var worst := 0.0
	for k in 41:
		var t := k * 0.1
		var part: CineSection = s if t <= 1.7 else r
		worst = maxf(worst, absf(part.channels[&"value"].sample(part.local_time(t)) - float(ref[k])))
	ok(worst < 0.02, "the curve stays (worst %.4f)" % worst)
	eq(s.items.size(), 1, "left item")
	eq(r.items.size(), 1, "right item")
	ok(r.channels[&"value"] != s.channels[&"value"], "own channels")
	ur.undo()
	eq(_tr(seq).sections.size(), 1, "undo")
	eq(s.channels[&"value"].key_count(), 4, "undo keys")
	near(s.end, 4.0, 1e-9, "undo end")
	ok(cmd.split_section(s, 0.0) == null, "not at an edge")


func test_trim_and_ripple() -> void:
	var seq := _seq([[0.0, 2.0], [2.0, 4.0], [4.5, 5.0]])
	var a: CineSection = _tr(seq).sections[0]
	var b: CineSection = _tr(seq).sections[1]
	var c: CineSection = _tr(seq).sections[2]
	var cmd = Commands.new(ur, seq)
	ok(cmd.trim_section(a, 1, 1.5, false), "trim end")
	near(a.end, 1.5, 1e-9, "end")
	near(b.start, 2.0, 1e-9, "no ripple: b stays")
	ur.undo()
	ok(cmd.trim_section(a, 1, 1.5, true), "ripple trim end")
	near(b.start, 1.5, 1e-9, "b follows")
	near(b.end, 3.5, 1e-9, "b keeps its length")
	near(c.start, 4.0, 1e-9, "c follows")
	ok(cmd.trim_section(b, -1, 2.0, true), "ripple trim start")
	near(b.start, 1.5, 1e-9, "b's start stays")
	near(b.end, 3.0, 1e-9, "b shorter")
	near(b.clip_in, 0.5, 1e-9, "the cut head is gone")
	near(c.start, 3.5, 1e-9, "c pulled back")
	ok(cmd.trim_section(b, -1, 2.0, false), "plain trim start")
	near(b.start, 2.0, 1e-9, "start at the playhead")
	near(b.clip_in, 1.0, 1e-9, "content in place")


func test_ripple_delete() -> void:
	var seq := _seq([[0.0, 1.0], [1.0, 2.5], [3.0, 4.0]])
	var secs: Array = _tr(seq).sections.duplicate()
	var cmd = Commands.new(ur, seq)
	cmd.ripple_delete_sections([secs[1]])
	eq(_tr(seq).sections.size(), 2, "deleted")
	near(secs[2].start, 1.5, 1e-9, "the later section moves back")
	near(secs[0].start, 0.0, 1e-9, "the earlier one stays")
	ur.undo()
	eq(_tr(seq).sections.size(), 3, "undo")
	near(secs[2].start, 3.0, 1e-9, "undo position")


func test_insert_time() -> void:
	var seq := _seq([[0.0, 5.0], [3.0, 4.0]])
	var band: CineSection = _tr(seq).sections[0]
	var late: CineSection = _tr(seq).sections[1]
	var c := band.ensure_channel(&"value")
	c.add_key(1.0, 1.0)
	c.add_key(3.0, 3.0)
	band.add_item({"t": 2.5})
	seq.add_marker(CineMarker.make(&"m", 2.5))
	seq.play_range = Vector2(0.5, 4.0)
	var cmd = Commands.new(ur, seq)
	cmd.insert_time(2.0, 1.0)
	eq(Array(c.times), [1.0, 4.0], "keys after the cut move")
	near(float(band.items[0].t), 3.5, 1e-9, "item moves")
	near(band.end, 6.0, 1e-9, "a section across it grows")
	near(late.start, 4.0, 1e-9, "a later section moves")
	near(seq.find_marker(&"m").time, 3.5, 1e-9, "marker")
	near(seq.length, 7.0, 1e-9, "length")
	eq(seq.play_range, Vector2(0.5, 5.0), "range")
	ur.undo()
	eq(Array(c.times), [1.0, 3.0], "undo keys")
	near(seq.length, 6.0, 1e-9, "undo length")
	near(seq.find_marker(&"m").time, 2.5, 1e-9, "undo marker")


func test_delete_time() -> void:
	var seq := _seq([[0.0, 5.0], [1.2, 1.8], [1.5, 3.0], [4.0, 5.0]])
	var secs: Array = _tr(seq).sections.duplicate()
	var band: CineSection = secs[0]
	var c := band.ensure_channel(&"value")
	c.add_key(0.5, 0.0)
	c.add_key(1.5, 1.0)
	c.add_key(3.0, 2.0)
	var across: CineSection = secs[2]
	var c2 := across.ensure_channel(&"value")
	c2.add_key(0.0, 0.0)
	c2.add_key(1.0, 1.0)    # sequence 2.5
	seq.add_marker(CineMarker.make(&"in", 1.5))
	seq.add_marker(CineMarker.make(&"after", 3.0))
	var cmd = Commands.new(ur, seq)
	cmd.delete_time(1.0, 2.0)
	eq(_tr(seq).sections.size(), 3, "the section inside goes")
	eq(Array(c.times), [0.5, 2.0], "keys in the range go, later ones come back")
	near(band.end, 4.0, 1e-9, "shorter")
	near(across.start, 1.0, 1e-9, "starts where the range started")
	near(KeyOps_to_seq(across, 1.0), 1.5, 1e-9, "its later key comes back by the range")
	eq(c2.key_count(), 1, "its key in the range goes")
	near(secs[3].start, 3.0, 1e-9, "a later section moves")
	ok(seq.find_marker(&"in") == null, "marker in the range goes")
	near(seq.find_marker(&"after").time, 2.0, 1e-9, "a later marker moves")
	near(seq.length, 5.0, 1e-9, "length")
	ur.undo()
	eq(_tr(seq).sections.size(), 4, "undo")
	eq(c.key_count(), 3, "undo keys")
	ok(seq.find_marker(&"in") != null, "undo marker")


static func KeyOps_to_seq(s: CineSection, lt: float) -> float:
	return s.start + (lt - s.clip_in) / s.rate


func test_scale_and_align() -> void:
	var seq := _seq([[0.0, 5.0], [1.0, 2.0], [3.0, 3.5]])
	var tr := _tr(seq)
	var s: CineSection = tr.sections[0]
	var c := s.ensure_channel(&"value")
	c.add_key(1.0, 0.0)
	c.add_key(2.0, 1.0)
	c.add_key(4.0, 2.0)
	var cmd = Commands.new(ur, seq)
	var ks := [Selection.key(tr, s, 1.0, &"value"), Selection.key(tr, s, 2.0, &"value")]
	var out: Array = cmd.scale_keys(ks, 1.0, 2.0)
	eq(Array(c.times), [1.0, 3.0, 4.0], "scaled around the first key")
	near(float(out[1].t), 3.0, 1e-9, "selection follows")
	ur.undo()
	eq(Array(c.times), [1.0, 2.0, 4.0], "undo")
	cmd.align_sections([tr.sections[1], tr.sections[2]], 2.5, 1)
	near(tr.sections[1].end, 2.5, 1e-9, "end aligned")
	near(tr.sections[2].end, 2.5, 1e-9, "end aligned")
	near(tr.sections[2].start, 2.0, 1e-9, "length kept")


# --- folders and colour labels (stage 8, DESIGN_EDITOR 4) -------------------------------------------

const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")


func test_folders_and_labels() -> void:
	var b := CineBuilder.new(4.0, 30)
	var a1 := b.possess("a1", {path = "A1"})
	var a2 := b.possess("a2", {path = "A2"})
	var c1 := b.possess("c1", {path = "C1"})
	b.transform(a1).pos_key(0.0, Vector3.ZERO)
	var seq := b.build()
	var cmd = Commands.new(ur, seq)
	cmd.set_folder([a1, a2], "Actors")
	eq(seq.folders.size(), 1, "folder made")
	eq(cmd.folder_of(a2), "Actors", "a2 in it")
	var rows = Rows.new()
	rows.build(seq)
	var kinds: Array = rows.rows.map(func(r): return "%s:%d" % [r.kind, r.depth])
	eq(kinds, ["folder:0", "binding:1", "track:2", "binding:1", "binding:0"], "rows: folder, its bindings deeper, the rest")
	ok(Rows.can_pin(rows.rows[1]), "a binding in a folder can be pinned")
	rows.toggle_row(rows.rows[0])
	rows.build(seq)
	eq(rows.rows.size(), 2, "collapsed folder")
	rows.collapsed.clear()
	rows.filter = "c1"
	rows.build(seq)
	eq(rows.rows.map(func(r): return r.kind), ["binding"], "filter: the folder goes when nothing in it matches")
	rows.filter = "actors"
	rows.build(seq)
	eq(rows.rows.size(), 4, "filter on the folder name keeps its rows")
	rows.filter = ""
	ok(cmd.edit_folder("Actors", {"name": "Cast", "color": Color.RED}), "rename")
	ok(not cmd.edit_folder("Cast", {"name": ""}), "empty name refused")
	eq(cmd.folder_of(a1), "Cast", "renamed")
	cmd.set_folder([a1], "")
	eq(cmd.folder_of(a1), "", "out of the folder")
	cmd.remove_folder("Cast")
	eq(seq.folders.size(), 0, "removed")
	ur.undo()
	eq(cmd.folder_of(a2), "Cast", "undo remove")
	cmd.set_label(c1, Color.BLUE)
	rows.build(seq)
	var crow: Dictionary = rows.rows.filter(func(r): return r.binding == c1)[0]
	eq(Rows.label_color(seq, crow), Color.BLUE, "label")
	cmd.set_label(c1, Color(0, 0, 0, 0))
	ok(not seq.labels.has(c1.id), "label removed")
	ur.undo()
	ok(seq.labels.has(c1.id), "undo")


# --- Motion Trail (stage 8, DESIGN_EDITOR 9.3) ---------------------------------------------------------

const MotionTrail := preload("res://addons/cine_sequencer/editor/motion_trail.gd")


func test_motion_trail_path_and_keys() -> void:
	var b := CineBuilder.new(2.0, 10)
	var box_b := b.possess("box", {path = "TrailBox"})
	b.transform(box_b).pos_key(0.0, Vector3.ZERO).pos_key(1.0, Vector3(2, 0, 0), "linear").pos_key(2.0, Vector3(2, 0, 4))
	var seq := b.build()
	var box := add_node(Node3D.new(), "TrailBox") as Node3D
	var p := make_player(seq)
	p.seek(0.5)
	var at := MotionTrail.sample_times(0.0, 2.0, seq.fps)
	eq(at.size(), 21, "one sample per frame")
	var tr = MotionTrail.new()
	tr.compute(seq.bindings[0], &"box", box, p.context(), at)
	eq(tr.points.size(), 21, "points")
	near_v3(tr.points[10], Vector3(2, 0, 0), 1e-4, "at 1 s")
	near_v3(tr.points[0], Vector3.ZERO, 1e-4, "at 0")
	near_v3(box.position, Vector3(1, 0, 0), 1e-4, "the node is back at the current frame")
	eq(tr.keys.size(), 3, "three position keys")
	near_v3(tr.keys[2].pos, Vector3(2, 0, 4), 1e-4, "key position")
	eq(MotionTrail.sample_times(0.0, 100.0, 30).size(), MotionTrail.MAX_SAMPLES, "capped")
	# Drag math: a camera looking down -Z; a screen move goes along the plane facing it.
	var cam := Camera3D.new()
	var vp := SubViewport.new()
	vp.size = Vector2i(200, 100)
	tree.root.add_child(vp)
	vp.add_child(cam)
	cam.position = Vector3(0, 0, 10)
	var sp: Vector2 = MotionTrail.screen_of(cam, Vector3.ZERO)
	near(sp.x, 100.0, 1e-3, "centre")
	var moved: Vector3 = MotionTrail.drag_point(cam, Vector3.ZERO, sp + Vector2(10, 0))
	near(moved.z, 0.0, 1e-4, "stays on the plane")
	ok(moved.x > 0.0, "moves right")
	eq(tr.key_at(cam, MotionTrail.screen_of(cam, Vector3(2, 0, 0)) + Vector2(3, 0)), 1, "hit the key dot")
	var parent := add_node(Node3D.new(), "TrailParent") as Node3D
	parent.rotation_degrees.y = 90.0
	var child := Node3D.new()
	parent.add_child(child)
	var xt := CineTransformTrack.new()
	xt.use_origin = false
	near_v3(MotionTrail.local_delta(xt, child, Transform3D(), Vector3(1, 0, 0)), Vector3(0, 0, 1), 1e-4, "through the parent")
	xt.use_origin = true
	near_v3(MotionTrail.local_delta(xt, child, Transform3D(), Vector3(1, 0, 0)), Vector3(1, 0, 0), 1e-4, "through the origin")
	p.abort()


func test_set_key_values_live() -> void:
	var seq := _seq([[0.0, 4.0]])
	var s: CineSection = _tr(seq).sections[0]
	var c := s.ensure_channel(&"value")
	c.add_key(1.0, 2.0)
	var cmd = Commands.new(ur, seq)
	cmd.begin("Move")
	cmd.set_key_values_live(s, 1.0, {&"value": 5.0, &"nope": 1.0})
	cmd.set_key_values_live(s, 1.0, {&"value": 7.0})
	cmd.commit()
	near(c.values[0], 7.0, 1e-9, "set")
	ok(not s.channels.has(&"nope"), "a missing channel is left alone")
	ur.undo()
	near(c.values[0], 2.0, 1e-9, "undo")
