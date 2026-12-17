@tool
extends RefCounted
## Fixed step dump of a CinePlayer playback, without running real frames (docs/TOOLS.md 4).
## Same sampling as the Take Recorder: frame 0 is the state right after play(), frame k the state
## after k steps of 1 / fps, and the last frame the state after the player finished.
## Used by regression tests; the scene run with --fixed-fps and the recorder gives the same data.
##
##   const Dump := preload("res://addons/cine_tools/golden/dump.gd")
##   var rec = Dump.dump_player(player, "standard", sources, {gate_delay = 30})
##   rec.save_json("res://tests/golden/standard.golden.json")

const Recorder := preload("res://addons/cine_tools/recorder/recorder.gd")


## Plays `player` from opts.from (default 0) in steps of 1 / opts.fps (default 30) until it ends.
## Gates: a gate reached during step n is opened right before step n + opts.gate_delay (default
## 30; 0 opens it before the next step). opts.max_frames (default 100000) stops a sequence that
## never ends (the player is aborted). Returns the recording (recorder/recording.gd), or null when
## the sources are unusable.
static func dump_player(player: CinePlayer, recording_name: String, sources: Array, opts := {}) -> RefCounted:
	var fps := int(opts.get("fps", 30))
	var gate_delay := int(opts.get("gate_delay", 30))
	var max_frames := int(opts.get("max_frames", 100000))
	var rec: Node = Recorder.new()
	rec.enabled = true
	rec.manual = true
	rec.write_json = false
	rec.write_ref = false
	if not rec.record_player(player, recording_name, sources, {fps = fps}):
		rec.free()
		return null
	# Captured by reference: lambdas copy plain locals.
	var st := {"step": 0, "gates": {}}
	var on_gate := func(gate_name: StringName) -> void:
		st.gates[gate_name] = st.step + maxi(gate_delay, 1)
	player.gate_reached.connect(on_gate)
	player.play(float(opts.get("from", 0.0)))
	var dt := 1.0 / float(fps)
	while player.is_active() and rec.is_recording():
		if st.step >= max_frames:
			push_error("dump_player: '%s' did not end within %d frames" % [recording_name, max_frames])
			player.abort()
			break
		rec.step()
		st.step += 1
		for g in st.gates.keys():
			if st.step >= st.gates[g]:
				st.gates.erase(g)
				player.open_gate(g)
		player.advance(dt)
	player.gate_reached.disconnect(on_gate)
	var out: RefCounted = rec.recording
	rec.free()
	return out
