extends Node3D
## The demo "game": spawns the hero at runtime, follows it with a game camera, and plays the
## demo cutscenes. Plays the role of a project that uses the plugin (it registers its tracks and
## binds the runtime hero), so nothing here is referenced by the plugin.
##
## Command line (after --):
##   --cutscene=<list>   comma separated, played in order: pickup_code (cutscene A, code
##                       version), pickup (A, sequence), duet (B, sequence), camera (C, camera
##                       rigs). Default pickup,duet,camera
##   --start=<x>,<z>     where the hero starts (default Staging.HERO_START)
##   --mode=play|skip|abort|change_scene   skip / abort the playing sequence, or change the scene,
##                       at frame --at=<n> (default 40)
##   --auto=<n>          frames before a dialogue line is closed by itself (default 45; 0 waits
##                       for ui_accept)
##   --quit              quit when done
##   --cine-record=<names>, --cine-out=<dir>   record with cine_tools when present (names are the
##                       cutscene names)

const Register := preload("res://demo/demo_register.gd")
const Staging := preload("res://demo/cutscenes/staging.gd")
const Sequences := preload("res://demo/cutscenes/sequences.gd")
const PickupCode := preload("res://demo/cutscenes/pickup_code.gd")
const CHARACTER := "res://demo/character/character.tscn"
const SEQUENCES := {
	"pickup": "res://demo/sequences/pickup.tres",
	"duet": "res://demo/sequences/duet.tres",
	"camera": "res://demo/sequences/camera.tres",
}
const _TOOLS := "res://addons/cine_tools/recorder/recorder.gd"

var hero: Node3D
var player: CinePlayer
var recorder: Node
@onready var game_camera: Camera3D = $GameCamera
@onready var cutscene_camera: Camera3D = $CutsceneCamera
@onready var item: Node3D = $Item
@onready var fade: ColorRect = $HUD/Fade
@onready var dialogue: Label = $HUD/Dialogue

var has_item := false
var frame := 0
var cutscenes: PackedStringArray = ["pickup", "duet", "camera"]
var start := Staging.HERO_START
var mode := "play"
var at_frame := 40
var auto_frames := 45
var quit_when_done := false
var _started := false
var _line_gate: StringName = &""
var _line_frame := -1


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cutscene="):
			cutscenes = a.substr(11).split(",", false)
		elif a.begins_with("--start="):
			var p := a.substr(8).split(",")
			start = Vector3(float(p[0]), 0.0, float(p[1]))
		elif a.begins_with("--mode="):
			mode = a.substr(7)
		elif a.begins_with("--at="):
			at_frame = int(a.substr(5))
		elif a.begins_with("--auto="):
			auto_frames = int(a.substr(7))
		elif a == "--quit":
			quit_when_done = true
	Register.register()
	# Live link: the editor's "Start in the Game" plays a demo cutscene by its file.
	CineLive.on_start = func(path: String):
		for k in SEQUENCES:
			if SEQUENCES[k] == path and not player.is_active():
				_play(k)
	# The hero is made by game code at runtime, as player characters usually are.
	hero = load(CHARACTER).instantiate()
	hero.name = "Hero"
	add_child(hero)
	hero.global_position = start
	hero.walk_done.connect(_on_walk_done)
	# Added after the hero, so it evaluates after the hero's own _process in a frame.
	player = CinePlayer.new()
	player.name = "CinePlayer"
	add_child(player)
	player.output_camera = cutscene_camera
	player.game_camera = game_camera_state
	player.bind(&"hero", hero)
	player.event.connect(_on_event)
	player.gate_reached.connect(_on_gate)
	_update_game_camera()
	game_camera.make_current()
	# Development only: the recorder is loaded when the add-on exists (never in an export).
	if OS.has_feature("editor") and ResourceLoader.exists(_TOOLS):
		recorder = load(_TOOLS).new()
		add_child(recorder)
		recorder.saved.connect(func(n, json, _ref): print("RECORDED %s %s" % [n, json]))


func _exit_tree() -> void:
	# Project callables and scripts left in static variables crash the engine at exit (4.5), however the
	# game ends: --quit, the window's close button. The player, a child, has left the tree already.
	CineLive.on_start = Callable()
	CineRegistry.clear()


func _process(_delta: float) -> void:
	_update_game_camera()
	frame += 1
	if not _started:
		_started = true
		_run()
	if _line_gate != &"" and _line_frame >= 0 and frame >= _line_frame:
		_close_line()
	if frame == at_frame and player.is_playing():
		match mode:
			"skip":
				print("SKIP at t=%.3f" % player.time)
				player.skip()
			"abort":
				print("ABORT at t=%.3f" % player.time)
				player.abort()
			"change_scene":
				print("CHANGE SCENE at t=%.3f" % player.time)
				_change_scene()


func _unhandled_input(event: InputEvent) -> void:
	if _line_gate != &"" and event.is_action_pressed("ui_accept"):
		_close_line()


# --- game side helpers (also used by the code cutscene) ---------------------------------------------

func game_camera_state() -> Dictionary:
	return {"transform": game_camera.global_transform, "fov": game_camera.fov}


func wait(seconds: float) -> Signal:
	return get_tree().create_timer(seconds).timeout


func mark(event_name: String) -> void:
	print("EVENT %s frame=%d" % [event_name, frame])
	if recorder != null:
		recorder.mark(event_name)


func give_item() -> void:
	has_item = true
	item.visible = false


func record_sources() -> Array:
	return [
		{name = "hero", target = hero, sampler = "character"},
		{name = "friend", target = $Friend, sampler = "character"},
		{name = "fade", target = fade, sampler = "property:color:a"},
		{name = "camera", sampler = "camera", target = func() -> Object:
			return get_viewport().get_camera_3d() if is_inside_tree() else null},
	]


func _update_game_camera() -> void:
	game_camera.global_transform = Staging.game_camera_xf(hero.global_position)
	game_camera.fov = Staging.GAME_CAM_FOV


# --- cutscenes ----------------------------------------------------------------------------------

func _run() -> void:
	for c in cutscenes:
		await _play(c)
		if not is_inside_tree() or is_queued_for_deletion() or player.was_aborted:
			break
	print("DONE frames=%d" % frame)
	if quit_when_done:
		get_tree().quit()


func _play(cutscene: String) -> void:
	print("START %s frame=%d hero=%s" % [cutscene, frame, hero.global_position])
	if cutscene == "pickup_code":
		if recorder != null:
			recorder.begin(cutscene, record_sources())
		await PickupCode.new().run(self)
		if recorder != null:
			recorder.end()
		_report(cutscene)
		return
	if not SEQUENCES.has(cutscene):
		push_error("demo: unknown cutscene '%s'" % cutscene)
		return
	player.sequence = load(SEQUENCES[cutscene])
	if recorder != null:
		recorder.record_player(player, cutscene, record_sources())
	await player.play()
	if not is_inside_tree():
		return
	if player.was_aborted:
		# Game code the cutscene started stops with it.
		hero.stop_walk()
	elif player.was_skipped and cutscene == "pickup":
		# The walk is game code: a skip ends it where it would have ended.
		hero.finish_walk()
		hero.global_position = Staging.ITEM_SPOT
	_line_gate = &""
	_report(cutscene)


func _report(cutscene: String) -> void:
	print("FINISHED %s frame=%d skipped=%s aborted=%s hero=%s item=%s fade=%.3f dialogue=%s" % [cutscene,
			frame, player.was_skipped, player.was_aborted, hero.global_position.snapped(Vector3.ONE * 0.001),
			has_item, fade.color.a, dialogue.visible])


func _on_event(event_name: StringName, _args: Array) -> void:
	print("EVENT %s frame=%d t=%.3f" % [event_name, frame, player.time])
	match event_name:
		&"walk":
			hero.walk_to(Staging.ITEM_SPOT)
		&"pickup":
			give_item()


func _on_walk_done() -> void:
	if player.is_active():
		player.open_gate(Sequences.WALK_GATE)


func _on_gate(gate_name: StringName) -> void:
	print("GATE %s frame=%d t=%.3f" % [gate_name, frame, player.time])
	if String(gate_name).begins_with("line"):
		_line_gate = gate_name
		_line_frame = frame + auto_frames if auto_frames > 0 else -1


func _close_line() -> void:
	player.open_gate(_line_gate)
	_line_gate = &""
	_line_frame = -1


func _change_scene() -> void:
	var tree := get_tree()
	var empty := PackedScene.new()
	var n := Node.new()
	n.name = "Empty"
	empty.pack(n)
	n.free()
	player.finished.connect(func() -> void:
		print("FINISHED on scene change: aborted=%s" % player.was_aborted), CONNECT_ONE_SHOT)
	if quit_when_done:
		tree.create_timer(0.1).timeout.connect(tree.quit)
	tree.change_scene_to_packed(empty)
