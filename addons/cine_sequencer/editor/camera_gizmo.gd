@tool
extends EditorNode3DGizmoPlugin
## Viewport gizmo of CineCamera (DESIGN_CAMERA 2): the view frustum (vertical fov, the project's
## window aspect, roll) out to a fixed depth with a triangle over its top edge, and, when the
## aperture is open, the focus plane at focus_distance. The lines are also the pick shape, so a
## CineCamera can be clicked in the 3D view. Editor only, no class_name.

const DEPTH := 1.5


func _init() -> void:
	create_material("frustum", Color(0.75, 0.55, 1.0))
	create_material("focus", Color(1.0, 0.8, 0.3, 0.8))


func _get_gizmo_name() -> String:
	return "CineCamera"


func _has_gizmo(node: Node3D) -> bool:
	return node is CineCamera


static func aspect() -> float:
	var w := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
	var h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
	return w / h if w > 0.0 and h > 0.0 else 16.0 / 9.0


## The four corners of the view rectangle at depth d (local space, roll applied).
static func corners(fov: float, a: float, d: float, roll_deg: float) -> Array:
	var hy := tan(deg_to_rad(clampf(fov, 1.0, 179.0)) * 0.5) * d
	var hx := hy * a
	var r := Basis(Vector3.BACK, deg_to_rad(roll_deg))
	return [r * Vector3(-hx, hy, -d), r * Vector3(hx, hy, -d), r * Vector3(hx, -hy, -d), r * Vector3(-hx, -hy, -d)]


static func frustum_lines(fov: float, a: float, roll_deg: float) -> PackedVector3Array:
	var c := corners(fov, a, DEPTH, roll_deg)
	var lines := PackedVector3Array()
	for i in 4:
		lines.append(Vector3.ZERO)
		lines.append(c[i])
		lines.append(c[i])
		lines.append(c[(i + 1) % 4])
	# "Up" triangle over the top edge.
	var r := Basis(Vector3.BACK, deg_to_rad(roll_deg))
	var top_mid: Vector3 = (c[0] + c[1]) * 0.5
	var lift := r * Vector3(0.0, (c[0] as Vector3).distance_to(c[1]) * 0.15, 0.0)
	var half: Vector3 = (c[1] - c[0]) * 0.15
	lines.append_array([top_mid - half, top_mid + lift, top_mid + lift, top_mid + half, top_mid + half, top_mid - half])
	return lines


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var cam := gizmo.get_node_3d() as CineCamera
	if cam == null:
		return
	var a := aspect()
	var lines := frustum_lines(cam.fov, a, cam.roll)
	gizmo.add_lines(lines, get_material("frustum", gizmo))
	gizmo.add_collision_segments(lines)
	if cam.aperture > 0.0 and cam.focus_distance > 0.0:
		var c := corners(cam.fov, a, cam.focus_distance, cam.roll)
		var f := PackedVector3Array()
		for i in 4:
			f.append(c[i])
			f.append(c[(i + 1) % 4])
		f.append(Vector3.ZERO)
		f.append(Vector3(0, 0, -cam.focus_distance))
		gizmo.add_lines(f, get_material("focus", gizmo))
