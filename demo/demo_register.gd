@tool
extends RefCounted
## The demo project's registration with the sequencer (DESIGN_RUNTIME 6): project tracks, a node type, the
## character adapter, the project's eases and the recorder sampler.
##
## Called once by the game at startup (demo_world.gd) and by the editor plugin through the
## project setting cine_sequencer/register_script = "res://demo/demo_register.gd".

const Rig := preload("res://demo/character/character_rig.gd")
const DemoEase := preload("res://demo/demo_ease.gd")
const AnimationTrack := preload("res://demo/tracks/animation_track.gd")
const DialogueTrack := preload("res://demo/tracks/dialogue_track.gd")
const FadeTrack := preload("res://demo/tracks/fade_track.gd")
const VeilType := preload("res://demo/nodes/veil_type.gd")


static func register() -> void:
	# "Pose" is the former name: sequences saved with it still load. lanes: clips on sub tracks.
	CineRegistry.register_track(AnimationTrack, {name = "Animation", menu = "Character/Animation", order = 10,
			aliases = ["Pose"], lanes = true,
			section_defaults = {ease_in = AnimationTrack.DEFAULT_BLEND, ease_in_curve = AnimationTrack.DEFAULT_EASE},
			binding_filter = func(node: Node) -> bool: return node is Node3D and node.find_child("Torso") != null})
	CineRegistry.register_track(DialogueTrack, {name = "Dialogue", menu = "UI/Dialogue", order = 20,
			binding_filter = func(node: Node) -> bool: return node is Label})
	CineRegistry.register_track(FadeTrack, {name = "Fade", menu = "UI/Fade", order = 20,
			binding_filter = func(node: Node) -> bool: return node is CanvasItem})
	CineRegistry.register_node(VeilType)
	CineRegistry.register_adapter(&"character", func(node: Node, ctx: CineContext) -> Object:
		return character_adapter(node, ctx))
	for n in DemoEase.NAMES:
		var ease_name: String = n
		CineRegistry.register_ease(StringName(ease_name), func(u: float) -> float:
			return DemoEase.apply(ease_name, u))
	CineRegistry.register_sampler(&"character", func(target: Object) -> Dictionary:
		return Rig.sample(target))


## In the game the character script already made its rig: hand that one out. In the editor the
## character script is a placeholder (not @tool), so never call into it: build a rig on the node
## tree instead (DESIGN_RUNTIME 6.2).
static func character_adapter(node: Node, ctx: CineContext) -> Object:
	if node == null:
		return null
	if not ctx.in_editor:
		var existing: Variant = node.get("rig")
		if existing is Object:
			return existing
	return Rig.new(node)
