extends "res://tests/test_base.gd"
## Components (DESIGN_RUNTIME 6.5): bound nodes with _cine_update are updated in their place of the evaluation.

const DT := 1.0 / 30.0
const Fake := preload("res://tests/support/fake_component.gd")
const Plain := preload("res://tests/support/fake_component_plain.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")

var comp: Fake


func before_each() -> void:
	comp = add_node(Fake.new(), "Comp")


## value goes from 0 to `length` in `length` seconds.
func _builder(length := 2.0) -> CineBuilder:
	var b := CineBuilder.new(length, 30)
	b.property(b.possess("comp", {path = "Comp"}), "value").key(0.0, 0.0).key(length, length)
	return b


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.set_process(false)
	return p


func _run(p: CinePlayer, seconds: float) -> void:
	for i in roundi(seconds / DT):
		p.advance(DT)


func _last() -> Array:
	return comp.updates().back()


func test_seek_play_and_twice_agree() -> void:
	var p := _player(_builder().build())
	p.play()
	_run(p, 1.0)
	near(comp.position.x, 2.0, 1e-5, "played: from the value of this frame")
	ok(comp.position.y < 0.99, "with its lag")
	eq(comp.updates().size(), 31, "once an evaluation")
	p.seek(1.0)
	near_v3(comp.position, Vector3(2, 1, 0), 1e-5, "a seek converges at once")
	p.seek(1.0)
	near_v3(comp.position, Vector3(2, 1, 0), 1e-5, "and again the same")
	p.seek(0.5)
	near_v3(comp.position, Vector3(1, 0.5, 0), 1e-5, "back")
	p.stop()


func test_snap_and_delta() -> void:
	var b := _builder(4.0)
	b.sequence.end_mode = CineSequence.EndMode.LOOP
	b.marker(&"g", 1.0, CineMarker.Kind.GATE)
	b.track(null, "Time").section(2.0, 3.0).channel_key(&"scale", 2.0, 0.5, "constant")
	var p := _player(b.build())
	p.play()
	eq(_last(), ["update", 0.0, 0.0, true], "the first update snaps")
	p.advance(DT)
	eq(_last(), ["update", p.time, DT, false], "then it runs")
	_run(p, 1.2)
	near(p.time, 1.0, 1e-9, "at the gate")
	eq(_last(), ["update", 1.0, DT, false], "time stands, delta goes on")
	p.open_gate(&"g")
	p.seek(2.5)
	eq(_last(), ["update", 2.5, 0.0, true], "a seek snaps")
	p.play(2.5)
	p.advance(DT)
	near(_last()[2], DT * 0.5, 1e-9, "delta follows slow motion")
	p.reverse()
	p.advance(DT)
	eq([_last()[2] > 0.0, _last()[3]], [true, false], "and is positive in reverse")
	p.reverse()
	comp.calls.clear()
	while p.time > 2.0:
		p.advance(DT)
	eq(comp.updates().filter(func(c): return c[3]).size(), 1, "one snap where it loops")
	p.skip()
	eq(comp.updates().back()[3], true, "skip")
	p = _player(_builder().build())
	p.in_editor = true
	p.play()
	p.advance(DT)
	eq(_last()[3], true, "the editor without Simulate always snaps")
	p.simulate_damping = true
	p.advance(DT)
	eq(_last()[3], false, "with it, it runs")
	p.stop()


func test_order() -> void:
	var log_: Array = []
	var prop: Node3D = add_node(Node3D.new(), "Prop")
	var after: Fake = add_node(Fake.new(), "After")
	var child := Fake.new()
	child.name = "Child"
	comp.add_child(child)
	after.order = 220
	comp.on_update = func(): log_.append("comp")
	child.on_update = func(): log_.append("child")
	var seen := [Vector3.ZERO]
	after.on_update = func():
		log_.append("after")
		seen[0] = prop.position
	var b := CineBuilder.new(2.0, 30)
	b.possess("after", {path = "After"})
	b.track(b.possess("prop", {path = "Prop"}), "Attach").section(0.0, 2.0, {parent = &"comp"})
	var cb := b.possess("comp", {path = "Comp"})
	b.property(cb, "value").key(0.0, 0.0).key(2.0, 2.0)
	b.possess("child", {path = "Child", parent = cb})
	var p := _player(b.build())
	p.seek(1.0)
	eq(log_, ["comp", "child", "after"], "by order, a parent before its children")
	near_v3(prop.position, Vector3(2, 1, 0), 1e-5, "Attach reads the output of this frame")
	near_v3(seen[0], Vector3(2, 1, 0), 1e-5, "one after Attach reads its result")
	log_.clear()
	p.sequence.bindings.reverse()
	p.reorder()
	p.seek(0.5)
	eq(log_, ["comp", "child", "after"], "kept by a new order of the rows")
	eq(comp.names().count("begin"), 1, "in the same session")
	p.stop()


func test_session() -> void:
	comp.position = Vector3(7, 7, 7)
	comp.value = 3.0
	var b := _builder()
	b.sequence.bindings[0].tracks[0].completion = CineTrack.Completion.RESTORE
	var p := _player(b.build())
	p.play()
	eq(comp.names(), ["capture", "begin", "update"], "start")
	ok(not comp.is_processing(), "its own update is off")
	_run(p, 0.5)
	comp.calls.clear()
	p.stop()
	eq(comp.names(), ["restore", "update", "end"], "end")
	eq(comp.calls[0][1], Vector3(7, 7, 7), "what was captured")
	near_v3(comp.position, Vector3(6, 3, 7), 1e-5, "the output of the restored value")
	ok(comp.is_processing(), "its own update is back")
	b.sequence.bindings[0].tracks[0].completion = CineTrack.Completion.KEEP
	p.play()
	_run(p, 0.5)
	p.stop()
	near(comp.position.x, 1.0, 1e-5, "KEEP: the output of the kept value")
	comp.set_process(false)
	comp.position = Vector3(7, 7, 7)
	p.play()
	_run(p, 0.5)
	comp.calls.clear()
	p.abort()
	eq(comp.names(), ["restore", "end"], "abort leaves the last update out")
	near_v3(comp.position, Vector3(7, 7, 7), 1e-6, "put back")
	ok(not comp.is_processing(), "off as it was")


func test_preview_restore_leaves_nothing() -> void:
	comp.position = Vector3(7, 7, 7)
	var p := _player(_builder().build())
	p.in_editor = true
	p.seek(1.0)
	comp.calls.clear()
	p.restore_all_captured()
	eq([comp.names(), comp.position, comp.value], [["restore"], Vector3(7, 7, 7), 0.0], "as before the preview")
	p.seek(1.0)
	near(comp.position.x, 2.0, 1e-5, "and shown again")
	p.restore_all_captured()
	p.abort()
	eq(comp.position, Vector3(7, 7, 7), "closed")


func test_spawned_component() -> void:
	var src := Fake.new()
	var scene := PackedScene.new()
	scene.pack(src)
	src.free()
	var b := CineBuilder.new(2.0, 30)
	var sb := b.spawn("made", scene)
	b.property(sb, "value").key(0.0, 0.0).key(2.0, 2.0)
	b.track(sb, "Spawn").section(0.5, 1.5).channel_key(&"spawned", 0.5, true, "constant")
	var p := _player(b.build())
	p.play()
	var made: Fake = p.context().spawned[&"made"]
	eq(made.updates().size(), 0, "out of the tree: not updated")
	_run(p, 1.0)
	near(made.position.x, 2.0, 1e-5, "updated while it is there")
	eq([made.updates()[0][3], made.updates()[1][3]], [true, false], "from a new start")
	ok(not made.is_processing(), "processing off")
	p.stop()


func test_off_and_subsequence() -> void:
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(1.0, 2.0, _builder().build(), {rate = 2.0})
	pb.sub(3.0, 4.0, _builder().build())
	var seq := pb.build()
	var p := _player(seq)
	p.play()
	_run(p, 0.9)
	eq([comp.updates().size(), comp.is_processing()], [0, true], "not before its section")
	_run(p, 0.6)
	near(_last()[1], (p.time - 1.0) * 2.0, 1e-5, "the child's time")
	near(_last()[2], DT * 2.0, 1e-9, "and its speed")
	eq(comp.updates()[0][3], true, "snaps where it comes in")
	_run(p, 1.0)
	var n := comp.updates().size()
	_run(p, 0.3)
	eq(comp.updates().size(), n, "not after it")
	p.stop()
	var b := _builder()
	b.sequence.bindings[0].enabled = false
	p = _player(b.build())
	comp.calls.clear()
	p.seek(1.0)
	eq(comp.updates().size(), 0, "a disabled binding is left alone")
	b.sequence.bindings[0].enabled = true
	p.seek(1.0)
	eq(comp.updates().size(), 1, "until it is on")
	p.stop()


func test_one_update_for_a_node_bound_twice() -> void:
	var b := _builder()
	b.possess("again", {path = "Comp"})
	b.sub_on(b.sequence.bindings[0], 0.0, 1.0, _builder().build())
	var p := _player(b.build())
	comp.calls.clear()
	p.seek(1.5)
	eq(comp.updates(), [["update", 1.5, 0.0, true]], "once, in the root's time")
	p.stop()


func test_only_bound_nodes() -> void:
	var under := Fake.new()
	comp.add_child(under)
	var p := _player(_builder().build())
	p.play()
	_run(p, 0.2)
	eq([under.calls, under.is_processing()], [[], true], "a node under a binding is not touched")
	p.stop()


func test_two_players() -> void:
	var p := _player(_builder().build())
	var q := _player(_builder().build())
	p.seek(1.0)
	comp.calls.clear()
	q.seek(0.5)
	eq(comp.calls, [], "the first one keeps it")
	q.stop()
	ok(not comp.is_processing(), "the other one ends without it")
	p.stop()
	q.seek(0.5)
	eq(comp.updates().size(), 2, "free again (the last update of p, one of q)")
	q.stop()


func test_stop_from_an_update() -> void:
	var p := _player(_builder().build())
	var other: Fake = add_node(Fake.new(), "Other")
	p.sequence.bindings.append(CineBinding.make("other", CineBinding.Kind.POSSESS))
	p.sequence.bindings[1].lookup = {path = "Other"}
	p.play()
	_run(p, 0.2)
	comp.on_update = func(): if p.is_active(): p.stop()
	var n := other.updates().size()
	p.advance(DT)
	eq([p.is_active(), other.updates().size() - n], [false, 1], "only the last update of the session")
	eq(other.names().back(), "end", "nothing after the end")


func test_not_tool_and_check() -> void:
	var plain: Plain = add_node(Plain.new(), "Plain")
	var b := _builder()
	b.possess("plain", {path = "Plain"})
	var under := Fake.new()
	under.name = "Under"
	comp.add_child(under)
	var seq := b.build()
	var p := _player(seq)
	p.in_editor = true
	p.seek(1.0)
	eq(plain.count, 0, "not @tool: left out of the preview")
	p.stop()
	p.in_editor = false
	p.seek(1.0)
	eq(plain.count, 1, "but not of the game")
	p.stop()
	var nodes := Validator.scene_nodes(seq, tree.root)
	var texts := func(msgs: Array) -> Array: return msgs.map(func(m): return m.level + ": " + m.text)
	var got: Array = texts.call(Validator.check(seq, Callable(), nodes))
	eq(got.size(), 3, "three messages %s" % [got])
	ok(got.any(func(t): return t.begins_with("warning") and "'plain' is not @tool" in t), "not @tool")
	ok(got.any(func(t): return t.begins_with("warning") and "'plain' has no _cine_capture" in t), "no capture")
	ok(got.any(func(t): return t.begins_with("info") and "'Under' under 'comp'" in t), "not bound")
	eq(Validator.check(seq, Callable(), nodes, [under]).size(), 2, "bound by a subsequence")
