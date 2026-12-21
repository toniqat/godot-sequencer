@tool
class_name CineBoneTrack
extends CineTrack
## Bone poses of a Skeleton3D (RUNTIME 3.8). Made by baking an imported animation (the editor's
## "Bake Animation"), keyable like a Transform track per bone. `bones` lists the bones the track
## holds; each has nine channels "<bone>/loc.x / y / z", "<bone>/rot.x / y / z" (euler degrees,
## YXZ like Node3D) and "<bone>/scale.x / y / z", in the bone's pose space (relative to its rest's
## parent, as Skeleton3D.set_bone_pose_* takes them). A channel missing from every active section
## keeps the captured pose; a bone with no channel is left alone. The outliner groups the channels
## by bone. Value scales of a subsequence (RUNTIME 5.1) apply as on a Transform track.

func wants_adapter() -> bool:
	return false   # the Skeleton3D node


@export var bones: PackedStringArray = []

const PARTS := ["loc", "rot", "scale"]
const AXES := ["x", "y", "z"]
const LABELS := {"loc": "Location", "rot": "Rotation", "scale": "Scale"}


static func channel_name(bone: String, part: String, axis: int) -> StringName:
	return StringName("%s/%s.%s" % [bone, part, AXES[axis]])


func channels() -> Array:
	var out: Array = []
	for bone in bones:
		for part in PARTS:
			for i in 3:
				out.append({"name": channel_name(bone, part, i), "type": CineChannel.ValueType.FLOAT,
						"default": 1.0 if part == "scale" else 0.0, "group": bone,
						"label": "%s %s" % [LABELS[part], AXES[i].to_upper()]})
	return out


func section_label(_section: CineSection) -> String:
	return "%d bones" % bones.size()


func capture(target: Object, _ctx: CineContext) -> Variant:
	var sk := target as Skeleton3D
	if sk == null:
		return null
	var st := {}
	for bone in bones:
		var bi := sk.find_bone(bone)
		if bi >= 0:
			st[bone] = [sk.get_bone_pose_position(bi), sk.get_bone_pose_rotation(bi), sk.get_bone_pose_scale(bi)]
	return st


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	var sk := target as Skeleton3D
	if sk == null or not state is Dictionary:
		return
	for bone in state:
		var bi := sk.find_bone(bone)
		if bi >= 0:
			var p: Array = state[bone]
			sk.set_bone_pose_position(bi, p[0])
			sk.set_bone_pose_rotation(bi, p[1])
			sk.set_bone_pose_scale(bi, p[2])


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	var sk := target as Skeleton3D
	if sk == null or active.is_empty():
		return
	var pre: Variant = ctx.pre.get(id)
	var ks := Vector3(ctx.scale_of("loc"), ctx.scale_of("rot"), ctx.scale_of("scale"))
	for bone in bones:
		var bi := sk.find_bone(bone)
		if bi < 0:
			continue
		var base: Array = pre[bone] if pre is Dictionary and pre.has(bone) \
				else [sk.get_bone_pose_position(bi), sk.get_bone_pose_rotation(bi), sk.get_bone_pose_scale(bi)]
		var names := []
		for part in PARTS:
			for i in 3:
				names.append(channel_name(bone, part, i))
		var any := false
		for n in names:
			if has_channel(active, n):
				any = true
				break
		if not any:
			continue
		var bp: Vector3 = base[0]
		var bs: Vector3 = base[2]
		var br: Vector3 = Basis(base[1] as Quaternion).get_euler(EULER_ORDER_YXZ) * (180.0 / PI)
		var pos := Vector3(mix(active, names[0], bp.x, ks.x), mix(active, names[1], bp.y, ks.x), mix(active, names[2], bp.z, ks.x))
		var rot := Vector3(mix(active, names[3], br.x, ks.y), mix(active, names[4], br.y, ks.y), mix(active, names[5], br.z, ks.y))
		var scl := Vector3(mix(active, names[6], bs.x, ks.z, 1.0), mix(active, names[7], bs.y, ks.z, 1.0),
				mix(active, names[8], bs.z, ks.z, 1.0))
		sk.set_bone_pose_position(bi, pos)
		sk.set_bone_pose_rotation(bi, Quaternion.from_euler(rot * (PI / 180.0)))
		sk.set_bone_pose_scale(bi, scl)


func validate(_section: CineSection, ctx: CineContext) -> Array:
	if ctx == null or ctx.current_binding == &"":
		return []
	var sk := ctx.target(ctx.current_binding) as Skeleton3D
	if sk == null:
		return []
	var missing: PackedStringArray = []
	for bone in bones:
		if sk.find_bone(bone) < 0:
			missing.append(bone)
	if missing.is_empty():
		return []
	return [{"level": "warning", "text": "Bones not in the skeleton: %s" % ", ".join(missing)}]
