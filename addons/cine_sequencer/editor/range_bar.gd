@tool
extends HBoxContainer
## The range bar under the timeline (DESIGN_EDITOR 5, UE5 Sequencer's range slider), in the same row
## as the transport footer:
## [playback start][view start] [slider] [view end][playback end] / [length]
## The slider spans the sequence and the view; its thumb is the part in view: drag the middle to
## pan, an end to zoom (that end moves, the other stays), click outside the thumb to centre the
## view there, double click to frame the whole sequence. It also shows the playback range (green /
## red ticks) and the playhead. The fields take frames (or seconds, as the panel shows times):
## view start / end set the view, playback start / end the playback range (one undo step each,
## the same play_range the ruler handles drag), the last one the sequence length.
##
## host: the panel (duck typed): sequence, timeline (timeline_view.gd), time, show_frames,
## set_play_range(a, b), set_length(seconds). timeline: the timeline it follows, unless `timeline`
## is set here (the curve editor window's own).
## Editor only, no class_name.

const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const Transport := preload("res://addons/cine_sequencer/editor/transport.gd")
const Palette := preload("res://addons/cine_sequencer/editor/palette.gd")

## Space at both ends of the slider track, and the grab zone of the thumb's ends, in pixels.
const INSET := 4.0
const END_PX := 6.0
## Smallest view the thumb's ends can make, in seconds.
const MIN_VIEW := 0.1

var host: Object
## The timeline whose view the slider shows, null: host.timeline.
var timeline: Control
## Colours (palette.gd), from the editor theme.
var pal: Dictionary = Palette.DEFAULTS.duplicate()

var play_start: LineEdit
var view_start: LineEdit
var slider: Control
var view_end: LineEdit
var play_end: LineEdit
var length_edit: LineEdit

var _drag := ""                  # "", move, start, end
var _press_x := 0.0
var _span0 := Vector2.ZERO       # slider span at the press
var _view0 := Vector2.ZERO       # view at the press
var _hover := false


func build() -> void:
	add_theme_constant_override("separation", 2)
	play_start = _field("Playback range start ([). Drag the green handle in the ruler")
	view_start = _field("View start")
	slider = Control.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.tooltip_text = "View range: drag the middle to pan, an end to zoom. Double click: the whole sequence"
	slider.draw.connect(_draw_slider)
	slider.gui_input.connect(slider_input)
	slider.mouse_exited.connect(func():
		_hover = false
		slider.queue_redraw())
	add_child(slider)
	view_end = _field("View end")
	play_end = _field("Playback range end (]). Drag the red handle in the ruler")
	var slash := Label.new()
	slash.text = "/"
	slash.modulate = Color(1, 1, 1, 0.5)
	add_child(slash)
	length_edit = _field("Sequence length")
	play_start.text_submitted.connect(func(tx): _typed(play_start, tx))
	view_start.text_submitted.connect(func(tx): _typed(view_start, tx))
	view_end.text_submitted.connect(func(tx): _typed(view_end, tx))
	play_end.text_submitted.connect(func(tx): _typed(play_end, tx))
	length_edit.text_submitted.connect(func(tx): _typed(length_edit, tx))


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and play_start != null:
		pal = Palette.of(self)
		# Playback range fields in the green / red of the ruler handles.
		play_start.add_theme_color_override("font_color", pal.range_start)
		play_end.add_theme_color_override("font_color", pal.range_end)
		slider.queue_redraw()


func _field(tip: String) -> LineEdit:
	var e := LineEdit.new()
	e.tooltip_text = tip
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Room for "-123" or "1234" (seconds scroll in the field).
	e.add_theme_constant_override("minimum_character_width", 4)
	e.focus_exited.connect(refresh)
	add_child(e)
	return e


func _tl() -> Object:
	if timeline != null:
		return timeline
	return host.timeline if host != null else null


func set_sequence_enabled(on: bool) -> void:
	for e in [play_start, view_start, view_end, play_end, length_edit]:
		e.editable = on
	modulate.a = 1.0 if on else 0.4
	refresh()


## Updates the fields (not one being typed in) and the slider. The panel calls it when the
## timeline draws (the view, the range or the time changed).
func refresh() -> void:
	if host == null or play_start == null:
		return
	var seq: CineSequence = host.sequence
	var tl: Object = _tl()
	if seq == null or tl == null:
		for e in [play_start, view_start, view_end, play_end, length_edit]:
			if not e.has_focus():
				e.text = ""
		slider.queue_redraw()
		return
	var pb := TimelineView.play_bounds(seq)
	_show(play_start, pb.x)
	_show(view_start, tl.t0)
	_show(view_end, tl.view_end())
	_show(play_end, pb.y)
	_show(length_edit, seq.length)
	slider.queue_redraw()


func _show(e: LineEdit, t: float) -> void:
	if not e.has_focus():
		e.text = Transport.format_time(t, host.sequence.fps, host.show_frames)


func _typed(e: LineEdit, text: String) -> void:
	var seq: CineSequence = host.sequence if host != null else null
	if seq == null:
		return
	var v := Transport.parse_time(text, seq.fps, host.show_frames)
	if is_nan(v):
		e.release_focus()
		refresh()
		return
	var tl: Object = _tl()
	var pb := TimelineView.play_bounds(seq)
	match e:
		play_start:
			host.set_play_range(v, pb.y)
		play_end:
			host.set_play_range(pb.x, v)
		view_start:
			tl.set_view(v, maxf(tl.view_end(), v + MIN_VIEW))
		view_end:
			tl.set_view(minf(tl.t0, v - MIN_VIEW), v)
		length_edit:
			if v > 0.0:
				host.set_length(v)
	e.release_focus()
	refresh()


# --- slider ------------------------------------------------------------------------------------------

## Seconds the slider spans: the sequence and the view.
func span() -> Vector2:
	var tl: Object = _tl()
	return Vector2(minf(0.0, tl.t0), maxf(host.sequence.length, tl.view_end()))


func _x_of(t: float, sp: Vector2) -> float:
	var w := maxf(slider.size.x - 2.0 * INSET, 1.0)
	return INSET + (t - sp.x) / maxf(sp.y - sp.x, 1e-6) * w


func _t_per_px(sp: Vector2) -> float:
	return maxf(sp.y - sp.x, 1e-6) / maxf(slider.size.x - 2.0 * INSET, 1.0)


## What the slider has under x: "start" / "end" (an end of the thumb), "move" (the thumb), "" (the
## track outside it).
func slider_hit(x: float) -> String:
	var sp := span()
	var tl: Object = _tl()
	var x0 := _x_of(tl.t0, sp)
	var x1 := _x_of(tl.view_end(), sp)
	if absf(x - x0) <= END_PX and x < (x0 + x1) * 0.5:
		return "start"
	if absf(x - x1) <= END_PX:
		return "end"
	if x > x0 and x < x1:
		return "move"
	return ""


func slider_input(event: InputEvent) -> void:
	if host == null or host.sequence == null or _tl() == null:
		return
	var tl: Object = _tl()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var e := event as InputEventMouseButton
		if e.pressed and e.double_click:
			_drag = ""
			tl.frame_range(0.0, host.sequence.length)
		elif e.pressed:
			_drag = slider_hit(e.position.x)
			_span0 = span()
			if _drag == "":
				# Outside the thumb: centre the view there, then the drag pans.
				var half: float = (tl.view_end() - tl.t0) * 0.5
				var t := _span0.x + (e.position.x - INSET) * _t_per_px(_span0)
				tl.set_view(t - half, t + half)
				_drag = "move"
			_press_x = e.position.x
			_view0 = Vector2(tl.t0, tl.view_end())
		else:
			_drag = ""
		slider.accept_event()
	elif event is InputEventMouseMotion:
		var e := event as InputEventMouseMotion
		if _drag == "":
			var h := slider_hit(e.position.x)
			slider.mouse_default_cursor_shape = Control.CURSOR_HSIZE if h == "start" or h == "end" else Control.CURSOR_ARROW
			_hover = h != ""
			slider.queue_redraw()
			return
		var dt := (e.position.x - _press_x) * _t_per_px(_span0)
		match _drag:
			"move":
				tl.set_view(_view0.x + dt, _view0.y + dt)
			"start":
				tl.set_view(minf(_view0.x + dt, _view0.y - MIN_VIEW), _view0.y)
			"end":
				tl.set_view(_view0.x, maxf(_view0.y + dt, _view0.x + MIN_VIEW))
		slider.accept_event()


func _draw_slider() -> void:
	var sz := slider.size
	var bar := Rect2(INSET, sz.y * 0.25, maxf(sz.x - 2.0 * INSET, 1.0), sz.y * 0.5)
	slider.draw_rect(bar, Color(pal.shade, 0.3))
	if host == null or host.sequence == null or _tl() == null:
		return
	var tl: Object = _tl()
	var sp := span()
	# The sequence, a little brighter than the space around it.
	var s0 := _x_of(0.0, sp)
	var s1 := _x_of(host.sequence.length, sp)
	slider.draw_rect(Rect2(s0, bar.position.y, s1 - s0, bar.size.y), Color(pal.icon, 0.05))
	# The thumb: the part in view.
	var x0 := _x_of(tl.t0, sp)
	var x1 := _x_of(tl.view_end(), sp)
	var thumb := Rect2(x0, bar.position.y, maxf(x1 - x0, 4.0), bar.size.y)
	slider.draw_rect(thumb, Color(pal.icon, 0.24 if _hover or _drag != "" else 0.16))
	slider.draw_rect(Rect2(thumb.position.x, thumb.position.y, 2.0, thumb.size.y), Color(pal.icon, 0.45))
	slider.draw_rect(Rect2(thumb.end.x - 2.0, thumb.position.y, 2.0, thumb.size.y), Color(pal.icon, 0.45))
	# The playback range and the playhead.
	var pb := TimelineView.play_bounds(host.sequence)
	var xa := _x_of(pb.x, sp)
	var xb := _x_of(pb.y, sp)
	slider.draw_line(Vector2(xa, bar.position.y - 2.0), Vector2(xa, bar.end.y + 2.0), pal.range_start, 2.0)
	slider.draw_line(Vector2(xb, bar.position.y - 2.0), Vector2(xb, bar.end.y + 2.0), pal.range_end, 2.0)
	var xh := _x_of(host.time, sp)
	slider.draw_line(Vector2(xh, 1.0), Vector2(xh, sz.y - 1.0), pal.head, 1.0)
