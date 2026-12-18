@tool
class_name CineSpawnTrack
extends CineTrack
## On a spawn binding: bool channel "spawned" decides whether the instance is in the scene tree.
## Outside every section the instance is not in the tree. Without this track a spawnable exists
## for the whole playback. Spawnables are freed when playback ends; set completion to KEEP to
## leave the instance in place when the sequence finishes normally.


func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


func _init() -> void:
	completion = Completion.RESTORE


func channels() -> Array:
	return [{"name": &"spawned", "type": CineChannel.ValueType.BOOL, "default": 1.0}]


func always_evaluate() -> bool:
	return true


func evaluate(_t: float, active: Array, _target: Object, ctx: CineContext) -> void:
	var binding_id := ctx.current_binding
	var inst: Node = ctx.spawned.get(binding_id)
	if inst == null:
		return
	var want: bool = pick(active, &"spawned", false) if not active.is_empty() else false
	var parent: Node = ctx.spawn_parents.get(binding_id)
	if want and not inst.is_inside_tree() and parent != null:
		parent.add_child(inst)
	elif not want and inst.get_parent() != null:
		inst.get_parent().remove_child(inst)
