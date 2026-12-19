extends "res://tests/test_base.gd"
## Stage 6 curve editor: channel curve tools (ease to cubic, fit / reduce) and the curve view
## commands (move with value, tangents, flatten, weighted, convert, reduce) with undo.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const CurveView := preload("res://addons/cine_sequencer/editor/curve_view.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


func _seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var box := b.possess("box", {path = "Box"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(1.0, Vector3(2, 1, 0), "in_out_cubic").pos_key(3.0, Vector3(4, 0, 0))
	return b.build()


func _track(seq: CineSequence) -> CineTrack:
	return seq.bindings[0].tracks[0]


func _ch(seq: CineSequence, n: StringName) -> CineChannel:
	return _track(seq).sections[0].channels[n]


func _max_err(c: CineChannel, ref: Callable, a: float, b: float) -> float:
	var worst := 0.0
	for k in 101:
		var t := lerpf(a, b, k / 100.0)
		worst = maxf(worst, absf(c.sample(t) - float(ref.call(t))))
	return worst


func test_ease_to_cubic_follows_the_ease() -> void:
	for name in ["in_out_cubic", "in_out_sine", "out_quad", "in_quad"]:
		var c := CineChannel.make()
		c.add_key(0.0, 1.0, CineChannel.Interp.EASE, name)
		c.add_key(2.0, 5.0, CineChannel.Interp.LINEAR)
		c.add_key(3.0, 2.0)
		var ref := func(t: float) -> float: return lerpf(1.0, 5.0, CineRegistry.apply_ease(name, t / 2.0))
		var after_ref := c.sample(2.5)
		ok(c.ease_to_cubic(0), "%s converted" % name)
		eq(c.interps[0], CineChannel.Interp.CUBIC, "%s cubic" % name)
		ok(_max_err(c, ref, 0.0, 2.0) < 0.04, "%s close (err %.4f)" % [name, _max_err(c, ref, 0.0, 2.0)])
		near(c.sample(2.5), after_ref, 1e-9, "%s next segment unchanged" % name)
		near(c.sample(0.0), 1.0, 1e-9, "%s start" % name)
		near(c.sample(2.0), 5.0, 1e-9, "%s end" % name)
	var lin := CineChannel.make()
	lin.add_key(0.0, 0.0)
	lin.add_key(1.0, 1.0)
	ok(not lin.ease_to_cubic(0), "a linear segment is not converted")


func test_fit_keeps_within_tolerance() -> void:
	var ts := PackedFloat64Array()
	var vs := PackedFloat64Array()
	for k in 121:
		var t := k / 30.0
		ts.append(t)
		vs.append(sin(t * 2.0) * 3.0 + t)
	var c := CineChannel.fit(ts, vs, 0.01)
	ok(c.key_count() < 30, "far fewer keys (%d)" % c.key_count())
	var worst := 0.0
	for k in ts.size():
		worst = maxf(worst, absf(c.sample(ts[k]) - vs[k]))
	ok(worst <= 0.01 + 1e-9, "within tolerance at the samples (%.5f)" % worst)
	near(c.times[0], 0.0, 1e-9, "first sample kept")
	near(c.times[c.key_count() - 1], 4.0, 1e-9, "last sample kept")


func test_reduce_range_keeps_outside_keys() -> void:
	var c := CineChannel.make()
	for k in 41:
		var t := k / 10.0
		c.add_key(t, t * 2.0, CineChannel.Interp.LINEAR)   # a straight line: reduces to its ends
	c.add_key(5.0, 0.0, CineChannel.Interp.CONSTANT)
	var removed := c.reduce_range(1.0, 3.0, 0.001)
	eq(removed, 19, "the inner keys of the straight part removed")
	ok(c.times.has(1.0) and c.times.has(3.0), "range ends kept")
	ok(c.times.has(0.5) and c.times.has(3.5) and c.times.has(5.0), "keys outside kept")
	near(c.sample(2.0), 4.0, 1e-6, "same curve")


func test_move_curve_keys_with_value_and_undo() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var tr := _track(seq)
	var s: CineSection = tr.sections[0]
	var cx := _ch(seq, &"loc.x")
	var k := Selection.key(tr, s, 1.0, &"loc.x")
	cmd.begin("Move keys")
	var moved := cmd.move_curve_keys_live([k], 0.5, {cx: 1.5})
	cmd.commit()
	near(moved[0].t, 1.5, 1e-9, "returned key at the new time")
	var i := cx.times.find(1.5)
	ok(i >= 0, "key moved in time")
	near(cx.values[i], 3.5, 1e-9, "value stepped")
	ok(_ch(seq, &"loc.y").times.has(1.0), "other channels keep their key")
	ur.undo()
	ok(cx.times.has(1.0) and not cx.times.has(1.5), "undo time")
	near(cx.values[cx.times.find(1.0)], 2.0, 1e-9, "undo value")


func test_tangent_edit_flatten_weighted() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var tr := _track(seq)
	var s: CineSection = tr.sections[0]
	var cx := _ch(seq, &"loc.x")
	var k := Selection.key(tr, s, 1.0, &"loc.x")
	cmd.begin("Edit tangent")
	cmd.set_tangent_live(k, 1, 0.75)
	cmd.commit()
	eq(cx.tangent_modes[1], CineChannel.TangentMode.USER, "user after a handle drag")
	near(cx.tan_in[1], 0.75, 1e-9, "both sides follow (in)")
	near(cx.tan_out[1], 0.75, 1e-9, "both sides follow (out)")
	eq(cx.interps[1], CineChannel.Interp.CUBIC, "out segment made cubic")
	cmd.begin("Edit tangent")
	cmd.set_tangent_live(k, -1, -2.0, -1.0, true)
	cmd.commit()
	eq(cx.tangent_modes[1], CineChannel.TangentMode.BREAK, "Alt breaks")
	near(cx.tan_in[1], -2.0, 1e-9, "in side set")
	near(cx.tan_out[1], 0.75, 1e-9, "out side kept")
	cmd.flatten_keys([k])
	near(cx.tan_in[1], 0.0, 1e-9, "flat in")
	near(cx.tan_out[1], 0.0, 1e-9, "flat out")
	var before := cx.sample(1.7)
	cmd.set_weighted([k], true)
	ok(cx.weight_out[1] > 0.0 and cx.weight_in[1] > 0.0, "weights set")
	near(cx.sample(1.7), before, 1e-4, "weighting at a third keeps the curve")
	cmd.begin("Edit tangent")
	cmd.set_tangent_live(k, 1, 0.0, 1.5)
	cmd.commit()
	near(cx.weight_out[1], 1.5, 1e-9, "weight dragged")
	ok(absf(cx.sample(1.7) - before) > 1e-3, "a longer handle changes the curve")
	ur.undo()
	ur.undo()
	ur.undo()
	ur.undo()
	ur.undo()
	eq(cx.tangent_modes[1], CineChannel.TangentMode.AUTO, "undo back to auto")


func test_convert_and_reduce_commands() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var tr := _track(seq)
	var s: CineSection = tr.sections[0]
	var cx := _ch(seq, &"loc.x")
	var k := Selection.key(tr, s, 1.0, &"loc.x")
	eq(cx.interps[1], CineChannel.Interp.EASE, "ease from the builder")
	cmd.convert_to_bezier([k])
	eq(cx.interps[1], CineChannel.Interp.CUBIC, "converted")
	eq(_ch(seq, &"loc.y").interps[1], CineChannel.Interp.EASE, "other channel untouched")
	ur.undo()
	eq(cx.interps[1], CineChannel.Interp.EASE, "undo convert")
	# Dense keys on a line, reduced through the command (relative tolerance).
	var c := _ch(seq, &"loc.z")
	for j in 20:
		c.add_key(1.0 + j * 0.1, 0.0, CineChannel.Interp.LINEAR)
	var keys := [Selection.key(tr, s, 1.0, &"loc.z"), Selection.key(tr, s, 2.9, &"loc.z")]
	var n0 := c.key_count()
	var removed := cmd.reduce_keys(keys, 0.01, true)
	ok(removed > 10, "keys removed (%d)" % removed)
	eq(c.key_count(), n0 - removed, "count matches")
	ur.undo()
	eq(c.key_count(), n0, "undo reduce")


func test_add_curve_key_and_curves_for() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var tr := _track(seq)
	var s: CineSection = tr.sections[0]
	var cx := _ch(seq, &"loc.x")
	var v := cx.sample(2.0)
	var k := cmd.add_curve_key(tr, s, &"loc.x", 2.0, v)
	ok(not k.is_empty(), "key returned")
	ok(cx.times.has(2.0), "key added")
	near(cx.values[cx.times.find(2.0)], v, 1e-9, "on the curve")
	var sel := Selection.new()
	sel.track = tr
	var all := CurveView.curves_for(sel, seq)
	eq(all.size(), 3, "a transform track shows the float channels its section holds")
	sel.sub = "c:loc.x"
	var one := CurveView.curves_for(sel, seq)
	eq(one.size(), 1, "a channel row shows one curve")
	eq(one[0].name, &"loc.x", "that channel")
	sel.track = null
	sel.keys = [Selection.key(tr, s, 0.0, &"loc.y")]
	var by_key := CurveView.curves_for(sel, seq)
	eq(by_key.size(), 1, "selected channel keys show their curves")
	ur.undo()
	ok(not cx.times.has(2.0), "undo add")


func test_bake_reference_to_keys() -> void:
	var seq := CineSequence.new()
	seq.length = 4.0
	var b := CineBinding.make(&"hero")
	b.lookup = {"path": "Hero"}
	var ref := CineReferenceTrack.new()
	ref.apply = true
	var sec := CineSection.make(0.0, 4.0)
	ref.add_section(sec)
	b.add_track(ref)
	seq.bindings.append(b)
	seq.ensure_ids()
	var lx := sec.ensure_channel(&"loc.x")
	var ry := sec.ensure_channel(&"rot.y")
	var fov := sec.ensure_channel(&"fov")
	var mod := sec.ensure_channel(&"modulate.a")
	for k in 121:
		var t := k / 30.0
		lx.add_key(t, t * 2.0, CineChannel.Interp.LINEAR)
		ry.add_key(t, sin(t) * 90.0, CineChannel.Interp.LINEAR)
		fov.add_key(t, 50.0 if t < 2.0 else 50.0 - (t - 2.0) * 5.0, CineChannel.Interp.LINEAR)
		mod.add_key(t, 1.0, CineChannel.Interp.LINEAR)
	var cmd := Commands.new(ur, seq)
	var made := cmd.bake_reference(ref, 0.01)
	eq(made.size(), 3, "transform, fov and modulate tracks")
	ok(made[0] is CineTransformTrack and not (made[0] as CineTransformTrack).use_origin, "transform track, global values")
	var bx: CineChannel = made[0].sections[0].channels[&"loc.x"]
	ok(bx.key_count() <= 3, "a straight line bakes to few keys (%d)" % bx.key_count())
	var by: CineChannel = made[0].sections[0].channels[&"rot.y"]
	ok(by.key_count() < 30, "a sine bakes to fewer keys (%d)" % by.key_count())
	var worst := 0.0
	for k in 121:
		var t := k / 30.0
		worst = maxf(worst, absf(by.sample(t) - sin(t) * 90.0))
	ok(worst <= 0.011, "within the tolerance (%.4f)" % worst)
	var pf: CinePropertyTrack = made[1]
	eq(String(pf.property), "fov", "fov property")
	eq(pf.value_type, TYPE_FLOAT, "float")
	ok(pf.sections[0].channels.has(&"value"), "value channel")
	var pm: CinePropertyTrack = made[2]
	eq(String(pm.property), "modulate", "colour base")
	eq(pm.value_type, TYPE_COLOR, "colour track")
	ok(not ref.apply, "reference turned off")
	eq(b.tracks.size(), 4, "tracks added to the binding")
	ur.undo()
	eq(b.tracks.size(), 1, "undo removes them")
	ok(ref.apply, "undo turns the reference back on")


func test_ghost_helpers() -> void:
	var Ghosts = load("res://addons/cine_sequencer/editor/ghosts.gd")
	var ref := CineReferenceTrack.new()
	ref.sampler = &"camera"
	var sec := CineSection.make(0.0, 2.0)
	ref.add_section(sec)
	var lx := sec.ensure_channel(&"loc.x")
	var ry := sec.ensure_channel(&"rot.y")
	var fov := sec.ensure_channel(&"fov")
	lx.add_key(0.0, 0.0)
	lx.add_key(2.0, 4.0)
	ry.add_key(0.0, 0.0)
	ry.add_key(2.0, 90.0)
	fov.add_key(0.0, 40.0)
	fov.add_key(2.0, 60.0)
	ok(Ghosts.is_camera(ref), "camera source")
	var xf: Transform3D = Ghosts.ghost_transform(ref, 1.0)
	near_v3(xf.origin, Vector3(2, 0, 0), 1e-6, "recorded position at t")
	near(rad_to_deg(xf.basis.get_euler(EULER_ORDER_YXZ).y), 45.0, 1e-3, "recorded rotation at t")
	near(Ghosts.ghost_fov(ref, 1.0, 50.0), 50.0, 1e-6, "fov at t")
	var other := CineReferenceTrack.new()
	var s2 := CineSection.make(0.0, 1.0)
	other.add_section(s2)
	s2.ensure_channel(&"modulate:a").add_key(0.0, 1.0)
	ok(not Ghosts.is_camera(other), "not a camera")
	eq(Ghosts.ghost_transform(other, 0.5), null, "no transform channels")
	eq(Ghosts.frustum(50.0, 16.0 / 9.0).size(), 16, "frustum: 8 lines")
	# A ghost on a scene: a copy of the matched node, see-through, not owned.
	var root := Node3D.new()
	tree.root.add_child(root)
	var hero := MeshInstance3D.new()
	hero.name = "Hero"
	hero.mesh = BoxMesh.new()
	root.add_child(hero)
	var seq := CineSequence.new()
	var b := CineBinding.make(&"hero")
	b.lookup = {"path": "Hero"}
	var r2 := CineReferenceTrack.new()
	var s3 := CineSection.make(0.0, 1.0)
	r2.add_section(s3)
	s3.ensure_channel(&"loc.y").add_key(0.0, 3.0)
	b.add_track(r2)
	seq.bindings.append(b)
	var path := "user://_ghost_test.ref.tres"
	ResourceSaver.save(seq, path)
	var g = Ghosts.new()
	var cur := CineBinding.make(&"other_id")
	cur.lookup = {"path": "Hero"}
	var n: int = g.open(path, root, func(id): return hero if id == &"other_id" else null, [cur])
	eq(n, 1, "one ghost")
	g.update(0.5)
	var ghost: Node3D = g.ghosts[&"hero"].node
	ok(ghost is MeshInstance3D and ghost != hero, "a copy of the node matched by path")
	near((ghost as GeometryInstance3D).transparency, Ghosts.ALPHA, 1e-6, "see-through")
	near(ghost.global_position.y, 3.0, 1e-6, "at the recorded place")
	ok(ghost.owner == null, "not saved with the scene")
	g.close()
	eq(g.ghosts.size(), 0, "closed")
	root.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
