@tool
class_name CineAttachTrack
extends CineTrack
## While a section is active the target follows another binding's node. Section params:
## parent: binding id, socket: NodePath under the parent node ("" = the parent itself), bone: a bone
## name (then socket is the path of its Skeleton3D, "" = the parent or the first one under it),
## offset: Transform3D relative to the socket. Section weight blends from the target's own
## transform this frame (evaluated after Transform tracks).


func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


func section_label(section: CineSection) -> String:
	var out := str(section.params.get("parent", ""))
	for n in ["socket", "bone"]:
		if str(section.params.get(n, "")) != "":
			out += "/" + str(section.params[n])
	return out


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		CineRigTrack.binding_prop("parent"),
		{"name": "socket", "type": TYPE_STRING},
		bone_prop("parent"),
		{"name": "offset", "type": TYPE_TRANSFORM3D},
	]


func validate(section: CineSection, ctx: CineContext) -> Array:
	return check_bone(section.params, "parent", ctx)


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
	var anchor := anchor_of(parent, str(s.params.get("socket", "")), str(s.params.get("bone", "")), ctx)
	if not anchor is Node3D or not anchor.is_inside_tree():
		return
	refresh_bones(anchor)
	var offset: Transform3D = s.params.get("offset", Transform3D.IDENTITY)
	var xf: Transform3D = anchor.global_transform * offset
	var w: float = best.weight
	if w < 1.0:
		xf = lerp_xf(target.global_transform, xf, w)
	target.global_transform = xf


## The node of a socket: the parent, the node at the path socket under it, or with bone a node on that bone
## (the socket is then the skeleton). null when it does not resolve.
static func anchor_of(parent: Node, socket: String, bone: String, ctx: CineContext) -> Node:
	if bone != "":
		return ctx.bone_socket(skeleton_of(parent, socket), bone)
	return parent.get_node_or_null(NodePath(socket)) if socket != "" else parent


## The skeleton of a bone socket: at the path under the parent, else the parent or the first one under it.
static func skeleton_of(parent: Node, socket: String) -> Skeleton3D:
	if parent == null:
		return null
	if socket != "":
		return parent.get_node_or_null(NodePath(socket)) as Skeleton3D
	if parent is Skeleton3D:
		return parent
	var found := parent.find_children("*", "Skeleton3D", true, false)
	return found[0] if not found.is_empty() else null


## Editor field of a bone name, with the bones of the binding in the param binding_param.
static func bone_prop(binding_param: String) -> Dictionary:
	return {"name": "bone", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION,
			"hint_string": "$bones:" + binding_param}


## Checks of a bone socket in params (validate()). Nothing to say while the binding's node is not known.
static func check_bone(params: Dictionary, binding_param: String, ctx: CineContext) -> Array:
	var bone := str(params.get("bone", ""))
	var node: Node = ctx.target(StringName(str(params.get(binding_param, "")))) if ctx != null else null
	if bone == "" or node == null:
		return []
	var sk := skeleton_of(node, str(params.get("socket", "")))
	if sk == null:
		return [{"level": "warning", "text": "No Skeleton3D for the bone '%s'" % bone}]
	if sk.find_bone(bone) < 0:
		return [{"level": "warning", "text": "The skeleton has no bone '%s'" % bone}]
	return []


## Brings the bones a node hangs on up to date. A BoneAttachment3D moves only when its skeleton
## updates, at the end of the frame, so after a track moved a bone it (and what is under it) is still
## where the last frame left it. Call before reading the place of a node that may be on a bone. The
## update includes the skeleton's modifiers (IK), which see a delta of 0 in it. Does nothing for a node
## that is on no bone.
static func refresh_bones(node: Node, depth := 0) -> void:
	while node != null and not node is BoneAttachment3D:
		node = node.get_parent()
	if node == null or depth >= 8:
		return
	var sk := (node as BoneAttachment3D).get_skeleton()
	if sk == null or not sk.is_inside_tree():
		return
	refresh_bones(sk, depth + 1)   # the skeleton may hang on another one's bone
	sk.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)


static func lerp_xf(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	var sc := a.basis.get_scale().lerp(b.basis.get_scale(), w)
	return Transform3D(Basis(q).scaled(sc), a.origin.lerp(b.origin, w))
