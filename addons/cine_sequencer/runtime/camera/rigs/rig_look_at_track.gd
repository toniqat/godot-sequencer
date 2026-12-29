@tool
class_name CineRigLookAtTrack
extends CineRigTrack
## Look-at rig (UE Look at Tracking; DESIGN_CAMERA 4.4). The position comes from the camera's
## keys or a position rig evaluated before it; this one turns the camera so the target sits at a
## screen position, horizon level. Section params: target (binding id), socket, bone, offset
## (Vector3, world). Channels: screen.x / screen.y (-1..1, x right, y up), roll (degrees), damping (seconds,
## while playing; 0 = none).

const SCREEN := [&"screen.x", &"screen.y"]


func channels() -> Array:
	return [
		{"name": SCREEN[0], "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -1.0, "max": 1.0,
				"group": "Screen", "label": "X"},
		{"name": SCREEN[1], "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -1.0, "max": 1.0,
				"group": "Screen", "label": "Y"},
		{"name": &"roll", "type": CineChannel.ValueType.FLOAT, "default": 0.0},
		{"name": &"damping", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0},
	]


func section_label(section: CineSection) -> String:
	return "Look at " + str(section.params.get("target", ""))


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		binding_prop("target"),
		{"name": "socket", "type": TYPE_STRING},
		CineAttachTrack.bone_prop("target"),
		{"name": "offset", "type": TYPE_VECTOR3},
	]


func solve(s: CineSection, lt: float, before: CineCameraState, ctx: CineContext) -> CineCameraState:
	var p: Variant = target_point(ctx, s.params.get("target", &""), str(s.params.get("socket", "")),
			s.params.get("offset", Vector3.ZERO), false, str(s.params.get("bone", "")))
	if p == null:
		return null
	var from := before.transform.origin
	var screen := Vector2(ch(s, SCREEN[0], lt, 0.0), ch(s, SCREEN[1], lt, 0.0))
	var b := aim(from, p, screen, before.fov, ctx.aspect, ch(s, &"roll", lt, 0.0))
	var q: Quaternion = damp(ctx, "rot", b.get_rotation_quaternion(), ch(s, &"damping", lt, 0.0))
	var out := before.copy()
	var sc := before.transform.basis.get_scale()
	out.transform = Transform3D(Basis(q).scaled(sc), from)
	return out


func validate(section: CineSection, ctx: CineContext) -> Array:
	if StringName(section.params.get("target", &"")) == &"":
		return [{"level": "error", "text": "Look-at section has no target binding"}]
	return CineAttachTrack.check_bone(section.params, "target", ctx)
