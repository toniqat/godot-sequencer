class_name CineLive
extends RefCounted
## Live link, game side (TOOLS 5, stage 8). When the game runs from the editor (the debugger is
## connected), every CinePlayer attaches itself here and the editor's Sequencer can:
##   cine:reload [path, file]   play an edited copy (saved by the editor to user://cine_live/) in the
##                              players of the sequence at `path`, at their current time
##   cine:seek [path, t]        pause those players and show time t (events do not fire on a seek)
##   cine:play [path] / cine:pause [path]
##   cine:start [path]          ask the game to start that cutscene: on_start(path), the project's hook
## The game sends cine:state [path, time, playing, paused, waiting gates, unresolved binding ids]
## about ten times a second while a player is active.
## Nothing happens in an exported game or a game run without the editor's debugger.

## Project hook for cine:start: (path: String) -> void. Unset: the request is ignored.
static var on_start: Callable

static var _players: Array = []
static var _registered := false
static var _last_send := {}

const STATE_INTERVAL_MS := 100
const LIVE_DIR := "user://cine_live/"


static func attach(p: CinePlayer) -> void:
	if not EngineDebugger.is_active() or Engine.is_editor_hint():
		return
	if not _registered:
		EngineDebugger.register_message_capture("cine", _capture)
		_registered = true
	if not _players.has(p):
		_players.append(p)


static func detach(p: CinePlayer) -> void:
	_players.erase(p)
	_last_send.erase(p.get_instance_id())


## The sequence path a player plays for the editor: its file, or the file a live copy stands for.
static func path_of(p: CinePlayer) -> String:
	if p.sequence == null:
		return ""
	var sp := p.sequence.resource_path
	if sp == "" or sp.begins_with(LIVE_DIR):
		return str(p.get_meta(&"cine_live_path", sp))
	return sp


static func _targets(path: String) -> Array:
	return _players.filter(func(p): return is_instance_valid(p) and path_of(p) == path)


## Handles an editor message (message without the "cine:" prefix). Returns true when known.
static func _capture(message: String, data: Array) -> bool:
	var path := str(data[0]) if data.size() > 0 else ""
	match message:
		"reload":
			var file := str(data[1]) if data.size() > 1 else ""
			var seq := ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
			if seq == null:
				push_warning("CineLive: cannot load %s" % file)
				return true
			for p: CinePlayer in _targets(path):
				p.set_meta(&"cine_live_path", path)
				p.reload(seq)
		"seek":
			var t := float(data[1]) if data.size() > 1 else 0.0
			for p: CinePlayer in _targets(path):
				if p.is_active():
					p.pause()
					p.seek(t)
		"play":
			for p: CinePlayer in _targets(path):
				if p.is_active():
					p.resume()
		"pause":
			for p: CinePlayer in _targets(path):
				if p.is_active():
					p.pause()
		"start":
			if on_start.is_valid():
				on_start.call(path)
			else:
				push_warning("CineLive: no CineLive.on_start hook to start %s" % path)
		_:
			return false
	return true


## Called by an attached player every frame: sends its state at most every STATE_INTERVAL_MS.
static func tick(p: CinePlayer) -> void:
	if not _registered or not EngineDebugger.is_active():
		return
	var now := Time.get_ticks_msec()
	var key := p.get_instance_id()
	if now - int(_last_send.get(key, 0)) < STATE_INTERVAL_MS:
		return
	_last_send[key] = now
	EngineDebugger.send_message("cine:state", state_of(p))


static func state_of(p: CinePlayer) -> Array:
	var ctx := p.context()
	var unresolved: Array = []
	if ctx != null and p.sequence != null:
		for b in p.sequence.all_bindings():
			if b.kind == CineBinding.Kind.POSSESS and not ctx.targets.has(b.id):
				unresolved.append(String(b.id))
	return [path_of(p), p.time, p.is_playing(), p.is_paused(), p.is_waiting_at_gate(), unresolved]
