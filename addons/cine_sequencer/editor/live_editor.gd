@tool
extends EditorDebuggerPlugin
## Live link, editor side (TOOLS 5, stage 8): talks to runtime/cine_live.gd in the game the editor
## runs. Sends cine:reload / seek / play / pause / start, receives cine:state. The panel's Live
## toggle decides what is sent (panel.gd, "live link"). Editor only, no class_name.

signal state_received(data: Array)
signal sessions_changed

const LIVE_DIR := "user://cine_live/"


func _setup_session(session_id: int) -> void:
	var s := get_session(session_id)
	s.started.connect(func(): sessions_changed.emit())
	s.stopped.connect(func(): sessions_changed.emit())


func _has_capture(capture: String) -> bool:
	return capture == "cine"


func _capture(message: String, data: Array, _session_id: int) -> bool:
	if message == "cine:state":
		state_received.emit(data)
		return true
	return false


func is_connected_to_game() -> bool:
	for s in get_sessions():
		if s != null and s.is_active():
			return true
	return false


func send(message: String, data: Array) -> void:
	for s in get_sessions():
		if s != null and s.is_active():
			s.send_message(message, data)


## A copy of a sequence for the game: subsequences in it (Sub / Shot sections, takes) are copied in
## too, so the game sees the editor's unsaved edits of them as well. Saved to LIVE_DIR; returns the
## file ("" when it cannot be saved).
static func save_live_copy(seq: CineSequence) -> String:
	DirAccess.make_dir_recursive_absolute(LIVE_DIR)
	var copy := live_copy(seq)
	var name := seq.resource_path.get_file().get_basename() if seq.resource_path != "" else "sequence"
	var file := LIVE_DIR + name + ".tres"
	return file if ResourceSaver.save(copy, file) == OK else ""


static func live_copy(seq: CineSequence, depth := 0) -> CineSequence:
	var c: CineSequence = seq.duplicate(true)
	if depth > 8:
		return c
	for tr in c.master_tracks:
		if not tr is CineSubTrack:
			continue
		for s: CineSection in tr.sections:
			if s == null:
				continue
			var child: Variant = s.params.get("sequence")
			if child is CineSequence:
				s.params["sequence"] = live_copy(child, depth + 1)
			var takes: Array = s.params.get("takes", [])
			if not takes.is_empty():
				s.params["takes"] = takes.map(func(x): return live_copy(x, depth + 1) if x is CineSequence else x)
	return c
