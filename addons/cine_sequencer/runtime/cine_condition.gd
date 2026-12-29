@tool
class_name CineCondition
extends RefCounted
## Conditions on tracks, sections and track rows (DESIGN_RUNTIME 4.9, UE 5.5 Conditions). Time
## does not branch: a condition turns its track / section / row on or off, and branches are made
## by overlapping the sections of each case at the same time.
##
## A condition is a Dictionary (saved in the sequence):
##   {"all": [{"flag": StringName, "invert": bool}, ...], "every_frame": bool}
## It holds when every flag holds (a flag with invert holds when it is false). An empty
## Dictionary (or an empty "all") always holds. The flags come from the player (CinePlayer.flags,
## or CinePlayer.flag_fn when set); with every_frame false a flag is read once per playback (the
## first time a condition asks for it) and that value is kept until the session ends or
## CinePlayer.refresh_conditions().
##
## Text form for the editor: "a, !b" (comma separated, "!" inverts).


static func make(text: String, every_frame := false) -> Dictionary:
	var all := parse(text)
	if all.is_empty():
		return {}
	return {"all": all, "every_frame": every_frame}


## "a, !b" -> [{flag: &"a", invert: false}, {flag: &"b", invert: true}]
static func parse(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var p := part.strip_edges()
		var inv := false
		while p.begins_with("!"):
			inv = not inv
			p = p.substr(1).strip_edges()
		if p != "":
			out.append({"flag": StringName(p), "invert": inv})
	return out


static func to_text(cond: Dictionary) -> String:
	var parts: PackedStringArray = []
	for f in cond.get("all", []):
		parts.append(("!" if f.get("invert", false) else "") + String(f.get("flag", "")))
	return ", ".join(parts)


static func is_empty(cond: Dictionary) -> bool:
	return cond.is_empty() or (cond.get("all", []) as Array).is_empty()


## True when the condition holds in this playback (always without a context: the evaluator gives
## one, tools reading a sequence without playing it do not filter).
static func passes(cond: Dictionary, ctx: CineContext) -> bool:
	if ctx == null or is_empty(cond):
		return true
	return _all_hold(cond, ctx, cond.get("every_frame", false))


## True when a gate's pass_condition lets time pass: there is one and it holds now (the flags are always
## read live, or a flag set during the wait could not release it).
static func gate_passes(cond: Dictionary, ctx: CineContext) -> bool:
	return ctx != null and not is_empty(cond) and _all_hold(cond, ctx, true)


static func _all_hold(cond: Dictionary, ctx: CineContext, live: bool) -> bool:
	for f in cond.get("all", []):
		var v := ctx.flag(StringName(f.get("flag", &"")), live)
		if v == bool(f.get("invert", false)):
			return false
	return true


## True when the condition holds for flags read through read(flag: StringName) -> bool (no
## playback: the editor's preview flags).
static func holds(cond: Dictionary, read: Callable) -> bool:
	for f in cond.get("all", []):
		if bool(read.call(StringName(f.get("flag", &"")))) == bool(f.get("invert", false)):
			return false
	return true


## True when the section plays under its own condition and its row's (CineTrack.row_conditions).
static func section_passes(track: CineTrack, s: CineSection, ctx: CineContext) -> bool:
	if ctx == null or s == null:
		return true
	if not passes(s.condition, ctx):
		return false
	return track == null or track.row_conditions.is_empty() or passes(row_condition(track, s.row), ctx)


## The condition of a track row ({} when none). Keys are ints (as saved).
static func row_condition(track: CineTrack, row: int) -> Dictionary:
	var c: Variant = track.row_conditions.get(row, track.row_conditions.get(str(row)))
	return c if c is Dictionary else {}


## True when the track or one of its sections or rows has a condition.
static func track_has_any(track: CineTrack) -> bool:
	if not is_empty(track.condition) or not track.row_conditions.is_empty():
		return true
	for s in track.sections:
		if s != null and not is_empty(s.condition):
			return true
	return false


## Every flag name a sequence's conditions and gates read (its children through Sub / Shot sections too),
## sorted. The editor lists them to toggle in the preview.
static func flags_of(seq: CineSequence, stack: Array = []) -> PackedStringArray:
	var names := {}
	_collect(seq, names, stack)
	var out := PackedStringArray(names.keys())
	out.sort()
	return out


static func _collect(seq: CineSequence, names: Dictionary, stack: Array) -> void:
	if seq == null or stack.has(seq):
		return
	stack.append(seq)
	for m in seq.markers:
		if m != null and m.is_gate():
			_names(m.pass_condition, names)
	var tracks: Array = seq.master_tracks.duplicate()
	for b in seq.all_bindings():
		tracks.append_array(b.tracks)
	for t in tracks:
		if t == null:
			continue
		_names(t.condition, names)
		for r in t.row_conditions:
			_names(t.row_conditions[r], names)
		for s in t.sections:
			if s == null:
				continue
			_names(s.condition, names)
			if t is CineSubTrack:
				_collect(CineSubTrack.sequence_of(s), names, stack)
	stack.pop_back()


static func _names(cond: Variant, names: Dictionary) -> void:
	if not cond is Dictionary:
		return
	for f in cond.get("all", []):
		var n := String(f.get("flag", ""))
		if n != "":
			names[n] = true
