@tool
extends HBoxContainer
## Sequencer toolbar (DESIGN_EDITOR 3): transport, time field, loop, frames / seconds, snap, auto
## key, stop at gates, Pilot, Lock (stage 0 candidates), save, sequence settings and the stage 0
## spike tools. Buttons never take focus, so shortcuts keep going to the timeline.
## Editor only, no class_name.

const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")

var panel: Object

var title: Label
var time_edit: LineEdit
var length_label: Label
var play_btn: Button
var loop_btn: Button
var frames_btn: Button
var snap_btn: Button
var autokey_btn: Button
var gates_btn: Button
var pilot_btn: Button
var lock_opt: OptionButton
var status: Label


func build() -> void:
	add_theme_constant_override("separation", 2)
	title = Label.new()
	title.custom_minimum_size.x = 120
	title.clip_text = true
	title.text = "No sequence"
	add_child(title)
	_sep()
	_btn("|<", "To start / range start (Home)", func(): panel.go_start())
	_btn("<", "Previous frame (Left)", func(): panel.step_frames(-1))
	play_btn = _btn("Play", "Play / pause (Space)", func(): panel.toggle_play())
	play_btn.custom_minimum_size.x = 48
	_btn(">", "Next frame (Right)", func(): panel.step_frames(1))
	_btn(">|", "To end / range end (End)", func(): panel.go_end())
	_btn("Stop", "Stop and go back to the start", func(): panel.stop())
	loop_btn = _toggle("Loop", "Loop playback", func(on): panel.set_loop(on))
	_sep()
	time_edit = LineEdit.new()
	time_edit.custom_minimum_size.x = 64
	time_edit.tooltip_text = "Current time. Type a frame (or seconds) and press Enter"
	time_edit.text_submitted.connect(func(text): panel.time_typed(text))
	add_child(time_edit)
	length_label = Label.new()
	add_child(length_label)
	frames_btn = _toggle("Frames", "Show frames instead of seconds", func(on): panel.set_show_frames(on))
	frames_btn.set_pressed_no_signal(true)
	_sep()
	snap_btn = _toggle("Snap", "Snap to frames, keys, section edges, markers and the playhead", func(on): panel.set_snap(on))
	snap_btn.set_pressed_no_signal(true)
	autokey_btn = _toggle("Auto key", "Key changed values of animated properties at the playhead", func(on): panel.set_autokey(on))
	gates_btn = _toggle("Stop at gates", "Playback waits at gates (off: gates open at once)", func(on): panel.set_stop_at_gates(on))
	_sep()
	pilot_btn = _toggle("Pilot", "Fly the selected camera with the editor view (Shift+P)", func(on): panel.set_pilot(on))
	lock_opt = OptionButton.new()
	lock_opt.focus_mode = Control.FOCUS_NONE
	lock_opt.tooltip_text = "Viewport lock (stage 0 candidates, Shift+C toggles)"
	for n in ViewportLock.MODE_NAMES:
		lock_opt.add_item("Lock " + n if n == "Off" else n)
	lock_opt.item_selected.connect(func(i): panel.set_lock(i))
	add_child(lock_opt)
	_sep()
	_btn("Save", "Save the sequence (also on Ctrl+S)", func(): panel.save_sequences())
	_btn("Sequence", "Edit the sequence settings (length, fps, preview scene) in the inspector", func(): panel.inspect_sequence())
	var spike := MenuButton.new()
	spike.text = "Stage 0"
	spike.flat = false
	spike.tooltip_text = "Stage 0 editor checks (see addons/cine_sequencer/README.md)"
	var pm := spike.get_popup()
	pm.add_item("Select stand-in", 0)
	pm.add_item("Undo history check", 1)
	pm.add_item("Restore now", 2)
	pm.add_item("Re-apply", 3)
	pm.id_pressed.connect(func(id): panel.spike(id))
	add_child(spike)
	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.clip_text = true
	status.modulate = Color(1, 1, 1, 0.7)
	add_child(status)


func _btn(text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.flat = true
	b.pressed.connect(cb)
	add_child(b)
	return b


func _toggle(text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.toggled.connect(cb)
	add_child(b)
	return b


func _sep() -> void:
	var s := VSeparator.new()
	add_child(s)


func update_time(t: float, seq: CineSequence, show_frames: bool, playing: bool) -> void:
	if seq == null:
		time_edit.text = ""
		length_label.text = ""
		return
	if not time_edit.has_focus():
		time_edit.text = str(int(round(t * seq.fps))) if show_frames else "%.3f" % t
	length_label.text = (" / %d f" % int(round(seq.length * seq.fps))) if show_frames else (" / %.2f s" % seq.length)
	play_btn.text = "Pause" if playing else "Play"
