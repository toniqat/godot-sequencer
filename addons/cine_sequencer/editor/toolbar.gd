@tool
extends HBoxContainer
## Sequencer toolbar (DESIGN_EDITOR 3): transport, time field, loop, frames / seconds, snap, auto
## key, stop at gates, Pilot, Lock (stage 0 candidates), save, sequence settings and the stage 0
## spike tools. Buttons never take focus, so shortcuts keep going to the timeline.
## The buttons are flat icon buttons like the ones above the editor viewport: the icons come from
## the editor theme ("EditorIcons") and the name is in the tooltip. Where the theme has no such icon
## (outside the editor) a button shows its text instead.
## Editor only, no class_name.

const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")

const ICON_TYPE := &"EditorIcons"
const META_ICON := &"cine_icon"
const META_TEXT := &"cine_text"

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
## Godot 4.5 only: move the panel to its own window and back. Hidden on 4.6+ (the dock floats).
var float_btn: Button
var status: Label

var _playing := false


func build() -> void:
	add_theme_constant_override("separation", 2)
	title = Label.new()
	title.custom_minimum_size.x = 120
	title.clip_text = true
	title.text = "No sequence"
	add_child(title)
	_sep()
	_btn("PageFirst", "|<", "To start / range start (Home)", func(): panel.go_start())
	_btn("PagePrevious", "<", "Previous frame (Left)", func(): panel.step_frames(-1))
	play_btn = _btn("Play", "Play", "Play / pause (Space)", func(): panel.toggle_play())
	_btn("PageNext", ">", "Next frame (Right)", func(): panel.step_frames(1))
	_btn("PageLast", ">|", "To end / range end (End)", func(): panel.go_end())
	_btn("Stop", "Stop", "Stop and go back to the start", func(): panel.stop())
	loop_btn = _toggle("Loop", "Loop", "Loop playback", func(on): panel.set_loop(on))
	_sep()
	time_edit = LineEdit.new()
	time_edit.custom_minimum_size.x = 64
	time_edit.tooltip_text = "Current time. Type a frame (or seconds) and press Enter"
	time_edit.text_submitted.connect(func(text): panel.time_typed(text))
	add_child(time_edit)
	length_label = Label.new()
	add_child(length_label)
	frames_btn = _toggle("Time", "Frames", "Show frames (on) or seconds (off)", func(on): panel.set_show_frames(on))
	frames_btn.set_pressed_no_signal(true)
	_sep()
	snap_btn = _toggle("Snap", "Snap", "Snap to frames, keys, section edges, markers and the playhead", func(on): panel.set_snap(on))
	snap_btn.set_pressed_no_signal(true)
	autokey_btn = _toggle("AutoKey", "Auto key", "Auto key: key changed values of animated properties at the playhead", func(on): panel.set_autokey(on))
	gates_btn = _toggle("Breakpoint", "Stop at gates", "Stop at gates: playback waits at gates (off: gates open at once)", func(on): panel.set_stop_at_gates(on))
	_sep()
	pilot_btn = _toggle("Camera3D", "Pilot", "Pilot: fly the selected camera with the editor view (Shift+P)", func(on): panel.set_pilot(on))
	lock_opt = OptionButton.new()
	lock_opt.focus_mode = Control.FOCUS_NONE
	lock_opt.flat = true
	lock_opt.tooltip_text = "Viewport lock (stage 0 candidates, Shift+C toggles)"
	for n in ViewportLock.MODE_NAMES:
		lock_opt.add_item("Lock " + n if n == "Off" else n)
	lock_opt.item_selected.connect(func(i): panel.set_lock(i))
	add_child(lock_opt)
	_sep()
	_btn("Save", "Save", "Save the sequence (also on Ctrl+S)", func(): panel.save_sequences())
	_btn("Tools", "Sequence", "Sequence settings (length, fps, preview scene) in the inspector", func(): panel.inspect_sequence())
	var spike := MenuButton.new()
	_tag(spike, "Debug", "Stage 0")
	spike.tooltip_text = "Stage 0 editor checks (see addons/cine_sequencer/README.md)"
	var pm := spike.get_popup()
	pm.add_item("Select stand-in", 0)
	pm.add_item("Undo history check", 1)
	pm.add_item("Restore now", 2)
	pm.add_item("Re-apply", 3)
	pm.id_pressed.connect(func(id): panel.spike(id))
	add_child(spike)
	float_btn = _toggle("MakeFloating", "Float", "Open the Sequencer in its own window (off: back to the bottom panel)", func(on): panel.set_floating(on))
	float_btn.visible = false
	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.clip_text = true
	status.modulate = Color(1, 1, 1, 0.7)
	add_child(status)
	_apply_icons()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_apply_icons()


## Sets every button's icon from the current theme (again when the editor theme changes).
func _apply_icons() -> void:
	for c in get_children():
		if c is Button and c.has_meta(META_ICON):
			_apply_icon(c)
	if lock_opt != null:
		for i in lock_opt.item_count:
			var n := "Unlock" if i == 0 else "Lock"
			lock_opt.set_item_icon(i, get_theme_icon(n, ICON_TYPE) if has_theme_icon(n, ICON_TYPE) else null)


func _apply_icon(b: Button) -> void:
	var n: String = b.get_meta(META_ICON)
	if has_theme_icon(n, ICON_TYPE):
		b.icon = get_theme_icon(n, ICON_TYPE)
		b.text = ""
	else:
		b.icon = null
		b.text = b.get_meta(META_TEXT)


func _tag(b: Button, icon_name: String, text: String) -> void:
	b.set_meta(META_ICON, icon_name)
	b.set_meta(META_TEXT, text)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"FlatMenuButton" if b is MenuButton else &"FlatButton"


func _btn(icon_name: String, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	_tag(b, icon_name, text)
	b.tooltip_text = tip
	b.pressed.connect(cb)
	add_child(b)
	return b


func _toggle(icon_name: String, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	_tag(b, icon_name, text)
	b.tooltip_text = tip
	b.toggle_mode = true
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
		var shown := snappedf(t, 0.001)
		if is_zero_approx(shown):
			shown = 0.0   # no "-0.000"
		time_edit.text = str(int(round(t * seq.fps))) if show_frames else "%.3f" % shown
	length_label.text = (" / %d f" % int(round(seq.length * seq.fps))) if show_frames else (" / %.2f s" % seq.length)
	if playing != _playing:
		_playing = playing
		_tag(play_btn, "Pause" if playing else "Play", "Pause" if playing else "Play")
		_apply_icon(play_btn)
