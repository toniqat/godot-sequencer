@tool
class_name CineNoiseTrack
extends CineTrack
## Handheld noise of one camera (DESIGN_CAMERA 5.1). Put it on a camera binding. Section params:
## profile (a CineNoiseProfile) or preset (a built-in profile name), seed. Channels amplitude and
## frequency are multipliers (default 1). The offset goes to ctx.camera_noise[binding]; the Camera
## Cut track adds it to that camera's value before cut blends, so it shows only while the camera
## is cut to.
##
## Noise is a pure function of section local time. While time holds at a gate it keeps moving on
## ctx.held_time (reset by a seek, so playback past a gate may differ from a seek there).

## Off by default: noise is part of the shot, not a screen shake (CinePlayer.shake_scale).
@export var follows_shake_scale := false


func channels() -> Array:
	return [
		{"name": &"amplitude", "type": CineChannel.ValueType.FLOAT, "default": 1.0, "min": 0.0},
		{"name": &"frequency", "type": CineChannel.ValueType.FLOAT, "default": 1.0, "min": 0.0},
	]


func section_label(section: CineSection) -> String:
	var p: Variant = section.params.get("profile")
	if p is Resource and p.resource_path != "":
		return p.resource_path.get_file().get_basename()
	return str(section.params.get("preset", "Noise"))


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "preset", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION,
				"hint_string": ",".join(CineNoiseProfile.PRESETS)},
		{"name": "profile", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "CineNoiseProfile"},
		{"name": "seed", "type": TYPE_INT},
	]


## The profile a section plays: its profile resource, else its preset.
static func profile_of(section: CineSection) -> CineNoiseProfile:
	var p: Variant = section.params.get("profile")
	if p is CineNoiseProfile:
		return p
	return CineNoiseProfile.preset(str(section.params.get("preset", "")))


func evaluate(_t: float, active: Array, _target: Object, ctx: CineContext) -> void:
	var o := CineShakeOffset.new()
	for a in active:
		var s: CineSection = a.section
		var prof := profile_of(s)
		if prof == null:
			continue
		var amp := _channel(s, &"amplitude", a.local_t)
		var freq := _channel(s, &"frequency", a.local_t)
		var lt: float = a.local_t + ctx.held_time
		o.add(prof.sample(lt * freq, int(s.params.get("seed", 0)), amp * float(a.weight)))
	if follows_shake_scale and ctx.player != null:
		o = o.scaled(float(ctx.player.get("shake_scale")))
	if not o.is_zero():
		ctx.camera_noise[ctx.current_binding] = o


static func _channel(s: CineSection, n: StringName, lt: float) -> float:
	var c: CineChannel = s.channels.get(n)
	return c.sample(lt) if c != null and c.key_count() > 0 else 1.0


func validate(section: CineSection, _ctx: CineContext) -> Array:
	if profile_of(section) == null:
		return [{"level": "warning", "text": "Noise section has no profile or preset"}]
	return []
