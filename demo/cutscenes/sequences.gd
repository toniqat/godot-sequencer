@tool
extends RefCounted
## The demo sequences, built from code with CineBuilder (DESIGN_RUNTIME 8). build_demo.gd saves
## them to demo/sequences/; the unit tests build them in memory.
##
## build_pickup(): cutscene A ported from the code version (pickup_code.gd). Every await of the
## code becomes an absolute time; the walk, whose length depends on where the hero starts,
## becomes a gate: the sequence emits "walk" and holds at the gate "walked" until the game opens
## it when the hero arrives (DESIGN_RUNTIME 4.6).
##
## Porting the timing exactly (the golden diff checks it, tests/run_golden.gd):
## - Each `await create_timer(d).timeout` becomes CineBuilder.timer_seconds(): floor(d * fps)
##   frames, one more when the timer is created in another timer's timeout (an await chain).
## - Pose changes started in a timer callback are tweens: they start at that time. Each becomes
##   a clip of the Animation track whose ease in is the tween (_poses).
## - The walk is game code in the character's _process. A timer callback runs after every node's
##   _process of its frame, a sequence event inside CinePlayer._process, which comes after the
##   hero. So the event that starts the walk goes one frame after the time the code reached
##   (CALLBACK_FRAME), or the hero would set off one frame early.
##
## build_duet(): cutscene B, made with the builder from the start: one camera with a continuous
## dolly, poses on two characters, two dialogue lines that wait for the player, a fade in and out.

const Staging := preload("res://demo/cutscenes/staging.gd")
const AnimationTrack := preload("res://demo/tracks/animation_track.gd")
const CHARACTER := "res://demo/character/character.tscn"

const WALK_GATE := &"walked"
const FPS := 30
## A timer callback reacts one frame after a sequence event at the same time (see above).
const CALLBACK_FRAME := 1.0 / FPS


static func _hero(b: CineBuilder) -> CineBinding:
	# Created by the game at runtime: bound with CinePlayer.bind(&"hero", node). The editor
	# previews a stand-in instead.
	return b.possess(&"hero", {adapter = &"character", required = true, name = "Hero",
			preview = load(CHARACTER), preview_transform = Transform3D(Basis(), Staging.HERO_START)})


## A chain of pose clips on one sub track of an Animation track, until `end`.
## poses: [[time, pose name, blend seconds], ...] in time order.
static func _poses(track: CineTrack, end: float, poses: Array) -> void:
	var keys: Array = []
	for p in poses:
		keys.append({"t": p[0], "value": p[1], "blend": p[2]})
	for clip in AnimationTrack.make_clips(keys, end):
		track.add_section(clip)


static func build_pickup() -> CineSequence:
	# The await chain of pickup_code.gd, as times.
	var t_look_right := CineBuilder.timer_seconds(0.7, FPS, false)
	var t_idle := t_look_right + CineBuilder.timer_seconds(0.8, FPS, true)
	var t_walk := t_idle + CineBuilder.timer_seconds(0.4, FPS, true)
	var t_gate := t_walk + CALLBACK_FRAME
	# The next timer is created when the walk ends, during the hero's _process: no chain lag.
	var t_pickup := t_gate + CineBuilder.timer_seconds(0.35, FPS, false)
	var t_rest := t_pickup + CineBuilder.timer_seconds(0.9, FPS, true)
	var length := t_rest + 0.8
	var b := CineBuilder.new(length, FPS)
	var hero := _hero(b)
	var cam := b.spawn_camera(&"cam_wide", {fov = Staging.PICKUP_CAM_FOV,
			transform = Staging.look(Staging.PICKUP_CAM_POS, Staging.PICKUP_CAM_LOOK)})

	var anim := b.track(hero, "Animation").track
	_poses(anim, t_walk - 0.05, [[0.0, "look_left", 0.3], [t_look_right, "look_right", 0.4],
			[t_idle, "idle", 0.3]])
	# Starts at the gate: while time holds there the clip has not started yet, so it does not
	# fight the walk cycle the character script writes meanwhile (DESIGN_RUNTIME 4.6).
	_poses(anim, length, [[t_gate, "crouch", 0.25], [t_pickup, "hold_up", 0.3], [t_rest, "idle", 0.4]])

	b.cut(0.0, cam).from_game(0.6, "smooth").blend_out(0.8, "smooth")
	b.event(t_gate, &"walk")
	b.marker(WALK_GATE, t_gate, CineMarker.Kind.GATE)
	b.event(t_pickup, &"pickup", {on_skip = true})
	return b.build()


static func build_duet() -> CineSequence:
	var length := 8.2
	var b := CineBuilder.new(length, FPS)
	var hero := _hero(b)
	var friend := b.possess(&"friend", {path = "Friend", adapter = &"character", name = "Friend"})
	var fade := b.possess(&"fade", {path = "HUD/Fade"})
	var dialogue := b.possess(&"dialogue", {path = "HUD/Dialogue"})
	var cam := b.spawn_camera(&"cam_dolly", {fov = Staging.DUET_CAM_FOV})

	b.transform(cam) \
		.xf_key(0.0, Staging.look(Staging.DUET_CAM_FROM, Staging.DUET_LOOK), "smooth") \
		.xf_key(length, Staging.look(Staging.DUET_CAM_TO, Staging.DUET_LOOK)) \
		.quat_interp()
	b.cut(0.0, cam)

	# The hero turns to the friend from wherever it faces (blend from the pose at play start).
	var turn := b.transform(hero)
	turn.rot_key(0.0, Vector3(0, Staging.yaw_to(Staging.ITEM_SPOT, Staging.FRIEND_POS), 0))
	turn.section.from_current = true
	turn.section.ease_in = 0.6
	turn.section.ease_in_curve = "smooth"

	_poses(b.track(friend, "Animation").track, length, [[0.6, "wave", 0.4], [1.4, "talk", 0.3],
			[3.6, "idle", 0.4], [5.6, "shrug", 0.4], [6.6, "idle", 0.5]])
	_poses(b.track(hero, "Animation").track, length, [[3.4, "hold_up", 0.35], [4.6, "point", 0.4],
			[6.2, "idle", 0.5]])

	var lines := b.track(dialogue, "Dialogue")
	lines.track.completion = CineTrack.Completion.RESTORE
	lines.section(1.0, 3.0, {hold_until_done = true, hold_gate = &"line1",
			speaker = "Friend", text = "Found something?"})
	lines.section(3.4, 5.4, {hold_until_done = true, hold_gate = &"line2",
			speaker = "Hero", text = "An old key. Let's find the door."})

	var f := b.track(fade, "Fade")
	f.track.completion = CineTrack.Completion.RESTORE
	f.section(0.0, length, {pre = CineSection.Extrap.HOLD, post = CineSection.Extrap.HOLD}) \
		.channel_key(&"alpha", 0.0, 1.0, "smooth") \
		.channel_key(&"alpha", 0.8, 0.0) \
		.channel_key(&"alpha", 7.4, 0.0, "smooth") \
		.channel_key(&"alpha", length, 1.0)

	b.event(5.4, &"hint", {on_skip = true})
	return b.build()
