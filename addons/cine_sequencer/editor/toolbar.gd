@tool
extends HBoxContainer
## Sequencer toolbar (DESIGN_EDITOR 3): transport, time field, loop, frames / seconds, snap, auto
## key, stop at gates, Pilot, Lock (stage 0 candidates), save, sequence settings and the stage 0
## spike tools. Buttons never take focus, so shortcuts keep going to the timeline.
## The buttons are flat icon buttons like the ones above the editor viewport: the icons come from
## the editor theme ("EditorIcons") and the name is in the tooltip. Where the theme has no such icon
## (outside the editor) a button shows its text instead. Icon buttons are square and centred with a
## margin above and below (the bar keeps its height, set by its tallest control; the time field is
## made lower to fit the same margin).
## Right end: the breadcrumb "<scene icon> scene > <sequence icon> sequence *" (* = unsaved); a
## click lists the sequences recently opened in this project (panel.show_recent()).
## Editor only, no class_name.

const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")

const ICON_TYPE := &"EditorIcons"
const META_ICON := &"cine_icon"
const META_TEXT := &"cine_text"
## Margin above and below the square buttons, in unscaled pixels.
const PAD := 3.0
## Style boxes of the time field and the Lock menu made lower by _fit_height().
const FIELD_STYLES := ["normal", "read_only", "focus", "hover", "pressed", "hover_pressed", "disabled"]
## Most entries of the recent sequences list.
const MAX_RECENT := 12

var panel: Object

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
## Breadcrumb: a flat button with the scene and sequence names and icons in it.
var crumb: Button
var crumb_scene: Label
var crumb_scene_icon: TextureRect
var crumb_seq: Label
var crumb_seq_icon: TextureRect

var _playing := false
var _fitting := false


func build() -> void:
	add_theme_constant_override("separation", 2)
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
	_build_crumb()
	_apply_icons()


func _build_crumb() -> void:
	crumb = Button.new()
	_tag(crumb, "", "")
	crumb.remove_meta(META_ICON)
	crumb.tooltip_text = "Scene > sequence (* = unsaved). Click: sequences opened recently in this project"
	crumb.pressed.connect(func(): panel.show_recent(crumb))
	add_child(crumb)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 6
	box.offset_right = -6
	crumb.add_child(box)
	crumb_scene_icon = _crumb_icon(box)
	crumb_scene = _crumb_label(box)
	var arrow := _crumb_label(box)
	arrow.text = ">"
	arrow.modulate = Color(1, 1, 1, 0.5)
	crumb_seq_icon = _crumb_icon(box)
	crumb_seq = _crumb_label(box)
	set_crumb("", null, "No sequence", null, false)


func _crumb_icon(box: Control) -> TextureRect:
	var t := TextureRect.new()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(16, 16) * _scale()
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(t)
	return t


func _crumb_label(box: Control) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	box.add_child(l)
	return l


## Shows "<scene icon> scene > <sequence icon> sequence" (dirty: a "*" after the sequence). An
## empty scene name hides the scene part.
func set_crumb(scene_name: String, scene_icon: Texture2D, seq_name: String, seq_icon: Texture2D, dirty: bool) -> void:
	var has_scene := scene_name != ""
	crumb_scene.text = scene_name
	crumb_scene_icon.texture = scene_icon
	crumb_scene.visible = has_scene
	crumb_scene_icon.visible = has_scene and scene_icon != null
	crumb_scene.get_parent().get_child(2).visible = has_scene
	crumb_seq.text = seq_name + (" *" if dirty else "")
	crumb_seq_icon.texture = seq_icon
	crumb_seq_icon.visible = seq_icon != null
	_fit_crumb()


func _fit_crumb() -> void:
	var box: Control = crumb_scene.get_parent()
	crumb.custom_minimum_size.x = box.get_combined_minimum_size().x + 12.0


## Recent sequences with path put first: [{path, scene}] -> the new list (no duplicate, at most
## MAX_RECENT, entries whose file is gone dropped when exists is given).
static func push_recent(list: Array, path: String, scene: String, exists := Callable()) -> Array:
	var out: Array = [{"path": path, "scene": scene}]
	for e in list:
		if not e is Dictionary or str(e.get("path", "")) == path or str(e.get("path", "")) == "":
			continue
		if exists.is_valid() and not exists.call(str(e.path)):
			continue
		out.append({"path": str(e.path), "scene": str(e.get("scene", ""))})
		if out.size() >= MAX_RECENT:
			break
	return out


static func _scale() -> float:
	return EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0


## Square icon buttons centred in the bar's own height (see the script comment). Measures the
## bar without the overrides first, so it can run again when the theme changes.
func _fit_height() -> void:
	_fitting = false
	if not is_inside_tree():
		return
	var squares: Array = []
	for c in get_children():
		if c is Button and (c.has_meta(META_ICON) or c == crumb):
			squares.append(c)
	for c in squares:
		c.custom_minimum_size = Vector2(0, 0) if c != crumb else Vector2(crumb.custom_minimum_size.x, 0)
	var fields: Array = [time_edit, lock_opt]
	for c in fields:
		for st in FIELD_STYLES:
			c.remove_theme_stylebox_override(st)
		c.custom_minimum_size.y = 0
	custom_minimum_size.y = 0
	var h := 0.0
	for c in get_children():
		if c is Control and not c is VSeparator:
			h = maxf(h, c.get_combined_minimum_size().y)
	var side := roundf(h - 2.0 * PAD * _scale())
	if side < 12.0:
		return
	for c in squares:
		if c != crumb:
			side = maxf(side, c.get_combined_minimum_size().x)   # square: as high as the widest
	custom_minimum_size.y = h
	for c in squares:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		c.custom_minimum_size = Vector2(side, side) if c != crumb else Vector2(crumb.custom_minimum_size.x, side)
	# The time field and the Lock menu: their style boxes made lower so they fit the square height.
	for c in fields:
		var extra: float = c.get_combined_minimum_size().y - side
		if extra > 0.0:
			for st in FIELD_STYLES:
				if not c.has_theme_stylebox(st):
					continue
				var sb: StyleBox = c.get_theme_stylebox(st)
				var lower := sb.duplicate() as StyleBox
				lower.content_margin_top = maxf(sb.get_margin(SIDE_TOP) - extra * 0.5, 0.0)
				lower.content_margin_bottom = maxf(sb.get_margin(SIDE_BOTTOM) - extra * 0.5, 0.0)
				c.add_theme_stylebox_override(st, lower)
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		c.custom_minimum_size.y = side


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_apply_icons()
		if not _fitting:
			_fitting = true
			_fit_height.call_deferred()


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
