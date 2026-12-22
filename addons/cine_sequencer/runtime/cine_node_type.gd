@tool
class_name CineNodeType
extends RefCounted
## A node type of the project for sequences (DESIGN_RUNTIME 6.4): a screen veil, an effect emitter, a
## prop on a hand. Extend it, override what differs and register it in the project's register script:
##   CineRegistry.register_node(preload("res://cine/veil_type.gd"))
## The sequencer's Add menu then lists it next to Empty Node and Camera. The node is spawned by the
## sequence and freed at its end; it can be of any class (Node3D, Control, CanvasLayer...), nothing
## has to be inherited on the node's side. Its script needs @tool to show in the editor preview.
##
## The sequence stores only type_name(), never the project's script: it still loads when the type is
## not registered (the binding and its tracks are kept, nothing is spawned).


## The name stored in sequences. Required. Do not rename it (or give the former name in aliases()).
func type_name() -> String:
	return ""


## Former names of the type: sequences saved with one still play.
func aliases() -> Array:
	return []


## Path in the Add menu, "/" makes a submenu ("Screen/Veil").
func menu_path() -> String:
	return type_name()


## Icon in the menu and the outliner: an editor icon name ("ColorRect") or a Texture2D. "" = the
## icon of the node's class.
func icon() -> Variant:
	return ""


## What create() makes: a PackedScene, a Script extending a Node class, or a class name.
func source() -> Variant:
	return null


## A new node, outside the tree. Override it to build the node in code.
func create() -> Node:
	var s: Variant = source()
	if s is PackedScene:
		return s.instantiate()
	if s is Script:
		return s.new() as Node
	if (s is String or s is StringName) and ClassDB.can_instantiate(s):
		return ClassDB.instantiate(s) as Node
	return null


## Tracks a new binding of this type starts with: {type = "Property", property = "color", value =
## Color.BLACK} (value: a key at the start; the value type is taken from it), {type = "Transform",
## value = Transform3D()}, or {type = <any track type for a binding>}.
func default_tracks() -> Array:
	return []
