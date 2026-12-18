@tool
class_name CineBinding
extends Resource
## A slot in the sequence that resolves to a node at playback: an existing node (possess) or an
## instance the sequence owns while it plays (spawn). Code can override any binding with
## CinePlayer.bind(id, node).

enum Kind { POSSESS, SPAWN }

## Fixed at creation, survives renames. The key for CinePlayer.bind().
@export var id: StringName = &""
@export var name: String = ""
@export var kind: Kind = Kind.POSSESS
## possess: one of {path: NodePath (from the lookup root, or from the parent binding's node)},
## {unique: "Name"} (scene unique name), {group: "name"}. Empty: runtime override only.
@export var lookup: Dictionary = {}
## spawn: scene instanced while the sequence plays.
@export var template: PackedScene
## spawn without a scene: a built-in class to instance ("CineCamera").
@export var spawn_class: StringName = &""
## possess of a node that only exists at runtime: a stand-in spawned in the editor preview only.
@export var preview_template: PackedScene
## Initial transform of the stand-in, relative to the origin.
@export var preview_transform: Transform3D = Transform3D.IDENTITY
## When true and the binding does not resolve, play() reports an error and does not start.
@export var required: bool = false
## Name of an adapter registered with CineRegistry.register_adapter ("" = the node itself).
@export var adapter: StringName = &""
## False: every track of this binding and of its children is off (as CineTrack.enabled).
@export var enabled: bool = true
## Editor only: the tracks of this binding and of its children cannot be edited.
@export var locked: bool = false
@export var tracks: Array[CineTrack] = []
@export var children: Array[CineBinding] = []


static func make(binding_id: StringName, binding_kind: Kind = Kind.POSSESS) -> CineBinding:
	var b := CineBinding.new()
	b.id = binding_id
	b.name = String(binding_id)
	b.kind = binding_kind
	return b


func add_track(t: CineTrack) -> CineTrack:
	tracks.append(t)
	return t


func find_track(type_name: String) -> CineTrack:
	for t in tracks:
		if t != null and t.type_name() == type_name:
			return t
	return null
