@tool
class_name CineEvaluator
extends RefCounted
## Evaluates a sequence at a time: every track in evaluation order (DESIGN_RUNTIME 4.2), given its
## active sections. Pure: the result depends on t (and the context captured at play start), not
## on what was evaluated before, except for the documented exceptions (events, damping).

var sequence: CineSequence
## [{track: CineTrack, binding: StringName, order: int}] sorted by order, stable.
var entries: Array = []


func _init(seq: CineSequence = null) -> void:
	if seq != null:
		build(seq)


func build(seq: CineSequence) -> void:
	sequence = seq
	entries.clear()
	var idx := 0
	for b in seq.all_bindings():
		for t in b.tracks:
			if t != null:
				entries.append({"track": t, "binding": b.id, "order": t.get_order(), "idx": idx})
				idx += 1
	for t in seq.master_tracks:
		if t != null:
			entries.append({"track": t, "binding": &"", "order": t.get_order(), "idx": idx})
			idx += 1
	entries.sort_custom(func(a, b):
		if a.order != b.order:
			return a.order < b.order
		return a.idx < b.idx)


func _any_solo() -> bool:
	for e in entries:
		if e.track.solo:
			return true
	return false


## Evaluates every track at sequence time t. ctx.prev_time / ctx.mode decide which events fire.
func evaluate(t: float, ctx: CineContext) -> void:
	ctx.time = t
	var solo := ctx.in_editor and _any_solo()
	for e in entries:
		var track: CineTrack = e.track
		if track.muted or track.is_missing():
			continue
		if ctx.in_editor and (not track.eval_in_editor or (solo and not track.solo)):
			continue
		var target: Object = null
		if e.binding != &"":
			target = ctx.adapter(e.binding)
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
		var target: Object = ctx.adapter(e.binding) if e.binding != &"" else null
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
		if tr is CineTimeTrack and not tr.muted and tr.scope == "sequence":
			s *= tr.scale_at(t)
	return s
