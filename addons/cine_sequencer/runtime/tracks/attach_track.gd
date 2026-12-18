@tool
class_name CineAttachTrack
extends CineTrack
## While a section is active the target follows another binding's node. Section params:
## parent: binding id, socket: NodePath under the parent node ("" = the parent itself),
## offset: Transform3D relative to the socket. Section weight blends from the target's own
## transform this frame (evaluated after Transform tracks).


func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


func section_label(section: CineSection) -> String:
	var sock: String = str(section.params.get("socket", ""))
	return String(section.params.get("parent", "")) + ("/" + sock if sock != "" else "")


func capture(target: Object, _ctx: CineContext) -> Variant:
	if target is Node3D and target.is_inside_tree():
		return target.global_transform
	return null


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	if target is Node3D and target.is_inside_tree() and state is Transform3D:
		target.global_transform = state


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if not target is Node3D or not target.is_inside_tree() or active.is_empty():
		return
	var best: Dictionary = active[0]
	for a in active:
		if a.weight > best.weight:
			best = a
	var s: CineSection = best.section
	var parent: Node = ctx.target(s.params.get("parent", &""))
	if parent == null:
		return
	var sock: NodePath = NodePath(str(s.params.get("socket", "")))
	var anchor: Node = parent.get_node_or_null(sock) if not sock.is_empty() else parent
	if not anchor is Node3D or not anchor.is_inside_tree():
		return
	var offset: Transform3D = s.params.get("offset", Transform3D.IDENTITY)
	var xf: Transform3D = anchor.global_transform * offset
	var w: float = best.weight
	if w < 1.0:
		xf = lerp_xf(target.global_transform, xf, w)
	target.global_transform = xf


static func lerp_xf(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	var sc := a.basis.get_scale().lerp(b.basis.get_scale(), w)
	return Transform3D(Basis(q).scaled(sc), a.origin.lerp(b.origin, w))
