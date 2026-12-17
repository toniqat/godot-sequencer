extends Node3D
## Test scene driver. Plays the standard sequence; command line (after --):
##   --mode=play|skip|seek   play through (gate opened after 30 frames), skip after 45 frames, or
##                           seek to 4.0 s and play from there
##   --dump=<path>           write per-frame values (determinism check)
##   --quit                  quit when the sequence finishes
##   --cine-record=<names>   record with cine_tools (when present): "standard" for --mode=play,
##                           "standard_skip" / "standard_seek" for the other modes
##   --cine-out=<dir>        recorder output folder (default user://cine)

const Fx := preload("res://tests/fixtures.gd")
const _TOOLS := "res://addons/cine_tools/recorder/recorder.gd"

@onready var player: CinePlayer = $CinePlayer

var mode := "play"
var dump_path := ""
var quit_on_end := false
var frame := 0
var gate_frame := -1
var lines: PackedStringArray = []
var recorder: Node


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			mode = a.substr(7)
		elif a.begins_with("--dump="):
			dump_path = a.substr(7)
		elif a == "--quit":
			quit_on_end = true
	print("CHECK runtime=%s editor=%s tools=%s" % [
		ResourceLoader.exists("res://addons/cine_sequencer/runtime/cine_player.gd"),
		ResourceLoader.exists("res://addons/cine_sequencer/editor/panel.gd"),
		ResourceLoader.exists("res://addons/cine_tools/README.md") or FileAccess.file_exists("res://addons/cine_tools/README.md")])
	player.event.connect(func(n, args): print("EVENT %s %s t=%.3f" % [n, args, player.time]))
	player.gate_reached.connect(func(g):
		print("GATE %s t=%.3f" % [g, player.time])
		gate_frame = frame + 30)
	player.cut.connect(func(id): print("CUT %s t=%.3f" % [id, player.time]))
	player.finished.connect(_on_finished)
	# Development only: the recorder is loaded when the add-on exists (never in an export).
	if OS.has_feature("editor") and ResourceLoader.exists(_TOOLS):
		recorder = load(_TOOLS).new()
		add_child(recorder)
		recorder.saved.connect(func(n, json, _ref): print("RECORDED %s %s" % [n, json]))
		var rec_name := "standard" if mode == "play" else "standard_" + mode
		recorder.record_player(player, rec_name, Fx.record_sources(self, self))
	if mode == "seek":
		player.seek(4.0)
		print("SEEK box1=%s" % $Box1.global_position)
		player.play(4.0)
	else:
		player.play()


func _process(_delta: float) -> void:
	frame += 1
	if gate_frame >= 0 and frame >= gate_frame:
		gate_frame = -1
		player.open_gate(&"wait")
	if mode == "skip" and frame == 45 and player.is_playing():
		print("SKIP at t=%.3f" % player.time)
		player.skip()
	if dump_path != "" and player.is_active():
		var cam := get_viewport().get_camera_3d()
		lines.append("%d %.6f %s %s %s" % [frame, player.time, $Box1.global_transform, $Box2.global_transform,
				cam.global_transform if cam else "-"])


func _on_finished() -> void:
	print("FINISHED mode=%s t=%.3f skipped=%s box1=%s energy=%.3f frames=%d" % [mode, player.time,
			player.was_skipped, $Box1.global_position, $Light.light_energy, frame])
	if dump_path != "":
		var f := FileAccess.open(dump_path, FileAccess.WRITE)
		f.store_string("\n".join(lines))
		f.close()
	if quit_on_end:
		get_tree().quit.call_deferred()
