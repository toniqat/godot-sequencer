@tool
class_name CineTransformTrack
extends CineTrack
## Location, rotation (euler degrees, YXZ like Node3D) and scale of a Node3D, relative to the
## player's origin. Channels: loc.x/y/z, rot.x/y/z, scale.x/y/z. A channel missing from every
## active section keeps the captured value. The editor shows them as Position / Rotation / Scale,
## each with X, Y, Z. Section param quat_interp: true slerps rotation
## between keys (the rot channels should share key times).

func wants_adapter() -> bool:
	return false   # the node, not the binding's adapter


const LOC := [&"loc.x", &"loc.y", &"loc.z"]
const ROT := [&"rot.x", &"rot.y", &"rot.z"]
const SCL := [&"scale.x", &"scale.y", &"scale.z"]

## Apply CinePlayer.origin. Off: values are in the parent's space as is (always so for a node
## spawned under an Empty).
@export var use_origin := true


## Outliner groups: the stored channel names stay loc.* / rot.* / scale.*.
const GROUPS := [["Position", LOC, 0.0], ["Rotation", ROT, 0.0], ["Scale", SCL, 1.0]]
const AXES := ["X", "Y", "Z"]


func channels() -> Array:
	var out: Array = []
	for g in GROUPS:
		for i in 3:
			out.append({"name": g[1][i], "type": CineChannel.ValueType.FLOAT, "default": g[2],
					"group": g[0], "label": AXES[i]})
	return out


func capture(target: Object, ctx: CineContext) -> Variant:
	if not target is Node3D:
		return null
	return _read_local(target, ctx)


func restore(target: Object, state: Variant, ctx: CineContext) -> void:
	if target is Node3D and state is Transform3D:
		_write_local(target, state, ctx)


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if not target is Node3D or active.is_empty():
		return
	var base: Transform3D
	var captured: Variant = ctx.pre.get(id)
	if captured is Transform3D:
		base = captured
	else:
		base = _read_local(target, ctx)
	var ks := Vector3(ctx.scale_of("loc"), ctx.scale_of("rot"), ctx.scale_of("scale"))
	_write_local(target, compose(active, base, ks), ctx)


## Mixed local transform of the active sections over base. ks: value scales of location,
## rotation and scale (RUNTIME 5.1: location and rotation around 0, scale around 1).
func compose(active: Array, base: Transform3D, ks := Vector3.ONE) -> Transform3D:
	var bp := base.origin
	var bs := base.basis.get_scale()
	var br := base.basis.orthonormalized().get_euler(EULER_ORDER_YXZ) * (180.0 / PI)
	var pos := Vector3(mix(active, LOC[0], bp.x, ks.x), mix(active, LOC[1], bp.y, ks.x), mix(active, LOC[2], bp.z, ks.x))
	var scl := Vector3(mix(active, SCL[0], bs.x, ks.z, 1.0), mix(active, SCL[1], bs.y, ks.z, 1.0),
			mix(active, SCL[2], bs.z, ks.z, 1.0))
	var q: Quaternion
	if active.size() == 1 and active[0].section.params.get("quat_interp", false) \
			and has_channel(active, ROT[0]):
		q = _quat_interp(active[0], br)
		if ks.y != 1.0:
			# The rotation's angle times the scale, about the same axis.
			var ang := q.get_angle()
			q = Quaternion(q.get_axis(), ang * ks.y) if ang > 1e-9 else Quaternion.IDENTITY
		var w: float = active[0].weight
		if w < 1.0:
			q = Quaternion.from_euler(br * (PI / 180.0)).slerp(q, w)
	else:
		var rot := Vector3(mix(active, ROT[0], br.x, ks.y), mix(active, ROT[1], br.y, ks.y), mix(active, ROT[2], br.z, ks.y))
		q = Quaternion.from_euler(rot * (PI / 180.0))
	# Rotation then scale in the node's own axes, as Node3D builds its basis (Basis.scaled would
	# scale along the parent's axes: wrong for a non-uniform scale on a turned node).
	return Transform3D(Basis(q) * Basis.from_scale(scl), pos)


func _quat_interp(a: Dictionary, base_rot: Vector3) -> Quaternion:
	var s: CineSection = a.section
	var cx: CineChannel = s.channels.get(ROT[0])
	var cy: CineChannel = s.channels.get(ROT[1])
	var cz: CineChannel = s.channels.get(ROT[2])
	var seg := cx.segment_alpha(a.local_t)
	var i := int(seg.x)
	var e0 := Vector3(_val(cx, i, base_rot.x), _val(cy, i, base_rot.y), _val(cz, i, base_rot.z))
	var q0 := Quaternion.from_euler(e0 * (PI / 180.0))
	if i + 1 >= cx.key_count():
		return q0
	var e1 := Vector3(_val(cx, i + 1, base_rot.x), _val(cy, i + 1, base_rot.y), _val(cz, i + 1, base_rot.z))
	return q0.slerp(Quaternion.from_euler(e1 * (PI / 180.0)), seg.y)


static func _val(c: CineChannel, i: int, fallback: float) -> float:
	if c == null or c.key_count() == 0:
		return fallback
	return c.values[clampi(i, 0, c.key_count() - 1)]


func _read_local(n: Node3D, ctx: CineContext) -> Transform3D:
	if ctx.nested.has(n):
		return n.transform   # in an Empty: relative to it
	if use_origin and n.is_inside_tree():
		return ctx.origin.affine_inverse() * n.global_transform
	return n.transform


func _write_local(n: Node3D, xf: Transform3D, ctx: CineContext) -> void:
	if ctx.nested.has(n):
		n.transform = xf
	elif use_origin and n.is_inside_tree():
		n.global_transform = ctx.origin * xf
	elif use_origin:
		n.transform = ctx.origin * xf
	else:
		n.transform = xf


## Euler values (degrees) of a transform for keying.
static func euler_deg(xf: Transform3D) -> Vector3:
	return xf.basis.orthonormalized().get_euler(EULER_ORDER_YXZ) * (180.0 / PI)
