@tool
extends Control
## The timeline (DESIGN_EDITOR 5): ruler, marker strip, key lanes and section bars, all drawn by one
## _draw with its own hit testing. Every edit goes through host.cmd (commands.gd); drags revert and
## re-apply on each mouse move and commit one action on release.
## Binding rows show summary keys and a layer bar (drag the middle: move everything under the
## binding, an end: scale it around the other end); a key bar between two keys that hold the same
## value drags both (UX review D6, E3, E4).
## Section edges: drag trims, Ctrl + drag scales the time (rate) of the content (A6). Alt + drag on a
## section body slips the content under fixed edges (clip_in, E8). Hovering a marker shows its
## comment (E12).
## A left click picks the frame under the mouse (a white line), a drag on the ruler moves it. Only a drag
## of the playhead itself, its head or its line, scrubs (on_playhead()).
##
## host: the panel (duck typed, so tests can use a stand-in): sequence, rows (rows.gd), sel
## (selection.gd), cmd (commands.gd), time, snap_on, show_frames, scrub(t), edited_live(),
## selection_changed(), open_context_menu(hit, screen_pos), handle_key(event) -> bool,
## scroll_changed(), edit_marker(m), section_double_clicked(s), row_clicked(row_index). Optional:
## pick_time(t) and picked_time (the frame a click picked, drawn as a white line; < 0: none);
## key_here(hit) (a middle click on a lane keys its track at the mouse); snap_opts (a Dictionary of
## the snap menu's options, SNAP_DEFAULTS keys, a missing key counts as on);
## track_base(track) -> the value captured for the track when the preview started (the colours a
## gradient section does not key); thumbs (thumbnails.gd) for the Camera Cut row, without it the
## cuts are plain bars.
## The curve editor window's timeline sets ruler_only (only the ruler and the marker strip are drawn,
## its curve view covers the lanes) and on_scroll (called in place of host.scroll_changed()).
## Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Palette := preload("res://addons/cine_sequencer/editor/palette.gd")

## The ruler: the playhead's head and frame on top, the time labels at the bottom.
const RULER_H := 30.0
const MARKER_H := 16.0
const HEAD_H := RULER_H + MARKER_H
## Half width in which the playhead's head / its line is grabbed.
const PLAYHEAD_HEAD_PX := 5.5
const PLAYHEAD_LINE_PX := 4.0
## Height of the top part of the ruler, where the playhead's frame number sits.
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
## Height of a marker's flag at the top of the ruler.
const FLAG_H := 12.0
const RANGE_HANDLE_PX := 6.0
## Snap menu options (toolbar.gd) and their defaults: the frame grid, keys and section bounds (and
## the sequence bounds), markers, the playhead, snapping while scrubbing, the playhead following
## the grabbed key while keys are dragged (UE "snap playhead to dragged key").
const SNAP_DEFAULTS := {"frames": true, "keys": true, "markers": true, "playhead": true, "scrub": true,
		"follow_key": true}

## Text on the (dark) section bars, whatever the theme.
const C_BAR_TEXT := Color(0.92, 0.93, 0.96)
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
	"Animation Player": Color(0.4, 0.65, 0.6),
	"Animation Tree": Color(0.5, 0.65, 0.4),
}

var host: Object
## Colours (palette.gd), read from the editor theme when it changes.
var pal: Dictionary = Palette.DEFAULTS.duplicate()
## Editor scale (EditorInterface.get_editor_scale(); 1 in tests): the pixel sizes below are the
## constants times it (set_ui_scale()).
var ui_scale := 1.0
var ruler_h := RULER_H
var marker_h := MARKER_H
var head_h := HEAD_H
var badge_h := BADGE_H
var key_r := KEY_R
var edge_px := EDGE_PX
var ease_px := EASE_PX
var snap_px := SNAP_PX
var drag_px := DRAG_PX
var wheel_px := WHEEL_PX
var wheel_pan_px := WHEEL_PAN_PX
var range_handle_h := RANGE_HANDLE_H
var range_handle_px := RANGE_HANDLE_PX
## Seconds at the left edge and pixels per second.
var t0 := -0.2
var pps := 100.0
var scroll_y := 0.0
## Draws the ruler and the marker strip only (no rows, no thumbnails): the curve editor window.
var ruler_only := false
## Called after the rows scrolled (wheel, pan), in place of host.scroll_changed() when set.
var on_scroll: Callable

var _drag := ""                 # "", scrub, pick, box, keys, sections, edge, ease, slip, marker, range, pan, pending
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _press_hit: Dictionary = {}
var _press_row: Dictionary = {}  # the row of _press_hit: its index is out of date once rows are built again
var _alt := false
var _ctrl := false               # Ctrl held at the press: an edge drag scales (UX review A6)
var _box_rect := Rect2()
var _drag_keys: Array = []       # keys at drag start
var _drag_anchor := 0.0          # sequence time of the grabbed thing at drag start
var _drag_rows := 0
var _snap_exclude: Array = []
var _zoom_target := -1.0         # pixels per second the view eases toward, -1 when idle
var _zoom_x := 0.0
var _pan_button := MOUSE_BUTTON_NONE   # the button (right / middle) that holds the pan
var _pan_moved := false          # false until the mouse left DRAG_PX: a click, not a pan
var _hover: Dictionary = {}      # hit() under the mouse while no drag runs (hover look)
var _tip := ""                   # time tooltip of the running drag, "" for none
var _tip_pos := Vector2.ZERO
var _layer: Dictionary = {}       # Commands.layer_of() of the layer bar being dragged


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP


## Sizes for the editor scale s (the panel passes EditorInterface.get_editor_scale()).
func set_ui_scale(s: float) -> void:
	ui_scale = maxf(s, 0.1)
	ruler_h = RULER_H * ui_scale
	marker_h = MARKER_H * ui_scale
	head_h = HEAD_H * ui_scale
	badge_h = BADGE_H * ui_scale
	key_r = KEY_R * ui_scale
	edge_px = EDGE_PX * ui_scale
	ease_px = EASE_PX * ui_scale
	snap_px = SNAP_PX * ui_scale
	drag_px = DRAG_PX * ui_scale
	wheel_px = WHEEL_PX * ui_scale
	wheel_pan_px = WHEEL_PAN_PX * ui_scale
	range_handle_h = RANGE_HANDLE_H * ui_scale
	range_handle_px = RANGE_HANDLE_PX * ui_scale
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		pal = Palette.of(self)
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT and not _hover.is_empty():
		_hover = {}
		queue_redraw()


# --- coordinates ------------------------------------------------------------------------------------

func x_of(t: float) -> float:
	return (t - t0) * pps


func t_of(x: float) -> float:
	return t0 + x / pps


## Top of a row on screen. Pinned rows (rows.gd pinned_h) do not scroll.
func row_top(ri: int) -> float:
	return head_h + host.rows.screen_y(ri, scroll_y)


## True when a row is out of view: below the panel, above the rows, or (a row that scrolls) under
## the pinned block.
func _row_hidden(ri: int) -> bool:
	var r: Dictionary = host.rows.rows[ri]
	var top := row_top(ri)
	var limit: float = head_h if r.pinned else head_h + host.rows.pinned_h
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


## The selection range [a, b] of a sequence (UX review E1), clamped into it; Vector2(-1, -1) when
## there is none.
static func selection_bounds(seq: CineSequence) -> Vector2:
	if seq == null or seq.selection_range.y < 0.0:
		return Vector2(-1, -1)
	var a := clampf(seq.selection_range.x, 0.0, seq.length)
	return Vector2(a, clampf(seq.selection_range.y, a, seq.length))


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


## Scrolls the least that shows row i.
func show_row(i: int) -> void:
	var r: Dictionary = host.rows.rows[i]
	if r.pinned:
		return
	var view: float = size.y - head_h
	set_scroll_y(clampf(scroll_y, r.y + r.h - view, r.y - host.rows.pinned_h))
	host.scroll_changed()


func set_scroll_y(v: float) -> void:
	scroll_y = clampf(v, 0.0, maxf(0.0, content_height() - (size.y - head_h) + 20.0))
	queue_redraw()


## A wheel tick over the rows (the timeline and the outliner): scrolls them.
func wheel_scroll(e: InputEventMouseButton) -> void:
	var dir := -1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
	var amount := e.factor if e.factor > 0.0 else 1.0
	set_scroll_y(scroll_y + dir * wheel_px * amount)
	_scrolled()


func _scrolled() -> void:
	if on_scroll.is_valid():
		on_scroll.call()
	else:
		host.scroll_changed()


## True for a section that covers the whole sequence (the usual single section of a Transform or
## Property track): a drag over it box-selects keys, it moves only once selected.
func spans_sequence(s: CineSection) -> bool:
	return s.start <= 1e-4 and s.end >= host.sequence.length - 1e-4


# --- keys of a row ----------------------------------------------------------------------------------

## Drawable keys of a row: [{key (selection entry), keys (every selection entry the mark stands
## for: the channels of a group row), x, y, interp (CineChannel.Interp, -1 for an item), item, t,
## summary}]. A binding row has summary keys (UE combined keys, D6): one mark per key time of the
## tracks below it (enabled ones, children's too), standing for every key at that time; a class /
## inspector group row the same for its tracks.
func row_keys(ri: int) -> Array:
	var out: Array = []
	var r: Dictionary = host.rows.rows[ri]
	if (r.kind == "binding" or r.kind == "category") and not r.off:
		return _summary_keys(ri, r)
	if not r.kind in ["track", "subtrack", "group", "channel"] or r.laned or r.off:
		return out
	var tr: CineTrack = r.track
	var top := row_top(ri)
	for s in tr.sections:
		if s == null or (r.kind == "subtrack" and s.row != r.lane):
			continue
		var y: float
		if r.kind == "track" and not r.single and not r.merged:
			y = top + (s.row + 0.5) * host.rows.lane_h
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
	var k := Selection.key(tr, s, lt, ch, is_item)
	out.append({"key": k, "keys": entries if not entries.is_empty() else [k], "x": x_of(st), "y": y,
			"interp": interp, "item": is_item, "t": st, "summary": false})


func _summary_keys(ri: int, r: Dictionary) -> Array:
	var tracks: Array = []
	if r.kind == "category":
		tracks = r.tracks.filter(func(t): return t.enabled)
	else:
		_enabled_tracks(r.binding, tracks)
	var by_time := {}   # snapped sequence time -> mark
	var y: float = row_top(ri) + r.h * 0.5
	for tr in tracks:
		for s in tr.sections:
			if s == null:
				continue
			var marks: Array = []
			for lt in KeyOps.union_times(s.channels.values()):
				var interp := CineChannel.Interp.LINEAR
				for c in s.channels.values():
					var i := KeyOps.find_key(c, lt)
					if i >= 0:
						interp = c.interps[i]
						break
				marks.append([Selection.key(tr, s, lt, &"", false), interp])
			for it in s.items:
				marks.append([Selection.key(tr, s, float(it.get("t", 0.0)), &"", true), -1])
			for m in marks:
				var st := KeyOps.to_seq(s, float(m[0].t))
				if st < s.start - 1e-4 or st > s.end + 1e-4:
					continue
				var key := snappedf(st, 1e-4)
				if not by_time.has(key):
					by_time[key] = {"key": m[0], "keys": [], "x": x_of(st), "y": y, "interp": m[1],
							"item": m[0].item, "t": st, "summary": true}
				by_time[key].keys.append(m[0])
	var out: Array = by_time.values()
	out.sort_custom(func(a, b): return a.t < b.t)
	return out


## Tracks of a binding and of its children that play (enabled, under enabled bindings).
static func _enabled_tracks(b: CineBinding, out: Array) -> void:
	for t in b.tracks:
		if t != null and t.enabled:
			out.append(t)
	for c in b.children:
		if c != null and c.enabled:
			_enabled_tracks(c, out)


## Key bars (UE, E4) of a row: between two neighbouring keys of a section that hold the same
## value (every channel the marks stand for), [{x0, x1, y, key (the first mark's entry), keys
## (the entries of both marks)}]. Channel, group, track and sub track rows; not items.
func key_bars(ri: int) -> Array:
	var out: Array = []
	var r: Dictionary = host.rows.rows[ri]
	if not r.kind in ["track", "subtrack", "group", "channel"] or r.single or r.merged:
		return out
	var marks := row_keys(ri)
	marks.sort_custom(func(a, b): return a.t < b.t)
	var last := {}   # section -> previous mark
	for m in marks:
		if m.item:
			continue
		var s: CineSection = m.key.section
		var prev: Variant = last.get(s)
		last[s] = m
		if prev == null or m.x - prev.x < 2.0 * key_r + 4.0 * ui_scale:
			continue
		var va := _mark_values(prev)
		if not va.is_empty() and _same_values(va, _mark_values(m)):
			out.append({"x0": prev.x, "x1": m.x, "y": m.y, "key": prev.key, "keys": prev.keys + m.keys})
	return out


## Channel name -> value of the keys a mark stands for.
static func _mark_values(m: Dictionary) -> Dictionary:
	var out := {}
	for e in m.keys:
		for c in Commands.key_channels(e):
			var i := KeyOps.find_key(c, float(e.t))
			if i < 0:
				continue
			var s: CineSection = e.section
			var n: String = String(s.channels.find_key(c))
			out[n] = c.strings[i] if c.value_type == CineChannel.ValueType.STRING and i < c.strings.size() else c.values[i]
	return out


static func _same_values(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for n in a:
		if not b.has(n):
			return false
		if a[n] is String or b[n] is String:
			if str(a[n]) != str(b[n]):
				return false
		elif absf(float(a[n]) - float(b[n])) > 1e-6:
			return false
	return true


## The layer bar of a binding row (UE layer bars, E3), a thin bar at the bottom of the row under
## the summary keys: {rect, layer (Commands.layer_of)}, empty when nothing under the binding can
## move or the span is a single time.
func layer_bar(ri: int) -> Dictionary:
	var r: Dictionary = host.rows.rows[ri]
	if r.kind != "binding" or r.frozen:
		return {}
	var layer: Dictionary = host.cmd.layer_of(r.binding)
	if layer.end - layer.start < 1e-6:
		return {}
	# Under the summary keys (their marks sit on the middle line), so its ends can be grabbed.
	var h := 5.0 * ui_scale
	var x0 := x_of(layer.start)
	var rect := Rect2(x0, row_top(ri) + r.h - h - 2.0 * ui_scale, maxf(x_of(layer.end) - x0, 2.0), h)
	return {"rect": rect, "layer": layer}


func _section_rect(ri: int, s: CineSection) -> Rect2:
	# A track row stacks its section rows; a sub track row is one of them.
	# The Camera Cut row is one row: every cut fills it.
	var r: Dictionary = host.rows.rows[ri]
	var top: float = row_top(ri)
	var h: float = host.rows.lane_h
	if r.single:
		h = r.h
	elif r.kind == "track":
		top += s.row * host.rows.lane_h
	var x0 := x_of(s.start)
	var x1 := x_of(s.end)
	return Rect2(x0, top + 2.0 * ui_scale, maxf(x1 - x0, 2.0), h - 4.0 * ui_scale)


# --- hit testing ------------------------------------------------------------------------------------

## What is under a point: {kind: key | keybar | layer | section | edge | ease | marker | ruler |
## markers | lane | none, row, key, keys (every entry the key mark / key bar stands for), section,
## edge (-1 / 1; a layer bar: 0 for its middle), marker, t}.
## ease: a top corner that sets a blend (ease in / out, the blend of a camera cut once its
## blending is on); a corner without one resizes like the edge below it.
func hit(p: Vector2) -> Dictionary:
	var out := {"kind": "none", "row": -1, "t": t_of(p.x)}
	if host == null or host.sequence == null:
		return out
	if p.y < ruler_h:
		out.kind = "ruler"
		# A marker's flag at the top of the ruler and the name right of it, but for the playhead's own head.
		if p.y <= FLAG_H * ui_scale and absf(p.x - x_of(host.time)) > PLAYHEAD_HEAD_PX * ui_scale:
			var shown: Array = host.sequence.shown_markers()
			for m in shown:
				var d := p.x - x_of(m.time)
				if d >= -4.0 * ui_scale and d <= 8.0 * ui_scale:
					out.kind = "marker"
					out["marker"] = m
					return out
			for m in shown:
				var nr := marker_name_rect(m)
				if p.x >= nr.position.x and p.x <= nr.end.x:
					out.kind = "marker"
					out["marker"] = m
					return out
		if p.y >= ruler_h - range_handle_h:
			var pb := play_bounds(host.sequence)
			var ds := absf(p.x - x_of(pb.x))
			var de := absf(p.x - x_of(pb.y))
			if minf(ds, de) <= range_handle_px:
				out.kind = "range"
				out["edge"] = -1 if ds < de or (ds == de and p.x < x_of(pb.x)) else 1
		return out
	if p.y < head_h:
		for m in host.sequence.shown_markers():
			if absf(x_of(m.time) - p.x) <= 6.0 * ui_scale:
				out.kind = "marker"
				out["marker"] = m
				return out
		out.kind = "markers"
		return out
	var ri: int = host.rows.row_at_screen(p.y - head_h, scroll_y)
	out.row = ri
	if ri < 0:
		return out
	out.kind = "lane"
	var best := -1.0
	for k in row_keys(ri):
		var d := Vector2(k.x, k.y).distance_to(p)
		if d <= key_r + 2.0 * ui_scale and (best < 0.0 or d < best):
			best = d
			out.kind = "key"
			out["key"] = k.key
			out["keys"] = k.keys
	if out.kind == "key":
		return out
	var u := ui_scale
	for kb in key_bars(ri):
		if p.x > kb.x0 + key_r and p.x < kb.x1 - key_r and absf(p.y - kb.y) <= 4.0 * u:
			out.kind = "keybar"
			out["key"] = kb.key
			out["keys"] = kb.keys
			return out
	var lb := layer_bar(ri)
	if not lb.is_empty():
		var rect: Rect2 = lb.rect
		if rect.grow_individual(edge_px, 3.0 * u, edge_px, 3.0 * u).has_point(p):
			out.kind = "layer"
			out["edge"] = 0
			if rect.size.x >= 3.0 * edge_px:
				if absf(p.x - rect.position.x) <= edge_px:
					out.edge = -1
				elif absf(p.x - rect.end.x) <= edge_px:
					out.edge = 1
			return out
	var r: Dictionary = host.rows.rows[ri]
	var tr: CineTrack = r.track
	# The section drawn last is on top.
	var secs: Array = Rows.row_sections(r)
	secs.reverse()
	for s in secs:
		var rect := _section_rect(ri, s)
		if not rect.grow_individual(edge_px, 0, edge_px, 0).has_point(p):
			continue
		out["section"] = s
		var top_zone := p.y < rect.position.y + ease_px
		var blend_in := Commands.blend_len(tr, s, -1)
		var blend_out := Commands.blend_len(tr, s, 1)
		if absf(p.x - rect.position.x) <= edge_px:
			out.kind = "ease" if top_zone and Commands.can_blend(tr, s, -1) else "edge"
			out["edge"] = -1
		elif absf(p.x - rect.end.x) <= edge_px:
			out.kind = "ease" if top_zone and Commands.can_blend(tr, s, 1) else "edge"
			out["edge"] = 1
		elif top_zone and blend_in > 0.0 and absf(p.x - x_of(s.start + blend_in)) <= edge_px:
			out.kind = "ease"
			out["edge"] = -1
		elif top_zone and blend_out > 0.0 and absf(p.x - x_of(s.end - blend_out)) <= edge_px:
			out.kind = "ease"
			out["edge"] = 1
		else:
			out.kind = "section"
		return out
	return out


## True when a left press at p, over h (hit(p)), grabs the playhead: its head at the top of the ruler, or
## its line. Small things on the line (keys, markers, section edges, range handles) come first.
func on_playhead(p: Vector2, h: Dictionary) -> bool:
	if host == null or host.sequence == null:
		return false
	var d := absf(p.x - x_of(host.time))
	if p.y <= ruler_h - range_handle_h:
		return h.kind == "ruler" and d <= PLAYHEAD_HEAD_PX * ui_scale
	if d > PLAYHEAD_LINE_PX * ui_scale:
		return false
	return h.kind in ["ruler", "markers", "lane", "section", "keybar", "none"] or (h.kind == "layer" and h.edge == 0)


## Where a marker's name is drawn: right of its flag at the top of the ruler, up to the next marker.
func marker_name_rect(m: CineMarker) -> Rect2:
	var u := ui_scale
	var x := x_of(m.time) + (11.0 if m.kind == CineMarker.Kind.LABEL else 7.0) * u
	var font := get_theme_default_font()
	var w := font.get_string_size(String(m.name), HORIZONTAL_ALIGNMENT_LEFT, -1, _marker_font_size()).x + 1.0
	for o in host.sequence.shown_markers():
		if o != m and o.time > m.time:
			w = minf(w, x_of(o.time) - 5.0 * u - x)
	return Rect2(x, 0.0, maxf(w, 0.0), FLAG_H * u)


func _marker_font_size() -> int:
	return maxi(get_theme_default_font_size() - 4, 8)


## Keys inside a rectangle (local coordinates).
func keys_in_rect(rect: Rect2) -> Array:
	var out: Array = []
	var known := Selection.KeySet.new()
	var pin_end: float = head_h + host.rows.pinned_h
	for ri in host.rows.rows.size():
		var top := row_top(ri)
		if top > rect.end.y or top + host.rows.rows[ri].h < rect.position.y:
			continue
		var pinned: bool = host.rows.rows[ri].pinned
		for k in row_keys(ri):
			if not rect.has_point(Vector2(k.x, k.y)) or (not pinned and k.y < pin_end):
				continue
			for e in k.keys:
				if not known.has(e):
					known.add(e)
					out.append(e)
	return out


## Every key of the rows (shown or scrolled away) at a sequence time in [a, b]: selection entries,
## each once (UX review E1, "select keys in range").
func keys_in_time(a: float, b: float) -> Array:
	var out: Array = []
	var known := Selection.KeySet.new()
	for ri in host.rows.rows.size():
		for k in row_keys(ri):
			for e in k.keys:
				var st := KeyOps.to_seq(e.section, float(e.t))
				if st < a - 1e-5 or st > b + 1e-5:
					continue
				if not known.has(e):
					known.add(e)
					out.append(e)
	return out


# --- snapping ---------------------------------------------------------------------------------------

## True when a snap menu option is on (host.snap_opts, SNAP_DEFAULTS).
func snap_option(n: String) -> bool:
	var o: Variant = host.get("snap_opts") if host != null else null
	return bool(o.get(n, SNAP_DEFAULTS.get(n, true))) if o is Dictionary else bool(SNAP_DEFAULTS.get(n, true))


## Snapped sequence time, by the snap options: frame grid, then the closest key, section edge,
## marker or the playhead within SNAP_PX. exclude: keys (selection entries), sections, markers and
## tracks (all of their keys and sections) that are no target (the dragged ones). The playhead is no target while it follows dragged keys
## or is dragged itself (scrubbing).
func snap_time(t: float, exclude: Array = [], scrubbing := false) -> float:
	if host == null or not host.snap_on or host.sequence == null:
		return t
	var fps := float(host.sequence.fps)
	var best: float = roundf(t * fps) / fps if snap_option("frames") else t
	var best_d := snap_px / pps
	var cand: Array = []
	if snap_option("playhead") and not scrubbing and not (_drag == "keys" and snap_option("follow_key")):
		cand.append(host.time)
	if snap_option("markers"):
		for m in host.sequence.shown_markers():
			if not exclude.has(m):
				cand.append(m.time)
	var keys := snap_option("keys")
	if keys:
		cand.append(0.0)
		cand.append(host.sequence.length)
	var skip := {}   # excluded tracks and sections
	var skip_keys := Selection.KeySet.new()
	for e in exclude if keys else []:
		if e is Dictionary:
			skip_keys.add(e)
		else:
			skip[e] = true
	for r in host.rows.rows if keys else []:
		if (r.kind != "track" and r.kind != "subtrack") or skip.has(r.track):
			continue
		for s in Rows.row_sections(r):
			if not skip.has(s):
				cand.append(s.start)
				cand.append(s.end)
		_near_keys(r, t, best_d, skip_keys, cand)
	for c in cand:
		var d := absf(float(c) - t)
		if d < best_d:
			best_d = d
			best = float(c)
	return best


## Adds to out the sequence times of a track / sub track row's keys within d of t that are not in skip.
## Looks only at the keys there (snap_time() runs on every mouse move, over every row).
func _near_keys(r: Dictionary, t: float, d: float, skip: Selection.KeySet, out: Array) -> void:
	if r.laned or r.off:
		return
	for s: CineSection in r.track.sections:
		if s == null or (r.kind == "subtrack" and s.row != r.lane) or t + d < s.start or t - d > s.end:
			continue
		var rate := s.rate if absf(s.rate) > 1e-9 else 1.0
		var mid := s.clip_in + (t - s.start) * rate
		var reach := d * absf(rate)
		var found: Array = []   # [local time, item]
		for c: CineChannel in s.channels.values():
			var i := c.times.bsearch(mid - reach)
			while i < c.times.size() and c.times[i] <= mid + reach:
				found.append([c.times[i], false])
				i += 1
		for it in s.items:
			var lt := float(it.get("t", 0.0))
			if absf(lt - mid) <= reach:
				found.append([lt, true])
		for f in found:
			var st := KeyOps.to_seq(s, f[0])
			if st >= s.start - 1e-4 and st <= s.end + 1e-4 and not skip.has(Selection.key(r.track, s, f[0], &"", f[1])):
				out.append(st)


# --- playhead jumps ---------------------------------------------------------------------------------

## Times the playhead can jump to: keys of the shown rows, section starts / ends, markers.
func nav_times(keys := true, bounds := true, markers := true) -> Array:
	var out: Array = []
	if host == null or host.sequence == null:
		return out
	if markers:
		for m in host.sequence.shown_markers():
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
				t0 -= dir * amount * wheel_pan_px / pps
				queue_redraw()
			else:
				wheel_scroll(e)
			accept_event()
		MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if e.pressed:
				var amount := e.factor if e.factor > 0.0 else 1.0
				t0 += (1.0 if e.button_index == MOUSE_BUTTON_WHEEL_RIGHT else -1.0) * amount * wheel_pan_px / pps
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
		_pick(h.t)
		host.open_context_menu(h, get_screen_transform() * e.position)
	elif h.kind in ["lane", "section", "edge", "ease"] and host.has_method("key_here"):
		host.key_here(h)


## Picks a frame of the sequence (the white line), t < 0: none.
func _pick(t: float) -> void:
	if host.has_method("pick_time"):
		host.pick_time(t)


func _press(e: InputEventMouseButton) -> void:
	_press_pos = e.position
	_press_hit = hit(e.position)
	_press_row = host.rows.rows[_press_hit.row] if _press_hit.row >= 0 else {}
	_press_t = _press_hit.t
	if on_playhead(e.position, _press_hit) and not e.double_click:
		# The playhead keeps its distance to the mouse: a press alone does not move it.
		_drag = "scrub"
		_drag_anchor = host.time
		queue_redraw()
		return
	match _press_hit.kind:
		"key", "keybar":
			_pick(KeyOps.to_seq(_press_hit.key.section, float(_press_hit.key.t)) if _press_hit.kind == "key" else _press_t)
		"marker":
			_pick(_press_hit.marker.time)
		_:
			_pick(maxf(0.0, _press_t))
	_alt = e.alt_pressed
	_ctrl = e.ctrl_pressed
	var additive := e.shift_pressed or e.ctrl_pressed
	var sel = host.sel
	match _press_hit.kind:
		"ruler":
			_drag = "pick"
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
			_drag = "pick"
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
			if host.rows.rows[_press_hit.row].kind in ["binding", "category"]:
				# A summary key: the binding / class row stays the focused row.
				sel.track = null
				sel.sub = Rows.sub_key(host.rows.rows[_press_hit.row])
				sel.tracks = host.rows.rows[_press_hit.row].tracks
				sel.binding = host.rows.rows[_press_hit.row].binding
			host.selection_changed()
			_drag = "pending:keys"
		"keybar":
			# Both keys of the bar, then the same as a key drag.
			if not _press_hit.keys.all(func(x): return sel.has_key(x)):
				if not additive:
					sel.clear(false)
				for x in _press_hit.keys:
					sel.add_key(x)
			sel.track = _press_hit.key.track
			host.selection_changed()
			_drag = "pending:keys"
		"layer":
			var r: Dictionary = host.rows.rows[_press_hit.row]
			sel.track = null
			sel.binding = r.binding
			host.selection_changed()
			_drag = "pending:layer"
		"section":
			# A section moves when dragged (as UE). The exception is an unselected section that covers
			# the whole sequence: a drag over it box-selects keys and a click selects it.
			var s: CineSection = _press_hit.section
			sel.track = host.rows.rows[_press_hit.row].track
			if e.double_click:
				host.section_double_clicked(s)
				return
			if e.alt_pressed and not e.ctrl_pressed:
				# Alt: slip the content under the edges (UX review E8).
				sel.select_section(s, false)
				host.selection_changed()
				_drag = "pending:slip"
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
	if not _hover.is_empty():
		_hover = {}
	if _drag == "pan":
		if not _pan_moved:
			if e.position.distance_to(_press_pos) < drag_px:
				return
			_pan_moved = true
		t0 -= (e.position.x - _press_pos.x) / pps
		set_scroll_y(scroll_y - (e.position.y - _press_pos.y))
		_press_pos = e.position
		_scrolled()
		return
	if _drag == "pick":
		_pick(maxf(0.0, t_of(e.position.x)))
		return
	if _drag == "scrub":
		var st := _drag_anchor + t_of(e.position.x) - _press_t
		host.scrub(clampf(snap_time(st, [], true) if snap_option("scrub") else st, 0.0, host.sequence.length))
		return
	if _drag.begins_with("pending:"):
		if e.position.distance_to(_press_pos) < drag_px:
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
	_pick(-1.0)   # what was under the picked frame moves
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
			_drag_anchor = (_press_hit.section as CineSection).rate
			cmd.begin("Scale section" if _ctrl else "Resize section")
		"slip":
			_drag_anchor = (_press_hit.section as CineSection).clip_in
			cmd.begin("Slip section")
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
		"layer":
			_layer = cmd.layer_of(_press_row.binding)
			_drag_keys = sel.keys.duplicate()
			_snap_exclude = _layer.tracks
			cmd.begin("Move layer" if _press_hit.edge == 0 else "Scale layer")
		"box":
			_box_rect = Rect2(_press_pos, Vector2.ZERO)


func _drag_step(p: Vector2) -> void:
	var cmd = host.cmd
	if _drag in EDIT_DRAGS and not cmd.is_open():
		_cancel_drag()   # an undo ended the edit
		return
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
			_set_tip(_drag_anchor + dt, dt, p)
		"sections":
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude) - _drag_anchor
			var drow := int(round((p.y - _press_pos.y) / host.rows.lane_h))
			cmd.move_sections_live(sel.sections, dt, drow)
			host.edited_live()
			_set_tip(_drag_anchor + dt, dt, p)
		"edge":
			var s: CineSection = _press_hit.section
			if _ctrl:
				cmd.scale_section_live(s, _press_hit.edge, snap_time(t, _snap_exclude))
				_tip = "%s  x%.2f" % [_fmt(s.start if _press_hit.edge < 0 else s.end), _drag_anchor / s.rate if s.rate != 0.0 else 0.0]
				_tip_pos = p
			else:
				cmd.resize_section_live(s, _press_hit.edge, snap_time(t, _snap_exclude))
				_set_tip(s.start if _press_hit.edge < 0 else s.end, NAN, p)
			host.edited_live()
		"slip":
			var s: CineSection = _press_hit.section
			var dt := t - _press_t
			if host.snap_on and snap_option("frames"):
				dt = roundf(dt * host.sequence.fps) / float(host.sequence.fps)
			cmd.slip_section_live(s, dt)
			host.edited_live()
			_tip = "content %s%s" % ["+" if dt >= -1e-6 else "-", _fmt(absf(dt))]
			_tip_pos = p
		"ease":
			cmd.ease_section_live(_press_hit.section, _press_hit.edge, snap_time(t, _snap_exclude))
			host.edited_live()
			var bl := Commands.blend_len(_press_row.track, _press_hit.section, _press_hit.edge)
			_tip = "blend " + _fmt(bl)
			_tip_pos = p
		"marker":
			var dt := snap_time(_drag_anchor + t - _press_t, _snap_exclude) - _drag_anchor
			cmd.move_markers_live(sel.markers, dt)
			host.edited_live()
			_set_tip(_drag_anchor + dt, dt, p)
		"range":
			var pb := play_bounds(host.sequence)
			var st := snap_time(t, _snap_exclude)
			var v := range_value(st, pb.y, host.sequence) if _press_hit.edge < 0 \
					else range_value(pb.x, st, host.sequence)
			cmd.set_props_live(host.sequence, {"play_range": v})
			host.edited_live()
			var nb := play_bounds(host.sequence)
			_set_tip(nb.x if _press_hit.edge < 0 else nb.y, NAN, p)
		"layer":
			_layer_step(t, p)
		"box":
			_box_rect = Rect2(_press_pos, p - _press_pos).abs()
	queue_redraw()


## A layer bar drag: the middle moves the layer, an end scales it around the other end. The span
## stays inside the sequence (or inside what it already covers) and one frame long at least.
func _layer_step(t: float, p: Vector2) -> void:
	var a: float = _layer.start
	var b: float = _layer.end
	var lo := minf(0.0, a)
	var hi := maxf(host.sequence.length, b)
	var frame := 1.0 / float(host.sequence.fps)
	var pivot := a
	var factor := 1.0
	var dt := 0.0
	match int(_press_hit.edge):
		0:
			dt = snap_time(a + t - _press_t, _snap_exclude) - a
			dt = clampf(dt, lo - a, hi - b)
			_set_tip(a + dt, dt, p)
		1:
			var ne := clampf(snap_time(t, _snap_exclude), a + frame, hi)
			factor = (ne - a) / (b - a)
			_tip = "%s  x%.2f" % [_fmt(ne), factor]
			_tip_pos = p
		-1:
			pivot = b
			var ns := clampf(snap_time(t, _snap_exclude), lo, b - frame)
			factor = (b - ns) / (b - a)
			_tip = "%s  x%.2f" % [_fmt(ns), factor]
			_tip_pos = p
	host.sel.keys = host.cmd.retime_live(_layer, pivot, factor, dt, _drag_keys)
	host.edited_live()


## Drags that hold an open edit (commands.gd begin() ... commit()).
const EDIT_DRAGS := ["keys", "sections", "edge", "ease", "marker", "range", "layer", "slip"]


func _release(e: InputEventMouseButton) -> void:
	var cmd = host.cmd
	var sel = host.sel
	match _drag:
		"keys", "sections", "edge", "ease", "marker", "range", "layer", "slip":
			cmd.commit()
			if _drag == "keys" or _drag == "layer":
				host.selection_changed()
		"box":
			var ks := keys_in_rect(_box_rect)
			if e.shift_pressed or e.ctrl_pressed:
				sel.add_keys(ks)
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
	_tip = ""
	queue_redraw()


## Drops the running drag, its edit too (Escape, a right press, the panel shows another sequence).
func _cancel_drag() -> void:
	if host.cmd.is_open():
		host.cmd.cancel()
		if _drag == "layer":
			host.sel.keys = _drag_keys
		host.sel.prune(host.sequence)
	_drag = ""
	_box_rect = Rect2()
	_tip = ""
	queue_redraw()


## The drag's time tooltip: the time t, and the change dt since the drag started (NAN: none).
func _set_tip(t: float, dt: float, at: Vector2) -> void:
	_tip = _fmt(t)
	if not is_nan(dt):
		_tip += "  (%s%s)" % ["+" if dt >= -1e-6 else "-", _fmt(absf(dt))]
	_tip_pos = at


## A time as the panel shows times: frames, or seconds with an "s".
func _fmt(t: float) -> String:
	if host.show_frames:
		return time_label(t, float(host.sequence.fps), true)
	return time_label(t, float(host.sequence.fps), false) + " s"


## Hover tooltip: a marker's name, kind, time and comment (UX review E12).
func _get_tooltip(at: Vector2) -> String:
	if host == null or host.sequence == null or _drag != "":
		return ""
	var h := hit(at)
	return marker_tip(h.marker) if h.kind == "marker" else ""


func marker_tip(m: CineMarker) -> String:
	var kinds := ["Marker", "Gate", "Loop gate"]
	var out := "%s: %s at %s" % [kinds[m.kind], m.name, _fmt(m.time)]
	if m.kind == CineMarker.Kind.LOOP_GATE:
		out += " (loops from %s)" % _fmt(m.loop_from)
	if m.comment.strip_edges() != "":
		out += "\n" + m.comment.strip_edges()
	return out


func _select_for_menu(h: Dictionary) -> void:
	var sel = host.sel
	match h.kind:
		"key", "keybar":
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
		"lane", "layer":
			var r: Dictionary = host.rows.rows[h.row]
			if r.track != null:
				sel.track = r.track
			sel.binding = r.binding
	host.selection_changed()
	queue_redraw()


func _update_cursor(p: Vector2) -> void:
	var h := hit(p)
	if on_playhead(p, h):
		h = {"kind": "playhead", "t": h.t}
	if not _same_hover(h, _hover):
		_hover = h
		queue_redraw()
	match h.kind:
		"edge", "ease", "range", "playhead":
			mouse_default_cursor_shape = Control.CURSOR_HSIZE
		"layer":
			mouse_default_cursor_shape = Control.CURSOR_MOVE if h.edge == 0 else Control.CURSOR_HSIZE
		"keybar":
			mouse_default_cursor_shape = Control.CURSOR_MOVE
		"key", "marker":
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		"section":
			var s: CineSection = h.section
			var grabs: bool = host.sel.sections.has(s) or host.rows.rows[h.row].kind == "subtrack" or not spans_sequence(s)
			mouse_default_cursor_shape = Control.CURSOR_MOVE if grabs else Control.CURSOR_ARROW
		_:
			mouse_default_cursor_shape = Control.CURSOR_ARROW


## True when two hits light the same thing: a key, a key bar, a layer bar part, an edge / ease
## corner of a section, a range handle (anything else lights nothing).
static func _same_hover(a: Dictionary, b: Dictionary) -> bool:
	var lit := ["key", "keybar", "layer", "edge", "ease", "range"]
	var ka: String = a.kind if not a.is_empty() and a.kind in lit else ""
	var kb: String = b.kind if not b.is_empty() and b.kind in lit else ""
	if ka != kb:
		return false
	match ka:
		"key", "keybar":
			return Selection.same_key(a.key, b.key)
		"layer":
			return a.row == b.row and a.edge == b.edge
		"edge", "ease":
			return a.section == b.section and a.edge == b.edge
		"range":
			return a.edge == b.edge
	return true


# --- drawing ----------------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), pal.bg)
	if host == null or host.sequence == null:
		return
	var seq: CineSequence = host.sequence
	var font := get_theme_default_font()
	var fs := get_theme_default_font_size()
	var small := maxi(fs - 3, 9)
	var u := ui_scale
	var th: Object = _thumbs()
	if th != null:
		th.begin_draw()
	var step := _tick_step()
	# Rows that scroll, then the pinned block over them.
	if not ruler_only:
		_draw_rows(false, font, small, step)
	var pin_h: float = host.rows.pinned_h if not ruler_only else 0.0
	if pin_h > 0.0:
		draw_rect(Rect2(0, head_h, size.x, pin_h), pal.bg)
		_draw_rows(true, font, small, step)
		draw_line(Vector2(0, head_h + pin_h - 1.0), Vector2(size.x, head_h + pin_h - 1.0), Color(pal.accent, 0.45), 2.0 * u)
	# Outside the sequence and the play range.
	var x_end := x_of(seq.length)
	if x_end < size.x:
		draw_rect(Rect2(x_end, head_h, size.x - x_end, size.y), Color(pal.shade, 0.35))
	if x_of(0.0) > 0.0:
		draw_rect(Rect2(0, head_h, x_of(0.0), size.y), Color(pal.shade, 0.35))
	var pb := play_bounds(seq)
	var xa := x_of(pb.x)
	var xb := x_of(pb.y)
	if seq.play_range.y >= 0.0:
		draw_rect(Rect2(0, head_h, maxf(xa, 0.0), size.y), Color(pal.shade, 0.25))
		draw_rect(Rect2(xb, head_h, maxf(size.x - xb, 0.0), size.y), Color(pal.shade, 0.25))
	# The selection range (UX review E1): a tint over the rows, edge lines and a bar in the ruler.
	var sr := selection_bounds(seq)
	if sr.y >= 0.0:
		var sa := x_of(sr.x)
		var sb := x_of(sr.y)
		draw_rect(Rect2(sa, head_h, sb - sa, size.y - head_h), Color(pal.sel_range, 0.08))
		for x in [sa, sb]:
			draw_line(Vector2(x, head_h), Vector2(x, size.y), Color(pal.sel_range, 0.55), 1.0)
	# Marker lines.
	for m in seq.shown_markers():
		var x := x_of(m.time)
		var mc: Color = pal.accent if host.sel.markers.has(m) else m.color
		draw_line(Vector2(x, head_h), Vector2(x, size.y), Color(mc, 0.45), 1.0)
		if m.kind == CineMarker.Kind.LOOP_GATE:
			var xl := x_of(m.loop_from)
			draw_line(Vector2(xl, head_h), Vector2(xl, size.y), Color(mc, 0.25), 1.0)
	# Box.
	if _drag == "box" and _box_rect.size != Vector2.ZERO:
		draw_rect(_box_rect, pal.box_fill)
		draw_rect(_box_rect, pal.box_line, false)
	# Header, then the playback range lines (green start, red end) with their handles in the ruler.
	_draw_ruler(font, small, step)
	if sr.y >= 0.0:
		var bar_h := 3.0 * u
		draw_rect(Rect2(x_of(sr.x), ruler_h - range_handle_h - bar_h, x_of(sr.y) - x_of(sr.x), bar_h),
				Color(pal.sel_range, 0.9 if host.get("loop_selection") else 0.6))
	_draw_markers(font, small)
	draw_line(Vector2(xa, ruler_h - range_handle_h), Vector2(xa, size.y), Color(pal.range_start, 0.8), 1.0)
	draw_line(Vector2(xb, ruler_h - range_handle_h), Vector2(xb, size.y), Color(pal.range_end, 0.8), 1.0)
	var hy := ruler_h - range_handle_h
	for e in [-1, 1]:
		var x := xa if e < 0 else xb
		var c: Color = pal.range_start if e < 0 else pal.range_end
		if _hover.get("kind", "") == "range" and _hover.edge == e:
			c = c.lightened(0.3)
		var w: float = range_handle_px * -e
		draw_line(Vector2(x, 2.0 * u), Vector2(x, ruler_h), c, 2.0 * u)
		draw_colored_polygon(PackedVector2Array([Vector2(x, hy), Vector2(x + w, hy),
				Vector2(x + w, ruler_h - 4.0 * u), Vector2(x, ruler_h)]), c)
	# The frame picked by a click (what the context menu acts on): a white line without a time.
	var picked: Variant = host.get("picked_time")
	if picked is float and picked >= 0.0:
		var px := x_of(picked)
		draw_line(Vector2(px, 2.0 * u), Vector2(px, size.y), Color(1, 1, 1, 0.9), 1.0 * u)
	_draw_playhead(font, small, seq)
	if _tip != "":
		_draw_tip(font, small)


## The playhead (UE5 style): a tall pentagon at the top of the ruler pointing down at the line,
## and the current frame (seconds when the panel shows seconds) right of it, in the ruler's font
## and size but white (left of it near the right edge).
func _draw_playhead(font: Font, fs: int, seq: CineSequence) -> void:
	var u := ui_scale
	var hx := x_of(host.time)
	var hw := 4.5 * u
	var top := 2.0 * u
	var tip := ruler_h - range_handle_h
	var body_end := tip - hw
	draw_line(Vector2(hx, tip), Vector2(hx, size.y), pal.head, 1.5 * u)
	draw_colored_polygon(PackedVector2Array([Vector2(hx - hw, top), Vector2(hx + hw, top),
			Vector2(hx + hw, body_end), Vector2(hx, tip), Vector2(hx - hw, body_end)]), pal.head)
	var label := time_label(host.time, float(seq.fps), true) if host.show_frames else "%.2f" % host.time
	var lfs := maxi(fs - 1, 8)   # the ruler's label size (_draw_ruler)
	var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x
	var x := hx + hw + 3.0 * u
	if x + w > size.x:
		x = hx - hw - 3.0 * u - w
	var y := top + (body_end - top) * 0.5 + lfs * 0.36
	# On a plate: a marker's name may be under it.
	draw_rect(Rect2(x - 1.0 * u, 0.0, w + 2.0 * u, body_end), pal.ruler)
	draw_string(font, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color.WHITE)


## The drag's time tooltip, on a dark plate right above the mouse (kept inside the view).
func _draw_tip(font: Font, fs: int) -> void:
	var u := ui_scale
	var tw := font.get_string_size(_tip, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var plate := Rect2(_tip_pos + Vector2(12.0, -fs - 16.0) * u, Vector2(tw + 10.0 * u, fs + 8.0 * u))
	plate.position.x = clampf(plate.position.x, 0.0, maxf(size.x - plate.size.x, 0.0))
	plate.position.y = clampf(plate.position.y, head_h, maxf(size.y - plate.size.y, head_h))
	draw_rect(plate, Color(0.06, 0.06, 0.08, 0.9))
	draw_rect(plate, Color(pal.accent, 0.6), false, 1.0)
	draw_string(font, plate.position + Vector2(5.0 * u, plate.size.y * 0.5 + fs * 0.36), _tip,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.95, 0.97))


func _tick_step() -> float:
	var fps := float(host.sequence.fps)
	var frames := [1, 2, 5, 10, 15, 30, 60, 150, 300, 600, 1800]
	for f in frames:
		var s := float(f) / fps
		if s * pps >= 70.0 * ui_scale:
			return s
	return float(frames.back()) / fps


## Minor ticks per label step (no labels): 10, 5 or 2 when they stay at least 6 px apart, 1 (none)
## else. Showing frames, a minor tick is a whole number of frames.
func _minor_count(step: float) -> int:
	var frames := int(round(step * host.sequence.fps))
	for n in [10, 5, 2]:
		if step / n * pps < 6.0 * ui_scale:
			continue
		if host.show_frames and frames % n != 0:
			continue
		return n
	return 1


## Time labels at the bottom of the ruler with a tick each, minor ticks between them; showing
## frames, the ticks on whole seconds are longer. The top part is left to the playhead's frame.
func _draw_ruler(font: Font, fs: int, step: float) -> void:
	draw_rect(Rect2(0, 0, size.x, ruler_h), pal.ruler)
	var u := ui_scale
	var fps := float(host.sequence.fps)
	var lfs := maxi(fs - 1, 8)
	var minor := _minor_count(step)
	# Ticks by integer index (no float drift), negative times too.
	var k := int(floorf(t_of(0.0) / step))
	for _i in 2000:
		var t := k * step
		var x := x_of(t)
		if x >= size.x:
			break
		var whole_second: bool = host.show_frames and absf(t - roundf(t)) < 0.5 / fps
		var tick_h := (10.0 if whole_second else 6.0) * u
		draw_line(Vector2(x, ruler_h - tick_h), Vector2(x, ruler_h), pal.tick if not whole_second else pal.text)
		draw_string(font, Vector2(x + 3.0 * u, ruler_h - 3.0 * u), time_label(t, fps, host.show_frames),
				HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, pal.tick)
		for j in range(1, minor):
			var xm := x_of(t + step * j / minor)
			draw_line(Vector2(xm, ruler_h - (3.0 if j * 2 != minor else 4.5) * u), Vector2(xm, ruler_h), Color(pal.tick, 0.6))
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


## The markers in the header: a flag (a gate: a padlock) at the top of the ruler with the name right of it,
## its line down to the rows.
func _draw_markers(font: Font, fs: int) -> void:
	draw_rect(Rect2(0, ruler_h, size.x, marker_h), pal.ruler.lerp(pal.tier0, 0.3))
	var u := ui_scale
	var top := 2.0 * u
	for m in host.sequence.shown_markers():
		var x := x_of(m.time)
		var col: Color = pal.accent if host.sel.markers.has(m) else m.color
		if m.kind == CineMarker.Kind.LABEL:
			draw_line(Vector2(x, top), Vector2(x, head_h), col, 1.0 * u)
			draw_colored_polygon(PackedVector2Array([Vector2(x, top), Vector2(x + 8.0 * u, top + 4.0 * u),
					Vector2(x, top + 8.0 * u)]), col)
		else:
			# Gate: a padlock.
			draw_line(Vector2(x, top + 10.0 * u), Vector2(x, head_h), col, 1.0 * u)
			draw_rect(Rect2(x - 4.0 * u, top + 4.0 * u, 8.0 * u, 6.0 * u), col)
			draw_arc(Vector2(x, top + 4.0 * u), 3.0 * u, PI, TAU, 8, col, 1.5 * u)
			if m.kind == CineMarker.Kind.LOOP_GATE:
				draw_string(font, Vector2(x - 12.0 * u, top + 10.0 * u), "<", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		var nr := marker_name_rect(m)
		if nr.size.x > 6.0 * u:
			var nfs := _marker_font_size()
			draw_string(font, Vector2(nr.position.x, top + 4.0 * u + nfs * 0.36), String(m.name),
					HORIZONTAL_ALIGNMENT_LEFT, nr.size.x, nfs, Color(col, 0.95))


## Lanes, grid lines, sections and keys of the pinned rows or of the others. A locked row (frozen,
## not off) is hatched.
func _draw_rows(pinned: bool, font: Font, small: int, step: float) -> void:
	var top_limit: float = head_h if pinned else head_h + host.rows.pinned_h
	var shown: Array = host.rows.shown_range(pinned, scroll_y, size.y - head_h)
	for ri in shown:
		var r: Dictionary = host.rows.rows[ri]
		if _row_hidden(ri):
			continue
		var top := row_top(ri)
		# Same tiers as the outliner: top level, the rows right below it, deeper rows (striped).
		var col: Color = pal.lane if ri % 2 == 0 else pal.lane_alt
		match Rows.tier(r):
			0:
				col = pal.tier0
			1:
				col = pal.tier1
		if r.kind != "binding" and host.sel.row_selected(r):
			col = col.lerp(pal.accent, 0.08)
		if r.off:
			col = col.lerp(pal.shade, 0.25)
		var label_col: Color = Rows.label_color(host.sequence, r)
		if label_col.a > 0.0:
			col = col.lerp(Color(label_col, 1.0), 0.1)
		draw_rect(Rect2(0, top, size.x, r.h), col)
		if r.frozen and not r.off:
			_draw_hatch(Rect2(0, top, size.x, r.h))
		draw_line(Vector2(0, top + r.h - 0.5), Vector2(size.x, top + r.h - 0.5), pal.line)
	# Grid lines at ruler ticks (stronger on whole seconds while showing frames).
	var y_end: float = head_h + host.rows.pinned_h if pinned else size.y
	var k := int(floorf(t_of(0.0) / step))
	for _i in 2000:
		var tt := k * step
		var x := x_of(tt)
		if x >= size.x:
			break
		var whole_second: bool = host.show_frames and absf(tt - roundf(tt)) < 0.5 / host.sequence.fps
		draw_line(Vector2(x, top_limit), Vector2(x, y_end), Color(pal.icon, 0.07 if whole_second else 0.035))
		k += 1
	for ri in shown:
		var r: Dictionary = host.rows.rows[ri]
		if _row_hidden(ri):
			continue
		if r.kind == "track" or r.kind == "subtrack":
			_draw_sections(ri, r, font, small)
		if r.kind == "channel" and not r.off:
			_draw_channel_curve(ri, r)
		if r.kind == "binding":
			_draw_layer_bar(ri)
		else:
			_draw_key_bars(ri)
		var hover_key: Variant = _hover.get("key") if _hover.get("kind", "") == "key" else null
		for k2 in row_keys(ri):
			if k2.x < -key_r or k2.x > size.x + key_r:
				continue
			var hovered: bool = hover_key != null and Selection.same_key(hover_key, k2.key)
			_draw_key(Vector2(k2.x, k2.y), int(k2.interp), host.sel.has_key(k2.key), k2.item, hovered, k2.summary)


## The layer bar of a binding row, its ends a little brighter; the part under the mouse lit.
func _draw_layer_bar(ri: int) -> void:
	var lb := layer_bar(ri)
	if lb.is_empty():
		return
	var rect: Rect2 = lb.rect
	if rect.end.x < 0.0 or rect.position.x > size.x:
		return
	var u := ui_scale
	var hov: bool = _hover.get("kind", "") == "layer" and _hover.row == ri
	draw_rect(rect, Color(pal.key, 0.16 if not (hov and _hover.edge == 0) else 0.28))
	draw_rect(rect, Color(pal.key, 0.35), false, 1.0)
	if rect.size.x >= 3.0 * edge_px:
		for e in [-1, 1]:
			var x: float = rect.position.x if e < 0 else rect.end.x - 3.0 * u
			var lit: bool = hov and _hover.edge == e
			draw_rect(Rect2(x, rect.position.y, 3.0 * u, rect.size.y), pal.accent if lit else Color(pal.key, 0.55))


## Key bars of a row: a thin line between two keys holding the same value, lit under the mouse.
func _draw_key_bars(ri: int) -> void:
	var u := ui_scale
	for kb in key_bars(ri):
		if kb.x1 < 0.0 or kb.x0 > size.x:
			continue
		var lit: bool = _hover.get("kind", "") == "keybar" and Selection.same_key(_hover.key, kb.key)
		var col: Color = Color(pal.accent, 0.8) if lit else Color(pal.key, 0.3)
		draw_rect(Rect2(kb.x0, kb.y - 1.5 * u, kb.x1 - kb.x0, 3.0 * u), col)


## Thin diagonal lines over a locked row (UE marks locked sections; here the whole lane).
func _draw_hatch(rect: Rect2) -> void:
	var gap := 9.0 * ui_scale
	var c := Color(pal.icon, 0.06)
	var x := rect.position.x - rect.size.y
	while x < rect.end.x:
		var a := Vector2(maxf(x, rect.position.x), rect.end.y - maxf(rect.position.x - x, 0.0))
		var b := Vector2(minf(x + rect.size.y, rect.end.x), rect.position.y + maxf(x + rect.size.y - rect.end.x, 0.0))
		draw_line(a, b, c, 1.0)
		x += gap


## Colour of a track's section bars (TRACK_COLORS, a registered track's "color", grey when its
## type is not registered).
static func track_color(tr: CineTrack) -> Color:
	var base: Color = TRACK_COLORS.get(tr.type_name(), Color(0.5, 0.45, 0.6))
	var info := CineRegistry.track_info(tr.type_name())
	if info.has("color"):
		base = info.color
	if tr.is_missing():
		base = Color(0.4, 0.4, 0.4)
	return base


## True when a section is drawn as a thin band (UE "infinite" sections): one that covers the whole
## sequence on a plain track row (not a clip, not a camera cut).
func is_band(r: Dictionary, s: CineSection) -> bool:
	return r.kind == "track" and not r.single and spans_sequence(s)


func _draw_sections(ri: int, r: Dictionary, font: Font, fs: int) -> void:
	var tr: CineTrack = r.track
	var base := track_color(tr)
	var u := ui_scale
	var locked: bool = r.frozen and not r.off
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
			var rect := Rect2(x0, top + 2.0 * u, maxf(x1 - x0, 2.0), r.h - 4.0 * u)
			draw_rect(rect, Color(base.darkened(0.35 if not r.frozen else 0.5), 0.85))
			draw_rect(rect, base.lightened(0.1), false, 1.0)
		return
	for s in Rows.row_sections(r):
		var rect := _section_rect(ri, s)
		if rect.end.x < 0 or rect.position.x > size.x:
			continue
		var selected: bool = host.sel.sections.has(s)
		var band := is_band(r, s)
		var col := base.darkened(0.35) if not r.frozen else base.darkened(0.5)
		var gradient := _draw_gradient(tr, s, rect, tint)
		var thumbs := false
		if band and not gradient:
			# The usual single section of a Transform / Property track: a faint band and a line at
			# its bottom, so the keys on it read well.
			draw_rect(rect, Color(base, 0.13))
			draw_line(Vector2(rect.position.x, rect.end.y - 1.0 * u), Vector2(rect.end.x, rect.end.y - 1.0 * u),
					Color(base.lightened(0.1), 0.85), 2.0 * u)
			if selected:
				draw_rect(rect, pal.accent, false, 1.5 * u)
			elif locked:
				draw_rect(rect, Color(pal.ban, 0.6), false, 1.0)
		else:
			if not gradient:
				draw_rect(rect, Color(col, 0.85))
			thumbs = r.single and _draw_thumbs(s, rect)
			var border: Color = base.lightened(0.1)
			if locked:
				border = Color(pal.ban, 0.75)   # UE: a red border on locked sections
			draw_rect(rect, pal.accent if selected else border, false, 1.5 * u if selected else 1.0)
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
		# Hover: the edge or corner under the mouse lights up (what a drag there will do).
		var hover_here: bool = _hover.get("section") == s and _hover.get("kind", "") in ["edge", "ease"]
		if hover_here and _hover.kind == "edge":
			var ex: float = rect.position.x if _hover.edge < 0 else rect.end.x
			draw_line(Vector2(ex, rect.position.y), Vector2(ex, rect.end.y), Color(pal.accent, 0.9), 2.5 * u)
		# Blend handles at the top corners: clips, selected sections, cuts with blending on, the
		# corner under the mouse.
		var show_handles: bool = selected or r.kind == "subtrack" or tr is CineCameraCutTrack \
				or (hover_here and _hover.kind == "ease")
		if rect.size.x > 14.0 * u and show_handles:
			for e in [-1, 1]:
				if not Commands.can_blend(tr, s, e):
					continue
				var lit: bool = hover_here and _hover.kind == "ease" and _hover.edge == e
				var hc := Color(pal.accent, 0.95) if lit else Color(1, 1, 1, 0.85 if selected else 0.45)
				var hp := ease_px * (1.3 if lit else 1.0)
				var hx: float
				if e < 0:
					hx = clampf(x_of(s.start + blend_in), rect.position.x, rect.end.x - hp)
				else:
					hx = clampf(x_of(s.end - blend_out), rect.position.x + hp, rect.end.x)
				draw_colored_polygon(PackedVector2Array([Vector2(hx, rect.position.y),
						Vector2(hx - e * hp, rect.position.y), Vector2(hx, rect.position.y + hp)]), hc)
		var cond := _condition_label(tr, s)
		if cond != "" and host != null and host.has_method("section_live") and not host.section_live(tr, s):
			# Off under the preview's condition flags: dimmed.
			draw_rect(rect, Color(0, 0, 0, 0.5))
		if gradient:
			continue
		if tr is CineSubTrack:
			# Where the child ends inside the section (each pass when looping): its Time tracks
			# can make it end before or after the section's end.
			for te in CineSubTrack.child_ends(s, CineSubTrack.sequence_of(s)):
				var ex := x_of(te)
				if ex > rect.position.x + 1.0 and ex < rect.end.x - 1.0:
					draw_line(Vector2(ex, rect.position.y + 2.0 * u), Vector2(ex, rect.end.y - 2.0 * u),
							Color(1, 1, 1, 0.55), 1.0 * u)
		if s.hold_until_done:
			var x := rect.end.x
			draw_rect(Rect2(x - 7.0 * u, rect.position.y + 3.0 * u, 2.0 * u, rect.size.y - 6.0 * u), pal.accent)
			draw_rect(Rect2(x - 4.0 * u, rect.position.y + 3.0 * u, 2.0 * u, rect.size.y - 6.0 * u), pal.accent)
		# A band has no label (it would cover the keys at its start; UE shows none either).
		var label := tr.section_label(s) if not band else ""
		if tr is CineCameraCutTrack:
			label = camera_name(label)
		if cond != "":
			label = "? %s  %s" % [cond, label]
		if label != "" and rect.size.x > 20.0 * u:
			var lx := maxf(rect.position.x, 0.0) + 4.0 * u
			var max_w := maxf(rect.end.x - lx - 4.0 * u, 10.0)
			if thumbs:
				# Over the pictures: top left, on a dark plate.
				var tw := minf(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, max_w)
				draw_rect(Rect2(lx - 3.0 * u, rect.position.y + 1.0, tw + 6.0 * u, fs + 4.0 * u), Color(0, 0, 0, 0.6))
				draw_string(font, Vector2(lx, rect.position.y + 1.0 + fs), label, HORIZONTAL_ALIGNMENT_LEFT,
						max_w, fs, C_BAR_TEXT)
			else:
				draw_string(font, Vector2(lx, rect.position.y + rect.size.y * 0.5 + fs * 0.35), label,
						HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, Color(C_BAR_TEXT, 0.85))


## Name of the camera a cut shows: its node's, else its binding's.
func camera_name(id: StringName) -> String:
	var b: CineBinding = host.sequence.find_binding(id)
	if b == null:
		return String(id)
	var n: Node = host.node_of_binding(b, false) if host.has_method("node_of_binding") else null
	return String(n.name) if n != null else (b.name if b.name != "" else String(id))


## The section's own condition and its row's as text ("" without), for its label.
static func _condition_label(tr: CineTrack, s: CineSection) -> String:
	var parts: PackedStringArray = []
	for c in [s.condition, CineCondition.row_condition(tr, s.row)]:
		if not CineCondition.is_empty(c):
			parts.append(CineCondition.to_text(c))
	return ", ".join(parts)


func _thumbs() -> Object:
	if ruler_only:
		return null
	if host != null and host.has_method("cut_thumbs"):
		return host.cut_thumbs()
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


## A key mark, its shape by interpolation (as UE): circle = cubic, triangle = linear, square =
## constant, diamond = ease preset or an item key (event, pose...). One neutral fill, the accent
## colour when selected; the key under the mouse a little larger and brighter; dim: a summary key.
func _draw_key(p: Vector2, interp: int, selected: bool, is_item: bool, hovered := false, dim := false) -> void:
	var r := key_r * (1.25 if hovered else 1.0)
	var fill: Color = pal.accent if selected else pal.key
	if dim and not selected:
		# A summary key (binding row): darker, it stands for the keys below.
		fill = fill.lerp(pal.bg, 0.4)
	if hovered and not selected:
		fill = fill.lerp(Color.WHITE, 0.35)
	var line: Color = pal.key_line
	var w := maxf(ui_scale, 1.0)
	if is_item or interp == CineChannel.Interp.EASE:
		var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, line, w)
	elif interp == CineChannel.Interp.LINEAR:
		var pts := PackedVector2Array([p + Vector2(0, -r * 1.05), p + Vector2(r * 1.05, r * 0.8),
				p + Vector2(-r * 1.05, r * 0.8)])
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, line, w)
	elif interp == CineChannel.Interp.CONSTANT:
		var q := Rect2(p - Vector2(r, r) * 0.8, Vector2(r, r) * 1.6)
		draw_rect(q, fill)
		draw_rect(q, line, false, w)
	else:
		draw_circle(p, r * 0.9, fill)
		draw_arc(p, r * 0.9, 0.0, TAU, 16, line, w, true)
