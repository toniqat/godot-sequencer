@tool
class_name CineEvaluator
extends RefCounted
## Evaluates a sequence at a time: every track in evaluation order (DESIGN_RUNTIME 4.2), given its
## active sections. Pure: the result depends on t (and the context captured at play start), not
## on what was evaluated before, except for the documented exceptions (events, damping).
##
## Subsequences (DESIGN_RUNTIME 5): the tracks of a Sub / Shot section's child sequence are
## flattened into the entries under a Scope (the section, its child, the binding id mapping, the
## child's own captured state). Entries sort by (order, depth, index), so a child's tracks run
## after the parent's tracks of the same order (a Shot's cuts after the parent's cuts). While a
## child entry evaluates, the context holds the scope's values: time and prev_time in child time,
## origin * offset, the id map (ctx.bid) and the scope's pre dictionary.
##
## A child's own Time tracks warp its time (CineTimeWarp): the section gives the child's clock, the
## warp turns it into the child's time. Gates and hold ends in root time follow the warps (rebuilt
## when a child's Time tracks change).


## One Sub / Shot section being played.
class Scope:
	extends RefCounted
	var track: CineSubTrack
	var section: CineSection
	var index := 0
	var seq: CineSequence
	var parent: Scope
	var depth := 1
	var prefix := ""
	## Child binding id -> the id it plays under (scoped, or the parent's id when mapped).
	var id_map: Dictionary = {}
	## Child binding ids mapped to a parent binding (binding_map): not resolved on their own.
	var mapped: Dictionary = {}
	## Captured pre-animated state of the child's tracks (track id -> state).
	var pre: Dictionary = {}
	## The entry of the Sub / Shot track (its enabled state gates the whole scope).
	var owner_entry: Dictionary = {}
	## Child Camera Cut tracks run (every scope up the chain is a Shot).
	var cuts := false
	## Gate markers of the child in root time (first pass).
	var gates: Array[CineMarker] = []
	## Value scales of the section and the scopes above (RUNTIME 5.1): {loc, rot, scale: float,
	## props: {property path: float}}. Empty when every scale is 1.
	var scales: Dictionary = {}


## True when the conditions of a scope's Sub / Shot track, section and row hold (and its parents').
static func scope_live(sc: Scope, ctx: CineContext) -> bool:
	while sc != null:
		if not CineCondition.passes(sc.track.condition, ctx) or not CineCondition.section_passes(sc.track, sc.section, ctx):
			return false
		sc = sc.parent
	return true


var sequence: CineSequence
## [{track: CineTrack, binding: StringName (scoped), chain: Array[CineBinding] (the binding and its
## parents), chain_ids: Array (their scoped ids), order: int, depth: int, idx: int, scope: Scope or
## null}] sorted by order, depth, index.
var entries: Array = []
var scopes: Array = []
## Every binding, with or without tracks: {id: StringName (scoped), chain, folders, scope, depth, idx: a parent
## before its children}. CineComponents finds the components in it.
var places: Array = []
## The components of the session (CinePlayer sets it), updated in their place of the order.
var components: CineComponents

var _saved: Array = []
## The warps the gates and holds were computed with (one per scope), and the holds.
var _warps: Array = []
var _holds: Array = []
## Child gate marker (root time copy) -> its scope, for the scope's conditions.
var _gate_scope: Dictionary = {}
## Child gate marker (root time copy) -> the child's own marker (its pass_condition may be edited).
var _gate_source: Dictionary = {}


func _init(seq: CineSequence = null) -> void:
	if seq != null:
		build(seq)


func build(seq: CineSequence) -> void:
	sequence = seq
	entries.clear()
	scopes.clear()
	places.clear()
	var idx := [0]
	_add_seq(seq, null, [seq], idx)
	entries.sort_custom(func(a, b):
		if a.order != b.order:
			return a.order < b.order
		if a.depth != b.depth:
			return a.depth < b.depth
		return a.idx < b.idx)
	_warps = [null]   # computes the gates and holds on the first sync
	_sync_warps()


func _add_seq(seq: CineSequence, scope: Scope, stack: Array, idx: Array) -> void:
	var folders := seq.folder_chains()
	for b in seq.bindings:
		_add_binding(b, [], [], idx, scope, stack, folders.get(b, []))
	for t in seq.master_tracks:
		if t == null:
			continue
		var e := {"track": t, "binding": &"", "chain": [], "chain_ids": [], "order": t.get_order(),
				"depth": scope.depth if scope != null else 0, "idx": idx[0], "scope": scope,
				"folders": folders.get(t, [])}
		entries.append(e)
		idx[0] += 1
		if t is CineSubTrack:
			for i in t.sections.size():
				_add_scope(e, t, i, scope, stack, idx)


## owner_binding: the scoped id of the binding a Sub track sits on (RUNTIME 5.1): the child's first
## binding plays on it unless binding_map says otherwise. &"" for master Sub / Shot tracks.
func _add_scope(owner: Dictionary, t: CineSubTrack, i: int, parent: Scope, stack: Array, idx: Array,
		owner_binding: StringName = &"") -> void:
	var s: CineSection = t.sections[i]
	var child := CineSubTrack.sequence_of(s)
	if child == null:
		return
	if stack.has(child):
		push_error("CineSequencer: '%s' plays itself through a Sub / Shot track: skipped" % child.resource_path)
		return
	child.migrate()
	child.ensure_ids()
	var sc := Scope.new()
	sc.track = t
	sc.section = s
	sc.index = i
	sc.seq = child
	sc.parent = parent
	sc.depth = parent.depth + 1 if parent != null else 1
	sc.prefix = (parent.prefix if parent != null else "") + "%s@%d/" % [t.id, i]
	sc.owner_entry = owner
	sc.cuts = t.promotes_cuts() and (parent == null or parent.cuts)
	sc.scales = CineSubTrack.combined_scales(s, parent.scales if parent != null else {})
	var bmap: Dictionary = s.params.get("binding_map", {})
	var first: CineBinding = CineSubTrack.template_binding(child) if owner_binding != &"" else null
	for b in child.all_bindings():
		if b == first and bmap.get(b.id, bmap.get(String(b.id), "")) == "":
			sc.id_map[b.id] = owner_binding
			sc.mapped[b.id] = true
			continue
		var to: Variant = bmap.get(b.id, bmap.get(String(b.id)))
		if to != null and str(to) != "":
			sc.id_map[b.id] = scoped_id(parent, StringName(str(to)))
			sc.mapped[b.id] = true
		else:
			sc.id_map[b.id] = StringName(sc.prefix + String(b.id))
	scopes.append(sc)
	stack.append(child)
	_add_seq(child, sc, stack, idx)
	stack.pop_back()


## Recomputes the gates and holds in root time when a child's warp changed (its Time tracks were
## edited). Cheap when nothing changed: one fingerprint per scope.
func _sync_warps() -> void:
	var now: Array = []
	for sc in scopes:
		now.append(sc.seq.time_warp())
	if now == _warps:
		return
	_warps = now
	_gate_scope.clear()
	_gate_source.clear()
	for sc in scopes:
		sc.gates.clear()
		for m in sc.seq.markers:
			if m == null or not m.is_gate():
				continue
			var at := to_root(sc, m.time)
			if is_nan(at):
				continue
			var g := CineMarker.new()
			g.name = m.name
			g.kind = m.kind
			g.time = at
			var lf := to_root(sc, m.loop_from)
			g.loop_from = lf if not is_nan(lf) else at
			sc.gates.append(g)
			_gate_scope[g] = sc
			_gate_source[g] = m
	_holds.clear()
	for e in entries:
		for s in e.track.sections:
			if s == null or not s.hold_until_done or s.hold_gate == &"":
				continue
			var end_t: float = s.end if e.scope == null else to_root(e.scope, s.end)
			var start_t: float = s.start if e.scope == null else to_root(e.scope, s.start)
			if not is_nan(end_t) or not is_nan(start_t):
				_holds.append([s, end_t, e, start_t])


func _add_binding(b: CineBinding, parents: Array, parent_ids: Array, idx: Array, scope: Scope, stack: Array,
		folders: Array = []) -> void:
	if b == null:
		return
	var id := scoped_id(scope, b.id)
	var chain := parents.duplicate()
	chain.append(b)
	var ids := parent_ids.duplicate()
	ids.append(id)
	places.append({"id": id, "chain": chain, "folders": folders, "scope": scope,
			"depth": scope.depth if scope != null else 0, "idx": places.size()})
	for t in b.tracks:
		if t != null:
			var e := {"track": t, "binding": id, "chain": chain, "chain_ids": ids, "order": t.get_order(),
					"depth": scope.depth if scope != null else 0, "idx": idx[0], "scope": scope,
					"folders": folders}
			entries.append(e)
			idx[0] += 1
			if t is CineSubTrack:
				# A subsequence on a binding (UE Template Sequence): its first binding plays on this one.
				for i in t.sections.size():
					_add_scope(e, t, i, scope, stack, idx, id)
	for c in b.children:
		_add_binding(c, chain, ids, idx, scope, stack, folders)


## The id a binding of a scope plays under (the id itself at the root).
static func scoped_id(scope: Scope, id: StringName) -> StringName:
	if scope == null:
		return id
	return scope.id_map.get(id, id)


## True when the entry's track and every binding and folder above it are enabled (and, in a subsequence, the
## Sub / Shot track that plays it). Read at evaluation time, so a toggle in the editor shows without
## rebuilding.
static func is_on(e: Dictionary) -> bool:
	return e.track.enabled and place_on(e)


## The same without a track: the binding, what it is in and the Sub / Shot tracks that play it.
static func place_on(e: Dictionary) -> bool:
	for b in e.chain:
		if not b.enabled:
			return false
	for f in e.get("folders", []):
		if not f.enabled:
			return false
	var sc: Scope = e.get("scope")
	if sc != null and not is_on(sc.owner_entry):
		return false
	return true


## True when the conditions of the entry's track and of the Sub / Shot sections above it hold in
## this playback (CineCondition; sections and rows of the track itself are filtered in _run).
static func conditions_pass(e: Dictionary, ctx: CineContext) -> bool:
	if not CineCondition.passes(e.track.condition, ctx):
		return false
	var sc: Scope = e.get("scope")
	return sc == null or scope_live(sc, ctx)


## The active sections whose own and row conditions hold.
static func live_active(track: CineTrack, active: Array, ctx: CineContext) -> Array:
	if active.is_empty() or not CineCondition.track_has_any(track):
		return active
	return active.filter(func(a: Dictionary) -> bool: return CineCondition.section_passes(track, a.section, ctx))


## True when a gate marker (from gate_markers) holds time in this playback: a child's gate only
## while its Sub / Shot section plays under its conditions.
func gate_live(m: CineMarker, ctx: CineContext) -> bool:
	var sc: Scope = _gate_scope.get(m)
	return sc == null or scope_live(sc, ctx)


## True when a gate marker's pass_condition holds now.
func gate_passes(m: CineMarker, ctx: CineContext) -> bool:
	return CineCondition.gate_passes((_gate_source.get(m, m) as CineMarker).pass_condition, ctx)


## True when a hold section (from hold_sections) holds time in this playback (its track, row,
## section and the scopes above pass their conditions, and the track is on).
func hold_live(h: Array, ctx: CineContext) -> bool:
	if h.size() < 3:
		return true
	var e: Dictionary = h[2]
	return is_on(e) and conditions_pass(e, ctx) and CineCondition.section_passes(e.track, h[0], ctx)


# --- time mapping ---------------------------------------------------------------------------------

## Root time of a child time of a scope (the first pass when looping), NAN when the section does not
## reach it.
static func to_root(scope: Scope, t_local: float) -> float:
	var s := scope.section
	if absf(s.rate) < 1e-9:
		return NAN
	var pt := s.start + (scope.seq.time_warp().clock_of(t_local) - s.clip_in) / s.rate
	if pt < s.start - 1e-6 or pt > s.end + 1e-6:
		return NAN
	return to_root(scope.parent, pt) if scope.parent != null else pt


## Child time of a scope at root time t, following the sections' local time without extrapolation
## or clamping (skip ranges).
static func linear_local(scope: Scope, t: float) -> float:
	var pt := linear_local(scope.parent, t) if scope.parent != null else t
	return scope.seq.time_warp().time_of(scope.section.local_time(pt))


## {active, lt, lprev, origin, speed} of a scope at root time t (prev: the root's prev_time, speed:
## how fast the root's time runs against the wall clock). The section's local time is the child's
## clock; the child's warp turns it into the child's time. Event keys do not go by lprev but by
## _scope_steps.
func _scope_state(scope: Scope, t: float, prev: float, origin: Transform3D, speed: float, cache: Dictionary) -> Dictionary:
	if cache.has(scope):
		return cache[scope]
	var pt := t
	var pp := prev
	var po := origin
	var sp := speed
	var off := {"active": false}
	if scope.parent != null:
		var ps := _scope_state(scope.parent, t, prev, origin, speed, cache)
		if not ps.active:
			cache[scope] = off
			return off
		pt = ps.lt
		pp = ps.lprev
		po = ps.origin
		sp = ps.speed
	var s := scope.section
	var raw := s.active_local_time(pt)
	if is_nan(raw):
		cache[scope] = off
		return off
	var w := scope.seq.time_warp()
	var lt := w.time_of(CineSubTrack.child_clock(s, scope.seq, raw, w))
	var rawp := s.local_time(pp)
	var cprev := minf(rawp, w.clock_length())
	var span := w.clock_length()
	if s.params.get("loop", false) and span > 1e-6:
		var cyc := floorf(raw / span)
		var passed := cyc > floorf(rawp / span) if prev <= t else cyc < floorf(rawp / span)
		cprev = fposmod(rawp, span) if passed else rawp - cyc * span
	var child_speed := sp * s.rate * (1.0 if w.identity else CineTimeWarp.scale_of(scope.seq, lt))
	var st := {"active": true, "lt": lt, "lprev": w.time_of(cprev), "origin": _offset_origin(scope, po),
			"speed": child_speed}
	cache[scope] = st
	return st


static func _offset_origin(scope: Scope, parent_origin: Transform3D) -> Transform3D:
	var offset: Variant = scope.section.params.get("offset")
	return parent_origin * offset if offset is Transform3D else parent_origin


static func _scope_origin(scope: Scope, root_origin: Transform3D) -> Transform3D:
	return _offset_origin(scope, _scope_origin(scope.parent, root_origin) if scope.parent != null else root_origin)


## What a step of the root from prev to t passes of a scope's child, in order: [[from, to, inclusive, back], ...]
## in the child's time, one piece per pass of a loop. Only what the section plays is in it, also when the step
## enters or leaves the section or jumps over it. inclusive: from itself is passed too (the child is entered
## there). back: the child's time runs backwards. Event and Haptic keys fire by these. After those four, for
## _step_to_root: the step above it came from, the clock its pass starts at, the cycle of the section's
## extrapolation, mirrored.
func _scope_steps(scope: Scope, t: float, prev: float, cache: Dictionary) -> Array:
	if cache.has(scope):
		return cache[scope]
	var out: Array = []
	cache[scope] = out
	var s := scope.section
	if absf(s.rate) < 1e-9:
		return out
	var above: Array = [[prev, t, false, t < prev]]
	if scope.parent != null:
		above = _scope_steps(scope.parent, t, prev, cache)
	var w := scope.seq.time_warp()
	var span := w.clock_length()
	var loops: bool = s.params.get("loop", false) and span > 1e-6
	var ends := [s.local_time(s.start), s.local_time(s.end)]
	for step in above:
		for c in _section_steps(s, step):
			for k in _cycles(c, 0.0, span, loops, loops):
				# A pass the section only touches with its edge is not played.
				if loops and minf(ends.max(), (k + 1) * span) - maxf(ends.min(), k * span) < 1e-6:
					continue
				var p := _clip(c, k * span, (k + 1) * span)
				if not p.is_empty():
					out.append([w.time_of(_snap(p[0] - k * span, span)), w.time_of(_snap(p[1] - k * span, span)), p[2], p[3],
							step, k * span, c[4], c[5]])
	return out


## The pieces of a step that a section plays, in its local time. More than one only with LOOP / PINGPONG
## extrapolation.
static func _section_steps(s: CineSection, step: Array) -> Array:
	var out: Array = []
	var turns := [CineSection.Extrap.LOOP, CineSection.Extrap.PINGPONG]
	var length := s.end - s.start
	for j in _cycles(step, s.start, length, s.pre in turns, s.post in turns):
		var p := _clip(step, s.start + j * length, s.end if j == 0 else s.start + (j + 1) * length)
		if p.is_empty():
			continue
		var mirrored: bool = (s.pre if j < 0 else s.post) == CineSection.Extrap.PINGPONG and posmod(j, 2) == 1
		for i in 2:
			var x: float = p[i] - j * length
			p[i] = s.local_time(s.start + s.end - x if mirrored else x)
		p[3] = p[3] != (mirrored != (s.rate < 0.0))
		p.append_array([j, mirrored])
		out.append(p)
	return out


## Root time of the child's time x in one of the scope's steps: in the pass the step is in.
static func _step_to_root(scope: Scope, step: Array, x: float) -> float:
	var s := scope.section
	var pt := s.start + (scope.seq.time_warp().clock_of(x) + float(step[5]) - s.clip_in) / s.rate
	if step[7]:
		pt = s.start + s.end - pt
	pt += int(step[6]) * (s.end - s.start)
	return _step_to_root(scope.parent, step[4], pt) if scope.parent != null else pt


## Where the keys of a step count from: a little before it when the start itself is passed.
static func _step_from(step: Array) -> float:
	if not step[2]:
		return step[0]
	return step[0] + (1e-6 if step[3] else -1e-6)


## The cycles of `length` from `start` on that a step touches, in the order it passes them. Cycle 0 always;
## the ones before and after it only when asked for. A very long step keeps its last 64.
static func _cycles(step: Array, start: float, length: float, before: bool, after: bool) -> Array:
	if length <= 1e-6 or not (before or after):
		return [0]
	var a := int(floorf((minf(step[0], step[1]) - start) / length)) - 1
	var b := int(floorf((maxf(step[0], step[1]) - start) / length)) + 1
	if not before:
		a = maxi(a, 0)
	if not after:
		b = mini(b, 0)
	if step[3]:
		return range(mini(b, a + 63), a - 1, -1)
	return range(maxi(a, b - 63), b + 1)


## The part of a step between lo and hi, [] when it does not pass it. Coming in from outside, the edge counts.
static func _clip(step: Array, lo: float, hi: float) -> Array:
	var from: float = step[0]
	var to: float = step[1]
	var back: bool = step[3]
	var inclusive: bool = step[2]
	if from > hi if back else from < lo:
		from = hi if back else lo
		inclusive = true
	to = maxf(to, lo) if back else minf(to, hi)
	if (to > from if back else to < from) or (to == from and not inclusive):
		return []
	return [from, to, inclusive, back]


## A child clock next to an end of the child is that end (rounding in the section's times).
static func _snap(c: float, span: float) -> float:
	if absf(c - span) < 1e-7:
		return span
	return 0.0 if absf(c) < 1e-7 else c


# --- evaluation -----------------------------------------------------------------------------------

## Evaluates every track at sequence time t. ctx.prev_time / ctx.mode decide which events fire.
func evaluate(t: float, ctx: CineContext) -> void:
	ctx.time = t
	_sync_warps()
	# The cut result is made fresh each frame (a Shot's first cut blends from what came before it
	# in this frame: the parent's cut or the previous shot).
	ctx.camera_out = null
	ctx.camera_binding = &""
	var root_prev := ctx.prev_time
	var root_origin := ctx.origin
	var root_pre := ctx.pre
	var rate: Variant = ctx.player.get("play_rate") if ctx.player != null else null
	var root_speed := ctx.direction * time_scale_at(t) * (maxf(float(rate), 0.0) if rate != null else 1.0)
	ctx.speed = root_speed
	var cache := {}
	var steps := {}
	var waiting: Array = components.items.duplicate() if components != null else []
	waiting.reverse()
	for e in entries:
		while not waiting.is_empty() and waiting.back().order < e.order:
			_run_component(waiting.pop_back(), t, root_prev, root_speed, cache, ctx)
		var track: CineTrack = e.track
		if not is_on(e) or track.is_missing():
			continue
		if ctx.in_editor and not track.eval_in_editor:
			continue
		if not conditions_pass(e, ctx):
			continue
		var sc: Scope = e.scope
		if sc == null:
			_run(e, t, ctx)
			continue
		if track is CineCameraCutTrack and not sc.cuts:
			continue
		var st := _scope_state(sc, t, root_prev, root_origin, root_speed, cache)
		if track is CineEventTrack or track is CineHapticTrack:
			_run_keys(e, st, _scope_steps(sc, t, root_prev, steps), ctx)
			ctx.time = t
			ctx.prev_time = root_prev
			ctx.origin = root_origin
			ctx.speed = root_speed
			ctx.id_map = {}
			ctx.pre = root_pre
			continue
		if not st.active:
			continue
		ctx.origin = st.origin
		ctx.speed = st.speed
		ctx.id_map = sc.id_map
		ctx.pre = sc.pre
		ctx.value_scale = sc.scales
		var saved_cam := ctx.camera_out
		var saved_cam_id := ctx.camera_binding
		ctx.prev_time = st.lprev
		ctx.time = st.lt
		_run(e, st.lt, ctx)
		if track is CineCameraCutTrack and ctx.camera_out == null:
			# A shot without a cut here leaves the parent's cut as it was.
			ctx.camera_out = saved_cam
			ctx.camera_binding = saved_cam_id
		ctx.time = t
		ctx.prev_time = root_prev
		ctx.origin = root_origin
		ctx.speed = root_speed
		ctx.id_map = {}
		ctx.pre = root_pre
		ctx.value_scale = {}
	while not waiting.is_empty():
		_run_component(waiting.pop_back(), t, root_prev, root_speed, cache, ctx)
	ctx.current_binding = &""


## Updates a component (CineComponents) unless its binding is off or its subsequence does not play now.
func _run_component(c: Dictionary, t: float, prev: float, speed: float, cache: Dictionary, ctx: CineContext) -> void:
	var sc: Scope = c.scope
	var live := place_on(c) and (sc == null or scope_live(sc, ctx))
	if live and sc != null:
		var st := _scope_state(sc, t, prev, ctx.origin, speed, cache)
		live = st.active
		if live:
			t = st.lt
			speed = st.speed
	if live:
		components.update(c, t, speed, ctx)
	else:
		c.snap = true


## An Event or Haptic track of a subsequence: repeaters and rumble while the section is active, the keys in every piece of the
## child's time the step passed (also when it left the section). The caller puts the context back.
func _run_keys(e: Dictionary, st: Dictionary, steps: Array, ctx: CineContext) -> void:
	if not st.active and steps.is_empty():
		return
	var sc: Scope = e.scope
	var track: CineTrack = e.track
	ctx.origin = _scope_origin(sc, ctx.origin)
	ctx.id_map = sc.id_map
	ctx.pre = sc.pre
	ctx.current_binding = e.binding
	var target: Object = null
	if e.binding != &"":
		target = ctx.track_target(track, e.binding)
	if st.active:
		ctx.speed = st.speed
		ctx.time = st.lt
		ctx.prev_time = st.lprev
		if track is CineEventTrack:
			track.fire_repeaters(st.lt, target, ctx)
		else:
			(track as CineHapticTrack).rumble(_active_sections(track, st.lt, ctx), ctx)
	for p in steps:
		ctx.prev_time = _step_from(p)
		ctx.time = p[1]
		track.call(&"fire_keys", p[1], target, ctx)


static func _active_sections(track: CineTrack, t: float, ctx: CineContext) -> Array:
	var active := live_active(track, track.active_at(t), ctx)
	if ctx.holding and not active.is_empty():
		active = not_started_at_hold(active, t, ctx.direction)
	return active


func _run(e: Dictionary, t: float, ctx: CineContext) -> void:
	var track: CineTrack = e.track
	var target: Object = null
	if e.binding != &"":
		target = ctx.track_target(track, e.binding)
		if target == null and track.wants_target():
			return
	var active := _active_sections(track, t, ctx)
	if active.is_empty() and not track.always_evaluate():
		return
	ctx.current_binding = e.binding
	track.evaluate(t, active, target, ctx)


## Puts the context in an entry's scope for work outside evaluate (capture, restore, seeked): the
## id map and the captured state dictionary. Pair with leave_scope.
func enter_scope(e: Dictionary, ctx: CineContext) -> void:
	_saved = [ctx.id_map, ctx.pre]
	var sc: Scope = e.get("scope")
	if sc != null:
		ctx.id_map = sc.id_map
		ctx.pre = sc.pre


func leave_scope(ctx: CineContext) -> void:
	if _saved.size() == 2:
		ctx.id_map = _saved[0]
		ctx.pre = _saved[1]
	_saved = []


## Reads something at another time: evaluates only the tracks of one binding (and the bindings
## under it, no Event tracks) at t_other, calls read() and returns its result, then evaluates them
## again at the current time and puts back this frame's rig / noise results and rig damping state.
## The Camera Cut track's lock_prev uses it to read a camera at its blend start. t_other is in the
## time of the calling track (a child's time inside a subsequence; the binding is the child's).
func read_binding_at(binding_id: StringName, t_other: float, ctx: CineContext, read: Callable) -> Variant:
	var want := ctx.bid(binding_id)
	var ids := {}
	var picked: Array = []
	# The Empties it is in move it too.
	var above := {}
	var up: StringName = ctx.nest_of.get(want, &"")
	while up != &"":
		above[up] = true
		up = ctx.nest_of.get(up, &"")
	for e in entries:
		var at: int = e.chain_ids.find(want)
		if at >= 0:
			picked.append(e)
			for c in e.chain_ids.slice(at):
				ids[c] = true
		elif above.has(e.binding):
			picked.append(e)
	var saved_time := ctx.time
	var saved_binding := ctx.current_binding
	var saved_mode := ctx.mode
	var memory := ctx.rig_memory.duplicate()
	var rig := {}
	var noise := {}
	var shake := {}
	for id_ in ids:
		if ctx.camera_rig.has(id_):
			rig[id_] = ctx.camera_rig[id_]
		if ctx.camera_noise.has(id_):
			noise[id_] = ctx.camera_noise[id_]
		if ctx.camera_shake.has(id_):
			shake[id_] = ctx.camera_shake[id_]
	ctx.mode = CineContext.Mode.SEEK
	_eval_entries(picked, ids, t_other, ctx)
	var result: Variant = read.call()
	_eval_entries(picked, ids, saved_time, ctx)
	for id_ in ids:
		ctx.camera_rig.erase(id_)
		ctx.camera_noise.erase(id_)
		ctx.camera_shake.erase(id_)
	ctx.camera_rig.merge(rig, true)
	ctx.camera_noise.merge(noise, true)
	ctx.camera_shake.merge(shake, true)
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
		ctx.camera_shake.erase(id_)
	run_entries(picked, t, ctx)


## Evaluates some entries at another time, without events. The caller keeps and puts back what it changes in the
## context (time, mode, current_binding) and in the targets.
func run_entries(picked: Array, t: float, ctx: CineContext) -> void:
	ctx.time = t
	for e in picked:
		var track: CineTrack = e.track
		if track is CineEventTrack or not is_on(e) or track.is_missing() or not conditions_pass(e, ctx):
			continue
		if ctx.in_editor and not track.eval_in_editor:
			continue
		var target: Object = ctx.track_target(track, e.binding)
		if target == null and track.wants_target():
			continue
		var active := live_active(track, track.active_at(t), ctx)
		if active.is_empty() and not track.always_evaluate():
			continue
		ctx.current_binding = e.binding
		track.evaluate(t, active, target, ctx)


## While time holds at t (a gate), a section starting exactly at t has not started: it begins
## when the gate opens, so it does not overwrite what game code does during the wait. Sections
## with pre extrapolation are active before their start anyway and stay. In reverse the same goes for
## a section that ends exactly at t (without post extrapolation).
static func not_started_at_hold(active: Array, t: float, direction := 1) -> Array:
	return active.filter(func(a: Dictionary) -> bool:
		var s: CineSection = a.section
		if direction < 0:
			return not (s.post == CineSection.Extrap.NONE and absf(s.end - t) < 1e-9)
		return not (s.pre == CineSection.Extrap.NONE and absf(s.start - t) < 1e-9))


## Calls seeked() on every track (after a discontinuous jump).
func notify_seeked(ctx: CineContext) -> void:
	if components != null:
		components.snap_all()
	for e in entries:
		enter_scope(e, ctx)
		var target: Object = ctx.track_target(e.track, e.binding)
		ctx.current_binding = e.binding
		e.track.seeked(target, ctx)
		leave_scope(ctx)
	ctx.current_binding = &""


## Tells every track that playback paused (on) or resumed.
func notify_paused(ctx: CineContext, on: bool) -> void:
	for e in entries:
		enter_scope(e, ctx)
		ctx.current_binding = e.binding
		e.track.paused(ctx.track_target(e.track, e.binding), ctx, on)
		leave_scope(ctx)
	ctx.current_binding = &""


## Tells every track that the session ends (before the restore).
func notify_ended(ctx: CineContext) -> void:
	for e in entries:
		enter_scope(e, ctx)
		ctx.current_binding = e.binding
		var target: Object = ctx.track_target(e.track, e.binding)
		if target is Node and not is_instance_valid(target):
			target = null
		e.track.ended(target, ctx)
		leave_scope(ctx)
	ctx.current_binding = &""


## Every (track, binding) pair, for capture / restore (wrap each in enter_scope / leave_scope).
func each_track() -> Array:
	return entries


## Sequence clock scale at t from the root's master Time tracks with scope "sequence" (at least
## CineTimeWarp.MIN_SCALE).
func time_scale_at(t: float) -> float:
	return CineTimeWarp.scale_of(sequence, t)


## Gate markers in root time: the root's own, then the children's (first pass).
func gate_markers() -> Array:
	_sync_warps()
	var out: Array = []
	if sequence != null:
		for m in sequence.markers:
			if m != null and m.is_gate():
				out.append(m)
	for sc in scopes:
		out.append_array(sc.gates)
	return out


## Sections that hold time at their end (in reverse at their start) until their gate opens: [[section, end in
## root time, entry, start in root time]]. A time the child's section does not reach is NAN.
func hold_sections() -> Array:
	_sync_warps()
	return _holds


## Event items with on_skip between root times from and to: [[root time, item, target], ...] by
## time. In reverse (to < from) only those with the reverse flag, latest first. Of a subsequence the keys
## playing would pass, once a pass of a loop.
func skip_events(from: float, to: float, ctx: CineContext) -> Array:
	var pending: Array = []
	var back := to < from
	var cache := {}
	for e in entries:
		if not e.track is CineEventTrack or not is_on(e) or not conditions_pass(e, ctx):
			continue
		var target: Object = ctx.track_target(e.track, e.binding)
		var sc: Scope = e.scope
		if sc == null:
			for p in e.track.skip_items(from, to, ctx):
				pending.append([p[0], p[1], target, pending.size()])
			continue
		for step in _scope_steps(sc, to, from, cache):
			for p in e.track.skip_items(_step_from(step), step[1], ctx):
				pending.append([_step_to_root(sc, step, p[0]), p[1], target, pending.size()])
	# At the same time (the end of a pass and the start of the next one) in the order found.
	pending.sort_custom(func(x, y):
		if absf(x[0] - y[0]) > 1e-7:
			return x[0] > y[0] if back else x[0] < y[0]
		return x[3] < y[3])
	return pending
