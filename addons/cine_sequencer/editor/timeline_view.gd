@tool
extends Control
## The timeline (DESIGN_EDITOR 5): ruler, marker strip, key lanes and section bars, all drawn by one
## _draw with its own hit testing. Every edit goes through host.cmd (commands.gd); drags revert and
## re-apply on each mouse move and commit one action on release.
##
## host: the panel (duck typed, so tests can use a stand-in): sequence, rows (rows.gd), sel
## (selection.gd), cmd (commands.gd), time, snap_on, show_frames, scrub(t), edited_live(),
## selection_changed(), open_context_menu(hit, screen_pos), handle_key(event) -> bool,
## scroll_changed(), edit_marker(m), section_double_clicked(s), row_clicked(row_index).
## Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")

const RULER_H := 22.0
const MARKER_H := 16.0
const HEAD_H := RULER_H + MARKER_H
const KEY_R := 5.0
const EDGE_PX := 5.0
const EASE_PX := 6.0
const SNAP_PX := 8.0
const DRAG_PX := 3.0

const C_BG := Color(0.13, 0.14, 0.16)
const C_LANE := Color(0.16, 0.17, 0.2)
const C_LANE_ALT := Color(0.18, 0.19, 0.22)
const C_BINDING := Color(0.21, 0.23, 0.27)
const C_RULER := Color(0.1, 0.1, 0.12)
const C_TICK := Color(0.55, 0.57, 0.62)
const C_TEXT := Color(0.85, 0.87, 0.9)
const C_DIM := Color(0.0, 0.0, 0.0, 0.35)
const C_HEAD := Color(0.95, 0.3, 0.25)
const C_SEL := Color(1.0, 0.85, 0.3)
const C_BOX := Color(0.4, 0.6, 1.0, 0.2)
const INTERP_COLORS := {
	CineChannel.Interp.CUBIC: Color(0.45, 0.85, 0.5),
	CineChannel.Interp.LINEAR: Color(0.45, 0.7, 1.0),
	CineChannel.Interp.CONSTANT: Color(0.7, 0.7, 0.7),
	CineChannel.Interp.EASE: Color(1.0, 0.65, 0.3),
}
const TRACK_COLORS := {
	"Transform": Color(0.85, 0.45, 0.3),
	"Property": Color(0.35, 0.55, 0.8),
	"Visibility": Color(0.5, 0.5, 0.75),
	"Spawn": Color(0.4, 0.65, 0.45),
	"Event": Color(0.75, 0.6, 0.3),
	"Camera Cut": Color(0.55, 0.4, 0.75),
	"Time": Color(0.6, 0.6, 0.35),
	"Attach": Color(0.45, 0.6, 0.6),
	"Reference": Color(0.45, 0.45, 0.45),
}

var host: Object
## Seconds at the left edge and pixels per second.
var t0 := -0.2
var pps := 100.0
var scroll_y := 0.0

var _drag := ""                 # "", scrub, box, keys, sections, resize, ease, marker, pan, pending
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _press_hit: Dictionary = {}
var _alt := false
var _box_rect := Rect2()
var _drag_keys: Array = []       # keys at drag start
var _drag_anchor := 0.0          # sequence time of the grabbed thing at drag start
var _drag_rows := 0
var _snap_exclude: Array = []


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP


# --- coordinates ------------------------------------------------------------------------------------

func x_of(t: float) -> float:
	return (t - t0) * pps


func t_of(x: float) -> float:
	return t0 + x / pps


func row_top(ri: int) -> float:
	return HEAD_H + float(host.rows.rows[ri].y) - scroll_y


func content_height() -> float:
	return host.rows.height


## Fits [a, b] seconds in the view.
func frame_range(a: float, b: float) -> void:
	var w := maxf(size.x, 100.0)
	var span := maxf(b - a, 0.1)
	pps = clampf((w - 40.0) / span, 2.0, 5000.0)
	t0 = a - 20.0 / pps
	queue_redraw()


func zoom_at(factor: float, at_x: float) -> void:
	var t := t_of(at_x)
	pps = clampf(pps * factor, 2.0, 5000.0)
	t0 = t - at_x / pps
	queue_redraw()


func set_scroll_y(v: float) -> void:
	scroll_y = clampf(v, 0.0, maxf(0.0, content_height() - (size.y - HEAD_H) + 20.0))
	queue_redraw()


# --- keys of a row ----------------------------------------------------------------------------------

## Drawable keys of a row: [{key (selection entry), x, y, color, item}]
func row_keys(ri: int) -> Array:
	var out: Array = []
	var r: Dictionary = host.rows.rows[ri]
	if r.kind != "track" and r.kind != "channel":
		return out
	var tr: CineTrack = r.track
	var top := row_top(ri)
	for s in tr.sections:
		if s == null:
			continue
		var y: float
		if r.kind == "track":
			y = top + (s.row + 0.5) * host.rows.LANE_H
		else:
			y = top + r.h * 0.5
		if r.kind == "channel":
			var c: CineChannel = s.channels.get(r.channel)
			if c != null:
				for i in c.key_count():
					_add_key(out, tr, s, c.times[i], r.channel, false, y, c.interps[i])
			continue
		var chans: Array = s.channels.values()
		for t in KeyOps.union_times(chans):
			var interp := CineChannel.Interp.LINEAR
			for c in chans:
				var i := KeyOps.find_key(c, t)
				if i >= 0:
					interp = c.interps[i]
					break
			_add_key(out, tr, s, t, &"", false, y, interp)
		for it in s.items:
			_add_key(out, tr, s, float(it.get("t", 0.0)), &"", true, y, -1)
	return out


func _add_key(out: Array, tr: CineTrack, s: CineSection, lt: float, ch: StringName, is_item: bool,
		y: float, interp: int) -> void:
	var st := KeyOps.to_seq(s, lt)
	if st < s.start - 1e-4 or st > s.end + 1e-4:
		return
	var col: Color = Color(0.95, 0.9, 0.55) if is_item else INTERP_COLORS.get(interp, Color.WHITE)
	out.append({"key": Selection.key(tr, s, lt, ch, is_item), "x": x_of(st), "y": y, "color": col,
			"item": is_item, "t": st})


func _section_rect(ri: int, s: CineSection) -> Rect2:
	var top: float = row_top(ri) + s.row * host.rows.LANE_H
	var x0 := x_of(s.start)
	var x1 := x_of(s.end)
	return Rect2(x0, top + 2.0, maxf(x1 - x0, 2.0), host.rows.LANE_H - 4.0)


# --- hit testing ------------------------------------------------------------------------------------

## What is under a point: {kind: key | section | edge | ease | marker | ruler | markers | lane |
## none, row, key, section, edge (-1 / 1), marker, t}
func hit(p: Vector2) -> Dictionary:
	var out := {"kind": "none", "row": -1, "t": t_of(p.x)}
	if host == null or host.sequence == null:
		return out
	if p.y < RULER_H:
		out.kind = "ruler"
		return out
	if p.y < HEAD_H:
		for m in host.sequence.markers:
			if absf(x_of(m.time) - p.x) <= 6.0:
				out.kind = "marker"
				out["marker"] = m
				return out
		out.kind = "markers"
		return out
	var ri: int = host.rows.row_at(p.y - HEAD_H + scroll_y)
	out.row = ri
	if ri < 0:
		return out
	out.kind = "lane"
	var best := -1.0
	for k in row_keys(ri):
		var d := Vector2(k.x, k.y).distance_to(p)
		if d <= KEY_R + 2.0 and (best < 0.0 or d < best):
			best = d
			out.kind = "key"
			out["key"] = k.key
	if out.kind == "key":
		return out
	var r: Dictionary = host.rows.rows[ri]
	if r.kind != "track":
		return out
	for s in r.track.sections:
		if s == null:
			continue
		var rect := _section_rect(ri, s)
		if not rect.grow_individual(EDGE_PX, 0, EDGE_PX, 0).has_point(p):
			continue
		out["section"] = s
		var top_zone := p.y < rect.position.y + EASE_PX
		if absf(p.x - rect.position.x) <= EDGE_PX:
			out.kind = "ease" if top_zone else "edge"
			out["edge"] = -1
		elif absf(p.x - rect.end.x) <= EDGE_PX:
			out.kind = "ease" if top_zone else "edge"
			out["edge"] = 1
		elif top_zone and s.ease_in > 0.0 and absf(p.x - x_of(s.start + s.ease_in)) <= EDGE_PX:
			out.kind = "ease"
			out["edge"] = -1
		elif top_zone and s.ease_out > 0.0 and absf(p.x - x_of(s.end - s.ease_out)) <= EDGE_PX:
			out.kind = "ease"
			out["edge"] = 1
		else:
			out.kind = "section"
		return out
	return out


## Keys inside a rectangle (local coordinates).
func keys_in_rect(rect: Rect2) -> Array:
	var out: Array = []
	for ri in host.rows.rows.size():
		var top := row_top(ri)
		if top > rect.end.y or top + host.rows.rows[ri].h < rect.position.y:
			continue
		for k in row_keys(ri):
			if rect.has_point(Vector2(k.x, k.y)):
				out.append(k.key)
	return out


# --- snapping ---------------------------------------------------------------------------------------

## Snapped sequence time: frame grid, then the closest key, section edge, marker or the playhead
## within SNAP_PX.
func snap_time(t: float, exclude: Array = []) -> float:
	if host == null or not host.snap_on or host.sequence == null:
		return t
	var fps := float(host.sequence.fps)
	var best: float = roundf(t * fps) / fps
	var best_d := SNAP_PX / pps
	var cand: Array = [host.time, 0.0, host.sequence.length]
	for m in host.sequence.markers:
		cand.append(m.time)
	for ri in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[ri]
		if r.kind != "track":
			continue
		for s in r.track.sections:
			if s != null and not exclude.has(s):
				cand.append(s.start)
				cand.append(s.end)
		for k in row_keys(ri):
			var excluded := false
			for e in exclude:
				if e is Dictionary and Selection.same_key(e, k.key):
					excluded = true
					break
			if not excluded:
				cand.append(k.t)
	for c in cand:
		var d := absf(float(c) - t)
		if d < best_d:
			best_d = d
			best = float(c)
	return best


# --- input ------------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if host == null or host.sequence == null:
		return
	if event is InputEventKey and event.pressed:
		if _drag != "" and event.keycode == KEY_ESCAPE:
			_cancel_drag()
			accept_event()
			return
		if host.handle_key(event):
			accept_event()
		return
	if event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventMouseMotion:
		_mouse_motion(event)


func _mouse_button(e: InputEventMouseButton) -> void:
	if e.pressed:
		grab_focus()
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not e.pressed:
				return
			var dir := 1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if e.ctrl_pressed:
				var hx := x_of(host.time)
				zoom_at(1.15 if dir > 0 else 1.0 / 1.15, hx if hx >= 0.0 and hx <= size.x else e.position.x)
			elif e.shift_pressed:
				t0 -= dir * 60.0 / pps
				queue_redraw()
			else:
				set_scroll_y(scroll_y - dir * 40.0)
				host.scroll_changed()
			accept_event()
		MOUSE_BUTTON_MIDDLE:
			_drag = "pan" if e.pressed else ""
			_press_pos = e.position
			accept_event()
		MOUSE_BUTTON_RIGHT:
			if not e.pressed:
				return
			if _drag != "" and _drag != "pan":
				_cancel_drag()
			else:
				var h := hit(e.position)
				_select_for_menu(h)
				host.open_context_menu(h, get_screen_transform() * e.position)
			accept_event()
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				_press(e)
			else:
				_release(e)
			accept_event()


func _press(e: InputEventMouseButton) -> void:
	_press_pos = e.position
	_press_hit = hit(e.position)
	_press_t = _press_hit.t
	_alt = e.alt_pressed
	var additive := e.shift_pressed or e.ctrl_pressed
	var sel = host.sel
	match _press_hit.kind:
		"ruler":
			_drag = "scrub"
			host.scrub(maxf(0.0, _press_t))
		"marker":
			var m: CineMarker = _press_hit.marker
			if e.double_click:
				host.edit_marker(m)
				return
			if not sel.markers.has(m):
				sel.select_marker(m, additive)
				host.selection_changed()
			_drag = "pending:marker"
		"markers":
			if e.double_click:
				host.cmd.add_marker(snap_time(_press_t))
				return
			_drag = "scrub"
			host.scrub(maxf(0.0, _press_t))
		"key":
			var k: Dictionary = _press_hit.key
			if e.ctrl_pressed:
				sel.toggle_key(k)
			elif not sel.has_key(k):
				if not additive:
					sel.clear(false)
				sel.add_key(k)
			sel.track = k.track
			host.selection_changed()
			_drag = "pending:keys"
		"section":
			# A selected section moves when dragged. On an unselected one a drag box-selects keys
			# (sections often span the whole track) and a click selects it.
			var s: CineSection = _press_hit.section
			sel.track = host.rows.rows[_press_hit.row].track
			if e.double_click:
				host.section_double_clicked(s)
				return
			if sel.sections.has(s) and not e.ctrl_pressed:
				_drag = "pending:sections"
			else:
				_drag = "pending:box_or_section"
		"edge", "ease":
			sel.select_section(_press_hit.section, false)
			host.selection_changed()
			_drag = "pending:" + _press_hit.kind
		_:
			if not additive:
				sel.clear(false)
				host.selection_changed()
			if _press_hit.row >= 0:
				var r: Dictionary = host.rows.rows[_press_hit.row]
				if r.track != null:
					sel.track = r.track
				sel.binding = r.binding
				host.row_clicked(_press_hit.row)
			_drag = "pending:box"
	queue_redraw()


func _mouse_motion(e: InputEventMouseMotion) -> void:
	var sel = host.sel
	if _drag == "":
		_update_cursor(e.position)
		return
	if _drag == "pan":
		t0 -= (e.position.x - _press_pos.x) / pps
		set_scroll_y(scroll_y - (e.position.y - _press_pos.y))
		_press_pos = e.position
		host.scroll_changed()
		return
	if _drag == "scrub":
		host.scrub(clampf(snap_time(t_of(e.position.x)), 0.0, host.sequence.length))
		return
	if _drag.begins_with("pending:"):
		if e.position.distance_to(_press_pos) < DRAG_PX:
			return
		var kind := _drag.substr(8)
		if kind == "box_or_section":
			kind = "box"
			if not (Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL)):
				sel.clear(false)
		_start_drag(kind)
	_drag_step(e.position)


func _start_drag(kind: String) -> void:
	var cmd = host.cmd
	var sel = host.sel
	_drag = kind
	match kind:
		"keys":
			_drag_keys = sel.keys.duplicate()
			_drag_anchor = KeyOps.to_seq(_press_hit.key.section, float(_press_hit.key.t))
			_snap_exclude = _drag_keys
			cmd.begin("Duplicate keys" if _alt else "Move keys")
		"sections":
			_drag_anchor = (_press_hit.section as CineSection).start
			_snap_exclude = sel.sections.duplicate()
			cmd.begin("Move sections")
		"edge":
			_snap_exclude = [_press_hit.section]
			cmd.begin("Resize section")
		"ease":
			_snap_exclude = [_press_hit.section]
			cmd.begin("Section ease")
		"marker":
			_drag_anchor = (_press_hit.marker as CineMarker).time
			_snap_exclude = []
			cmd.begin("Move markers")
		"box":
			_box_rect = Rect2(_press_pos, Vector2.ZERO)


func _drag_step(p: Vector2) -> void:
	var cmd = host.cmd
	var sel = host.sel
	var t := t_of(p.x)
	match _drag:
		"keys":
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude) - _drag_anchor
			var moved: Array = cmd.move_keys_live(_drag_keys, dt, _alt)
			sel.keys = moved
			host.edited_live()
		"sections":
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude) - _drag_anchor
			var drow := int(round((p.y - _press_pos.y) / host.rows.LANE_H))
			cmd.move_sections_live(sel.sections, dt, drow)
			host.edited_live()
		"edge":
			cmd.resize_section_live(_press_hit.section, _press_hit.edge, snap_time(t, _snap_exclude))
			host.edited_live()
		"ease":
			cmd.ease_section_live(_press_hit.section, _press_hit.edge, snap_time(t, _snap_exclude))
			host.edited_live()
		"marker":
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude) - _drag_anchor
			cmd.move_markers_live(sel.markers, dt)
			host.edited_live()
		"box":
			_box_rect = Rect2(_press_pos, p - _press_pos).abs()
	queue_redraw()


func _release(e: InputEventMouseButton) -> void:
	var cmd = host.cmd
	var sel = host.sel
	match _drag:
		"keys", "sections", "edge", "ease", "marker":
			cmd.commit()
			if _drag == "keys":
				host.selection_changed()
		"box":
			var ks := keys_in_rect(_box_rect)
			if e.shift_pressed or e.ctrl_pressed:
				for k in ks:
					sel.add_key(k)
			else:
				sel.set_keys(ks)
			host.selection_changed()
		"pending:box_or_section":
			var s: CineSection = _press_hit.section
			if e.ctrl_pressed:
				sel.toggle_section(s)
			else:
				sel.select_section(s, e.shift_pressed)
			host.selection_changed()
		"pending:keys":
			# Click on a selected key without moving: select only it.
			if not (e.shift_pressed or e.ctrl_pressed):
				sel.clear(false)
				sel.add_key(_press_hit.key)
				host.selection_changed()
	_drag = ""
	_box_rect = Rect2()
	queue_redraw()


func _cancel_drag() -> void:
	if host.cmd.is_open():
		host.cmd.cancel()
		host.sel.prune(host.sequence)
	_drag = ""
	_box_rect = Rect2()
	queue_redraw()


func _select_for_menu(h: Dictionary) -> void:
	var sel = host.sel
	match h.kind:
		"key":
			if not sel.has_key(h.key):
				sel.clear(false)
				sel.add_key(h.key)
			sel.track = h.key.track
		"section", "edge", "ease":
			if not sel.sections.has(h.section):
				sel.select_section(h.section, false)
			sel.track = host.rows.rows[h.row].track
		"marker":
			if not sel.markers.has(h.marker):
				sel.select_marker(h.marker, false)
		"lane":
			var r: Dictionary = host.rows.rows[h.row]
			if r.track != null:
				sel.track = r.track
			sel.binding = r.binding
	host.selection_changed()
	queue_redraw()


func _update_cursor(p: Vector2) -> void:
	var h := hit(p)
	match h.kind:
		"edge", "ease":
			mouse_default_cursor_shape = Control.CURSOR_HSIZE
		"key", "marker":
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		"section":
			mouse_default_cursor_shape = Control.CURSOR_MOVE
		_:
			mouse_default_cursor_shape = Control.CURSOR_ARROW


# --- drawing ----------------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	if host == null or host.sequence == null:
		return
	var seq: CineSequence = host.sequence
	var font := get_theme_default_font()
	var fs := get_theme_default_font_size()
	var small := maxi(fs - 3, 9)
	# Lanes.
	for ri in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[ri]
		var top := row_top(ri)
		if top > size.y or top + r.h < HEAD_H:
			continue
		var col := C_BINDING if r.kind == "binding" or r.kind == "master" else (C_LANE if ri % 2 == 0 else C_LANE_ALT)
		if r.track != null and r.track == host.sel.track and r.kind == "track":
			col = col.lightened(0.06)
		draw_rect(Rect2(0, top, size.x, r.h), col)
		draw_line(Vector2(0, top + r.h - 0.5), Vector2(size.x, top + r.h - 0.5), Color(0, 0, 0, 0.3))
	# Grid lines at ruler ticks.
	var step := _tick_step()
	var first := floorf(t_of(0.0) / step) * step
	var tt := first
	while x_of(tt) < size.x:
		var x := x_of(tt)
		draw_line(Vector2(x, HEAD_H), Vector2(x, size.y), Color(1, 1, 1, 0.04))
		tt += step
	# Sections and keys.
	for ri in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[ri]
		var top := row_top(ri)
		if top > size.y or top + r.h < HEAD_H:
			continue
		if r.kind == "track":
			_draw_sections(ri, r, font, small)
		if r.kind == "channel":
			_draw_channel_curve(ri, r)
		for k in row_keys(ri):
			if k.x < -KEY_R or k.x > size.x + KEY_R:
				continue
			_draw_key(Vector2(k.x, k.y), k.color, host.sel.has_key(k.key), k.item)
	# Outside the sequence and the play range.
	var x_end := x_of(seq.length)
	if x_end < size.x:
		draw_rect(Rect2(x_end, HEAD_H, size.x - x_end, size.y), C_DIM)
	if x_of(0.0) > 0.0:
		draw_rect(Rect2(0, HEAD_H, x_of(0.0), size.y), C_DIM)
	if seq.play_range.y >= 0.0:
		var a := x_of(seq.play_range.x)
		var b := x_of(seq.play_range.y)
		draw_rect(Rect2(0, HEAD_H, maxf(a, 0.0), size.y), Color(0, 0, 0, 0.2))
		draw_rect(Rect2(b, HEAD_H, maxf(size.x - b, 0.0), size.y), Color(0, 0, 0, 0.2))
	# Marker lines.
	for m in seq.markers:
		var x := x_of(m.time)
		var mc: Color = C_SEL if host.sel.markers.has(m) else m.color
		draw_line(Vector2(x, HEAD_H), Vector2(x, size.y), Color(mc, 0.45), 1.0)
		if m.kind == CineMarker.Kind.LOOP_GATE:
			var xa := x_of(m.loop_from)
			draw_line(Vector2(xa, HEAD_H), Vector2(xa, size.y), Color(mc, 0.25), 1.0)
	# Box.
	if _drag == "box" and _box_rect.size != Vector2.ZERO:
		draw_rect(_box_rect, C_BOX)
		draw_rect(_box_rect, Color(C_BOX, 0.8), false)
	# Header.
	_draw_ruler(font, small, step)
	_draw_markers(font, small)
	# Playhead.
	var hx := x_of(host.time)
	draw_line(Vector2(hx, 0), Vector2(hx, size.y), C_HEAD, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(hx - 5, 0), Vector2(hx + 5, 0), Vector2(hx + 5, 8),
			Vector2(hx, 13), Vector2(hx - 5, 8)]), C_HEAD)


func _tick_step() -> float:
	var fps := float(host.sequence.fps)
	var frames := [1, 2, 5, 10, 15, 30, 60, 150, 300, 600, 1800]
	for f in frames:
		var s := float(f) / fps
		if s * pps >= 70.0:
			return s
	return float(frames.back()) / fps


func _draw_ruler(font: Font, fs: int, step: float) -> void:
	draw_rect(Rect2(0, 0, size.x, RULER_H), C_RULER)
	var fps := float(host.sequence.fps)
	var minor := step / 5.0
	var t := floorf(t_of(0.0) / minor) * minor
	var i := 0
	while x_of(t) < size.x:
		var x := x_of(t)
		var major := absf(fposmod(t + minor * 0.5, step) - minor * 0.5) < minor * 0.25
		draw_line(Vector2(x, RULER_H - (10.0 if major else 4.0)), Vector2(x, RULER_H), C_TICK)
		if major and t >= -1e-6:
			var label := str(int(round(t * fps))) if host.show_frames else ("%.2f" % t).trim_suffix("0").trim_suffix(".0")
			draw_string(font, Vector2(x + 3, RULER_H - 9), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_TICK)
		t += minor
		i += 1
		if i > 2000:
			break


func _draw_markers(font: Font, fs: int) -> void:
	draw_rect(Rect2(0, RULER_H, size.x, MARKER_H), C_RULER.lightened(0.04))
	for m in host.sequence.markers:
		var x := x_of(m.time)
		var col: Color = C_SEL if host.sel.markers.has(m) else m.color
		var y := RULER_H + 2.0
		if m.kind == CineMarker.Kind.LABEL:
			draw_colored_polygon(PackedVector2Array([Vector2(x, y), Vector2(x + 7, y + 3),
					Vector2(x, y + 7)]), col)
			draw_line(Vector2(x, y), Vector2(x, RULER_H + MARKER_H), col)
		else:
			# Gate: a padlock.
			draw_rect(Rect2(x - 4, y + 5, 8, 7), col)
			draw_arc(Vector2(x, y + 5), 3.0, PI, TAU, 8, col, 1.5)
			if m.kind == CineMarker.Kind.LOOP_GATE:
				draw_string(font, Vector2(x - 12, y + 11), "<", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		draw_string(font, Vector2(x + 7, y + 11), String(m.name), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 0.9))


func _draw_sections(ri: int, r: Dictionary, font: Font, fs: int) -> void:
	var tr: CineTrack = r.track
	var base: Color = TRACK_COLORS.get(tr.type_name(), Color(0.5, 0.45, 0.6))
	var info := CineRegistry.track_info(tr.type_name())
	if info.has("color"):
		base = info.color
	if tr.is_missing():
		base = Color(0.4, 0.4, 0.4)
	for s in tr.sections:
		if s == null:
			continue
		var rect := _section_rect(ri, s)
		if rect.end.x < 0 or rect.position.x > size.x:
			continue
		var selected: bool = host.sel.sections.has(s)
		var col := base.darkened(0.35) if not tr.muted else base.darkened(0.7)
		draw_rect(rect, Color(col, 0.85))
		draw_rect(rect, C_SEL if selected else base.lightened(0.1), false, 1.5 if selected else 1.0)
		# Ease ramps.
		if s.ease_in > 0.0:
			var xe := x_of(s.start + s.ease_in)
			draw_line(Vector2(rect.position.x, rect.end.y), Vector2(xe, rect.position.y), Color(1, 1, 1, 0.5), 1.0)
		if s.ease_out > 0.0:
			var xe := x_of(s.end - s.ease_out)
			draw_line(Vector2(xe, rect.position.y), Vector2(rect.end.x, rect.end.y), Color(1, 1, 1, 0.5), 1.0)
		if s.hold_until_done:
			var x := rect.end.x
			draw_rect(Rect2(x - 7, rect.position.y + 3, 2, rect.size.y - 6), C_SEL)
			draw_rect(Rect2(x - 4, rect.position.y + 3, 2, rect.size.y - 6), C_SEL)
		var label := tr.section_label(s)
		if label != "" and rect.size.x > 20:
			var lx := maxf(rect.position.x, 0.0) + 4.0
			draw_string(font, Vector2(lx, rect.position.y + rect.size.y * 0.5 + fs * 0.35), label,
					HORIZONTAL_ALIGNMENT_LEFT, maxf(rect.end.x - lx - 4.0, 10.0), fs, Color(C_TEXT, 0.8))


## A faint value curve under a channel row's keys, normalised to the row.
func _draw_channel_curve(ri: int, r: Dictionary) -> void:
	var top := row_top(ri)
	for s in r.track.sections:
		if s == null:
			continue
		var c: CineChannel = s.channels.get(r.channel)
		if c == null or c.key_count() < 2 or c.is_discrete():
			continue
		var lo := INF
		var hi := -INF
		for v in c.values:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		if hi - lo < 1e-9:
			continue
		var pts := PackedVector2Array()
		var x0 := maxf(x_of(s.start), 0.0)
		var x1 := minf(x_of(s.end), size.x)
		var x := x0
		while x <= x1:
			var v := c.sample(s.local_time(t_of(x)))
			pts.append(Vector2(x, top + r.h - 3.0 - (v - lo) / (hi - lo) * (r.h - 6.0)))
			x += 3.0
		if pts.size() > 1:
			draw_polyline(pts, Color(1, 1, 1, 0.18), 1.0)


func _draw_key(p: Vector2, col: Color, selected: bool, is_item: bool) -> void:
	var fill := C_SEL if selected else col
	if is_item:
		draw_circle(p, KEY_R, fill)
		draw_arc(p, KEY_R, 0, TAU, 12, Color(0, 0, 0, 0.6), 1.0)
		return
	var pts := PackedVector2Array([p + Vector2(0, -KEY_R), p + Vector2(KEY_R, 0), p + Vector2(0, KEY_R),
			p + Vector2(-KEY_R, 0)])
	draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	draw_polyline(pts, Color(0, 0, 0, 0.6), 1.0)
