@tool
extends CenterContainer
## What the timeline area shows while no sequence is open (DESIGN_EDITOR 2, UX review D9): "No
## sequence open", a short hint, "New Sequence..." and "Open...", and the sequences opened recently
## in this project. The panel puts it over the timeline and shows it only while no sequence is open.
##
## host: the panel (duck typed): new_sequence_dialog(), open_sequence_dialog(), recent_sequences()
## -> [{path, scene}], pick_sequence(path).
## Editor only, no class_name.

const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")
const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")

## Most recent sequences listed.
const MAX_LISTED := 6

var host: Object

var _box: VBoxContainer
var _recent_box: HFlowContainer
var _recent_title: Label


func build() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	add_child(_box)
	var title := Label.new()
	title.text = "No sequence open"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.theme_type_variation = &"HeaderMedium"
	_box.add_child(title)
	var hint := Label.new()
	hint.text = "Open a CineSequence or select a CinePlayer. It is previewed on the scene open in the editor."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1, 1, 1, 0.65)
	_box.add_child(hint)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 8)
	_box.add_child(buttons)
	var new_btn := Button.new()
	new_btn.text = "New Sequence..."
	new_btn.tooltip_text = "Create a sequence file, previewed on the scene open now"
	new_btn.pressed.connect(func(): host.new_sequence_dialog())
	buttons.add_child(new_btn)
	var open_btn := Button.new()
	open_btn.text = "Open..."
	open_btn.tooltip_text = "Pick one of the sequences in this project"
	open_btn.pressed.connect(func(): host.open_sequence_dialog())
	buttons.add_child(open_btn)
	# Recent sequences in one row (the panel is often short): "Recent:" then a flat button each.
	_recent_box = HFlowContainer.new()
	_recent_box.alignment = FlowContainer.ALIGNMENT_CENTER
	_box.add_child(_recent_box)
	_recent_title = Label.new()
	_recent_title.text = "Recent:"
	_recent_title.modulate = Color(1, 1, 1, 0.65)
	_recent_box.add_child(_recent_title)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and _box != null:
		var icon_type := Toolbar.ICON_TYPE
		var buttons: Node = _box.get_child(2)
		var new_btn: Button = buttons.get_child(0)
		var open_btn: Button = buttons.get_child(1)
		new_btn.icon = get_theme_icon(&"New", icon_type) if has_theme_icon(&"New", icon_type) else null
		open_btn.icon = get_theme_icon(&"Load", icon_type) if has_theme_icon(&"Load", icon_type) else null


## Lists the recent sequences again (the panel calls it when it shows the empty state).
func refresh() -> void:
	if _recent_box == null:
		return
	for c in _recent_box.get_children():
		if c == _recent_title:
			continue
		_recent_box.remove_child(c)
		c.queue_free()
	var list: Array = host.recent_sequences() if host != null else []
	var icon := SequenceFiles.icon()
	var n := 0
	for e in list:
		if not e is Dictionary or n >= MAX_LISTED:
			continue
		var path := str(e.get("path", ""))
		if path == "" or not FileAccess.file_exists(path):
			continue
		var scene := str(e.get("scene", ""))
		var b := Button.new()
		b.flat = true
		b.icon = icon
		b.text = path.get_file().get_basename() + ("   (%s)" % scene.get_file().get_basename() if scene != "" else "")
		b.tooltip_text = path + ("\nScene: " + scene if scene != "" else "")
		b.pressed.connect(func(): host.pick_sequence(path))
		_recent_box.add_child(b)
		n += 1
	_recent_title.visible = n > 0
