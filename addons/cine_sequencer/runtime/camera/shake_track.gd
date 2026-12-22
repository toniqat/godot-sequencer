@tool
class_name CineShakeTrack
extends CineTrack
## Authored shakes of one camera (DESIGN_CAMERA 5.2). Put it on a camera binding. Each section plays
## a shake pattern from its start: params pattern (a CineShakePattern) or preset (a built-in pattern name),
## strength, seed, haptic. Channel scale (default 1) is keyable. Overlapping sections add up.
## The offset, scaled by CinePlayer.shake_scale, goes to ctx.camera_shake[binding]; the Camera Cut
## track adds it to that camera's value before cut blends, so it shows only while the camera is cut
## to. On the master (sequences made before the track moved to the cameras) it does nothing.
##
## haptic > 0 links the pad motors to the shake: pattern.haptic_weak / haptic_strong * envelope *
## haptic (not scaled by shake_scale; CinePlayer.haptic_scale applies), as much as the camera shows
## in the cut. A pure function of time.


func channels() -> Array:
	return [{"name": &"scale", "type": CineChannel.ValueType.FLOAT, "default": 1.0, "min": 0.0}]


func section_label(section: CineSection) -> String:
	var p: Variant = section.params.get("pattern")
	var text := ""
	if p is Resource and p.resource_path != "":
		text = p.resource_path.get_file().get_basename()
	else:
		text = str(section.params.get("preset", "Shake"))
	if float(section.params.get("haptic", 0.0)) > 0.0:
		text += " + haptic"
	return text


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		{"name": "preset", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION,
				"hint_string": ",".join(CineShakePattern.SHAKE_PRESETS)},
		{"name": "pattern", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "CineShakePattern"},
		{"name": "strength", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,4,0.01,or_greater"},
		{"name": "seed", "type": TYPE_INT},
		{"name": "haptic", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,1,0.01"},
	]


## The pattern a section plays: its pattern resource, else its preset.
static func pattern_of(section: CineSection) -> CineShakePattern:
	var p: Variant = section.params.get("pattern")
	if p is CineShakePattern:
		return p
	return CineShakePattern.shake_preset(str(section.params.get("preset", "")))


## Camera offset and haptic level at t: {offset: CineShakeOffset, weak: float, strong: float}.
## shake_scale is not applied here.
func sample_at(active: Array) -> Dictionary:
	var o := CineShakeOffset.new()
	var weak := 0.0
	var strong := 0.0
	for a in active:
		var s: CineSection = a.section
		var p := pattern_of(s)
		if p == null:
			continue
		var lt: float = a.local_t
		var env := p.envelope(lt - s.clip_in, p.length_for(s.length() * absf(s.rate)))
		if env <= 0.0:
			continue
		var c: CineChannel = s.channels.get(&"scale")
		var gain := float(a.weight) * float(s.params.get("strength", 1.0))
		if c != null and c.key_count() > 0:
			gain *= c.sample(lt)
		o.add(p.sample(lt, int(s.params.get("seed", 0)), gain * env))
		var h := float(s.params.get("haptic", 0.0))
		if h > 0.0:
			weak += p.haptic_weak * gain * env * h
			strong += p.haptic_strong * gain * env * h
	return {"offset": o, "weak": weak, "strong": strong}


func evaluate(_t: float, active: Array, _target: Object, ctx: CineContext) -> void:
	if ctx.current_binding == &"":
		return
	var r := sample_at(active)
	var scale := float(ctx.player.get("shake_scale")) if ctx.player != null else 1.0
	var o: CineShakeOffset = (r.offset as CineShakeOffset).scaled(maxf(scale, 0.0))
	var haptic := Vector2(r.weak, r.strong)
	var other: Dictionary = ctx.camera_shake.get(ctx.current_binding, {})
	if not other.is_empty():
		# A second Shake track of the camera: they add up.
		o.add(other.offset)
		haptic += other.haptic
	ctx.camera_shake[ctx.current_binding] = {"offset": o, "haptic": haptic}


func validate(section: CineSection, _ctx: CineContext) -> Array:
	if pattern_of(section) == null:
		return [{"level": "warning", "text": "Shake section has no pattern or preset"}]
	return []
