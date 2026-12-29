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
##
## build_door(): no camera, a thing in the world (DESIGN_RUNTIME 7.3): a door that holds its end state and
## plays back to close, with a lock as a gate the flag "unlocked" lets it pass.
##
## build_camera(): cutscene C, the camera rigs (DESIGN_CAMERA 4): a rail shot that watches the
## hero's head with handheld noise, a hard cut to an orbit around the hero, an arc blend into a
## two shot that frames hero and friend wherever they stand, an impulse when the friend waves.

const Staging := preload("res://demo/cutscenes/staging.gd")
const AnimationTrack := preload("res://demo/tracks/animation_track.gd")
const CHARACTER := "res://demo/character/character.tscn"

const WALK_GATE := &"walked"
const DOOR_LOCK := &"lock"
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
	# "Let's find the door": the friend looks around. Only the values of its gaze component are keyed, the
	# component turns the head on top of the pose (DESIGN_RUNTIME 6.5).
	var gaze := b.possess(&"friend_gaze", {path = "Gaze", parent = friend, name = "Gaze"})
	b.property(gaze, "weight").key(5.0, 0.0, "smooth").key(5.5, 1.0).key(7.2, 1.0, "smooth").key(7.8, 0.0)
	b.property(gaze, "yaw").key(5.5, 45.0, "smooth").key(6.4, -40.0)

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


## Cutscene C as three shots (stage 7): the root holds the actors, their poses, the impulse and a Shot
## track; each shot is its own sequence (camera, rig tracks, one cut) with the actors mapped onto the
## root's bindings. The orbit shot runs 0.9 s past the third shot's start so the two shot can blend
## in from it (arc around where both look; a blend from the previous shot cannot freeze it with
## lock_prev, the orbit holds its last yaw instead). shots: [rail, orbit, two] from build_camera_shots()
## (the demo builder saves them to files first), empty = built here.
## The door of door_world.tscn: the handle turns, the lock (a gate), the door swings open, the light comes
## on. HOLD: play() opens it, play_reverse() closes it from wherever it is.
static func build_door() -> CineSequence:
	var b := CineBuilder.new(2.0, FPS)
	b.sequence.end_mode = CineSequence.EndMode.HOLD
	var turn := func(id: StringName, path: String, property: String, start: float, end: float, from: float, to: float) -> void:
		var tr := b.track(b.possess(id, {path = path}), "Property")
		tr.track.property = NodePath(property)
		var o := {pre = CineSection.Extrap.HOLD, post = CineSection.Extrap.HOLD}
		tr.section(start, end, o).channel_key(&"value", start, from, "in_out").channel_key(&"value", end, to)
	turn.call(&"handle", "Pivot/Handle", "rotation_degrees:z", 0.0, 0.3, 0.0, -40.0)
	turn.call(&"pivot", "Pivot", "rotation_degrees:y", 0.3, 1.6, 0.0, 105.0)
	turn.call(&"light", "RoomLight", "light_energy", 0.8, 2.0, 0.0, 3.0)
	b.marker(DOOR_LOCK, 0.3, CineMarker.Kind.GATE, 0.0, "unlocked")
	b.event(0.35, &"creak", {reverse = true})
	return b.build()


static func build_camera(shots: Array = []) -> CineSequence:
	if shots.is_empty():
		shots = build_camera_shots()
	var length := 9.0
	var b := CineBuilder.new(length, FPS)
	var hero := _hero(b)
	var friend := b.possess(&"friend", {path = "Friend", adapter = &"character", name = "Friend"})
	b.possess(&"rail", {path = "CameraRail", name = "CameraRail"})
	var actors := {"hero": "hero", "friend": "friend", "rail": "rail"}
	b.shot(0.0, 3.4, shots[0], {binding_map = actors})
	b.shot(3.4, 7.1, shots[1], {binding_map = actors})
	b.shot(6.2, length, shots[2], {binding_map = actors})
	_poses(b.track(hero, "Animation").track, length, [[0.8, "point", 0.4], [2.6, "idle", 0.4]])
	_poses(b.track(friend, "Animation").track, length, [[6.6, "wave", 0.4], [8.0, "idle", 0.4]])
	b.event(7.0, &"thud", {impulse = "impact_light", strength = 0.8})
	return b.build()


## The three shots of cutscene C: [rail, orbit, two]. Their actor bindings (hero, friend, rail) are
## placeholders the root maps onto its own.
static func build_camera_shots() -> Array:
	# Shot 1: ride the rail, keep the hero's head a little right of centre, handheld.
	var s1 := CineBuilder.new(3.4, FPS)
	var hero1 := s1.possess(&"hero", {name = "Hero"})
	var rail1 := s1.possess(&"rail", {name = "CameraRail"})
	var cam_rail := s1.spawn_camera(&"cam_rail", {fov = Staging.CAMERA_FOV})
	s1.rail(cam_rail, rail1, 0.0, 3.4).channel_key(&"position", 0.0, 0.0, "smooth") \
			.channel_key(&"position", 3.4, 1.0)
	s1.look_at(cam_rail, hero1, 0.0, 3.4, {socket = "head"}).channel_key(&"screen.x", 0.0, 0.18) \
			.channel_key(&"screen.y", 0.0, 0.12)
	s1.noise(cam_rail, 0.0, 3.4, "handheld_mild")
	s1.cut(0.0, cam_rail).from_game(0.6, "smooth")
	# Shot 2: a slow quarter turn around the hero's chest (held for the next shot's blend).
	var s2 := CineBuilder.new(3.7, FPS)
	var hero2 := s2.possess(&"hero", {name = "Hero"})
	var cam_orbit := s2.spawn_camera(&"cam_orbit", {fov = Staging.CAMERA_FOV})
	s2.orbit(cam_orbit, hero2, 0.0, 3.7, {socket = "chest"}).channel_key(&"yaw", 0.0, 200.0, "smooth") \
			.channel_key(&"yaw", 2.8, 290.0).channel_key(&"pitch", 0.0, 12.0) \
			.channel_key(&"distance", 0.0, 3.2).channel_key(&"height", 0.0, 0.2)
	s2.cut(0.0, cam_orbit)
	# The shot's own Time track (a child's play rate): a slow beat early in the turn, then double
	# speed to catch up, so the shot's clock is still 3.7 s and the yaw reaches 290 where the two
	# shot blends in, as without it.
	var slow := s2.track(null, "Time")
	slow.section(0.4, 1.2).channel_key(&"scale", 0.4, 0.5, "constant")
	slow.section(1.2, 2.8).channel_key(&"scale", 1.2, 2.0, "constant")
	# Shot 3: the two of them, square to the line between them, the hero on the left.
	var s3 := CineBuilder.new(2.8, FPS)
	var hero3 := s3.possess(&"hero", {name = "Hero"})
	var friend3 := s3.possess(&"friend", {name = "Friend"})
	var cam_two := s3.spawn_camera(&"cam_two", {fov = Staging.CAMERA_FOV})
	s3.framing(cam_two, [{binding = hero3, socket = "chest", radius = 0.45},
			{binding = friend3, socket = "chest", radius = 0.45}], 0.0, 2.8, {yaw_space = "line"}) \
			.channel_key(&"yaw", 0.0, 18.0).channel_key(&"pitch", 0.0, 8.0) \
			.channel_key(&"size", 0.0, 0.62).channel_key(&"screen.y", 0.0, 0.05) \
			.channel_key(&"damping", 0.0, 0.35)
	s3.cut(0.0, cam_two).blend_in(0.9, "smooth").arc(&"auto").blend_out(0.8, "smooth")
	return [s1.build(), s2.build(), s3.build()]
