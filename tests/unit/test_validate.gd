extends "res://tests/test_base.gd"
## Stage 8 sequence checks (DESIGN_EDITOR 12): validator.gd messages and the scene resolver.

const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")


func _texts(msgs: Array, level: String) -> Array:
	return msgs.filter(func(m): return m.level == level).map(func(m): return m.text)


func _has(msgs: Array, level: String, part: String) -> bool:
	return _texts(msgs, level).any(func(t): return t.contains(part))


func test_clean_sequence_has_no_problems() -> void:
	var b := CineBuilder.new(3.0, 30)
	var box := b.possess("box", {path = "Box"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3.ONE, "in_out")
	var cam := b.spawn_camera("cam")
	b.cut(0.0, cam)
	var msgs := Validator.check(b.build())
	eq(Validator.count(msgs, Validator.ERROR), 0, "no errors " + str(Validator.format(msgs)))
	eq(Validator.count(msgs, Validator.WARNING), 0, "no warnings")


func test_problems_are_found() -> void:
	var b := CineBuilder.new(3.0, 30)
	var box := b.possess("box", {path = "Box", required = true})
	var lost := b.possess("lost", {path = "Nowhere"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3.ONE)
	var cam := b.spawn_camera("cam")
	b.cut(0.0, cam)
	b.marker("wait", 1.0, CineMarker.Kind.GATE)
	var seq := b.build()
	# A cut to a camera that does not exist, a section past the end, an unknown ease.
	var cut_tr := seq.find_master("Camera Cut")
	var bad := CineSection.make(2.0, 4.0)
	bad.params["camera"] = &"ghost"
	bad.ease_in_curve = "no_such_ease"
	cut_tr.sections.append(bad)
	var c: CineChannel = seq.bindings[0].tracks[0].sections[0].channels[&"loc.x"]
	c.interps[0] = CineChannel.Interp.EASE
	c.eases[0] = "wobble_unknown"
	# A Sub section without a sequence and one that plays the sequence itself.
	var sub := CineSubTrack.new()
	var s1 := CineSection.make(0.0, 1.0)
	var s2 := CineSection.make(1.0, 2.0)
	s2.params["sequence"] = seq
	sub.sections.append(s1)
	sub.sections.append(s2)
	seq.master_tracks.append(sub)
	# A track type nobody registered.
	var unknown := CineTrack.new()
	unknown.type = "ProjectThing"
	seq.bindings[0].tracks.append(unknown)
	seq.ensure_ids()
	var root := Node3D.new()
	var bx := Node3D.new()
	bx.name = "Box"
	root.add_child(bx)
	var msgs := Validator.check(seq, Validator.scene_resolver(seq, root))
	ok(_has(msgs, Validator.ERROR, "'ghost' does not exist"), "missing camera")
	ok(_has(msgs, Validator.WARNING, "outside the sequence"), "section past the end")
	ok(_has(msgs, Validator.ERROR, "'no_such_ease'"), "unknown section ease")
	ok(_has(msgs, Validator.ERROR, "'wobble_unknown'"), "unknown key ease")
	ok(_has(msgs, Validator.ERROR, "has no sequence"), "sub without a sequence")
	ok(_has(msgs, Validator.ERROR, "a cycle"), "sub cycle")
	ok(_has(msgs, Validator.WARNING, "'ProjectThing' is not registered"), "unknown track type")
	ok(_has(msgs, Validator.WARNING, "'lost' is not found"), "lookup miss")
	ok(not _has(msgs, Validator.ERROR, "'box'"), "box found in the scene")
	ok(_has(msgs, Validator.INFO, "Gate 'wait'"), "gate info")
	var picked: Array = msgs.filter(func(m): return m.text.contains("ghost"))
	eq(picked[0].section, bad, "the message points at the section")
	bx.free()
	msgs = Validator.check(seq, Validator.scene_resolver(seq, root))
	ok(_has(msgs, Validator.ERROR, "'box' is required"), "required binding missing")
	root.free()
	seq.master_tracks.clear()
