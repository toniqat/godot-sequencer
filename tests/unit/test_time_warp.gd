extends "res://tests/test_base.gd"
## A child sequence's own Time tracks (DESIGN_RUNTIME 4.7, 5): CineTimeWarp (clock <-> time, the
## table rebuilt on edits, MIN_SCALE), the Sub section mapping through it (seek, play, loop, events,
## gates, holds, skip events), audio pitch from ctx.speed, the timeline's child ends, the editor
## preview's focus mapping and "Fit to the Child".

const DT := 1.0 / 30.0

var a: Node3D
var events: Array = []


func before_each() -> void:
	a = add_node(Node3D.new(), "A")
	events = []


## A child of `length` seconds moving A along x by its time (x = child time), with a Time section
## over [from, to] at a constant scale.
func _child(length: float, scale: float, from := 0.0, to := -1.0) -> CineSequence:
	var cb := CineBuilder.new(length, 30)
	var box := cb.possess("box", {path = "A"})
	cb.transform(box).pos_key(0.0, Vector3.ZERO, "linear").pos_key(length, Vector3(length, 0, 0))
	cb.event(0.5, &"child_ping", {on_skip = true})
	var tt := cb.track(null, "Time").section(from, to if to >= 0.0 else length)
	tt.channel_key(&"scale", from, scale, "constant")
	return cb.build()


func _time_section(seq: CineSequence) -> CineSection:
	return seq.find_master("Time").sections[0]


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.event.connect(func(n, _args): events.append([n, p.time]))
	return p


func test_warp_table() -> void:
	var plain := CineBuilder.new(2.0, 30).build()
	var w0 := plain.time_warp()
	ok(w0.identity, "no Time track: identity")
	near(w0.clock_of(1.25), 1.25, 1e-12, "identity clock")
	near(w0.clock_length(), 2.0, 1e-12, "identity clock length = length")
	var half := _child(2.0, 0.5)
	var w := half.time_warp()
	ok(not w.identity, "a Time track warps")
	near(w.clock_length(), 4.0, 1e-6, "half speed: twice the clock")
	near(w.time_of(2.0), 1.0, 1e-6, "clock 2 -> time 1")
	near(w.clock_of(1.0), 2.0, 1e-6, "time 1 -> clock 2")
	near(w.time_of(5.0), 2.5, 1e-6, "past the end: the end scale")
	near(w.time_of(-1.0), -0.5, 1e-6, "before the start: the start scale")
	# Half speed only in [1, 2]: clock = 1 + (t - 1) * 2 there.
	var part := _child(2.0, 0.5, 1.0, 2.0)
	var wp := part.time_warp()
	near(wp.clock_of(0.5), 0.5, 1e-6, "full speed before the slow part")
	near(wp.clock_of(1.5), 2.0, 1e-6, "slow part")
	for c in [0.3, 1.0, 1.7, 2.6, 3.0]:
		near(wp.clock_of(wp.time_of(c)), c, 1e-6, "round trip at %.1f" % c)
	eq(part.time_warp(), wp, "cached while the Time track is the same")
	_time_section(part).channels[&"scale"].values[0] = 0.25
	ok(part.time_warp() != wp, "a key edit rebuilds the table")
	near(part.time_warp().clock_length(), 5.0, 1e-6, "quarter speed in [1, 2]: exact at the edges")
	part.find_master("Time").enabled = false
	ok(part.time_warp().identity, "a disabled Time track does not warp")


func test_min_scale() -> void:
	var seq := _child(2.0, 0.0)
	near(CineTimeWarp.scale_of(seq, 1.0), CineTimeWarp.MIN_SCALE, 1e-12, "0 clamps to MIN_SCALE")
	_time_section(seq).channels[&"scale"].values[0] = -3.0
	near(CineTimeWarp.scale_of(seq, 1.0), CineTimeWarp.MIN_SCALE, 1e-12, "negative clamps too")
	var p := make_player(seq)
	p.play()
	p.advance(1.0)
	near(p.time, CineTimeWarp.MIN_SCALE, 1e-9, "the root's clock runs at MIN_SCALE, it does not stop")
	p.stop()


func test_sub_maps_through_the_warp() -> void:
	var pb := CineBuilder.new(6.0, 30)
	pb.sub(1.0, 5.0, _child(2.0, 0.5))
	var p := _player(pb.build())
	p.seek(3.0)
	near(a.position.x, 1.0, 1e-4, "2 clock seconds in at half speed: child time 1")
	p.seek(5.0)
	near(a.position.x, 2.0, 1e-4, "the child ends with the section")
	p.stop()
	# clip_in is clock seconds: 2 clock seconds skip the first child second.
	var pc := CineBuilder.new(6.0, 30)
	pc.sub(0.0, 2.0, _child(2.0, 0.5), {clip_in = 2.0})
	var p2 := _player(pc.build())
	p2.seek(0.0)
	near(a.position.x, 1.0, 1e-4, "clip_in in clock seconds")
	p2.seek(1.0)
	near(a.position.x, 1.5, 1e-4, "then half speed")
	p2.stop()


func test_seek_equals_play_with_a_warp() -> void:
	var pb := CineBuilder.new(6.0, 30)
	pb.sub(0.5, 5.5, _child(3.0, 0.4, 1.0, 2.0))
	var seq := pb.build()
	var p := _player(seq)
	var frames: Array = []
	p.play()
	while p.is_playing() and frames.size() < 400:
		p.advance(DT)
		frames.append([p.time, a.position])
	var pings := events.filter(func(e): return e[0] == &"child_ping")
	eq(pings.size(), 1, "the child event once")
	if pings.size() == 1:
		near(pings[0][1], 1.0, DT, "child 0.5 (before the slow part) at parent 1.0")
	for i in [15, 30, 45, 60, 75, 100, 140]:
		a.position = Vector3.ZERO
		var q := _player(seq)
		q.seek(frames[i][0])
		near_v3(a.position, frames[i][1], 1e-6, "seek == play at frame %d" % i)
		q.stop()


func test_loop_uses_the_clock_length() -> void:
	var pb := CineBuilder.new(5.0, 30)
	pb.sub(0.0, 4.0, _child(1.0, 0.5), {loop = true})
	var seq := pb.build()
	var p := _player(seq)
	p.seek(2.5)
	near(a.position.x, 0.25, 1e-4, "second pass, 0.5 clock seconds in")
	p.stop()
	events.clear()
	var q := _player(seq)
	q.play()
	while q.is_playing():
		q.advance(DT)
	var pings := events.filter(func(e): return e[0] == &"child_ping")
	eq(pings.size(), 2, "one ping per pass (2 clock seconds each)")
	if pings.size() == 2:
		near(pings[0][1], 1.0, DT, "first pass")
		near(pings[1][1], 3.0, DT, "second pass")


func test_gates_and_holds_follow_the_warp() -> void:
	var cb := CineBuilder.new(2.0, 30)
	cb.marker(&"wait", 1.0, CineMarker.Kind.GATE)
	var hold := cb.track(null, "Event").section(0.0, 1.5, {hold_until_done = true, hold_gate = &"done"})
	var tt := cb.track(null, "Time").section(0.0, 2.0)
	tt.channel_key(&"scale", 0.0, 0.5, "constant")
	var child := cb.build()
	var pb := CineBuilder.new(8.0, 30)
	pb.sub(0.0, 8.0, child)
	var p := _player(pb.build())
	p.seek(0.0)
	var gates: Array = p._evaluator.gate_markers()
	eq(gates.size(), 1, "the child's gate")
	if gates.size() == 1:
		near(gates[0].time, 2.0, 1e-4, "child 1.0 at half speed: root 2.0")
	var holds: Array = p._evaluator.hold_sections()
	eq(holds.size(), 1, "the child's hold")
	if holds.size() == 1:
		near(holds[0][1], 3.0, 1e-4, "hold end child 1.5: root 3.0")
	_time_section(child).channels[&"scale"].values[0] = 0.25
	gates = p._evaluator.gate_markers()
	if gates.size() == 1:
		near(gates[0].time, 4.0, 1e-4, "an edited Time key moves the gate")
	holds = p._evaluator.hold_sections()
	if holds.size() == 1:
		near(holds[0][1], 6.0, 1e-4, "and the hold end")
	var reached: Array = []
	p.gate_reached.connect(func(g): reached.append([g, p.time]))
	p.play()
	for i in 200:
		p.advance(DT)
	eq(reached.size(), 1, "gate reached once")
	if reached.size() == 1:
		near(reached[0][1], 4.0, 1e-4, "at the moved time")
	ok(hold != null, "hold section built")
	p.stop()


func test_skip_events_follow_the_warp() -> void:
	var pb := CineBuilder.new(6.0, 30)
	pb.sub(1.0, 5.0, _child(2.0, 0.5))
	var p := _player(pb.build())
	p.play()
	p.skip()
	var pings := events.filter(func(e): return e[0] == &"child_ping")
	eq(pings.size(), 1, "the child's on_skip event")


func test_audio_pitch_follows_speed() -> void:
	var cb := CineBuilder.new(2.0, 30)
	var w := AudioStreamWAV.new()
	w.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(8000 * 2 * 3)
	w.data = data
	w.format = AudioStreamWAV.FORMAT_16_BITS
	cb.audio(null, 0.0, 2.0, w)
	var tt := cb.track(null, "Time").section(0.0, 2.0)
	tt.channel_key(&"scale", 0.0, 0.5, "constant")
	var pb := CineBuilder.new(6.0, 30)
	pb.sub(0.0, 4.0, cb.build(), {rate = 1.5})
	var p := make_player(pb.build())
	p.play_rate = 2.0
	p.play()
	p.advance(DT)
	var made: AudioStreamPlayer = null
	for c in p.get_children():
		if c is AudioStreamPlayer and c.has_meta(CineAudioTrack.MADE):
			made = c
	ok(made != null, "the child's clip plays")
	if made != null:
		near(made.pitch_scale, 2.0 * 1.5 * 0.5, 1e-6, "play_rate * section rate * child scale")
	p.stop()


func test_child_ends_on_the_timeline() -> void:
	var child := _child(1.0, 0.5)
	var s := CineSection.make(0.0, 5.0)
	s.params = {"sequence": child}
	var ends := CineSubTrack.child_ends(s, child)
	eq(ends.size(), 1, "one end without loop")
	if ends.size() == 1:
		near(ends[0], 2.0, 1e-4, "at the warped length")
	s.params["loop"] = true
	ends = CineSubTrack.child_ends(s, child)
	eq(Array(ends).map(func(x): return snappedf(x, 1e-3)), [2.0, 4.0], "every pass when looping")
	s.end = 1.5
	s.params["loop"] = false
	eq(CineSubTrack.child_ends(s, child).size(), 0, "the section stops before the child ends")


func test_preview_focus_and_fit() -> void:
	var Preview = load("res://addons/cine_sequencer/editor/preview.gd")
	var child := _child(2.0, 0.5)
	var pb := CineBuilder.new(8.0, 30)
	var s := pb.sub(1.0, 3.0, child)
	var seq := pb.build()
	var pv = Preview.new()
	pv.focus = [s]
	near(pv.from_root(2.0), 0.5, 1e-4, "root to the warped child")
	near(pv.to_root(0.5), 2.0, 1e-4, "and back")
	var Commands = load("res://addons/cine_sequencer/editor/commands.gd")
	var ur := UndoRedo.new()
	var cmd = Commands.new(ur, seq)
	ok(cmd.fit_sub_to_child(s), "fit")
	near(s.end, 5.0, 1e-4, "end at start + clock length / rate")
	ok(not cmd.fit_sub_to_child(s), "already fitted: nothing to do")
	ur.undo()
	near(s.end, 3.0, 1e-9, "undo")
	ur.free()
