@tool
extends Node
## Take Recorder (docs/TOOLS.md 3). Samples named sources once per frame and writes a golden JSON
## plus a Reference sequence. Projects load it only when present (debug builds run from the
## editor binary), never by a static reference:
##
##   const _TOOLS := "res://addons/cine_tools/recorder/recorder.gd"
##   if OS.has_feature("editor") and ResourceLoader.exists(_TOOLS):
##       recorder = load(_TOOLS).new()
##       add_child(recorder)
##
## It records only when enabled: set enabled = true from code, or pass --cine-record=<names> on
## the command line (comma separated recording names, or * for all). Other command line options:
##   --cine-out=<dir>   output folder (default user://cine)
##
## Timing: a sample is taken at the start of every frame (SceneTree.process_frame), so frame k
## holds the state after k complete frames since begin(), tweens and timers included. end() takes
## one last sample at the moment it is called. Run with --fixed-fps <fps> so frames, not real
## time, drive the result (TOOLS 3.2). begin() also sets Engine.physics_jitter_fix to 0: with the
## default jitter fix the first frames of a --fixed-fps run get uneven steps (0.025, 0.033,
## 0.042 ...), deterministic but not k / fps.

const Recording := preload("res://addons/cine_tools/recorder/recording.gd")

## Emitted after end() wrote the files (paths are "" when files are off or failed).
signal saved(recording_name: String, json_path: String, ref_path: String)

var enabled := false
var out_dir := "user://cine"
## Write <out_dir>/<name>.golden.json on end().
var write_json := true
## Write <out_dir>/_ref/<name>.ref.tres on end().
var write_ref := true
## When true, frames are not sampled on process_frame: call step() yourself (golden/dump.gd).
var manual := false

## The recording in progress, or the last one after end().
var recording: RefCounted
var _sources: Array = []
var _active := false
var _frames_limit := -1
var _only: PackedStringArray = []
var _warned_step := false


func _init() -> void:
	name = "CineRecorder"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cine-record="):
			enabled = true
			_only = a.substr(14).split(",", false)
		elif a.begins_with("--cine-out="):
			out_dir = a.substr(11)
	# Even steps from the first frame on, also when begin() comes later than this node.
	if enabled:
		Engine.physics_jitter_fix = 0.0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not get_tree().process_frame.is_connected(_on_process_frame):
		get_tree().process_frame.connect(_on_process_frame)


func _exit_tree() -> void:
	if get_tree().process_frame.is_connected(_on_process_frame):
		get_tree().process_frame.disconnect(_on_process_frame)


func is_recording() -> bool:
	return _active


## True when a recording of this name would be taken (enabled and allowed by --cine-record).
func wants(recording_name: String) -> bool:
	if not enabled:
		return false
	return _only.is_empty() or _only.has("*") or _only.has(recording_name)


## Starts a recording. sources: Array of {name, target, sampler} (or [name, target, sampler]):
##   target   a Node / Object, or a Callable returning one (resolved every frame: "the current
##            camera" changes during a cutscene)
##   sampler  a sampler name registered with CineRegistry ("transform", "camera",
##            "property:<path>", project samplers), or a Callable(target) -> Dictionary
## opts: fps (default 30), frames (end automatically after that many samples).
## Returns false when not recording (disabled, filtered out, or bad sources).
func begin(recording_name: String, sources: Array, opts := {}) -> bool:
	if not wants(recording_name):
		return false
	if _active:
		end()
	var srcs := make_sources(sources)
	if srcs.is_empty():
		push_error("CineRecorder: no usable sources for '%s'" % recording_name)
		return false
	_sources = srcs
	recording = Recording.new(recording_name, int(opts.get("fps", 30)))
	for s in _sources:
		recording.add_source(s.name, s.sampler_name, _path_of(s.target))
	_frames_limit = int(opts.get("frames", -1))
	if not manual:
		Engine.physics_jitter_fix = 0.0
	_active = true
	_warned_step = false
	return true


## Records an event at the current frame (item given, flag saved...). Compared by the golden diff.
func mark(event_name: String) -> void:
	if _active:
		recording.mark(event_name)


## Takes the last sample, stops and writes the files. Returns the recording.
func end() -> RefCounted:
	if not _active:
		return null
	sample_into(recording, _sources)
	return _finish()


func _finish() -> RefCounted:
	_active = false
	var json_path := ""
	var ref_path := ""
	if write_json:
		json_path = out_dir.path_join(recording.name + ".golden.json")
		if recording.save_json(json_path) != OK:
			push_error("CineRecorder: could not write %s" % json_path)
			json_path = ""
	if write_ref:
		ref_path = out_dir.path_join("_ref").path_join(recording.name + ".ref.tres")
		DirAccess.make_dir_recursive_absolute(ref_path.get_base_dir())
		if ResourceSaver.save(recording.to_sequence(), ref_path) != OK:
			push_error("CineRecorder: could not write %s" % ref_path)
			ref_path = ""
	saved.emit(recording.name, json_path, ref_path)
	return recording


## Records a CinePlayer playback: begins now (call it right before play()), marks every event
## and every gate reached ("gate:<name>"), ends when the player finishes. The player finishes at its end
## during it, whatever its end mode (a loop would never end).
func record_player(player: CinePlayer, recording_name: String, sources: Array, opts := {}) -> bool:
	if not begin(recording_name, sources, opts):
		return false
	var on_event := func(event_name: StringName, _args: Array) -> void:
		mark(String(event_name))
	var on_gate := func(gate_name: StringName) -> void:
		mark("gate:" + String(gate_name))
	var end_mode := player.end_mode
	player.end_mode = CineSequence.EndMode.FINISH
	player.event.connect(on_event)
	player.gate_reached.connect(on_gate)
	player.finished.connect(func() -> void:
		player.end_mode = end_mode
		player.event.disconnect(on_event)
		player.gate_reached.disconnect(on_gate)
		end(), CONNECT_ONE_SHOT)
	return true


## Samples every source once (one frame).
func step() -> void:
	if not _active:
		return
	sample_into(recording, _sources)
	if _frames_limit > 0 and recording.frames >= _frames_limit:
		_finish()


func _on_process_frame() -> void:
	if manual or not _active:
		return
	step()


func _process(delta: float) -> void:
	if manual or not _active or _warned_step:
		return
	if absf(delta - 1.0 / recording.fps) > 1e-4:
		_warned_step = true
		push_warning("CineRecorder: frame step is %.4f s, not 1/%d s; run with --fixed-fps %d for a "
				% [delta, recording.fps, recording.fps] + "deterministic recording")


# --- shared with golden/dump.gd -----------------------------------------------------------------

## Normalizes a source list: [{name, target, sampler: Callable, sampler_name}]. Bad entries are
## reported and dropped.
static func make_sources(sources: Array) -> Array:
	var out: Array = []
	for s in sources:
		var n := ""
		var target: Variant = null
		var smp: Variant = null
		if s is Dictionary:
			n = str(s.get("name", ""))
			target = s.get("target")
			smp = s.get("sampler", "transform")
		elif s is Array and s.size() >= 3:
			n = str(s[0])
			target = s[1]
			smp = s[2]
		var fn := Callable()
		var smp_name := ""
		if smp is Callable:
			fn = smp
			smp_name = "custom"
		elif smp != null:
			smp_name = str(smp)
			fn = CineRegistry.sampler(StringName(smp_name))
		if n == "" or target == null or not fn.is_valid():
			push_error("CineRecorder: bad source %s (sampler '%s')" % [str(s), smp_name])
			continue
		out.append({"name": n, "target": target, "sampler": fn, "sampler_name": smp_name})
	return out


## Samples every source into rec as one frame.
static func sample_into(rec: RefCounted, sources: Array) -> void:
	for s in sources:
		var target: Variant = s.target
		if target is Callable:
			target = target.call()
		if target == null or (target is Object and not is_instance_valid(target)):
			continue
		var values: Variant = s.sampler.call(target)
		if values is Dictionary:
			rec.put(s.name, values)
	rec.end_frame()


## A source for the camera that renders the viewport of `node` (game camera, then the cutscene
## output camera, then the game camera again).
static func viewport_camera(source_name: String, node: Node) -> Dictionary:
	return {"name": source_name, "sampler": "camera",
			"target": func() -> Object:
				return node.get_viewport().get_camera_3d() if node.is_inside_tree() else null}


func _path_of(target: Variant) -> String:
	if not target is Node or not is_inside_tree():
		return ""
	var n: Node = target
	var cs := get_tree().current_scene
	if cs == null or not n.is_inside_tree() or not (cs == n or cs.is_ancestor_of(n)):
		return ""
	return String(cs.get_path_to(n))
