@tool
class_name CinePlayer
extends Node
## Plays a CineSequence: resolves bindings, advances time (gates, Time track), evaluates every
## frame, writes the camera result to output_camera and emits events (DESIGN_RUNTIME 7).
##
## await player.play()           # resumes when the sequence ends (finished, skipped, stopped
##                               # or aborted: finished is always emitted once per playback)
##
## End modes and reverse (DESIGN_RUNTIME 7.3), a door with end_mode HOLD:
##   player.play()               # opens it and keeps the session at the end state
##   player.play_reverse()       # closes it from where it is

signal started
signal finished
signal event(event_name: StringName, args: Array)
signal gate_reached(gate_name: StringName)
## LOOP, PINGPONG: a pass is over and the next one starts. The scene still shows the end of the pass, so
## stop() from here leaves it there.
signal looped
signal cut(camera_binding_id: StringName)
## After every evaluation. Tools (recorder, ghosts) read results here; free when unconnected.
signal evaluated(t: float, ctx: CineContext)

@export var sequence: CineSequence
@export var autoplay := false
## Root for possess lookups. Empty: the owner of this node, else the current scene.
@export var lookup_root: Node
## Where spawnables are added. Empty: this node.
@export var spawn_root: Node
## The camera that renders. Empty: a Camera3D is created when the sequence has camera cuts.
@export var output_camera: Camera3D
## Origin node, followed every frame. Overridden by setting origin from code.
@export var origin_node: Node3D
## Speed, 0 or more. The direction is play() / play_reverse() / reverse(), not the sign.
@export var play_rate := 1.0
## What happens at the end: USE_SEQUENCE (the sequence's own end_mode) or a CineSequence.EndMode. The
## editor preview always finishes (it has its own Loop button).
@export_enum("Use Sequence:-1", "Finish:0", "Hold:1", "Loop:2", "Ping Pong:3") var end_mode: int = USE_SEQUENCE
## Name of a time source registered with CineRegistry.register_time_source ("" = process delta).
@export var time_source_name: StringName = &""
## 0..1 scale for Shake and Impulse (a "screen shake" game setting). Noise follows it only when
## its track says so.
@export_range(0.0, 1.0) var shake_scale := 1.0
## Haptics (Haptic track, Shake sections with haptic, impulses): a "vibration" game setting,
## separate from shake_scale.
@export var haptics_enabled := true
@export_range(0.0, 1.0) var haptic_scale := 1.0
## Condition flags (CineCondition): name -> bool. A missing flag is false.
@export var flags: Dictionary = {}

## Transform3D or Node3D. Sequence transforms are relative to it.
var origin: Variant = null
## (flag: StringName) -> bool: condition flags from game code, in place of `flags`.
var flag_fn: Callable
## () -> float delta seconds. Default: the process delta.
var time_source: Callable
## (scale: float) for Time tracks with scope "world".
var time_scale_sink: Callable
## () -> {transform: Transform3D, fov: float} for gameplay blend in / out.
var game_camera: Callable
## (request: Dictionary) receives every haptic request instead of the default output (see
## CineHaptics: {weak, strong, ms}, {kind}, {stop}). Default: the "Haptics" autoload when the
## project has one, else Input.
var haptic_sink: Callable
## Editor preview: set by the editor plugin. Events without the editor flag do not fire, gates do
## not stop time unless stop_at_gates is on.
var in_editor := false
var stop_at_gates := false
## Editor preview: rig damping (Look-at, Framing) shows while playing (the toolbar's simulation
## preview). Off: the preview always shows the converged value. The game always damps.
var simulate_damping := false
## Editor preview: false hides camera Noise and Shake in the cut result (View > Show Noise and
## Shakes). The game always shows them.
var editor_shake := true
## (from: Vector3, to: Vector3) -> Variant (hit point or null) for Framing's collide option, in
## place of a physics ray (a game with its own collision structure).
var camera_ray: Callable
## (camera: Camera3D, state: CineCameraState) replaces the default depth of field output
## (CineCameraState.apply_dof on a CameraAttributesPractical the player puts on the output camera
## while it holds it, the camera's own attributes are put back after).
var dof_sink: Callable

## Current sequence time.
var time := 0.0
var was_skipped := false
var was_aborted := false

var _ctx: CineContext
var _evaluator: CineEvaluator
var _overrides: Dictionary = {}
var _prepared: Dictionary = {}
var _playing := false
var _paused := false
## play_range bounds, -1: the sequence's.
var _range_start := -1.0
var _range_end := -1.0
var _direction := 1
## The direction a pass starts in: PINGPONG starts a new pass when it turns to it.
var _pass_direction := 1
## HOLD: stopped at the end with the session open.
var _holding_end := false
## The session is being closed: a stop() from a component's last update or a track's ended() does nothing.
var _ending := false
var _finish_sent := false
var _finish_deferred := false
## Goes up with every call that changes the course of playback, so advance() stops its step when a signal
## handler made one.
var _course := 0
var _rate_warned := false
## Gates time waits at: name -> {dir: the direction they were reached in, a, b: the times they hold
## between (the same for a plain gate)}.
var _waiting: Dictionary = {}
## Loop gates whose range the time is in: _loop_key() -> the direction it came in by.
var _loop_entry: Dictionary = {}
var _gate_queue: Array[StringName] = []
var _made_camera := false
var _prev_camera: Camera3D
var _camera_taken := false
var _last_cut: StringName = &""
var _dof_taken := false
var _dof_attr: CameraAttributesPractical
var _prev_attributes: CameraAttributes
## Impulses received while playing: [{imp: Dictionary, at: wall seconds}].
var _impulses: Array = []
var _haptic_state: Dictionary = {}

const USE_SEQUENCE := -1
const _EPS := 1e-6
## Jumps (loop wraps, turns, loop gates) in one advance() at most: what is left of a very long step over a
## very short loop is dropped.
const _MAX_JUMPS := 32


func _ready() -> void:
	if not Engine.is_editor_hint():
		CineLive.attach(self)   # the editor's live link, only when run from the editor
	if autoplay and sequence != null and not Engine.is_editor_hint():
		play.call_deferred()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() and not in_editor:
		return
	if _ctx != null:
		CineLive.tick(self)
	if not _playing or _paused:
		return
	var dt := delta
	if time_source.is_valid():
		dt = time_source.call()
	elif time_source_name != &"":
		var src := CineRegistry.time_source(time_source_name)
		if src.is_valid():
			dt = src.call()
	advance(dt)


func _exit_tree() -> void:
	CineLive.detach(self)
	if _ctx != null:
		abort()


# --- public API ---------------------------------------------------------------------------------

## Overrides a binding with a node before (or during) playback.
func bind(binding_id: StringName, node: Node) -> void:
	_overrides[binding_id] = node
	if _ctx != null:
		_ctx.targets[binding_id] = node
		var b := sequence.find_binding(binding_id)
		if b != null:
			_make_adapter(b, node)


func unbind(binding_id: StringName) -> void:
	_overrides.erase(binding_id)


## Instances spawnable templates ahead of play() so the first frame does not hitch.
func prepare() -> void:
	if sequence == null:
		return
	for b in sequence.all_bindings():
		if b.kind == CineBinding.Kind.SPAWN and not _prepared.has(b.id):
			var inst := _instance_spawn(b)
			if inst != null:
				_prepared[b.id] = inst


func is_playing() -> bool:
	return _playing


func is_paused() -> bool:
	return _paused


func is_active() -> bool:
	return _ctx != null


func context() -> CineContext:
	return _ctx


## Reads the condition flags again: conditions without every_frame keep the value read when the
## playback started until this is called (the editor calls it when a preview flag is toggled).
func refresh_conditions() -> void:
	if _ctx != null:
		_ctx.condition_cache.clear()


## Reverse playback (running, paused or held at its start).
func is_reversed() -> bool:
	return _ctx != null and _direction < 0


## True when playback reached the end with end_mode HOLD: stopped there, the session still open.
func is_holding_end() -> bool:
	return _holding_end


## Starts playback at `from` seconds. Returns the finished signal (awaitable). After a HOLD it goes on in
## the same session (the captured state and the spawned nodes stay).
func play(from := 0.0) -> Signal:
	return _start(from, -1.0, -1.0)


func _start(from: float, range_start: float, range_end: float) -> Signal:
	if _ctx != null and _playing:
		_end(false)
	# A session opened by seek() or held at its end is reused (its captured state stays valid).
	if _ctx == null and not _begin():
		finished.emit.call_deferred()
		return finished
	_range_start = range_start
	_range_end = range_end
	_direction = 1
	_pass_direction = 1
	_run_from(clampf(from, 0.0, sequence.length), true)
	return finished


## Plays towards the start. from -1: the current position, or the end without a session. An open session
## is kept, running or not: gates opened in it stay open. A play_range keeps its range.
func play_reverse(from := -1.0) -> Signal:
	var fresh := _ctx == null
	if fresh:
		if not _begin():
			finished.emit.call_deferred()
			return finished
		_range_start = -1.0
		_range_end = -1.0
	var was_running := _playing
	_direction = -1
	if not was_running:
		_pass_direction = -1
	var t := from
	if from < 0.0:
		t = _bound(1) if fresh else time
	t = clampf(t, _bound(-1), _bound(1))
	if was_running and from < 0.0 and t < _bound(1) - _EPS:
		# Only a turn: the keys at this time have fired.
		_course += 1
		if _paused:
			resume()
		return finished
	# Called again where a hold already is at the start: its keys have fired.
	var at_goal := _holding_end and from < 0.0 and t <= _bound(-1) + _EPS
	_run_from(t, false, not at_goal)
	return finished


## Turns the running (or paused, or held) playback around. Nothing without one.
func reverse() -> void:
	if _ctx == null or not (_playing or _holding_end):
		return
	_course += 1
	_direction = -_direction
	if _holding_end:
		_pass_direction = _direction
	if _holding_end or (not _paused and absf(time - _bound(-_direction)) <= _EPS):
		_run_from(time, false)


## Runs from t in _direction, in the open session. new_pass: closes the gates again. keys: the keys at t
## count.
func _run_from(t: float, new_pass: bool, keys := true) -> void:
	_course += 1
	var course := _course
	var jumped := absf(t - time) > _EPS
	var was_playing := _playing
	if new_pass:
		_ctx.gates_open.clear()
	if new_pass or jumped:
		_waiting.clear()
		_loop_entry.clear()
	was_skipped = false
	was_aborted = false
	_finish_sent = false
	if _holding_end or _paused:
		_evaluator.notify_paused(_ctx, false)
	_holding_end = false
	_paused = false
	_playing = true
	time = t
	if jumped:
		_evaluator.notify_seeked(_ctx)
	_eval(t - _direction * _EPS if keys else t, t, CineContext.Mode.PLAY)
	if _ctx == null:
		return
	_track_gates()
	if not was_playing:
		started.emit()
	if course != _course or _turns_at_end():
		return
	# Already at the end: finished comes after the caller got the signal to await.
	_finish_deferred = true
	_check_end()
	_finish_deferred = false


## Plays between two label markers.
func play_range(from_marker: StringName, to_marker: StringName) -> Signal:
	var a := sequence.find_marker(from_marker) if sequence else null
	var b := sequence.find_marker(to_marker) if sequence else null
	if a == null or b == null:
		push_error("CinePlayer.play_range: unknown marker")
		finished.emit.call_deferred()
		return finished
	return _start(a.time, a.time, b.time)


func pause() -> void:
	if _holding_end:
		return   # already still, resume() must not wake its sounds
	_course += 1
	if _ctx != null and not _paused:
		_evaluator.notify_paused(_ctx, true)
	_paused = true
	CineHaptics.stop(self, _haptic_state)


func resume() -> void:
	if _holding_end:
		return
	if _ctx != null and _paused:
		_evaluator.notify_paused(_ctx, false)
	_paused = false


## Ends playback now: restore tracks are restored and spawnables freed. Emits finished.
func stop() -> void:
	if _ctx != null:
		_end(true)


## Jumps to t. Only events flagged on_scrub fire. Starts a paused session when none is active.
func seek(t: float) -> void:
	if sequence == null:
		return
	if _ctx == null:
		if not _begin():
			return
		_playing = false
		_direction = 1
		_range_start = -1.0
		_range_end = -1.0
	_course += 1
	t = clampf(t, 0.0, sequence.length)
	if t != time:
		_waiting.clear()
		_loop_entry.clear()
	var prev := time
	time = t
	_ctx.mode = CineContext.Mode.SEEK
	_ctx.held_time = 0.0
	_evaluator.notify_seeked(_ctx)
	if _holding_end:
		# From here on a paused session, as one opened by seek().
		_holding_end = false
		_evaluator.notify_paused(_ctx, false)
	_eval(prev, t, CineContext.Mode.SEEK)


func seek_marker(marker_name: StringName) -> void:
	var m := sequence.find_marker(marker_name) if sequence else null
	if m != null:
		seek(m.time)


## Opens a gate (marker gate, loop gate or a hold_until_done section's hold_gate).
func open_gate(gate_name: StringName) -> void:
	if _ctx != null:
		_ctx.gates_open[gate_name] = true
	_waiting.erase(gate_name)


func is_waiting_at_gate() -> bool:
	return not _waiting.is_empty()


## Jumps to the end playback runs towards: opens every gate, fires the on_skip events ahead in time order,
## evaluates the end state once and finishes, whatever loops (DESIGN_RUNTIME 7.1). HOLD holds there.
func skip() -> void:
	if _ctx == null or sequence == null or _holding_end:
		return
	_course += 1
	was_skipped = true
	for m in _evaluator.gate_markers():
		_ctx.gates_open[m.name] = true
	for h in _evaluator.hold_sections():
		_ctx.gates_open[h[0].hold_gate] = true
	_waiting.clear()
	_loop_entry.clear()
	var end_t := _bound(_direction)
	for p in _evaluator.skip_events(time, end_t, _ctx):
		_ctx.fire(p[1], p[2])
	time = end_t
	_ctx.mode = CineContext.Mode.SKIP
	_evaluator.notify_seeked(_ctx)
	_eval(end_t, end_t, CineContext.Mode.SKIP)
	if _mode_at_end() == CineSequence.EndMode.HOLD:
		_hold_end()
	else:
		_end(false)


## Immediate stop for scene changes and cancelled flows: no events, restore, free spawnables,
## let go of the camera. Emits finished (was_aborted is true).
func abort() -> void:
	if _ctx == null:
		return
	was_aborted = true
	_end(true)


## Swaps in an edited sequence, keeping the current time, direction and hold (live link, editor).
func reload(new_sequence: CineSequence) -> void:
	if _ctx == null:
		sequence = new_sequence
		return
	var t := time
	var was_playing := _playing
	var was_paused := _paused
	var was_holding := _holding_end
	var sent := _finish_sent
	_end_silent()
	sequence = new_sequence
	if not _begin():
		return
	_playing = was_playing
	_paused = was_paused
	_finish_sent = sent
	if was_holding:
		_holding_end = true
		t = _bound(_direction)   # the edit may have moved the end
	time = t
	_evaluator.notify_seeked(_ctx)
	_eval(t, t, CineContext.Mode.SEEK)


## Takes in a new order of the sequence's bindings, tracks and folders without a new session: nothing
## is captured, spawned or resolved again (editor). The bindings, tracks and sections themselves must
## be the ones the session started with. Evaluate (seek) after it.
func reorder() -> void:
	if _ctx == null:
		return
	var ev := CineEvaluator.new(sequence)
	var old := {}
	for sc in _evaluator.scopes:
		old[sc.prefix] = sc
	for sc in ev.scopes:
		if old.has(sc.prefix):
			sc.pre = old[sc.prefix].pre
	ev.components = _evaluator.components
	ev.components.move_to(ev, _ctx)
	_evaluator = ev
	_ctx.evaluator = ev
	_order_spawned()


## Puts the folder nodes and spawned nodes among their siblings in the order a new session makes them
## in (2D nodes draw in it).
func _order_spawned() -> void:
	var nodes: Array = sequence.all_folders().map(func(f): return _ctx.folder_nodes.get(f))
	for b in sequence.all_bindings():
		nodes.append(_ctx.spawned.get(b.id))
	for sc in _evaluator.scopes:
		for b in sc.seq.all_bindings():
			if not sc.mapped.has(b.id):
				nodes.append(_ctx.spawned.get(CineEvaluator.scoped_id(sc, b.id)))
	var by_parent := {}
	for n in nodes:
		if is_instance_valid(n) and n.get_parent() != null:
			by_parent.get_or_add(n.get_parent(), []).append(n)
	for p: Node in by_parent:
		var list: Array = by_parent[p]
		for i in range(1, list.size()):
			if list[i].get_index() < list[i - 1].get_index():
				for n in list:
					p.move_child(n, -1)
				break


## Puts back every captured pre-animated value, whatever the track's completion mode. The editor
## preview calls this before the scene is saved (then seek() re-applies the preview).
func restore_all_captured() -> void:
	if _ctx == null:
		return
	_evaluator.components.restore()
	for i in range(_evaluator.entries.size() - 1, -1, -1):
		var e: Dictionary = _evaluator.entries[i]
		_evaluator.enter_scope(e, _ctx)
		_restore_entry(e, false)
		_evaluator.leave_scope(_ctx)


## Restores one entry's captured state (inside its scope). only_restore: tracks whose completion is
## RESTORE only.
func _restore_entry(e: Dictionary, only_restore: bool) -> void:
	var track: CineTrack = e.track
	if only_restore and track.completion != CineTrack.Completion.RESTORE:
		return
	if not _ctx.pre.has(track.id):
		return
	var target: Object = _ctx.track_target(e.track, e.binding)
	if target == null or (target is Node and not is_instance_valid(target)):
		return
	track.restore(target, _ctx.pre[track.id], _ctx)


## Advances the clock by dt seconds and evaluates. Called from _process; call it directly for
## fixed step playback (tests, recording). dt is positive in reverse too.
##
## The step is played in legs: up to the first gate or end on the way, then, where time jumps or turns
## there (a loop gate, LOOP, PINGPONG), on with what is left of dt.
func advance(dt: float) -> void:
	if _ctx == null or not _playing or _paused:
		return
	_ctx.wall += dt
	var left := dt
	var held := false
	var jumped := false   # the leg starts after a jump or a turn: the keys at its start count
	for jump in _MAX_JUMPS + 1:
		if jump == _MAX_JUMPS:
			left = 0.0
		var from := time
		var want := from + _direction * left * _rate() * _evaluator.time_scale_at(from)
		var stop := _next_stop(from, want)
		var to: float = stop.time
		var rest := 0.0
		if stop.kind in ["loop", "turn"] and want != from:
			rest = left * clampf(1.0 - (to - from) / (want - from), 0.0, 1.0)
		held = stop.kind == "gate"
		for g in stop.gates:
			_reach_gate(g, to, to)
		_ctx.dt = left - rest
		_ctx.holding = held
		if held:
			_ctx.held_time += left
		time = to
		if to != from or jumped or rest <= 0.0:
			var course := _course
			_eval(from - _direction * _EPS if jumped else from, to, CineContext.Mode.PLAY)
			if course != _course:
				_flush_gates()
				return
		_ctx.holding = false
		_track_gates()
		left = rest
		jumped = false
		if stop.kind == "loop":
			var m: CineMarker = stop.marker
			_reach_gate(m.name, m.loop_from, m.time)
			time = m.loop_from if _direction > 0 else m.time
			_evaluator.notify_seeked(_ctx)
			jumped = true
		elif stop.kind == "turn" and rest > 0.0:
			if not _next_pass():
				_flush_gates()
				return
			jumped = true
		if not jumped:
			break
	var before := _course
	_flush_gates()
	if before == _course and not held and not _turns_at_end():
		_check_end()


# --- internals ----------------------------------------------------------------------------------

## The time playback runs to in a direction: the end or start of the sequence, or of play_range.
func _bound(direction: int) -> float:
	if direction > 0:
		return sequence.length if _range_end < 0.0 else _range_end
	return maxf(_range_start, 0.0)


func _rate() -> float:
	if play_rate < 0.0 and not _rate_warned:
		_rate_warned = true
		push_warning("CinePlayer: a negative play_rate counts as 0, use play_reverse()")
	return maxf(play_rate, 0.0)


func _mode_at_end() -> int:
	if in_editor:
		return CineSequence.EndMode.FINISH
	return sequence.end_mode if end_mode == USE_SEQUENCE else end_mode


## LOOP or PINGPONG (over nothing there is nothing to repeat: it finishes).
func _turns_at_end() -> bool:
	return _ctx != null and _mode_at_end() in [CineSequence.EndMode.LOOP, CineSequence.EndMode.PINGPONG] \
			and _bound(1) - _bound(-1) > _EPS


## Where a leg from `from` towards `want` stops: {time, kind, gates: [names to wait at], marker}. kind: "gate"
## (time holds there), "loop" (a closed loop gate, marker), "turn" (the end, LOOP or PINGPONG) or "" (nothing
## in the way, or the end).
func _next_stop(from: float, want: float) -> Dictionary:
	var d := _direction
	var bound := _bound(d)
	var out := {"time": want, "kind": "", "gates": [], "marker": null}
	if (want - bound) * d >= -_EPS:
		out.time = bound
		if _turns_at_end():
			out.kind = "turn"
	if in_editor and not stop_at_gates:
		return out
	if from == want:
		# No time passes (dt or play_rate 0). Only a gate it is waiting at still holds.
		if not _waiting_here():
			return out
	for m: CineMarker in _evaluator.gate_markers():
		var loops := m.kind == CineMarker.Kind.LOOP_GATE and m.time - m.loop_from > _EPS
		var at := m.loop_from if loops and d < 0 else m.time
		if not _on_the_way(from, at, out, loops) or _ctx.is_gate_open(m.name) or not _evaluator.gate_live(m, _ctx):
			continue
		if loops:
			if _loop_entry.get(_loop_key(m), d) != d:
				continue   # out by the side it came in
			if _evaluator.gate_passes(m, _ctx):
				continue
			out.merge({"time": at, "kind": "loop", "gates": [], "marker": m}, true)
		elif not _leaves_gate(m.name, from, at) and not _evaluator.gate_passes(m, _ctx):
			_stop_at(out, at, m.name)
	for h in _evaluator.hold_sections():
		var gate: StringName = h[0].hold_gate
		var at: float = h[1] if d > 0 else h[3]
		if is_nan(at) or not _on_the_way(from, at, out, false) or _ctx.is_gate_open(gate) \
				or _leaves_gate(gate, from, at) or not _evaluator.hold_live(h, _ctx):
			continue
		_stop_at(out, at, gate)
	return out


## True when `at` is between from and the stop found so far. At the same time a gate that holds goes before
## a loop gate.
func _on_the_way(from: float, at: float, out: Dictionary, loops: bool) -> bool:
	if (at - from) * _direction < 0.0 or (at - float(out.time)) * _direction > 0.0:
		return false
	return not (loops and at == out.time and out.kind in ["gate", "loop"])


func _stop_at(out: Dictionary, at: float, gate_name: StringName) -> void:
	if out.kind != "gate" or out.time != at:
		out.merge({"time": at, "kind": "gate", "gates": [], "marker": null}, true)
	if not out.gates.has(gate_name):
		out.gates.append(gate_name)


## True when playback turned around while it waited at this gate: it goes back the way it came.
func _leaves_gate(gate_name: StringName, from: float, at: float) -> bool:
	var w: Dictionary = _waiting.get(gate_name, {})
	return not w.is_empty() and from == at and w.a == at and w.dir != _direction


## True when a plain gate or hold holds the current time.
func _waiting_here() -> bool:
	for w in _waiting.values():
		if w.a == w.b and w.a == time and w.dir == _direction:
			return true
	return false


static func _loop_key(m: CineMarker) -> String:
	return "%s@%.6f" % [m.name, m.time]


## After a move: forgets the gates time went away from, and notes by which side it came into the range of a
## loop gate.
func _track_gates() -> void:
	for n in _waiting.keys():
		var w: Dictionary = _waiting[n]
		if time < w.a - _EPS or time > w.b + _EPS:
			_waiting.erase(n)
	for m: CineMarker in _evaluator.gate_markers():
		if m.kind != CineMarker.Kind.LOOP_GATE:
			continue
		var key := _loop_key(m)
		if time < m.loop_from - _EPS or time > m.time + _EPS:
			_loop_entry.erase(key)
		elif not _loop_entry.has(key):
			_loop_entry[key] = _direction


## LOOP, PINGPONG at an end: jumps to the other one or turns. False when a looped handler took over.
func _next_pass() -> bool:
	var loops := _mode_at_end() == CineSequence.EndMode.LOOP
	if not loops:
		_direction = -_direction
	if loops or _direction == _pass_direction:
		_ctx.gates_open.clear()
		_waiting.clear()
		_loop_entry.clear()
		var course := _course
		looped.emit()
		if course != _course:
			return false
	if loops:
		time = _bound(-_direction)
		_evaluator.notify_seeked(_ctx)
	return true


## FINISH, HOLD: ends the playback when time is at the end.
func _check_end() -> void:
	if not _playing or (time - _bound(_direction)) * _direction < -_EPS:
		return
	if _mode_at_end() == CineSequence.EndMode.HOLD:
		_hold_end()
	else:
		_end(false)


## Stops at the end with the session open: nothing is evaluated, sounds and haptics are still.
func _hold_end() -> void:
	_playing = false
	_paused = false
	_holding_end = true
	_course += 1
	_evaluator.notify_paused(_ctx, true)
	CineHaptics.stop(self, _haptic_state)
	_impulses.clear()
	_send_finished()


func _send_finished() -> void:
	if not _finish_sent:
		_finish_sent = true
		if _finish_deferred:
			finished.emit.call_deferred()
		else:
			finished.emit()


func _reach_gate(gate_name: StringName, a: float, b: float) -> void:
	if _waiting.has(gate_name):
		return
	_waiting[gate_name] = {"dir": _direction, "a": a, "b": b}
	# Emitted after this frame's evaluation, so handlers see the state at the gate.
	_gate_queue.append(gate_name)


func _flush_gates() -> void:
	while not _gate_queue.is_empty():
		gate_reached.emit(_gate_queue.pop_front())


func _eval(prev: float, t: float, mode: CineContext.Mode) -> void:
	_ctx.prev_time = prev
	_ctx.mode = mode
	_ctx.direction = _direction
	_update_origin()
	_ctx.camera_noise.clear()
	_ctx.camera_shake.clear()
	_ctx.camera_rig.clear()
	_ctx.simulate = simulate_damping
	_ctx.show_shake = not in_editor or editor_shake
	_ctx.aspect = _output_aspect()
	_ctx.haptic_weak = 0.0
	_ctx.haptic_strong = 0.0
	var ctx := _ctx
	_evaluator.evaluate(t, _ctx)
	if _ctx != ctx:
		return   # an event handler ended the session
	if _ctx.camera_out != null:
		_ctx.haptic_weak += _ctx.camera_out.haptic.x
		_ctx.haptic_strong += _ctx.camera_out.haptic.y
	_apply_impulses()
	_write_camera()
	if mode == CineContext.Mode.PLAY and _playing and not in_editor:
		CineHaptics.drive(self, clampf(_ctx.haptic_weak, 0.0, 1.0), clampf(_ctx.haptic_strong, 0.0, 1.0),
				_haptic_state, _ctx.wall)
	else:
		CineHaptics.stop(self, _haptic_state)
	if evaluated.get_connections().size() > 0:
		evaluated.emit(t, _ctx)


## Width / height of the picture the output camera renders to (16:9 when unknown).
## The editor preview uses the project's window size (the editor's own viewport is not the game's).
func _output_aspect() -> float:
	if in_editor:
		var w := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
		var h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
		return w / h if w > 0.0 and h > 0.0 else 16.0 / 9.0
	var vp: Viewport = null
	if output_camera != null and output_camera.is_inside_tree():
		vp = output_camera.get_viewport()
	elif is_inside_tree():
		vp = get_viewport()
	if vp != null:
		var sz := vp.get_visible_rect().size
		if sz.x > 0.0 and sz.y > 0.0:
			return sz.x / sz.y
	return 16.0 / 9.0


func _update_origin() -> void:
	var o: Variant = origin if origin != null else origin_node
	if o is Node3D:
		_ctx.origin = o.global_transform if o.is_inside_tree() else o.transform
	elif o is Transform3D:
		_ctx.origin = o
	else:
		_ctx.origin = Transform3D.IDENTITY


func _begin() -> bool:
	if sequence == null:
		push_error("CinePlayer: no sequence")
		return false
	sequence.migrate()
	sequence.ensure_ids()
	was_skipped = false
	was_aborted = false
	_finish_sent = false
	_holding_end = false
	_rate_warned = false
	_waiting.clear()
	_loop_entry.clear()
	_last_cut = &""
	_camera_taken = false
	_ctx = CineContext.new()
	_ctx.sequence = sequence
	_ctx.player = self
	_ctx.in_editor = in_editor
	_ctx.game_camera = game_camera
	_ctx.ray_fn = camera_ray
	_impulses.clear()
	CineImpulse.add_receiver(self)
	_update_origin()
	_evaluator = CineEvaluator.new(sequence)
	_ctx.evaluator = _evaluator
	_evaluator.components = CineComponents.new()
	if in_editor:
		_make_folder_nodes(sequence.folders, _spawn_base())
	var ok := true
	for b in sequence.bindings:
		if not _resolve(b, null):
			ok = false
	# Subsequences: the child bindings that are not mapped to a parent binding, under scoped ids.
	for sc in _evaluator.scopes:
		for b in sc.seq.bindings:
			if not _resolve(b, null, sc):
				ok = false
	if not ok:
		_free_spawned()
		_ctx = null
		return false
	# Pre-animated state, used by restore and as the blend base.
	for e in _evaluator.entries:
		var track: CineTrack = e.track
		_evaluator.enter_scope(e, _ctx)
		var target: Object = _ctx.track_target(e.track, e.binding)
		_ctx.current_binding = e.binding
		var st: Variant = track.capture(target, _ctx)
		if st != null:
			_ctx.pre[track.id] = st
		_evaluator.leave_scope(_ctx)
	_ctx.current_binding = &""
	_evaluator.components.find(_evaluator, _ctx)
	_evaluator.components.begin()
	var vp := get_viewport() if is_inside_tree() else null
	var cur: Camera3D = vp.get_camera_3d() if vp != null else null
	if cur != null and cur != output_camera:
		_ctx.game_camera_at_start = CineCameraState.from_camera(cur)
	elif output_camera != null:
		_ctx.game_camera_at_start = CineCameraState.from_camera(output_camera)
	return true


func _lookup_base() -> Node:
	if lookup_root != null:
		return lookup_root
	if owner != null:
		return owner
	if is_inside_tree():
		var cs := get_tree().current_scene
		if cs != null:
			return cs
	return get_parent()


## Resolves a binding (and its children) under its id: the scoped id in a subsequence. A child
## binding mapped to a parent binding (binding_map) takes the parent's node. empty_id: the Empty it is
## in (its node is parent_node): a spawn binding is spawned under that node.
func _resolve(b: CineBinding, parent_node: Node, scope: CineEvaluator.Scope = null, empty_id := &"") -> bool:
	if b == null:
		return true
	var id := CineEvaluator.scoped_id(scope, b.id)
	var mapped := scope != null and scope.mapped.has(b.id)
	var node: Node = _overrides.get(id)
	if mapped:
		node = _ctx.targets.get(id)
	elif node == null and b.kind == CineBinding.Kind.SPAWN:
		node = _spawn(b, id, parent_node if empty_id != &"" else null)
		if node != null and empty_id != &"":
			_ctx.nested[node] = true
			_ctx.nest_of[id] = empty_id
	elif node == null:
		if in_editor or not b.runtime_bound:
			node = _lookup(b, parent_node)
		if node == null and in_editor and b.preview_template != null:
			node = _spawn_stand_in(b, id)
	if node == null and b.required:
		push_error("CinePlayer: required binding '%s' did not resolve" % id)
		return false
	if node != null and not mapped:
		_ctx.targets[id] = node
		_make_adapter(b, node, id)
	var ok := true
	for c in b.children:
		if not _resolve(c, node, scope, id if b.is_empty_node() and node != null else &""):
			ok = false
	return ok


func _lookup(b: CineBinding, parent_node: Node) -> Node:
	var base := parent_node if parent_node != null else _lookup_base()
	if b.lookup.has("path") and base != null:
		return base.get_node_or_null(NodePath(str(b.lookup.path)))
	if b.lookup.has("unique") and base != null:
		return base.get_node_or_null(NodePath("%" + str(b.lookup.unique)))
	if b.lookup.has("group") and is_inside_tree():
		return get_tree().get_first_node_in_group(StringName(str(b.lookup.group)))
	return null


func _make_adapter(b: CineBinding, node: Node, id: StringName = &"") -> void:
	if b.adapter == &"":
		return
	var f := CineRegistry.adapter_factory(b.adapter)
	if not f.is_valid():
		push_warning("CinePlayer: adapter '%s' is not registered" % b.adapter)
		return
	_ctx.adapters[id if id != &"" else b.id] = f.call(node, _ctx)


func _instance_spawn(b: CineBinding) -> Node:
	if b.template != null:
		return b.template.instantiate()
	if b.spawn_type != "":
		var nt := CineRegistry.node_type(b.spawn_type)
		if nt == null:
			push_warning("CinePlayer: node type '%s' of binding '%s' is not registered" % [b.spawn_type, b.id])
			return null
		var made := nt.create()
		if made == null:
			push_error("CinePlayer: node type '%s' made no node" % b.spawn_type)
		return made
	if b.spawn_class == &"CineCamera":
		return CineCamera.new()
	if b.spawn_class != &"" and ClassDB.can_instantiate(b.spawn_class):
		return ClassDB.instantiate(b.spawn_class)
	return null


func _spawn_base() -> Node:
	return spawn_root if spawn_root != null else self


## Where a top level binding's instance goes: the node of its folder (editor preview), else the base.
func _spawn_parent(b: CineBinding) -> Node:
	for f in _ctx.folder_nodes:
		if f.items.has(b):
			return _ctx.folder_nodes[f]
	return _spawn_base()


## Editor preview: a plain Node for every outliner folder, nested as they are, so the Scene dock
## reads like the outliner. Nodes of the scene itself are not moved into them.
func _make_folder_nodes(list: Array, parent: Node) -> void:
	for f in list:
		if not f is CineFolder:
			continue
		var n := Node.new()
		var folder_name: String = f.name.validate_node_name()
		n.name = folder_name if folder_name != "" else "Folder"
		parent.add_child(n, true)
		_ctx.folder_nodes[f] = n
		_make_folder_nodes(f.folders, n)


## under: the node of the Empty it is in, null for a top level one.
func _spawn(b: CineBinding, id: StringName, under: Node = null) -> Node:
	var inst: Node = _prepared.get(id)
	_prepared.erase(id)
	if inst == null:
		inst = _instance_spawn(b)
	if inst == null:
		push_warning("CinePlayer: spawn binding '%s' has nothing to spawn" % b.id)
		return null
	inst.name = String(id).validate_node_name()
	var parent := under if under != null else _spawn_parent(b)
	_ctx.spawned[id] = inst
	_ctx.spawn_parents[id] = parent
	parent.add_child(inst)
	return inst


func _spawn_stand_in(b: CineBinding, id: StringName) -> Node:
	var inst := b.preview_template.instantiate()
	inst.name = (String(id) + "_preview").validate_node_name()
	var parent := _spawn_parent(b)
	_ctx.spawned[id] = inst
	_ctx.spawn_parents[id] = parent
	parent.add_child(inst)
	if inst is Node3D:
		inst.global_transform = _ctx.origin * b.preview_transform
	return inst


func _keep_spawned(binding_id: StringName) -> bool:
	var b := sequence.find_binding(binding_id)
	if b == null:
		return false
	var st := b.find_track("Spawn")
	return st != null and st.completion == CineTrack.Completion.KEEP and not was_aborted


func _free_spawned(finishing := false) -> void:
	if _ctx == null:
		return
	var kept := {}
	if finishing:
		for id in _ctx.spawned:
			if is_instance_valid(_ctx.spawned[id]) and _keep_spawned(id):
				kept[_ctx.spawned[id]] = id
	# A kept instance leaves an Empty or a folder node that goes away.
	for inst: Node in kept:
		var p := inst.get_parent()
		if p != null and p != _spawn_base() and p == _ctx.spawn_parents.get(kept[inst]) and not kept.has(p):
			inst.reparent(_spawn_base(), inst.is_inside_tree())
	for id in _ctx.spawned:
		if not is_instance_valid(_ctx.spawned[id]) or kept.has(_ctx.spawned[id]):
			continue   # checked before the typed variable: a freed node cannot be assigned to it
		var inst: Node = _ctx.spawned[id]
		if inst.get_parent() != null:
			inst.get_parent().remove_child(inst)
		inst.queue_free()
	_ctx.spawned.clear()
	for f in _ctx.folder_nodes:
		if is_instance_valid(_ctx.folder_nodes[f]):
			var n: Node = _ctx.folder_nodes[f]
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	_ctx.folder_nodes.clear()


func _restore_tracks() -> void:
	for i in range(_evaluator.entries.size() - 1, -1, -1):
		var e: Dictionary = _evaluator.entries[i]
		_evaluator.enter_scope(e, _ctx)
		_restore_entry(e, true)
		_evaluator.leave_scope(_ctx)


func _release_adapters() -> void:
	for id in _ctx.adapters:
		var a: Object = _ctx.adapters[id]
		if a != null and is_instance_valid(a) and a.has_method("cine_release"):
			a.cine_release()


## Ends the playback session. `forced`: stop / abort (spawnables always freed).
func _end(forced: bool) -> void:
	if _ctx == null or _ending:
		return
	_end_silent(not forced)
	_send_finished()


func _end_silent(finishing := false) -> void:
	_ending = true
	_course += 1
	_playing = false
	_paused = false
	_holding_end = false
	_evaluator.notify_ended(_ctx)
	_evaluator.components.restore()
	_restore_tracks()
	_evaluator.components.finish(not was_aborted)
	_ctx.free_bone_sockets()
	_release_adapters()
	_free_spawned(finishing)
	if time_scale_sink.is_valid() and not in_editor:
		time_scale_sink.call(1.0)
	CineHaptics.stop(self, _haptic_state)
	CineImpulse.remove_receiver(self)
	_impulses.clear()
	_release_camera()
	_ctx = null
	_ending = false


## CineImpulse delivers impulses here while this player has a session.
func receive_impulse(imp: Dictionary) -> void:
	if _ctx == null or _holding_end or imp.is_empty():
		return
	_impulses.append({"imp": imp, "at": _ctx.wall})


## Adds the live impulses to the camera result (scaled by shake_scale) and to the haptic level.
func _apply_impulses() -> void:
	if _impulses.is_empty():
		return
	var listener: Variant = null
	if _ctx.camera_out != null:
		listener = _ctx.camera_out.transform.origin
	elif output_camera != null and output_camera.is_inside_tree():
		listener = output_camera.global_position
	var o := CineShakeOffset.new()
	var keep: Array = []
	for e in _impulses:
		var imp: Dictionary = e.imp
		var elapsed: float = _ctx.wall - float(e.at)
		if elapsed > CineImpulse.length_of(imp):
			continue
		keep.append(e)
		if elapsed < 0.0:
			continue
		o.add(CineImpulse.offset_of(imp, elapsed, listener))
		var w := CineImpulse.weight_of(imp, elapsed, listener)
		var p: CineShakePattern = imp.pattern
		_ctx.haptic_weak += p.haptic_weak * w
		_ctx.haptic_strong += p.haptic_strong * w
	_impulses = keep
	if _ctx.camera_out != null and shake_scale > 0.0 and not o.is_zero():
		_ctx.camera_out = o.scaled(shake_scale).apply(_ctx.camera_out)


func _write_camera() -> void:
	if _ctx.camera_out == null:
		if _camera_taken:
			_release_camera()
		return
	if in_editor and output_camera == null:
		return
	if output_camera == null:
		if not is_inside_tree():
			return
		output_camera = Camera3D.new()
		output_camera.name = "CineOutputCamera"
		add_child(output_camera)
		_made_camera = true
	if not _camera_taken:
		_camera_taken = true
		var vp := output_camera.get_viewport()
		_prev_camera = vp.get_camera_3d() if vp != null else null
		if not in_editor and output_camera.is_inside_tree():
			output_camera.make_current()
	_ctx.camera_out.apply_to(output_camera)
	_apply_dof(_ctx.camera_out)
	if _ctx.camera_binding != _last_cut:
		_last_cut = _ctx.camera_binding
		cut.emit(_last_cut)


## Depth of field: the sink, else our own attributes on the output camera from the first frame
## with an aperture (a sequence without DOF leaves the camera's attributes alone).
func _apply_dof(st: CineCameraState) -> void:
	if dof_sink.is_valid():
		dof_sink.call(output_camera, st)
		return
	if not _dof_taken:
		if st.aperture <= 0.0:
			return
		_dof_taken = true
		_prev_attributes = output_camera.attributes
		if _prev_attributes is CameraAttributesPractical:
			_dof_attr = _prev_attributes.duplicate()
		else:
			_dof_attr = CameraAttributesPractical.new()
		output_camera.attributes = _dof_attr
	st.apply_dof(_dof_attr)


func _release_camera() -> void:
	if not _camera_taken:
		return
	_camera_taken = false
	if _dof_taken:
		_dof_taken = false
		if output_camera != null and is_instance_valid(output_camera) and output_camera.attributes == _dof_attr:
			output_camera.attributes = _prev_attributes
		_prev_attributes = null
		_dof_attr = null
	if _prev_camera != null and is_instance_valid(_prev_camera) and _prev_camera != output_camera \
			and _prev_camera.is_inside_tree() and not in_editor:
		_prev_camera.make_current()
	_prev_camera = null
	if _made_camera and output_camera != null:
		output_camera.queue_free()
		output_camera = null
		_made_camera = false
