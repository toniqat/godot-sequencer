@tool
extends EditorInspectorPlugin
## Key buttons in the inspector (DESIGN_EDITOR 6) for nodes bound in the open sequence (or their
## stand-ins): a header with "Key transform" and "Key property" (a menu of the node's animatable
## properties), and a key button under every property that already has a track. Pressing one keys
## the current value at the playhead through the panel (commands.gd). Editor only, no class_name.

const ANIMATABLE := [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2,
		TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR]
const TRANSFORM_PROPS := ["position", "rotation", "rotation_degrees", "scale", "transform", "quaternion",
		"basis", "global_position", "global_rotation", "global_transform"]

var panel: Object


func _can_handle(object: Object) -> bool:
	return panel != null and object is Node and panel.binding_for_node(object) != null


func _parse_begin(object: Object) -> void:
	var b: CineBinding = panel.binding_for_node(object)
	if b == null:
		return
	var box := HBoxContainer.new()
	var label := Label.new()
	label.text = "Sequencer: " + (b.name if b.name != "" else String(b.id))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	box.add_child(label)
	if object is Node3D:
		var kt := Button.new()
		kt.text = "Key transform"
		kt.tooltip_text = "Key location, rotation and scale at the playhead (S)"
		kt.pressed.connect(func(): panel.key_node_transform(object))
		box.add_child(kt)
	var menu := MenuButton.new()
	menu.text = "Key property"
	menu.flat = false
	var popup := menu.get_popup()
	var names: Array = []
	for p in object.get_property_list():
		if not (int(p.usage) & PROPERTY_USAGE_EDITOR) or not ANIMATABLE.has(int(p.type)):
			continue
		var n: String = p.name
		if TRANSFORM_PROPS.has(n) or n.begins_with("metadata/") or n.contains("/"):
			continue
		names.append(n)
	names.sort()
	for n in names:
		popup.add_item(n)
	popup.index_pressed.connect(func(i: int): panel.key_node_property(object, popup.get_item_text(i)))
	box.add_child(menu)
	add_custom_control(box)


func _parse_property(object: Object, type: Variant.Type, name: String, _hint: PropertyHint,
		_hint_string: String, usage: int, _wide: bool) -> bool:
	if not (usage & PROPERTY_USAGE_EDITOR):
		return false
	var b: CineBinding = panel.binding_for_node(object)
	if b == null:
		return false
	var tracked := false
	if object is Node3D and TRANSFORM_PROPS.has(name):
		tracked = b.find_track("Transform") != null and name in ["position", "rotation", "rotation_degrees", "scale"]
	elif ANIMATABLE.has(type):
		tracked = panel.cmd.find_property_track(b, name) != null
	if not tracked:
		return false
	var ed := KeyButton.new()
	ed.panel = panel
	ed.node = object
	ed.prop = name
	add_property_editor(name, ed, true, "")
	return false


## A thin row under a tracked property: key the current value at the playhead.
class KeyButton extends EditorProperty:
	var panel: Object
	var node: Object
	var prop := ""
	var _btn: Button

	func _init() -> void:
		_btn = Button.new()
		_btn.flat = true
		_btn.text = "Key at playhead"
		_btn.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_btn.pressed.connect(_on_pressed)
		add_child(_btn)

	func _update_property() -> void:
		var has: bool = panel != null and panel.has_key_now(node, prop)
		_btn.text = ("◆ " if has else "◇ ") + "Key %s at playhead" % prop

	func _on_pressed() -> void:
		if prop in ["position", "rotation", "rotation_degrees", "scale"] and node is Node3D:
			var part: String = {"position": "loc", "rotation": "rot", "rotation_degrees": "rot", "scale": "scale"}[prop]
			panel.key_node_transform(node, [part])
		else:
			panel.key_node_property(node, prop)
		_update_property()
