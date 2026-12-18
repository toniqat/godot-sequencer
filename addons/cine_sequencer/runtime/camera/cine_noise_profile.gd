@tool
class_name CineNoiseProfile
extends Resource
## Continuous camera noise (Cinemachine Noise Profile, DESIGN_CAMERA 5.1): layers of perlin / sine
## waves per axis, summed. Used by the Noise track (handheld) and as the base of CineShakePattern.
## Built-in presets: CineNoiseProfile.preset("handheld_normal").

@export var layers: Array[CineShakeLayer] = []
## Added to the section's seed: two cameras with the same profile shake differently.
@export var seed := 0

const PRESETS := ["handheld_mild", "handheld_normal", "handheld_run", "breathing", "vehicle"]

static var _cache: Dictionary = {}


## Offset at time t (seconds). gain scales every layer.
func sample(t: float, seed_offset := 0, gain := 1.0) -> CineShakeOffset:
	var o := CineShakeOffset.new()
	if gain == 0.0:
		return o
	for i in layers.size():
		var l := layers[i]
		if l == null:
			continue
		o.add_axis(l.axis, l.sample(t, (seed + seed_offset) * 131 + i * 17 + int(l.axis)) * gain)
	return o


## A built-in profile by name (shared instance: do not edit it, duplicate() first). null when
## unknown.
static func preset(preset_name: String) -> CineNoiseProfile:
	if preset_name == "":
		return null
	if _cache.has(preset_name):
		return _cache[preset_name]
	var p := _build(preset_name)
	if p != null:
		_cache[preset_name] = p
	return p


## Forget the cached presets (the registry calls this on clear()).
static func clear_cache() -> void:
	_cache.clear()
	CineShakePattern.clear_shake_cache()


static func _build(preset_name: String) -> CineNoiseProfile:
	const A := CineShakeLayer.Axis
	const W := CineShakeLayer.Wave
	var p := CineNoiseProfile.new()
	match preset_name:
		"handheld_mild":
			p.layers = [CineShakeLayer.make(A.ROT_X, 0.35, 0.25), CineShakeLayer.make(A.ROT_Y, 0.3, 0.2), CineShakeLayer.make(A.ROT_Z, 0.25, 0.12),
					CineShakeLayer.make(A.POS_Y, 0.5, 0.004)]
		"handheld_normal":
			p.layers = [CineShakeLayer.make(A.ROT_X, 0.5, 0.6), CineShakeLayer.make(A.ROT_X, 2.2, 0.15), CineShakeLayer.make(A.ROT_Y, 0.4, 0.5),
					CineShakeLayer.make(A.ROT_Y, 1.9, 0.12), CineShakeLayer.make(A.ROT_Z, 0.35, 0.25), CineShakeLayer.make(A.POS_X, 0.6, 0.008),
					CineShakeLayer.make(A.POS_Y, 0.7, 0.01)]
		"handheld_run":
			p.layers = [CineShakeLayer.make(A.POS_Y, 2.6, 0.035, W.SINE), CineShakeLayer.make(A.ROT_X, 1.2, 1.0), CineShakeLayer.make(A.ROT_X, 5.0, 0.4),
					CineShakeLayer.make(A.ROT_Y, 1.0, 0.8), CineShakeLayer.make(A.ROT_Z, 1.3, 0.6, W.SINE, 0.25)]
		"breathing":
			p.layers = [CineShakeLayer.make(A.POS_Y, 0.25, 0.006, W.SINE), CineShakeLayer.make(A.ROT_X, 0.25, 0.15, W.SINE, 0.25),
					CineShakeLayer.make(A.ROT_Y, 0.15, 0.08)]
		"vehicle":
			p.layers = [CineShakeLayer.make(A.POS_Y, 8.0, 0.01), CineShakeLayer.make(A.ROT_X, 6.0, 0.2), CineShakeLayer.make(A.ROT_Z, 1.2, 0.25),
					CineShakeLayer.make(A.ROT_Y, 0.8, 0.1)]
		_:
			return null
	return p
