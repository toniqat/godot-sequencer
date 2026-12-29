extends "res://tests/test_base.gd"
## End modes, reverse playback and gates in both directions (DESIGN_RUNTIME 7.3).

const DT := 1.0 / 30.0
const EndMode := CineSequence.EndMode
const FakeHost := preload("res://tests/support/fake_host.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")

var box: Node3D
var log_: Array = []       # event and gate names in the order they came
var finished := [0]
var looped := [0]


func before_each() -> void:
	box = add_node(Node3D.new(), "Box")


## Box moves from x = 0 to x = length in `length` seconds.
func _builder(length := 1.0, mode := EndMode.FINISH) -> CineBuilder:
	var b := CineBuilder.new(length, 30)
	b.transform(b.possess("box", {path = "Box"})).pos_key(0.0, Vector3.ZERO).pos_key(length, Vector3(length, 0, 0))
	b.sequence.end_mode = mode
	return b


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.set_process(false)
	log_ = []
	finished = [0]
	looped = [0]
	var l := log_
	var f := finished
	var o := looped
	p.event.connect(func(n, _a): l.append(n))
	p.gate_reached.connect(func(n): l.append(n))
	p.finished.connect(func(): f[0] += 1)
	p.looped.connect(func(): o[0] += 1)
	return p


func _run(p: CinePlayer, seconds: float, dt := DT) -> void:
	for i in roundi(seconds / dt):
		p.advance(dt)


# --- end modes --------------------------------------------------------------------------------------

func test_finish_both_ways() -> void:
	var p := _player(_builder().build())
	p.play()
	_run(p, 1.2)
	eq([finished[0], p.is_active(), p.is_holding_end()], [1, false, false], "forward")
	p.play_reverse()
	near(p.time, 1.0, 1e-9, "without a session: from the end")
	ok(p.is_reversed(), "reversed")
	_run(p, 0.5)
	near(p.time, 0.5, 1e-6, "half way back")
	near(box.position.x, 0.5, 1e-5, "evaluated there")
	_run(p, 0.7)
	eq([finished[0], p.is_active()], [2, false], "finished at the start")
	near(box.position.x, 0.0, 1e-6, "at the start")


func test_hold_keeps_the_session() -> void:
	var b := _builder(1.0, EndMode.HOLD)
	b.spawn_camera(&"cam", {})
	var p := _player(b.build())
	box.position = Vector3(7, 0, 0)
	p.play()
	_run(p, 1.2)
	eq([finished[0], p.is_active(), p.is_playing(), p.is_holding_end()], [1, true, false, true], "held")
	near(box.position.x, 1.0, 1e-6, "at the end state")
	var cam: Node = p.context().spawned.values()[0]
	var pre: Dictionary = p.context().pre
	box.position.x = 3.0
	_run(p, 0.2)
	near(box.position.x, 3.0, 1e-9, "not evaluated while held")
	p.play_reverse()
	_run(p, 0.5)
	near(box.position.x, 0.5, 1e-5, "goes back")
	ok(is_same(p.context().pre, pre) and p.context().spawned.values()[0] == cam, "same session")
	_run(p, 0.7)
	eq([finished[0], p.is_holding_end()], [2, true], "held at the start")
	p.play()
	_run(p, 1.2)
	eq([finished[0], p.context().spawned.values()[0] == cam], [3, true], "and again, same session")
	p.stop()
	eq([finished[0], p.is_active()], [3, false], "stop after the hold does not finish twice")
	p.play()
	_run(p, 1.2)
	p.abort()
	eq([finished[0], p.was_aborted], [4, true], "nor does abort")


func test_hold_turned_midway_and_reload() -> void:
	var seq := _builder(1.0, EndMode.HOLD).build()
	var p := _player(seq)
	p.play()
	_run(p, 0.5)
	p.play_reverse()
	_run(p, 0.2)
	near(p.time, 0.3, 1e-6, "back from where it was")
	p.reverse()
	_run(p, 0.2)
	near(p.time, 0.5, 1e-6, "and forward again")
	eq(finished[0], 0, "still one playback")
	p.reverse()
	p.reload(_builder(2.0, EndMode.HOLD).build())
	ok(p.is_reversed(), "reload keeps the direction")
	p.reverse()
	_run(p, 2.0)
	p.reload(_builder(3.0, EndMode.HOLD).build())
	ok(p.is_holding_end(), "reload keeps the hold")
	near(box.position.x, 3.0, 1e-5, "at the edited end")
	p.reverse()
	ok(p.is_playing() and p.is_reversed(), "reverse() leaves a hold")
	p.stop()
	eq(finished[0], 2, "the hold and the stop")


func test_seek_pause_and_skip_with_hold() -> void:
	var b := _builder(1.0, EndMode.HOLD)
	b.event(0.5, &"mid", {on_skip = true})
	b.event(0.6, &"back", {on_skip = true, reverse = true})
	b.event(0.2, &"early", {on_skip = true, reverse = true})
	var p := _player(b.build())
	p.play()
	p.skip()
	eq([log_, p.is_holding_end(), finished[0]], [[&"early", &"mid", &"back"], true, 1], "skip holds")
	p.skip()
	p.pause()
	p.resume()
	eq([p.is_holding_end(), p.is_paused(), finished[0]], [true, false, 1], "nothing more to skip or pause")
	log_.clear()
	p.play_reverse()
	p.skip()
	eq(log_, [&"back", &"early"], "in reverse: the reverse keys, latest first")
	near(box.position.x, 0.0, 1e-6, "at the start")
	p.seek(0.4)
	ok(not p.is_holding_end() and p.is_active(), "a seek leaves the hold")
	p.play_reverse()
	_run(p, 0.1)
	near(p.time, 0.3, 1e-6, "goes on from the seek")
	p.stop()


func test_await_at_the_goal() -> void:
	var p := _player(_builder(1.0, EndMode.HOLD).build())
	p.play()
	_run(p, 1.2)
	p.play_reverse()
	_run(p, 1.2)
	eq(finished[0], 2, "closed")
	await p.play_reverse()
	eq(finished[0], 3, "closing a closed door still resumes the caller")
	p.stop()


func test_loop() -> void:
	var b := _builder(1.0, EndMode.LOOP)
	b.event(0.0, &"start")
	b.event(1.0, &"end")
	var p := _player(b.build())
	p.play()
	_run(p, 2.5)
	near(p.time, 0.5, 1e-5, "time left over goes to the next pass")
	eq([looped[0], finished[0]], [2, 0], "two wraps")
	eq(log_, [&"start", &"end", &"start", &"end", &"start"], "each key once a pass")
	p.skip()
	eq([finished[0], p.is_active()], [1, false], "skip ends the loop")
	p.play_reverse()
	_run(p, 1.25, 0.05)
	near(p.time, 0.75, 1e-5, "loops backwards")
	p.stop()
	eq([looped[0], finished[0]], [3, 2], "counts")


func test_pingpong() -> void:
	var b := _builder(1.0, EndMode.PINGPONG)
	b.event(0.5, &"a", {reverse = true})
	b.event(0.4, &"fwd")
	var p := _player(b.build())
	p.play()
	_run(p, 1.25, 0.05)
	near(p.time, 0.75, 1e-5, "turned at the end")
	eq([looped[0], p.is_reversed()], [0, true], "half a pass")
	_run(p, 1.0, 0.05)
	near(p.time, 0.25, 1e-5, "turned at the start")
	eq([looped[0], p.is_reversed(), finished[0]], [1, false, 0], "one pass")
	eq(log_, [&"fwd", &"a", &"a"], "only the reverse key on the way back")
	p.abort()
	eq(finished[0], 1, "abort finishes")


func test_long_steps_and_no_length() -> void:
	var p := _player(_builder(1.0, EndMode.LOOP).build())
	p.play()
	p.advance(3.25)
	near(p.time, 0.25, 1e-5, "three wraps in one step")
	eq(looped[0], 3, "each one told")
	p.advance(1000.0)
	ok(looped[0] < 50, "a huge step is cut")
	p.stop()
	p = _player(_builder(1.0, EndMode.PINGPONG).build())
	p.play()
	p.advance(2.25)
	near(p.time, 0.25, 1e-5, "there and back in one step")
	p.stop()
	for mode in [EndMode.FINISH, EndMode.HOLD]:
		p = _player(_builder(1.0, mode).build())
		p.play()
		p.advance(50.0)
		eq(finished[0], 1, "long step, mode %d" % mode)
		near(box.position.x, 1.0, 1e-6, "at the end, mode %d" % mode)
		p.stop()
	for mode in EndMode.values():
		for back in [false, true]:
			var seq := CineBuilder.new(0.0, 30).build()
			seq.end_mode = mode
			p = _player(seq)
			if back:
				p.play_reverse()
			else:
				p.play()
			await tree.process_frame
			p.advance(DT)
			eq([finished[0], looped[0]], [1, 0], "length 0, mode %d, back %s" % [mode, back])
			p.stop()


func test_looped_handler_can_stop() -> void:
	var p := _player(_builder(1.0, EndMode.LOOP).build())
	p.looped.connect(func(): p.stop() if looped[0] == 2 else null)
	p.play()
	_run(p, 5.0)
	eq([looped[0], finished[0], p.is_active()], [2, 1, false], "stopped after two passes")
	near(box.position.x, 1.0, 1e-6, "at the end of the pass")


func test_player_overrides_and_editor_finishes() -> void:
	var p := _player(_builder(1.0, EndMode.LOOP).build())
	p.end_mode = EndMode.HOLD
	p.play()
	_run(p, 1.2)
	ok(p.is_holding_end(), "the player's own mode")
	p.stop()
	p.in_editor = true
	p.play()
	_run(p, 1.2)
	eq([p.is_active(), looped[0]], [false, 0], "the editor preview finishes")


func test_play_range() -> void:
	var b := _builder(3.0, EndMode.HOLD)
	b.marker(&"a", 1.0)
	b.marker(&"b", 2.0)
	var p := _player(b.build())
	p.play_range(&"a", &"b")
	_run(p, 1.2)
	near(p.time, 2.0, 1e-9, "held at the range's end")
	p.play_reverse()
	_run(p, 1.2)
	near(p.time, 1.0, 1e-9, "and at its start")
	p.end_mode = EndMode.LOOP
	p.play_range(&"a", &"b")
	_run(p, 1.5)
	near(p.time, 1.5, 1e-5, "loops over the range")
	p.stop()
	p.end_mode = EndMode.FINISH
	p.play_reverse()
	near(p.time, 3.0, 1e-9, "a new session forgets the range")
	p.stop()


func test_recorder_finishes() -> void:
	var rec: Node = load("res://addons/cine_tools/recorder/recorder.gd").new()
	rec.manual = true
	rec.write_json = false
	rec.write_ref = false
	rec.enabled = true
	add_node(rec, "Rec")
	var p := _player(_builder(1.0, EndMode.LOOP).build())
	ok(rec.record_player(p, "x", [{name = "box", target = box, sampler = "transform"}]), "records")
	p.play()
	_run(p, 1.5)
	eq([p.is_active(), rec.is_recording(), p.end_mode], [false, false, CinePlayer.USE_SEQUENCE], "ended, mode put back")


# --- direction --------------------------------------------------------------------------------------

func test_seek_forward_and_reverse_agree() -> void:
	const Fx := preload("res://tests/fixtures.gd")
	var nodes: Dictionary = Fx.make_nodes(tree.root)
	var cam: Camera3D = add_node(Camera3D.new(), "OutCam")
	var shot := func() -> Array: return [nodes.box1.global_transform, nodes.box2.global_transform,
			cam.global_transform, nodes.light.light_energy, cam.fov]
	var p := _player(Fx.build_sequence())
	p.output_camera = cam
	p.gate_reached.connect(func(g): p.open_gate(g))
	p.play_reverse()
	var frames: Array = []
	for i in 2000:
		p.advance(DT)
		if not p.is_playing():
			break
		frames.append([p.time, shot.call()])
	ok(frames.size() > 100, "played back (%d frames)" % frames.size())
	eq(finished[0], 1, "to the start")
	p.seek(0.0)
	for f in frames:
		p.seek(f[0])
		var s: Array = shot.call()
		for i in 3:
			near_xf(s[i], f[1][i], 1e-4, "transform %d @%.4f" % [i, f[0]])
		near(s[3], f[1][3], 1e-5, "energy @%.4f" % f[0])
		near(s[4], f[1][4], 1e-4, "fov @%.4f" % f[0])
		if failures.size() > 3:
			break
	p.stop()


func test_reverse_events() -> void:
	var b := _builder()
	for t in [0.0, 0.5, 0.51, 1.0]:
		b.event(t, StringName("r%d" % roundi(t * 100)), {reverse = true})
	b.event(0.7, &"plain")
	var p := _player(b.build())
	p.play_reverse()
	_run(p, 1.2, 0.1)
	eq(log_, [&"r100", &"r51", &"r50", &"r0"], "latest first, both ends, no plain key")
	log_.clear()
	p.play(0.5)
	eq(log_, [&"r50"], "the start of a playback counts")
	p.reverse()
	p.advance(0.1)
	eq(log_, [&"r50"], "a turn does not fire the current key again")
	p.stop()


func test_speed_dt_and_negative_rate() -> void:
	var b := _builder(2.0)
	b.track(null, "Time").section(0.0, 2.0).channel_key(&"scale", 0.0, 0.5, "constant")
	b.track(null, "Event").section(0.0, 2.0, {repeater = true, name = &"rep"})
	var p := _player(b.build())
	p.play_rate = 2.0
	p.play_reverse()
	p.advance(0.1)
	var ctx := p.context()
	near(p.time, 1.9, 1e-6, "play_rate and the Time track in reverse")
	eq(ctx.direction, -1, "direction")
	near(ctx.speed, -1.0, 1e-6, "speed is negative")
	near(ctx.dt, 0.1, 1e-9, "dt is not")
	near(ctx.wall, 0.1, 1e-9, "nor wall")
	eq(log_, [&"rep", &"rep"], "the repeater keeps firing")
	p.play_rate = -1.0
	p.advance(0.1)
	near(p.time, 1.9, 1e-6, "a negative rate counts as 0")
	near(ctx.speed, 0.0, 1e-9, "no speed")
	p.stop()


func _child(length := 1.0) -> CineBuilder:
	var cb := CineBuilder.new(length, 30)
	cb.transform(cb.possess("box", {path = "Box"})).pos_key(0.0, Vector3.ZERO).pos_key(length, Vector3(length, 0, 0))
	cb.event(0.0, &"c0", {reverse = true})
	cb.event(0.5, &"c5", {reverse = true})
	cb.event(length, &"c1", {reverse = true})
	return cb


func test_child_events_in_reverse() -> void:
	# 0.07 s steps: no frame lands on a key or an edge.
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(1.0, 4.0, _child().build(), {loop = true})
	var p := _player(pb.build())
	p.play_reverse()
	_run(p, 5.6, 0.07)
	eq(log_, [&"c1", &"c5", &"c0", &"c1", &"c5", &"c0", &"c1", &"c5", &"c0"],
			"every pass from its end to its start")
	pb = CineBuilder.new(5.0, 30)
	pb.sub(1.0, 4.0, _child().build())
	p = _player(pb.build())
	p.play_reverse()
	_run(p, 5.6, 0.07)
	eq(log_, [&"c1", &"c5", &"c0"], "held past its end: each key once")
	pb = CineBuilder.new(5.0, 30)
	pb.sub(1.0, 1.6, _child().build(), {clip_in = 0.2})
	p = _player(pb.build())
	p.play_reverse()
	_run(p, 5.6, 0.07)
	eq(log_, [&"c5"], "only the part of the child the section plays")
	var mid := CineBuilder.new(2.0, 30)
	mid.sub(0.0, 1.0, _child().build())
	pb = CineBuilder.new(5.0, 30)
	pb.sub(1.0, 3.0, mid.build())
	p = _player(pb.build())
	p.play_reverse()
	_run(p, 5.6, 0.07)
	eq(log_, [&"c1", &"c5", &"c0"], "a child of a child")


func test_child_events_whatever_the_step() -> void:
	# Each case: the section, the keys one way. In reverse the same keys the other way round.
	var pass_ := [&"c0", &"c5", &"c1"]
	var inner := CineBuilder.new(1.0, 30)
	inner.sub(0.0, 1.0, _child().build())
	var cases := {
		"ends with the child": [1.0, 2.0, _child().build(), {}, pass_],
		"held past its end": [1.0, 4.0, _child().build(), {}, pass_],
		"loop": [1.0, 4.0, _child().build(), {loop = true}, pass_ + pass_ + pass_],
		"loop from 0": [0.0, 2.0, _child().build(), {loop = true}, pass_ + pass_],
		"loop cut short": [1.0, 2.6, _child().build(), {loop = true}, pass_ + [&"c0", &"c5"]],
		"a part of the child": [1.0, 1.4, _child().build(), {clip_in = 0.2}, [&"c5"]],
		"not the keys before clip_in": [1.0, 1.35, _child().build(), {clip_in = 0.52}, []],
		"rate": [1.0, 1.5, _child().build(), {rate = 2.0}, pass_],
		"a child of a looping child": [1.0, 3.0, inner.build(), {loop = true}, pass_ + pass_],
	}
	for name_ in cases:
		var c: Array = cases[name_]
		var pb := CineBuilder.new(5.0, 30)
		pb.sub(c[0], c[1], c[2], c[3])
		for dt in [0.07, 0.1, 0.25, 3.0]:
			var p := _player(pb.build())
			p.play()
			_run(p, 6.0, dt)
			eq(log_, c[4], "%s, dt %s" % [name_, dt])
			p.play_reverse()
			log_.clear()
			_run(p, 6.0, dt)
			var expected: Array = c[4].duplicate()
			expected.reverse()
			eq(log_, expected, "%s, dt %s, reverse" % [name_, dt])


func test_skip_fires_what_playing_would() -> void:
	var o := {on_skip = true, reverse = true}
	var cb := CineBuilder.new(1.0, 30)
	for t in [0.0, 0.1, 0.5, 0.9, 1.0]:
		cb.event(t, StringName("c%d" % roundi(t * 10)), o)
	var child := cb.build()
	var inner := CineBuilder.new(1.0, 30)
	inner.sub(0.0, 1.0, child, {rate = 2.0})
	var warped := CineBuilder.new(1.0, 30)
	warped.track(null, "Time").section(0.0, 1.0).channel_key(&"scale", 0.0, 0.5, "constant")
	warped.event(0.5, &"slow", o)
	for c in [[1.0, 1.4, child, {clip_in = 0.2}], [1.0, 4.0, child, {loop = true}], [1.0, 2.0, child, {}],
			[1.0, 2.7, inner.build(), {loop = true}], [1.0, 3.0, warped.build(), {}]]:
		var pb := CineBuilder.new(5.0, 30)
		pb.sequence.end_mode = EndMode.HOLD
		pb.sub(c[0], c[1], c[2], c[3])
		pb.event(2.03, &"root", o)   # at no key of the child: which goes first there depends on the frames
		for back in [false, true]:
			for from in [0.0, 1.31]:
				var logs: Array = []
				for skips in [false, true]:
					var p := _player(pb.build())
					p.seek(5.0 - from if back else from)
					if back:
						p.play_reverse()
					else:
						p.play(from)
					if skips:
						p.skip()
					else:
						_run(p, 5.2, 0.013)
					logs.append(log_)
					p.stop()
				eq(logs[1], logs[0], "%s, back %s, from %s" % [c[3], back, from])
				ok(logs[0].size() >= 1, "something fired")
	var pb2 := CineBuilder.new(5.0, 30)
	pb2.sub(1.0, 1.4, child, {clip_in = 0.2})
	var q := _player(pb2.build())
	q.play()
	q.skip()
	eq(log_, [&"c5"], "not what the section leaves out")


func test_child_haptic_keys() -> void:
	var cb := CineBuilder.new(1.0, 30)
	var s := cb.track(null, "Haptic").section(0.0, 1.0)
	s.channel_key(&"weak", 0.0, 0.5, "constant")
	for t in [0.0, 0.5, 1.0]:
		s.section.items.append({"t": t, "kind": "k%d" % roundi(t * 10)})
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(1.0, 3.0, cb.build(), {loop = true})
	for dt in [0.07, 0.1, 0.25]:
		var p := _player(pb.build())
		var got: Array = []
		var rumbles := [0, 0]
		p.haptic_sink = func(r: Dictionary):
			if r.has("kind"):
				got.append(String(r.kind))
			elif r.has("weak"):
				rumbles[0 if p.time <= 3.0 + 1e-6 else 1] += 1
		p.play()
		_run(p, 5.2, dt)
		eq(got, ["k0", "k5", "k10", "k0", "k5", "k10"], "each pulse once a pass, dt %s" % dt)
		ok(rumbles[0] > 0 and rumbles[1] == 0, "rumbles only inside the section")
		got.clear()
		p.play_reverse()
		_run(p, 5.2, dt)
		eq(got, [], "none in reverse")
	s.section.condition = CineCondition.make("on")
	var q := _player(pb.build())
	var sent := [0]
	q.haptic_sink = func(_r): sent[0] += 1
	q.play()
	_run(q, 5.2, 0.1)
	eq(sent[0], 0, "a section whose condition fails sends nothing")


func test_child_events_pingpong_extrapolation() -> void:
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(1.0, 2.0, _child().build()).post = CineSection.Extrap.PINGPONG
	var p := _player(pb.build())
	p.play()
	_run(p, 2.9, 0.07)
	# At 2.87 the child is on its way back.
	eq(log_, [&"c0", &"c5", &"c1", &"c1", &"c5"], "there, and the reverse keys on the way back")
	p.stop()


func test_child_repeater_and_scrub() -> void:
	var cb := CineBuilder.new(1.0, 30)
	cb.track(null, "Event").section(0.0, 1.0, {repeater = true, name = &"rep"})
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(1.0, 1.2, cb.build())
	var p := _player(pb.build())
	p.play()
	_run(p, 6.0, 0.07)
	var count := log_.size()
	p.play_reverse()
	log_.clear()
	_run(p, 6.0, 0.07)
	eq([count, log_.size()], [3, 3], "only the frames inside the section")
	cb = CineBuilder.new(1.0, 30)
	cb.event(1.0, &"scrub", {on_scrub = true})
	cb.event(1.0, &"plain")
	pb = CineBuilder.new(5.0, 30)
	pb.sub(1.0, 2.0, cb.build())
	p = _player(pb.build())
	p.seek(1.5)
	p.seek(2.5)
	eq(log_, [&"scrub"], "a seek out of the section passes its end")
	p.seek(1.5)
	eq(log_, [&"scrub", &"scrub"], "and back")
	p.stop()


# --- gates ------------------------------------------------------------------------------------------

func _gated(mode := EndMode.HOLD) -> CineBuilder:
	var b := _builder(2.0, mode)
	b.marker(&"g", 1.0, CineMarker.Kind.GATE)
	return b


func test_opened_gate_passes_back() -> void:
	var p := _player(_gated().build())
	p.play()
	_run(p, 1.5)
	near(p.time, 1.0, 1e-9, "waits")
	p.open_gate(&"g")
	_run(p, 1.5)
	ok(p.is_holding_end(), "at the end")
	p.play_reverse()
	_run(p, 2.5)
	near(p.time, 0.0, 1e-9, "back through the open gate")
	eq(log_, [&"g"], "reached once")
	p.play()
	_run(p, 1.5)
	near(p.time, 1.0, 1e-9, "closed again in a new pass")
	eq(log_, [&"g", &"g"], "and told again")
	p.stop()


func test_closed_gate_stops_reverse() -> void:
	var p := _player(_gated().build())
	p.play_reverse()
	_run(p, 1.5)
	near(p.time, 1.0, 1e-9, "waits in reverse")
	ok(p.is_waiting_at_gate() and p.context().held_time > 0.3, "waiting")
	eq(log_, [&"g"], "told once")
	p.open_gate(&"g")
	_run(p, 1.5)
	near(p.time, 0.0, 1e-9, "goes on")
	p.stop()


func test_turning_at_a_closed_gate() -> void:
	var p := _player(_gated().build())
	p.play()
	_run(p, 1.5)
	p.reverse()
	p.reverse()
	_run(p, 0.5)
	near(p.time, 1.0, 1e-9, "turned twice: still held")
	eq(log_, [&"g"], "not told again")
	p.reverse()
	_run(p, 0.5)
	near(p.time, 0.5, 1e-6, "out the way it came")
	ok(not p.is_waiting_at_gate(), "no longer waiting")
	p.reverse()
	_run(p, 1.0)
	near(p.time, 1.0, 1e-9, "stops there again")
	eq(log_, [&"g", &"g"], "told again")
	p.stop()


func test_pass_condition() -> void:
	var b := _gated()
	var m: CineMarker = b.sequence.markers[0]
	m.pass_condition = CineCondition.make("unlocked, !jammed")
	eq(CineCondition.flags_of(b.sequence), PackedStringArray(["jammed", "unlocked"]), "flags_of")
	var p := _player(b.build())
	p.play()
	_run(p, 1.5)
	near(p.time, 1.0, 1e-9, "locked")
	p.flags = {&"unlocked": true}
	_run(p, 0.5)
	near(p.time, 1.5, 1e-6, "released during the wait")
	ok(not p.is_waiting_at_gate(), "not waiting")
	p.play_reverse()
	_run(p, 1.0)
	near(p.time, 0.5, 1e-6, "and back")
	eq(log_, [&"g"], "a gate that passes is not reached")
	p.flags = {}
	p.play()
	_run(p, 1.5)
	near(p.time, 1.0, 1e-9, "locked again")
	m.pass_condition = {}
	_run(p, 0.5)
	near(p.time, 1.0, 1e-9, "no condition: does not pass by itself")
	p.stop()


func test_child_gate_condition_and_direction() -> void:
	var cb := _child(2.0)
	var m := cb.marker(&"g", 1.0, CineMarker.Kind.GATE)
	var pb := CineBuilder.new(4.0, 30)
	pb.sub(1.0, 3.0, cb.build())
	var p := _player(pb.build())
	p.play_reverse()
	_run(p, 3.0)
	near(p.time, 2.0, 1e-9, "the child's gate in reverse")
	m.pass_condition = CineCondition.make("go")
	p.flags = {&"go": true}
	_run(p, 0.5)
	near(p.time, 1.5, 1e-6, "an edited condition is read")
	p.stop()


func test_gates_close_each_pass() -> void:
	for mode in [EndMode.LOOP, EndMode.PINGPONG]:
		var p := _player(_gated(mode).build())
		p.gate_reached.connect(func(g): p.open_gate(g))
		p.play()
		_run(p, 6.5)
		var expected := 3 if mode == EndMode.LOOP else 2
		eq(log_.size(), expected, "once a pass, mode %d" % mode)
		p.stop()


func test_gate_at_the_ends_of_a_loop() -> void:
	var b := _builder(1.0, EndMode.LOOP)
	b.marker(&"first", 0.0, CineMarker.Kind.GATE)
	b.marker(&"last", 1.0, CineMarker.Kind.GATE)
	var p := _player(b.build())
	p.play()
	_run(p, 0.5)
	eq([p.time, log_], [0.0, [&"first"]], "held at the start")
	p.open_gate(&"first")
	_run(p, 1.5)
	eq([p.time, log_], [1.0, [&"first", &"last"]], "held at the end")
	p.open_gate(&"last")
	_run(p, 0.5)
	eq([p.time, log_, looped[0]], [0.0, [&"first", &"last", &"first"], 1], "and at the start of the next pass")
	p.stop()


func test_loop_gate_both_ways() -> void:
	var b := _builder(4.0)
	b.marker(&"l", 3.0, CineMarker.Kind.LOOP_GATE, 1.0)
	var p := _player(b.build())
	p.play_reverse()
	_run(p, 3.5)
	near(p.time, 2.5, 1e-5, "at loop_from it goes on from the gate's time")
	eq(log_, [&"l"], "told once")
	_run(p, 2.0)
	near(p.time, 2.5, 1e-5, "another lap")
	p.reverse()
	_run(p, 1.0)
	near(p.time, 3.5, 1e-5, "out the way it came")
	p.reverse()
	_run(p, 2.0)
	near(p.time, 1.5, 1e-5, "in again")
	p.open_gate(&"l")
	_run(p, 1.0)
	near(p.time, 0.5, 1e-5, "opened: out by the other side")
	p.stop()
	p.play()
	_run(p, 1.5)
	p.reverse()
	_run(p, 1.0)
	near(p.time, 0.5, 1e-5, "turned inside before it ever wrapped: not trapped")
	p.stop()


func test_hold_section_in_reverse() -> void:
	var b := _builder(4.0)
	b.track(null, "Event").section(1.0, 2.0, {hold_until_done = true, hold_gate = &"talk"})
	var p := _player(b.build())
	p.play_reverse()
	_run(p, 3.5)
	near(p.time, 1.0, 1e-9, "held at the section's start")
	eq(log_, [&"talk"], "told")
	p.open_gate(&"talk")
	_run(p, 0.5)
	near(p.time, 0.5, 1e-6, "goes on")
	p.stop()


func test_nearest_gate_first() -> void:
	var b := _builder(4.0)
	b.marker(&"a", 1.0, CineMarker.Kind.GATE)
	b.marker(&"b", 2.0, CineMarker.Kind.GATE)
	b.track(null, "Event").section(1.4, 1.5, {hold_until_done = true, hold_gate = &"h"})
	var p := _player(b.build())
	p.play()
	for g in [&"a", &"h", &"b"]:
		p.advance(3.0)
		eq(log_, [g], "forward")
		log_.clear()
		p.open_gate(g)
	p.stop()
	log_.clear()
	p.play_reverse()
	for g in [&"b", &"h", &"a"]:
		p.advance(3.9)
		eq(log_, [g], "reverse")
		log_.clear()
		p.open_gate(g)
	p.stop()


func test_section_ending_at_gate_in_reverse() -> void:
	var b := _gated()
	var tr := b.track(b.sequence.bindings[0], "Property")
	tr.track.property = NodePath("position:y")
	tr.section(0.0, 1.0).channel_key(&"value", 0.0, 5.0, "constant")
	b.sequence.bindings[0].tracks.remove_at(0)
	var p := _player(b.build())
	p.play_reverse()
	_run(p, 0.5)
	box.position.y = -1.0
	_run(p, 1.0)
	near(box.position.y, -1.0, 1e-9, "not entered while held")
	p.open_gate(&"g")
	_run(p, 0.1)
	near(box.position.y, 5.0, 1e-9, "entered when the gate opens")
	p.stop()


func test_handlers_may_change_course() -> void:
	var b := _builder(1.0, EndMode.LOOP)
	b.event(0.5, &"stop")
	var p := _player(b.build())
	p.event.connect(func(_n, _a): p.stop())
	p.play()
	_run(p, 1.0)
	eq([p.is_active(), finished[0]], [false, 1], "stop() from an event")
	p = _player(b.build())
	p.event.connect(func(_n, _a): p.reverse())
	p.play()
	p.advance(0.6)
	ok(p.is_reversed(), "reverse() from an event")
	p.advance(0.1)
	near(p.time, 0.5, 1e-5, "goes on from there")
	p.stop()


# --- editor and files -------------------------------------------------------------------------------

func test_saved_and_defaults() -> void:
	var b := _gated(EndMode.PINGPONG)
	b.marker(&"c", 0.5, CineMarker.Kind.GATE, 0.0, "a, !b")
	var path := "user://test_end_modes.tres"
	ResourceSaver.save(b.build(), path)
	var l := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
	eq(l.end_mode, EndMode.PINGPONG, "end_mode saved")
	eq(CineCondition.to_text(l.markers[0].pass_condition), "a, !b", "pass_condition saved")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	eq([CineSequence.new().end_mode, CineMarker.new().pass_condition], [EndMode.FINISH, {}], "defaults")


func test_marker_inspector_and_check() -> void:
	var seq := _gated().build()
	var ur := UndoRedo.new()
	var host := FakeHost.new()
	tree.root.add_child(host)
	host.setup(seq, ur)
	var sel := Selection.new()
	sel.select_marker(seq.markers[0])
	var ins := KeyInspector.new()
	ins.setup(host.cmd, sel)
	var names := func() -> Array: return ins._get_property_list().map(func(p): return p.name)
	ok(names.call().has("marker/pass_condition"), "shown for a gate")
	ins.set("marker/pass_condition", "a, !b")
	eq(ins.get("marker/pass_condition"), "a, !b", "as text")
	eq(seq.markers[0].pass_condition.all.size(), 2, "stored as a condition")
	ok(Validator.check(seq).any(func(m): return "a, !b" in m.text), "the check names it")
	ur.undo()
	eq(seq.markers[0].pass_condition, {}, "undo")
	seq.markers[0].kind = CineMarker.Kind.LABEL
	ok(not names.call().has("marker/pass_condition"), "not for a label")
	ur.free()
