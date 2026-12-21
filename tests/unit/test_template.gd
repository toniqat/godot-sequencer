extends "res://tests/test_base.gd"
## A Sub track on a binding (RUNTIME 5.1, UE Template Sequence): the child's first binding plays on
## the binding (no own target), an explicit binding_map wins, other child bindings play on their
## own; value scales (location, rotation, scale, property paths) and their product through nested
## subsequences; seek == play, cycles through binding tracks, the track fits a binding, validation.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")
const DT := 1.0 / 30.0

var a: Node3D
var b: Node3D


func before_each() -> void:
	a = add_node(Node3D.new(), "A")
	b = add_node(Node3D.new(), "B")


## A template: one binding "actor" (no lookup) that rises 2 m and turns 90 degrees over 2 s,
## additive so it plays on top of where the actor is.
func _template() -> CineSequence:
	var cb := CineBuilder.new(2.0, 30)
	var actor := cb.possess("actor")
	cb.transform(actor).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(0, 2, 0)) \
			.rot_key(0.0, Vector3.ZERO).rot_key(2.0, Vector3(0, 90, 0))
	var seq := cb.build()
	var tr: CineTrack = seq.bindings[0].tracks[0]
	tr.sections[0].blend = CineSection.Blend.ADDITIVE
	return seq


func _parent(child: CineSequence, opts := {}) -> CineSequence:
	var pb := CineBuilder.new(2.0, 30)
	var hero := pb.possess("hero", {path = "B"})
	pb.sub_on(hero, 0.0, 2.0, child, opts)
	return pb.build()


func test_first_binding_plays_on_the_track_binding() -> void:
	b.position = Vector3(5, 0, 0)
	var seq := _parent(_template())
	var p := make_player(seq)
	p.seek(1.0)
	near_v3(b.position, Vector3(5, 1, 0), 1e-5, "the template moves the hero")
	near(b.rotation_degrees.y, 45.0, 1e-3, "and turns it")
	var tid: StringName = seq.bindings[0].tracks[0].id
	ok(not p.context().targets.has(StringName("hero/%s@0/actor" % tid)) and p.context().targets.size() == 1,
			"no own target for the template binding")
	p.stop()
	ok(seq.bindings[0].tracks[0] is CineSubTrack, "a Sub track on the binding")
	ok(Commands.track_fits(seq.bindings[0].tracks[0], true), "fits a binding")
	ok(Commands.track_fits(seq.bindings[0].tracks[0], false), "and the master")


func test_explicit_map_and_other_bindings() -> void:
	var child := _template()
	var cb := CineBuilder.new(2.0, 30)
	var prop := child.bindings[0]
	var other := CineBinding.new()
	other.id = &"prop"
	other.lookup = {"path": "A"}
	var tr := CineTransformTrack.new()
	tr.use_origin = false
	var s := CineSection.make(0.0, 2.0)
	s.ensure_channel(&"loc.x").add_key(0.0, 7.0)
	tr.add_section(s)
	other.tracks.append(tr)
	child.bindings.append(other)
	child.ensure_ids()
	var seq := _parent(child)
	var p := make_player(seq)
	p.seek(1.0)
	near(b.position.y, 1.0, 1e-5, "first binding on the hero")
	near(a.position.x, 7.0, 1e-5, "the second binding plays on its own node")
	p.stop()
	# An explicit map sends the first binding elsewhere: to "B2".
	var c2 := add_node(Node3D.new(), "C")
	var pb := CineBuilder.new(2.0, 30)
	var hero := pb.possess("hero", {path = "B"})
	pb.possess("side", {path = "C"})
	pb.sub_on(hero, 0.0, 2.0, _template(), {binding_map = {"actor": "side"}})
	b.position = Vector3.ZERO
	var q := make_player(pb.build())
	q.seek(2.0)
	near(c2.position.y, 2.0, 1e-5, "binding_map wins")
	near(b.position.y, 0.0, 1e-5, "the hero stays")
	q.stop()
	ok(prop != null, "")


func test_value_scales() -> void:
	b.position = Vector3.ZERO
	var seq := _parent(_template(), {scale_loc = 0.5, scale_rot = 1.5})
	var p := make_player(seq)
	p.seek(2.0)
	near(b.position.y, 1.0, 1e-5, "location times 0.5")
	near(b.rotation_degrees.y, 135.0, 1e-3, "rotation times 1.5")
	p.stop()
	# Scale around 1, a property path.
	var cb := CineBuilder.new(1.0, 30)
	var actor := cb.possess("actor")
	var tr := CineTransformTrack.new()
	tr.use_origin = false
	var s := CineSection.make(0.0, 1.0)
	s.ensure_channel(&"scale.x", CineChannel.ValueType.FLOAT, 1.0).add_key(0.0, 3.0)
	tr.add_section(s)
	actor.tracks.append(tr)
	cb.property(actor, "position", TYPE_VECTOR3).key(0.0, Vector3(4, 0, 0))
	var child := cb.build()
	var pb := CineBuilder.new(1.0, 30)
	var hero := pb.possess("hero", {path = "B"})
	pb.sub_on(hero, 0.0, 1.0, child, {scale_scale = 0.5, prop_scales = {"position": 0.25}})
	var q := make_player(pb.build())
	q.seek(0.5)
	near(b.scale.x, 2.0, 1e-5, "scale 3 at half: 1 + (3 - 1) * 0.5")
	near(b.position.x, 1.0, 1e-5, "property times 0.25")
	q.stop()


func test_nested_scales_multiply() -> void:
	var mid := CineBuilder.new(2.0, 30)
	var m_actor := mid.possess("actor")
	mid.sub_on(m_actor, 0.0, 2.0, _template(), {scale_loc = 0.5})
	var mseq := mid.build()
	b.position = Vector3.ZERO
	var seq := _parent(mseq, {scale_loc = 3.0})
	var p := make_player(seq)
	p.seek(2.0)
	near(b.position.y, 3.0, 1e-5, "2 m x 0.5 x 3: the middle template's actor is the hero")
	p.stop()


func test_seek_equals_play() -> void:
	var seq := _parent(_template(), {scale_loc = 0.5})
	b.position = Vector3.ZERO
	var p := make_player(seq)
	p.play()
	var frames: Array = []
	while p.is_playing():
		p.advance(DT)
		frames.append([p.time, b.position])
	var q := make_player(seq)
	var worst := 0.0
	for f in frames:
		b.position = Vector3.ZERO
		q.stop()
		q.seek(f[0])
		worst = maxf(worst, b.position.distance_to(f[1]))
	near(worst, 0.0, 1e-6, "seek == play")
	q.stop()


func test_cycle_and_validation() -> void:
	var child := _template()
	var seq := _parent(child)
	child.bindings[0].tracks.append(CineSubTrack.new())
	var loop := CineSection.make(0.0, 1.0)
	loop.params["sequence"] = seq
	child.bindings[0].tracks[1].add_section(loop)
	ok(CineSubTrack.has_cycle(seq), "a cycle through binding tracks")
	ok(CineSubTrack.would_cycle(child, seq), "would_cycle sees it")
	child.bindings[0].tracks.remove_at(1)
	var empty := CineBuilder.new(1.0, 30).build()
	var s2 := _parent(empty)
	var msgs := Validator.check(s2)
	ok(msgs.any(func(m): return "no binding to play on" in str(m.text)), "a child without a binding is reported")
	eq(CineSubTrack.sub_tracks_of(seq).size(), 1, "sub_tracks_of finds the binding's Sub track")


func test_transform_scale_on_turned_node() -> void:
	# Found with the value scales: the basis was rotation scaled along the parent's axes.
	var cb := CineBuilder.new(1.0, 30)
	var box := cb.possess("box", {path = "A"})
	cb.transform(box).rot_key(0.0, Vector3(0, 90, 0)).scale_key(0.0, Vector3(2, 1, 1))
	var p := make_player(cb.build())
	p.seek(0.5)
	near_v3(a.scale, Vector3(2, 1, 1), 1e-5, "the node's own scale")
	near(a.rotation_degrees.y, 90.0, 1e-3, "and rotation")
	p.stop()
