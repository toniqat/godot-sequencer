@tool
class_name CineEvaluator
extends RefCounted
## Evaluates a sequence at a time: every track in evaluation order (DESIGN_RUNTIME 4.2), given its
## active sections. Pure: the result depends on t (and the context captured at play start), not
## on what was evaluated before, except for the documented exceptions (events, damping).

var sequence: CineSequence
## [{track: CineTrack, binding: StringName, chain: Array[CineBinding] (the binding and its
## parents), order: int}] sorted by order, stable.
var entries: Array = []


func _init(seq: CineSequence = null) -> void:
	if seq != null:
		build(seq)


func build(seq: CineSequence) -> void:
	sequence = seq
	entries.clear()
	var idx := [0]
	for b in seq.bindings:
		_add_binding(b, [], idx)
	for t in seq.master_tracks:
		if t != null:
			entries.append({"track": t, "binding": &"", "chain": [], "order": t.get_order(), "idx": idx[0]})
			idx[0] += 1
	entries.sort_custom(func(a, b):
		if a.order != b.order:
			return a.order < b.order
		return a.idx < b.idx)


func _add_binding(b: CineBinding, parents: Array, idx: Array) -> void:
	if b == null:
		return
	var chain := parents.duplicate()
	chain.append(b)
	for t in b.tracks:
		if t != null:
			entries.append({"track": t, "binding": b.id, "chain": chain, "order": t.get_order(), "idx": idx[0]})
			idx[0] += 1
	for c in b.children:
		_add_binding(c, chain, idx)


## True when the entry's track and every binding above it are enabled. Read at evaluation time,
## so a toggle in the editor shows without rebuilding.
static func is_on(e: Dictionary) -> bool:
	if not e.track.enabled:
		return false
	for b in e.chain:
		if not b.enabled:
			return false
	return true


## Evaluates every track at sequence time t. ctx.prev_time / ctx.mode decide which events fire.
func evaluate(t: float, ctx: CineContext) -> void:
	ctx.time = t
	for e in entries:
		var track: CineTrack = e.track
		if not is_on(e) or track.is_missing():
			continue
		if ctx.in_editor and not track.eval_in_editor:
			continue
		var target: Object = null
		if e.binding != &"":
			target = ctx.track_target(track, e.binding)
			if target == null and track.wants_target():
				continue
		var active := track.active_at(t)
		if ctx.holding and not active.is_empty():
			active = not_started_at_hold(active, t)
		if active.is_empty() and not track.always_evaluate():
			continue
		ctx.current_binding = e.binding
		track.evaluate(t, active, target, ctx)
	ctx.current_binding = &""


## Reads something at another time: evaluates only the tracks of one binding (and the bindings
## under it, no Event tracks) at t_other, calls read() and returns its result, then evaluates them
## again at the current time and puts back this frame's rig / noise results and rig damping state.
## The Camera Cut track's lock_prev uses it to read a camera at its blend start.
func read_binding_at(binding_id: StringName, t_other: float, ctx: CineContext, read: Callable) -> Variant:
	var ids := {}
	var picked: Array = []
	for e in entries:
		for b in e.chain:
			if b.id == binding_id:
				picked.append(e)
				for c in e.chain.slice(e.chain.find(b)):
					ids[c.id] = true
				break
	var saved_time := ctx.time
	var saved_binding := ctx.current_binding
	var saved_mode := ctx.mode
	var memory := ctx.rig_memory.duplicate()
	var rig := {}
	var noise := {}
	for id_ in ids:
		if ctx.camera_rig.has(id_):
			rig[id_] = ctx.camera_rig[id_]
		if ctx.camera_noise.has(id_):
			noise[id_] = ctx.camera_noise[id_]
	ctx.mode = CineContext.Mode.SEEK
	_eval_entries(picked, ids, t_other, ctx)
	var result: Variant = read.call()
	_eval_entries(picked, ids, saved_time, ctx)
	for id_ in ids:
		ctx.camera_rig.erase(id_)
		ctx.camera_noise.erase(id_)
	ctx.camera_rig.merge(rig, true)
	ctx.camera_noise.merge(noise, true)
	ctx.rig_memory = memory
	ctx.time = saved_time
	ctx.mode = saved_mode
	ctx.current_binding = saved_binding
	return result


func _eval_entries(picked: Array, ids: Dictionary, t: float, ctx: CineContext) -> void:
	ctx.time = t
	for id_ in ids:
		ctx.camera_rig.erase(id_)
		ctx.camera_noise.erase(id_)
	for e in picked:
		var track: CineTrack = e.track
		if track is CineEventTrack or not is_on(e) or track.is_missing():
			continue
		if ctx.in_editor and not track.eval_in_editor:
			continue
		var target: Object = ctx.track_target(track, e.binding)
		if target == null and track.wants_target():
			continue
		var active := track.active_at(t)
		if active.is_empty() and not track.always_evaluate():
			continue
		ctx.current_binding = e.binding
		track.evaluate(t, active, target, ctx)


## While time holds at t (a gate), a section starting exactly at t has not started: it begins
## when the gate opens, so it does not overwrite what game code does during the wait. Sections
## with pre extrapolation are active before their start anyway and stay.
static func not_started_at_hold(active: Array, t: float) -> Array:
	return active.filter(func(a: Dictionary) -> bool:
		var s: CineSection = a.section
		return not (s.pre == CineSection.Extrap.NONE and absf(s.start - t) < 1e-9))


## Calls seeked() on every track (after a discontinuous jump).
func notify_seeked(ctx: CineContext) -> void:
	for e in entries:
		var target: Object = ctx.track_target(e.track, e.binding)
		ctx.current_binding = e.binding
		e.track.seeked(target, ctx)
	ctx.current_binding = &""


## Every (track, binding) pair, for capture / restore.
func each_track() -> Array:
	return entries


## Sequence clock scale at t from master Time tracks with scope "sequence".
func time_scale_at(t: float) -> float:
	var s := 1.0
	for e in entries:
		var tr: CineTrack = e.track
		if tr is CineTimeTrack and is_on(e) and tr.scope == "sequence":
			s *= tr.scale_at(t)
	return s
