@tool
class_name CineRigOrbitTrack
extends CineRigTrack
## Orbit rig (DESIGN_CAMERA 4.2): the camera sits on a sphere around a centre and looks at it.
## Section params: center (binding id), socket, bone, center_offset (Vector3, world), space ("world":
## yaw 0 puts the camera on the centre's +Z side, "target": yaw follows the centre node's
## heading, yaw 0 in front of it). Channels (degrees, metres): yaw, pitch (up is positive),
## distance, height (raises camera and centre together), look_offset.x / y / z (the point looked
## at, from the centre, world), roll.
##
## Position = centre + (0, height, 0) + distance * (sin yaw cos pitch, sin pitch, cos yaw cos pitch)
## in the chosen space; the camera looks at centre + (0, height, 0) + look_offset.

const LOOK := [&"look_offset.x", &"look_offset.y", &"look_offset.z"]


func channels() -> Array:
	var out: Array = [
		{"name": &"yaw", "type": CineChannel.ValueType.FLOAT, "default": 0.0},
		{"name": &"pitch", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -89.0, "max": 89.0},
		{"name": &"distance", "type": CineChannel.ValueType.FLOAT, "default": 4.0, "min": 0.0},
		{"name": &"height", "type": CineChannel.ValueType.FLOAT, "default": 0.0},
	]
	for i in 3:
		out.append({"name": LOOK[i], "type": CineChannel.ValueType.FLOAT, "default": 0.0,
				"group": "Look Offset", "label": ["X", "Y", "Z"][i]})
	out.append({"name": &"roll", "type": CineChannel.ValueType.FLOAT, "default": 0.0})
	return out


func section_label(section: CineSection) -> String:
	return "Orbit " + str(section.params.get("center", ""))


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		binding_prop("center"),
		{"name": "socket", "type": TYPE_STRING},
		CineAttachTrack.bone_prop("center"),
		{"name": "center_offset", "type": TYPE_VECTOR3},
		{"name": "space", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "world,target"},
	]


## Camera transform for an orbit around `center` (look at center + look). space_yaw: radians
## added to yaw (the target's heading).
static func orbit_transform(center: Vector3, yaw_deg: float, pitch_deg: float, distance: float,
		height: float, look: Vector3, roll_deg := 0.0, space_yaw := 0.0) -> Transform3D:
	var y := deg_to_rad(yaw_deg) + space_yaw
	var p := deg_to_rad(clampf(pitch_deg, -89.9, 89.9))
	var c := center + Vector3(0.0, height, 0.0)
	var pos := c + Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * maxf(distance, 0.0)
	return Transform3D(look_basis(c + look - pos, roll_deg), pos)


func solve(s: CineSection, lt: float, before: CineCameraState, ctx: CineContext) -> CineCameraState:
	var cid: StringName = s.params.get("center", &"")
	var off: Vector3 = s.params.get("center_offset", Vector3.ZERO)
	var c: Variant = target_point(ctx, cid, str(s.params.get("socket", "")), off, false,
			str(s.params.get("bone", "")))
	if c == null:
		return null
	var space_yaw := 0.0
	if str(s.params.get("space", "world")) == "target":
		var n := ctx.target(cid) as Node3D
		var b := (n.global_transform if n.is_inside_tree() else n.transform).basis
		var fwd := -b.z
		space_yaw = atan2(fwd.x, fwd.z)   # yaw 0: on the node's forward side (-Z), facing it
	var look := Vector3(ch(s, LOOK[0], lt, 0.0), ch(s, LOOK[1], lt, 0.0), ch(s, LOOK[2], lt, 0.0))
	var out := before.copy()
	out.transform = orbit_transform(c, ch(s, &"yaw", lt, 0.0), ch(s, &"pitch", lt, 0.0),
			ch(s, &"distance", lt, 4.0), ch(s, &"height", lt, 0.0), look, ch(s, &"roll", lt, 0.0), space_yaw)
	return out


func validate(section: CineSection, ctx: CineContext) -> Array:
	if StringName(section.params.get("center", &"")) == &"":
		return [{"level": "error", "text": "Orbit section has no center binding"}]
	return CineAttachTrack.check_bone(section.params, "center", ctx)
