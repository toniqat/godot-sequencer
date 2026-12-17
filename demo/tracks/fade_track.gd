@tool
extends CineTrackHandler
## Project track "Fade": one channel "alpha" (0 clear .. 1 covered) written to a property of the
## bound node, by default "color:a" of a full screen ColorRect. Track setting "property" changes
## the path (for example "modulate:a").

const DEFAULT_PROPERTY := "color:a"


func _path(track: CineTrack) -> NodePath:
	return NodePath(str(track.settings.get("property", DEFAULT_PROPERTY)))


func evaluate(track: CineTrack, _t: float, active: Array, target: Object, ctx: CineContext) -> void:
	if target == null:
		return
	var base: Variant = ctx.pre.get(track.id)
	var b: float = base if base is float else float(target.get_indexed(_path(track)))
	target.set_indexed(_path(track), clampf(track.mix(active, &"alpha", b), 0.0, 1.0))


func capture(track: CineTrack, target: Object, _ctx: CineContext) -> Variant:
	if target == null:
		return null
	return float(target.get_indexed(_path(track)))


func restore(track: CineTrack, target: Object, state: Variant, _ctx: CineContext) -> void:
	if target != null and state is float:
		target.set_indexed(_path(track), state)


func channels(_track: CineTrack) -> Array:
	return [{"name": &"alpha", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0, "max": 1.0}]


func section_label(_track: CineTrack, _section: CineSection) -> String:
	return "Fade"
