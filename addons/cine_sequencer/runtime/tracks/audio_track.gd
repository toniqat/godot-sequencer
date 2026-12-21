@tool
class_name CineAudioTrack
extends CineTrack
## Sound clips (RUNTIME 3.5, stage 8). A clip is a section: params stream (AudioStream), bus
## (default "Master"); channel volume_db (dB, default 0). The section's ease in / out fades it (its
## weight scales the volume). The section local time is the position in the stream (clip_in = where
## the clip starts in the sound; rate = playback speed, so the pitch follows it, times ctx.speed:
## play_rate and the Time tracks). Clips on sub tracks (lanes) play together.
##
## Where it sounds: on a master track a plain AudioStreamPlayer the track makes under the
## CinePlayer; on a binding the bound node itself when it is an AudioStreamPlayer / 2D / 3D (first
## sub track), else a player the track adds under the node (3D / 2D after the node's kind).
## Only playback sounds: a seek or scrub stops the sounds, the next played frame starts them at
## the right place (and when they drift more than DRIFT seconds from it). Pause pauses them, the end
## of the session stops them and frees the players the track made. The editor preview plays them
## while playing.

const DRIFT := 0.15
const MADE := &"cine_audio_made"


func channels() -> Array:
	return [{"name": &"volume_db", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -80.0, "max": 24.0}]


func wants_adapter() -> bool:
	return false


func wants_target() -> bool:
	return false


func always_evaluate() -> bool:
	return true   # stops a clip when its section ends


func section_label(section: CineSection) -> String:
	var st: Variant = section.params.get("stream")
	if st is AudioStream and (st as AudioStream).resource_path != "":
		return (st as AudioStream).resource_path.get_file().get_basename()
	return "Audio" if st == null else "Sound"


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "stream", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "AudioStream"},
		{"name": "bus", "type": TYPE_STRING},
	]


func validate(section: CineSection, _ctx: CineContext) -> Array:
	if not section.params.get("stream") is AudioStream:
		return [{"level": "warning", "text": "Audio clip has no sound (stream)"}]
	return []


## The players of this track in a session: {lane: player node}.
func _players(ctx: CineContext) -> Dictionary:
	var key := "audio|%s|%s" % [id, ctx.current_binding]
	if not ctx.track_state.has(key):
		ctx.track_state[key] = {}
	return ctx.track_state[key]


static func is_audio_player(n: Object) -> bool:
	return n is AudioStreamPlayer or n is AudioStreamPlayer2D or n is AudioStreamPlayer3D


func _player_for(players: Dictionary, lane: int, target: Object, ctx: CineContext) -> Node:
	var p: Node = players.get(lane)
	if p != null and is_instance_valid(p):
		return p
	if lane == 0 and is_audio_player(target):
		p = target
	else:
		var parent: Node = target as Node if target is Node and is_instance_valid(target) else ctx.player
		if parent == null:
			return null
		if parent is Node3D and parent != ctx.player:
			p = AudioStreamPlayer3D.new()
		elif parent is Node2D:
			p = AudioStreamPlayer2D.new()
		else:
			p = AudioStreamPlayer.new()
		p.name = "_CineAudio"
		p.set_meta(MADE, true)
		parent.add_child(p)
	players[lane] = p
	return p


static func _stop(p: Node) -> void:
	if p != null and is_instance_valid(p) and p.playing:
		p.stop()


func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void:
	var players := _players(ctx)
	var by_lane := {}
	for a in active:
		var s: CineSection = a.section
		if not by_lane.has(s.row):
			by_lane[s.row] = a
	for lane in players:
		if not by_lane.has(lane):
			_stop(players[lane])
	var playing := ctx.mode == CineContext.Mode.PLAY and t > ctx.prev_time
	for lane in by_lane:
		var a: Dictionary = by_lane[lane]
		var s: CineSection = a.section
		var stream: Variant = s.params.get("stream")
		if not stream is AudioStream:
			continue
		if not playing and not players.has(lane):
			continue   # nothing to stop: do not make a player on a scrub
		var p := _player_for(players, lane, target, ctx)
		if p == null:
			continue
		# The channel's value as keyed; the ease weight fades on top of it.
		var full := {"section": s, "local_t": a.local_t, "weight": 1.0}
		p.volume_db = mix([full], &"volume_db", 0.0) + linear_to_db(maxf(float(a.weight), 1e-4))
		p.pitch_scale = maxf(absf(s.rate * ctx.speed), 0.01)
		p.bus = StringName(str(s.params.get("bus", "Master")))
		if not playing:
			_stop(p)
			continue
		var pos := float(a.local_t)
		var length := (stream as AudioStream).get_length()
		if pos < 0.0 or (length > 0.0 and pos >= length):
			_stop(p)
			continue
		if p.stream != stream:
			p.stream = stream
			p.play(pos)
		elif not p.playing:
			p.play(pos)
		elif absf(p.get_playback_position() - pos) > DRIFT * p.pitch_scale:
			p.play(pos)


func seeked(_target: Object, ctx: CineContext) -> void:
	for p in _players(ctx).values():
		_stop(p)


func paused(_target: Object, ctx: CineContext, on: bool) -> void:
	for p in _players(ctx).values():
		if p != null and is_instance_valid(p):
			p.stream_paused = on


func ended(_target: Object, ctx: CineContext) -> void:
	var players := _players(ctx)
	for p in players.values():
		if p == null or not is_instance_valid(p):
			continue
		_stop(p)
		if p.has_meta(MADE):
			p.queue_free()
	players.clear()
