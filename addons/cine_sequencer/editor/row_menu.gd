@tool
extends PopupPanel
## The outliner's row menu (right click on a row). A PopupMenu cannot hold controls, so this is a
## panel of flat buttons:
## - items: name on the left, the shortcut right aligned in a smaller, grey font;
## - submenus: an item with an arrow that opens a PopupMenu beside it (hover or click), filled by a
##   callable when it opens;
## - a toggles row: icon buttons side by side, centred (Pin, Lock, Enable). A click toggles and the
##   menu stays open; the icon follows the new state.
## Items close the menu and then run their callable.
## Editor only, no class_name.

const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")

var _box: VBoxContainer
var _sub: PopupMenu
var _sub_owner: Button


func _init() -> void:
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 0)
	add_child(_box)
	_sub = PopupMenu.new()
	add_child(_sub)
	popup_hide.connect(func(): _sub.hide())


static func _scale() -> float:
	return EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0


func clear() -> void:
	_sub.hide()
	_sub.clear()
	for c in _sub.get_children():
		c.queue_free()
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()


## An item: cb runs after the menu closes. shortcut: shown right aligned, grey and smaller.
func add_item(text: String, cb: Callable, shortcut := "", disabled := false, icon: Texture2D = null) -> Button:
	var b := _row_button(text, shortcut, icon)
	b.disabled = disabled
	b.pressed.connect(func():
		hide()
		if cb.is_valid():
			cb.call())
	b.mouse_entered.connect(func(): _close_sub_unless(b))
	return b


## An item with a check box (the menu closes on click).
func add_check(text: String, on: bool, cb: Callable, shortcut := "") -> Button:
	var icon_name := "GuiChecked" if on else "GuiUnchecked"
	var icon: Texture2D = null
	if has_theme_icon(icon_name, &"EditorIcons"):
		icon = get_theme_icon(icon_name, &"EditorIcons")
	elif has_theme_icon("checked" if on else "unchecked", &"PopupMenu"):
		icon = get_theme_icon("checked" if on else "unchecked", &"PopupMenu")
	return add_item(text, cb, shortcut, false, icon)


## An item that opens a PopupMenu beside it; fill(popup_menu) adds its entries when it opens.
## The menu closes when an entry of the submenu is picked.
func add_submenu(text: String, fill: Callable, disabled := false) -> Button:
	var b := _row_button(text, ">", null)
	b.disabled = disabled
	var open := func():
		if b.disabled or (_sub.visible and _sub_owner == b):
			return
		_sub.hide()
		_sub.clear()
		for c in _sub.get_children():
			c.queue_free()
		fill.call(_sub)
		_sub_owner = b
		_sub.reset_size()
		var r := b.get_global_rect()
		var pos := Vector2(position) + r.position + Vector2(r.size.x, 0)
		_sub.position = Vector2i(pos)
		_sub.popup()
	b.mouse_entered.connect(open)
	b.pressed.connect(open)
	return b


## A row of icon toggles, centred: [{name (Outliner.draw_button_icon), tip, on: Callable -> bool,
## toggle: Callable}]. A click toggles; the menu stays open.
func add_toggles(items: Array) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", int(6 * _scale()))
	row.custom_minimum_size.y = 28 * _scale()
	row.mouse_entered.connect(func(): _close_sub_unless(null))
	for it in items:
		var t := IconToggle.new()
		t.icon_name = it.name
		t.tooltip_text = it.get("tip", "")
		t.get_on = it.on
		t.toggle = it.toggle
		t.custom_minimum_size = Vector2(30, 24) * _scale()
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(t)
	_box.add_child(row)


func add_separator() -> void:
	if _box.get_child_count() == 0 or _box.get_child(_box.get_child_count() - 1) is HSeparator:
		return
	_box.add_child(HSeparator.new())


## Opens the menu with its top left corner at pos (screen), kept on the screen.
func open_at(pos: Vector2) -> void:
	# A trailing separator is dropped.
	var n := _box.get_child_count()
	if n > 0 and _box.get_child(n - 1) is HSeparator:
		var last := _box.get_child(n - 1)
		_box.remove_child(last)
		last.queue_free()
	position = Vector2i(pos)
	reset_size()
	popup()


func _close_sub_unless(b: Button) -> void:
	if _sub.visible and _sub_owner != b:
		_sub.hide()


func _row_button(text: String, shortcut: String, icon: Texture2D) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = text
	if icon != null:
		b.icon = icon
		b.add_theme_constant_override("icon_max_width", int(16 * _scale()))
	var fs := get_theme_default_font_size()
	var font := get_theme_default_font()
	var short_w := 0.0
	if shortcut != "":
		var l := Label.new()
		l.text = shortcut
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", maxi(fs - 2, 8))
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.42))
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.offset_right = -8.0 * _scale()
		b.add_child(l)
		short_w = font.get_string_size(shortcut, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 2, 8)).x
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + short_w + 56.0 * _scale()
	if icon != null:
		w += 20.0 * _scale()
	b.custom_minimum_size = Vector2(maxf(w, 180.0 * _scale()), 0)
	_box.add_child(b)
	return b


## One icon toggle of the toggles row: the outliner's own icon, dim when off, lit when on.
class IconToggle extends Control:
	var icon_name := ""
	var get_on: Callable
	var toggle: Callable
	var _hover := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _on() -> bool:
		return get_on.is_valid() and bool(get_on.call())

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			if toggle.is_valid():
				toggle.call()
			queue_redraw()
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
			_hover = what == NOTIFICATION_MOUSE_ENTER
			queue_redraw()

	func _draw() -> void:
		var on := _on()
		var lit: Color = Outliner.C_BAN if icon_name == "enable" else Outliner.C_ON
		var col := Color(1, 1, 1, 0.45)
		if on:
			col = lit.lightened(0.25) if _hover else lit
			draw_rect(Rect2(Vector2.ZERO, size), Color(lit, 0.16))
		elif _hover:
			col = Color(1, 1, 1, 0.8)
			draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.07))
		Outliner.draw_button_icon(self, icon_name, on, size * 0.5, col)
