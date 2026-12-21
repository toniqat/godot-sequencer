@tool
class_name CineSubTrack
extends CineTrack
## Master track. Each section plays another CineSequence (DESIGN_RUNTIME 5): the section's local
## time (clip_in + (t - start) * rate) is the child's clock, wrapped by the child's clock length
## when params.loop is on, held at its end otherwise; the child's own Time tracks turn the clock
## into the child's time (CineTimeWarp, the identity without them). The evaluator flattens the child's tracks into
## the parent's evaluation (CineEvaluator scopes): they evaluate in their own order at the child
## time, with their own captured state, under origin * params.offset.
##
## Section params:
##   sequence: CineSequence        the child (ignored when takes is not empty)
##   takes: Array[CineSequence]    alternative versions (Shot track takes); take_index picks one
##   take_index: int
##   loop: bool
##   binding_map: {child binding id: parent binding id}  the child binding plays on the parent's
##                                                       binding (no own lookup / spawn)
##   offset: Transform3D           child origin = parent origin * offset
##
## Child bindings that are not mapped get their own targets under a scoped id
## ("<track id>@<section index>/<child id>"); CinePlayer.bind() accepts those ids too.
## A child's Event keys fire by the parent's clock (no misses or repeats at section edges, both
## sides of a loop wrap), its gates and hold_until_done sections stop the parent's time (their
## first pass only when looping). A plain Sub track does not output the child's camera cuts; a Shot
## track (CineShotTrack) does. A sequence that contains itself (directly or deeper) is refused.

func wants_target() -> bool:
	return false


## Child Camera Cut tracks drive the output while a section of this track plays.
func promotes_cuts() -> bool:
	return false


func evaluate(_t: float, _active: Array, _target: Object, _ctx: CineContext) -> void:
	pass   # the child's tracks are evaluated by the evaluator (scopes)


func section_label(section: CineSection) -> String:
	var seq := sequence_of(section)
	var label := "(none)" if seq == null else (seq.resource_path.get_file().get_basename() if seq.resource_path != "" else "sequence")
	var takes: Array = section.params.get("takes", [])
	if takes.size() > 1:
		label += "  t%02d" % (int(section.params.get("take_index", 0)) + 1)
	return label


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "sequence", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "CineSequence"},
		{"name": "loop", "type": TYPE_BOOL},
		{"name": "binding_map", "type": TYPE_DICTIONARY},
		{"name": "offset", "type": TYPE_TRANSFORM3D},
	]


## The child sequence a section plays: the current take, else params.sequence.
static func sequence_of(section: CineSection) -> CineSequence:
	if section == null:
		return null
	var takes: Array = section.params.get("takes", [])
	if not takes.is_empty():
		var i := clampi(int(section.params.get("take_index", 0)), 0, takes.size() - 1)
		return takes[i] as CineSequence
	return section.params.get("sequence") as CineSequence


## Child time for the section local time lt, the child's clock (loop wraps, otherwise held in
## [0, length]).
static func child_time(section: CineSection, child: CineSequence, lt: float) -> float:
	var w := child.time_warp()
	return w.time_of(child_clock(section, child, lt, w))


## The child's clock for the section local time lt (wrapped by the clock length when looping,
## otherwise held in [0, clock length]).
static func child_clock(section: CineSection, child: CineSequence, lt: float, w: CineTimeWarp = null) -> float:
	if w == null:
		w = child.time_warp()
	var span := w.clock_length()
	if section.params.get("loop", false) and span > 1e-6:
		return fposmod(lt, span)
	return clampf(lt, 0.0, span)


## Parent times in (section.start, section.end] where the child reaches its end (every pass when
## looping, at most max_count), for the timeline. Empty for a rate of 0 or less.
static func child_ends(section: CineSection, child: CineSequence, max_count := 64) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if child == null or section.rate <= 1e-9:
		return out
	var span := child.time_warp().clock_length()
	if span <= 1e-6:
		return out
	var c0 := section.local_time(section.start)
	var c1 := section.local_time(section.end)
	var k := 1.0
	if section.params.get("loop", false):
		k = maxf(1.0, floorf(c0 / span) + 1.0)
	elif c0 >= span:
		return out
	while k * span <= c1 + 1e-6 and out.size() < max_count:
		out.append(section.start + (k * span - section.clip_in) / section.rate)
		if not section.params.get("loop", false):
			break
		k += 1.0
	return out


## True when seq plays itself through Sub / Shot sections (directly or deeper).
static func has_cycle(seq: CineSequence, stack: Array = []) -> bool:
	if seq == null:
		return false
	if stack.has(seq):
		return true
	stack.append(seq)
	for t in seq.master_tracks:
		if t is CineSubTrack:
			for s in t.sections:
				var child := sequence_of(s)
				if child != null and has_cycle(child, stack):
					stack.pop_back()
					return true
	stack.pop_back()
	return false


## True when putting child into a section of parent would make a cycle.
static func would_cycle(parent: CineSequence, child: CineSequence) -> bool:
	if child == null:
		return false
	if child == parent:
		return true
	return has_cycle(child, [parent])
