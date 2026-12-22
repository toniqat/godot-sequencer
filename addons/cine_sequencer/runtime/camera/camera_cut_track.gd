@tool
class_name CineCameraCutTrack
extends CineTrack
## Master track. Each section names a camera binding (params.camera). The section at time t is the
## current camera; params.blend_in blends from the previous section's camera. The first section
## can blend in from the game camera (params.from_game) and the last one out to it
## (params.blend_out). Writes the result to ctx.camera_out (DESIGN_CAMERA 3), with the haptic level of
## the cameras' shakes in it.
##
## Blend options of a section: arc (blend around a point instead of a straight line: a binding id,
## or "auto" for where the two cameras look; keeps that point framed through the blend) and
## lock_prev (the previous camera is frozen at its value at this section's start while blending).
##
## In a Shot (stage 7), the shot's first cut blends in (blend_in, arc) from the output made before it
## in this frame: the parent's cut or the previous shot's (shots overlap for the blend). lock_prev
## does not apply to that blend (the previous shot is another scope).


func wants_target() -> bool:
	return false


func section_label(section: CineSection) -> String:
	return String(section.params.get("camera", ""))


## Editor inspector fields of a cut section (stored in params). "$cameras" / "$eases" are filled by
## the editor with the camera bindings / ease presets.
func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "camera", "type": TYPE_STRING_NAME, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": "$cameras"},
		{"name": "blend_in", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,10,0.01,or_greater,suffix:s"},
		{"name": "blend_curve", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "$eases"},
		{"name": "arc", "type": TYPE_STRING_NAME, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": "$bindings"},
		{"name": "lock_prev", "type": TYPE_BOOL},
		{"name": "from_game", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,10,0.01,or_greater,suffix:s"},
		{"name": "blend_out", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,10,0.01,or_greater,suffix:s"},
		{"name": "blend_out_curve", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "$eases"},
	]


func evaluate(t: float, _active: Array, _target: Object, ctx: CineContext) -> void:
	var incoming := ctx.camera_out
	ctx.camera_out = null
	ctx.camera_binding = &""
	var cuts := _sorted(ctx)
	if cuts.is_empty():
		return
	# Current section: the last one that started at or before t and has not ended.
	var cur := -1
	for i in cuts.size():
		var s: CineSection = cuts[i]
		if t >= s.start and t <= s.end:
			cur = i
	if cur < 0:
		return
	var sec: CineSection = cuts[cur]
	var cam_id: StringName = sec.params.get("camera", &"")
	var state := _camera_state(cam_id, ctx)
	if state == null:
		return
	var blend_in: float = sec.params.get("blend_in", 0.0)
	var curve: String = sec.params.get("blend_curve", "linear")
	var from_incoming := cur == 0 and incoming != null
	if (cur > 0 or from_incoming) and blend_in > 0.0 and t < sec.start + blend_in:
		var prev_state: CineCameraState
		if from_incoming:
			prev_state = incoming
		else:
			var prev: CineSection = cuts[cur - 1]
			var prev_id: StringName = prev.params.get("camera", &"")
			if sec.params.get("lock_prev", false) and ctx.evaluator != null and prev_id != cam_id:
				prev_state = _frozen(sec, prev_id, ctx)
			else:
				prev_state = _camera_state(prev_id, ctx)
		if prev_state != null:
			var w := CineRegistry.apply_ease(curve, clampf((t - sec.start) / blend_in, 0.0, 1.0))
			var arc := StringName(sec.params.get("arc", &""))
			if arc != &"":
				state = CineCameraState.blend_arc(prev_state, state, w, _arc_pivot(arc, prev_state, state, ctx),
						ctx.aspect)
			else:
				state = CineCameraState.blend(prev_state, state, w)
	if cur == 0 and not from_incoming:
		var from_game: float = sec.params.get("from_game", 0.0)
		if from_game > 0.0 and t < sec.start + from_game:
			var g := ctx.game_camera_state()
			if g != null:
				var w := CineRegistry.apply_ease(curve, clampf((t - sec.start) / from_game, 0.0, 1.0))
				state = CineCameraState.blend(g, state, w)
	if cur == cuts.size() - 1:
		var blend_out: float = sec.params.get("blend_out", 0.0)
		if blend_out > 0.0 and t > sec.end - blend_out:
			var g := ctx.game_camera_state()
			if g != null:
				var out_curve: String = sec.params.get("blend_out_curve", curve)
				var w := CineRegistry.apply_ease(out_curve, clampf((t - (sec.end - blend_out)) / blend_out, 0.0, 1.0))
				state = CineCameraState.blend(state, g, w)
	ctx.camera_out = state
	ctx.camera_binding = ctx.bid(cam_id)


## The previous camera's value at the section start (lock_prev), read once and kept until a seek.
func _frozen(sec: CineSection, prev_id: StringName, ctx: CineContext) -> CineCameraState:
	var st: Variant = ctx.cut_freeze.get(sec)
	if st == null:
		st = ctx.evaluator.read_binding_at(prev_id, sec.start, ctx, func(): return _camera_state(prev_id, ctx))
		if st != null:
			(st as CineCameraState).haptic = Vector2.ZERO   # a frozen picture does not vibrate
		ctx.cut_freeze[sec] = st
	return st as CineCameraState


## Arc blend pivot: a binding's position, or "auto" (where the two views come closest), or null.
static func _arc_pivot(arc: StringName, a: CineCameraState, b: CineCameraState, ctx: CineContext) -> Variant:
	if arc == &"auto":
		return CineCameraState.view_crossing(a, b)
	return CineRigTrack.target_point(ctx, arc)


func seeked(_target: Object, ctx: CineContext) -> void:
	ctx.cut_freeze.clear()


## The cut sections by start (those whose conditions hold, with a context).
func _sorted(ctx: CineContext = null) -> Array:
	var out: Array = []
	for s in sections:
		if s != null and CineCondition.section_passes(self, s, ctx):
			out.append(s)
	out.sort_custom(func(a, b): return a.start < b.start)
	return out


## What a camera binding sees now (the editor's cut thumbnails, without noise and
## shakes), null when it is
## not a camera.
func camera_state(cam_id: StringName, ctx: CineContext) -> CineCameraState:
	return _camera_state(cam_id, ctx, false)


## The camera's value (its rig tracks' result when it has one, ctx.camera_rig), plus its Noise
## and Shake tracks' offsets this frame (ctx.camera_noise, ctx.camera_shake) when noise.
func _camera_state(cam_id: StringName, ctx: CineContext, noise := true) -> CineCameraState:
	var node := ctx.target(cam_id)
	if node == null:
		return null
	var s: CineCameraState = null
	var rid := ctx.bid(cam_id)
	if ctx.camera_rig.has(rid):
		s = (ctx.camera_rig[rid] as CineCameraState).copy()
	elif node.has_method("state"):
		s = node.state()
	elif node is Camera3D:
		s = CineCameraState.from_camera(node)
	elif node is Node3D:
		s = CineCameraState.new()
		s.transform = node.global_transform if node.is_inside_tree() else node.transform
	if s != null and noise and ctx.show_shake and ctx.camera_noise.has(rid):
		s = (ctx.camera_noise[rid] as CineShakeOffset).apply(s)
	if s != null and noise and ctx.camera_shake.has(rid):
		var shake: Dictionary = ctx.camera_shake[rid]
		if ctx.show_shake:
			s = (shake.offset as CineShakeOffset).apply(s)
		s.haptic = shake.haptic
	return s


func validate(section: CineSection, ctx: CineContext) -> Array:
	var cam_id: StringName = section.params.get("camera", &"")
	if cam_id == &"":
		return [{"level": "error", "text": "Camera cut section has no camera"}]
	if ctx != null and ctx.sequence != null and ctx.sequence.find_binding(cam_id) == null:
		return [{"level": "error", "text": "Camera binding '%s' does not exist" % cam_id}]
	return []
