extends "res://tests/test_base.gd"
## Stage 8 Audio and Animation Player tracks (RUNTIME 3.5).


static func _sound(seconds: float) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 8000
	w.stereo = false
	var data := PackedByteArray()
	data.resize(int(seconds * 8000) * 2)
	w.data = data
	return w


func _made(p: CinePlayer) -> AudioStreamPlayer:
	for c in p.get_children():
		if c is AudioStreamPlayer and c.has_meta(CineAudioTrack.MADE):
			return c
	return null


func test_master_audio_plays_seeks_pauses_ends() -> void:
	var b := CineBuilder.new(3.0, 30)
	var snd := _sound(4.0)
	b.audio(null, 0.5, 2.5, snd, {clip_in = 0.2, volume_db = -6.0, ease_in = 0.5})
	var seq := b.build()
	var p := make_player(seq)
	p.play()
	p.advance(0.25)
	ok(_made(p) == null, "nothing before the clip")
	p.advance(0.5)   # t = 0.75: 0.25 into the clip, ease in at half
	var ap := _made(p)
	ok(ap != null, "a player is made under the CinePlayer")
	ok(ap.playing, "playing")
	eq(ap.stream, snd, "the clip's sound")
	near(ap.get_playback_position(), 0.45, 0.1, "from clip_in + time into the clip")
	near(ap.volume_db, -6.0 + linear_to_db(0.5), 0.5, "volume and the ease in fade")
	p.pause()
	ok(ap.stream_paused, "pause pauses it")
	p.resume()
	ok(not ap.stream_paused, "resume")
	p.seek(1.5)
	ok(not ap.playing, "a seek stops it")
	p.resume()
	p.advance(0.1)
	ok(ap.playing, "the next played frame starts it again")
	near(ap.get_playback_position(), 1.3, 0.1, "at the right place")
	p.advance(1.0)   # t = 2.6: past the clip
	ok(not ap.playing, "stops after the clip")
	p.stop()
	ok(ap.is_queued_for_deletion(), "the made player is freed at the end")


func test_audio_on_a_bound_audio_player() -> void:
	var node := add_node(AudioStreamPlayer3D.new(), "Speaker") as AudioStreamPlayer3D
	var b := CineBuilder.new(2.0, 30)
	var sp := b.possess("speaker", {path = "Speaker"})
	b.audio(sp, 0.0, 1.0, _sound(1.0))
	var p := make_player(b.build())
	p.play()
	p.advance(0.2)
	ok(node.playing, "the bound player plays it")
	p.stop()
	ok(is_instance_valid(node) and not node.is_queued_for_deletion(), "a bound player is not freed")
	ok(not node.playing, "stopped at the end")


func _anim_rig() -> Array:
	var rig := add_node(Node3D.new(), "Rig") as Node3D
	var box := Node3D.new()
	box.name = "Box"
	rig.add_child(box)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	rig.add_child(ap)
	var anim := Animation.new()
	anim.length = 1.0
	var ti := anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(ti, NodePath("Box:position:x"))
	anim.track_insert_key(ti, 0.0, 0.0)
	anim.track_insert_key(ti, 1.0, 1.0)
	anim.value_track_set_update_mode(ti, Animation.UPDATE_CONTINUOUS)
	var lib := AnimationLibrary.new()
	lib.add_animation(&"move", anim)
	ap.add_animation_library(&"", lib)
	return [rig, box, ap]


func test_animation_player_track() -> void:
	var r := _anim_rig()
	var box: Node3D = r[1]
	var ap: AnimationPlayer = r[2]
	var mode_before := ap.callback_mode_process
	var b := CineBuilder.new(3.0, 30)
	var apb := b.possess("ap", {path = "Rig/AnimationPlayer"})
	b.anim_player(apb, 0.0, 2.0, &"move")
	b.anim_player(apb, 2.0, 3.0, &"move", {rate = 2.0})
	var p := make_player(b.build())
	p.seek(0.5)
	near(box.position.x, 0.5, 1e-3, "position in the animation")
	eq(ap.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "driven by the sequence")
	p.seek(1.5)
	near(box.position.x, 1.0, 1e-3, "a non looping animation holds its end")
	p.seek(2.25)
	near(box.position.x, 0.5, 1e-3, "rate 2")
	p.seek(0.25)
	near(box.position.x, 0.25, 1e-3, "back")
	p.play(0.0)
	p.advance(0.4)
	near(box.position.x, 0.4, 1e-3, "play equals seek")
	p.stop()
	eq(ap.callback_mode_process, mode_before, "its own processing comes back at the end")
	ok(not ap.is_playing(), "KEEP: paused on its last pose")
	near(box.position.x, 0.4, 1e-3, "the pose stays")
	var stray := CineAnimPlayerTrack.position_in(ap.get_animation(&"move"), 2.5)
	near(stray, 1.0, 1e-9, "held")
	ap.get_animation(&"move").loop_mode = Animation.LOOP_LINEAR
	near(CineAnimPlayerTrack.position_in(ap.get_animation(&"move"), 2.5), 0.5, 1e-9, "looped")


func test_track_checks() -> void:
	var s := CineSection.make(0, 1)
	eq(CineAudioTrack.new().validate(s, null).size(), 1, "audio without a sound")
	eq(CineAnimPlayerTrack.new().validate(s, null).size(), 1, "animation without a name")
	s.params["animation"] = &"move"
	eq(CineAnimPlayerTrack.new().section_label(s), "move", "label")
