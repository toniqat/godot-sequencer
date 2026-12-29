@tool
class_name CineEventTrack
extends CineTrack
## Trigger keys (section items) and Repeater sections (DESIGN_RUNTIME 4.5).
##
## Trigger item: {t: local seconds, name: StringName, method: String, args: Array,
##   on_scrub: bool, on_skip: bool, editor: bool, reverse: bool,
##   impulse: preset name or CineShakePattern, strength: float, radius: float}
## With method set, the method is called on the bound object (or its adapter). Otherwise the
## player emits event(name, args). With impulse set, CineImpulse.emit() fires at the bound node
## (master track: the camera); the item may have no name and no method then.
## Repeater section: params {repeater: true, name, method, args, editor}. Fires every played frame
## while active, with local_t and dt appended to args.


func always_evaluate() -> bool:
	return true


func wants_target() -> bool:
	return false


func section_label(section: CineSection) -> String:
	if section.params.get("repeater", false):
		return "Repeat " + str(section.params.get("name", section.params.get("method", "")))
	return ""


## Editor inspector fields: a trigger key's fields, or a repeater section's params (key == null).
func key_properties(section: CineSection, key: Variant) -> Array:
	var common := [
		{"name": "name", "type": TYPE_STRING_NAME},
		{"name": "method", "type": TYPE_STRING},
		{"name": "args", "type": TYPE_ARRAY},
		{"name": "editor", "type": TYPE_BOOL},
	]
	if key == null:
		if section != null and section.params.get("repeater", false):
			return [{"name": "repeater", "type": TYPE_BOOL}] + common
		return [{"name": "repeater", "type": TYPE_BOOL}]
	return common + [
		{"name": "on_scrub", "type": TYPE_BOOL},
		{"name": "on_skip", "type": TYPE_BOOL},
		{"name": "reverse", "type": TYPE_BOOL},
		{"name": "impulse", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION,
				"hint_string": ",".join(CineShakePattern.SHAKE_PRESETS)},
		{"name": "strength", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,4,0.01,or_greater"},
		{"name": "radius", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,200,0.1,or_greater,suffix:m"},
	]


## Sequence time of an item key (NAN when outside its section).
static func item_time(s: CineSection, item: Dictionary) -> float:
	var lt: float = item.get("t", 0.0)
	var r := s.rate if absf(s.rate) > 1e-9 else 1.0
	var st := s.start + (lt - s.clip_in) / r
	if st < s.start - 1e-6 or st > s.end + 1e-6:
		return NAN
	return st


func evaluate(t: float, _active: Array, target: Object, ctx: CineContext) -> void:
	if not enabled:
		return
	fire_repeaters(t, target, ctx)
	fire_keys(t, target, ctx)


## The Repeater sections at t (played frames only).
func fire_repeaters(t: float, target: Object, ctx: CineContext) -> void:
	if ctx.mode != CineContext.Mode.PLAY:
		return
	for s in live_sections(ctx):
		if s.params.get("repeater", false) and t >= s.start and t <= s.end:
			ctx.fire(s.params, target, [s.local_time(t), ctx.dt])


## The trigger keys between ctx.prev_time and t. In a subsequence the evaluator calls it once for every
## piece of the child's time a step passed.
func fire_keys(t: float, target: Object, ctx: CineContext) -> void:
	var prev := ctx.prev_time
	var fired: Array = []
	for s in live_sections(ctx):
		if s.params.get("repeater", false):
			continue
		for item in s.items:
			var st := item_time(s, item)
			if is_nan(st):
				continue
			var hit := false
			match ctx.mode:
				CineContext.Mode.PLAY:
					if t >= prev:
						hit = prev < st and st <= t
					else:
						hit = item.get("reverse", false) and t <= st and st < prev
				CineContext.Mode.SEEK:
					if item.get("on_scrub", false):
						hit = (prev < st and st <= t) or (t <= st and st < prev)
			if hit:
				fired.append([st, item])
	# In the order time passes them.
	if t < prev:
		fired.sort_custom(func(a, b): return a[0] > b[0])
	else:
		fired.sort_custom(func(a, b): return a[0] < b[0])
	for f in fired:
		ctx.fire(f[1], target)


## Items with on_skip in (from, to], as [[time, item], ...] sorted by time. In reverse (to < from): the ones
## in [to, from) that also have the reverse flag, latest first.
func skip_items(from: float, to: float, ctx: CineContext = null) -> Array:
	var out: Array = []
	var back := to < from
	for s in live_sections(ctx):
		if s.params.get("repeater", false):
			continue
		for item in s.items:
			if not item.get("on_skip", false):
				continue
			var st := item_time(s, item)
			if is_nan(st):
				continue
			if back and item.get("reverse", false) and st >= to and st < from:
				out.append([st, item])
			elif not back and st > from and st <= to:
				out.append([st, item])
	out.sort_custom(func(a, b): return a[0] > b[0] if back else a[0] < b[0])
	return out
