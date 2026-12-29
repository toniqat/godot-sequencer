@tool
class_name CinePathTrack
extends CineTrack
## Path follow (RUNTIME 3.7): moves a Node3D along a Path3D. Generic: a character walking a route,
## a cart, a bird. A walk cycle is not part of it; the speed along the path can drive a property
## (an animation parameter) so the project's own walk animation follows.
##
## Section params:
##   path: binding id of a Path3D
##   units: "ratio" (position 0..1 of the length) or "meters" (distance along the path)
##   orient: "path" (face along the path, its up vector and tilt), "yaw" (turn about the world up
##           only: upright, for characters), "keep" (the node keeps its rotation)
##   face: "-z" (Godot's forward) or "+z" (models that face +Z)
##   speed_property: "" or a property path that gets the speed along the path in m/s: on the node
##           ("my_speed") or under it ("AnimationTree:parameters/walk/blend_position")
##   speed_scale: the speed is multiplied by it (default 1; the property gets speed * scale)
## Channels: position (ratio or meters), offset.x / y / z (in the path's frame: x right, y up,
## z back), turn (degrees about the node's up after the orientation).
## The section weight blends from the node's value before (its keys or the captured value) to the
## path. The path node's own place in the scene is used as it is (no CinePlayer.origin).

const OFFSET := [&"offset.x", &"offset.y", &"offset.z"]
const _H := 1.0 / 240.0


func wants_adapter() -> bool:
	return false   # the node


func channels() -> Array:
	var out: Array = [{"name": &"position", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0}]
	for i in 3:
		out.append({"name": OFFSET[i], "type": CineChannel.ValueType.FLOAT, "default": 0.0,
				"group": "Offset", "label": ["X", "Y", "Z"][i]})
	out.append({"name": &"turn", "type": CineChannel.ValueType.FLOAT, "default": 0.0})
	return out


func section_label(section: CineSection) -> String:
	return "Path " + str(section.params.get("path", ""))


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		CineRigTrack.binding_prop("path"),
		{"name": "units", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "ratio,meters"},
		{"name": "orient", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "path,yaw,keep"},
		{"name": "face", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "-z,+z"},
		{"name": "speed_property", "type": TYPE_STRING},
		{"name": "speed_scale", "type": TYPE_FLOAT},
	]


func capture(target: Object, ctx: CineContext) -> Variant:
	if not target is Node3D:
		return null
	var n := target as Node3D
	var st := {"xf": n.global_transform if n.is_inside_tree() else n.transform}
	var sp := _speed_holders(n)
	for k in sp:
		st[k] = sp[k][0].get_indexed(sp[k][1])
	return st


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	if not target is Node3D or not state is Dictionary:
		return
	var n := target as Node3D
	if n.is_inside_tree():
		n.global_transform = state.xf
	else:
		n.transform = state.xf
	var sp := _speed_holders(n)
	for k in sp:
		if state.has(k):
			sp[k][0].set_indexed(sp[k][1], state[k])


func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if not target is Node3D or active.is_empty():
		return
	var n := target as Node3D
	var cur := _base(n, t, ctx)
	var speeds := {}
	for a in active:
		var s: CineSection = a.section
		var xf: Variant = frame_at(s, a.local_t, cur, ctx)
		if xf == null:
			continue
		var w: float = a.weight
		cur = xf if w >= 1.0 else _blend(cur, xf, w)
		var prop := str(s.params.get("speed_property", ""))
		if prop != "":
			var v := speed_at(s, a.local_t, ctx) * float(s.params.get("speed_scale", 1.0)) * w
			speeds[prop] = float(speeds.get(prop, 0.0)) + v
	if n.is_inside_tree():
		n.global_transform = cur
	else:
		n.transform = cur
	for prop in speeds:
		var h := _holder(n, prop)
		if not h.is_empty():
			h[0].set_indexed(h[1], speeds[prop])


## The node's world transform on the path at section local time lt (null when the path is
## missing). before: the node's value without the path (its rotation for orient "keep").
func frame_at(s: CineSection, lt: float, before: Transform3D, ctx: CineContext) -> Variant:
	var path := ctx.target(s.params.get("path", &"")) as Path3D
	var ratio := str(s.params.get("units", "ratio")) != "meters"
	var frame: Variant = CineRigRailTrack.rail_frame(path, CineRigTrack.ch(s, &"position", lt, 0.0), ratio)
	if frame == null:
		return null
	var f: Transform3D = frame
	var basis := f.basis.orthonormalized()
	var off := Vector3(CineRigTrack.ch(s, OFFSET[0], lt, 0.0), CineRigTrack.ch(s, OFFSET[1], lt, 0.0),
			CineRigTrack.ch(s, OFFSET[2], lt, 0.0))
	var pos := f.origin + basis * off
	var scl := before.basis.get_scale()
	var orient := str(s.params.get("orient", "path"))
	if orient == "keep":
		return Transform3D(before.basis, pos)
	if orient == "yaw":
		var fwd := -basis.z
		fwd.y = 0.0
		basis = Basis.looking_at(fwd, Vector3.UP) if fwd.length_squared() > 1e-10 else Basis(before.basis.get_rotation_quaternion())
	if str(s.params.get("face", "-z")) == "+z":
		basis = basis * Basis(Vector3.UP, PI)
	var turn := CineRigTrack.ch(s, &"turn", lt, 0.0)
	if turn != 0.0:
		basis = basis * Basis(Vector3.UP, deg_to_rad(turn))
	return Transform3D(basis * Basis.from_scale(scl), pos)


## Speed along the path in m/s at section local time lt (sequence time; a pure function of time:
## the slope of the position channel times the path length for ratio units).
func speed_at(s: CineSection, lt: float, ctx: CineContext) -> float:
	var c: CineChannel = s.channels.get(&"position")
	if c == null or c.key_count() < 2:
		return 0.0
	var slope := (c.sample(lt + _H) - c.sample(lt - _H)) / (2.0 * _H) * s.rate
	if str(s.params.get("units", "ratio")) != "meters":
		var path := ctx.target(s.params.get("path", &"")) as Path3D
		if path == null or path.curve == null:
			return 0.0
		slope *= path.curve.get_baked_length()
	return absf(slope)


## What the path blends from: the node as a Transform track of the same binding left it this frame
## when one plays now, else the value captured at play start (so the result is a function of time,
## not of what this track wrote the frame before).
func _base(n: Node3D, t: float, ctx: CineContext) -> Transform3D:
	var now := n.global_transform if n.is_inside_tree() else n.transform
	if ctx.evaluator != null:
		for e in ctx.evaluator.entries:
			if e.binding == ctx.current_binding and e.track is CineTransformTrack and e.track.enabled \
					and not e.track.active_at(t).is_empty():
				return now
	var st: Variant = ctx.pre.get(id)
	return st.xf if st is Dictionary and st.has("xf") else now


static func _blend(a: Transform3D, b: Transform3D, w: float) -> Transform3D:
	var sa := a.basis.get_scale()
	var sb := b.basis.get_scale()
	var q := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), w)
	return Transform3D(Basis(q) * Basis.from_scale(sa.lerp(sb, w)), a.origin.lerp(b.origin, w))


## {property path: [object, NodePath of the property]} of every section's speed property.
func _speed_holders(n: Node) -> Dictionary:
	var out := {}
	for s in sections:
		if s == null:
			continue
		var prop := str(s.params.get("speed_property", ""))
		if prop != "" and not out.has(prop):
			var h := _holder(n, prop)
			if not h.is_empty():
				out[prop] = h
	return out


## The properties of object that the sections write their speed to.
func written_to(n: Node, object: Object) -> Array:
	var out: Array = []
	for h in _speed_holders(n).values():
		if h[0] == object:
			out.append(String(h[1]).get_slice(":", 0))
	return out


## [object, property NodePath] of "Child/Path:property" when a node is at Child/Path, else the
## whole text as a property path of the node itself ("speed", "position:y").
static func _holder(n: Node, prop: String) -> Array:
	var np := NodePath(prop)
	var node_part := String(np.get_concatenated_names())
	if prop.contains(":") and node_part != "" and node_part != ".":
		var holder := n.get_node_or_null(node_part)
		if holder != null:
			return [holder, NodePath(String(np.get_concatenated_subnames()))]
	return [n, NodePath(prop)]


func validate(section: CineSection, ctx: CineContext) -> Array:
	var id_: StringName = section.params.get("path", &"")
	if id_ == &"":
		return [{"level": "error", "text": "Path section has no path binding"}]
	if ctx != null and ctx.targets.has(ctx.bid(id_)) and not ctx.target(id_) is Path3D:
		return [{"level": "error", "text": "Path '%s' is not a Path3D" % id_}]
	return []
