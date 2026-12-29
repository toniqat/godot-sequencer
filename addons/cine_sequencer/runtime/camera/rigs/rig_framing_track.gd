@tool
class_name CineRigFramingTrack
extends CineRigTrack
## Framing rig (Cinemachine Composer / Framing Transposer, Target Group; DESIGN_CAMERA 4.3).
## Places the camera so a group of targets sits at a screen position at a given size, wherever
## the actors stand this time.
##
## Section params:
## - targets: [{binding, socket, bone, weight (1), radius (0.5)}]
## - yaw_space: "world" (yaw 0: camera on the group's +Z side), "target_forward" (yaw 0: in front
##   of the first target, facing it), "line" (yaw 0: square to the line from the first target to
##   the second, the first on the left)
## - fit: "distance" (move the camera to fit, keep the fov) or "fov" (keep channel distance,
##   change the fov)
## - dead_zone, soft_zone (Vector2, screen units, while damping): the camera does not follow a
##   drift of the group inside the dead zone and never lets it go past the soft zone (0 = off)
## - collide (bool), collide_margin (0.2 m): pull the camera in front of an obstacle between the
##   group and the camera (CinePlayer.camera_ray, else a physics ray)
## Channels: screen.x / screen.y (-1..1), size (0..1 of the screen height the group spans), yaw,
## pitch (degrees), distance (fit "fov"), damping (seconds, while playing).
##
## Solve: weighted centre and bounding sphere of the targets -> direction from yaw / pitch ->
## distance (or fov) from size -> the camera slides sideways so the centre lands on `screen`.

const SCREEN := [&"screen.x", &"screen.y"]


func channels() -> Array:
	return [
		{"name": SCREEN[0], "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -1.0, "max": 1.0,
				"group": "Screen", "label": "X"},
		{"name": SCREEN[1], "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": -1.0, "max": 1.0,
				"group": "Screen", "label": "Y"},
		{"name": &"size", "type": CineChannel.ValueType.FLOAT, "default": 0.5, "min": 0.01, "max": 1.0},
		{"name": &"yaw", "type": CineChannel.ValueType.FLOAT, "default": 0.0},
		{"name": &"pitch", "type": CineChannel.ValueType.FLOAT, "default": 10.0, "min": -89.0, "max": 89.0},
		{"name": &"distance", "type": CineChannel.ValueType.FLOAT, "default": 5.0, "min": 0.0},
		{"name": &"damping", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0},
	]


func section_label(section: CineSection) -> String:
	var names: PackedStringArray = []
	for t in section.params.get("targets", []):
		if t is Dictionary:
			names.append(str(t.get("binding", "")))
	return "Framing " + ", ".join(names)


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "targets", "type": TYPE_ARRAY},
		{"name": "yaw_space", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "world,target_forward,line"},
		{"name": "fit", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "distance,fov"},
		{"name": "dead_zone", "type": TYPE_VECTOR2},
		{"name": "soft_zone", "type": TYPE_VECTOR2},
		{"name": "collide", "type": TYPE_BOOL},
		{"name": "collide_margin", "type": TYPE_FLOAT},
	]


## [{p: Vector3, r: float, w: float, node: Node}] of the resolved targets with weight > 0.
static func target_points(s: CineSection, ctx: CineContext) -> Array:
	var out: Array = []
	for t in s.params.get("targets", []):
		if not t is Dictionary:
			continue
		var w := float(t.get("weight", 1.0))
		if w <= 0.0:
			continue
		var id_ := StringName(t.get("binding", &""))
		var p: Variant = target_point(ctx, id_, str(t.get("socket", "")), Vector3.ZERO, false,
				str(t.get("bone", "")))
		if p == null:
			continue
		out.append({"p": p, "r": float(t.get("radius", 0.5)), "w": w, "node": ctx.target(id_)})
	return out


## Weighted centre and bounding radius of target points: [centre, radius].
static func group_sphere(pts: Array) -> Array:
	var c := Vector3.ZERO
	var ws := 0.0
	for e in pts:
		c += e.p * e.w
		ws += e.w
	c /= ws
	var r := 0.01
	for e in pts:
		r = maxf(r, c.distance_to(e.p) + e.r)
	return [c, r]


## Horizontal direction from the group to the camera at yaw 0.
static func base_dir(space: String, pts: Array) -> Vector3:
	var d := Vector3.BACK
	if space == "target_forward" and pts[0].node is Node3D:
		var n: Node3D = pts[0].node
		d = -(n.global_transform.basis.z if n.is_inside_tree() else n.transform.basis.z)
	elif space == "line" and pts.size() >= 2:
		d = (pts[1].p - pts[0].p).cross(Vector3.UP)
	d.y = 0.0
	return d.normalized() if d.length_squared() > 1e-10 else Vector3.BACK


## The converged framing: {xf: Transform3D, fov: float, center: Vector3}. Pure.
static func frame(pts: Array, space: String, yaw_deg: float, pitch_deg: float, size: float,
		screen: Vector2, fov_deg: float, aspect: float, fit_fov: bool, distance: float) -> Dictionary:
	var g := group_sphere(pts)
	var c: Vector3 = g[0]
	var r: float = g[1]
	var h := Basis(Vector3.UP, deg_to_rad(yaw_deg)) * base_dir(space, pts)
	var p := deg_to_rad(clampf(pitch_deg, -89.9, 89.9))
	var dir := (h * cos(p) + Vector3.UP * sin(p)).normalized()
	size = clampf(size, 0.01, 1.0)
	var fov := fov_deg
	var dist := distance
	if fit_fov:
		dist = maxf(distance, r * 1.01)
		fov = rad_to_deg(2.0 * atan(r / (size * dist)))
	else:
		dist = r / (size * tan(deg_to_rad(clampf(fov, 1.0, 179.0)) * 0.5))
	var ty := tan(deg_to_rad(clampf(fov, 1.0, 179.0)) * 0.5)
	var basis := look_basis(-dir)
	var pos := c + dir * dist - basis.x * (screen.x * ty * aspect * dist) - basis.y * (screen.y * ty * dist)
	return {"xf": Transform3D(basis, pos), "fov": fov, "center": c, "radius": r}


func solve(s: CineSection, lt: float, before: CineCameraState, ctx: CineContext) -> CineCameraState:
	var pts := target_points(s, ctx)
	if pts.is_empty():
		return null
	var screen := Vector2(ch(s, SCREEN[0], lt, 0.0), ch(s, SCREEN[1], lt, 0.0))
	var fit_fov := str(s.params.get("fit", "distance")) == "fov"
	var f := frame(pts, str(s.params.get("yaw_space", "world")), ch(s, &"yaw", lt, 0.0),
			ch(s, &"pitch", lt, 10.0), ch(s, &"size", lt, 0.5), screen, before.fov, ctx.aspect, fit_fov,
			ch(s, &"distance", lt, 5.0))
	var xf: Transform3D = f.xf
	var pos := xf.origin
	var damping := ch(s, &"damping", lt, 0.0)
	if damping > 0.0 and ctx.damping_active():
		pos = _follow(ctx, pos, xf.basis, f, before.fov if not fit_fov else f.fov, s, damping)
	remember(ctx, "pos", pos)
	var q: Quaternion = damp(ctx, "rot", xf.basis.get_rotation_quaternion(), damping)
	if s.params.get("collide", false):
		var exclude: Array[RID] = []
		for e in pts:
			if e.node is CollisionObject3D:
				exclude.append((e.node as CollisionObject3D).get_rid())
		var hit: Variant = ctx.cast_ray(f.center, pos, exclude)
		if hit is Vector3:
			var margin := float(s.params.get("collide_margin", 0.2))
			var back: Vector3 = f.center - hit
			pos = hit + (back.normalized() * minf(margin, back.length()) if back.length_squared() > 0.0 else Vector3.ZERO)
	var out := before.copy()
	out.transform = Transform3D(Basis(q), pos)
	if fit_fov:
		out.fov = f.fov
	return out


## Damped follow with the dead / soft zones, in the camera's screen plane.
func _follow(ctx: CineContext, goal: Vector3, basis: Basis, f: Dictionary, fov: float, s: CineSection,
		damping: float) -> Vector3:
	var prev: Variant = memory(ctx, "pos")
	if not prev is Vector3:
		return goal
	var dist := maxf((goal - f.center).length(), 1e-4)
	var ty := tan(deg_to_rad(clampf(fov, 1.0, 179.0)) * 0.5)
	var unit := Vector3(ty * ctx.aspect * dist, ty * dist, 1.0)   # metres per screen unit (x, y), z metres
	var delta := basis.inverse() * (goal - (prev as Vector3))
	var e := Vector3(delta.x / unit.x, delta.y / unit.y, delta.z)
	var dead: Vector2 = s.params.get("dead_zone", Vector2.ZERO)
	var soft: Vector2 = s.params.get("soft_zone", Vector2.ZERO)
	var k := 1.0 - exp(-ctx.dt / damping)
	var moved := Vector3.ZERO
	for i in 2:
		var dz := absf(dead[i])
		var want := 0.0 if absf(e[i]) <= dz else e[i] - signf(e[i]) * dz
		var m := want * k
		var sz := absf(soft[i])
		if sz > 0.0 and absf(e[i] - m) > sz:
			m = e[i] - signf(e[i]) * sz
		moved[i] = m
	moved.z = e.z * k
	return (prev as Vector3) + basis * Vector3(moved.x * unit.x, moved.y * unit.y, moved.z)


func validate(section: CineSection, ctx: CineContext) -> Array:
	var ts: Array = section.params.get("targets", [])
	if ts.is_empty():
		return [{"level": "error", "text": "Framing section has no targets"}]
	var out: Array = []
	for t in ts:
		if t is Dictionary:
			out.append_array(CineAttachTrack.check_bone(t, "binding", ctx))
	return out
