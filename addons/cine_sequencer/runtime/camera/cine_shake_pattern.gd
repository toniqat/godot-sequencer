@tool
class_name CineShakePattern
extends CineNoiseProfile
## A shake with a start and an end (DESIGN_CAMERA 5.2): noise layers under an envelope (blend in,
## blend out, decay). Shake track sections and impulses play one. Its haptic_weak / haptic_strong
## say how hard the pad motors run at full envelope when a Shake section links haptics.
## Built-in presets: CineShakePattern.shake_preset("impact_heavy").

## Seconds. 0: the length of the section that plays it (impulses use DEFAULT_IMPULSE_LENGTH).
@export_range(0.0, 30.0, 0.01, "or_greater", "suffix:s") var duration := 0.5
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:s") var blend_in := 0.0
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:s") var blend_out := 0.1
## Fade over the length: envelope *= (1 - t / length) ^ decay. 0: no decay.
@export_range(0.0, 8.0, 0.01) var decay := 1.0
@export_group("Haptics")
## Pad motors (0..1) at full envelope, for Shake sections with haptic > 0 and for impulses.
@export_range(0.0, 1.0, 0.01) var haptic_weak := 0.3
@export_range(0.0, 1.0, 0.01) var haptic_strong := 0.6

const SHAKE_PRESETS := ["impact_light", "impact_heavy", "explosion", "rumble", "earthquake"]
const DEFAULT_IMPULSE_LENGTH := 0.5

static var _shake_cache: Dictionary = {}


## Length of the shake when played over a span of `span` seconds.
func length_for(span: float) -> float:
	return duration if duration > 0.0 else span


## Envelope 0..1 at time t of a shake lasting `length` seconds.
func envelope(t: float, length: float) -> float:
	if t < 0.0 or t > length or length <= 0.0:
		return 0.0
	var w := 1.0
	if blend_in > 0.0:
		w *= smoothstep(0.0, blend_in, t)
	if blend_out > 0.0:
		w *= smoothstep(0.0, blend_out, length - t)
	if decay > 0.0:
		w *= pow(1.0 - t / length, decay)
	return w


## Offset at t of a shake lasting `length` seconds, envelope included.
func sample_shake(t: float, length: float, seed_offset := 0, gain := 1.0) -> CineShakeOffset:
	var e := envelope(t, length)
	if e <= 0.0:
		return CineShakeOffset.new()
	return sample(t, seed_offset, gain * e)


## A built-in pattern by name (shared instance: duplicate() before editing). null when unknown.
static func shake_preset(preset_name: String) -> CineShakePattern:
	if preset_name == "":
		return null
	if _shake_cache.has(preset_name):
		return _shake_cache[preset_name]
	var p := _build_shake(preset_name)
	if p != null:
		_shake_cache[preset_name] = p
	return p


static func clear_shake_cache() -> void:
	_shake_cache.clear()


## The pattern a section, event item or impulse names: a CineShakePattern resource, or a preset
## name (String / StringName), or null.
static func resolve(v: Variant) -> CineShakePattern:
	if v is CineShakePattern:
		return v
	if v is String or v is StringName:
		return shake_preset(String(v))
	return null


static func _build_shake(preset_name: String) -> CineShakePattern:
	const A := CineShakeLayer.Axis
	var p := CineShakePattern.new()
	match preset_name:
		"impact_light":
			p.duration = 0.25
			p.decay = 2.0
			p.blend_out = 0.05
			p.layers = [CineShakeLayer.make(A.ROT_X, 18.0, 1.5), CineShakeLayer.make(A.ROT_Y, 16.0, 1.0), CineShakeLayer.make(A.POS_Y, 20.0, 0.02)]
			p.haptic_weak = 0.25
			p.haptic_strong = 0.35
		"impact_heavy":
			p.duration = 0.6
			p.decay = 2.0
			p.blend_out = 0.05
			p.layers = [CineShakeLayer.make(A.ROT_X, 14.0, 4.0), CineShakeLayer.make(A.ROT_Y, 12.0, 2.5), CineShakeLayer.make(A.ROT_Z, 10.0, 1.5),
					CineShakeLayer.make(A.POS_Y, 15.0, 0.08), CineShakeLayer.make(A.FOV, 8.0, 1.5)]
			p.haptic_weak = 0.6
			p.haptic_strong = 1.0
		"explosion":
			p.duration = 1.2
			p.decay = 1.5
			p.blend_in = 0.02
			p.blend_out = 0.1
			p.layers = [CineShakeLayer.make(A.ROT_X, 10.0, 6.0), CineShakeLayer.make(A.ROT_Y, 9.0, 4.0), CineShakeLayer.make(A.ROT_Z, 7.0, 3.0),
					CineShakeLayer.make(A.POS_X, 12.0, 0.1), CineShakeLayer.make(A.POS_Y, 11.0, 0.15)]
			p.haptic_weak = 0.8
			p.haptic_strong = 1.0
		"rumble":
			p.duration = 0.0
			p.decay = 0.0
			p.blend_in = 0.3
			p.blend_out = 0.3
			p.layers = [CineShakeLayer.make(A.ROT_X, 9.0, 0.8), CineShakeLayer.make(A.ROT_Y, 11.0, 0.6), CineShakeLayer.make(A.POS_Y, 14.0, 0.015)]
			p.haptic_weak = 0.35
			p.haptic_strong = 0.15
		"earthquake":
			p.duration = 0.0
			p.decay = 0.0
			p.blend_in = 0.8
			p.blend_out = 1.0
			p.layers = [CineShakeLayer.make(A.ROT_X, 4.0, 2.0), CineShakeLayer.make(A.ROT_X, 13.0, 0.8), CineShakeLayer.make(A.ROT_Z, 3.0, 1.5),
					CineShakeLayer.make(A.POS_X, 5.0, 0.06), CineShakeLayer.make(A.POS_Y, 7.0, 0.04)]
			p.haptic_weak = 0.5
			p.haptic_strong = 0.4
		_:
			return null
	return p
