@tool
extends ConfirmationDialog
## "Open Sequence": every CineSequence file of the project, the recent ones first, with a filter
## (DESIGN_EDITOR 2.1). Not the editor's quick open: on Godot 4.7 that one leaves out files without a
## UID, which sequences saved by a headless builder are. Editor only, no class_name.

const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")

signal picked(path: String)

var filter: LineEdit
var list: ItemList
var _paths: Array[String] = []


func _init() -> void:
	title = "Open Sequence"
	ok_button_text = "Open"
	var box := VBoxContainer.new()
	add_child(box)
	filter = LineEdit.new()
	filter.placeholder_text = "Filter Sequences"
	filter.clear_button_enabled = true
	filter.text_changed.connect(_on_filter_changed)
	filter.gui_input.connect(_on_filter_input)
	box.add_child(filter)
	register_text_enter(filter)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_on_item_selected)
	list.item_activated.connect(_on_item_activated)
	box.add_child(list)
	confirmed.connect(_on_confirmed)


## recent: paths listed first, latest first.
func open(recent: Array, ui_scale: float) -> void:
	var found: Array[String] = []
	collect(EditorInterface.get_resource_filesystem().get_filesystem(), found)
	show_paths(ordered(found, recent))
	popup_centered(Vector2i(Vector2(560, 420) * ui_scale))
	filter.grab_focus()


func show_paths(paths: Array[String]) -> void:
	_paths = paths
	filter.text = ""
	_fill()


## The sequence files at and under a folder of the editor's file system.
static func collect(dir: EditorFileSystemDirectory, out: Array[String]) -> void:
	if dir == null:
		return
	for i in dir.get_file_count():
		# A resource with a script has the type of its native class.
		if dir.get_file_type(i) == &"Resource" and SequenceFiles.is_sequence_file(dir.get_file_path(i)):
			out.append(dir.get_file_path(i))
	for i in dir.get_subdir_count():
		collect(dir.get_subdir(i), out)


## The recent ones that exist, then the others by file name.
static func ordered(paths: Array[String], recent: Array) -> Array[String]:
	var out: Array[String] = []
	for p in recent:
		if paths.has(p) and not out.has(p):
			out.append(p)
	var rest := paths.filter(func(p): return not out.has(p))
	rest.sort_custom(func(a: String, b: String):
		var by_name := a.get_file().naturalnocasecmp_to(b.get_file())
		return a < b if by_name == 0 else by_name < 0)
	out.append_array(rest)
	return out


## True when the path holds every word of the query.
static func matches(path: String, query: String) -> bool:
	for word in query.split(" ", false):
		if not path.containsn(word):
			return false
	return true


func _fill() -> void:
	list.clear()
	var icon := SequenceFiles.icon()
	for p in _paths:
		if not matches(p, filter.text):
			continue
		var i := list.add_item("%s   (%s)" % [p.get_file(), p.get_base_dir()], icon)
		list.set_item_metadata(i, p)
		list.set_item_tooltip(i, p)
	if list.item_count > 0:
		list.select(0)
	else:
		list.add_item("No sequence found" if _paths.is_empty() else "No match", null, false)
		list.set_item_disabled(0, true)
	get_ok_button().disabled = selected_path() == ""


func selected_path() -> String:
	var sel := list.get_selected_items()
	return "" if sel.is_empty() else str(list.get_item_metadata(sel[0]))


func _on_filter_changed(_text: String) -> void:
	_fill()


## Up and Down move in the list while the filter has the focus.
func _on_filter_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed) or selected_path() == "":
		return
	var step := 1 if event.keycode == KEY_DOWN else (-1 if event.keycode == KEY_UP else 0)
	if step == 0:
		return
	var i := clampi(list.get_selected_items()[0] + step, 0, list.item_count - 1)
	list.select(i)
	list.ensure_current_is_visible()
	filter.accept_event()


func _on_item_selected(_index: int) -> void:
	get_ok_button().disabled = selected_path() == ""


func _on_item_activated(_index: int) -> void:
	hide()
	_on_confirmed()


func _on_confirmed() -> void:
	var path := selected_path()
	if path != "":
		picked.emit(path)
