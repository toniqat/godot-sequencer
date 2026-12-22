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
##
## Focus (stage 7, "edit in the parent's context"): while the panel edits a subsequence, the player
## still plays the root sequence and `focus` holds the Sub / Shot sections from the root down to the
## edited child. Times in and out (seek, time_changed) are then the child's (to_root / from_root),
## and node_of / binding_of_node / pre_of use the child's scoped binding ids and captured state.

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
## Condition flags of the preview (RUNTIME 4.9): name -> bool, toggled in View > Condition Flags.
## The player reads them through flag_fn (its own exported flags stay as saved in the scene).
var flags: Dictionary = {}
var loop := false
## Editor playback range [a, b] in seconds; b < 0 = sequence end.
var range_a := 0.0
var range_b := -1.0

var _root: Node
var _signature := ""
var _order := 0                    # order_sig() of the session
var _time := 0.0
var _suspended := false
## Preview nodes owned by the scene root for now (see set_scene_owned).
var _marked: Array[Node] = []
var _scene_owned := true
var _first_child: Node             # see open()
## Seconds new preview nodes wait before the scene root owns them (own_waiting()); 0: at once.
var own_delay := 0.0
var _own_wait := 0.0
var _own_ids := 0                  # hash of the nodes that were there at the last look


func is_ready() -> bool:
	return player != null and is_instance_valid(player) and sequence != null


## Current time in the focused sequence's time.
func time() -> float:
	return from_root(_time)


## Sub / Shot sections from the root down to the edited child ([] at the root).
var focus: Array = []


func set_focus(chain: Array) -> void:
	focus = chain.duplicate()
	if is_ready():
		time_changed.emit(from_root(_time))


## Root time of a time of the focused sequence (first pass of a loop, clamped into the sections).
func to_root(t: float) -> float:
	for i in range(focus.size() - 1, -1, -1):
		var s: CineSection = focus[i]
		var child := CineSubTrack.sequence_of(s)
		var c := child.time_warp().clock_of(t) if child != null else t
		var rate := s.rate if absf(s.rate) > 1e-9 else 1.0
		t = clampf(s.start + (c - s.clip_in) / rate, s.start, s.end)
	return t


## Time of the focused sequence at root time t (clamped into the sections).
func from_root(t: float) -> float:
	for s in focus:
		var child := CineSubTrack.sequence_of(s)
		if child == null:
			break
		t = CineSubTrack.child_time(s, child, s.local_time(clampf(t, s.start, s.end)))
	return t


## The evaluator scope of the focus, null at the root (or when the session has none for it).
func focus_scope() -> CineEvaluator.Scope:
	if focus.is_empty() or not is_ready() or not player.is_active():
		return null
	var ev := player.context().evaluator
	if ev == null:
		return null
	for sc in ev.scopes:
		var chain: Array = []
		var x: CineEvaluator.Scope = sc
		while x != null:
			chain.push_front(x.section)
			x = x.parent
		if chain == focus:
			return sc
	return null


## The value captured for a track at the session start (in the focused scope).
func pre_of(tr: CineTrack) -> Variant:
	var ctx := context()
	if ctx == null:
		return null
	var sc := focus_scope()
	return (sc.pre if sc != null else ctx.pre).get(tr.id)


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
	if player.get_child_count() == 0:
		# Takes child index 0 of the player (no owner: not listed, never saved). The spawned nodes are its
		# children, and Godot 4.7 breaks the Scene dock's Tree when a row is inserted at index 0 of a
		# parent that has rows (fixed in 4.8): "Index p_pos ... out of bounds", then a crash.
		_first_child = Node.new()
		_first_child.name = "_CineFirst"
		player.add_child(_first_child)
	player.in_editor = true
	player.simulate_damping = simulate_damping
	player.flag_fn = func(n: StringName) -> bool: return bool(flags.get(String(n), false))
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
	_order = order_sig(seq)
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
		player.flag_fn = Callable()
	_release_marked()
	if is_instance_valid(_first_child):
		_first_child.free()
	_first_child = null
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


## Sets a preview condition flag: a new session (the game reads flags when it starts playing),
## so what the flag turned off gets its captured value back.
func set_flag(flag_name: String, on: bool) -> void:
	if on:
		flags[flag_name] = true
	else:
		flags.erase(flag_name)
	if not is_ready():
		return
	var was_playing := is_playing()
	player.restore_all_captured()
	player.abort()
	player.seek(_time)
	if was_playing:
		player.play(_time)


## True when a section plays under the preview flags (its track's, row's and own conditions; the
## scopes above are not looked at).
func section_live(tr: CineTrack, s: CineSection) -> bool:
	var read := func(n: StringName) -> bool: return bool(flags.get(String(n), false))
	return CineCondition.holds(tr.condition, read) and CineCondition.holds(s.condition, read) \
			and CineCondition.holds(CineCondition.row_condition(tr, s.row), read)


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
	_time = clampf(to_root(t), 0.0, sequence.length)
	if player.is_playing() and not player.is_paused():
		player.pause()
	player.seek(_time)
	time_changed.emit(from_root(_time))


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
	seek(from_root(range_a))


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
		time_changed.emit(from_root(_time))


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
	_reseek.call_deferred(from_root(end_t))


func _replay() -> void:
	if is_ready() and not player.is_active():
		player.play(range_a)


func _reseek(t: float) -> void:
	if is_ready() and not player.is_active():
		seek(t)


# --- edits and saving ------------------------------------------------------------------------------

## After an edit: re-evaluate, or start a new session when the structure changed (bindings, tracks,
## property paths: what the session resolved and captured at its start). When only the order changed,
## the session goes on with the new order (no respawn, no hitch).
func refresh() -> void:
	if not is_ready() or _suspended:
		return
	var sig := signature(sequence)
	var order := order_sig(sequence)
	var moved := order != _order
	_order = order
	if sig != _signature:
		_signature = sig
		var was_playing := is_playing()
		player.restore_all_captured()
		player.abort()
		player.seek(_time)
		if was_playing:
			player.play(_time)
		time_changed.emit(from_root(_time))   # the focus scope is new
		return
	if moved:
		player.reorder()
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
		_own_ids = 0   # own_waiting() starts to wait
		_mark_owned(own_delay <= 0.0)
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
	_mark_owned(own_delay <= 0.0)


## Called every frame when own_delay is set: the root owns the preview nodes once they have been the
## same for own_delay seconds. Every new session frees and makes them again, and Godot 4.7's Scene dock
## can crash when rows are removed and added in quick succession (DESIGN_EDITOR 8.1).
func own_waiting(delta: float) -> void:
	if not _scene_owned or not is_ready() or player.context() == null:
		return
	var ids: Array = [player.get_instance_id()]
	var ctx := player.context()
	for n in ctx.folder_nodes.values() + ctx.spawned.values():
		if is_instance_valid(n) and n.is_inside_tree():
			ids.append(n.get_instance_id())
	var h := hash(ids)
	if h != _own_ids:
		_own_ids = h
		_own_wait = own_delay
	elif _own_wait > 0.0:
		# A long frame (the editor scans files) is not a pause: at least five frames.
		_own_wait -= minf(delta, own_delay * 0.2)
		if _own_wait <= 0.0:
			_mark_owned()


## Notes the preview nodes, and with own gives them to the scene root.
func _mark_owned(own := true) -> void:
	if not _scene_owned or not is_ready() or _root == null or not is_instance_valid(_root):
		return
	var nodes: Array = [player] if own_player else []
	var ctx := player.context()
	if ctx != null:
		nodes += ctx.folder_nodes.values() + ctx.spawned.values()
	var parents := {}
	for n in nodes:
		if _own(n, own):
			parents[n.get_parent()] = true
	# The Scene dock does not notice a new owner. It looks at the children again for this signal.
	for p: Node in parents:
		p.child_order_changed.emit()


## True when the node got its owner now. n: untyped, a node the user deleted may be freed already.
func _own(n: Variant, own: bool) -> bool:
	if not is_instance_valid(n) or not n.is_inside_tree() or not _root.is_ancestor_of(n):
		return false
	if not _marked.has(n):
		_marked.append(n)
	if not own or n.owner == _root:
		return false
	n.owner = _root
	return true


func _release_marked() -> void:
	for n in _marked:
		if is_instance_valid(n) and n.owner != null:
			n.owner = null
	_marked.clear()


## True when the temporary player was taken out of the scene from outside (deleted in the Scene dock):
## the preview must be opened again.
func lost_player() -> bool:
	return own_player and is_instance_valid(_root) and _root.is_inside_tree() \
			and (not is_instance_valid(player) or not player.is_inside_tree())


## The order of the bindings, tracks and folders (what is in them too), and of the children's: what
## signature() leaves out, CinePlayer.reorder() takes it in.
static func order_sig(seq: CineSequence, depth := 0) -> int:
	if seq == null:
		return 0
	var ids: Array = []
	for b in seq.all_bindings():
		ids.append(b.id)
		for t in b.tracks:
			if t != null:
				ids.append(t.id)
	for t in seq.master_tracks:
		if t != null:
			ids.append(t.id)
	for f in seq.all_folders():
		ids.append(f.get_instance_id())
		for x in f.items:
			ids.append(x.get_instance_id() if x != null else 0)
	if depth < 8:
		for t in CineSubTrack.sub_tracks_of(seq):
			for s in t.sections:
				ids.append(order_sig(CineSubTrack.sequence_of(s), depth + 1))
	return hash(ids)


## What a playback session depends on at its start, whatever the order (order_sig()).
static func signature(seq: CineSequence, depth := 0) -> String:
	if seq == null:
		return ""
	var parts: PackedStringArray = []
	var above := seq.folder_chains()
	# In an enabled folder: what goes into a switched off one gets its captured value back.
	var folder_on := func(x: Resource) -> bool: return above.get(x, []).all(func(f): return f.enabled)
	for b in seq.all_bindings():
		var part := "%s|%d|%s|%s|%s|%s|%s|%s|%s|%s|%s" % [b.id, b.kind, var_to_str(b.lookup),
				b.template.resource_path if b.template else "", b.spawn_class, b.spawn_type, b.adapter,
				b.preview_template.resource_path if b.preview_template else "",
				_sorted(b.children.map(func(c): return String(c.id) if c != null else "")), b.enabled,
				folder_on.call(b)]
		var tracks: PackedStringArray = []
		for t in b.tracks:
			if t != null:
				tracks.append(_track_sig(t))
		tracks.sort()
		parts.append(part + "\n" + "\n".join(tracks))
	for t in seq.master_tracks:
		if t != null:
			parts.append("%s|%s" % [_track_sig(t), folder_on.call(t)])
	# Folders: which are off, the names of their nodes, and what is under those: the spawned nodes and
	# stand-ins in them, their folders.
	for f in seq.all_folders():
		parts.append("fold %d|%s|%s|%s|%s" % [f.get_instance_id(), f.name, f.enabled,
				_sorted(f.items.filter(func(x): return x is CineBinding and (x.kind == CineBinding.Kind.SPAWN
						or x.preview_template != null)).map(func(x): return x.get_instance_id())),
				_sorted(f.folders.map(func(x): return x.get_instance_id() if x != null else 0))])
	if depth < 8:
		# A child's structure, which take plays, its binding map: the session resolved them (Sub
		# tracks on bindings too).
		for t in CineSubTrack.sub_tracks_of(seq):
			for i in t.sections.size():
				var s: CineSection = t.sections[i]
				var child := CineSubTrack.sequence_of(s)
				# The child's first binding too: it plays on the binding a Sub track is on.
				var first := CineSubTrack.template_binding(child) if child != null else null
				parts.append("    sub %s@%d %d|%s|%s|%s\n%s" % [t.id, i, child.get_instance_id() if child != null else 0,
						var_to_str(s.params.get("binding_map", {})), s.params.get("take_index", 0),
						first.id if first != null else &"", signature(child, depth + 1)])
	parts.sort()
	return "\n".join(parts)


static func _sorted(a: Array) -> Array:
	a.sort()
	return a


static func _track_sig(t: CineTrack) -> String:
	var extra := ""
	if t is CinePropertyTrack:
		extra = "%s:%d" % [t.property, t.value_type]
	elif t is CineTransformTrack:
		extra = str(t.use_origin)
	# enabled: a track switched off gets its captured value back (a new session restores); the
	# same for conditions.
	var conds := var_to_str(t.condition) + var_to_str(t.row_conditions)
	for s in t.sections:
		if s != null and not s.condition.is_empty():
			conds += var_to_str(s.condition)
	return "  %s|%s|%s|%s|%s|%s|%s" % [t.id, t.type_name(), extra, t.eval_in_editor, t.completion, t.enabled,
			conds.hash()]


## The node (or stand-in) a binding resolved to in the preview.
func node_of(binding_id: StringName) -> Node:
	if not is_ready() or not player.is_active():
		return null
	var sc := focus_scope()
	var id: StringName = sc.id_map.get(binding_id, binding_id) if sc != null else binding_id
	var n: Variant = player.context().targets.get(id)
	return n if is_instance_valid(n) else null


## The binding id a node is bound to in the preview (&"" when none).
func binding_of_node(node: Object) -> StringName:
	if not is_ready() or not player.is_active() or node == null:
		return &""
	var ctx := player.context()
	var sc := focus_scope()
	for id in ctx.targets:
		if ctx.targets[id] == node:
			if sc == null:
				return id
			for k in sc.id_map:
				if sc.id_map[k] == id:
					return k
	return &""


func context() -> CineContext:
	return player.context() if is_ready() else null
