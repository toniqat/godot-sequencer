@tool
extends RefCounted
## Motion Trail (DESIGN_EDITOR 9.3, stage 8): the path of one binding's node over a time range,
## drawn over the 3D view, a dot per frame and a bigger dot per position key of its Transform track;
## the key dots can be dragged (the key's location moves in the view's plane).
##
## The path comes from the evaluator (`CineEvaluator.read_binding_at`): only the binding's own
## tracks (and its parents') are evaluated at each sample time, then the current frame is put back,
## so a rig camera follows its rig. Other bindings stay at the current frame (a camera looking at an
## actor that walks uses the actor's current place for every sample).
## Pure computation and drawing (no editor API besides the Control / Camera3D given), unit tested.
## Editor only, no class_name.

## At most this many samples (one per frame up to it, then evenly spread).
const MAX_SAMPLES := 600
const KEY_HIT_PX := 9.0

const LOC := [&"loc.x", &"loc.y", &"loc.z"]

var binding: CineBinding
## Sample times (the edited sequence's time) and world positions.
var times := PackedFloat64Array()
var points := PackedVector3Array()
## Position keys: [{t: sequence time, pos: world position, track, section, local_t}].
var keys: Array = []
## Index in keys of the dot under the mouse / being dragged (-1 for none).
var hover := -1


func clear() -> void:
	binding = null
	times = PackedFloat64Array()
	points = PackedVector3Array()
	keys = []
	hover = -1


func is_empty() -> bool:
	return points.is_empty()


## Sample times from a to b at fps (at most MAX_SAMPLES, the ends included).
static func sample_times(a: float, b: float, fps: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if b < a:
		return out
	var n := int(ceilf((b - a) * float(maxi(fps, 1)))) + 1
	n = clampi(n, 2, MAX_SAMPLES)
	for i in n:
		out.append(lerpf(a, b, float(i) / float(n - 1)))
	return out


## The keyed times of the loc channels of a binding's Transform tracks: [{t, track, section,
## local_t}], sorted by t. Sections out of [a, b] left out.
static func key_entries(b: CineBinding, a: float, e: float) -> Array:
	var out: Array = []
	for tr in b.tracks:
		if not tr is CineTransformTrack or not tr.enabled:
			continue
		for s: CineSection in tr.sections:
			if s == null:
				continue
			var lts: Array = []
			for n in LOC:
				var c: CineChannel = s.channels.get(n)
				if c == null:
					continue
				for lt in c.times:
					if not lts.any(func(x): return absf(x - lt) < 1e-4):
						lts.append(lt)
			for lt in lts:
				var t := s.start + (float(lt) - s.clip_in) / (s.rate if absf(s.rate) > 1e-9 else 1.0)
				if t >= maxf(a, s.start) - 1e-4 and t <= minf(e, s.end) + 1e-4:
					out.append({"t": t, "track": tr, "section": s, "local_t": float(lt)})
	out.sort_custom(func(x, y): return x.t < y.t)
	return out


## Fills the trail of node (bound as binding_id in the evaluator's context) at the given times.
## to_root: edited sequence time -> the time the evaluator runs in (identity at the root).
func compute(b: CineBinding, binding_id: StringName, node: Node3D, ctx: CineContext, at: PackedFloat64Array,
		to_root: Callable = Callable()) -> void:
	clear()
	if b == null or node == null or ctx == null or ctx.evaluator == null:
		return
	binding = b
	var read := func(): return node.global_position
	for t in at:
		var rt: float = to_root.call(t) if to_root.is_valid() else t
		times.append(t)
		points.append(ctx.evaluator.read_binding_at(binding_id, rt, ctx, read))
	var a := at[0] if not at.is_empty() else 0.0
	var e := at[at.size() - 1] if not at.is_empty() else 0.0
	for k in key_entries(b, a, e):
		var rt: float = to_root.call(k.t) if to_root.is_valid() else k.t
		k["pos"] = ctx.evaluator.read_binding_at(binding_id, rt, ctx, read)
		keys.append(k)


## Screen position of a world point in a view (null behind the camera). scale: the overlay's size
## over the viewport's (the 3D view may render at another resolution).
static func screen_of(cam: Camera3D, p: Vector3, scale := Vector2.ONE) -> Variant:
	if cam == null or cam.is_position_behind(p):
		return null
	return cam.unproject_position(p) * scale


func draw(c: Control, cam: Camera3D, scale := Vector2.ONE) -> void:
	if points.size() < 2 or cam == null:
		return
	var line := Color(1.0, 0.75, 0.3, 0.85)
	var prev: Variant = null
	for i in points.size():
		var sp: Variant = screen_of(cam, points[i], scale)
		if sp != null and prev != null:
			c.draw_line(prev, sp, line, 2.0, true)
		if sp != null:
			c.draw_circle(sp, 1.8, Color(line, 0.9))
		prev = sp
	for i in keys.size():
		var sp: Variant = screen_of(cam, keys[i].pos, scale)
		if sp == null:
			continue
		var col := Color(1, 1, 1) if i == hover else Color(1.0, 0.85, 0.2)
		c.draw_circle(sp, 5.5, Color(0, 0, 0, 0.6))
		c.draw_circle(sp, 4.0, col)


## Index of the key dot at a screen position (-1 for none).
func key_at(cam: Camera3D, pos: Vector2, scale := Vector2.ONE) -> int:
	var best := -1
	var best_d := KEY_HIT_PX
	for i in keys.size():
		var sp: Variant = screen_of(cam, keys[i].pos, scale)
		if sp == null:
			continue
		var d: float = (sp as Vector2).distance_to(pos)
		if d <= best_d:
			best_d = d
			best = i
	return best


## Where a point dragged on screen goes: the camera ray through the screen position met with the
## plane through `p` facing the camera. null when the ray misses it.
static func drag_point(cam: Camera3D, p: Vector3, screen_pos: Vector2, scale := Vector2.ONE) -> Variant:
	var vp_pos := screen_pos / scale
	var origin := cam.project_ray_origin(vp_pos)
	var dir := cam.project_ray_normal(vp_pos)
	var plane := Plane(-cam.global_transform.basis.z, p)
	return plane.intersects_ray(origin, dir)


## The change of a Transform track's location values that moves its node by world_delta: through
## the sequence origin (use_origin) or the node's parent (nested: in an Empty, always the parent).
static func local_delta(tr: CineTransformTrack, node: Node3D, origin: Transform3D, world_delta: Vector3,
		nested := false) -> Vector3:
	var basis := Basis.IDENTITY
	if tr.use_origin and not nested:
		basis = origin.basis
	elif node != null and node.get_parent() is Node3D:
		basis = (node.get_parent() as Node3D).global_transform.basis
	return basis.inverse() * world_delta
