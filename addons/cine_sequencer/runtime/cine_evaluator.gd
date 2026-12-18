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
