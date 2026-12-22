@tool
extends Control
## The outliner (DESIGN_EDITOR 4): one line per row of rows.gd, aligned with the timeline lanes.
## Bindings, tracks, channel groups and channels (Transform > Position > X), the sub tracks of a
## laned track; expand arrows; "+" to add a track (on a laned track: a sub track); drag to reorder
## among siblings (pinned rows: among the pinned ones); double click (or F2, the row menu's Rename)
## edits the name in place (Enter / focus out applies, Escape cancels); right click for the row
## menu, on the empty area under the rows for the Add menu (host.open_add_menu(pos), optional). A
## binding row shows the name of the node it resolved to (a scene node, or the preview's spawnable /
## stand-in, which carries the binding's name) and the icon of its class; a Property track reads as
## in the inspector ("Light > Energy").
##
## Row icons of the button blocks show for the selected node only (family_rows()): normal on the
## selected row, dim on the other rows of its node, the rows above it and its children; hidden on
## every other row, but a toggle that is on always shows in its colour. The row under the mouse shows
## all of its icons, the one under the mouse bright (button_alpha()).
##
## A spawned binding is dragged into an Empty (CineBinding.is_empty_node()) as into a folder.
##
## Folder rows (CineFolder) have an icon in the folder's colour, closed or open as the row is; double
## click it for the colour picker (host.edit_folder_color(folder, pos), optional). Top level bindings,
## master tracks and folders are dragged into a folder (dropped on its row, or among the rows in
## it), and out of it on a top level row or the empty area under the rows (drop_target()).
##
## Each binding / track / folder row has two button blocks, set apart by vertical lines:
## - left: pin, lock, enable toggles (lit when on).
##   Pin keeps the row at the top (no scroll), lock stops key / section edits, the enable toggle
##   switches the track off (a ban sign when off). Lock and enable reach every track below a binding
##   or a folder.
##   Pin only on top level rows, folders and master tracks (Rows.can_pin), not on the rows under a binding.
## Row backgrounds by depth (Rows.tier): top level bright, the rows right below less bright, the
## deeper ones dark.
## - "+" (no background, just left of the right block) on a binding (add a track), a laned track
##   (add a sub track), a track with channels (Transform: Position / Rotation / Scale) and a channel
##   group (Position: X / Y / Z): adds or removes channels (host.open_channel_menu(row, pos)). Dim,
##   brighter on the row under the mouse and on the selected row (add_alpha()).
## - right: previous key, key at the playhead, next key on every row but folders (a
##   group row: its channels, a channel row: that channel, a sub track: its section row); on a
##   camera binding and the Camera Cut row a camera button instead (camera lock: the 3D view looks
##   through it, one at a time).
## - value field (UX review D7), just left of the right block on a channel row and on the row of a
##   track with one channel: the channel's value at the playhead (host.channel_value_now). Drag
##   it sideways to change it (Shift: 10 times faster), click it to type a value: either keys the
##   channel at the playhead (one undo step), auto key or not. Read only on a locked / disabled
##   track and on a channel that is not a float.
##
## host: the panel (sequence, rows, sel, cmd, timeline, row_clicked(i), open_row_menu(i, pos),
## open_add_track_menu(binding, pos), rename_row(i), handle_key(event) -> bool, scroll_changed()).
## Optional: node_of_binding(binding, scene_only) -> Node (scene_only: null for a stand-in or a
## spawned node), apply_rename(binding or track, new name) (called by edit_name()), row_icon(row) -> Texture2D, is_camera_binding(binding) -> bool,
## camera_locked(row) -> bool, toggle_camera_lock(row), row_key_action(row index, "prev" | "key" |
## "next"), channel_value_now(track, channel) -> Variant (the value field), time (its key time),
## edited_live() (a value drag step), warn(text).
## A second outliner (the curve editor window) sets tl (its own timeline: scroll and wheel),
## focus (a selection whose focused row it highlights) and click_fn (row clicks, in place of
## host.row_clicked); left unset, they are host.timeline, host.sel and host.row_clicked.
## Editor only, no class_name.

const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const NodeInfo := preload("res://addons/cine_sequencer/editor/node_info.gd")
const Palette := preload("res://addons/cine_sequencer/editor/palette.gd")

## Folder icon colour of a folder without one of its own.
const FOLDER_COLOR := Color(0.8, 0.66, 0.42)
## Dropping a folder on this upper part of a folder row puts it before that folder, below: into it.
const DROP_BEFORE := 0.3
const INDENT := 14.0
const ICON_W := 18.0
const ROW_ICON := 16.0
## Half the length of the "+" button's strokes, and their width.
const ADD_R := 5.0
const ADD_W := 1.6
## Toggle and key buttons: BTN_W x BTN_H, one every BTN_STEP (a 2 px gap between them).
const BTN_W := 18.0
const BTN_H := 18.0
const BTN_STEP := BTN_W + 2.0
## Widths of the left (toggles) and right (keys / camera) button blocks.
const LEFT_W := BTN_STEP * 3 + 6.0
const RIGHT_W := BTN_STEP * 3 + 8.0
## Width of the value field, and the change per pixel of a drag on it (rotation channels: degrees).
const VALUE_W := 58.0
const VALUE_STEP := 0.01
const VALUE_STEP_ROT := 0.5

var host: Object
## The paired timeline (scroll, wheel), null: host.timeline.
var tl: Control
## The selection whose focused row is highlighted, null: host.sel.
var focus: Object
## Row clicks (index), unset: host.row_clicked.
var click_fn: Callable
## Colours (palette.gd), read from the editor theme when it changes.
var pal: Dictionary = Palette.DEFAULTS.duplicate()
## Editor scale (1 in tests): the sizes below are the constants times it (set_ui_scale()).
var ui_scale := 1.0
var indent := INDENT
var icon_w := ICON_W
var row_icon_px := ROW_ICON
var btn_w := BTN_W
var btn_h := BTN_H
var btn_step := BTN_STEP
var left_w := LEFT_W
var right_w := RIGHT_W
var value_w := VALUE_W
var _drag_row := -1
var _drag_obj: Resource            # what the dragged row stands for: the rows can be built again meanwhile
var _drag_serial := 0              # rows.serial _drag_row and _drop are for
var _family: Dictionary = {}       # family_rows(), kept while the rows and the focused row stay
var _family_key: Array = []
var _drag_on := false
var _press_y := 0.0
var _drop: Dictionary = {}         # where the dragged row would go (drop_target())
var _labels: Dictionary = {}       # "<node id>|<property>|<short>" -> inspector label
var _infos: Dictionary = {}        # binding -> {node (instance id), info (NodeInfo.entries)}
var _hover_btn := ""               # "<row>|<button name>" under the mouse, "" for none
var _hover_row := -1               # row under the mouse, -1 for none
var _edit: LineEdit                # the in-place name editor, null when closed
var _edit_target: Resource         # the binding / track being renamed
var _edit_lane := -1               # the sub track of it being renamed, -1 for the track itself
var _edit_from := ""               # its name when the edit opened
var _vdrag: Dictionary = {}        # value field drag: {row, track, channel, from, x, moved, value}
var _hover_value := -1             # row whose value field is under the mouse, -1 for none
var _vedit: LineEdit               # the value field's line edit, null when closed
var _vedit_target: Array = []      # [track, channel] it keys


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true


## Sizes for the editor scale s (the panel passes EditorInterface.get_editor_scale()).
func set_ui_scale(s: float) -> void:
	ui_scale = maxf(s, 0.1)
	indent = INDENT * ui_scale
	icon_w = ICON_W * ui_scale
	row_icon_px = ROW_ICON * ui_scale
	btn_w = BTN_W * ui_scale
	btn_h = BTN_H * ui_scale
	btn_step = BTN_STEP * ui_scale
	left_w = LEFT_W * ui_scale
	right_w = RIGHT_W * ui_scale
	value_w = VALUE_W * ui_scale
	queue_redraw()


func _scroll() -> float:
	var t := _tl()
	return t.scroll_y if t != null else 0.0


func _tl() -> Control:
	if tl != null:
		return tl
	return host.timeline if host != null else null


func _focus() -> Object:
	return focus if focus != null else host.sel


func _click(i: int) -> void:
	if click_fn.is_valid():
		click_fn.call(i)
	else:
		host.row_clicked(i)


func row_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	return Rect2(0, host.rows.screen_y(i, _scroll()), size.x, r.h)


func _row_at(y: float) -> int:
	return host.rows.row_at_screen(y, _scroll())


## The binding, track or folder a row stands for (its own toggles), null for the other rows.
static func row_object(r: Dictionary) -> Resource:
	match r.kind:
		"binding":
			return r.binding
		"track":
			return r.track
		"folder":
			return r.folder
	return null


## True for a row whose right block is the camera lock button: a camera binding, the Camera Cut row.
func is_camera_row(r: Dictionary) -> bool:
	if r.kind == "track":
		return r.single
	if r.kind == "binding" and host.has_method("is_camera_binding"):
		return host.is_camera_binding(r.binding)
	return false


## Left edge of the right block's first button: the three buttons centred in the block.
func _right_x() -> float:
	return size.x - right_w + (right_w - (btn_step * 3 - 2.0 * ui_scale)) * 0.5


# --- value field ----------------------------------------------------------------------------------

## The channel a row's value field shows: the channel of a channel row, the only channel of a track
## row (not a laned track, not the Camera Cut row); &"" for none.
static func value_channel(r: Dictionary) -> StringName:
	if r.kind == "channel":
		return r.channel
	if r.kind == "track" and not r.laned and not r.single and not r.merged:
		var e := Rows.channel_entries(r.track)
		if e.size() == 1:
			return e[0].name
	return &""


## The value the field of row r shows (a number), null for none.
func row_value(r: Dictionary) -> Variant:
	var ch := value_channel(r)
	if ch == &"" or host == null or not host.has_method("channel_value_now"):
		return null
	var v: Variant = host.channel_value_now(r.track, ch)
	return float(v) if v is float or v is int or v is bool else null


## True when the value field of row r can be changed: a float channel of a track that is not locked
## or disabled.
static func value_editable(r: Dictionary) -> bool:
	if r.frozen or value_channel(r) == &"":
		return false
	var ch := value_channel(r)
	for c in r.track.channels():
		if StringName(c.name) == ch:
			return int(c.get("type", CineChannel.ValueType.FLOAT)) == CineChannel.ValueType.FLOAT
	for sec in r.track.sections:
		if sec != null and sec.channels.has(ch):
			return sec.channels[ch].value_type == CineChannel.ValueType.FLOAT
	return true


## The value field of row i (Rect2() when the row has none, or the outliner is too narrow for it).
func value_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	if value_channel(r) == &"":
		return Rect2()
	var rect := row_rect(i)
	var u := ui_scale
	var x1 := size.x - right_w - 4.0 * u
	if x1 - value_w < _label_x(r, false) + 24.0 * u:
		return Rect2()   # a narrow outliner: the name first
	return Rect2(x1 - value_w, rect.position.y + 3.0 * u, value_w, rect.size.y - 6.0 * u)


## A value as the field shows it: up to three decimals, no "-0".
static func value_text(v: float) -> String:
	if absf(v) < 5e-4:
		return "0"
	var txt := "%.3f" % v
	return txt.trim_suffix("0").trim_suffix("0").trim_suffix("0").trim_suffix(".")


## Change per pixel of a value drag on a channel.
static func value_step(ch: StringName) -> float:
	return VALUE_STEP_ROT if String(ch).begins_with("rot") else VALUE_STEP


## Keys a value typed in the field (an expression such as "1.5 * 2" too) at the playhead.
func apply_value(tr: CineTrack, ch: StringName, text: String) -> bool:
	text = text.strip_edges()
	# Numbers and arithmetic only (an Expression with names would log errors).
	for c in text:
		if not c in "0123456789.+-*/() eE":
			return false
	var ex := Expression.new()
	if text == "" or ex.parse(text) != OK:
		return false
	var v: Variant = ex.execute([], null, false)
	if ex.has_execute_failed() or not (v is float or v is int):
		return false
	host.cmd.key_values(tr, host.time, {ch: float(v)})
	return true


## Opens a line edit over the value field of row i. Enter or focus out keys the typed value,
## Escape cancels.
func edit_value(i: int) -> void:
	finish_value_edit(false)
	var r: Dictionary = host.rows.rows[i]
	var v: Variant = row_value(r)
	if v == null or not value_editable(r):
		return
	var vr := value_rect(i)
	_vedit_target = [r.track, value_channel(r)]
	_vedit = LineEdit.new()
	_vedit.text = value_text(v)
	_vedit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_vedit.position = vr.position - Vector2(0, 2.0 * ui_scale)
	_vedit.size = vr.size + Vector2(0, 4.0 * ui_scale)
	_vedit.add_theme_constant_override("minimum_character_width", 0)
	_vedit.text_submitted.connect(func(_t): finish_value_edit(true))
	_vedit.focus_exited.connect(func(): finish_value_edit(true))
	_vedit.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
			finish_value_edit(false)
			grab_focus()
			get_viewport().set_input_as_handled())
	add_child(_vedit)
	_vedit.grab_focus()
	_vedit.select_all()
	queue_redraw()


## Closes the value line edit; apply: key the typed value.
func finish_value_edit(apply: bool) -> void:
	if _vedit == null:
		return
	var ed := _vedit
	var target := _vedit_target
	_vedit = null
	_vedit_target = []
	ed.hide()
	ed.queue_free()
	queue_redraw()
	if apply and not apply_value(target[0], target[1], ed.text) and host.has_method("warn"):
		host.warn("Not a number: %s" % ed.text)


## Buttons of a row: [{name, rect, on, enabled}]. name: pin, lock, enable (left block, on = the
## toggle is lit: pinned, locked, switched off; pin only on rows Rows.can_pin() allows, its slot
## left empty on the others), prev, key, next, camera (right block), add ("+":
## a track / sub track), channels ("+": add / remove channels, on a track with channels and on a
## channel group). The "+" buttons sit just left of the right block. enabled false: drawn faint, a
## click does nothing.
func row_buttons(i: int) -> Array:
	var r: Dictionary = host.rows.rows[i]
	var rect := row_rect(i)
	var out: Array = []
	var u := ui_scale
	var y := rect.position.y + (rect.size.y - 16.0 * u) * 0.5
	var by := rect.position.y + (rect.size.y - btn_h) * 0.5
	var obj := row_object(r)
	if obj != null:
		var x := 2.0 * u
		for b in [["pin", host.sequence.pins.has(obj)], ["lock", obj.locked], ["enable", not obj.enabled]]:
			if b[0] != "pin" or Rows.can_pin(r):
				out.append({"name": b[0], "rect": Rect2(x, by, btn_w, btn_h), "on": b[1], "enabled": true})
			x += btn_step
	if r.kind != "folder":
		var x := _right_x()
		if obj != null and is_camera_row(r):
			var locked: bool = host.camera_locked(r) if host.has_method("camera_locked") else false
			out.append({"name": "camera", "rect": Rect2(x + btn_step, by, btn_w, btn_h), "on": locked,
					"enabled": not r.off})
		else:
			for n in ["prev", "key", "next"]:
				var can: bool = not r.off if n != "key" else not r.frozen
				out.append({"name": n, "rect": Rect2(x, by, btn_w, btn_h), "on": false, "enabled": can})
				x += btn_step
	var add_rect := Rect2(size.x - right_w - icon_w - 2.0 * u, y, icon_w - 2.0 * u, 16.0 * u)
	if (r.kind == "track" and r.laned) or r.kind == "binding":
		out.append({"name": "add", "rect": add_rect, "on": false,
				"enabled": not (r.kind == "track" and r.frozen)})
	elif (r.kind == "track" and Rows.has_channel_menu(r.track)) or r.kind == "group":
		out.append({"name": "channels", "rect": add_rect, "on": false, "enabled": not r.frozen})
	return out


## Strength of the "+" of row i: dim, brighter on the row under the mouse and on the selected row,
## full with the mouse on the button itself.
func add_alpha(i: int, button: Dictionary) -> float:
	if not button.enabled:
		return 0.08
	if _hover_btn == "%d|%s" % [i, button.name]:
		return 0.95
	return 0.55 if _hover_row == i or _focus().row_selected(host.rows.rows[i]) else 0.2


## Rows of the selected node: 2 for a selected row, 1 for the others: the rows of its binding (or
## master track, folder), those below it and the ones above it. Rows of no kin are left out.
func family_rows() -> Dictionary:
	var f := _focus()
	var key := [host.rows.serial, f.track, f.binding, f.folder, f.sub]
	if key != _family_key:
		_family_key = key
		_family = _find_family()
	return _family


func _find_family() -> Dictionary:
	var out := {}
	var rs: Array = host.rows.rows
	for s in rs.size():
		if not _focus().row_selected(rs[s]):
			continue
		# The row of the node (or master track) the selected row is under.
		var top := s
		while top > 0 and rs[top].depth > 0 and not rs[top].kind in ["binding", "folder"] \
				and not (rs[s].binding == null and rs[top].kind == "track"):
			top -= 1
		var depth: int = rs[top].depth
		var i := top
		while i < rs.size() and rs[i].pinned == rs[top].pinned and (i == top or rs[i].depth > depth):
			out[i] = maxi(out.get(i, 0), 1)
			i += 1
		i = top - 1
		while i >= 0 and depth > 0 and rs[i].pinned == rs[top].pinned:
			if rs[i].depth < depth:
				depth = rs[i].depth
				out[i] = maxi(out.get(i, 0), 1)
			i -= 1
		out[s] = 2
	return out


## Strength of a toggle / key button of row i (0: not drawn). family: family_rows(). A toggle that is
## on has its own colour instead.
func button_alpha(i: int, button: Dictionary, family: Dictionary) -> float:
	var hovered := _hover_row == i
	if not hovered and not family.has(i):
		return 0.0
	if not button.enabled:
		return 0.08
	if _hover_btn == "%d|%s" % [i, button.name]:
		return 0.95
	return 0.55 if family.get(i, 0) == 2 else 0.22


func _arrow_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	var rect := row_rect(i)
	var u := ui_scale
	return Rect2(left_w + 4.0 * u + r.depth * indent, rect.position.y + (rect.size.y - 12.0 * u) * 0.5, 12.0 * u, 12.0 * u)


func _has_arrow(r: Dictionary) -> bool:
	match r.kind:
		"binding":
			return not r.binding.tracks.is_empty() or not r.binding.children.is_empty()
		"folder", "category":
			return true
		"track":
			return Rows.has_channels(r.track) or Rows.is_laned(r.track)
		"group":
			return true
	return false


func _expanded(r: Dictionary) -> bool:
	return host.rows.row_open(r)


## Text of a row: the node's name for a binding that resolved to one (a scene node, or a preview
## spawnable / stand-in, named after the binding by the panel), the inspector's name
## for a Property track of a resolved binding, row_label() for the rest.
func label_of(r: Dictionary) -> String:
	if host == null or not host.has_method("node_of_binding") or r.binding == null:
		return row_label(r)
	if r.kind == "binding":
		var n: Node = host.node_of_binding(r.binding, false)
		if n == null:
			return row_label(r)
		return String(n.name) + ("  (runtime)" if r.binding.runtime_bound else "")
	if r.kind == "track" and r.track is CinePropertyTrack and r.track.display_name == "":
		var n: Node = host.node_of_binding(r.binding, false)
		if n != null:
			# Under its class rows only the property's own name.
			var short: bool = not r.path.is_empty()
			var key := "%d|%s|%s" % [n.get_instance_id(), r.track.property, short]
			if not _labels.has(key):
				var full := NodeInfo.label_in(_info_of(r.binding, n).info, String(r.track.property))
				_labels[key] = NodeInfo.last_part(full) if short else full
			return _labels[key]
	return row_label(r)


## Forgets the inspector names and classes (a script of a bound node may have changed).
func clear_labels() -> void:
	_labels.clear()
	for b in _infos.keys():
		_infos[b].node = 0


## Class rows of a binding (rows.gd groups_fn) from the node it resolved to. A node that is gone for
## now (a spawnable outside its time) keeps the classes it had, so rows do not jump while scrubbing.
func groups_of(b: CineBinding) -> Dictionary:
	var n: Node = host.node_of_binding(b, false) if host != null and host.has_method("node_of_binding") else null
	if n != null:
		_info_of(b, n)
	if not _infos.has(b):
		return {"order": [], "of": {}}
	var g := NodeInfo.groups_at(_infos[b].places, b.tracks)
	g["own"] = _infos[b].own
	return g


## What the inspector lists for the node n of a binding, read once until clear_labels().
func _info_of(b: CineBinding, n: Node) -> Dictionary:
	if not _infos.has(b) or _infos[b].node != n.get_instance_id():
		var info := NodeInfo.entries(n)
		_infos[b] = {"node": n.get_instance_id(), "info": info, "places": NodeInfo.places_of(info),
				"own": NodeInfo.own_class(n)}
	return _infos[b]


## Text of a row from the sequence alone (no scene).
static func row_label(r: Dictionary) -> String:
	match r.kind:
		"binding":
			var b: CineBinding = r.binding
			var n := b.name if b.name != "" else String(b.id)
			if b.kind == CineBinding.Kind.SPAWN:
				return n if b.is_empty_node() else n + "  (spawn)"
			if b.waits_for_bind():
				return n + "  (runtime)"
			return n
		"track":
			return track_label(r.track) + condition_suffix(r.track.condition)
		"channel":
			return r.label if r.label != "" else String(r.channel)
		"subtrack":
			return r.label + condition_suffix(CineCondition.row_condition(r.track, maxi(r.lane, 0)))
		"group", "folder", "category":
			return r.label
	return ""


## "  ? a, !b" after the name of a row with a condition (RUNTIME 4.9), "" without.
static func condition_suffix(cond: Dictionary) -> String:
	if CineCondition.is_empty(cond):
		return ""
	return "  ? %s%s" % [CineCondition.to_text(cond), " (every frame)" if cond.get("every_frame", false) else ""]


static func track_label(tr: CineTrack) -> String:
	if tr.display_name != "":
		return tr.display_name
	if tr is CinePropertyTrack:
		return NodeInfo.plain_label(String(tr.property))
	if tr.is_missing():
		return "%s (not registered)" % tr.type
	return tr.type_name()


func _gui_input(event: InputEvent) -> void:
	if host == null or host.sequence == null:
		return
	if event is InputEventKey and event.pressed:
		if host.handle_key(event):
			accept_event()
		return
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if e.pressed:
				finish_edit(true)
				finish_value_edit(true)
				_tl().wheel_scroll(e)
				_update_hover(e.position)
			accept_event()
			return
		var i: int = _row_at(e.position.y)
		if e.pressed:
			finish_edit(true)
			finish_value_edit(true)
			grab_focus()
		if e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			_press(i, e)
			accept_event()
		elif e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
			_release()
			accept_event()
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and i >= 0:
			_click(i)
			host.open_row_menu(i, get_screen_transform() * e.position)
			accept_event()
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			# The empty area under the rows: the Add menu, as UE.
			if host.has_method("open_add_menu"):
				host.open_add_menu(get_screen_transform() * e.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var e := event as InputEventMouseMotion
		if not _vdrag.is_empty():
			_value_drag(e)
			return
		if _drag_row < 0 or not _follow_drag():
			_update_hover(e.position)
			return
		if not _drag_on and absf(e.position.y - _press_y) > 6.0:
			_drag_on = true
		if _drag_on:
			_drop = drop_target(_drag_row, e.position.y)
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		pal = Palette.of(self)
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT and (_hover_btn != "" or _hover_row >= 0 or _hover_value >= 0):
		_hover_btn = ""
		_hover_row = -1
		_hover_value = -1
		queue_redraw()


## The rows were built again during a row drag (an undo, a filter): the dragged row is found again, or
## the drag ends when it is gone. False without a drag.
func _follow_drag() -> bool:
	if _drag_row < 0:
		return false
	if _drag_serial == host.rows.serial:
		return true
	_drag_serial = host.rows.serial
	_drop = {}
	for i in host.rows.rows.size():
		if row_object(host.rows.rows[i]) == _drag_obj:
			_drag_row = i
			return true
	stop_drag()
	return false


## Drops a row or value drag without doing anything (the sequence changes, the row is gone).
func stop_drag() -> void:
	if _vdrag.get("moved", false) and host.cmd.is_open():
		host.cmd.cancel()
	_vdrag = {}
	_drag_row = -1
	_drag_obj = null
	_drag_on = false
	_drop = {}
	queue_redraw()


## A drag on a value field: past 3 px it opens one undo step and keys the channel live.
func _value_drag(e: InputEventMouseMotion) -> void:
	var dx: float = e.position.x - float(_vdrag.x)
	if not _vdrag.moved:
		if absf(dx) < 3.0:
			return
		_vdrag.moved = true
		host.cmd.begin("Key value")
	elif not host.cmd.is_open():
		stop_drag()   # an undo ended the edit
		return
	var step := value_step(_vdrag.channel) * (10.0 if e.shift_pressed else 1.0)
	_vdrag.value = float(_vdrag.from) + dx * step
	host.cmd.key_values_live(_vdrag.track, host.time, {_vdrag.channel: _vdrag.value})
	if host.has_method("edited_live"):
		host.edited_live()   # the preview shows the value while dragging
	queue_redraw()


## Remembers which row button / value field is under the mouse, for the hover look.
func _update_hover(pos: Vector2) -> void:
	var key := ""
	var i: int = _row_at(pos.y)
	var hv := -1
	if i >= 0:
		for b in row_buttons(i):
			if b.rect.has_point(pos):
				key = "%d|%s" % [i, b.name]
				break
		if value_rect(i).has_point(pos) and value_editable(host.rows.rows[i]):
			hv = i
	mouse_default_cursor_shape = Control.CURSOR_HSIZE if hv >= 0 else Control.CURSOR_ARROW
	if key != _hover_btn or i != _hover_row or hv != _hover_value:
		_hover_btn = key
		_hover_row = i
		_hover_value = hv
		queue_redraw()


func _press(i: int, e: InputEventMouseButton) -> void:
	if i < 0:
		return
	var r: Dictionary = host.rows.rows[i]
	for b in row_buttons(i):
		if b.rect.has_point(e.position):
			_button(i, b, e)
			return
	if _has_arrow(r) and _arrow_rect(i).grow(3).has_point(e.position):
		_toggle_expand(r)
		return
	if value_rect(i).has_point(e.position) and row_value(r) != null:
		_click(i)
		if value_editable(r):
			_vdrag = {"row": i, "track": r.track, "channel": value_channel(r), "from": row_value(r),
					"x": e.position.x, "moved": false, "value": row_value(r)}
		elif host.has_method("warn"):
			host.warn("Track is locked or disabled" if r.frozen else "This channel is not a number")
		return
	if e.double_click and r.kind == "folder" and _icon_rect(i).grow(2.0 * ui_scale).has_point(e.position) \
			and host.has_method("edit_folder_color"):
		host.edit_folder_color(r.folder, get_screen_transform() * e.position)
		return
	if e.double_click and can_rename(r) and e.position.x > left_w:
		host.rename_row(i)
		return
	_click(i)
	if row_object(r) != null:
		_drag_row = i
		_drag_obj = row_object(r)
		_drag_serial = host.rows.serial
		_drag_on = false
		_drop = {}
		_press_y = e.position.y


func _release() -> void:
	if not _vdrag.is_empty():
		var d := _vdrag
		_vdrag = {}
		if d.moved:
			host.cmd.commit()
		elif d.row < host.rows.rows.size() and host.rows.rows[d.row].track == d.track \
				and value_channel(host.rows.rows[d.row]) == d.channel:
			edit_value(d.row)
		queue_redraw()
		return
	if _drag_on and _follow_drag() and not _drop.is_empty():
		if _drop.mode == "reorder":
			_reorder(_drag_row, _drop.row)
		else:
			var into: Resource = _drop.get("empty")
			var moved := row_object(host.rows.rows[_drag_row])
			if into != null:
				host.cmd.move_to_empty(moved, into, _drop.at)
			else:
				into = _drop.folder
				host.cmd.move_to_folder([moved], into, _drop.at)
			if _drop.mode == "into" and into != null and host.rows.collapsed.erase(into):
				host.rebuild_rows()   # a closed folder opens to show what went in
	_drag_row = -1
	_drag_obj = null
	_drag_on = false
	_drop = {}
	queue_redraw()


## What dropping row from_i at y does: {} for nothing, else {mode, row, folder, at}. mode "into": to
## the end of folder (null: the top level), its row is framed; "line": to folder, in the place of
## `at` (empty: the Empty it goes in, instead of a folder); "root": out of its folder (the empty area under the rows); "reorder": among its siblings.
func drop_target(from_i: int, y: float) -> Dictionary:
	var rs: Array = host.rows.rows
	if from_i < 0 or from_i >= rs.size():
		return {}
	var a: Dictionary = rs[from_i]
	var obj := row_object(a)
	var cmd = host.cmd
	var i := _row_at(y)
	if i == from_i:
		return {}
	var movable: bool = cmd.can_move_to_folder(obj)
	var cur: CineFolder = cmd.folder_of(obj) if movable else null
	var cur_empty: CineBinding = cmd.empty_of(obj)
	if i < 0:
		if (cur != null or cur_empty != null) and y >= host.rows.screen_y(rs.size() - 1, _scroll()) + rs.back().h:
			return {"mode": "root", "row": rs.size() - 1, "folder": null, "at": null}
		return {}
	var b: Dictionary = rs[i]
	var reorder := {"mode": "reorder", "row": i, "folder": null, "at": null}
	if not movable:
		return reorder
	if b.kind == "folder":
		if obj is CineFolder or (a.pin_root and b.pin_root):
			var rect := row_rect(i)
			if y < rect.position.y + rect.size.y * DROP_BEFORE:
				if a.pin_root and b.pin_root:
					return reorder
				var above: CineFolder = cmd.folder_of(b.folder)
				if cmd.can_move_to_folder(obj, above):
					return {"mode": "line", "row": i, "folder": above, "at": b.folder}
				return {}
		if cur == b.folder or not cmd.can_move_to_folder(obj, b.folder):
			return {}
		return {"mode": "into", "row": i, "folder": b.folder, "at": null}
	if a.pin_root or b.pin_root:
		return reorder
	if b.binding != null:
		# Into an Empty: on its row (the upper part: beside it), or among the rows in it.
		var rect := row_rect(i)
		if b.kind == "binding" and cmd.can_move_to_empty(obj, b.binding) \
				and y >= rect.position.y + rect.size.y * DROP_BEFORE:
			if cur_empty == b.binding:
				return {}
			return {"mode": "into", "row": i, "folder": null, "empty": b.binding, "at": null}
		var holder: CineBinding = cmd.empty_of(b.binding)
		if holder != null and cmd.can_move_to_empty(obj, holder):
			if cur_empty == holder:
				return reorder
			return {"mode": "line", "row": i, "folder": null, "empty": holder, "at": b.binding}
	# A row among others: in the folder its top level binding / master track is in.
	var top := _top_object(b)
	var folder: CineFolder = cmd.folder_of(top)
	if folder == cur and cur_empty == null:
		return reorder
	if not cmd.can_move_to_folder(obj, folder):
		return {}
	return {"mode": "line", "row": i, "folder": folder, "at": top}


## The top level binding (or the master track) a row is of or under.
func _top_object(r: Dictionary) -> Resource:
	if r.binding == null:
		return r.track
	var parents := Rows.parent_map(host.sequence)
	var out: Resource = r.binding
	while parents.get(out) is CineBinding:
		out = parents[out]
	return out


## Moves the dragged binding / track to the drop row's place among its siblings.
func _reorder(from_i: int, to_i: int) -> void:
	var a: Dictionary = host.rows.rows[from_i]
	var b: Dictionary = host.rows.rows[to_i]
	var cmd = host.cmd
	if a.pin_root or b.pin_root:
		# The order of the pinned block is the order of sequence.pins.
		if a.pin_root and b.pin_root:
			cmd.move_pin(row_object(a), row_object(b))
		return
	if a.pinned != b.pinned:
		return
	if a.kind == "folder":
		return   # folders move by drop_target()
	if a.kind == "track" and b.kind == "track" and cmd.owner_of_track(a.track) == cmd.owner_of_track(b.track):
		if a.path != b.path:
			return   # its class is the property's, not a place to choose
		var owner: Resource = cmd.owner_of_track(a.track)
		var arr: Array = owner.tracks if owner is CineBinding else host.sequence.master_tracks
		cmd.move_track(a.track, arr.find(b.track) - arr.find(a.track))
	elif a.kind == "binding" and b.kind == "binding":
		var la: Dictionary = cmd._binding_list_of(a.binding)
		var lb: Dictionary = cmd._binding_list_of(b.binding)
		if not la.is_empty() and la.owner == lb.owner:
			cmd.move_binding(a.binding, la.array.find(b.binding) - la.array.find(a.binding))


func _button(i: int, b: Dictionary, e: InputEventMouseButton) -> void:
	var r: Dictionary = host.rows.rows[i]
	if not b.enabled:
		return
	var obj := row_object(r)
	match b.name:
		"channels":
			if host.has_method("open_channel_menu"):
				host.open_channel_menu(r, get_screen_transform() * e.position)
		"add":
			if r.kind == "track":
				host.cmd.add_lane(r.track)
			else:
				host.open_add_track_menu(r.binding, get_screen_transform() * e.position)
		"pin":
			host.cmd.set_pinned(obj, not b.on)
		"lock":
			host.cmd.set_props(obj, {"locked": not obj.locked}, "Unlock" if obj.locked else "Lock")
		"enable":
			host.cmd.set_props(obj, {"enabled": not obj.enabled}, "Enable" if not obj.enabled else "Disable")
		"camera":
			if host.has_method("toggle_camera_lock"):
				host.toggle_camera_lock(r)
				queue_redraw()
		"prev", "key", "next":
			if host.has_method("row_key_action"):
				host.row_key_action(i, b.name)


func _toggle_expand(r: Dictionary) -> void:
	host.rows.toggle_row(r)
	host.rebuild_rows()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), pal.panel)
	if host == null or host.sequence == null:
		return
	# Rows that scroll, then the pinned block over them.
	_draw_rows(false)
	var pin_h: float = host.rows.pinned_h
	if pin_h > 0.0:
		draw_rect(Rect2(0, 0, size.x, pin_h), pal.panel)
		_draw_rows(true)
		draw_line(Vector2(0, pin_h - 1.0), Vector2(size.x, pin_h - 1.0), Color(pal.accent, 0.45), 2.0)
	# The lines that set the button blocks apart.
	draw_line(Vector2(left_w, 0), Vector2(left_w, size.y), Color(pal.line, 0.9), 1.0)
	draw_line(Vector2(size.x - right_w, 0), Vector2(size.x - right_w, size.y), Color(pal.line, 0.9), 1.0)
	if _drag_on and not _drop.is_empty() and _drop.row < host.rows.rows.size():
		var rr := row_rect(_drop.row)
		if _drop.mode == "into":
			draw_rect(rr, Color(pal.accent, 0.15))
			draw_rect(rr.grow(-1.0), pal.accent, false, 2.0)
		else:
			var ly: float = rr.end.y if _drop.mode == "root" else rr.position.y
			draw_line(Vector2(0, ly), Vector2(size.x, ly), pal.accent, 2.0)


func _draw_rows(pinned: bool) -> void:
	var font := get_theme_default_font()
	var fs := get_theme_default_font_size()
	var small := maxi(fs - 3, 9)
	var top_limit: float = 0.0 if pinned else host.rows.pinned_h
	var family := family_rows()
	for i in host.rows.shown_range(pinned, _scroll(), size.y):
		var r: Dictionary = host.rows.rows[i]
		var rect := row_rect(i)
		if rect.end.y <= top_limit or rect.position.y > size.y:
			continue
		draw_rect(rect, [pal.tier0, pal.tier1, pal.row][Rows.tier(r)])
		if _focus().row_selected(r):
			draw_rect(rect, pal.selected_row)
		# Colour label (stage 8): a strip at the left edge (a folder's colour, a binding's / track's).
		var label_col := Rows.label_color(host.sequence, r)
		if label_col.a > 0.0:
			draw_rect(Rect2(rect.position.x, rect.position.y + 1.0, 3.0 * ui_scale, rect.size.y - 2.0), label_col)
		draw_line(Vector2(0, rect.end.y - 0.5), Vector2(size.x, rect.end.y - 0.5), pal.line)
		var line_h := rect.size.y
		if _has_arrow(r):
			var a := _arrow_rect(i)
			var c := a.get_center()
			var u := ui_scale
			var pts := PackedVector2Array([c + Vector2(-3, -4) * u, c + Vector2(4, 0) * u, c + Vector2(-3, 4) * u]) \
					if not _expanded(r) else PackedVector2Array([c + Vector2(-4, -3) * u, c + Vector2(4, -3) * u, c + Vector2(0, 4) * u])
			draw_colored_polygon(pts, pal.dim_text)
		var icon: Texture2D = host.row_icon(r) if host.has_method("row_icon") else null
		var x := _label_x(r, icon != null or r.kind == "folder")
		if r.kind == "folder":
			var fc: Color = folder_color(r.folder)
			draw_folder_icon(self, _icon_rect(i), _expanded(r), Color(fc, 0.45) if r.off else fc)
		elif icon != null:
			draw_texture_rect(icon, Rect2(x - row_icon_px - 4.0 * ui_scale, rect.position.y + (line_h - row_icon_px) * 0.5, row_icon_px, row_icon_px), false,
					Color(1, 1, 1, 0.45) if r.off else Color.WHITE)
		var tcol: Color = pal.text
		if r.kind == "channel" or r.kind == "group" or r.kind == "subtrack":
			tcol = pal.dim_text
		if r.off or (r.kind == "track" and r.track.is_missing()):
			tcol = Color(pal.dim_text, 0.6)
		var buttons := row_buttons(i)
		var max_w: float = size.x - right_w - x - 8.0
		for b in buttons:
			if b.name == "add" or b.name == "channels":
				max_w = b.rect.position.x - x - 4.0
		var vr := value_rect(i)
		if vr.size.x > 0.0:
			max_w = minf(max_w, vr.position.x - x - 4.0)
			_draw_value(i, r, vr, font, small)
		var fsz := small if r.kind == "channel" or r.kind == "group" or r.kind == "subtrack" else fs
		# The line edit of an in-place rename covers the name.
		var editing: bool = _edit != null and _edit_target != null \
				and (r.track == _edit_target and r.kind == "subtrack" and r.lane == _edit_lane if _edit_lane >= 0 \
				else row_object(r) == _edit_target)
		if not editing:
			draw_string(font, Vector2(x, rect.position.y + line_h * 0.5 + fsz * 0.35), label_of(r),
					HORIZONTAL_ALIGNMENT_LEFT, maxf(max_w, 10.0), fsz, tcol)
		for b in buttons:
			var hover: bool = b.enabled and _hover_btn == "%d|%s" % [i, b.name]
			if b.name == "add" or b.name == "channels":
				# A plain "+", no background.
				var pc := Color(pal.icon, add_alpha(i, b))
				var c: Vector2 = b.rect.get_center()
				draw_line(c - Vector2(ADD_R, 0) * ui_scale, c + Vector2(ADD_R, 0) * ui_scale, pc, ADD_W * ui_scale, true)
				draw_line(c - Vector2(0, ADD_R) * ui_scale, c + Vector2(0, ADD_R) * ui_scale, pc, ADD_W * ui_scale, true)
				continue
			var lit: Color = pal.ban if b.name == "enable" else pal.accent
			var alpha := button_alpha(i, b, family)
			var col := Color(pal.icon, alpha)
			if b.on:
				col = lit.lerp(Color.WHITE, 0.25) if hover else lit
				draw_rect(b.rect, Color(lit, 0.16))
			elif alpha <= 0.0:
				continue
			elif hover:
				draw_rect(b.rect, Color(pal.icon, 0.07))
			# The icon shapes are drawn for 1x: scaled around the button's centre.
			draw_set_transform(b.rect.get_center(), 0.0, Vector2(ui_scale, ui_scale))
			draw_button_icon(self, b.name, b.on, Vector2.ZERO, col)
			draw_set_transform(Vector2.ZERO)


## The value field of row i: the number right aligned on a faint box (brighter under the mouse),
## the dragged value while a drag runs; nothing without a value or under its line edit.
func _draw_value(i: int, r: Dictionary, vr: Rect2, font: Font, fs: int) -> void:
	if _vedit != null and not _vedit_target.is_empty() and _vedit_target[0] == r.track \
			and _vedit_target[1] == value_channel(r):
		return
	var dragging: bool = not _vdrag.is_empty() and _vdrag.track == r.track and _vdrag.channel == value_channel(r)
	var v: Variant = _vdrag.value if dragging else row_value(r)
	if v == null:
		return
	var editable := value_editable(r)
	if editable:
		draw_rect(vr, Color(pal.icon, 0.1 if _hover_value == i or dragging else 0.045))
	var col: Color = pal.text if editable else Color(pal.dim_text, 0.7)
	if dragging:
		col = pal.accent
	draw_string(font, Vector2(vr.position.x, vr.position.y + vr.size.y * 0.5 + fs * 0.35), value_text(v),
			HORIZONTAL_ALIGNMENT_RIGHT, vr.size.x - 4.0 * ui_scale, fs, col)


## Where the name of a row starts (after the indent, the expand arrow and the icon).
func _label_x(r: Dictionary, has_icon: bool) -> float:
	var u := ui_scale
	return left_w + 4.0 * u + r.depth * indent + 16.0 * u + (row_icon_px + 4.0 * u if has_icon else 0.0)


## The icon of row i (rows with one), left of its name.
func _icon_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	var rect := row_rect(i)
	return Rect2(_label_x(r, true) - row_icon_px - 4.0 * ui_scale, rect.position.y + (rect.size.y - row_icon_px) * 0.5,
			row_icon_px, row_icon_px)


static func folder_color(f: CineFolder) -> Color:
	return Color(f.color, 1.0) if f.color.a > 0.0 else FOLDER_COLOR


## Draws a folder in rect on ci: closed, or open (its front leaning forward).
static func draw_folder_icon(ci: CanvasItem, rect: Rect2, open: bool, col: Color) -> void:
	var k := rect.size.x / 16.0
	var shape := func(pts: Array) -> PackedVector2Array:
		return PackedVector2Array(pts.map(func(p): return rect.position + p * k))
	var right := 12.5 if open else 14.5
	ci.draw_colored_polygon(shape.call([Vector2(1.5, 3.0), Vector2(6.0, 3.0), Vector2(7.5, 4.5),
			Vector2(right, 4.5), Vector2(right, 13.0), Vector2(1.5, 13.0)]), Color(col.darkened(0.35), col.a))
	if open:
		ci.draw_colored_polygon(shape.call([Vector2(4.5, 7.5), Vector2(15.5, 7.5), Vector2(12.5, 13.0),
				Vector2(1.5, 13.0)]), col)
	else:
		ci.draw_colored_polygon(shape.call([Vector2(1.5, 6.0), Vector2(14.5, 6.0), Vector2(14.5, 13.0),
				Vector2(1.5, 13.0)]), col)


# --- in-place rename ----------------------------------------------------------------------------------

## True for a row whose name can be edited: a binding, a track, a folder, a sub track.
static func can_rename(r: Dictionary) -> bool:
	return row_object(r) != null or r.kind == "subtrack"


## Opens a line edit over the name of row i (can_rename()). Enter or focus out applies
## through host.apply_rename(target, text), Escape cancels. An unchanged name does nothing.
func edit_name(i: int) -> void:
	finish_edit(false)
	if host == null or i < 0 or i >= host.rows.rows.size():
		return
	var r: Dictionary = host.rows.rows[i]
	if not can_rename(r):
		return
	var rect := row_rect(i)
	var icon: Texture2D = host.row_icon(r) if host.has_method("row_icon") else null
	var x := _label_x(r, icon != null or r.kind == "folder") - 3.0
	var right := size.x - right_w - 4.0
	for b in row_buttons(i):
		if b.name == "add" or b.name == "channels":
			right = b.rect.position.x - 2.0
	_edit_lane = r.lane if r.kind == "subtrack" else -1
	_edit_target = r.track if _edit_lane >= 0 else row_object(r)
	_edit_from = r.label if _edit_lane >= 0 else label_of(r).trim_suffix("  (runtime)").trim_suffix("  (spawn)")
	_edit = LineEdit.new()
	_edit.text = _edit_from
	_edit.position = Vector2(x, rect.position.y + 1.0)
	_edit.size = Vector2(maxf(right - x, 60.0), rect.size.y - 2.0)
	_edit.add_theme_constant_override("minimum_character_width", 0)
	_edit.text_submitted.connect(func(_t): finish_edit(true))
	_edit.focus_exited.connect(func(): finish_edit(true))
	_edit.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
			finish_edit(false)
			grab_focus()
			get_viewport().set_input_as_handled())
	add_child(_edit)
	_edit.grab_focus()
	_edit.select_all()
	queue_redraw()


func is_editing() -> bool:
	return _edit != null


## Closes the line edit; apply: hand a changed, non empty name to the host.
func finish_edit(apply: bool) -> void:
	if _edit == null:
		return
	var ed := _edit
	var target := _edit_target
	var text := ed.text.strip_edges()
	var lane := _edit_lane
	_edit = null
	_edit_target = null
	_edit_lane = -1
	ed.hide()
	ed.queue_free()
	queue_redraw()
	if apply and lane >= 0 and target != null and text != "" and text != _edit_from:
		host.cmd.rename_lane(target, lane, text)
	elif apply and target != null and text != "" and text != _edit_from and host.has_method("apply_rename"):
		host.apply_rename(target, text)


## Draws a row button's icon around c on ci.
## pin: a push pin, its needle out when off, pushed in (no needle, lower) when on.
## lock: an open padlock when off, closed when on. enable: a check mark, a ban sign when on
## (the track is off). prev / next: a key diamond with an arrow; key: a diamond with a plus.
## camera: a camera body with a lens.
static func draw_button_icon(ci: CanvasItem, name: String, on: bool, c: Vector2, col: Color) -> void:
	match name:
		"pin":
			var d := Vector2(0, 2.5) if on else Vector2.ZERO
			ci.draw_rect(Rect2(c + d + Vector2(-3.5, -6.5), Vector2(7.0, 2.0)), col)
			ci.draw_colored_polygon(PackedVector2Array([c + d + Vector2(-2.0, -4.5), c + d + Vector2(2.0, -4.5),
					c + d + Vector2(3.0, -0.5), c + d + Vector2(-3.0, -0.5)]), col)
			ci.draw_line(c + d + Vector2(-5.0, 0.0), c + d + Vector2(5.0, 0.0), col, 1.5, true)
			if not on:
				ci.draw_line(c + Vector2(0, 0.5), c + Vector2(0, 6.5), col, 1.5, true)
		"lock":
			if on:
				ci.draw_arc(c + Vector2(0, -2.0), 3.0, PI, TAU, 12, col, 1.5, true)
				ci.draw_line(c + Vector2(-3.0, -2.0), c + Vector2(-3.0, -0.5), col, 1.5, true)
				ci.draw_line(c + Vector2(3.0, -2.0), c + Vector2(3.0, -0.5), col, 1.5, true)
			else:
				# Shackle lifted out of the body on the left.
				ci.draw_arc(c + Vector2(0, -4.0), 3.0, PI, TAU, 12, col, 1.5, true)
				ci.draw_line(c + Vector2(-3.0, -4.0), c + Vector2(-3.0, -3.0), col, 1.5, true)
				ci.draw_line(c + Vector2(3.0, -4.0), c + Vector2(3.0, -0.5), col, 1.5, true)
			ci.draw_rect(Rect2(c + Vector2(-4.5, -0.5), Vector2(9.0, 6.5)), col)
		"enable":
			if on:
				ci.draw_arc(c, 5.5, 0.0, TAU, 24, col, 1.5, true)
				ci.draw_line(c + Vector2(-3.9, -3.9), c + Vector2(3.9, 3.9), col, 1.5, true)
			else:
				ci.draw_polyline(PackedVector2Array([c + Vector2(-5.0, 0.0), c + Vector2(-1.5, 3.5),
						c + Vector2(5.0, -3.5)]), col, 1.8, true)
		"key":
			_diamond(ci, c, 5.5, col)
			ci.draw_line(c + Vector2(-2.5, 0), c + Vector2(2.5, 0), Color(0, 0, 0, 0.7), 1.2)
			ci.draw_line(c + Vector2(0, -2.5), c + Vector2(0, 2.5), Color(0, 0, 0, 0.7), 1.2)
		"prev":
			_diamond(ci, c + Vector2(2.5, 0), 4.5, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-7.0, 0), c + Vector2(-2.5, -4.5),
					c + Vector2(-2.5, 4.5)]), col)
		"next":
			_diamond(ci, c + Vector2(-2.5, 0), 4.5, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(7.0, 0), c + Vector2(2.5, -4.5),
					c + Vector2(2.5, 4.5)]), col)
		"camera":
			ci.draw_rect(Rect2(c + Vector2(-6.5, -3.5), Vector2(8.5, 7.0)), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(2.5, -1.0), c + Vector2(6.5, -3.5),
					c + Vector2(6.5, 3.5), c + Vector2(2.5, 1.0)]), col)
			if on:
				ci.draw_circle(c + Vector2(-2.25, 0), 1.6, Color(0, 0, 0, 0.6))


static func _diamond(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r),
			c + Vector2(-r, 0)]), col)
