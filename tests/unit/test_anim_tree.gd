extends "res://tests/test_base.gd"
## Animation Tree track (RUNTIME 3.9): a tree run on the sequence's time shows the same pose however a time is
## reached, and leaves the scene's tree as it was.

const DT := 1.0 / 60.0


class Box extends Node3D:
	var hits := 0
	func hit() -> void:
		hits += 1


var rig: Node3D
var box: Box
var tree_node: AnimationTree
var lib: AnimationLibrary


func before_each() -> void:
	rig = add_node(Node3D.new(), "Rig")
	box = Box.new()
	box.name = "Box"
	rig.add_child(box)
	lib = AnimationLibrary.new()
	_add("idle", 0.0, 1.0)
	_add("run", 10.0, 11.0)
	_add("jump", 20.0, 21.0)
	tree_node = AnimationTree.new()
	tree_node.name = "Tree"
	rig.add_child(tree_node)
	tree_node.add_animation_library(&"", lib)
	tree_node.root_node = ^".."
	tree_node.tree_root = _machine()


func _add(anim_name: String, from: float, to: float) -> void:
	var a := Animation.new()
	a.length = 1.0
	a.loop_mode = Animation.LOOP_LINEAR
	var ti := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(ti, ^"Box:position:x")
	a.track_insert_key(ti, 0.0, from)
	a.track_insert_key(ti, 1.0, to)
	lib.add_animation(StringName(anim_name), a)


func _clip(anim_name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = StringName(anim_name)
	return n


func _machine() -> AnimationNodeStateMachine:
	var sm := AnimationNodeStateMachine.new()
	sm.add_node("idle", _clip("idle"))
	sm.add_node("run", _clip("run"))
	var first := AnimationNodeStateMachineTransition.new()
	first.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition("Start", "idle", first)
	for pair in [["idle", "run"], ["run", "idle"]]:
		var x := AnimationNodeStateMachineTransition.new()
		x.xfade_time = 0.4
		sm.add_transition(pair[0], pair[1], x)
	return sm


## idle and run mixed by "mix", a "jump" OneShot over it.
func _blend_tree() -> AnimationNodeBlendTree:
	var t := AnimationNodeBlendTree.new()
	t.add_node("idle", _clip("idle"))
	t.add_node("run", _clip("run"))
	t.add_node("jump", _clip("jump"))
	t.add_node("mix", AnimationNodeBlend2.new())
	t.add_node("shot", AnimationNodeOneShot.new())
	t.connect_node("mix", 0, "idle")
	t.connect_node("mix", 1, "run")
	t.connect_node("shot", 0, "mix")
	t.connect_node("shot", 1, "jump")
	t.connect_node("output", 0, "shot")
	return t


func _builder(opts := {}, length := 4.0) -> CineBuilder:
	var b := CineBuilder.new(length, 30)
	var bind := b.possess("tree", {path = "Rig/Tree"})
	b.anim_tree(bind, 0.0, length, opts)
	return b


func _section(b: CineBuilder) -> CineSection:
	return b.sequence.bindings[0].find_track("Animation Tree").sections[0]


func _travel_seq(opts := {}) -> CineSequence:
	var b := _builder(opts)
	_section(b).add_item({"t": 0.5, "travel": "run"})
	_section(b).add_item({"t": 2.0, "travel": "idle"})
	return b.build()


## The value at each time in `at`, each reached by a session of its own.
func _by_seek(seq: CineSequence, at: Array) -> Array:
	var out: Array = []
	for t in at:
		var p := make_player(seq)
		p.seek(t)
		out.append(box.position.x)
		p.stop()
	return out


func _made(p: CinePlayer) -> Array:
	return p.get_children(true).filter(func(c): return c is AnimationTree and not c.is_queued_for_deletion())


func test_states_on_the_sequence_time() -> void:
	var seq := _travel_seq()
	var v := _by_seek(seq, [0.25, 1.25, 3.25])
	near(v[0], 0.25, 1e-3, "idle at its own time")
	ok(v[1] > 10.0 and v[1] < 11.0, "run after the travel: %s" % v[1])
	ok(v[2] >= 0.0 and v[2] < 1.0, "idle again: %s" % v[2])
	var mid: float = _by_seek(seq, [0.7])[0]
	ok(mid > 1.0 and mid < 10.0, "in the crossfade: %s" % mid)


func test_play_seek_and_reverse_agree() -> void:
	var seq := _travel_seq()
	var p := make_player(seq)
	p.play()
	var times: Array = []
	var played: Array = []
	for i in 180:
		p.advance(DT)
		if i % 17 == 0:
			times.append(p.time)
			played.append(box.position.x)
	var sought := _by_seek(seq, times)
	for i in times.size():
		near(sought[i], played[i], 1e-3, "seek == play at %.3f" % times[i])
	for i in range(times.size() - 1, -1, -1):
		p.seek(times[i])
		near(box.position.x, played[i], 1e-3, "scrubbed back to %.3f" % times[i])
	p.stop()
	p = make_player(seq)
	p.play_reverse()
	var last := p.time
	for i in 60:
		p.advance(DT)
		ok(p.time < last, "backwards")
		last = p.time
	near(box.position.x, _by_seek(seq, [last])[0], 1e-3, "reverse == seek at %.3f" % last)
	p.stop()


func test_uneven_frames_give_the_same() -> void:
	var seq := _travel_seq()
	var got: Array = []
	for steps in [[0.61, 0.13], [0.05, 0.01, 0.3, 0.38], [0.74]]:
		var p := make_player(seq)
		p.play()
		for d in steps:
			p.advance(d)
		near(p.time, 0.74, 1e-6, "same time")
		got.append(box.position.x)
		p.stop()
	near(got[1], got[0], 1e-4, "small frames")
	near(got[2], got[0], 1e-4, "one frame")


func test_going_back_does_not_run_the_tree_again() -> void:
	var p := make_player(_travel_seq())
	p.seek(3.0)
	var made := _made(p)
	eq(made.size(), 1, "one tree of its own")
	p.seek(1.0)
	p.seek(2.5)
	eq(_made(p), made, "the same one: the poses were kept")
	p.stop()
	eq(_made(p).size(), 0, "gone after the session")


func test_keyed_parameters() -> void:
	tree_node.tree_root = _blend_tree()
	var b := _builder()
	b.property(b.sequence.bindings[0], "parameters/mix/blend_amount").key(0.0, 0.0).key(2.0, 1.0)
	var seq := b.build()
	var v := _by_seek(seq, [0.5, 1.5])
	near(v[0], lerpf(0.5, 10.5, 0.25), 2e-2, "the blend of that time")
	near(v[1], lerpf(0.5, 10.5, 0.75), 2e-2, "and later")
	var p := make_player(seq)
	p.seek(3.0)
	near(tree_node.get("parameters/mix/blend_amount"), 1.0, 1e-5, "the scene's tree has the value of now")
	p.seek(0.5)
	near(tree_node.get("parameters/mix/blend_amount"), 0.25, 1e-5, "after the steps ran at other times")
	near(box.position.x, v[0], 1e-3, "back")
	p.stop()


func test_oneshot() -> void:
	tree_node.tree_root = _blend_tree()
	var b := _builder()
	_section(b).add_item({"t": 1.0, "oneshot": "shot", "request": "fire"})
	_section(b).add_item({"t": 1.6, "oneshot": "shot", "request": "abort"})
	var seq := b.build()
	var v := _by_seek(seq, [0.9, 1.4, 1.9])
	near(v[0], 0.9, 1e-2, "before")
	ok(v[1] > 20.0, "fired: %s" % v[1])
	near(v[2], 0.3, 1e-2, "aborted: idle goes on where the shot stopped it (a OneShot without sync)")
	eq(tree_node.get("parameters/shot/request"), 0, "nothing is left on the scene's tree")


func test_path_speed_reaches_the_tree() -> void:
	tree_node.tree_root = _blend_tree()
	var path := Path3D.new()
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(0, 0, -4))
	add_node(path, "Way")
	var b := CineBuilder.new(4.0, 30)
	var way := b.possess("way", {path = "Way"})
	var hero := b.possess("hero", {path = "Rig"})
	b.path_follow(hero, way, 0.0, 4.0, 0.0, 1.0, {speed_property = "Tree:parameters/mix/blend_amount", speed_scale = 0.5})
	b.anim_tree(hero, 0.0, 4.0)
	var p := make_player(b.build())
	p.seek(1.4)
	near(box.position.x, lerpf(0.4, 10.4, 0.5), 5e-2, "1 m/s x 0.5 on every step")
	near(rig.position.z, -1.4, 1e-3, "and the character is where it is now")
	p.stop()


func test_start_state_clip_in_and_split() -> void:
	near(_by_seek(_builder({start_state = "run"}).build(), [0.25])[0], 10.25, 1e-3, "starts in run")
	var whole: float = _by_seek(_travel_seq(), [1.0])[0]
	var b := CineBuilder.new(4.0, 30)
	b.anim_tree(b.possess("tree", {path = "Rig/Tree"}), 0.8, 4.0, {clip_in = 0.8})
	_section(b).add_item({"t": 0.5, "travel": "run"})
	near(_by_seek(b.build(), [1.0])[0], whole, 1e-3, "a trimmed section goes on as if it began earlier")


func test_weight_from_the_pose_before() -> void:
	box.position.x = 100.0
	var p := make_player(_builder({start_state = "run", ease_in = 1.0}).build())
	p.seek(0.5)
	near(box.position.x, (100.0 + 10.5) * 0.5, 1e-2, "half of the pose from before playback")
	p.seek(0.5)
	near(box.position.x, (100.0 + 10.5) * 0.5, 1e-2, "not of the last frame")
	p.stop()


func test_long_section_runs_only_the_last_part() -> void:
	var b := _builder({preroll_max = 2.0}, 30.0)
	_section(b).add_item({"t": 1.0, "travel": "run"})
	var seq := b.build()
	var p := make_player(seq)
	p.seek(25.5)
	ok(box.position.x > 10.0, "in the state it travelled to before the run began")
	var runs: Dictionary = p.context().track_state.values().filter(func(d): return d is Dictionary and d.has(_section(b)))[0]
	ok(runs[_section(b)].frames.size() <= 62, "about two seconds of steps")
	p.play_reverse(25.5)
	for i in 240:
		p.advance(DT)
		ok(box.position.x > 9.9 and box.position.x < 11.1, "run all the way at %.2f" % p.time)
	p.stop()
	p = make_player(seq)
	p.play()
	for i in 60 * 12:
		p.advance(DT)
	runs = p.context().track_state.values().filter(func(d): return d is Dictionary and d.has(_section(b)))[0]
	ok(runs[_section(b)].frames.size() <= 181, "old poses are let go")
	p.stop()


func test_end_of_the_session() -> void:
	tree_node.active = true
	var mode := tree_node.callback_mode_process
	box.position.x = 5.0
	var seq := _travel_seq()
	var p := make_player(seq)
	p.seek(1.0)
	eq(tree_node.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "driven by the sequence")
	p.stop()
	eq(tree_node.callback_mode_process, mode, "its own processing again")
	tree_node.advance(0.0)
	eq(tree_node.get("parameters/playback").get_current_node(), &"run", "KEEP: goes on in the last state shown")
	tree_node.active = false
	box.position.x = 5.0
	seq.bindings[0].find_track("Animation Tree").completion = CineTrack.Completion.RESTORE
	p = make_player(seq)
	p.seek(1.0)
	ok(box.position.x > 9.0, "posed")
	p.stop()
	near(box.position.x, 5.0, 1e-5, "RESTORE: the pose from before")


func test_methods_are_not_called() -> void:
	var a := lib.get_animation(&"idle")
	var ti := a.add_track(Animation.TYPE_METHOD)
	a.track_set_path(ti, ^"Box")
	a.track_insert_key(ti, 0.3, {"method": &"hit", "args": []})
	var p := make_player(_builder().build())
	p.seek(3.0)
	await tree.process_frame
	eq(box.hits, 0, "running ahead calls nothing")
	p.stop()


func test_edit_in_the_preview() -> void:
	tree_node.tree_root = _blend_tree()
	var b := _builder()
	b.property(b.sequence.bindings[0], "parameters/mix/blend_amount").key(0.0, 0.0).key(2.0, 0.0)
	var seq := b.build()
	var p := make_player(seq)
	p.in_editor = true
	p.seek(1.5)
	near(box.position.x, 0.5, 1e-2, "idle")
	var made := _made(p)
	p.seek(1.0)
	p.seek(1.5)
	eq(_made(p), made, "a scrub makes nothing new")
	var c: CineChannel = seq.bindings[0].tracks.filter(func(t): return t is CinePropertyTrack)[0].sections[0].channels[&"value"]
	c.values[0] = 1.0
	c.values[1] = 1.0
	p.seek(1.5)
	near(box.position.x, 10.5, 1e-2, "an edited key shows at once")
	p.stop()


func test_in_a_subsequence() -> void:
	var child := _travel_seq()
	var b := CineBuilder.new(6.0, 30)
	b.sub(1.0, 5.0, child)
	var p := make_player(b.build())
	p.seek(2.25)
	near(box.position.x, _by_seek(_travel_seq(), [1.25])[0], 1e-3, "in the child's time")
	p.stop()


func test_checks() -> void:
	var tr := CineAnimTreeTrack.new()
	var ctx := CineContext.new()
	ctx.targets[&"tree"] = tree_node
	ctx.current_binding = &"tree"
	var s := CineSection.make(0, 4)
	eq(tr.validate(s, ctx).size(), 0, "nothing to say")
	s.params["start_state"] = "fly"
	s.items = [{"t": 0.0, "travel": "swim"}, {"t": 1.0, "oneshot": "shot"}, {"t": 1.0, "travel": "run"}]
	eq(tr.validate(s, ctx).size(), 3, "two states and a OneShot the tree does not have")
	s.end = 30.0
	eq(tr.validate(s, null).map(func(m): return m.level), ["info"], "longer than preroll_max")
	ctx.targets[&"tree"] = box
	ok(tr.validate(s, ctx).any(func(m): return m.level == "warning"), "no tree")
	eq(Array(CineAnimTreeTrack.states_of(tree_node.tree_root)), ["idle", "run"], "the states, without Start and End")
	var outer := AnimationNodeBlendTree.new()
	outer.add_node("Move", _machine())
	eq(CineAnimTreeTrack.states_of(CineAnimTreeTrack.node_at(outer, "Move")).size(), 2, "a nested machine")
	eq(CineAnimTreeTrack.node_at(outer, "Move/none"), null, "no such node")


func test_nested_machine() -> void:
	var outer := AnimationNodeBlendTree.new()
	outer.add_node("Move", _machine())
	outer.connect_node("output", 0, "Move")
	tree_node.tree_root = outer
	var b := _builder()
	_section(b).add_item({"t": 0.5, "travel": "run", "machine": "Move"})
	ok(_by_seek(b.build(), [1.5])[0] > 10.0, "travels in it")
