@tool
extends Control
## The outliner (DESIGN_EDITOR 4): one line per row of rows.gd, aligned with the timeline lanes.
## Bindings, tracks, channel groups and channels (Transform > Position > X), the sub tracks of a
## laned track; expand arrows; mute / solo / lock icon toggles (dim, brighter under the mouse, lit
## when on); "+" to add a track (on a laned track: a sub track); drag to reorder among siblings; double click to rename; right click for the row menu.
## A binding row shows the name of the scene node it resolved to (not the stored binding name) and
## the icon of its class; a Property track reads as in the inspector ("Light > Energy").
##
## host: the panel (sequence, rows, sel, cmd, timeline, row_clicked(i), open_row_menu(i, pos),
## open_add_track_menu(binding, pos), rename_row(i), handle_key(event) -> bool, scroll_changed()).
## Optional: node_of_binding(binding, scene_only) -> Node (scene_only: null for a stand-in or a
## spawned node) and row_icon(row) -> Texture2D.
## Editor only, no class_name.

const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const NodeInfo := preload("res://addons/cine_sequencer/editor/node_info.gd")

const INDENT := 14.0
const ICON_W := 18.0
const ROW_ICON := 16.0
const C_BG := Color(0.15, 0.16, 0.18)
const C_BINDING := Color(0.21, 0.23, 0.27)
const C_ROW := Color(0.17, 0.18, 0.21)
const C_TEXT := Color(0.86, 0.88, 0.92)
const C_DIM_TEXT := Color(0.6, 0.62, 0.66)
const C_ON := Color(1.0, 0.75, 0.3)
const C_ICON_OFF := Color(1, 1, 1, 0.16)    # mute / solo / lock off: close to the row color
const C_ICON_HOVER := Color(1, 1, 1, 0.62)  # off, under the mouse
const C_SELECTED := Color(0.3, 0.42, 0.62, 0.55)
const C_DROP := Color(1.0, 0.8, 0.3)

var host: Object
var _drag_row := -1
var _drag_on := false
var _press_y := 0.0
var _drop_row := -1
var _labels: Dictionary = {}       # "<node id>|<property>" -> inspector label
var _hover_btn := ""               # "<row>|<button name>" under the mouse, "" for none


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true


func _scroll() -> float:
	return host.timeline.scroll_y if host != null and host.timeline != null else 0.0


func row_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	return Rect2(0, float(r.y) - _scroll(), size.x, r.h)


## Toggle buttons of a row, right aligned: [{name, rect, on}]
func row_buttons(i: int) -> Array:
	var r: Dictionary = host.rows.rows[i]
	var rect := row_rect(i)
	var out: Array = []
	var x := size.x - ICON_W - 4.0
	var y := rect.position.y + (rect.size.y - 16.0) * 0.5
	match r.kind:
		"track":
			var tr: CineTrack = r.track
			for b in [["lock", tr.locked], ["solo", tr.solo], ["mute", tr.muted]]:
				out.append({"name": b[0], "rect": Rect2(x, y, ICON_W - 2, 16), "on": b[1]})
				x -= ICON_W
			if Rows.is_laned(tr):
				out.append({"name": "add", "rect": Rect2(x, y, ICON_W - 2, 16), "on": false})
		"binding", "master":
			out.append({"name": "add", "rect": Rect2(x, y, ICON_W - 2, 16), "on": false})
	return out


func _arrow_rect(i: int) -> Rect2:
	var r: Dictionary = host.rows.rows[i]
	var rect := row_rect(i)
	return Rect2(4.0 + r.depth * INDENT, rect.position.y + (rect.size.y - 12.0) * 0.5, 12, 12)


func _has_arrow(r: Dictionary) -> bool:
	match r.kind:
		"binding":
			return not r.binding.tracks.is_empty() or not r.binding.children.is_empty()
		"master":
			return true
		"track":
			return Rows.has_channels(r.track) or Rows.is_laned(r.track)
		"group":
			return true
	return false


func _expanded(r: Dictionary) -> bool:
	match r.kind:
		"binding":
			return not host.rows.collapsed.has(r.binding)
		"master":
			return not host.rows.collapsed.has(&"__master")
		"track":
			if Rows.is_laned(r.track):
				return not host.rows.collapsed.has(r.track)
			return host.rows.expanded.has(r.track)
		"group":
			return host.rows.expanded.has(Rows.group_key(r.track, r.group))
	return false


## Text of a row: the scene node's name for a binding that resolved to one, the inspector's name
## for a Property track of a resolved binding, row_label() for the rest.
func label_of(r: Dictionary) -> String:
	if host == null or not host.has_method("node_of_binding") or r.binding == null:
		return row_label(r)
	if r.kind == "binding":
		var n: Node = host.node_of_binding(r.binding, true)
		return String(n.name) if n != null else row_label(r)
	if r.kind == "track" and r.track is CinePropertyTrack and r.track.display_name == "":
		var n: Node = host.node_of_binding(r.binding, false)
		if n != null:
			var key := "%d|%s" % [n.get_instance_id(), r.track.property]
			if not _labels.has(key):
				_labels[key] = NodeInfo.label(n, String(r.track.property))
			return _labels[key]
	return row_label(r)


## Forgets the inspector names (a script of a bound node may have changed).
func clear_labels() -> void:
	_labels.clear()


## Text of a row from the sequence alone (no scene).
static func row_label(r: Dictionary) -> String:
	match r.kind:
		"master":
			return "Master"
		"binding":
			var b: CineBinding = r.binding
			var n := b.name if b.name != "" else String(b.id)
			if b.kind == CineBinding.Kind.SPAWN:
				return n + "  (spawn)"
			if b.lookup.is_empty():
				return n + "  (runtime)"
			return n
		"track":
			return track_label(r.track)
		"channel":
			return r.label if r.label != "" else String(r.channel)
		"group", "subtrack":
			return r.label
	return ""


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
				host.timeline.set_scroll_y(host.timeline.scroll_y + (-40.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 40.0))
				host.scroll_changed()
				_update_hover(e.position)
			accept_event()
			return
		var i: int = host.rows.row_at(e.position.y + _scroll())
		if e.pressed:
			grab_focus()
		if e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			_press(i, e)
			accept_event()
		elif e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
			_release()
			accept_event()
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and i >= 0:
			host.row_clicked(i)
			host.open_row_menu(i, get_screen_transform() * e.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var e := event as InputEventMouseMotion
		if _drag_row < 0:
			_update_hover(e.position)
			return
		if not _drag_on and absf(e.position.y - _press_y) > 6.0:
			_drag_on = true
		if _drag_on:
			_drop_row = host.rows.row_at(e.position.y + _scroll())
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover_btn != "":
		_hover_btn = ""
		queue_redraw()


## Remembers which row button is under the mouse, for the hover look of the toggles.
func _update_hover(pos: Vector2) -> void:
	var key := ""
	var i: int = host.rows.row_at(pos.y + _scroll())
	if i >= 0:
		for b in row_buttons(i):
			if b.rect.has_point(pos):
				key = "%d|%s" % [i, b.name]
				break
	if key != _hover_btn:
		_hover_btn = key
		queue_redraw()


func _press(i: int, e: InputEventMouseButton) -> void:
	if i < 0:
		return
	var r: Dictionary = host.rows.rows[i]
	for b in row_buttons(i):
		if b.rect.has_point(e.position):
			_button(i, b.name, e)
			return
	if _has_arrow(r) and _arrow_rect(i).grow(3).has_point(e.position):
		_toggle_expand(r)
		return
	if e.double_click and (r.kind == "binding" or r.kind == "track"):
		host.rename_row(i)
		return
	host.row_clicked(i)
	if r.kind == "binding" or r.kind == "track":
		_drag_row = i
		_drag_on = false
		_press_y = e.position.y


func _release() -> void:
	if _drag_on and _drag_row >= 0 and _drop_row >= 0 and _drop_row != _drag_row:
		_reorder(_drag_row, _drop_row)
	_drag_row = -1
	_drag_on = false
	_drop_row = -1
	queue_redraw()


## Moves the dragged binding / track to the drop row's place among its siblings.
func _reorder(from_i: int, to_i: int) -> void:
	var a: Dictionary = host.rows.rows[from_i]
	var b: Dictionary = host.rows.rows[to_i]
	var cmd = host.cmd
	if a.kind == "track" and b.kind == "track" and cmd.owner_of_track(a.track) == cmd.owner_of_track(b.track):
		var owner: Resource = cmd.owner_of_track(a.track)
		var arr: Array = owner.tracks if owner is CineBinding else host.sequence.master_tracks
		cmd.move_track(a.track, arr.find(b.track) - arr.find(a.track))
	elif a.kind == "binding" and b.kind == "binding":
		var la: Dictionary = cmd._binding_list_of(a.binding)
		var lb: Dictionary = cmd._binding_list_of(b.binding)
		if not la.is_empty() and la.owner == lb.owner:
			cmd.move_binding(a.binding, la.array.find(b.binding) - la.array.find(a.binding))


func _button(i: int, name: String, e: InputEventMouseButton) -> void:
	var r: Dictionary = host.rows.rows[i]
	match name:
		"add":
			if r.kind == "track":
				host.cmd.add_lane(r.track)
			else:
				host.open_add_track_menu(r.binding, get_screen_transform() * e.position)
		"mute", "solo", "lock":
			var prop: String = {"mute": "muted", "solo": "solo", "lock": "locked"}[name]
			host.cmd.set_props(r.track, {prop: not r.track.get(prop)}, "Toggle " + name)


func _toggle_expand(r: Dictionary) -> void:
	match r.kind:
		"binding":
			if host.rows.collapsed.has(r.binding):
				host.rows.collapsed.erase(r.binding)
			else:
				host.rows.collapsed[r.binding] = true
		"master":
			if host.rows.collapsed.has(&"__master"):
				host.rows.collapsed.erase(&"__master")
			else:
				host.rows.collapsed[&"__master"] = true
		"track":
			if Rows.is_laned(r.track):
				_flip(host.rows.collapsed, r.track)
			else:
				_flip(host.rows.expanded, r.track)
		"group":
			_flip(host.rows.expanded, Rows.group_key(r.track, r.group))
	host.rebuild_rows()


static func _flip(set: Dictionary, key: Variant) -> void:
	if set.has(key):
		set.erase(key)
	else:
		set[key] = true


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	if host == null or host.sequence == null:
		return
	var font := get_theme_default_font()
	var fs := get_theme_default_font_size()
	var small := maxi(fs - 3, 9)
	for i in host.rows.rows.size():
		var r: Dictionary = host.rows.rows[i]
		var rect := row_rect(i)
		if rect.end.y < 0 or rect.position.y > size.y:
			continue
		var bg := C_BINDING if r.kind == "binding" or r.kind == "master" else C_ROW
		draw_rect(rect, bg)
		var selected: bool = (r.kind == "track" and r.track == host.sel.track) \
				or (r.kind == "binding" and r.binding == host.sel.binding and host.sel.track == null)
		if selected:
			draw_rect(rect, C_SELECTED)
		draw_line(Vector2(0, rect.end.y - 0.5), Vector2(size.x, rect.end.y - 0.5), Color(0, 0, 0, 0.3))
		var line_h := rect.size.y
		var x: float = 4.0 + r.depth * INDENT
		if _has_arrow(r):
			var a := _arrow_rect(i)
			var c := a.get_center()
			var pts := PackedVector2Array([c + Vector2(-3, -4), c + Vector2(4, 0), c + Vector2(-3, 4)]) \
					if not _expanded(r) else PackedVector2Array([c + Vector2(-4, -3), c + Vector2(4, -3), c + Vector2(0, 4)])
			draw_colored_polygon(pts, C_DIM_TEXT)
		x += 16.0
		var icon: Texture2D = host.row_icon(r) if host.has_method("row_icon") else null
		if icon != null:
			draw_texture_rect(icon, Rect2(x, rect.position.y + (line_h - ROW_ICON) * 0.5, ROW_ICON, ROW_ICON), false,
					Color(1, 1, 1, 0.55) if r.kind == "track" and r.track.muted else Color.WHITE)
			x += ROW_ICON + 4.0
		var tcol := C_TEXT
		if r.kind == "channel" or r.kind == "group" or r.kind == "subtrack":
			tcol = C_DIM_TEXT
		elif r.kind == "track" and (r.track.muted or r.track.is_missing()):
			tcol = C_DIM_TEXT
		var buttons := row_buttons(i)
		var max_w: float = size.x - x - buttons.size() * ICON_W - 8.0
		var fsz := small if r.kind == "channel" or r.kind == "group" else fs
		draw_string(font, Vector2(x, rect.position.y + line_h * 0.5 + fsz * 0.35), label_of(r),
				HORIZONTAL_ALIGNMENT_LEFT, maxf(max_w, 10.0), fsz, tcol)
		for b in buttons:
			if b.name == "add":
				draw_rect(b.rect, Color(1, 1, 1, 0.06))
				draw_string(font, b.rect.position + Vector2(4, 12), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, small, C_DIM_TEXT)
				continue
			var hover := _hover_btn == "%d|%s" % [i, b.name]
			var col := C_ICON_OFF
			if b.on:
				col = C_ON.lightened(0.25) if hover else C_ON
				draw_rect(b.rect, Color(C_ON, 0.16))
			elif hover:
				col = C_ICON_HOVER
				draw_rect(b.rect, Color(1, 1, 1, 0.05))
			_draw_toggle_icon(b.name, b.rect.get_center(), col)
	if _drag_on and _drop_row >= 0:
		var rr := row_rect(_drop_row)
		draw_line(Vector2(0, rr.position.y), Vector2(size.x, rr.position.y), C_DROP, 2.0)


## Draws the mute (speaker with a cross), solo (headphones) or lock (padlock) icon around c.
func _draw_toggle_icon(name: String, c: Vector2, col: Color) -> void:
	match name:
		"mute":
			draw_rect(Rect2(c + Vector2(-6.5, -2.0), Vector2(3.0, 4.0)), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-3.5, -2.0), c + Vector2(0.5, -5.5),
					c + Vector2(0.5, 5.5), c + Vector2(-3.5, 2.0)]), col)
			draw_line(c + Vector2(2.5, -2.5), c + Vector2(6.5, 2.5), col, 1.5, true)
			draw_line(c + Vector2(2.5, 2.5), c + Vector2(6.5, -2.5), col, 1.5, true)
		"solo":
			draw_arc(c + Vector2(0, 1.0), 5.0, PI, TAU, 16, col, 1.5, true)
			draw_rect(Rect2(c + Vector2(-6.5, 0.5), Vector2(3.0, 5.0)), col)
			draw_rect(Rect2(c + Vector2(3.5, 0.5), Vector2(3.0, 5.0)), col)
		"lock":
			draw_arc(c + Vector2(0, -2.0), 3.0, PI, TAU, 12, col, 1.5, true)
			draw_line(c + Vector2(-3.0, -2.0), c + Vector2(-3.0, -0.5), col, 1.5, true)
			draw_line(c + Vector2(3.0, -2.0), c + Vector2(3.0, -0.5), col, 1.5, true)
			draw_rect(Rect2(c + Vector2(-4.5, -0.5), Vector2(9.0, 6.5)), col)
