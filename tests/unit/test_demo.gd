extends "res://tests/test_base.gd"
## The demo project (ROADMAP stage 3): its tracks, adapter and registration, and the demo
## cutscenes: seek == play, dialogue holds, fade, the walk gate, skip, abort and scene change; the
## camera rigs of cutscene C (stage 5).

const Register := preload("res://demo/demo_register.gd")
const Rig := preload("res://demo/character/character_rig.gd")
const PoseTrack := preload("res://demo/tracks/animation_track.gd")
const Sequences := preload("res://demo/cutscenes/sequences.gd")
const Staging := preload("res://demo/cutscenes/staging.gd")
const DemoEase := preload("res://demo/demo_ease.gd")
const CHARACTER := "res://demo/character/character.tscn"
const DT := 1.0 / 30.0


## The nodes the demo sequences bind to, under a "World" node: Hero (bound at runtime), Friend,
## HUD/Fade, HUD/Dialogue. Returns {world, hero, friend, fade, dialogue}.
func _world() -> Dictionary:
	Register.register()
	var world := add_node(Node3D.new(), "World")
	var hero: Node3D = load(CHARACTER).instantiate()
	hero.name = "Hero"
	world.add_child(hero)
	hero.global_position = Staging.ITEM_SPOT
	var friend: Node3D = load(CHARACTER).instantiate()
	friend.name = "Friend"
	world.add_child(friend)
	friend.position = Staging.FRIEND_POS
	friend.rotation_degrees.y = Staging.FRIEND_YAW
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	world.add_child(hud)
	var fade := ColorRect.new()
	fade.name = "Fade"
	fade.color = Color(0, 0, 0, 0)
	hud.add_child(fade)
	var label := Label.new()
	label.name = "Dialogue"
	label.visible = false
	hud.add_child(label)
	world.add_child(Staging.make_rail())
	return {"world": world, "hero": hero, "friend": friend, "fade": fade, "dialogue": label}


func _player(w: Dictionary, seq: CineSequence) -> CinePlayer:
	var p := CinePlayer.new()
	p.sequence = seq
	p.lookup_root = w.world
	w.world.add_child(p)
	p.bind(&"hero", w.hero)
	return p


func _pose_close(a: Dictionary, b: Dictionary, eps: float, msg: String) -> void:
	var worst := 0.0
	for j in Rig.JOINTS:
		var qa: Quaternion = a[j]
		var qb: Quaternion = b[j]
		worst = maxf(worst, _angle_deg(qa, qb))
	checks += 1
	if worst > eps:
		failures.append("%s: poses differ by %.4f deg" % [msg, worst])


## Angle between two rotations in 64 bit math (acos of a 32 bit dot is ~0.05 deg noisy near 0).
static func _angle_deg(qa: Quaternion, qb: Quaternion) -> float:
	var sgn := -1.0 if qa.dot(qb) < 0.0 else 1.0
	var a := [float(qa.x), float(qa.y), float(qa.z), float(qa.w)]
	var b := [sgn * qb.x, sgn * qb.y, sgn * qb.z, sgn * qb.w]
	var diff := 0.0
	var sum := 0.0
	for i in 4:
		diff += (a[i] - b[i]) * (a[i] - b[i])
		sum += (a[i] + b[i]) * (a[i] + b[i])
	return rad_to_deg(4.0 * atan2(sqrt(diff), sqrt(sum)))


# --- tracks, adapter, registration ----------------------------------------------------------------

func test_pose_overlap_starts_from_half_blend() -> void:
	Register.register()
	var s := CineSection.make(0.0, 2.0)
	s.add_item({"t": 0.0, "value": "look_left", "blend": 0.4})
	s.add_item({"t": 0.2, "value": "crouch", "blend": 0.3})
	var base := Rig.pose("idle")
	var half := Rig.blend(base, Rig.pose("look_left"), DemoEase.smooth(0.5))
	_pose_close(PoseTrack.pose_in_section(s, 0.2, base), half, 1e-4, "at the second key")
	var want := Rig.blend(half, Rig.pose("crouch"), DemoEase.smooth(0.5))
	_pose_close(PoseTrack.pose_in_section(s, 0.35, base), want, 1e-4, "second blend from the half pose")
	_pose_close(PoseTrack.pose_in_section(s, 1.0, base), Rig.pose("crouch"), 1e-4, "settled")
	_pose_close(PoseTrack.pose_in_section(s, -0.1, base), base, 1e-6, "before the first key")


func test_pose_validate() -> void:
	Register.register()
	# "Pose" is the former name of the Animation track.
	var t := CineRegistry.create_track("Pose")
	eq(t.type, "Animation", "the former name gives the registered type")
	var s := CineSection.make(0.0, 1.0)
	s.add_item({"t": 0.0, "value": "idle"})
	s.add_item({"t": 0.5, "value": "moonwalk", "ease": "nope"})
	eq(t.validate(s, null).size(), 2, "unknown pose and ease")
	eq(t.section_label(s), "idle > moonwalk", "label")
	eq(t.key_properties(s, s.items[0]).size(), 3, "a key: pose, blend, ease")
	# A clip.
	var c := CineSection.make(0.0, 1.0)
	c.params["pose"] = "wave"
	eq(t.section_label(c), "wave", "clip label")
	eq(t.validate(c, null).size(), 0, "valid clip")
	c.params["pose"] = "moonwalk"
	c.ease_in_curve = "nope"
	eq(t.validate(c, null).size(), 2, "unknown pose and ease of a clip")
	eq(t.key_properties(c, null).map(func(p): return p.name), ["pose"], "a clip has its pose")
	eq(str(t.key_properties(null, {})), str(t.key_properties(null, null)), "a new key is a clip (a section)")
	# A track saved under the former name plays, and reads as Animation.
	var old := CineTrack.new()
	old.type = "Pose"
	ok(not old.is_missing(), "former type name still has its handler")
	eq(old.type_name(), "Animation", "type name")


func test_animation_clips_layer_top_wins() -> void:
	var w := _world()
	var b := CineBuilder.new(4.0, 30)
	var friend := b.possess(&"friend", {path = "Friend", adapter = &"character"})
	var th := b.track(friend, "Animation")
	# Sub track 0 (top): wave from 1 s with a 0.5 s blend in and a 0.5 s blend out to 3 s.
	th.section(1.0, 3.0, {pose = "wave", ease_in = 0.5, ease_out = 0.5})
	# Sub track 1 (below): crouch over the whole sequence.
	th.section(0.0, 4.0, {pose = "crouch", row = 1})
	var p := _player(w, b.build())
	p.seek(0.5)
	_pose_close(w.friend.rig.get_pose(), Rig.pose("crouch"), 1e-3, "only the lower sub track")
	p.seek(2.0)
	_pose_close(w.friend.rig.get_pose(), Rig.pose("wave"), 1e-3, "the top sub track wins")
	p.seek(1.25)
	_pose_close(w.friend.rig.get_pose(), Rig.blend(Rig.pose("crouch"), Rig.pose("wave"), 0.5), 1e-3,
			"blend in over the sub track below")
	p.seek(2.75)
	_pose_close(w.friend.rig.get_pose(), Rig.blend(Rig.pose("crouch"), Rig.pose("wave"), 0.5), 1e-3, "blend out")
	p.seek(3.5)
	_pose_close(w.friend.rig.get_pose(), Rig.pose("crouch"), 1e-3, "after the clip")
	p.abort()


func test_animation_seek_into_a_gap_shows_the_captured_pose() -> void:
	var w := _world()
	var before: Dictionary = w.friend.rig.get_pose()
	var b := CineBuilder.new(4.0, 30)
	var friend := b.possess(&"friend", {path = "Friend", adapter = &"character"})
	b.track(friend, "Animation").section(1.0, 2.0, {pose = "wave"})
	var p := _player(w, b.build())
	p.seek(1.5)
	_pose_close(w.friend.rig.get_pose(), Rig.pose("wave"), 1e-3, "in the clip")
	p.seek(0.2)
	_pose_close(w.friend.rig.get_pose(), before, 1e-3, "back before the clip: the pose from before")
	p.abort()


func test_animation_keys_to_clips_play_the_same() -> void:
	var w := _world()
	var b := CineBuilder.new(5.0, 30)
	var friend := b.possess(&"friend", {path = "Friend", adapter = &"character"})
	var th := b.track(friend, "Pose")
	th.section(0.5, 4.5) \
		.key(0.5, "wave", {blend = 0.4}) \
		.key(1.5, "talk", {blend = 0.3}) \
		.key(3.0, "shrug", {blend = 0.5, ease = "linear"})
	var seq := b.build()
	var start_pose: Dictionary = w.friend.rig.get_pose()
	var p := _player(w, seq)
	var times := [0.5, 0.7, 1.0, 1.5, 1.65, 2.5, 3.0, 3.25, 4.0, 4.5]
	var want: Array = []
	for t in times:
		p.seek(t)
		want.append(w.friend.rig.get_pose())
	p.abort()
	const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
	var ur := UndoRedo.new()
	var cmd := Commands.new(ur, seq)
	var clips: Array = cmd.convert_to_clips(th.track, th.track.sections[0])
	eq(clips.size(), 3, "one clip per key")
	eq(th.track.sections.size(), 3, "the section of keys is replaced")
	near(clips[0].end, 1.8, 1e-9, "a clip lasts until the next blend is over")
	near(clips[2].end, 4.5, 1e-9, "the last clip ends with the section")
	eq(clips[2].ease_in_curve, "linear", "ease of the key")
	w.friend.rig.set_pose(start_pose)   # the first run kept its last pose
	var p2 := _player(w, seq)
	for i in times.size():
		p2.seek(times[i])
		_pose_close(w.friend.rig.get_pose(), want[i], 1e-3, "clips == keys at %.2f" % times[i])
	p2.abort()
	ur.undo()
	eq(th.track.sections.size(), 1, "undo gives the keys back")
	ur.free()


func test_character_adapter_paths() -> void:
	var w := _world()
	var f := CineRegistry.adapter_factory(&"character")
	var ctx := CineContext.new()
	ok(f.call(w.hero, ctx) == w.hero.rig, "game: the rig the character script made")
	ctx.in_editor = true
	var ed: Object = f.call(w.hero, ctx)
	ok(ed != w.hero.rig and ed.has_method("set_pose"), "editor: a new rig, the node script is not called")
	var bare := add_node(Node3D.new(), "Bare")
	var torso := Node3D.new()
	torso.name = "Torso"
	bare.add_child(torso)
	ctx.in_editor = false
	var r: Object = f.call(bare, ctx)
	ok(r != null and r.joints.has(&"Torso"), "a node without the script still gets a rig")


func test_register_script_setting() -> void:
	eq(str(ProjectSettings.get_setting(CineRegistry.REGISTER_SETTING, "")), "res://demo/demo_register.gd",
			"project setting")
	CineRegistry.reset()
	ok(CineRegistry.load_project_registration(), "registration ran")
	for n in ["Animation", "Dialogue", "Fade"]:
		ok(CineRegistry.track_names().has(n), n + " registered")
	ok(CineRegistry.track_handler("Pose") != null, "the former name Pose still resolves")
	ok(CineRegistry.track_info("Animation").get("lanes", false), "Animation has sub tracks")
	ok(CineRegistry.has_ease("smooth"), "project ease registered")
	near(CineRegistry.apply_ease("smooth", 0.25), DemoEase.smooth(0.25), 1e-12, "same curve")


func test_builder_timer_seconds() -> void:
	near(CineBuilder.timer_seconds(0.7, 30, false), 0.7, 1e-9, "first await")
	near(CineBuilder.timer_seconds(0.8, 30, true), 25.0 / 30.0, 1e-9, "chained await: one frame more")
	near(CineBuilder.timer_seconds(0.35, 30, false), 10.0 / 30.0, 1e-9, "creation frame counts whole")
	var b := CineBuilder.new(5.0, 30)
	b.then_timer(0.4, false)
	near(b.then_timer(0.4), 25.0 / 30.0, 1e-9, "cursor")


func test_saved_sequences_reference_no_project_scripts() -> void:
	# D11: a sequence file stores project tracks as data, never the project's scripts.
	for path in ["res://demo/sequences/pickup.tres", "res://demo/sequences/duet.tres", "res://demo/sequences/camera.tres"]:
		var text := FileAccess.get_file_as_string(path)
		ok(text != "", path + " exists (demo/build_demo.gd)")
		ok(not text.contains("demo/tracks") and not text.contains("demo_register"), path + " has no project script")
		ok(text.contains("type = \"Animation\""), path + " has Animation tracks")
	# Cutscene C's shots are files of their own, referenced by the root (a shot can get takes).
	var cam_text := FileAccess.get_file_as_string("res://demo/sequences/camera.tres")
	for n in ["rail", "orbit", "two"]:
		var shot_path := "res://demo/sequences/camera_shot_%s.tres" % n
		ok(FileAccess.file_exists(shot_path), shot_path + " exists")
		ok(cam_text.contains(shot_path), "camera.tres references " + shot_path)
		ok(not FileAccess.get_file_as_string(shot_path).contains("demo/tracks"), shot_path + " has no project script")
	Register.register()
	var built := Sequences.build_pickup()
	var saved: CineSequence = load("res://demo/sequences/pickup.tres")
	near(saved.length, built.length, 1e-9, "saved pickup is the built one (rebuild with build_demo.gd)")
	eq(saved.find_marker(Sequences.WALK_GATE).time, built.find_marker(Sequences.WALK_GATE).time, "gate time")


# --- cutscenes ------------------------------------------------------------------------------------

## Plays seq in fixed steps, opening each gate as soon as it is reached. Returns
## [[time, friend pose, hero transform, fade, visible characters], ...] for every step.
func _play_states(w: Dictionary, seq: CineSequence) -> Array:
	var p := _player(w, seq)
	p.gate_reached.connect(func(g): p.open_gate(g))
	var out: Array = []
	p.play()
	var guard := 0
	while p.is_active() and guard < 2000:
		out.append([p.time, w.friend.rig.get_pose(), w.hero.global_transform, w.fade.color.a,
				w.dialogue.visible_characters if w.dialogue.visible else -2])
		p.advance(DT)
		guard += 1
	return out


func test_duet_seek_equals_play() -> void:
	var w := _world()
	var states := _play_states(w, Sequences.build_duet())
	ok(states.size() > 200, "played")
	for c in tree.root.get_children():
		tree.root.remove_child(c)
		c.free()
	w = _world()
	var p := _player(w, Sequences.build_duet())
	for i in [5, 30, 47, 70, 95, 150, 200, states.size() - 3]:
		var s: Array = states[i]
		p.seek(s[0])
		_pose_close(w.friend.rig.get_pose(), s[1], 1e-3, "friend pose at %.3f" % s[0])
		near_xf(w.hero.global_transform, s[2], 1e-4, "hero turn at %.3f" % s[0])
		near(w.fade.color.a, s[3], 1e-5, "fade at %.3f" % s[0])
		eq(w.dialogue.visible_characters if w.dialogue.visible else -2, s[4], "dialogue at %.3f" % s[0])
	p.abort()


## The friend's gaze component: only its values are keyed, it turns the head on top of the pose.
func test_duet_gaze_component() -> void:
	var w := _world()
	var gaze: Node = w.friend.get_node("Gaze")
	var head: Node3D = w.friend.find_child("Head", true, false)
	var p := _player(w, Sequences.build_duet())
	p.seek(5.5)
	var turned := head.quaternion
	near(gaze.yaw, 45.0, 1e-4, "keyed")
	near(_angle_deg(turned, Quaternion.IDENTITY), 45.0, 0.5, "the head is turned (the friend stands idle)")
	p.seek(5.5)
	near(_angle_deg(head.quaternion, turned), 0.0, 1e-3, "evaluated twice, turned once")
	p.seek(4.8)
	near(_angle_deg(head.quaternion, Quaternion.IDENTITY), 0.0, 1e-3, "no weight, no turn")
	p.stop()
	ok(gaze.is_processing(), "the component runs by itself again")
	# In the game, without a sequence, with a lag.
	w.friend.rig.set_pose(Rig.pose("idle"))
	gaze.weight = 1.0
	gaze.yaw = 30.0
	gaze.lag = 0.2
	for i in 60:
		gaze._process(DT)
	near(_angle_deg(head.quaternion, Quaternion.IDENTITY), 30.0, 0.1, "follows, does not add up")


func test_duet_dialogue_holds_and_restores() -> void:
	var w := _world()
	var p := _player(w, Sequences.build_duet())
	var gates: Array = []
	p.gate_reached.connect(func(g): gates.append(g))
	p.play()
	near(w.fade.color.a, 1.0, 1e-6, "starts covered")
	while p.time < 1.2 - 1e-6:
		p.advance(DT)
	ok(w.dialogue.visible, "line shown")
	eq(w.dialogue.text, "Friend: Found something?", "speaker and text")
	eq(w.dialogue.visible_characters, int(floor((p.time - 1.0) * 40.0)), "types on")
	near(w.fade.color.a, 0.0, 1e-6, "faded in")
	for i in 90:
		p.advance(DT)
	eq(gates, [&"line1"], "held at the first line")
	near(p.time, 3.0, 1e-6, "time stops at the line end")
	eq(w.dialogue.visible_characters, -1, "whole line while waiting")
	p.open_gate(&"line1")
	p.advance(DT)
	ok(p.time > 3.0, "goes on")
	ok(not w.dialogue.visible, "no line between the lines")
	var finished := [false]
	p.finished.connect(func(): finished[0] = true)
	for i in 400:
		if gates.size() == 2 and p.is_waiting_at_gate():
			p.open_gate(&"line2")
		p.advance(DT)
	eq(gates, [&"line1", &"line2"], "second line held too")
	ok(finished[0] and not p.was_skipped, "finished")
	near(w.fade.color.a, 0.0, 1e-6, "fade restored after the fade out")
	ok(not w.dialogue.visible, "dialogue restored")


func test_pickup_walk_gate_and_skip() -> void:
	var w := _world()
	w.hero.global_position = Staging.HERO_START
	var p := _player(w, Sequences.build_pickup())
	var events: Array = []
	p.event.connect(func(n, _a): events.append(n))
	p.play()
	var cams := p.get_children().filter(func(c): return c is CineCamera)
	eq(cams.size(), 1, "cut camera spawned")
	for i in 120:
		p.advance(DT)
	ok(p.is_waiting_at_gate(), "waits for the walk")
	eq(events, [&"walk"], "walk event at the gate")
	var gate := p.sequence.find_marker(Sequences.WALK_GATE)
	near(p.time, gate.time, 1e-9, "held at the gate")
	p.skip()
	eq(events, [&"walk", &"pickup"], "on_skip event fired")
	ok(p.was_skipped and not p.is_active(), "skipped and finished")
	ok(not is_instance_valid(cams[0]) or cams[0].is_queued_for_deletion(), "cut camera freed")
	ok(p.output_camera == null or not p.output_camera.current, "camera given back")


func test_pickup_after_walk_resumes() -> void:
	var w := _world()
	var p := _player(w, Sequences.build_pickup())
	var events: Array = []
	p.event.connect(func(n, _a): events.append(n))
	p.gate_reached.connect(func(g): p.open_gate(g))  # an instant walk
	p.play()
	for i in 300:
		p.advance(DT)
	eq(events, [&"walk", &"pickup"], "events in order")
	ok(not p.is_active() and not p.was_skipped, "played to the end")
	_pose_close(w.hero.rig.get_pose(), Rig.pose("idle"), 1e-3, "ends idle")


func test_scene_change_aborts_and_restores() -> void:
	for which in ["duet", "pickup"]:
		var w := _world()
		var p := _player(w, Sequences.build_duet() if which == "duet" else Sequences.build_pickup())
		var finished := [false]
		p.finished.connect(func(): finished[0] = true)
		p.play()
		for i in 45:
			p.advance(DT)
		# change_scene_to_*: the current scene leaves the tree, then is freed.
		var world: Node = w.world
		world.get_parent().remove_child(world)
		ok(finished[0] and p.was_aborted, "finished once, aborted")
		ok(not p.is_active(), "session closed")
		near(w.fade.color.a, 0.0, 1e-6, "fade restored")
		ok(not w.dialogue.visible, "dialogue restored")
		ok(p.get_children().filter(func(c): return c is CineCamera and not c.is_queued_for_deletion()).is_empty(),
				"spawned cameras freed")
		world.free()


func test_abort_keeps_game_state() -> void:
	var w := _world()
	var p := _player(w, Sequences.build_duet())
	p.play()
	for i in 45:
		p.advance(DT)
	p.abort()
	ok(p.was_aborted and not p.was_skipped, "aborted")
	near(w.fade.color.a, 0.0, 1e-6, "fade restored (RESTORE)")
	ok(not w.dialogue.visible, "dialogue restored (RESTORE)")


## ROADMAP stage 4: a clip moved through the editor commands is saved and changes the run.
## Also checks the hero turn of the duet acts on the node (Transform track on an adapter binding).
func test_editor_edit_reaches_the_run() -> void:
	const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
	const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
	var w := _world()
	var yaw0: float = w.hero.global_rotation_degrees.y
	var path := "user://cine_test/duet_edited.tres"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://cine_test"))
	var seq: CineSequence = ResourceLoader.load("res://demo/sequences/duet.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	var pose_tr: CineTrack = seq.find_binding(&"friend").find_track("Animation")
	var s: CineSection = pose_tr.sections[1]
	eq(s.params.get("pose"), "talk", "the second clip of the friend")
	var seq_t := s.start
	# Pose just after the clip's blend, before the edit.
	var p := _player(w, seq)
	p.seek(seq_t + 0.3)
	var before: Dictionary = w.friend.rig.get_pose() if w.friend.get("rig") else Rig.new(w.friend).get_pose()
	p.abort()
	# Move that clip 1 s later through the editor commands, save like the editor (authored).
	var ur := UndoRedo.new()
	var cmd := Commands.new(ur, seq)
	cmd.begin("Move sections")
	cmd.move_sections_live([s], 1.0)
	cmd.commit()
	seq.authored = true
	eq(ResourceSaver.save(seq, path), OK, "saved")
	ur.free()
	var again: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var p2 := _player(w, again)
	p2.seek(seq_t + 0.3)
	var after: Dictionary = w.friend.rig.get_pose() if w.friend.get("rig") else Rig.new(w.friend).get_pose()
	var worst := 0.0
	for j in Rig.JOINTS:
		worst = maxf(worst, _angle_deg(before[j], after[j]))
	ok(worst > 1.0, "moving the clip changes the pose at that time (%.2f deg)" % worst)
	near(again.find_binding(&"friend").find_track("Animation").sections[1].start, seq_t + 1.0, 1e-6, "saved clip time")
	p2.abort()
	# The duet turns the hero (its binding has the character adapter; completion KEEP).
	var want := Staging.yaw_to(Staging.ITEM_SPOT, Staging.FRIEND_POS)
	ok(absf(yaw0 - want) > 30.0, "hero starts facing elsewhere")
	near(wrapf(w.hero.global_rotation_degrees.y - want, -180.0, 180.0), 0.0, 1e-3, "hero turned to the friend by its Transform track")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- cutscene C: camera rigs ----------------------------------------------------------------------

func _camera_player(w: Dictionary) -> Array:
	var cam := Camera3D.new()
	w.world.add_child(cam)
	var p := _player(w, Sequences.build_camera())
	p.output_camera = cam
	return [p, cam]


static func _screen(xf: Transform3D, fov: float, aspect: float, at: Vector3) -> Vector2:
	var c := xf.affine_inverse() * at
	var ty := tan(deg_to_rad(fov) * 0.5)
	return Vector2(c.x / (-c.z * ty * aspect), c.y / (-c.z * ty))


func test_camera_cutscene_shots() -> void:
	var w := _world()
	var r := _camera_player(w)
	var p: CinePlayer = r[0]
	var cam: Camera3D = r[1]
	var rig := Rig.new(w.hero)
	p.seek(2.0)
	var aspect := p.context().aspect
	var head: Vector3 = rig.socket_position("head")
	var sp := _screen(cam.global_transform, cam.fov, aspect, head)
	ok(sp.distance_to(Vector2(0.18, 0.12)) < 0.08, "rail shot: head near its screen spot (noise aside) " + str(sp))
	ok(String(p.context().camera_binding).ends_with("/cam_rail"), "first shot (a Shot's scoped camera id)")
	p.seek(4.8)
	ok(String(p.context().camera_binding).ends_with("/cam_orbit"), "second shot")
	var chest: Vector3 = rig.socket_position("chest") + Vector3(0, 0.2, 0)   # the orbit's height
	near((chest - cam.global_position).normalized().dot(-cam.global_transform.basis.z), 1.0, 1e-3, "orbit looks at the chest")
	# The two shot blends in from the orbit shot (shots overlap): no jump at its start.
	p.seek(6.18)
	var before := cam.global_transform
	p.seek(6.22)
	ok(before.origin.distance_to(cam.global_position) < 0.15, "blend from the previous shot: no jump (%.3f m)" % before.origin.distance_to(cam.global_position))
	p.seek(8.0)
	ok(String(p.context().camera_binding).ends_with("/cam_two"), "two shot")
	var a := _screen(cam.global_transform, cam.fov, aspect, rig.socket_position("chest"))
	var f := _screen(cam.global_transform, cam.fov, aspect, Rig.new(w.friend).socket_position("chest"))
	ok(absf(a.x) < 0.9 and absf(f.x) < 0.9 and absf(a.y) < 0.9 and absf(f.y) < 0.9, "both in frame %s %s" % [a, f])
	ok(a.x < f.x, "hero on the left")
	p.abort()


func test_camera_cutscene_seek_equals_play() -> void:
	var w := _world()
	var r := _camera_player(w)
	var p: CinePlayer = r[0]
	var cam: Camera3D = r[1]
	var states: Array = []
	p.play()
	var guard := 0
	while p.is_active() and guard < 400:
		states.append([p.time, cam.global_transform, cam.fov])
		p.advance(DT)
		guard += 1
	ok(states.size() > 250, "played")
	for c in tree.root.get_children():
		tree.root.remove_child(c)
		c.free()
	w = _world()
	r = _camera_player(w)
	var q: CinePlayer = r[0]
	cam = r[1]
	# The two shot damps while playing (the actors stand still, so it changes nothing here); the
	# impulse at 7.0 fires only when played through, so skip its frames.
	for i in [3, 40, 90, 101, 130, 180, 190, 200, 240, 260]:
		var s: Array = states[i]
		q.seek(s[0])
		near_xf(cam.global_transform, s[1], 1e-3, "camera at %.3f" % s[0])
		near(cam.fov, s[2], 1e-3, "fov at %.3f" % s[0])
	q.abort()


func test_door_opens_and_plays_back() -> void:
	var world: Node3D = load("res://demo/world/door_world.tscn").instantiate()
	add_node(world, "DoorWorld")
	world.set_process(false)
	var p: CinePlayer = world.player
	p.set_process(false)
	p.sequence = Sequences.build_door()
	var pivot: Node3D = world.get_node("Pivot")
	world.use_door()
	for i in 30:
		p.advance(DT)
	ok(p.is_waiting_at_gate(), "locked: waits at the lock")
	near(pivot.rotation_degrees.y, 0.0, 1e-4, "still closed")
	world.toggle_lock()
	for i in 70:
		p.advance(DT)
	ok(p.is_holding_end(), "open, the session stays")
	near(pivot.rotation_degrees.y, 105.0, 1e-3, "swung open")
	world.use_door()
	for i in 20:
		p.advance(DT)
	world.use_door()
	ok(not p.is_reversed(), "turned around midway")
	world.use_door()
	for i in 70:
		p.advance(DT)
	ok(p.is_holding_end() and p.is_reversed(), "closed")
	near(pivot.rotation_degrees.y, 0.0, 1e-4, "back where it was")
	p.stop()
