@tool
extends Control
## The timeline (DESIGN_EDITOR 5): ruler, marker strip, key lanes and section bars, all drawn by one
## _draw with its own hit testing. Every edit goes through host.cmd (commands.gd); drags revert and
## re-apply on each mouse move and commit one action on release.
##
## host: the panel (duck typed, so tests can use a stand-in): sequence, rows (rows.gd), sel
## (selection.gd), cmd (commands.gd), time, snap_on, show_frames, scrub(t), edited_live(),
## selection_changed(), open_context_menu(hit, screen_pos), handle_key(event) -> bool,
## scroll_changed(), edit_marker(m), section_double_clicked(s), row_clicked(row_index). Optional:
## key_here(hit) (a middle click on a lane keys its track at the mouse); snap_opts (a Dictionary of
## the snap menu's options, SNAP_DEFAULTS keys, a missing key counts as on);
## track_base(track) -> the value captured for the track when the preview started (the colours a
## gradient section does not key); thumbs (thumbnails.gd) for the Camera Cut row, without it the
## cuts are plain bars.
## Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")

## The ruler: the playhead's frame badge on top, the time labels at the bottom.
const RULER_H := 30.0
const MARKER_H := 16.0
const HEAD_H := RULER_H + MARKER_H
## Height of the playhead badge at the top of the ruler.
const BADGE_H := 15.0
const KEY_R := 5.0
const EDGE_PX := 5.0
const EASE_PX := 6.0
const SNAP_PX := 8.0
const DRAG_PX := 3.0
const GRADIENT_STEP := 3.0
const CHECKER := 6.0
const PPS_MIN := 2.0
const PPS_MAX := 5000.0
## Zoom per wheel tick (the wheel) and how fast the view eases toward the target (1 / s).
const ZOOM_STEP := 1.12
const ZOOM_SPEED := 18.0
## Rows scrolled per wheel tick, the same over the timeline and the outliner.
const WHEEL_PX := 40.0
## Seconds panned per wheel tick with Shift, in pixels.
const WHEEL_PAN_PX := 60.0
## Height of the playback range handles at the bottom of the ruler, and their grab half width.
const RANGE_HANDLE_H := 10.0
const RANGE_HANDLE_PX := 6.0
## Snap menu options (toolbar.gd) and their defaults: the frame grid, keys and section bounds (and
## the sequence bounds), markers, the playhead, snapping while scrubbing, the playhead following
## the grabbed key while keys are dragged (UE "snap playhead to dragged key").
const SNAP_DEFAULTS := {"frames": true, "keys": true, "markers": true, "playhead": true, "scrub": true,
		"follow_key": true}

const C_BG := Color(0.13, 0.14, 0.16)
const C_LANE := Color(0.16, 0.17, 0.2)
const C_LANE_ALT := Color(0.18, 0.19, 0.22)
const C_BINDING := Color(0.21, 0.23, 0.27)
const C_SUB := Color(0.19, 0.205, 0.24)
const C_RULER := Color(0.1, 0.1, 0.12)
const C_TICK := Color(0.55, 0.57, 0.62)
const C_TEXT := Color(0.85, 0.87, 0.9)
const C_DIM := Color(0.0, 0.0, 0.0, 0.35)
const C_HEAD := Color(0.95, 0.3, 0.25)
## Playback range start / end lines and handles (green / red as UE).
const C_RANGE_START := Color(0.3, 0.78, 0.38)
const C_RANGE_END := Color(0.85, 0.22, 0.22)
const C_SEL := Color(1.0, 0.85, 0.3)
const C_BOX := Color(0.4, 0.6, 1.0, 0.2)
## Line under the pinned rows.
const C_PIN_LINE := Color(1.0, 0.75, 0.3, 0.45)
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
	"Noise": Color(0.5, 0.45, 0.7),
	"Shake": Color(0.75, 0.4, 0.5),
	"Haptic": Color(0.4, 0.6, 0.75),
}

var host: Object
## Seconds at the left edge and pixels per second.
var t0 := -0.2
var pps := 100.0
var scroll_y := 0.0

var _drag := ""                 # "", scrub, box, keys, sections, resize, ease, marker, range, pan, pending
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _press_hit: Dictionary = {}
var _alt := false
var _box_rect := Rect2()
var _drag_keys: Array = []       # keys at drag start
var _drag_anchor := 0.0          # sequence time of the grabbed thing at drag start
var _drag_rows := 0
var _snap_exclude: Array = []
var _zoom_target := -1.0         # pixels per second the view eases toward, -1 when idle
var _zoom_x := 0.0
var _pan_button := MOUSE_BUTTON_NONE   # the button (right / middle) that holds the pan
var _pan_moved := false          # false until the mouse left DRAG_PX: a click, not a pan


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP


# --- coordinates ------------------------------------------------------------------------------------

func x_of(t: float) -> float:
	return (t - t0) * pps


func t_of(x: float) -> float:
	return t0 + x / pps


## Top of a row on screen. Pinned rows (rows.gd pinned_h) do not scroll.
func row_top(ri: int) -> float:
	return HEAD_H + host.rows.screen_y(ri, scroll_y)


## True when a row is out of view: below the panel, above the rows, or (a row that scrolls) under
## the pinned block.
func _row_hidden(ri: int) -> bool:
	var r: Dictionary = host.rows.rows[ri]
	var top := row_top(ri)
	var limit: float = HEAD_H if r.pinned else HEAD_H + host.rows.pinned_h
	return top > size.y or top + r.h <= limit


func content_height() -> float:
	return host.rows.height


## Fits [a, b] seconds in the view.
func frame_range(a: float, b: float) -> void:
	var w := maxf(size.x, 100.0)
	var span := maxf(b - a, 0.1)
	_zoom_target = -1.0
	pps = clampf((w - 40.0) / span, PPS_MIN, PPS_MAX)
	t0 = a - 20.0 / pps
	queue_redraw()


## Shows [a, b] seconds edge to edge (the range bar's fields and handles).
func set_view(a: float, b: float) -> void:
	_zoom_target = -1.0
	var w := maxf(size.x, 1.0)
	pps = clampf(w / maxf(b - a, 1e-3), PPS_MIN, PPS_MAX)
	t0 = a
	var th: Object = _thumbs()
	if th != null:
		th.poke()
	queue_redraw()


## Seconds at the right edge.
func view_end() -> float:
	return t_of(size.x)


## The playback range [a, b] in seconds: the whole sequence when none is set.
static func play_bounds(seq: CineSequence) -> Vector2:
	var a := clampf(seq.play_range.x, 0.0, seq.length)
	var b := seq.length if seq.play_range.y < 0.0 else clampf(seq.play_range.y, a, seq.length)
	return Vector2(a, b)


## The play_range value for [a, b]: clamped into the sequence, at least one frame long, and
## Vector2(-1, -1) ("whole sequence") when it covers the sequence.
static func range_value(a: float, b: float, seq: CineSequence) -> Vector2:
	var frame := 1.0 / float(maxi(seq.fps, 1))
	a = clampf(a, 0.0, maxf(seq.length - frame, 0.0))
	b = clampf(b, minf(a + frame, seq.length), seq.length)
	if a <= 1e-4 and b >= seq.length - 1e-4:
		return Vector2(-1, -1)
	return Vector2(a, b)


func zoom_at(factor: float, at_x: float) -> void:
	_zoom_target = -1.0
	set_process(false)
	_set_pps(pps * factor, at_x)


## Zoom over a few frames: the target compounds with every wheel tick, the view eases toward it and
## keeps the time under at_x in place.
func smooth_zoom_at(factor: float, at_x: float) -> void:
	var from := _zoom_target if _zoom_target > 0.0 else pps
	_zoom_target = clampf(from * factor, PPS_MIN, PPS_MAX)
	_zoom_x = at_x
	set_process(true)


func _set_pps(v: float, at_x: float) -> void:
	var th: Object = _thumbs()
	if th != null:
		th.poke()
	var t := t_of(at_x)
	pps = clampf(v, PPS_MIN, PPS_MAX)
	t0 = t - at_x / pps
	queue_redraw()


func _process(delta: float) -> void:
	if _zoom_target <= 0.0:
		set_process(false)
		return
	# Exponential ease in log space, so zooming in and out feel the same.
	var k := 1.0 - exp(-delta * ZOOM_SPEED)
	var v := exp(lerpf(log(pps), log(_zoom_target), k))
	if absf(log(v / _zoom_target)) < 0.002:
		v = _zoom_target
		_zoom_target = -1.0
	_set_pps(v, _zoom_x)


## Brings the playhead back into view when it left it (a jump, Stop, playback running past the
## edge): playback pages forward (the playhead near the left edge), a jump centres it. Not while
## the ruler is being dragged.
func follow_time(t: float, playing: bool) -> void:
	if _drag == "scrub" or size.x < 40.0:
		return
	var x := x_of(t)
	if x >= 0.0 and x <= size.x:
		return
	_zoom_target = -1.0
	if playing:
		t0 = t - 20.0 / pps   # page forward, or back to the start of a loop
	else:
		t0 = t - size.x * 0.5 / pps
	var th: Object = _thumbs()
	if th != null:
		th.poke()
	queue_redraw()


func set_scroll_y(v: float) -> void:
	scroll_y = clampf(v, 0.0, maxf(0.0, content_height() - (size.y - HEAD_H) + 20.0))
	queue_redraw()


## A wheel tick over the rows (the timeline and the outliner): scrolls them.
func wheel_scroll(e: InputEventMouseButton) -> void:
	var dir := -1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
	var amount := e.factor if e.factor > 0.0 else 1.0
	set_scroll_y(scroll_y + dir * WHEEL_PX * amount)
	host.scroll_changed()


## True for a section that covers the whole sequence (the usual single section of a Transform or
## Property track): a drag over it box-selects keys, it moves only once selected.
func spans_sequence(s: CineSection) -> bool:
	return s.start <= 1e-4 and s.end >= host.sequence.length - 1e-4


# --- keys of a row ----------------------------------------------------------------------------------

## Drawable keys of a row: [{key (selection entry), keys (every selection entry the mark stands
## for: the channels of a group row), x, y, color, item, t}]
func row_keys(ri: int) -> Array:
	var out: Array = []
	var r: Dictionary = host.rows.rows[ri]
	if not r.kind in ["track", "subtrack", "group", "channel"] or r.laned or r.off:
		return out
	var tr: CineTrack = r.track
	var top := row_top(ri)
	for s in tr.sections:
		if s == null or (r.kind == "subtrack" and s.row != r.lane):
			continue
		var y: float
		if r.kind == "track" and not r.single and not r.merged:
			y = top + (s.row + 0.5) * host.rows.LANE_H
		else:
			y = top + r.h * 0.5
		if r.kind == "channel":
			var c: CineChannel = s.channels.get(r.channel)
			if c != null:
				for i in c.key_count():
					_add_key(out, tr, s, c.times[i], r.channel, false, y, c.interps[i])
			continue
		if r.kind == "group":
			# One mark per key time of the group's channels; it stands for each of them.
			var members: Array = []
			for n in r.channels:
				if s.channels.has(n):
					members.append(n)
			for t in KeyOps.union_times(members.map(func(n): return s.channels[n])):
				var entries: Array = []
				var interp := CineChannel.Interp.LINEAR
				for n in members:
					var i := KeyOps.find_key(s.channels[n], t)
					if i >= 0:
						if entries.is_empty():
							interp = s.channels[n].interps[i]
						entries.append(Selection.key(tr, s, t, n, false))
				if not entries.is_empty():
					_add_key(out, tr, s, t, entries[0].channel, false, y, interp, entries)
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
		y: float, interp: int, entries: Array = []) -> void:
	var st := KeyOps.to_seq(s, lt)
	if st < s.start - 1e-4 or st > s.end + 1e-4:
		return
	var col: Color = Color(0.95, 0.9, 0.55) if is_item else INTERP_COLORS.get(interp, Color.WHITE)
	var k := Selection.key(tr, s, lt, ch, is_item)
	out.append({"key": k, "keys": entries if not entries.is_empty() else [k], "x": x_of(st), "y": y,
			"color": col, "item": is_item, "t": st})


func _section_rect(ri: int, s: CineSection) -> Rect2:
	# A track row stacks its section rows; a sub track row is one of them.
	# The Camera Cut row is one row: every cut fills it.
	var r: Dictionary = host.rows.rows[ri]
	var top: float = row_top(ri)
	var h: float = host.rows.LANE_H
	if r.single:
		h = r.h
	elif r.kind == "track":
		top += s.row * host.rows.LANE_H
	var x0 := x_of(s.start)
	var x1 := x_of(s.end)
	return Rect2(x0, top + 2.0, maxf(x1 - x0, 2.0), h - 4.0)


# --- hit testing ------------------------------------------------------------------------------------

## What is under a point: {kind: key | section | edge | ease | marker | ruler | markers | lane |
## none, row, key, keys (every entry the key mark stands for), section, edge (-1 / 1), marker, t}.
## ease: a top corner that sets a blend (ease in / out, the blend of a camera cut once its
## blending is on); a corner without one resizes like the edge below it.
func hit(p: Vector2) -> Dictionary:
	var out := {"kind": "none", "row": -1, "t": t_of(p.x)}
	if host == null or host.sequence == null:
		return out
	if p.y < RULER_H:
		out.kind = "ruler"
		if p.y >= RULER_H - RANGE_HANDLE_H:
			var pb := play_bounds(host.sequence)
			var ds := absf(p.x - x_of(pb.x))
			var de := absf(p.x - x_of(pb.y))
			if minf(ds, de) <= RANGE_HANDLE_PX:
				out.kind = "range"
				out["edge"] = -1 if ds < de or (ds == de and p.x < x_of(pb.x)) else 1
		return out
	if p.y < HEAD_H:
		for m in host.sequence.markers:
			if absf(x_of(m.time) - p.x) <= 6.0:
				out.kind = "marker"
				out["marker"] = m
				return out
		out.kind = "markers"
		return out
	var ri: int = host.rows.row_at_screen(p.y - HEAD_H, scroll_y)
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
			out["keys"] = k.keys
	if out.kind == "key":
		return out
	var r: Dictionary = host.rows.rows[ri]
	var tr: CineTrack = r.track
	# The section drawn last is on top.
	var secs: Array = Rows.row_sections(r)
	secs.reverse()
	for s in secs:
		var rect := _section_rect(ri, s)
		if not rect.grow_individual(EDGE_PX, 0, EDGE_PX, 0).has_point(p):
			continue
		out["section"] = s
		var top_zone := p.y < rect.position.y + EASE_PX
		var blend_in := Commands.blend_len(tr, s, -1)
		var blend_out := Commands.blend_len(tr, s, 1)
		if absf(p.x - rect.position.x) <= EDGE_PX:
			out.kind = "ease" if top_zone and Commands.can_blend(tr, s, -1) else "edge"
			out["edge"] = -1
		elif absf(p.x - rect.end.x) <= EDGE_PX:
			out.kind = "ease" if top_zone and Commands.can_blend(tr, s, 1) else "edge"
			out["edge"] = 1
		elif top_zone and blend_in > 0.0 and absf(p.x - x_of(s.start + blend_in)) <= EDGE_PX:
			out.kind = "ease"
			out["edge"] = -1
		elif top_zone and blend_out > 0.0 and absf(p.x - x_of(s.end - blend_out)) <= EDGE_PX:
			out.kind = "ease"
			out["edge"] = 1
		else:
			out.kind = "section"
		return out
	return out


## Keys inside a rectangle (local coordinates).
func keys_in_rect(rect: Rect2) -> Array:
	var out: Array = []
	var pin_end: float = HEAD_H + host.rows.pinned_h
	for ri in host.rows.rows.size():
		var top := row_top(ri)
		if top > rect.end.y or top + host.rows.rows[ri].h < rect.position.y:
			continue
		var pinned: bool = host.rows.rows[ri].pinned
		for k in row_keys(ri):
			if not rect.has_point(Vector2(k.x, k.y)) or (not pinned and k.y < pin_end):
				continue
			for e in k.keys:
				var known := false
				for o in out:
					if Selection.same_key(o, e):
						known = true
						break
				if not known:
					out.append(e)
	return out


# --- snapping ---------------------------------------------------------------------------------------

## True when a snap menu option is on (host.snap_opts, SNAP_DEFAULTS).
func snap_option(n: String) -> bool:
	var o: Variant = host.get("snap_opts") if host != null else null
	return bool(o.get(n, SNAP_DEFAULTS.get(n, true))) if o is Dictionary else bool(SNAP_DEFAULTS.get(n, true))


## Snapped sequence time, by the snap options: frame grid, then the closest key, section edge,
## marker or the playhead within SNAP_PX. exclude: keys (selection entries), sections and markers
## that are no target (the dragged ones). The playhead is no target while it follows dragged keys.
func snap_time(t: float, exclude: Array = []) -> float:
	if host == null or not host.snap_on or host.sequence == null:
		return t
	var fps := float(host.sequence.fps)
	var best: float = roundf(t * fps) / fps if snap_option("frames") else t
	var best_d := SNAP_PX / pps
	var cand: Array = []
	if snap_option("playhead") and not (_drag == "keys" and snap_option("follow_key")):
		cand.append(host.time)
	if snap_option("markers"):
		for m in host.sequence.markers:
			if not exclude.has(m):
				cand.append(m.time)
	var keys := snap_option("keys")
	if keys:
		cand.append(0.0)
		cand.append(host.sequence.length)
	for ri in host.rows.rows.size():
		if not keys:
			break
		var r: Dictionary = host.rows.rows[ri]
		if r.kind != "track" and r.kind != "subtrack":
			continue
		for s in Rows.row_sections(r):
			if not exclude.has(s):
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


# --- playhead jumps ---------------------------------------------------------------------------------

## Times the playhead can jump to: keys of the shown rows, section starts / ends, markers.
func nav_times(keys := true, bounds := true, markers := true) -> Array:
	var out: Array = []
	if host == null or host.sequence == null:
		return out
	if markers:
		for m in host.sequence.markers:
			out.append(m.time)
	for ri in host.rows.rows.size():
		if bounds:
			for s in Rows.row_sections(host.rows.rows[ri]):
				out.append(s.start)
				out.append(s.end)
		if keys:
			for k in row_keys(ri):
				out.append(k.t)
	return out


## The closest time after (dir > 0) or before `from`, INF when there is none.
static func next_time(cands: Array, from: float, dir: int) -> float:
	var best := INF
	for c in cands:
		var d := (float(c) - from) * signf(dir)
		if d > 1e-4 and d < absf(best - from):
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
			# As UE: the wheel scrolls the rows, Shift + wheel pans in time, Ctrl + wheel zooms
			# around the playhead. e.factor is the wheel amount (fractional on touchpads, 1 on a mouse).
			var dir := 1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			var amount := e.factor if e.factor > 0.0 else 1.0
			if e.ctrl_pressed or e.meta_pressed:
				var hx := x_of(host.time)
				smooth_zoom_at(pow(ZOOM_STEP, dir * amount), hx if hx >= 0.0 and hx <= size.x else e.position.x)
			elif e.shift_pressed:
				t0 -= dir * amount * WHEEL_PAN_PX / pps
				queue_redraw()
			else:
				wheel_scroll(e)
			accept_event()
		MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if e.pressed:
				var amount := e.factor if e.factor > 0.0 else 1.0
				t0 += (1.0 if e.button_index == MOUSE_BUTTON_WHEEL_RIGHT else -1.0) * amount * WHEEL_PAN_PX / pps
				queue_redraw()
			accept_event()
		MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
			_pan_press(e)
			accept_event()
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				_press(e)
			else:
				_release(e)
			accept_event()


## Right and middle button. A drag pans both axes. Without a drag (the mouse stayed inside DRAG_PX)
## the release of the right button opens the context menu and the middle button keys the lane
## under the mouse. A right press during a drag cancels the drag.
func _pan_press(e: InputEventMouseButton) -> void:
	if e.pressed:
		if _drag != "" and _drag != "pan":
			if e.button_index == MOUSE_BUTTON_RIGHT:
				_cancel_drag()
			return
		_drag = "pan"
		_pan_button = e.button_index
		_pan_moved = false
		_press_pos = e.position
		return
	if _drag != "pan" or _pan_button != e.button_index:
		return
	_drag = ""
	if _pan_moved:
		return
	var h := hit(e.position)
	if e.button_index == MOUSE_BUTTON_RIGHT:
		_select_for_menu(h)
		host.open_context_menu(h, get_screen_transform() * e.position)
	elif h.kind in ["lane", "section", "edge", "ease"] and host.has_method("key_here"):
		host.key_here(h)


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
		"range":
			_drag = "pending:range"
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
				for x in _press_hit.keys:
					sel.toggle_key(x)
			elif not sel.has_key(k):
				if not additive:
					sel.clear(false)
				for x in _press_hit.keys:
					sel.add_key(x)
			sel.track = k.track
			host.selection_changed()
			_drag = "pending:keys"
		"section":
			# A section moves when dragged (as UE). The exception is an unselected section that covers
			# the whole sequence: a drag over it box-selects keys and a click selects it.
			var s: CineSection = _press_hit.section
			sel.track = host.rows.rows[_press_hit.row].track
			if e.double_click:
				host.section_double_clicked(s)
				return
			if sel.sections.has(s) and not e.ctrl_pressed:
				_drag = "pending:sections"
			elif not e.ctrl_pressed and (host.rows.rows[_press_hit.row].kind == "subtrack" or not spans_sequence(s)):
				# A bounded section (a clip on a sub track too) is picked up at once.
				sel.select_section(s, e.shift_pressed)
				host.selection_changed()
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
		if not _pan_moved:
			if e.position.distance_to(_press_pos) < DRAG_PX:
				return
			_pan_moved = true
		t0 -= (e.position.x - _press_pos.x) / pps
		set_scroll_y(scroll_y - (e.position.y - _press_pos.y))
		_press_pos = e.position
		host.scroll_changed()
		return
	if _drag == "scrub":
		var st := t_of(e.position.x)
		host.scrub(clampf(snap_time(st) if snap_option("scrub") else st, 0.0, host.sequence.length))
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
			_snap_exclude = sel.markers.duplicate()
			cmd.begin("Move markers")
		"range":
			_snap_exclude = []
			cmd.begin("Playback range")
		"box":
			_box_rect = Rect2(_press_pos, Vector2.ZERO)


func _drag_step(p: Vector2) -> void:
	var cmd = host.cmd
	var sel = host.sel
	var t := t_of(p.x)
	match _drag:
		"keys":
			# Not a target: the keys as they were and where the drag has them now.
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude + sel.keys) - _drag_anchor
			var moved: Array = cmd.move_keys_live(_drag_keys, dt, _alt)
			sel.keys = moved
			host.edited_live()
			if snap_option("follow_key"):
				# The playhead shows the pose at the grabbed key (UE "snap playhead to dragged key").
				host.scrub(clampf(_drag_anchor + dt, 0.0, host.sequence.length))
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
		"range":
			var pb := play_bounds(host.sequence)
			var st := snap_time(t, _snap_exclude)
			var v := range_value(st, pb.y, host.sequence) if _press_hit.edge < 0 \
					else range_value(pb.x, st, host.sequence)
			cmd.set_props_live(host.sequence, {"play_range": v})
			host.edited_live()
		"box":
			_box_rect = Rect2(_press_pos, p - _press_pos).abs()
	queue_redraw()


func _release(e: InputEventMouseButton) -> void:
	var cmd = host.cmd
	var sel = host.sel
	match _drag:
		"keys", "sections", "edge", "ease", "marker", "range":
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
				for x in _press_hit.keys:
					sel.add_key(x)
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
				for x in h.keys:
					sel.add_key(x)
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
		"edge", "ease", "range":
			mouse_default_cursor_shape = Control.CURSOR_HSIZE
		"key", "marker":
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		"section":
			var s: CineSection = h.section
			var grabs: bool = host.sel.sections.has(s) or host.rows.rows[h.row].kind == "subtrack" or not spans_sequence(s)
			mouse_default_cursor_shape = Control.CURSOR_MOVE if grabs else Control.CURSOR_ARROW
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
	var th: Object = _thumbs()
	if th != null:
		th.begin_draw()
	var step := _tick_step()
	# Rows that scroll, then the pinned block over them.
	_draw_rows(false, font, small, step)
	var pin_h: float = host.rows.pinned_h
	if pin_h > 0.0:
		draw_rect(Rect2(0, HEAD_H, size.x, pin_h), C_BG)
		_draw_rows(true, font, small, step)
		draw_line(Vector2(0, HEAD_H + pin_h - 1.0), Vector2(size.x, HEAD_H + pin_h - 1.0), C_PIN_LINE, 2.0)
	# Outside the sequence and the play range.
	var x_end := x_of(seq.length)
	if x_end < size.x:
		draw_rect(Rect2(x_end, HEAD_H, size.x - x_end, size.y), C_DIM)
	if x_of(0.0) > 0.0:
		draw_rect(Rect2(0, HEAD_H, x_of(0.0), size.y), C_DIM)
	var pb := play_bounds(seq)
	var xa := x_of(pb.x)
	var xb := x_of(pb.y)
	if seq.play_range.y >= 0.0:
		draw_rect(Rect2(0, HEAD_H, maxf(xa, 0.0), size.y), Color(0, 0, 0, 0.25))
		draw_rect(Rect2(xb, HEAD_H, maxf(size.x - xb, 0.0), size.y), Color(0, 0, 0, 0.25))
	# Marker lines.
	for m in seq.markers:
		var x := x_of(m.time)
		var mc: Color = C_SEL if host.sel.markers.has(m) else m.color
		draw_line(Vector2(x, HEAD_H), Vector2(x, size.y), Color(mc, 0.45), 1.0)
		if m.kind == CineMarker.Kind.LOOP_GATE:
			var xl := x_of(m.loop_from)
			draw_line(Vector2(xl, HEAD_H), Vector2(xl, size.y), Color(mc, 0.25), 1.0)
	# Box.
	if _drag == "box" and _box_rect.size != Vector2.ZERO:
		draw_rect(_box_rect, C_BOX)
		draw_rect(_box_rect, Color(C_BOX, 0.8), false)
	# Header, then the playback range lines (green start, red end) with their handles in the ruler.
	_draw_ruler(font, small, step)
	_draw_markers(font, small)
	draw_line(Vector2(xa, RULER_H - RANGE_HANDLE_H), Vector2(xa, size.y), Color(C_RANGE_START, 0.8), 1.0)
	draw_line(Vector2(xb, RULER_H - RANGE_HANDLE_H), Vector2(xb, size.y), Color(C_RANGE_END, 0.8), 1.0)
	var hy := RULER_H - RANGE_HANDLE_H
	draw_colored_polygon(PackedVector2Array([Vector2(xa, hy), Vector2(xa + RANGE_HANDLE_PX, hy),
			Vector2(xa + RANGE_HANDLE_PX, RULER_H - 4.0), Vector2(xa, RULER_H)]), C_RANGE_START)
	draw_colored_polygon(PackedVector2Array([Vector2(xb, hy), Vector2(xb - RANGE_HANDLE_PX, hy),
			Vector2(xb - RANGE_HANDLE_PX, RULER_H - 4.0), Vector2(xb, RULER_H)]), C_RANGE_END)
	# Playhead: a line, and on top of the ruler a badge with the current frame (seconds when the
	# toolbar shows seconds).
	var hx := x_of(host.time)
	draw_line(Vector2(hx, BADGE_H), Vector2(hx, size.y), C_HEAD, 1.5)
	var label := time_label(host.time, float(seq.fps), host.show_frames) if host.show_frames \
			else "%.2f" % host.time
	var bfs := maxi(small - 1, 8)
	var bw := maxf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x + 8.0, 14.0)
	var badge := Rect2(hx - bw * 0.5, 1.0, bw, BADGE_H - 4.0)
	draw_rect(badge, C_HEAD)
	draw_colored_polygon(PackedVector2Array([Vector2(hx - 3.5, badge.end.y), Vector2(hx + 3.5, badge.end.y),
			Vector2(hx, BADGE_H)]), C_HEAD)
	draw_string(font, Vector2(badge.position.x, badge.position.y + badge.size.y * 0.5 + bfs * 0.36), label,
			HORIZONTAL_ALIGNMENT_CENTER, bw, bfs, Color.WHITE)


func _tick_step() -> float:
	var fps := float(host.sequence.fps)
	var frames := [1, 2, 5, 10, 15, 30, 60, 150, 300, 600, 1800]
	for f in frames:
		var s := float(f) / fps
		if s * pps >= 70.0:
			return s
	return float(frames.back()) / fps


## Time labels at the bottom of the ruler, each with a short tick (no minor ticks); the top part
## is left to the playhead badge.
func _draw_ruler(font: Font, fs: int, step: float) -> void:
	draw_rect(Rect2(0, 0, size.x, RULER_H), C_RULER)
	var fps := float(host.sequence.fps)
	var lfs := maxi(fs - 1, 8)
	# Ticks by integer index (no float drift), negative times too.
	var k := int(floorf(t_of(0.0) / step))
	for _i in 2000:
		var t := k * step
		var x := x_of(t)
		if x >= size.x:
			break
		draw_line(Vector2(x, RULER_H - 6.0), Vector2(x, RULER_H), C_TICK)
		draw_string(font, Vector2(x + 3, RULER_H - 3), time_label(t, fps, host.show_frames),
				HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, C_TICK)
		k += 1


## Ruler label: whole frames, or seconds with up to two decimals. Zero is "0", never "-0".
static func time_label(t: float, fps: float, frames: bool) -> String:
	if frames:
		var f := int(round(t * fps))
		return str(f)
	var c := int(round(t * 100.0))
	if c == 0:
		return "0"
	var txt := "%.2f" % (c / 100.0)
	return txt.trim_suffix("0").trim_suffix("0").trim_suffix(".")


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


## Lanes, grid lines, sections and keys of the pinned rows or of the others.
func _draw_rows(pinned: bool, font: Font, small: int, step: float) -> void:
	var top_limit: float = HEAD_H if pinned else HEAD_H + host.rows.pinned_h
	for ri in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[ri]
		if r.pinned != pinned or _row_hidden(ri):
			continue
		var top := row_top(ri)
		# Same tiers as the outliner: top level, the rows right below it, deeper rows (striped).
		var col := C_LANE if ri % 2 == 0 else C_LANE_ALT
		match Rows.tier(r):
			0:
				col = C_BINDING
			1:
				col = C_SUB
		if r.kind != "binding" and host.sel.row_selected(r):
			col = col.lightened(0.06)
		if r.off:
			col = col.darkened(0.25)
		draw_rect(Rect2(0, top, size.x, r.h), col)
		draw_line(Vector2(0, top + r.h - 0.5), Vector2(size.x, top + r.h - 0.5), Color(0, 0, 0, 0.3))
	# Grid lines at ruler ticks.
	var y_end: float = HEAD_H + host.rows.pinned_h if pinned else size.y
	var tt := floorf(t_of(0.0) / step) * step
	while x_of(tt) < size.x:
		var x := x_of(tt)
		draw_line(Vector2(x, top_limit), Vector2(x, y_end), Color(1, 1, 1, 0.04))
		tt += step
	for ri in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[ri]
		if r.pinned != pinned or _row_hidden(ri):
			continue
		if r.kind == "track" or r.kind == "subtrack":
			_draw_sections(ri, r, font, small)
		if r.kind == "channel" and not r.off:
			_draw_channel_curve(ri, r)
		for k in row_keys(ri):
			if k.x < -KEY_R or k.x > size.x + KEY_R:
				continue
			_draw_key(Vector2(k.x, k.y), k.color, host.sel.has_key(k.key), k.item)


func _draw_sections(ri: int, r: Dictionary, font: Font, fs: int) -> void:
	var tr: CineTrack = r.track
	var base: Color = TRACK_COLORS.get(tr.type_name(), Color(0.5, 0.45, 0.6))
	var info := CineRegistry.track_info(tr.type_name())
	if info.has("color"):
		base = info.color
	if tr.is_missing():
		base = Color(0.4, 0.4, 0.4)
	var tint: Variant = host.track_base(tr) if host.has_method("track_base") else null
	if r.merged:
		if r.off:
			return
		# A collapsed laned track: one bar per span its sub tracks' clips cover.
		var top := row_top(ri)
		for sp in Rows.merged_spans(tr):
			var x0 := x_of(sp[0])
			var x1 := x_of(sp[1])
			if x1 < 0 or x0 > size.x:
				continue
			var rect := Rect2(x0, top + 2.0, maxf(x1 - x0, 2.0), r.h - 4.0)
			draw_rect(rect, Color(base.darkened(0.35 if not r.frozen else 0.5), 0.85))
			draw_rect(rect, base.lightened(0.1), false, 1.0)
		return
	for s in Rows.row_sections(r):
		var rect := _section_rect(ri, s)
		if rect.end.x < 0 or rect.position.x > size.x:
			continue
		var selected: bool = host.sel.sections.has(s)
		var col := base.darkened(0.35) if not r.frozen else base.darkened(0.5)
		var gradient := _draw_gradient(tr, s, rect, tint)
		if not gradient:
			draw_rect(rect, Color(col, 0.85))
		var thumbs: bool = r.single and _draw_thumbs(s, rect)
		draw_rect(rect, C_SEL if selected else base.lightened(0.1), false, 1.5 if selected else 1.0)
		# Blend ramps: the part of the bar the blend has not reached yet is shaded.
		var blend_in := Commands.blend_len(tr, s, -1)
		var blend_out := Commands.blend_len(tr, s, 1)
		if blend_in > 0.0:
			var xe := minf(x_of(s.start + blend_in), rect.end.x)
			if xe - rect.position.x >= 1.0:
				draw_colored_polygon(PackedVector2Array([rect.position, Vector2(xe, rect.position.y),
						Vector2(rect.position.x, rect.end.y)]), Color(0, 0, 0, 0.4))
			draw_line(Vector2(rect.position.x, rect.end.y), Vector2(xe, rect.position.y), Color(1, 1, 1, 0.6), 1.0)
		if blend_out > 0.0:
			var xe := maxf(x_of(s.end - blend_out), rect.position.x)
			if rect.end.x - xe >= 1.0:
				draw_colored_polygon(PackedVector2Array([Vector2(xe, rect.position.y),
						Vector2(rect.end.x, rect.position.y), rect.end]), Color(0, 0, 0, 0.4))
			draw_line(Vector2(xe, rect.position.y), Vector2(rect.end.x, rect.end.y), Color(1, 1, 1, 0.6), 1.0)
		# Blend handles at the top corners: clips, selected sections, cuts with blending on.
		if rect.size.x > 14.0 and (selected or r.kind == "subtrack" or tr is CineCameraCutTrack):
			var hc := Color(1, 1, 1, 0.85 if selected else 0.45)
			if Commands.can_blend(tr, s, -1):
				var hx := clampf(x_of(s.start + blend_in), rect.position.x, rect.end.x - EASE_PX)
				draw_colored_polygon(PackedVector2Array([Vector2(hx, rect.position.y),
						Vector2(hx + EASE_PX, rect.position.y), Vector2(hx, rect.position.y + EASE_PX)]), hc)
			if Commands.can_blend(tr, s, 1):
				var hx := clampf(x_of(s.end - blend_out), rect.position.x + EASE_PX, rect.end.x)
				draw_colored_polygon(PackedVector2Array([Vector2(hx, rect.position.y),
						Vector2(hx - EASE_PX, rect.position.y), Vector2(hx, rect.position.y + EASE_PX)]), hc)
		if gradient:
			continue
		if s.hold_until_done:
			var x := rect.end.x
			draw_rect(Rect2(x - 7, rect.position.y + 3, 2, rect.size.y - 6), C_SEL)
			draw_rect(Rect2(x - 4, rect.position.y + 3, 2, rect.size.y - 6), C_SEL)
		var label := tr.section_label(s)
		if label != "" and rect.size.x > 20:
			var lx := maxf(rect.position.x, 0.0) + 4.0
			var max_w := maxf(rect.end.x - lx - 4.0, 10.0)
			if thumbs:
				# Over the pictures: top left, on a dark plate.
				var tw := minf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, max_w)
				draw_rect(Rect2(lx - 3.0, rect.position.y + 1.0, tw + 6.0, fs + 4.0), Color(0, 0, 0, 0.6))
				draw_string(font, Vector2(lx, rect.position.y + 1.0 + fs), label, HORIZONTAL_ALIGNMENT_LEFT,
						max_w, fs, C_TEXT)
			else:
				draw_string(font, Vector2(lx, rect.position.y + rect.size.y * 0.5 + fs * 0.35), label,
						HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, Color(C_TEXT, 0.8))


func _thumbs() -> Object:
	return host.get("thumbs") if host != null else null


## Fills a cut with thumbnails of what its camera sees, side by side from its start (UE Sequencer
## style), each at the time under its middle. False without a thumbnail renderer.
func _draw_thumbs(s: CineSection, rect: Rect2) -> bool:
	var th: Object = _thumbs()
	if th == null:
		return false
	var inner := rect.grow(-1.0)
	var h := inner.size.y
	var w := maxf(h * th.aspect(), 4.0)
	var fps := float(host.sequence.fps)
	var i := maxi(0, int(floorf(-inner.position.x / w)))
	var x := inner.position.x + i * w
	var x_end := minf(inner.end.x, size.x)
	while x < x_end:
		var tw := minf(w, inner.end.x - x)
		var t := clampf(t_of(x + tw * 0.5), s.start, s.end)
		var frame := int(round(t * fps))
		var tex: Texture2D = th.texture(s, frame, clampf(frame / fps, s.start, s.end))
		var dst := Rect2(x, inner.position.y, tw, h)
		if tex != null:
			var ts := tex.get_size()
			draw_texture_rect_region(tex, dst, Rect2(0, 0, ts.x * tw / w, ts.y))
		else:
			draw_rect(dst, Color(0, 0, 0, 0.35))
		draw_line(Vector2(x + tw - 0.5, inner.position.y), Vector2(x + tw - 0.5, inner.end.y), Color(0, 0, 0, 0.5))
		x += w
	return true


## Fills a section bar with the colour the track gives over time (a Color property track), over a
## checkerboard that shows through where it is transparent. False when the track has no colour.
func _draw_gradient(tr: CineTrack, s: CineSection, rect: Rect2, base: Variant) -> bool:
	if tr.section_color(s, s.clip_in, base) == null:
		return false
	var x0 := maxf(rect.position.x, 0.0)
	var x1 := minf(rect.end.x, size.x)
	if x1 <= x0:
		return true
	draw_rect(Rect2(x0, rect.position.y, x1 - x0, rect.size.y), Color(0.32, 0.32, 0.32))
	var cx := rect.position.x + floorf((x0 - rect.position.x) / CHECKER) * CHECKER
	var col_i := int(round((cx - rect.position.x) / CHECKER))
	while cx < x1:
		var cy := rect.position.y
		var row_i := 0
		while cy < rect.end.y:
			if (col_i + row_i) % 2 == 0:
				var cell := Rect2(cx, cy, CHECKER, minf(CHECKER, rect.end.y - cy)).intersection(
						Rect2(x0, rect.position.y, x1 - x0, rect.size.y))
				if cell.size.x > 0.0:
					draw_rect(cell, Color(0.55, 0.55, 0.55))
			cy += CHECKER
			row_i += 1
		cx += CHECKER
		col_i += 1
	var x := x0
	while x < x1:
		var w := minf(GRADIENT_STEP, x1 - x)
		var c: Variant = tr.section_color(s, s.local_time(t_of(x + w * 0.5)), base)
		if c is Color:
			draw_rect(Rect2(x, rect.position.y, w, rect.size.y), c)
		x += GRADIENT_STEP
	return true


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
