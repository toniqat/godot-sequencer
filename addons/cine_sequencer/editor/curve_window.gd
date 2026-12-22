@tool
extends Window
## The curve editor window (DESIGN_EDITOR 10, UE5's Curve Editor tab), opened by the toolbar's
## Curves toggle. Laid out like the sequencer: the curve tools on top, the row tree (its own
## outliner over the panel's rows) with the current time field and a filter box above it and the
## transport under it, then the window's own timeline (ruler and marker strip only) with the curve
## view (curve_view.gd) over its lanes and a range bar under it. The breadcrumb right of the tools
## names the sequence and the row whose curves are shown.
##
## Not synced (default), the window has its own focused row (`focus`, a rows.gd row target kept
## like Selection's track / sub / binding) and its own time zoom and pan. With "Sync with
## Sequencer" on, clicking a row here selects it in the sequencer and the other way round, and
## the time axes (t0, pps) follow each other. Keys, sections and markers are always the panel's
## (one selection), as are the rows (expand / collapse, filter) and the playhead.
##
## panel: the sequencer panel (panel.gd). The window calls refresh() through the panel's signals
## (the main timeline drawing, selection changes) and follows the playhead in _process.
## Editor only, no class_name.

const FloatWindow := preload("res://addons/cine_sequencer/editor/float_window.gd")
const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")
const Transport := preload("res://addons/cine_sequencer/editor/transport.gd")
const RangeBar := preload("res://addons/cine_sequencer/editor/range_bar.gd")
const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const CurveView := preload("res://addons/cine_sequencer/editor/curve_view.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")

## Window size at the first opening, before the editor scale.
const START_SIZE := Vector2(1100, 620)
## Curve tools on the toolbar: [panel.curve_tool name, editor icon, text, tooltip]; [] = separator.
const TOOLS := [
	["frame_selection", "", "Frame", "Frame the selected keys (F)"],
	["frame_all", "", "Frame All", "Frame every curve (A)"],
	[],
	["auto", "CurveAuto", "Auto", "Cubic, automatic tangents"],
	["user", "CurveIn", "User", "Cubic, user tangents (both sides together)"],
	["break", "CurveOut", "Break", "Cubic, broken tangents (each side on its own)"],
	["linear", "CurveLinear", "Linear", "Linear interpolation"],
	["constant", "CurveConstant", "Constant", "Constant (stepped) interpolation"],
	[],
	["flatten", "", "Flatten", "Flatten the tangents of the selected keys"],
]
## Menus after the tools: [text, tooltip, [[panel.curve_tool name, item text] or [] (separator)]].
const MENUS := [
	["Tangents", "Tangent options of the selected keys", [["weighted", "Weighted Tangents"],
			["unweighted", "Unweighted Tangents"], [], ["bezier", "Convert Ease to Bezier"]]],
	["Filters", "Curve filters on the selected keys: reduce keys, Euler filter, smoothing",
			[["reduce_fine", "Reduce Keys (Fine)"], ["reduce_medium", "Reduce Keys (Medium)"],
			["reduce_coarse", "Reduce Keys (Coarse)"], [], ["euler", "Euler Filter"],
			["smooth_gaussian", "Smooth (Gaussian)..."], ["smooth_butterworth", "Smooth (Butterworth)..."]]],
]

var panel: Object
## The window's own focused row while not synced (track, sub, binding; nothing else is used).
var focus := Selection.new()
## "Sync with Sequencer": row selection and time axis shared with the sequencer.
var sync := false

var outliner: Outliner
var timeline: TimelineView
var curve_view: CurveView
var transport: Transport
var range_bar: RangeBar

var _bg: Panel
var _vscroll: VScrollBar
var _filter: LineEdit
var _sync_btn: CheckBox
var _norm_btn: Button
var _menus: Array = []            # [MenuButton, MENUS items]
var _crumb: Label
var _tools: Dictionary = {}       # curve_tool name -> Button
var _seq: CineSequence            # the sequence the window last showed
var _framed := false              # the timeline framed _seq since it changed
var _last_time := NAN
var _view := Vector2(NAN, NAN)    # (t0, pps) of the window's timeline after the last sync step
var _opened := false


func _init() -> void:
	title = "Curve Editor"
	visible = false
	transient = true
	wrap_controls = false
	add_child(FloatWindow.ShortcutRelay.new())
	close_requested.connect(func():
		if panel != null:
			panel.set_curves(false))


func build(p: Object) -> void:
	panel = p
	var s: float = panel._editor_scale()
	min_size = Vector2i(Vector2(480, 260) * s)
	size = Vector2i(START_SIZE * s)
	_bg = Panel.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# Tools, then the breadcrumb and the sync toggle at the right end.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 0)
	root.add_child(bar)
	for t in TOOLS:
		if t.is_empty():
			bar.add_child(VSeparator.new())
			continue
		var tool_name: String = t[0]
		_tools[tool_name] = Toolbar.make_button(bar, t[1], t[2], t[3], func(): panel.curve_tool(tool_name))
	_norm_btn = Toolbar.make_toggle(bar, "", "Normalized", "Normalized view: each curve fitted to 0..1 (N)",
			func(on): curve_view.set_normalized(on))
	bar.move_child(_norm_btn, 2)
	bar.add_child(VSeparator.new())
	for m in MENUS:
		var mb := MenuButton.new()
		mb.text = m[0]
		mb.flat = true
		mb.focus_mode = Control.FOCUS_NONE
		mb.tooltip_text = m[1]
		var items: Array = m[2]
		var pm := mb.get_popup()
		for i in items.size():
			if items[i].is_empty():
				pm.add_separator()
			else:
				pm.add_item(items[i][1], i)
		pm.id_pressed.connect(func(id): panel.curve_tool(items[id][0]))
		bar.add_child(mb)
		_menus.append([mb, items])
	_crumb = Label.new()
	_crumb.clip_text = true
	_crumb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_crumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crumb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_crumb.tooltip_text = "The sequence and the row whose curves are shown"
	_crumb.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.add_child(_crumb)
	bar.add_child(VSeparator.new())
	_sync_btn = CheckBox.new()
	_sync_btn.text = "Sync with Sequencer"
	_sync_btn.focus_mode = Control.FOCUS_NONE
	_sync_btn.tooltip_text = "Share the row selection and the time zoom / pan with the sequencer"
	_sync_btn.toggled.connect(func(on): panel.set_curve_sync(on))
	bar.add_child(_sync_btn)
	Toolbar.apply_icons(bar)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = int(300 * s)
	root.add_child(split)

	# Left: time field and filter, the row tree with its scroll bar, the transport.
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.custom_minimum_size.x = 200 * s
	split.add_child(left)
	var head := HBoxContainer.new()
	head.custom_minimum_size.y = TimelineView.HEAD_H * s
	head.add_theme_constant_override("separation", 2)
	left.add_child(head)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter Rows"
	_filter.tooltip_text = "Show only the rows whose name holds this text (the same filter as the sequencer's)"
	_filter.clear_button_enabled = true
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_filter.text_changed.connect(func(tx): panel.set_filter_text(tx))
	head.add_child(_filter)
	transport = Transport.new()
	transport.panel = panel
	transport.build()
	head.add_child(transport.picked_label)
	head.add_child(transport.time_edit)
	var tree := HBoxContainer.new()
	tree.add_theme_constant_override("separation", 0)
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(tree)
	outliner = Outliner.new()
	outliner.host = panel
	outliner.set_ui_scale(s)
	outliner.focus = focus
	outliner.click_fn = _row_clicked
	outliner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.add_child(outliner)
	_vscroll = VScrollBar.new()
	tree.add_child(_vscroll)
	left.add_child(transport)

	# Right: the ruler with the curves over its lanes, the range bar.
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 0)
	split.add_child(right)
	timeline = TimelineView.new()
	timeline.host = panel
	timeline.ruler_only = true
	timeline.set_ui_scale(s)
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	timeline.on_scroll = _scrolled
	right.add_child(timeline)
	outliner.tl = timeline
	curve_view = CurveView.new()
	curve_view.host = panel
	curve_view.tl = timeline
	curve_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	curve_view.offset_top = timeline.head_h
	timeline.add_child(curve_view)
	range_bar = RangeBar.new()
	range_bar.host = panel
	range_bar.timeline = timeline
	range_bar.build()
	right.add_child(range_bar)
	timeline.draw.connect(func():
		curve_view.queue_redraw()
		range_bar.refresh())
	timeline.resized.connect(_update_scroll)
	_vscroll.value_changed.connect(func(v):
		timeline.set_scroll_y(v)
		outliner.queue_redraw())
	_fit_footer.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_apply_style()


func _apply_style() -> void:
	if _bg == null or not is_inside_tree() or not Engine.is_editor_hint():
		return
	var base := EditorInterface.get_base_control()
	if base.has_theme_stylebox(&"PanelForeground", &"EditorStyles"):
		_bg.add_theme_stylebox_override(&"panel", base.get_theme_stylebox(&"PanelForeground", &"EditorStyles"))


## The transport and the range bar at one height (as the panel's footer).
func _fit_footer() -> void:
	transport.custom_minimum_size.y = 0
	range_bar.custom_minimum_size.y = 0
	var h := maxf(transport.get_combined_minimum_size().y, range_bar.get_combined_minimum_size().y)
	transport.custom_minimum_size.y = h
	range_bar.custom_minimum_size.y = h


## Shows the window (centred on the editor the first time, where it was afterwards).
func open() -> void:
	if not _opened:
		_opened = true
		popup_centered(size)
	else:
		show()
	grab_focus()
	refresh()


# --- selection and sync ---------------------------------------------------------------------------

## The selection whose focused row picks the curves: the panel's when synced, else the window's.
func source() -> Object:
	return panel.sel if sync else focus


## Turns "Sync with Sequencer" on or off. push: on turning it on, the window's row and time axis
## go to the sequencer (it was clicked here); off at load time. Turning it off keeps the
## sequencer's row as the window's own.
func set_sync(on: bool, push := true) -> void:
	sync = on
	_sync_btn.set_pressed_no_signal(on)
	outliner.focus = panel.sel if on else focus
	if on and push:
		if focus.track != null or focus.binding != null:
			panel.sel.binding = focus.binding
			panel.sel.track = focus.track
			panel.sel.sub = focus.sub
			panel.sel.tracks = focus.tracks
		var m: Object = panel.timeline
		m.t0 = timeline.t0
		m.pps = timeline.pps
		m.queue_redraw()
		panel.selection_changed()
	elif not on:
		focus.binding = panel.sel.binding
		focus.track = panel.sel.track
		focus.sub = panel.sel.sub
		focus.tracks = panel.sel.tracks
	_view = Vector2(timeline.t0, timeline.pps)
	panel.curves_changed()
	refresh()


func _row_clicked(i: int) -> void:
	if sync:
		panel.row_clicked(i)
		return
	var r: Dictionary = panel.rows.rows[i]
	focus.binding = r.binding
	focus.track = r.track if r.kind != "binding" else null
	focus.sub = Rows.sub_key(r) if r.kind != "binding" else ""
	focus.tracks = r.tracks
	focus.folder = r.folder
	panel.curves_changed()
	refresh()


## The text over an empty curve view: why it is empty.
func empty_text() -> String:
	var src := source()
	if src.track == null and src.binding == null:
		return "Select a row in the tree (or keys) to see its curves"
	return "This row has no curves (only number channels have curves)"


# --- refresh ------------------------------------------------------------------------------------

## Redraws the window's views, the time field, the scroll bar, the tools and the breadcrumb.
func refresh() -> void:
	if panel == null or not visible:
		return
	var seq: CineSequence = panel.sequence
	if seq != _seq:
		_seq = seq
		_framed = false
		focus.binding = null
		focus.track = null
	if seq != null and not _framed and timeline.size.x > 40.0:
		_framed = true
		if sync:
			timeline.t0 = panel.timeline.t0
			timeline.pps = panel.timeline.pps
		else:
			timeline.frame_range(0.0, seq.length)
		_view = Vector2(timeline.t0, timeline.pps)
	focus.prune(seq)
	if _filter.text != panel.filter_text() and not _filter.has_focus():
		_filter.text = panel.filter_text()
	transport.update_time(panel.time, seq, panel.show_frames, panel.preview.is_playing())
	transport.loop_btn.set_pressed_no_signal(panel.loop_on())
	outliner.queue_redraw()
	timeline.queue_redraw()
	curve_view.queue_redraw()
	_update_scroll()
	_update_tools()
	_update_crumb()


func set_sequence_enabled(on: bool) -> void:
	transport.set_sequence_enabled(on)
	range_bar.set_sequence_enabled(on)
	_filter.editable = on
	for b in _tools.values():
		b.disabled = not on
	_norm_btn.disabled = not on
	for m in _menus:
		m[0].disabled = not on
	refresh()


func _update_tools() -> void:
	var on: bool = panel.sequence != null
	for n in _tools:
		_tools[n].disabled = not on or not panel.curve_tool_ok(n)
	_norm_btn.set_pressed_no_signal(curve_view.normalized)
	for m in _menus:
		var pm: PopupMenu = m[0].get_popup()
		var items: Array = m[1]
		for i in items.size():
			if not items[i].is_empty():
				pm.set_item_disabled(pm.get_item_index(i), not on or not panel.curve_tool_ok(items[i][0]))


## "sequence > binding > track > channel" of the shown row, and the window title.
func _update_crumb() -> void:
	var seq: CineSequence = panel.sequence
	if seq == null:
		_crumb.text = ""
		title = "Curve Editor"
		return
	var parts: Array = [panel.sequence_title()]
	var src := source()
	if src.binding != null:
		parts.append(String(src.binding.name))
	if src.track != null:
		parts.append(panel.track_title(src.track))
		var sub: String = src.sub
		if sub != "":
			parts.append(sub.substr(sub.find(":") + 1) if sub.find(":") >= 0 else sub)
	_crumb.text = "  " + " > ".join(parts) + "  "
	title = "Curve Editor - %s" % parts[0]


func _update_scroll() -> void:
	var page := maxf(timeline.size.y - timeline.head_h, 1.0)
	_vscroll.max_value = maxf(panel.rows.height + 20.0, page)
	_vscroll.page = page
	_vscroll.set_value_no_signal(timeline.scroll_y)


func _scrolled() -> void:
	_vscroll.set_value_no_signal(timeline.scroll_y)
	outliner.queue_redraw()
	timeline.queue_redraw()


func _process(_delta: float) -> void:
	if panel == null or not visible:
		return
	if not _framed and panel.sequence != null:
		refresh()
	var playing: bool = panel.preview.is_playing()
	if panel.time != _last_time:
		_last_time = panel.time
		timeline.follow_time(panel.time, playing)
		transport.update_time(panel.time, panel.sequence, panel.show_frames, playing)
		timeline.queue_redraw()
	if sync:
		_sync_view()


## Synced time axes: the side that moved since the last step leads (the window first).
func _sync_view() -> void:
	var m: Object = panel.timeline
	var w := Vector2(timeline.t0, timeline.pps)
	if w != _view:
		if m.t0 != w.x or m.pps != w.y:
			m.t0 = w.x
			m.pps = w.y
			m.queue_redraw()
	elif m.t0 != w.x or m.pps != w.y:
		timeline.t0 = m.t0
		timeline.pps = m.pps
		timeline.queue_redraw()
	_view = Vector2(timeline.t0, timeline.pps)
