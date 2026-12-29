extends "res://tests/test_base.gd"
## Animation Player track with `blend` (RUNTIME 3.10): overlapping sections mix by position, whatever was
## evaluated before.

const DT := 1.0 / 30.0


class Box extends Node3D:
	var hits := 0
	func hit() -> void:
		hits += 1


var rig: Node3D
var box: Box
var skel: Skeleton3D
var ap: AnimationPlayer
var lib: AnimationLibrary


func before_each() -> void:
	rig = add_node(Node3D.new(), "Rig")
	box = Box.new()
	box.name = "Box"
	rig.add_child(box)
	skel = Skeleton3D.new()
	skel.name = "Skel"
	skel.add_bone("hand")
	rig.add_child(skel)
	ap = AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	rig.add_child(ap)
	lib = AnimationLibrary.new()
	ap.add_animation_library(&"", lib)
	_add("a", {^"Box:position:x": [0.0, 1.0]})
	_add("b", {^"Box:position:x": [10.0, 11.0]})
	_add("c", {^"Box:position:x": [20.0, 20.0]})


## tracks: {path: [value at 0, value at the end]}.
func _add(anim_name: String, tracks: Dictionary, length := 1.0) -> Animation:
	var a := Animation.new()
	a.length = length
	for path in tracks:
		var ti := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(ti, path)
		a.track_insert_key(ti, 0.0, tracks[path][0])
		a.track_insert_key(ti, length, tracks[path][1])
	lib.add_animation(StringName(anim_name), a)
	return a


## clips: [[start, end, animation, opts], ...]
func _seq(clips: Array, on := true) -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var bind := b.possess("ap", {path = "Rig/AnimationPlayer"})
	for c in clips:
		b.anim_player(bind, c[0], c[1], StringName(c[2]), c[3] if c.size() > 3 else {})
	bind.find_track("Animation Player").blend = on
	return b.build()


func _made(p: CinePlayer) -> Array:
	return p.get_children(true).filter(func(c): return c is AnimationTree and not c.is_queued_for_deletion())


func test_crossfade() -> void:
	var p := make_player(_seq([[0.0, 1.0, "a"], [0.5, 1.5, "b", {ease_in = 0.5}]]))
	p.seek(0.25)
	near(box.position.x, 0.25, 1e-4, "before the overlap")
	p.seek(0.75)
	near(box.position.x, (0.75 + 10.25) * 0.5, 1e-4, "half way: both at their own position")
	p.seek(0.5)
	near(box.position.x, 0.5, 1e-4, "the start of the overlap")
	p.seek(1.25)
	near(box.position.x, 10.75, 1e-4, "after it")
	p.seek(0.75)
	near(box.position.x, 5.5, 1e-4, "back")
	p.seek(0.75)
	near(box.position.x, 5.5, 1e-4, "again: nothing adds up")
	eq(_made(p).size(), 1, "one tree")
	p.stop()
	eq(_made(p).size(), 0, "gone after the session")


func test_seek_equals_play() -> void:
	var clips := [[0.0, 1.0, "a"], [0.5, 1.5, "b", {ease_in = 0.5}]]
	var p := make_player(_seq(clips))
	p.play()
	for i in 24:
		p.advance(DT)
		var played := box.position.x
		var q_t := p.time
		if i % 6 == 0:
			var w := clampf((q_t - 0.5) / 0.5, 0.0, 1.0)
			near(played, lerpf(q_t, 10.0 + q_t - 0.5, w), 1e-3, "at %.3f" % q_t)
	p.stop()


func test_older_files_keep_one_animation() -> void:
	var seq := _seq([[0.0, 1.0, "a"], [0.5, 1.5, "b", {ease_in = 0.5}]], false)
	ok(not CineAnimPlayerTrack.new().blend, "off by default: a file without it")
	var p := make_player(seq)
	p.seek(0.9)
	near(box.position.x, 0.9, 1e-4, "the larger weight alone")
	eq(_made(p).size(), 0, "no tree")
	p.stop()


func test_no_overlap_uses_the_player() -> void:
	var p := make_player(_seq([[0.0, 1.0, "a"], [1.0, 2.0, "b"]]))
	p.seek(1.5)
	near(box.position.x, 10.5, 1e-4, "the clip")
	eq(_made(p).size(), 0, "no tree")
	p.stop()


func test_lowest_shows_in_full_and_the_top_sub_track_wins() -> void:
	var p := make_player(_seq([[0.0, 1.0, "a", {row = 1, ease_in = 1.0}], [0.0, 1.0, "b", {row = 0, ease_out = 0.5}]]))
	p.seek(0.25)
	near(box.position.x, 10.25, 1e-4, "the top one covers")
	p.seek(0.75)
	near(box.position.x, (0.75 + 10.75) * 0.5, 1e-4, "it fades out over the lower one, whose own ease does not count")
	p.stop()


func test_three_overlap() -> void:
	var p := make_player(_seq([[0.0, 1.0, "a"], [0.0, 1.0, "b", {row = 0, ease_in = 1.0}],
			[0.0, 1.0, "c", {row = 0, ease_in = 2.0}]]))
	var seq := p.sequence
	var secs := seq.bindings[0].tracks[0].sections
	secs[0].row = 2
	secs[1].row = 1
	p.seek(0.5)
	near(box.position.x, lerpf(lerpf(0.5, 10.5, 0.5), 20.0, 0.25), 1e-4, "each over what is under it")
	p.stop()


func test_loop_and_rate() -> void:
	lib.get_animation(&"b").loop_mode = Animation.LOOP_LINEAR
	var p := make_player(_seq([[0.0, 3.0, "a"], [0.0, 3.0, "b", {row = 0, ease_in = 2.0, rate = 2.0}]]))
	p.sequence.bindings[0].tracks[0].sections[0].row = 1
	p.seek(1.25)   # a holds 1.0, b at 2.5 -> 0.5
	near(box.position.x, lerpf(1.0, 10.5, 0.625), 1e-4, "a held clip and a looping one")
	p.stop()


func test_what_one_animation_leaves_out() -> void:
	_add("up", {^"Box:position:y": [4.0, 4.0]})
	box.position.y = 2.0
	var p := make_player(_seq([[0.0, 1.0, "a"], [0.0, 1.0, "up", {ease_in = 1.0}]]))
	p.seek(0.5)
	near(box.position.y, 3.0, 1e-4, "half from the value before playback (no RESET), not from zero")
	p.stop()
	box.position.y = 2.0
	_add("RESET", {^"Box:position:y": [1.0, 1.0], ^"Box:rotation:x": [1.0, 1.0]}, 0.001)
	p = make_player(_seq([[0.0, 1.0, "a"], [0.0, 1.0, "up", {ease_in = 1.0}]]))
	p.seek(0.5)
	near(box.position.y, 2.5, 1e-4, "half from RESET")
	near(box.rotation.x, 0.0, 1e-4, "RESET tracks no clip has are left alone")
	p.stop()


func test_bones_and_discrete_values() -> void:
	for n in [["low", 0.0, false], ["high", 2.0, true]]:
		var a := _add(n[0], {})
		var ti := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(ti, ^"Skel:hand")
		a.position_track_insert_key(ti, 0.0, Vector3(n[1], 0, 0))
		var v := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(v, ^"Box:visible")
		a.value_track_set_update_mode(v, Animation.UPDATE_DISCRETE)
		a.track_insert_key(v, 0.0, n[2])
	var p := make_player(_seq([[0.0, 1.0, "low"], [0.0, 1.0, "high", {ease_in = 1.0}]]))
	p.seek(0.25)
	near(skel.get_bone_pose_position(0).x, 0.5, 1e-4, "the bone mixes")
	p.seek(1.0)
	near(skel.get_bone_pose_position(0).x, 2.0, 1e-4, "the upper one")
	eq(box.visible, true, "its discrete value")
	p.stop()


func test_methods_are_not_called() -> void:
	var a := lib.get_animation(&"a")
	var ti := a.add_track(Animation.TYPE_METHOD)
	a.track_set_path(ti, ^"Box")
	a.track_insert_key(ti, 0.3, {"method": &"hit", "args": []})
	var p := make_player(_seq([[0.0, 1.0, "a"], [0.5, 1.5, "b", {ease_in = 0.5}]]))
	p.play()
	for i in 20:
		p.advance(DT)
	p.seek(0.3)
	await tree.process_frame
	eq(box.hits, 0, "a method track is the game's, not the sequence's")
	ok(a.track_is_enabled(ti), "the animation itself is not changed")
	p.stop()


func test_restore_puts_the_pose_back() -> void:
	box.position = Vector3(7, 0, 0)
	for clips in [[[0.0, 1.0, "b"]], [[0.0, 1.0, "a"], [0.5, 1.5, "b", {ease_in = 0.5}]]]:
		var seq := _seq(clips)
		seq.bindings[0].tracks[0].completion = CineTrack.Completion.RESTORE
		var mode := ap.callback_mode_process
		var p := make_player(seq)
		p.seek(0.75)
		ok(absf(box.position.x - 7.0) > 0.1, "moved")
		p.stop()
		near(box.position.x, 7.0, 1e-4, "the pose from before")
		eq(ap.callback_mode_process, mode, "the processing mode")


func test_checks() -> void:
	var ctx := CineContext.new()
	ctx.targets[&"ap"] = ap
	ctx.current_binding = &"ap"
	var s := CineSection.make(0, 1)
	s.params["animation"] = &"nope"
	eq(CineAnimPlayerTrack.new().validate(s, ctx).size(), 1, "an animation the player does not have")
	s.params["animation"] = &"a"
	eq(CineAnimPlayerTrack.new().validate(s, ctx).size(), 0, "one it has")
