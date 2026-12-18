@tool
extends CineTrackHandler
## Project track "Pose": named poses on a character (target: the character rig from the
## "character" adapter).
##
## Section items: {t: local seconds, value: pose name, blend: seconds (default 0.2), ease: preset
## name (default "smooth")}. Each key blends from the pose the character has at the key time to
## its own pose. A key that starts before the previous blend has finished starts from the half
## blended pose, as a tween started from the current pose would. Evaluation stays a pure function
## of time: the pose at a key time is computed from the keys before it, not remembered.
##
## Overlapping sections (rows) blend on top of each other by their section weight. The base pose
## is the one captured when playback started.

const Rig := preload("res://demo/character/character_rig.gd")
const DEFAULT_BLEND := 0.2
const DEFAULT_EASE := "smooth"


func evaluate(track: CineTrack, _t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if target == null or not target.has_method("set_pose"):
		return
	var base: Variant = ctx.pre.get(track.id)
	if not base is Dictionary:
		base = target.get_pose()
	var result: Dictionary = base
	for a in active:
		var p := pose_in_section(a.section, a.local_t, base)
		result = Rig.blend(result, p, a.weight)
	target.set_pose(result)


## Pose of one section at local time lt, starting from base.
static func pose_in_section(s: CineSection, lt: float, base: Dictionary) -> Dictionary:
	var keys: Array = s.items
	var k := -1
	for i in keys.size():
		if float(keys[i].get("t", 0.0)) <= lt:
			k = i
	if k < 0:
		return base
	# Pose at each key time, from the keys before it.
	var state := base
	for i in k:
		state = Rig.blend(state, Rig.pose(str(keys[i].get("value", ""))), key_weight(keys[i], float(keys[i + 1].t)))
	return Rig.blend(state, Rig.pose(str(keys[k].get("value", ""))), key_weight(keys[k], lt))


## Blend weight of a key at local time lt (1 once its blend is over).
static func key_weight(key: Dictionary, lt: float) -> float:
	var blend: float = key.get("blend", DEFAULT_BLEND)
	var u := (lt - float(key.get("t", 0.0))) / blend if blend > 0.0 else 1.0
	if u >= 1.0:
		return 1.0
	return CineRegistry.apply_ease(str(key.get("ease", DEFAULT_EASE)), maxf(u, 0.0))


func capture(_track: CineTrack, target: Object, _ctx: CineContext) -> Variant:
	if target == null or not target.has_method("get_pose"):
		return null
	return target.get_pose()


func restore(_track: CineTrack, target: Object, state: Variant, _ctx: CineContext) -> void:
	if target != null and state is Dictionary and target.has_method("set_pose"):
		target.set_pose(state)


func section_label(_track: CineTrack, section: CineSection) -> String:
	var names: PackedStringArray = []
	for item in section.items:
		names.append(str(item.get("value", "?")))
	return " > ".join(names)


func key_properties(_track: CineTrack, _section: CineSection, key: Variant) -> Array:
	if key == null:
		return []   # the section itself has no pose parameters
	return [
		{"name": "value", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM,
				"hint_string": ",".join(Rig.pose_names())},
		{"name": "blend", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,3,0.01"},
		{"name": "ease", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM,
				"hint_string": ",".join(CineRegistry.ease_names())},
	]


func validate(_track: CineTrack, section: CineSection, _ctx: CineContext) -> Array:
	var out: Array = []
	for item in section.items:
		var n := str(item.get("value", ""))
		if not Rig.has_pose(n):
			out.append({"level": "error", "text": "Unknown pose '%s'" % n})
		var e := str(item.get("ease", DEFAULT_EASE))
		if not CineRegistry.has_ease(e):
			out.append({"level": "error", "text": "Unknown ease '%s'" % e})
	return out
