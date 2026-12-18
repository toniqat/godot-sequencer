@tool
class_name CineVisibilityTrack
extends CineTrack
## bool channel "visible" on a Node3D or CanvasItem.


func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


func channels() -> Array:
	return [{"name": &"visible", "type": CineChannel.ValueType.BOOL, "default": 1.0}]


func capture(target: Object, _ctx: CineContext) -> Variant:
	if target is Node3D or target is CanvasItem:
		return target.visible
	return null


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	if state != null and (target is Node3D or target is CanvasItem):
		target.visible = state


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if not (target is Node3D or target is CanvasItem) or not has_channel(active, &"visible"):
		return
	var base: Variant = ctx.pre.get(id, target.visible)
	target.visible = pick(active, &"visible", base)
