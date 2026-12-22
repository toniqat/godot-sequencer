@tool
extends CineNodeType
## "Screen/Veil" in the sequencer's Add menu: a veil.gd node with a colour track, transparent at the
## start. The example of a node type of a project (CineRegistry.register_node in demo_register.gd).


func type_name() -> String:
	return "Veil"


func menu_path() -> String:
	return "Screen/Veil"


func icon() -> Variant:
	return "ColorRect"


func source() -> Variant:
	return preload("res://demo/nodes/veil.gd")


func default_tracks() -> Array:
	return [{"type": "Property", "property": "color", "value": Color(0, 0, 0, 0)}]
