@tool
extends RefCounted
## Editor preview (DESIGN_EDITOR 8): runs a CinePlayer on the edited scene, scrubs and plays it, and
## keeps preview values out of the scene file. The player captures every animated value when its
## session starts (CineTrack.capture), so restoring is CinePlayer.restore_all_captured(); this file
## decides when.
##
## The player is the scene's own CinePlayer when the sequence was opened from one (its origin and
## binding overrides apply), else a temporary "_CinePreview" child of the scene root without an
## owner in the scene file: it and everything it spawns is owned by the root only between saves (see
## "scene ownership" below), so it is never saved. Editor only, no class_name.

signal time_changed(t: float)
signal gate_reached(gate_name: StringName)

var player: CinePlayer
var sequence: CineSequence
var own_player := false
var lock_camera: Camera3D
## What the outliner's camera lock looks through for a rigged camera (its rig result), made on use.
var rig_view: Camera3D
## Rig damping while playing (the toolbar's Simulate).
var simulate_damping := false
## Stop playback at gates (off: gates open as soon as they are reached).
var stop_at_gates := false
var loop := false
## Editor playback range [a, b] in seconds; b < 0 = sequence end.
var range_a := 0.0
var range_b := -1.0

var _root: Node
var _signature := ""
var _time := 0.0
var _suspended := false
## Preview nodes owned by the scene root for now (see set_scene_owned).
var _marked: Array[Node] = []
var _scene_owned := true


func is_ready() -> bool:
	return player != null and is_instance_valid(player) and sequence != null


func time() -> float:
	return _time


## Opens a preview of seq on root. scene_player: the CinePlayer it was opened from, or null.
func open(seq: CineSequence, root: Node, scene_player: CinePlayer) -> void:
	close()
	sequence = seq
	_root = root
	if seq == null or root == null:
		return
	if scene_player != null and is_instance_valid(scene_player) and scene_player.sequence == seq:
		player = scene_player
		own_player = false
	else:
		player = CinePlayer.new()
		player.name = "_CinePreview"
		player.sequence = seq
		player.lookup_root = root
		own_player = true
		root.add_child(player)   # owned by the root only between saves (set_scene_owned)
	player.in_editor = true
	player.simulate_damping = simulate_damping
	if lock_camera == null or not is_instance_valid(lock_camera) or lock_camera.get_parent() != root:
		if lock_camera != null and is_instance_valid(lock_camera):
			lock_camera.queue_free()
		lock_camera = Camera3D.new()
		lock_camera.name = "_CineLockCamera"
		root.add_child(lock_camera)   # no owner: never saved
	player.output_camera = lock_camera
	if not player.gate_reached.is_connected(_on_gate):
		player.gate_reached.connect(_on_gate)
	if not player.finished.is_connected(_on_finished):
		player.finished.connect(_on_finished)
	if not player.evaluated.is_connected(_on_player_evaluated):
		player.evaluated.connect(_on_player_evaluated)
	_signature = signature(seq)
	_time = 0.0
	seek(0.0)


func close() -> void:
	if player != null and is_instance_valid(player):
		if player.gate_reached.is_connected(_on_gate):
			player.gate_reached.disconnect(_on_gate)
		if player.finished.is_connected(_on_finished):
			player.finished.disconnect(_on_finished)
		if player.evaluated.is_connected(_on_player_evaluated):
			player.evaluated.disconnect(_on_player_evaluated)
		player.restore_all_captured()
		player.abort()
		player.in_editor = false
	_release_marked()
	if player != null and is_instance_valid(player) and own_player:
		# Out of the scene now, not at the end of the frame: nothing may pack it meanwhile.
		if player.get_parent() != null:
			player.get_parent().remove_child(player)
		player.queue_free()
	player = null
	own_player = false


func set_simulate(on: bool) -> void:
	simulate_damping = on
	if is_ready():
		player.simulate_damping = on


## The rig view camera, made under the scene root (no owner: never saved) when first asked for.
func rig_view_camera() -> Camera3D:
	if _root == null or not is_instance_valid(_root):
		return null
	if rig_view == null or not is_instance_valid(rig_view) or rig_view.get_parent() != _root:
		if rig_view != null and is_instance_valid(rig_view):
			rig_view.queue_free()
		rig_view = Camera3D.new()
		rig_view.name = "_CineRigView"
		_root.add_child(rig_view)
	return rig_view


func shutdown() -> void:
	close()
	if lock_camera != null and is_instance_valid(lock_camera):
		lock_camera.queue_free()
	lock_camera = null
	if rig_view != null and is_instance_valid(rig_view):
		rig_view.queue_free()
	rig_view = null
	sequence = null


func root() -> Node:
	return _root


# --- time ----------------------------------------------------------------------------------------

func seek(t: float) -> void:
	if not is_ready() or _suspended:
		return
	_time = clampf(t, 0.0, sequence.length)
	if player.is_playing() and not player.is_paused():
		player.pause()
	player.seek(_time)
	time_changed.emit(_time)


func is_playing() -> bool:
	return is_ready() and player.is_playing() and not player.is_paused()


func play() -> void:
	if not is_ready():
		return
	var a := range_a
	var b := range_end()
	var from := _time if _time < b - 1e-6 and _time >= a else a
	if player.is_playing() and player.is_paused():
		player.resume()
		return
	# A fresh session so the pre-animated values are the scene's own.
	player.restore_all_captured()
	player.abort()
	player.play(from)
	_time = from


func pause() -> void:
	if is_ready() and player.is_playing():
		player.pause()


func toggle_play() -> void:
	if is_playing():
		pause()
	else:
		play()


func stop() -> void:
	if not is_ready():
		return
	player.restore_all_captured()
	player.abort()
	seek(range_a)


func range_end() -> float:
	if sequence == null:
		return 0.0
	return sequence.length if range_b < 0.0 else minf(range_b, sequence.length)


## Called every editor frame by the panel.
func process() -> void:
	if not is_ready():
		return
	if player.is_playing():
		if player.time >= range_end() - 1e-6 and range_b >= 0.0:
			if loop:
				player.seek(range_a)
				player.resume()
			else:
				player.pause()
		_time = player.time
		time_changed.emit(_time)


func _on_gate(gate_name: StringName) -> void:
	gate_reached.emit(gate_name)
	if not stop_at_gates and player != null:
		player.open_gate(gate_name)


func _on_finished() -> void:
	# Playback reached the end (or was stopped): the session ended and restored. Show the end frame
	# again, or loop.
	if player == null or not is_instance_valid(player):
		return
	var end_t := _time
	if loop and not player.was_aborted:
		_replay.call_deferred()
		return
	_reseek.call_deferred(end_t)


func _replay() -> void:
	if is_ready() and not player.is_active():
		player.play(range_a)


func _reseek(t: float) -> void:
	if is_ready() and not player.is_active():
		seek(t)


# --- edits and saving ------------------------------------------------------------------------------

## After an edit: re-evaluate, or start a new session when the structure changed (bindings, tracks,
## property paths: what the session resolved and captured at its start).
func refresh() -> void:
	if not is_ready() or _suspended:
		return
	var sig := signature(sequence)
	if sig != _signature:
		_signature = sig
		var was_playing := is_playing()
		player.restore_all_captured()
		player.abort()
		player.seek(_time)
		if was_playing:
			player.play(_time)
		return
	player.seek(_time)


## Puts back the values the preview changed (before a save, a game run, closing).
func restore() -> void:
	if is_ready() and player.is_active():
		player.restore_all_captured()


## Re-applies the preview after restore().
func reapply() -> void:
	if is_ready() and player.is_active() and not _suspended:
		player.seek(_time)


## Restores and stops evaluating until resume() (the scene tab changed, a dialog is open).
func suspend() -> void:
	restore()
	_suspended = true


func resume() -> void:
	_suspended = false
	reapply()


func is_suspended() -> bool:
	return _suspended


# --- scene ownership -------------------------------------------------------------------------------
# The Scene dock lists a node, and the 3D view picks it, only when the edited scene root owns it.
# So the temporary player, the spawnables and the stand-ins are owned by the root while the preview
# runs. An owned node is written to the scene file, so the owner is taken away before the scene is
# packed (set_scene_owned(false) from EditorPlugin._apply_changes) and given back after.

func set_scene_owned(on: bool) -> void:
	_scene_owned = on
	if on:
		_mark_owned()
		return
	for n in _marked:
		if is_instance_valid(n) and n.owner != null:
			n.owner = null


## True for the temporary player, a spawnable, a stand-in, the lock camera and their children.
func is_preview_node(node: Node) -> bool:
	if node == null:
		return false
	if node == lock_camera or (node == rig_view and rig_view != null):
		return true
	for n in _marked:
		if is_instance_valid(n) and (n == node or n.is_ancestor_of(node)):
			return true
	return false


func _on_player_evaluated(_t: float, _ctx: CineContext) -> void:
	# Every evaluation: a Spawn track takes its node out of the tree and puts it back, and a node
	# that leaves the tree loses its owner.
	_mark_owned()


func _mark_owned() -> void:
	if not _scene_owned or not is_ready() or _root == null or not is_instance_valid(_root):
		return
	if own_player:
		_own(player)
	var ctx := player.context()
	if ctx == null:
		return
	for id in ctx.spawned:
		_own(ctx.spawned[id])


func _own(n: Node) -> void:
	if n == null or not is_instance_valid(n) or not n.is_inside_tree() or not _root.is_ancestor_of(n):
		return
	if not _marked.has(n):
		_marked.append(n)
	if n.owner != _root:
		n.owner = _root


func _release_marked() -> void:
	for n in _marked:
		if is_instance_valid(n) and n.owner != null:
			n.owner = null
	_marked.clear()


## What a playback session depends on at its start.
static func signature(seq: CineSequence) -> String:
	if seq == null:
		return ""
	var parts: PackedStringArray = []
	for b in seq.all_bindings():
		parts.append("%s|%d|%s|%s|%s|%s|%s|%d|%s" % [b.id, b.kind, var_to_str(b.lookup),
				b.template.resource_path if b.template else "", b.spawn_class, b.adapter,
				b.preview_template.resource_path if b.preview_template else "", b.children.size(), b.enabled])
		for t in b.tracks:
			if t != null:
				parts.append(_track_sig(t))
	for t in seq.master_tracks:
		if t != null:
			parts.append(_track_sig(t))
	return "\n".join(parts)


static func _track_sig(t: CineTrack) -> String:
	var extra := ""
	if t is CinePropertyTrack:
		extra = "%s:%d" % [t.property, t.value_type]
	elif t is CineTransformTrack:
		extra = str(t.use_origin)
	# enabled: a track switched off gets its captured value back (a new session restores).
	return "  %s|%s|%s|%s|%s|%s" % [t.id, t.type_name(), extra, t.eval_in_editor, t.completion, t.enabled]


## The node (or stand-in) a binding resolved to in the preview.
func node_of(binding_id: StringName) -> Node:
	if not is_ready() or not player.is_active():
		return null
	var n := player.context().target(binding_id)
	return n if n != null and is_instance_valid(n) else null


## The binding id a node is bound to in the preview (&"" when none).
func binding_of_node(node: Object) -> StringName:
	if not is_ready() or not player.is_active() or node == null:
		return &""
	var ctx := player.context()
	for id in ctx.targets:
		if ctx.targets[id] == node:
			return id
	return &""


func context() -> CineContext:
	return player.context() if is_ready() else null
