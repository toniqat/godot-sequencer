@tool
extends HBoxContainer
## The transport (DESIGN_EDITOR 3), a footer under the outliner in UE5 Sequencer order: to start,
## previous key, previous frame, play / pause, next frame, next key, to end, loop. There is no Stop
## button (as UE: Space pauses, Up goes to the start).
## Also owns the current time field (time_edit), which the panel puts in the outliner's header row.
## Flat icon buttons made with toolbar.gd's helpers; they never take focus.
## Editor only, no class_name.

const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")

var panel: Object

var time_edit: LineEdit
## The frame picked by a right click in the timeline, left of the time field; hidden without one.
var picked_label: Label
var play_btn: Button
var loop_btn: Button
var prev_key_btn: Button
var next_key_btn: Button

var _playing := false


func build() -> void:
	add_theme_constant_override("separation", 0)
	alignment = BoxContainer.ALIGNMENT_CENTER
	Toolbar.make_button(self, "PageFirst", "|<", "To start / playback range start (Up, Page Up)", func(): panel.go_start())
	prev_key_btn = Toolbar.make_button(self, "", "<k", "Previous key, section bound or marker (,)", func(): panel.jump_key(-1))
	Toolbar.make_button(self, "PagePrevious", "<", "Previous frame (Left)", func(): panel.step_frames(-1))
	play_btn = Toolbar.make_button(self, "Play", "Play", "Play / pause (Space)", func(): panel.toggle_play())
	Toolbar.make_button(self, "PageNext", ">", "Next frame (Right)", func(): panel.step_frames(1))
	next_key_btn = Toolbar.make_button(self, "", "k>", "Next key, section bound or marker (.)", func(): panel.jump_key(1))
	Toolbar.make_button(self, "PageLast", ">|", "To end / playback range end (Ctrl+Up, Page Down)", func(): panel.go_end())
	loop_btn = Toolbar.make_toggle(self, "Loop", "Loop", "Loop playback", func(on): panel.set_loop(on))
	picked_label = Label.new()
	picked_label.add_theme_color_override("font_color", Color.WHITE)
	picked_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picked_label.mouse_filter = Control.MOUSE_FILTER_STOP
	picked_label.tooltip_text = "Selected frame (right click in the timeline): the menu acts on it. Click in the timeline clears it"
	picked_label.hide()
	time_edit = LineEdit.new()
	time_edit.custom_minimum_size.x = 64
	time_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_edit.tooltip_text = "Current time (Ctrl+T). Type a frame (or seconds) and press Enter"
	time_edit.text_submitted.connect(func(text): panel.time_typed(text))
	Toolbar.apply_icons(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and prev_key_btn != null:
		# Previous / next key: the theme has no such icons. Drawn like the outliner's key buttons
		# (a key diamond and an arrow), in the theme's icon size and font colour.
		if has_theme_icon(&"PageNext", Toolbar.ICON_TYPE):
			var px := get_theme_icon(&"PageNext", Toolbar.ICON_TYPE).get_height()
			var col := get_theme_color(&"font_color", &"Editor") if has_theme_color(&"font_color", &"Editor") else Color(0.88, 0.88, 0.88)
			prev_key_btn.set_meta(&"cine_texture", key_nav_icon(-1, px, col))
			next_key_btn.set_meta(&"cine_texture", key_nav_icon(1, px, col))
		Toolbar.apply_icons(self)


## A px x px icon: a key diamond with an arrow pointing to dir (-1 left, 1 right), the shape of the
## outliner's prev / next key buttons (outliner.gd draw_button_icon). Antialiased by 4 x 4 samples.
static func key_nav_icon(dir: int, px: int, col: Color) -> ImageTexture:
	px = maxi(px, 8)
	var k := px / 16.0
	var c := Vector2(8, 8)
	var d := float(-dir)
	var diamond := PackedVector2Array([c + Vector2(2.5 * d, -4.5), c + Vector2(2.5 * d + 4.5, 0),
			c + Vector2(2.5 * d, 4.5), c + Vector2(2.5 * d - 4.5, 0)])
	var arrow := PackedVector2Array([c + Vector2(7.0 * dir, 0), c + Vector2(2.5 * dir, -4.5),
			c + Vector2(2.5 * dir, 4.5)])
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	for y in px:
		for x in px:
			var hits := 0
			for sy in 4:
				for sx in 4:
					var p := Vector2(x + (sx + 0.5) / 4.0, y + (sy + 0.5) / 4.0) / k
					if Geometry2D.is_point_in_polygon(p, diamond) or Geometry2D.is_point_in_polygon(p, arrow):
						hits += 1
			if hits > 0:
				img.set_pixel(x, y, Color(col, col.a * hits / 16.0))
	return ImageTexture.create_from_image(img)


func set_sequence_enabled(on: bool) -> void:
	for c in get_children():
		if c is BaseButton:
			c.disabled = not on
	time_edit.editable = on
	time_edit.modulate.a = 1.0 if on else 0.4


## Shows the time in the time field (not while it is being typed in) and Play / Pause.
func update_time(t: float, seq: CineSequence, show_frames: bool, playing: bool) -> void:
	if seq == null:
		time_edit.text = ""
	elif not time_edit.has_focus():
		time_edit.text = format_time(t, seq.fps, show_frames)
	if playing != _playing:
		_playing = playing
		Toolbar.retag(play_btn, "Pause" if playing else "Play", "Pause" if playing else "Play")


## Shows the picked frame (t < 0: none).
func update_picked(t: float, seq: CineSequence, show_frames: bool) -> void:
	picked_label.visible = seq != null and t >= 0.0
	if picked_label.visible:
		picked_label.text = "| " + format_time(t, seq.fps, show_frames)


## A time for a field: whole frames, or seconds with three decimals (never "-0.000").
static func format_time(t: float, fps: int, show_frames: bool) -> String:
	if show_frames:
		return str(int(round(t * fps)))
	var shown := snappedf(t, 0.001)
	if is_zero_approx(shown):
		shown = 0.0
	return "%.3f" % shown


## A typed time in seconds (a frame number when show_frames), NAN when the text is not a number.
static func parse_time(text: String, fps: int, show_frames: bool) -> float:
	var s := text.strip_edges()
	if not s.is_valid_float():
		return NAN
	return s.to_float() / float(fps) if show_frames else s.to_float()
