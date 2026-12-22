@tool
extends PopupPanel
## The list the toolbar's Markers button opens (DESIGN_EDITOR 3): the marker groups as a tree with
## their markers in time order. Left of each entry an eye that hides the group (or the one marker) in
## the editor, right of it the time, right aligned and dim. A click on a marker moves the playhead to
## it and closes the list; right click for rename, groups, delete; "New Group" at the bottom.
##
## host: the panel (sequence, cmd, sel, go_marker(index), time_text(t)). Editor only, no class_name.

const WIDTH := 300.0
const MAX_ROWS := 16
const ICONS := &"EditorIcons"

enum { EYE, NAME, TIME }
enum { ID_RENAME, ID_NEW_GROUP, ID_DELETE, ID_GROUP }

var host: Object
var tree: Tree
var menu: PopupMenu
var ui_scale := 1.0
var _hint: Label
var _closed := {}          # group name -> true: folded
var _target: Variant       # what the context menu is for: a CineMarker, or a group name
var _filling := false


func _init() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	tree = Tree.new()
	tree.columns = 3
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_ROW
	tree.allow_rmb_select = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.set_column_expand(EYE, false)
	tree.set_column_expand(NAME, true)
	tree.set_column_expand(TIME, false)
	tree.set_column_clip_content(NAME, true)
	tree.button_clicked.connect(func(item: TreeItem, _col, _id, _btn): toggle_eye(item.get_metadata(NAME)))
	tree.item_mouse_selected.connect(_on_clicked)
	tree.item_collapsed.connect(_on_folded)
	tree.item_edited.connect(_on_renamed)
	box.add_child(tree)
	_hint = Label.new()
	_hint.text = "Right-click the frame ruler to add a marker"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate = Color(1, 1, 1, 0.6)
	box.add_child(_hint)
	var add := Button.new()
	add.text = "New Group"
	add.pressed.connect(func(): new_group())
	box.add_child(add)
	menu = PopupMenu.new()
	menu.id_pressed.connect(_on_menu)
	add_child(menu)


## Opens the list under a control. edit_group: a group whose name is edited right away.
func open_under(c: Control, edit_group := &"") -> void:
	fill()
	var rows := 0
	for g in tree.get_root().get_children():
		rows += 1 + (0 if g.collapsed else g.get_child_count())
	var line := tree.get_theme_font_size(&"font_size") + 12.0 * ui_scale
	var h := (clampi(rows, 3, MAX_ROWS) + 1) * line + 64.0 * ui_scale
	popup(Rect2i(Vector2i(c.get_screen_position() + Vector2(0, c.size.y)), Vector2i(int(WIDTH * ui_scale), int(h))))
	if edit_group != &"":
		edit_name(edit_group)


func fill() -> void:
	_filling = true
	tree.clear()
	var root := tree.create_item()
	var seq: CineSequence = host.sequence
	if seq != null:
		for g in seq.marker_group_names():
			var gi := tree.create_item(root)
			var on := seq.marker_group_visible(g)
			_entry(gi, g, "(Default)" if g == &"" else String(g), on, on)
			var ms := seq.markers.filter(func(m): return m != null and m.group == g)
			ms.sort_custom(func(a, b): return a.time < b.time)
			for m: CineMarker in ms:
				var mi := tree.create_item(gi)
				_entry(mi, m, "%s%s" % [m.name, ["", "  (gate)", "  (loop gate)"][m.kind]], not m.hidden, on and not m.hidden)
				mi.set_icon(NAME, _swatch(m.color))
				mi.set_text(TIME, host.time_text(m.time))
				mi.set_text_alignment(TIME, HORIZONTAL_ALIGNMENT_RIGHT)
				mi.set_custom_color(TIME, Color(_text_color(), 0.55 if on and not m.hidden else 0.3))
				mi.set_tooltip_text(NAME, m.comment.strip_edges())
			gi.collapsed = _closed.has(g)
	_hint.visible = seq == null or seq.markers.is_empty()
	var fs := tree.get_theme_font_size(&"font_size")
	tree.set_column_custom_minimum_width(EYE, int(62.0 * ui_scale))
	tree.set_column_custom_minimum_width(TIME, int(fs * 4.5))
	_filling = false


## key: the CineMarker or the group name the row stands for. on: its own eye. shown: drawn normally.
func _entry(item: TreeItem, key: Variant, text: String, on: bool, shown: bool) -> void:
	item.set_metadata(NAME, key)
	item.set_text(NAME, text)
	if not shown:
		item.set_custom_color(NAME, Color(_text_color(), 0.4))
	var tip := "Hide on the timeline" if on else "Show on the timeline"
	item.add_button(EYE, _eye(on), 0, false, tip)
	if not on:
		item.set_button_color(EYE, 0, Color(1, 1, 1, 0.5))


func _eye(on: bool) -> Texture2D:
	var n := &"GuiVisibilityVisible" if on else &"GuiVisibilityHidden"
	return tree.get_theme_icon(n, ICONS) if tree.has_theme_icon(n, ICONS) else _swatch(Color.WHITE if on else Color.DIM_GRAY)


func _text_color() -> Color:
	return tree.get_theme_color(&"font_color")


func _swatch(c: Color) -> Texture2D:
	var px := maxi(int(12 * ui_scale), 1)
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


## The row of a marker or a group, null for none.
func item_of(key: Variant) -> TreeItem:
	for g in tree.get_root().get_children():
		for x in [g] + g.get_children():
			if is_same(x.get_metadata(NAME), key):
				return x
	return null


func toggle_eye(key: Variant) -> void:
	var seq: CineSequence = host.sequence
	if key is CineMarker:
		host.cmd.set_props(key, {"hidden": not key.hidden}, "Show marker" if key.hidden else "Hide marker")
	else:
		host.cmd.set_marker_group_visible(key, not seq.marker_group_visible(key))
	# What is not shown is not selected.
	var shown := seq.shown_markers()
	for m in host.sel.markers.duplicate():
		if not shown.has(m):
			host.sel.markers.erase(m)
	fill()


func new_group(ms: Array = []) -> void:
	var g: StringName = host.cmd.add_marker_group("Group", ms)
	fill()
	edit_name(g)


## Edits the name of a marker or a group in the list.
func edit_name(key: Variant) -> void:
	var item := item_of(key)
	if item == null:
		return
	if key is CineMarker:
		item.set_text(NAME, String(key.name))   # without the kind
	item.select(NAME)
	tree.scroll_to_item(item)
	tree.grab_focus()
	tree.edit_selected.call_deferred(true)


func _on_renamed() -> void:
	var item := tree.get_edited()
	var key: Variant = item.get_metadata(NAME)
	var text := item.get_text(NAME).strip_edges()
	if key is CineMarker:
		if text != "" and text != String(key.name):
			host.cmd.rename(key, text)
	elif text != String(key):
		host.cmd.rename_marker_group(key, text)
	fill.call_deferred()


func _on_folded(item: TreeItem) -> void:
	if _filling:
		return
	if item.collapsed:
		_closed[item.get_metadata(NAME)] = true
	else:
		_closed.erase(item.get_metadata(NAME))


func _on_clicked(pos: Vector2, button: int) -> void:
	var item := tree.get_item_at_position(pos)
	if item == null:
		return
	var key: Variant = item.get_metadata(NAME)
	if button == MOUSE_BUTTON_RIGHT:
		_open_menu(key, Vector2i(tree.get_screen_transform() * pos))
	elif button == MOUSE_BUTTON_LEFT and key is CineMarker:
		hide()
		host.go_marker(host.sequence.markers.find(key))


func _open_menu(key: Variant, pos: Vector2i) -> void:
	_target = key
	menu.clear()
	if key is CineMarker:
		menu.add_item("Rename", ID_RENAME)
		menu.add_separator("Group")
		var names: Array[StringName] = host.sequence.marker_group_names()
		for i in names.size():
			menu.add_radio_check_item("(Default)" if names[i] == &"" else String(names[i]), ID_GROUP + i)
			menu.set_item_checked(menu.item_count - 1, names[i] == key.group)
		menu.add_item("New Group", ID_NEW_GROUP)
		menu.add_separator()
		menu.add_item("Delete Marker", ID_DELETE)
	else:
		menu.add_item("New Group", ID_NEW_GROUP)
		if key != &"":
			menu.add_item("Rename", ID_RENAME)
			menu.add_item("Remove Group (keep its markers)", ID_DELETE)
	menu.reset_size()
	menu.popup(Rect2i(pos, Vector2i.ZERO))


func _on_menu(id: int) -> void:
	var key: Variant = _target
	match id:
		ID_RENAME:
			edit_name(key)
			return
		ID_NEW_GROUP:
			new_group([key] if key is CineMarker else [])
			return
		ID_DELETE:
			if key is CineMarker:
				host.sel.markers.erase(key)
				host.cmd.remove_marker(key)
			else:
				host.cmd.remove_marker_group(key)
		_:
			host.cmd.set_marker_group([key], host.sequence.marker_group_names()[id - ID_GROUP])
	fill()
