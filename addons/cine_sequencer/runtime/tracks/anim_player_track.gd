@tool
class_name CineAnimPlayerTrack
extends CineTrack
## Plays an AnimationPlayer's animations (RUNTIME 3.5, stage 8): a section = one animation
## (param `animation`), its local time = the position in it (clip_in, rate as usual; a looping
## animation wraps, another one holds its last frame). Evaluated with seek(position, true), so seek
## equals play and scrubbing works in the editor. Where sections overlap, the one with the larger
## ease weight wins (an AnimationPlayer shows one animation at a time; blend with an AnimationTree
## and a Property track on its parameters instead).
##
## Target: the bound node when it is an AnimationPlayer, else its first AnimationPlayer child.
## During the session the player's own processing is switched to manual (the sequence drives it);
## the end of the session puts its mode back, and with completion RESTORE also the animation and
## position it had.


func wants_adapter() -> bool:
	return false


static func player_of(target: Object) -> AnimationPlayer:
	if target is AnimationPlayer:
		return target
	if target is Node and is_instance_valid(target):
		for c in (target as Node).get_children():
			if c is AnimationPlayer:
				return c
	return null


func section_label(section: CineSection) -> String:
	var n := str(section.params.get("animation", ""))
	return n if n != "" else "Animation"


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [{"name": "animation", "type": TYPE_STRING_NAME}]


func validate(section: CineSection, _ctx: CineContext) -> Array:
	if str(section.params.get("animation", "")) == "":
		return [{"level": "warning", "text": "AnimationPlayer section has no animation name"}]
	return []


func capture(target: Object, _ctx: CineContext) -> Variant:
	var ap := player_of(target)
	if ap == null:
		return null
	return {
		"mode": ap.callback_mode_process,
		"animation": ap.current_animation if ap.is_playing() or ap.current_animation != "" else &"",
		"position": ap.current_animation_position if ap.current_animation != "" else 0.0,
		"playing": ap.is_playing(),
	}


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	var ap := player_of(target)
	if ap == null or not state is Dictionary:
		return
	ap.callback_mode_process = state.mode
	var anim := StringName(str(state.animation))
	if anim != &"" and ap.has_animation(anim):
		ap.play(anim)
		ap.seek(float(state.position), true)
		if not state.playing:
			ap.pause()
	else:
		ap.stop()


## The position in an animation for a section local time: wrapped when it loops, else held.
static func position_in(anim: Animation, local_t: float) -> float:
	var length := anim.length
	if length <= 0.0:
		return 0.0
	if anim.loop_mode != Animation.LOOP_NONE:
		return fposmod(local_t, length)
	return clampf(local_t, 0.0, length)


func evaluate(_t: float, active: Array, target: Object, _ctx: CineContext) -> void:
	var ap := player_of(target)
	if ap == null:
		return
	var best: Dictionary = {}
	for a in active:
		if best.is_empty() or float(a.weight) > float(best.weight) + 1e-6:
			best = a
	if best.is_empty():
		return
	var name := StringName(str(best.section.params.get("animation", "")))
	if name == &"" or not ap.has_animation(name):
		return
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if ap.current_animation != name:
		ap.play(name)
	ap.seek(position_in(ap.get_animation(name), float(best.local_t)), true)


func ended(target: Object, ctx: CineContext) -> void:
	# The sequence no longer drives it: its own processing comes back (RESTORE also puts back the
	# animation it had, in restore()).
	var ap := player_of(target)
	var st: Variant = ctx.pre.get(id)
	if ap != null and st is Dictionary:
		if completion == Completion.KEEP and ap.is_playing():
			ap.pause()   # keep the last pose shown (it would play on by itself otherwise)
		ap.callback_mode_process = st.mode
