@tool
extends CineNodeType
## A node type of a project, for the tests: a ColorRect made in code.


func type_name() -> String:
	return "Panel"


func aliases() -> Array:
	return ["Old Panel"]


func menu_path() -> String:
	return "Screen/Panel"


func source() -> Variant:
	return &"ColorRect"


func default_tracks() -> Array:
	return [{"type": "Property", "property": "color", "value": Color(1, 0, 0, 0.5)}, {"type": "Visibility"}]
