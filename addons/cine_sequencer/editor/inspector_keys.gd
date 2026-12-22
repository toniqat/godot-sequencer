@tool
extends EditorInspectorPlugin
## Key buttons in the inspector (DESIGN_EDITOR 6) for nodes bound in the open sequence (or their
## stand-ins): a header with "Key transform" and "Key property" (a menu of the node's animatable
## properties), and the engine's key icon on the line of every property that already has a track. Pressing one keys
## the current value at the playhead through the panel (commands.gd). Editor only, no class_name.

const ANIMATABLE := [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2,
		TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR]
const TRANSFORM_PROPS := ["position", "rotation", "rotation_degrees", "scale", "transform", "quaternion",
		"basis", "global_position", "global_rotation", "global_transform"]
## Inspector property -> the part of the Transform track it keys.
const TRANSFORM_KEYED := {"position": "loc", "rotation": "rot", "rotation_degrees": "rot", "scale": "scale"}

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


## The tracked properties of the object being parsed (their editors are made after _parse_property).
var _tracked: Dictionary = {}


func _parse_property(object: Object, type: Variant.Type, name: String, _hint: PropertyHint,
		_hint_string: String, usage: int, _wide: bool) -> bool:
	if usage & PROPERTY_USAGE_EDITOR and is_tracked(panel, object, type, name):
		_tracked[name] = true
	return false


func _parse_end(object: Object) -> void:
	if _tracked.is_empty():
		return
	var names := _tracked
	_tracked = {}
	_show_keys.call_deferred(object.get_instance_id(), names)


## True when the node's binding has a track for this property (Transform for a Node3D's position,
## rotation, scale).
static func is_tracked(panel_: Object, object: Object, type: int, name: String) -> bool:
	var b: CineBinding = panel_.binding_for_node(object)
	if b == null:
		return false
	if object is Node3D and TRANSFORM_PROPS.has(name):
		return b.find_track("Transform") != null and TRANSFORM_KEYED.has(name)
	return ANIMATABLE.has(type) and panel_.cmd.find_property_track(b, name) != null


## Turns on the engine's own key icon on the property lines (EditorProperty.keying, what the
## Animation panel uses), so a tracked property stays one line. While the Animation panel shows its
## key icons itself they are left to it.
func _show_keys(id: int, names: Dictionary) -> void:
	var object := instance_from_id(id)
	if object == null or panel == null:
		return
	for ed: EditorProperty in EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false):
		if ed.get_edited_object() != object or ed.keying or not names.has(String(ed.get_edited_property())):
			continue
		ed.keying = true
		# The engine emits a second argument (advance) the documented signal does not have.
		ed.property_keyed.connect(func(prop: StringName, _advance: Variant = null): _on_keyed(prop, id))


func _on_keyed(prop: StringName, id: int) -> void:
	var node := instance_from_id(id) as Node
	if node == null or panel == null:
		return
	if node is Node3D and TRANSFORM_KEYED.has(String(prop)):
		panel.key_node_transform(node, [TRANSFORM_KEYED[String(prop)]])
	else:
		panel.key_node_property(node, String(prop))
