@tool
class_name CineHapticTrack
extends CineTrack
## Master track: pad / phone vibration on its own, without a camera shake (heartbeat, footsteps).
## For vibration that follows a shake use the Shake section's haptic param instead.
##
## Section channels weak, strong (0..1): a continuous rumble while the section is active (mixed
## like any channel). Items: one-shot pulses {t, kind} (kind: CineHaptics.KINDS, played by the
## Haptics autoload when present) or {t, weak, strong, ms}.
##
## Output goes through CineHaptics (CinePlayer.haptic_sink, the Haptics autoload, or Input) and is
## scaled by CinePlayer.haptic_scale. Only forward playback vibrates: never a seek, a skip or the
## editor preview.


func channels() -> Array:
	return [
		{"name": &"weak", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0, "max": 1.0},
		{"name": &"strong", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0, "max": 1.0},
	]


func wants_target() -> bool:
	return false


func always_evaluate() -> bool:
	return true


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key == null:
		return []
	return [
		{"name": "kind", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": ",".join(CineHaptics.KINDS)},
		{"name": "weak", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,1,0.01"},
		{"name": "strong", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,1,0.01"},
		{"name": "ms", "type": TYPE_INT, "hint": PROPERTY_HINT_RANGE, "hint_string": "1,2000,1,suffix:ms"},
	]


## The request a pulse item sends.
static func request_of(item: Dictionary) -> Dictionary:
	var kind := str(item.get("kind", ""))
	if kind != "":
		return {"kind": StringName(kind)}
	return {"weak": float(item.get("weak", 0.0)), "strong": float(item.get("strong", 0.5)),
			"ms": int(item.get("ms", 100))}


func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void:
	rumble(active, ctx)
	fire_keys(t, target, ctx)


## The level of the active sections.
func rumble(active: Array, ctx: CineContext) -> void:
	if has_channel(active, &"weak"):
		ctx.haptic_weak += clampf(mix(active, &"weak", 0.0), 0.0, 1.0)
	if has_channel(active, &"strong"):
		ctx.haptic_strong += clampf(mix(active, &"strong", 0.0), 0.0, 1.0)


## The pulses between ctx.prev_time and t. In a subsequence the evaluator calls it once for every piece of
## the child's time a step passed.
func fire_keys(t: float, _target: Object, ctx: CineContext) -> void:
	if ctx.mode != CineContext.Mode.PLAY or ctx.in_editor or t <= ctx.prev_time:
		return
	var fired: Array = []
	for s in live_sections(ctx):
		for item in s.items:
			var st := CineEventTrack.item_time(s, item)
			if not is_nan(st) and ctx.prev_time < st and st <= t:
				fired.append([st, item])
	fired.sort_custom(func(a, b): return a[0] < b[0])
	for f in fired:
		CineHaptics.send(ctx.player, request_of(f[1]))
