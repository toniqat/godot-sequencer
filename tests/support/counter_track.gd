@tool
extends CineTrackHandler
## Test "project" track handler: writes the value of the last item at or before local_t to the
## adapter's `pose` and counts seeked() calls. Registered by test_extension.gd.


func evaluate(_track: CineTrack, _t: float, active: Array, target: Object, _ctx: CineContext) -> void:
	var a: Dictionary = active[0]
	var v: Variant = null
	for item in a.section.items:
		if float(item.t) <= a.local_t:
			v = item.value
	target.pose = v


func seeked(_track: CineTrack, target: Object, _ctx: CineContext) -> void:
	if target != null:
		target.seeks += 1


func section_label(_track: CineTrack, section: CineSection) -> String:
	return "%d poses" % section.items.size()
