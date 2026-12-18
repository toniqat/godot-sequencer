@tool
extends CineTrackHandler
## Project track "Animation" (formerly "Pose"): named poses on a character (target: the character
## rig from the "character" adapter).
##
## A clip is a section with the param `pose`. Its ease in / out is its blend: the editor sets it
## by dragging the top corners of the clip. Clips layer: the lower sub tracks (section rows)
## first, the top one last, so the top sub track wins where clips overlap; in one sub track the
## clip that starts later is on top. A clip blends in over what is under it (an earlier clip, a
## lower sub track, the pose captured when playback started), so a chain of poses on one sub
## track is: each clip lasts until the blend of the next one is over (make_clips).
##
## Sections with item keys are the former format and still play: {t: local seconds, value: pose
## name, blend: seconds (default 0.2), ease: preset name (default "smooth")}. Each key blends from
## the pose the character has at the key time to its own pose, computed from the keys before it.
## The editor turns such a section into clips with "Convert keys to clips" (to_clips).
##
## Where no clip is active nothing is written (the game may pose the character meanwhile). After
## a seek the captured pose is put back first, so scrubbing into a gap does not leave the pose of
## where the playhead came from.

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
	for a in layered(active):
		result = Rig.blend(result, pose_of(a.section, a.local_t, base), a.weight)
	target.set_pose(result)


## Active sections bottom to top: lower sub tracks first, the top one (row 0) last; in one sub
## track by start time.
static func layered(active: Array) -> Array:
	var out := active.duplicate()
	out.sort_custom(func(a, b):
		if a.section.row != b.section.row:
			return a.section.row > b.section.row
		return a.section.start < b.section.start)
	return out


## Pose of one section at local time lt: the clip's pose, or for a section of keys the pose its
## keys give starting from base.
static func pose_of(s: CineSection, lt: float, base: Dictionary) -> Dictionary:
	if not s.items.is_empty():
		return pose_in_section(s, lt, base)
	return Rig.pose(str(s.params.get("pose", "")))


## Pose of a section of keys at local time lt, starting from base.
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


## Clips for a chain of poses on one sub track. keys: [{t: sequence seconds, value: pose name,
## blend: seconds, ease: preset name}] in time order. Each clip blends in over the one before it,
## which lasts until that blend is over; the last clip ends at `end`.
static func make_clips(keys: Array, end: float, row := 0) -> Array:
	var out: Array = []
	for i in keys.size():
		var k: Dictionary = keys[i]
		var t: float = k.get("t", 0.0)
		var clip_end := end
		if i + 1 < keys.size():
			var next: Dictionary = keys[i + 1]
			clip_end = minf(end, float(next.get("t", 0.0)) + float(next.get("blend", DEFAULT_BLEND)))
		var s := CineSection.make(t, maxf(clip_end, t))
		s.row = row
		s.params["pose"] = str(k.get("value", ""))
		s.ease_in = minf(float(k.get("blend", DEFAULT_BLEND)), s.length())
		s.ease_in_curve = str(k.get("ease", DEFAULT_EASE))
		out.append(s)
	return out


## "Convert keys to clips": one clip per key of a section of keys, on the section's sub track.
func to_clips(_track: CineTrack, section: CineSection) -> Array:
	var keys: Array = []
	for item in section.items:
		var k: Dictionary = item.duplicate()
		k["t"] = section.start + (float(item.get("t", 0.0)) - section.clip_in) / section.rate
		if float(k.t) <= section.end:
			keys.append(k)
	var clips := make_clips(keys, section.end, section.row)
	if not clips.is_empty():
		clips.back().hold_until_done = section.hold_until_done
		clips.back().hold_gate = section.hold_gate
	return clips


func capture(_track: CineTrack, target: Object, _ctx: CineContext) -> Variant:
	if target == null or not target.has_method("get_pose"):
		return null
	return target.get_pose()


func restore(_track: CineTrack, target: Object, state: Variant, _ctx: CineContext) -> void:
	if target != null and state is Dictionary and target.has_method("set_pose"):
		target.set_pose(state)


## After a jump the pose starts again from the captured one: the clips at the new time are then
## evaluated on top, and a gap shows the captured pose.
func seeked(track: CineTrack, target: Object, ctx: CineContext) -> void:
	restore(track, target, ctx.pre.get(track.id), ctx)


func section_label(_track: CineTrack, section: CineSection) -> String:
	if section.items.is_empty():
		return str(section.params.get("pose", ""))
	var names: PackedStringArray = []
	for item in section.items:
		names.append(str(item.get("value", "?")))
	return " > ".join(names)


## A clip has its pose (the blend is the section's ease in / out). The keys of a section of keys
## have a pose, a blend and an ease each. A new key is a clip, so both lists are the same then.
func key_properties(_track: CineTrack, section: CineSection, key: Variant) -> Array:
	var poses := ",".join(Rig.pose_names())
	if key != null and section != null and not section.items.is_empty():
		return [
			{"name": "value", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": poses},
			{"name": "blend", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,3,0.01"},
			{"name": "ease", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM,
					"hint_string": ",".join(CineRegistry.ease_names())},
		]
	if section != null and not section.items.is_empty():
		return []   # a section of keys has no pose of its own
	return [{"name": "pose", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": poses}]


func validate(_track: CineTrack, section: CineSection, _ctx: CineContext) -> Array:
	var out: Array = []
	if section.items.is_empty():
		var n := str(section.params.get("pose", ""))
		if not Rig.has_pose(n):
			out.append({"level": "error", "text": "Unknown pose '%s'" % n})
		for e in [section.ease_in_curve, section.ease_out_curve]:
			if not CineRegistry.has_ease(e):
				out.append({"level": "error", "text": "Unknown ease '%s'" % e})
	for item in section.items:
		var n := str(item.get("value", ""))
		if not Rig.has_pose(n):
			out.append({"level": "error", "text": "Unknown pose '%s'" % n})
		var e := str(item.get("ease", DEFAULT_EASE))
		if not CineRegistry.has_ease(e):
			out.append({"level": "error", "text": "Unknown ease '%s'" % e})
	return out
