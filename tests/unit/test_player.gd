extends "res://tests/test_base.gd"
## CinePlayer behaviour on the standard sequence: seek consistency, events, gates, skip, restore,
## camera output (DESIGN_RUNTIME 4, 7; DESIGN_CAMERA 3).

const Fx := preload("res://tests/fixtures.gd")
const DT := 1.0 / 30.0

var nodes: Dictionary
var out_cam: Camera3D
var events: Array = []


func before_each() -> void:
	nodes = Fx.make_nodes(tree.root)
	out_cam = add_node(Camera3D.new(), "OutCam")


func _player(seq: CineSequence = null) -> CinePlayer:
	var p := make_player(seq if seq != null else Fx.build_sequence())
	p.output_camera = out_cam
	p.event.connect(func(n, a): events.append([n, a, p.time]))
	return p


func _snapshot(p: CinePlayer) -> Dictionary:
	return {
		"t": p.time,
		"box1": nodes.box1.global_transform,
		"box2": nodes.box2.global_transform,
		"energy": nodes.light.light_energy,
		"color": nodes.light.light_color,
		"cam": out_cam.global_transform,
		"fov": out_cam.fov,
	}


## Plays to the end at a fixed step, opening the gate as soon as it is reached.
func _play_through(p: CinePlayer) -> Array:
	var frames: Array = []
	p.gate_reached.connect(func(g): p.open_gate(g))
	p.play()
	frames.append(_snapshot(p))
	var guard := 0
	while p.is_playing() and guard < 2000:
		p.advance(DT)
		frames.append(_snapshot(p))
		guard += 1
	return frames


func test_play_reaches_end() -> void:
	var p := _player()
	var done := [false]
	p.finished.connect(func(): done[0] = true)
	var frames := _play_through(p)
	ok(done[0], "finished emitted")
	ok(not p.is_active(), "session ended")
	near(frames[-1].t, Fx.LENGTH, 1e-6, "last frame at the end")
	# Time track halves the speed between 1.0 and 1.5: 0.5 s of sequence takes 1.0 s.
	ok(frames.size() > int(Fx.LENGTH * 30) + 10, "half speed section adds frames (%d)" % frames.size())


func test_seek_equals_playback() -> void:
	var frames := _play_through(_player())
	# Fresh player; seek to each recorded time in scrambled order and compare.
	var p := _player()
	var order: Array = range(frames.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var bad := 0
	for idx in order:
		var f: Dictionary = frames[idx]
		p.seek(f.t)
		var s := _snapshot(p)
		var before := failures.size()
		near_xf(s.box1, f.box1, 1e-4, "box1 @%.4f" % f.t)
		near_xf(s.box2, f.box2, 1e-4, "box2 @%.4f" % f.t)
		near(s.energy, f.energy, 1e-5, "energy @%.4f" % f.t)
		ok(s.color.is_equal_approx(f.color), "color @%.4f" % f.t)
		near_xf(s.cam, f.cam, 1e-4, "camera @%.4f" % f.t)
		near(s.fov, f.fov, 1e-4, "fov @%.4f" % f.t)
		if failures.size() > before:
			bad += 1
			if bad > 3:
				break
	p.abort()


func test_events_once_in_order() -> void:
	var p := _player()
	_play_through(p)
	var names: Array = events.map(func(e): return e[0])
	eq(names, [&"hello", &"at_gate", &"pickup"], "each trigger once, in order")
	eq(events[0][1], [1], "args")


func test_event_on_frame_boundary() -> void:
	# A key exactly on a frame time must fire exactly once.
	var b := CineBuilder.new(1.0, 30)
	for i in 30:
		b.event(i / 30.0, &"tick")
	var p := _player(b.build())
	p.play()
	for i in 40:
		p.advance(DT)
	eq(events.size(), 30, "30 keys on frame times -> 30 events")


func test_seek_fires_only_on_scrub() -> void:
	var b := CineBuilder.new(2.0, 30)
	b.event(0.5, &"plain")
	b.event(1.0, &"scrub", {on_scrub = true})
	var p := _player(b.build())
	p.seek(1.5)
	p.seek(0.2)
	eq(events.map(func(e): return e[0]), [&"scrub", &"scrub"], "on_scrub both directions, plain never")
	p.abort()


func test_editor_flag() -> void:
	var b := CineBuilder.new(1.0, 30)
	b.event(0.1, &"game_only")
	b.event(0.2, &"both", {editor = true})
	var p := _player(b.build())
	p.in_editor = true
	p.play()
	for i in 40:
		p.advance(DT)
	eq(events.map(func(e): return e[0]), [&"both"], "editor preview fires only editor events")


func test_repeater_and_method_call() -> void:
	var b := CineBuilder.new(1.0, 10)
	var box := b.possess("box1", {path = "Box1"})
	var sec := b.track(null, "Event").section(0.2, 0.5, {repeater = true, name = &"rep"})
	b.call_method(box, 0.3, "set_visible", [false])
	var p := _player(b.build())
	p.play()
	for i in 12:
		p.advance(0.1)
	var reps := events.filter(func(e): return e[0] == &"rep")
	ok(reps.size() >= 3 and reps.size() <= 4, "repeater fires each frame while active (%d)" % reps.size())
	eq(reps[0][1].size(), 2, "repeater passes local_t and dt")
	eq(nodes.box1.visible, false, "method trigger called on the bound node")


func test_gate_holds_until_opened() -> void:
	var p := _player()
	var reached: Array = []
	p.gate_reached.connect(func(g): reached.append(g))
	p.play()
	for i in 200:
		p.advance(DT)
	near(p.time, 3.0, 1e-9, "held at the gate")
	eq(reached, [&"wait"], "gate_reached once")
	ok(p.is_playing(), "still playing while held")
	ok(p.is_waiting_at_gate(), "waiting")
	p.open_gate(&"wait")
	p.advance(DT)
	ok(p.time > 3.0, "moves after open_gate")
	p.abort()


func test_section_at_gate_starts_when_opened() -> void:
	# A section that starts at a gate time is not active while time holds there, so it leaves
	# alone what game code does during the wait. A seek to that time still evaluates it.
	var box := add_node(Node3D.new(), "Box") as Node3D
	var b := CineBuilder.new(2.0, 30)
	var bb := b.possess("box", {path = "Box"})
	var tr := b.track(bb, "Property")
	tr.track.property = NodePath("position:x")
	tr.section(1.0, 2.0).channel_key(&"value", 1.0, 5.0, "constant")
	var held := b.track(bb, "Property")
	held.track.property = NodePath("position:y")
	held.section(1.0, 2.0, {pre = CineSection.Extrap.HOLD}).channel_key(&"value", 1.0, 7.0, "constant")
	b.marker(&"g", 1.0, CineMarker.Kind.GATE)
	var p := make_player(b.build())
	p.play()
	for i in 40:
		p.advance(DT)
		box.position.x = -1.0  # game code writing the same value meanwhile
	ok(p.is_waiting_at_gate(), "held")
	near(box.position.x, -1.0, 1e-9, "section at the gate not evaluated while held")
	near(box.position.y, 7.0, 1e-9, "a section with pre extrapolation is")
	p.open_gate(&"g")
	p.advance(DT)
	near(box.position.x, 5.0, 1e-9, "starts when the gate opens")
	p.abort()
	var q := make_player(b.build())
	q.seek(1.0)
	near(box.position.x, 5.0, 1e-9, "seek to the gate time evaluates it")
	q.abort()


func test_loop_gate_and_hold_section() -> void:
	var b := CineBuilder.new(4.0, 30)
	b.marker(&"loop", 2.0, CineMarker.Kind.LOOP_GATE, 1.0)
	b.event(1.5, &"in_loop")
	var tr := b.track(null, "Event").section(3.0, 3.5, {hold_until_done = true, hold_gate = &"talk"})
	var p := _player(b.build())
	p.play()
	for i in 90:   # 3 s: 1 s to the loop start, then 2 laps of the 1 s loop
		p.advance(DT)
	ok(p.time >= 1.0 and p.time < 2.0, "inside the loop (%.3f)" % p.time)
	ok(events.size() >= 2, "event inside the loop fires every lap (%d)" % events.size())
	p.open_gate(&"loop")
	for i in 90:
		p.advance(DT)
	near(p.time, 3.5, 1e-9, "held at the end of the hold_until_done section")
	p.open_gate(&"talk")
	for i in 30:
		p.advance(DT)
	ok(not p.is_active(), "finished after the hold gate opened")


func test_skip_end_state_and_on_skip_events() -> void:
	var p := _player()
	p.play()
	for i in 20:
		p.advance(DT)
	events.clear()
	p.skip()
	eq(events.map(func(e): return e[0]), [&"at_gate", &"pickup"], "on_skip events ahead, in order")
	ok(p.was_skipped and not p.is_active(), "finished by skip")
	var skipped := [nodes.box1.global_transform, nodes.light.light_energy]
	# Reference: a fresh seek to the end.
	var q := _player()
	q.seek(Fx.LENGTH)
	near_xf(nodes.box1.global_transform, skipped[0], 1e-5, "skip end == seek(end)")
	near(nodes.light.light_energy, skipped[1], 1e-6, "skip end property")
	q.abort()


func test_restore_and_keep() -> void:
	var seq := Fx.build_sequence()
	var light_track: CineTrack = seq.find_binding(&"light").tracks[0]
	light_track.completion = CineTrack.Completion.RESTORE
	var energy0: float = nodes.light.light_energy
	var box0: Transform3D = nodes.box1.global_transform
	var p := _player(seq)
	_play_through(p)
	near(nodes.light.light_energy, energy0, 1e-6, "restore track put back")
	ok(not nodes.box1.global_transform.is_equal_approx(box0), "keep track left at the end state")


func test_stop_and_abort_free_spawnables() -> void:
	var p := _player()
	p.play()
	p.advance(DT)
	var cams: Array = p.context().spawned.values()
	eq(cams.size(), 2, "two cameras spawned")
	p.abort()
	ok(p.was_aborted, "aborted flag")
	for c in cams:
		ok(not c.is_inside_tree(), "spawned camera removed")
	ok(nodes.game_camera.current, "game camera current again")


func test_camera_blend_midpoint() -> void:
	var seq := Fx.build_sequence()
	var p := _player(seq)
	p.seek(3.0)   # cut to cam_b at 2.5 with a 1 s in_out blend: w = in_out_cubic(0.5) = 0.5
	var ctx := p.context()
	var a: CineCameraState = ctx.target(&"cam_a").state()
	var bst: CineCameraState = ctx.target(&"cam_b").state()
	var w := CineRegistry.apply_ease("in_out", 0.5)
	near(w, 0.5, 1e-9, "in_out at half")
	var exp_pos := a.transform.origin.lerp(bst.transform.origin, w)
	near_v3(out_cam.global_transform.origin, exp_pos, 1e-4, "position lerp")
	var exp_q := a.transform.basis.get_rotation_quaternion().slerp(bst.transform.basis.get_rotation_quaternion(), w)
	near_xf(out_cam.global_transform, Transform3D(Basis(exp_q), exp_pos), 1e-4, "rotation slerp")
	near(out_cam.fov, lerpf(a.fov, bst.fov, w), 1e-4, "fov lerp")
	p.abort()


func test_gameplay_blend_in_out() -> void:
	var p := _player()
	var game_xf: Transform3D = nodes.game_camera.global_transform
	p.seek(0.0)
	near_xf(out_cam.global_transform, game_xf, 1e-4, "starts at the game camera")
	p.seek(Fx.LENGTH)
	near_xf(out_cam.global_transform, game_xf, 1e-4, "ends at the game camera")
	# game_camera callback wins over the captured camera.
	p.abort()
	var q := _player()
	var custom := Transform3D(Basis(), Vector3(9, 9, 9))
	q.game_camera = func(): return {"transform": custom, "fov": 80.0}
	q.seek(0.0)
	near_xf(out_cam.global_transform, custom, 1e-4, "callback camera")
	near(out_cam.fov, 80.0, 1e-4, "callback fov")
	q.abort()


func test_cut_signal() -> void:
	var p := _player()
	var cuts: Array = []
	p.cut.connect(func(id): cuts.append(id))
	_play_through(p)
	eq(cuts, [&"cam_a", &"cam_b"], "cut emitted on each change")


func test_origin() -> void:
	var p := _player()
	p.origin = Transform3D(Basis(), Vector3(100, 0, 0))
	p.seek(0.0)
	near_v3(nodes.box1.global_position, Vector3(98, 0, 0), 1e-5, "transforms relative to origin")
	p.abort()


func test_play_range_and_markers() -> void:
	var p := _player()
	p.gate_reached.connect(func(g): p.open_gate(g))
	p.play_range(&"late", &"late")
	ok(not p.is_active(), "empty range ends at once")
	events.clear()
	p.play_range(&"start", &"late")
	for i in 400:
		p.advance(DT)
	ok(not p.is_active(), "range finished")
	near(p.time, 4.5, 1e-6, "stopped at the end marker")
	p.seek_marker(&"wait")
	near(p.time, 3.0, 1e-9, "seek_marker")
	p.abort()


func test_required_binding_missing() -> void:
	nodes.box1.name = "Renamed"
	var p := _player()
	var done := [false]
	p.finished.connect(func(): done[0] = true)
	expect_error("required binding 'box1' did not resolve")
	p.play()
	ok(not p.is_active(), "play refused")


func test_bind_override() -> void:
	var other := add_node(Node3D.new(), "Other") as Node3D
	var p := _player()
	p.bind(&"box1", other)
	p.seek(0.0)
	near_v3(other.global_position, Vector3(-2, 0, 0), 1e-5, "override node animated")
	p.abort()
