@tool
class_name CineTrackHandler
extends RefCounted
## Behaviour of a project track type. A project registers one handler per track type with
## CineRegistry.register_track(handler, info). Sequences store project tracks as plain CineTrack
## data (type name, sections, settings), never a reference to the project's script, so a
## sequence still loads when the handler is missing (the track is kept and skipped).
##
## One handler instance serves every track of its type: keep per-playback state in ctx, not here.
## Every method receives the track (its sections, settings and helpers such as track.mix()).


func evaluate(_track: CineTrack, _t: float, _active: Array, _target: Object, _ctx: CineContext) -> void:
	pass


func capture(_track: CineTrack, _target: Object, _ctx: CineContext) -> Variant:
	return null


func restore(_track: CineTrack, _target: Object, _state: Variant, _ctx: CineContext) -> void:
	pass


func seeked(_track: CineTrack, _target: Object, _ctx: CineContext) -> void:
	pass


func channels(_track: CineTrack) -> Array:
	return []


func section_label(_track: CineTrack, _section: CineSection) -> String:
	return ""


func key_properties(_track: CineTrack, _section: CineSection, _key: Variant) -> Array:
	return []


## Colour of a section at section local time (the editor draws a gradient), or null.
func section_color(_track: CineTrack, _section: CineSection, _local_t: float, _base: Variant) -> Variant:
	return null


## Editor command "Convert keys to clips": the sections that replace a section holding item keys
## (one clip per key), or [] when the track has no such conversion.
func to_clips(_track: CineTrack, _section: CineSection) -> Array:
	return []


func validate(_track: CineTrack, _section: CineSection, _ctx: CineContext) -> Array:
	return []


func bake(_track: CineTrack, _section: CineSection, _ctx: CineContext) -> void:
	pass


func wants_target() -> bool:
	return true


func always_evaluate() -> bool:
	return false
