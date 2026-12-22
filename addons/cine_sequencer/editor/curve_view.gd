@tool
extends Control
## The curve editor (DESIGN_EDITOR 10): float channels of the selected rows as graphs, over the
## lanes of the curve editor window's timeline (curve_window.gd: the ruler, the playhead and the
## time zoom stay the timeline's; the selection is the panel's sel.keys with a channel name).
##
## Mouse: click a key to select (Shift adds, Ctrl toggles); drag keys (Shift: one axis, Ctrl: the
## value snaps to the grid); drag a tangent handle of a selected cubic key (Alt: break it; a
## weighted side also changes its length); box select on empty space; Ctrl + click or double click
## on a curve adds a key. Wheel zooms the values, Ctrl + wheel the time, Shift + wheel pans the
## time; middle / right drag pans both; right click: the curve menu. Keys: F frames the selection,
## A everything (through the panel's shortcuts), N the normalized view (each curve fitted to 0..1;
## its range stays fixed during a drag). The legend (top left) hides a curve (click) or locks it
## (right click: drawn thin, not editable).
##
## host: the panel (duck typed): sequence, sel, cmd, time, snap_on, selection_changed(),
## open_curve_menu(screen_pos), handle_key(event) -> bool, edited_live().
## tl: the timeline (time axis: x_of, t_of, t0, pps, snap_time, ui_scale). Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Palette := preload("res://addons/cine_sequencer/editor/palette.gd")

const KEY_R := 4.5
const HANDLE_R := 4.0
const PICK_PX := 7.0
const DRAG_PX := 3.0
const SAMPLE_PX := 2.0
const LEGEND_H := 18.0
const AXIS_COLORS := {"x": Color(0.95, 0.35, 0.35), "y": Color(0.45, 0.9, 0.4), "z": Color(0.4, 0.6, 1.0),
		"w": Color(0.85, 0.85, 0.85), "r": Color(0.95, 0.35, 0.35), "g": Color(0.45, 0.9, 0.4),
		"b": Color(0.4, 0.6, 1.0), "a": Color(0.85, 0.85, 0.85)}
const OTHER_COLORS := [Color(1.0, 0.75, 0.3), Color(0.8, 0.5, 1.0), Color(0.3, 0.9, 0.9),
		Color(1.0, 0.5, 0.7), Color(0.7, 0.9, 0.4)]

var host: Object
var tl: Control
var pal: Dictionary = Palette.DEFAULTS.duplicate()

## [{track, section, name: StringName, label: String, color: Color, key: String}]
var curves: Array = []
## Curve key -> true: not drawn / not editable.
var hidden_curves: Dictionary = {}
var locked_curves: Dictionary = {}
var normalized := false
## Shown while there is no curve.
var empty_text := "Select a track, a channel or keys to see their curves"
## Value at the bottom edge and pixels per value unit (in normalized view: per 0..1).
var y0 := -1.0
var vps := 60.0

var _drag := ""      # "", pending, keys, tangent, box, pan, scrub
var _drag_t := 0.0   # the playhead when its drag started
var _press_pos := Vector2.ZERO
var _press_hit: Dictionary = {}
var _drag_keys: Array = []
var _press_val := 0.0           # display value of the pressed key at drag start
var _box := Rect2()
var _pan_from := Vector2.ZERO
var _pan_t0 := 0.0
var _pan_y0 := 0.0
var _legend_rects: Array = []   # [Rect2, curve key]
var _ranges: Dictionary = {}     # curve key -> Vector2(lo, hi) for the normalized view


func _init() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		pal = Palette.of(self)
		queue_redraw()


# --- curves -------------------------------------------------------------------------------------

## The curves for a selection: the float channels of the focused row (a binding: all its tracks; a
## track: its channels, or one group / channel of it) and of the selected channel keys (`keys`,
## null: sel.keys), one curve per section holding the channel.
static func curves_for(sel, seq: CineSequence, keys: Variant = null) -> Array:
	var want: Array = []   # [track, channel name]
	var add := func(t: CineTrack, n: StringName) -> void:
		for w in want:
			if w[0] == t and w[1] == n:
				return
		want.append([t, n])
	if sel.track != null:
		var sub: String = sel.sub
		for e in Rows.channel_entries(sel.track):
			if sub == "" or (sub.begins_with("g:") and e.group == sub.substr(2)) \
					or (sub.begins_with("c:") and String(e.name) == sub.substr(2)):
				add.call(sel.track, e.name)
	elif sel.binding != null:
		for t in (sel.tracks if sel.sub.begins_with("p:") else sel.binding.tracks):
			if t != null and not t is CineReferenceTrack:
				for e in Rows.channel_entries(t):
					add.call(t, e.name)
	for k in (sel.keys if keys == null else keys):
		if not k.item and k.channel != &"":
			add.call(k.track, k.channel)
	var out: Array = []
	var other := 0
	for w in want:
		var t: CineTrack = w[0]
		var n: StringName = w[1]
		var col: Color
		var sn := String(n)
		var dot := sn.rfind(".")
		var suffix := sn.substr(dot + 1) if dot >= 0 else ""
		if AXIS_COLORS.has(suffix):
			col = AXIS_COLORS[suffix]
		else:
			col = OTHER_COLORS[other % OTHER_COLORS.size()]
			other += 1
		var label := "%s %s" % [_track_label(t, seq), sn]
		var count := 0
		for s in t.sections:
			if s == null:
				continue
			var c: CineChannel = s.channels.get(n)
			if c == null or c.is_discrete():
				continue
			count += 1
			out.append({"track": t, "section": s, "name": n, "color": col,
					"label": label if count == 1 else "%s (%d)" % [label, count],
					"key": "%d/%d/%s" % [t.get_instance_id(), s.get_instance_id(), sn]})
	return out


static func _track_label(t: CineTrack, seq: CineSequence) -> String:
	if seq != null:
		for b in seq.all_bindings():
			if b.tracks.has(t):
				return "%s %s" % [b.name, t.display_name if t.display_name != "" else t.type_name()]
	return t.display_name if t.display_name != "" else t.type_name()


func set_curves(list: Array) -> void:
	var first := curves.is_empty()
	curves = list
	_update_ranges()
	if first and not curves.is_empty():
		frame_all(false)
	queue_redraw()


func _channel(cv: Dictionary) -> CineChannel:
	return (cv.section as CineSection).channels.get(cv.name)


func _update_ranges() -> void:
	_ranges.clear()
	for cv in curves:
		var c := _channel(cv)
		if c == null or c.key_count() == 0:
			_ranges[cv.key] = Vector2(0, 1)
			continue
		var lo := INF
		var hi := -INF
		var n := c.key_count()
		for i in n:
			lo = minf(lo, c.values[i])
			hi = maxf(hi, c.values[i])
			if i < n - 1:
				for k in range(1, 8):
					var v := c.sample(lerpf(c.times[i], c.times[i + 1], k / 8.0))
					lo = minf(lo, v)
					hi = maxf(hi, v)
		if hi - lo < 1e-6:
			lo -= 0.5
			hi += 0.5
		_ranges[cv.key] = Vector2(lo, hi)


## Display value of a channel value (normalized: 0..1 over the curve's range).
func disp(cv: Dictionary, v: float) -> float:
	if not normalized:
		return v
	var r: Vector2 = _ranges.get(cv.key, Vector2(0, 1))
	return (v - r.x) / maxf(r.y - r.x, 1e-9)


## Value units per display unit of a curve.
func scale_of(cv: Dictionary) -> float:
	if not normalized:
		return 1.0
	var r: Vector2 = _ranges.get(cv.key, Vector2(0, 1))
	return maxf(r.y - r.x, 1e-9)


func y_of(d: float) -> float:
	return size.y - (d - y0) * vps


func d_of(y: float) -> float:
	return y0 + (size.y - y) / vps


func _editable(cv: Dictionary) -> bool:
	return not hidden_curves.has(cv.key) and not locked_curves.has(cv.key)


# --- framing --------------------------------------------------------------------------------------

## Fits the values of the selected keys (or of everything) in the view; with_time also the time.
func frame_selection() -> void:
	var pts := _key_points(true)
	if pts.is_empty():
		frame_all()
		return
	_frame_points(pts, true)


func frame_all(with_time := true) -> void:
	_frame_points(_key_points(false), with_time)


func _key_points(selected_only: bool) -> Array:
	var out: Array = []
	for cv in curves:
		if hidden_curves.has(cv.key):
			continue
		var c := _channel(cv)
		if c == null:
			continue
		var s: CineSection = cv.section
		for i in c.key_count():
			if selected_only and not _is_selected(cv, c.times[i]):
				continue
			out.append(Vector2(KeyOps.to_seq(s, c.times[i]), disp(cv, c.values[i])))
		if not selected_only and c.key_count() > 0:
			var r: Vector2 = _ranges.get(cv.key, Vector2(0, 1))
			out.append(Vector2(KeyOps.to_seq(s, c.times[0]), disp(cv, r.x)))
			out.append(Vector2(KeyOps.to_seq(s, c.times[0]), disp(cv, r.y)))
	return out


func _frame_points(pts: Array, with_time: bool) -> void:
	if pts.is_empty():
		y0 = -0.1 if normalized else -1.0
		vps = maxf(size.y, 100.0) / (1.2 if normalized else 2.0)
		queue_redraw()
		return
	var lo := INF
	var hi := -INF
	var a := INF
	var b := -INF
	for p in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
		a = minf(a, p.x)
		b = maxf(b, p.x)
	if hi - lo < 1e-6:
		lo -= 0.5
		hi += 0.5
	var h := maxf(size.y - LEGEND_H * 2.0, 40.0)
	vps = h / ((hi - lo) * 1.15)
	y0 = lo - (hi - lo) * 0.075 - (size.y - h) * 0.5 / vps
	if with_time and tl != null and b > a:
		tl.frame_range(a, b)
	queue_redraw()


# --- drawing --------------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), pal.bg)
	if host == null or host.sequence == null or tl == null:
		return
	_draw_grid()
	var seq: CineSequence = host.sequence
	# Sequence bounds and the playhead.
	for t in [0.0, seq.length]:
		var x: float = tl.x_of(t)
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(pal.tick, 0.35))
	for cv in curves:
		if not hidden_curves.has(cv.key):
			_draw_curve(cv)
	for cv in curves:
		if not hidden_curves.has(cv.key):
			_draw_keys(cv)
	var hx: float = tl.x_of(host.time)
	draw_line(Vector2(hx, 0), Vector2(hx, size.y), pal.head, 1.5)
	if _drag == "box":
		draw_rect(_box, pal.box_fill)
		draw_rect(_box, pal.box_line, false)
	_draw_legend()
	if curves.is_empty():
		var font := get_theme_default_font()
		draw_string(font, Vector2(12, size.y * 0.5), empty_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, pal.dim_text)


func _grid_step() -> float:
	var target := 40.0 / vps
	var p := pow(10.0, floor(log(target) / log(10.0)))
	for m in [1.0, 2.0, 5.0, 10.0]:
		if p * m >= target:
			return p * m
	return p * 10.0


func _draw_grid() -> void:
	var step := _grid_step()
	var font := get_theme_default_font()
	var v: float = ceil(d_of(size.y) / step) * step
	var top := d_of(0.0)
	var guard := 0
	while v <= top and guard < 200:
		var y := y_of(v)
		var zero := absf(v) < step * 0.01
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(pal.tick, 0.35 if zero else 0.12))
		draw_string(font, Vector2(4, y - 2), _num(v, step), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, pal.dim_text)
		v += step
		guard += 1
	if normalized:
		draw_string(font, Vector2(size.x - 80, size.y - 6), "Normalized", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, pal.dim_text)


static func _num(v: float, step: float) -> String:
	var digits := clampi(int(ceil(-log(step) / log(10.0))), 0, 6)
	return ("%." + str(digits) + "f") % v


func _draw_curve(cv: Dictionary) -> void:
	var c := _channel(cv)
	if c == null:
		return
	var s: CineSection = cv.section
	var col: Color = cv.color
	var width := 1.0 if locked_curves.has(cv.key) else 1.6
	var pts := PackedVector2Array()
	var x := 0.0
	while x <= size.x + SAMPLE_PX:
		var t: float = tl.t_of(x)
		var lt := s.active_local_time(t)
		if is_nan(lt):
			if pts.size() > 1:
				draw_polyline(pts, col, width, true)
			pts.clear()
		else:
			pts.append(Vector2(x, y_of(disp(cv, c.sample(lt)))))
		x += SAMPLE_PX
	if pts.size() > 1:
		draw_polyline(pts, col, width, true)


func _draw_keys(cv: Dictionary) -> void:
	var c := _channel(cv)
	if c == null:
		return
	for i in c.key_count():
		var p := _key_pos(cv, i)
		if p.x < -KEY_R or p.x > size.x + KEY_R:
			continue
		var on := _is_selected(cv, c.times[i])
		if on and not locked_curves.has(cv.key):
			for side in [-1, 1]:
				var hp: Variant = _handle_pos(cv, i, side)
				if hp is Vector2:
					draw_line(p, hp, Color(pal.text, 0.7), 1.0, true)
					draw_circle(hp, HANDLE_R, pal.text)
		var r := KEY_R + (1.0 if on else 0.0)
		var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		draw_colored_polygon(pts, pal.accent if on else cv.color)
		pts.append(pts[0])
		draw_polyline(pts, pal.key_line, 1.0, true)


func _key_pos(cv: Dictionary, i: int) -> Vector2:
	var c := _channel(cv)
	var s: CineSection = cv.section
	return Vector2(tl.x_of(KeyOps.to_seq(s, c.times[i])), y_of(disp(cv, c.values[i])))


## Screen position of a key's tangent handle (side -1 in, 1 out), or null when that side has no
## cubic segment.
func _handle_pos(cv: Dictionary, i: int, side: int) -> Variant:
	var c := _channel(cv)
	var n := c.key_count()
	var s: CineSection = cv.section
	var w := 0.0
	var m := 0.0
	if side > 0:
		if i >= n - 1 or c.interps[i] != CineChannel.Interp.CUBIC:
			return null
		w = c.weight_out[i] if c.weight_out[i] > 0.0 else (c.times[i + 1] - c.times[i]) / 3.0
		m = c._slope_out(i)
	else:
		if i <= 0 or c.interps[i - 1] != CineChannel.Interp.CUBIC:
			return null
		w = c.weight_in[i] if c.weight_in[i] > 0.0 else (c.times[i] - c.times[i - 1]) / 3.0
		m = c._slope_in(i)
	var lt := c.times[i] + side * w
	var v := c.values[i] + side * m * w
	return Vector2(tl.x_of(KeyOps.to_seq(s, lt)), y_of(disp(cv, v)))


func _draw_legend() -> void:
	_legend_rects.clear()
	var font := get_theme_default_font()
	var x := 6.0
	var y := 4.0
	for cv in curves:
		var text: String = cv.label + (" (locked)" if locked_curves.has(cv.key) else "")
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 22.0
		if x + w > size.x - 6.0 and x > 6.0:
			x = 6.0
			y += LEGEND_H
		var r := Rect2(x, y, w, LEGEND_H - 3.0)
		var off := hidden_curves.has(cv.key)
		draw_rect(r, Color(pal.shade, 0.45))
		draw_rect(Rect2(x + 4, y + 4, 9, 7), Color(cv.color, 0.3 if off else 1.0))
		draw_string(font, Vector2(x + 17, y + 11), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
				Color(pal.text, 0.45 if off else 1.0))
		_legend_rects.append([r, cv.key])
		x += w + 4.0


# --- hit testing ------------------------------------------------------------------------------------

func _is_selected(cv: Dictionary, local_t: float) -> bool:
	for k in host.sel.keys:
		if k.section == cv.section and k.channel == cv.name and not k.item and absf(float(k.t) - local_t) < 1e-4:
			return true
	return false


## What is under a point: {kind: legend | handle | key | curve | none, cv, i, side, key}.
func hit(p: Vector2) -> Dictionary:
	for e in _legend_rects:
		if (e[0] as Rect2).has_point(p):
			return {"kind": "legend", "key": e[1]}
	for cv in curves:
		if not _editable(cv):
			continue
		var c := _channel(cv)
		for i in c.key_count():
			if not _is_selected(cv, c.times[i]):
				continue
			for side in [-1, 1]:
				var hp: Variant = _handle_pos(cv, i, side)
				if hp is Vector2 and (hp as Vector2).distance_to(p) <= PICK_PX:
					return {"kind": "handle", "cv": cv, "i": i, "side": side}
	var best := {}
	var best_d := PICK_PX
	for cv in curves:
		if hidden_curves.has(cv.key):
			continue
		var c := _channel(cv)
		for i in c.key_count():
			var d := _key_pos(cv, i).distance_to(p)
			if d <= best_d:
				best_d = d
				best = {"kind": "key", "cv": cv, "i": i}
	if not best.is_empty():
		return best
	for cv in curves:
		if not _editable(cv):
			continue
		var c := _channel(cv)
		var lt := (cv.section as CineSection).active_local_time(tl.t_of(p.x))
		if not is_nan(lt) and absf(y_of(disp(cv, c.sample(lt))) - p.y) <= PICK_PX:
			return {"kind": "curve", "cv": cv}
	return {"kind": "none"}


func _sel_key(cv: Dictionary, i: int) -> Dictionary:
	return Selection.key(cv.track, cv.section, _channel(cv).times[i], cv.name)


## Keys inside a screen rect.
func keys_in(r: Rect2) -> Array:
	var out: Array = []
	for cv in curves:
		if not _editable(cv):
			continue
		var c := _channel(cv)
		for i in c.key_count():
			if r.has_point(_key_pos(cv, i)):
				out.append(_sel_key(cv, i))
	return out


# --- input ------------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if host == null or host.sequence == null or tl == null:
		return
	if event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventMouseMotion:
		_mouse_motion(event)
	elif event is InputEventKey and event.pressed:
		if _key(event):
			accept_event()


func _mouse_button(e: InputEventMouseButton) -> void:
	if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var f := 1.15 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
		if e.ctrl_pressed:
			var t: float = tl.t_of(e.position.x)
			tl.pps = clampf(tl.pps * f, tl.PPS_MIN, tl.PPS_MAX)
			tl.t0 = t - e.position.x / tl.pps
			tl.queue_redraw()
		elif e.shift_pressed:
			tl.t0 += (-60.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 60.0) / tl.pps
			tl.queue_redraw()
		else:
			var d := d_of(e.position.y)
			vps = clampf(vps * f, 1e-4, 1e7)
			y0 = d - (size.y - e.position.y) / vps
		queue_redraw()
		accept_event()
		return
	if e.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
		if e.pressed:
			_drag = "pan"
			_press_pos = e.position
			_pan_from = e.position
			_pan_t0 = tl.t0
			_pan_y0 = y0
			_press_hit = hit(e.position)
		else:
			var moved := e.position.distance_to(_press_pos) > DRAG_PX
			_drag = ""
			if not moved and e.button_index == MOUSE_BUTTON_RIGHT:
				if _press_hit.get("kind") == "legend":
					_toggle(locked_curves, _press_hit.key)
				else:
					if _press_hit.get("kind") == "key" and _press_hit.i < _channel(_press_hit.cv).times.size() \
							and not _is_selected(_press_hit.cv, _channel(_press_hit.cv).times[_press_hit.i]):
						host.sel.keys = [_sel_key(_press_hit.cv, _press_hit.i)]
						host.selection_changed()
					host.open_curve_menu(get_screen_transform() * e.position)
		accept_event()
		return
	if e.button_index != MOUSE_BUTTON_LEFT:
		return
	if e.pressed:
		grab_focus()
		_press_pos = e.position
		_press_hit = hit(e.position)
		match _press_hit.kind:
			"legend":
				_toggle(hidden_curves, _press_hit.key)
				_drag = ""
			"handle":
				_drag = "tangent"
				host.cmd.begin("Edit tangent", UndoRedo.MERGE_DISABLE)
			"key":
				var k := _sel_key(_press_hit.cv, _press_hit.i)
				var on := _is_selected(_press_hit.cv, k.t)
				if e.ctrl_pressed:
					_set_selected(k, not on)
				elif e.shift_pressed:
					_set_selected(k, true)
				elif not on:
					host.sel.keys = [k]
					host.selection_changed()
				_drag = "pending" if _editable(_press_hit.cv) else ""
			"curve":
				if e.ctrl_pressed or e.double_click:
					_add_key_at(_press_hit.cv, e.position)
				_drag = ""
			_:
				if e.double_click:
					_drag = ""
				elif absf(e.position.x - tl.x_of(host.time)) <= tl.PLAYHEAD_LINE_PX * tl.ui_scale:
					# The playhead's line: scrub.
					_drag = "scrub"
					_drag_t = host.time
				else:
					_drag = "box"
					_box = Rect2(e.position, Vector2.ZERO)
					if not e.shift_pressed and not e.ctrl_pressed:
						host.sel.keys = []
						host.selection_changed()
		queue_redraw()
		accept_event()
		return
	# Release.
	match _drag:
		"keys", "tangent":
			host.cmd.commit()
			host.selection_changed()
		"box":
			var add := keys_in(_box.abs())
			host.sel.add_keys(add)
			host.selection_changed()
	_drag = ""
	queue_redraw()
	accept_event()


## Drops the running drag (the panel shows another sequence; it cancels the open edit).
func stop_drag() -> void:
	_drag = ""
	queue_redraw()


func _mouse_motion(e: InputEventMouseMotion) -> void:
	if (_drag == "keys" or _drag == "tangent") and not host.cmd.is_open():
		_drag = ""   # an undo ended the edit
	elif _drag == "pending" and _press_hit.i >= _channel(_press_hit.cv).times.size():
		_drag = ""   # the pressed key is gone
	match _drag:
		"":
			var on_head: bool = absf(e.position.x - tl.x_of(host.time)) <= tl.PLAYHEAD_LINE_PX * tl.ui_scale
			mouse_default_cursor_shape = Control.CURSOR_HSIZE if on_head and not hit(e.position).kind in ["legend", "handle", "key", "curve"] \
					else Control.CURSOR_ARROW
		"pan":
			var d := e.position - _pan_from
			tl.t0 = _pan_t0 - d.x / tl.pps
			y0 = _pan_y0 + d.y / vps
			tl.queue_redraw()
			queue_redraw()
		"pending":
			if e.position.distance_to(_press_pos) > DRAG_PX:
				_drag = "keys"
				_drag_keys = []
				for k in host.sel.keys:
					if not k.item and k.channel != &"" and _curve_of(k).size() > 0 and _editable(_curve_of(k)):
						_drag_keys.append(k)
				var pc := _channel(_press_hit.cv)
				_press_val = disp(_press_hit.cv, pc.values[_press_hit.i])
				host.cmd.begin("Move keys")
				_move_keys(e)
				host.edited_live()
		"keys":
			_move_keys(e)
			host.edited_live()
		"tangent":
			_move_tangent(e)
			host.edited_live()
		"scrub":
			var st: float = _drag_t + (e.position.x - _press_pos.x) / tl.pps
			host.scrub(clampf(tl.snap_time(st, [], true) if tl.snap_option("scrub") else st, 0.0, host.sequence.length))
			queue_redraw()
		"box":
			_box = Rect2(_press_pos, e.position - _press_pos)
			queue_redraw()


func _curve_of(k: Dictionary) -> Dictionary:
	for cv in curves:
		if cv.section == k.section and cv.name == k.channel:
			return cv
	return {}


func _move_keys(e: InputEventMouseMotion) -> void:
	var d := e.position - _press_pos
	if e.shift_pressed:
		if absf(d.x) > absf(d.y):
			d.y = 0.0
		else:
			d.x = 0.0
	var dt: float = d.x / tl.pps
	if host.get("snap_on") and d.x != 0.0:
		var start_t: float = _drag_anchor_t()
		dt = tl.snap_time(start_t + dt) - start_t
	var dd := -d.y / vps
	if e.ctrl_pressed and d.y != 0.0:
		# Value snap: the pressed key lands on the value grid.
		var step := _grid_step() * 0.5
		dd = roundf((_press_val + dd) / step) * step - _press_val
	var dv := {}
	for k in _drag_keys:
		var kcv := _curve_of(k)
		if not kcv.is_empty():
			dv[_channel(kcv)] = dd * scale_of(kcv)
	host.sel.keys = host.cmd.move_curve_keys_live(_drag_keys, dt, dv)
	queue_redraw()


## Sequence time of the pressed key at drag start (snapping moves it onto the grid).
func _drag_anchor_t() -> float:
	for k in _drag_keys:
		if k.section == _press_hit.cv.section and k.channel == _press_hit.cv.name:
			return KeyOps.to_seq(k.section, float(k.t))
	return tl.t_of(_press_pos.x)


func _move_tangent(e: InputEventMouseMotion) -> void:
	var cv: Dictionary = _press_hit.cv
	var c := _channel(cv)
	var i: int = _press_hit.i
	var side: int = _press_hit.side
	var s: CineSection = cv.section
	var k := _sel_key(cv, i)
	var lt := KeyOps.to_local(s, tl.t_of(e.position.x))
	var dt_l := (lt - c.times[i]) * side
	dt_l = maxf(dt_l, 1e-3)
	var v: float = d_of(e.position.y) * scale_of(cv) + ((_ranges.get(cv.key, Vector2.ZERO) as Vector2).x if normalized else 0.0)
	var slope := (v - c.values[i]) * side / dt_l
	var weighted := (c.weight_out[i] if side > 0 else c.weight_in[i]) > 0.0
	host.cmd.set_tangent_live(k, side, slope, dt_l if weighted else -1.0, e.alt_pressed)
	queue_redraw()


func _set_selected(k: Dictionary, on: bool, notify := true) -> void:
	var keys: Array = host.sel.keys.duplicate()
	for j in range(keys.size() - 1, -1, -1):
		if Selection.same_key(keys[j], k):
			keys.remove_at(j)
	if on:
		keys.append(k)
	host.sel.keys = keys
	if notify:
		host.selection_changed()


func _toggle(d: Dictionary, key: String) -> void:
	if d.has(key):
		d.erase(key)
	else:
		d[key] = true
	queue_redraw()


func _add_key_at(cv: Dictionary, p: Vector2) -> void:
	var s: CineSection = cv.section
	var t: float = tl.t_of(p.x)
	if host.get("snap_on"):
		t = tl.snap_time(t)
	var lt := s.active_local_time(t)
	if is_nan(lt):
		return
	var k: Dictionary = host.cmd.add_curve_key(cv.track, s, cv.name, t, _channel(cv).sample(lt))
	if not k.is_empty():
		host.sel.keys = [k]
		host.selection_changed()


## Curve view keys; the rest goes to the panel's shortcuts.
func _key(e: InputEventKey) -> bool:
	if e.ctrl_pressed or e.alt_pressed or e.meta_pressed:
		return host.handle_key(e)
	match e.keycode:
		KEY_N:
			set_normalized(not normalized)
			return true
	return host.handle_key(e)


func set_normalized(on: bool) -> void:
	normalized = on
	_update_ranges()
	frame_all(false)
