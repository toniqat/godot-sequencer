@tool
extends VBoxContainer
## Bottom panel "Sequencer". Stage 0 skeleton: opens a CineSequence, previews it on the edited
## scene (scrub slider, play / stop), and hosts the spike tools: Pilot, Lock candidates, stand-in
## selection, undo history check. The timeline UI replaces the middle part in stage 4.
## Editor only, no class_name.

const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")

var plugin: EditorPlugin

var sequence: CineSequence
var player: CinePlayer
var _own_player := false
var _dirty: Dictionary = {}          # CineSequence -> true (changed, not saved)
var _lock: RefCounted
var _lock_camera: Camera3D

var _title: Label
var _slider: HSlider
var _time_label: Label
var _play_btn: Button
var _pilot_btn: Button
var _lock_opt: OptionButton
var _log_box: RichTextLabel
var _updating := false


func _ready() -> void:
	_lock = ViewportLock.new()
	_lock.log_fn = log_line
	var bar := HBoxContainer.new()
	add_child(bar)
	_title = Label.new()
	_title.text = "No sequence (open a CineSequence or select a CinePlayer)"
	bar.add_child(_title)
	_play_btn = _button(bar, "Play", _on_play)
	_button(bar, "Stop", _on_stop)
	_slider = HSlider.new()
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.step = 0.0
	_slider.custom_minimum_size.x = 200
	_slider.value_changed.connect(_on_scrub)
	bar.add_child(_slider)
	_time_label = Label.new()
	_time_label.custom_minimum_size.x = 120
	bar.add_child(_time_label)

	var spikes := HBoxContainer.new()
	add_child(spikes)
	_pilot_btn = _button(spikes, "Pilot", _on_pilot)
	_pilot_btn.toggle_mode = true
	spikes.add_child(_label("Lock:"))
	_lock_opt = OptionButton.new()
	for n in ViewportLock.MODE_NAMES:
		_lock_opt.add_item(n)
	_lock_opt.item_selected.connect(_on_lock_mode)
	spikes.add_child(_lock_opt)
	_button(spikes, "Select stand-in", _on_select_stand_in)
	_button(spikes, "Undo history check", _on_undo_check)
	_button(spikes, "Restore now", restore_preview)
	_button(spikes, "Re-apply", after_save)

	_log_box = RichTextLabel.new()
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.scroll_following = true
	_log_box.selection_enabled = true
	add_child(_log_box)
	set_process(true)


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func log_line(msg: String) -> void:
	if _log_box != null:
		_log_box.append_text(msg + "\n")


func _process(_delta: float) -> void:
	if _lock != null:
		_lock.process()
	if player != null and is_instance_valid(player) and player.is_active():
		_updating = true
		_slider.value = player.time
		_updating = false
		_time_label.text = "%.2f s  f%d" % [player.time, int(round(player.time * sequence.fps))]


# --- opening --------------------------------------------------------------------------------------

func open_sequence(seq: CineSequence, scene_player: CinePlayer) -> void:
	if seq == sequence and scene_player == player:
		return
	_close_preview()
	sequence = seq
	if sequence == null:
		_title.text = "CinePlayer has no sequence"
		return
	_title.text = sequence.resource_path.get_file() if sequence.resource_path != "" else "(unsaved sequence)"
	_slider.max_value = sequence.length
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		log_line("Open a scene to preview the sequence on.")
		return
	if scene_player != null:
		player = scene_player
		_own_player = false
	else:
		player = CinePlayer.new()
		player.name = "_CinePreview"
		player.sequence = sequence
		player.lookup_root = root
		_own_player = true
		# No owner: the preview player and everything it spawns is never saved with the scene.
		root.add_child(player)
	player.in_editor = true
	_ensure_lock_camera(root)
	player.output_camera = _lock_camera
	player.seek(0.0)
	log_line("Opened %s on %s" % [_title.text, root.name])


func _ensure_lock_camera(root: Node) -> void:
	if _lock_camera != null and is_instance_valid(_lock_camera) and _lock_camera.get_parent() == root:
		return
	_lock_camera = Camera3D.new()
	_lock_camera.name = "_CineLockCamera"
	root.add_child(_lock_camera)   # no owner: not saved
	_lock.lock_camera = _lock_camera


func _close_preview() -> void:
	if player != null and is_instance_valid(player):
		player.restore_all_captured()
		player.abort()
		player.in_editor = false
		if _own_player:
			player.queue_free()
	player = null
	_own_player = false


func shutdown() -> void:
	_close_preview()
	if _lock != null:
		_lock.shutdown()
	if _lock_camera != null and is_instance_valid(_lock_camera):
		_lock_camera.queue_free()


# --- toolbar --------------------------------------------------------------------------------------

func _on_play() -> void:
	if player == null:
		return
	if player.is_playing():
		if player.is_paused():
			player.resume()
		else:
			player.pause()
		return
	var from := player.time if player.time < sequence.length else 0.0
	player.restore_all_captured()
	player.play(from)


func _on_stop() -> void:
	if player == null:
		return
	player.restore_all_captured()
	player.abort()
	player.seek(0.0)


func _on_scrub(v: float) -> void:
	if _updating or player == null:
		return
	if player.is_playing():
		player.pause()
	player.seek(v)


func _on_pilot() -> void:
	var sel := EditorInterface.get_selection().get_selected_nodes()
	var target: Node3D = null
	for n in sel:
		if n is Node3D:
			target = n
			break
	if target == null and player != null and player.is_active():
		# First camera binding of the sequence.
		for b in sequence.all_bindings():
			var n: Node = player.context().target(b.id)
			if n is CineCamera:
				target = n
				break
	_lock.pilot_target = target
	_lock.set_pilot(_pilot_btn.button_pressed)
	_pilot_btn.button_pressed = _lock.is_piloting()


func _on_lock_mode(index: int) -> void:
	_lock.set_lock(index)


func _on_select_stand_in() -> void:
	if player == null or not player.is_active():
		log_line("No preview session")
		return
	var ctx := player.context()
	for id in ctx.spawned:
		var n: Node = ctx.spawned[id]
		if is_instance_valid(n) and n.is_inside_tree():
			EditorInterface.edit_node(n)
			log_line("Selected spawned '%s' (owner=%s). Is a gizmo shown, can it be moved?" % [id, n.owner])
			return
	log_line("Nothing spawned in this preview")


# Spike (EDITOR 7): which undo history does an action on an external .tres land in?
func _on_undo_check() -> void:
	if sequence == null:
		return
	var ur := plugin.get_undo_redo()
	var scene_hist := ur.get_object_history_id(EditorInterface.get_edited_scene_root())
	var seq_hist := ur.get_object_history_id(sequence)
	log_line("history id: scene=%d sequence=%d (GLOBAL=%d)" % [scene_hist, seq_hist,
			EditorUndoRedoManager.GLOBAL_HISTORY])
	var old := sequence.length
	ur.create_action("Cine: length +1 s (undo test)", UndoRedo.MERGE_DISABLE, sequence)
	ur.add_do_property(sequence, "length", old + 1.0)
	ur.add_undo_property(sequence, "length", old)
	ur.add_do_method(self, "_mark_dirty", sequence)
	ur.add_undo_method(self, "_mark_dirty", sequence)
	ur.commit_action()
	log_line("length %.2f -> %.2f. Press Ctrl+Z with focus on the 3D view and on this panel: which one undoes it, and does the scene stay unmodified?" % [old, sequence.length])


func _mark_dirty(seq: CineSequence) -> void:
	_dirty[seq] = true
	_slider.max_value = seq.length


# --- save hooks -----------------------------------------------------------------------------------

func before_save() -> void:
	restore_preview()


func restore_preview() -> void:
	if player != null and is_instance_valid(player) and player.is_active():
		player.restore_all_captured()


func after_save() -> void:
	if player != null and is_instance_valid(player) and player.is_active():
		player.seek(player.time)


func save_sequences() -> void:
	for seq in _dirty:
		if is_instance_valid(seq) and seq.resource_path != "":
			seq.authored = true
			var err := ResourceSaver.save(seq)
			log_line("Saved %s (%s)" % [seq.resource_path, error_string(err)])
	_dirty.clear()


# --- viewport hooks -------------------------------------------------------------------------------

func forward_3d_gui_input(_camera: Camera3D, _event: InputEvent) -> int:
	return EditorPlugin.AFTER_GUI_INPUT_PASS


func draw_over_viewport(_overlay: Control) -> void:
	pass
