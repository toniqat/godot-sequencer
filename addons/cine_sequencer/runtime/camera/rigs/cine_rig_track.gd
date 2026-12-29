@tool
class_name CineRigTrack
extends CineTrack
## Base of the camera rig tracks (DESIGN_CAMERA 4). A rig track sits on a camera binding. While
## one of its sections is active the rig makes the camera's value from the value before it (the
## camera node's own keys, or the rig tracks evaluated before this one) and the section weight
## blends the two. The result goes to ctx.camera_rig[binding]; the Camera Cut track reads it
## instead of the camera node, so the node itself keeps its keyed transform (pure evaluation).
##
## Rig order: position rigs (Rail, Orbit, Framing) before Look-at, so "Rail + Look-at" works by
## putting both tracks on one camera.
##
## Damping (Look-at, Framing) is state: it applies only while playing forward
## (ctx.damping_active()) and is reset by a seek, so a scrub always shows the converged value.


func wants_adapter() -> bool:
	return false   # the camera node


## Solves one section: returns the rigged value from `before` (do not change `before`).
func solve(_section: CineSection, _local_t: float, before: CineCameraState, _ctx: CineContext) -> CineCameraState:
	return before


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if not target is Node3D:
		return
	var b := ctx.current_binding
	var cur: CineCameraState = ctx.camera_rig.get(b)
	if cur == null:
		CineAttachTrack.refresh_bones(target)   # a camera on a bone
		cur = state_of(target)
	if cur == null:
		return
	for a in active:
		var r := solve(a.section, a.local_t, cur, ctx)
		if r == null:
			continue
		var w: float = a.weight
		cur = r if w >= 1.0 else CineCameraState.blend(cur, r, w)
	ctx.camera_rig[b] = cur


func seeked(_target: Object, ctx: CineContext) -> void:
	for k in ctx.rig_memory.keys():
		if str(k).begins_with(str(id) + "/"):
			ctx.rig_memory.erase(k)


# --- helpers ------------------------------------------------------------------------------------

## The camera value of a node: a CineCamera's state, a Camera3D's, else its transform.
static func state_of(node: Object) -> CineCameraState:
	if node == null:
		return null
	if node.has_method("state"):
		return node.state()
	if node is Camera3D:
		return CineCameraState.from_camera(node)
	if node is Node3D:
		var s := CineCameraState.new()
		s.transform = node.global_transform if node.is_inside_tree() else node.transform
		return s
	return null


## Value of a channel at local time, or `fallback` when the section has no keys on it.
static func ch(s: CineSection, n: StringName, lt: float, fallback: float) -> float:
	var c: CineChannel = s.channels.get(n)
	return c.sample(lt) if c != null and c.key_count() > 0 else fallback


## World position of a target: a binding id, an optional socket and an offset (world units, in
## the target's space when `local_offset`). Socket: the adapter's socket_position(name) when it
## has one (a world position), else a node path under the bound node. bone: a bone name, socket is then
## the path of its skeleton (CineAttachTrack). null when unresolved.
static func target_point(ctx: CineContext, binding_id: StringName, socket := "", offset := Vector3.ZERO,
		local_offset := false, bone := "") -> Variant:
	var node := ctx.target(binding_id) as Node3D
	if node == null:
		return null
	CineAttachTrack.refresh_bones(node)
	var base_xf := node.global_transform if node.is_inside_tree() else node.transform
	var p := base_xf.origin
	if socket != "" or bone != "":
		var ad: Object = ctx.adapter(binding_id)
		if socket != "" and ad != null and ad != node and ad.has_method("socket_position"):
			var v: Variant = ad.socket_position(socket)
			if v is Vector3:
				p = v
		else:
			var sn := CineAttachTrack.anchor_of(node, socket, bone, ctx) as Node3D
			if sn != null:
				CineAttachTrack.refresh_bones(sn)
				p = sn.global_position if sn.is_inside_tree() else (base_xf * sn.position)
	if local_offset:
		return p + base_xf.basis.orthonormalized() * offset
	return p + offset


## Basis whose -Z points along `dir`, horizon level (up = world up unless dir is vertical), then
## rolled by roll_deg around the view axis.
static func look_basis(dir: Vector3, roll_deg := 0.0) -> Basis:
	if dir.length_squared() < 1e-12:
		return Basis.IDENTITY
	var up := Vector3.UP
	if absf(dir.normalized().dot(up)) > 0.9999:
		up = Vector3.BACK
	var b := Basis.looking_at(dir, up)
	if roll_deg != 0.0:
		b = b * Basis(Vector3.BACK, deg_to_rad(roll_deg))
	return b


## A level camera basis at `from` that puts `point` at screen position `screen` (-1..1, x right,
## y up; vertical fov in degrees, aspect = width / height). Solved by a few yaw / pitch steps.
static func aim(from: Vector3, point: Vector3, screen: Vector2, fov_deg: float, aspect: float,
		roll_deg := 0.0) -> Basis:
	var d := point - from
	if d.length_squared() < 1e-12:
		return Basis.IDENTITY
	var ty := tan(deg_to_rad(clampf(fov_deg, 1.0, 179.0)) * 0.5)
	var want := Vector2(screen.x * ty * aspect, screen.y * ty)
	var yaw := atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	if screen != Vector2.ZERO:
		for i in 8:
			var c := (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)).inverse() * d
			if c.z > -1e-6:
				break
			var cur := Vector2(c.x / -c.z, c.y / -c.z)
			yaw += atan(want.x) - atan(cur.x)
			pitch -= atan(want.y) - atan(cur.y)
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	if roll_deg != 0.0:
		b = b * Basis(Vector3.BACK, deg_to_rad(roll_deg))
	return b


## Exponential follow: blends memory[key] toward `value` with time constant `damping` seconds
## while damping is active, else jumps (and remembers). Works for float, Vector3, Quaternion.
func damp(ctx: CineContext, key: String, value: Variant, damping: float) -> Variant:
	var k := str(id) + "/" + str(ctx.current_binding) + "/" + key
	if damping <= 0.0 or not ctx.damping_active() or not ctx.rig_memory.has(k):
		ctx.rig_memory[k] = value
		return value
	var prev: Variant = ctx.rig_memory[k]
	var f := 1.0 - exp(-ctx.dt / damping)
	var out: Variant
	if value is Quaternion:
		out = (prev as Quaternion).slerp(value, f)
	else:
		out = prev + (value - prev) * f
	ctx.rig_memory[k] = out
	return out


## Remembered value of a damped key (null when none yet).
func memory(ctx: CineContext, key: String) -> Variant:
	return ctx.rig_memory.get(str(id) + "/" + str(ctx.current_binding) + "/" + key)


func remember(ctx: CineContext, key: String, value: Variant) -> void:
	ctx.rig_memory[str(id) + "/" + str(ctx.current_binding) + "/" + key] = value


## Editor: the camera bindings' hint "$bindings" lists every binding.
static func binding_prop(prop_name: String) -> Dictionary:
	return {"name": prop_name, "type": TYPE_STRING_NAME, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": "$bindings"}
