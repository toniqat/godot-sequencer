@tool
class_name CineAnimPlayerTrack
extends CineTrack
## Plays an AnimationPlayer's animations (RUNTIME 3.5, 3.10): a section = one animation (param
## `animation`), its local time = the position in it (clip_in, rate as usual; a looping animation wraps,
## another one holds its last frame). Evaluated by position, so seek equals play and scrubbing works in the
## editor.
##
## Where sections overlap: with `blend` (tracks the editor and CineBuilder make) they mix by their ease
## weights, the lower sub tracks first and in one sub track the earlier section first, each next one over them;
## the lowest one always shows in full. Without it (older files) the one with the larger weight shows alone.
##
## Target: the bound node when it is an AnimationPlayer, else its first AnimationPlayer child.
## During the session the player's own processing is switched to manual (the sequence drives it); the end of the
## session puts its mode back, and with completion RESTORE also the animation, position and pose it had. An
## AnimationPlayer cannot mix by position, so a blending track with overlaps runs on an AnimationTree of its own
## (CineAnimPose.make_tree), without method and audio tracks.

## Overlapping sections mix. Off in files from before it was there.
@export var blend: bool = false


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
	return [{"name": "animation", "type": TYPE_STRING_NAME, "hint": PROPERTY_HINT_ENUM_SUGGESTION,
			"hint_string": "$animations"}]


func validate(section: CineSection, ctx: CineContext) -> Array:
	var n := StringName(str(section.params.get("animation", "")))
	if n == &"":
		return [{"level": "warning", "text": "AnimationPlayer section has no animation name"}]
	var ap := player_of(ctx.target(ctx.current_binding)) if ctx != null else null
	if ap != null and not ap.has_animation(n):
		return [{"level": "warning", "text": "The AnimationPlayer has no animation '%s'" % n}]
	return []


## The animations of the sections that the player has.
func _used(ap: AnimationPlayer) -> Dictionary:
	var names: Array = []
	for s in sections:
		var n := StringName(str(s.params.get("animation", ""))) if s != null else &""
		if n != &"" and not names.has(n):
			names.append(n)
	return CineAnimPose.animations_of(ap, names) if not names.is_empty() else {}


func capture(target: Object, ctx: CineContext) -> Variant:
	var ap := player_of(target)
	if ap == null:
		return null
	var st := {
		"mode": ap.callback_mode_process,
		"animation": ap.current_animation if ap.is_playing() or ap.current_animation != "" else &"",
		"position": ap.current_animation_position if ap.current_animation != "" else 0.0,
		"playing": ap.is_playing(),
	}
	# The editor may put another animation in a section during the session: all of them there.
	var used := CineAnimPose.animations_of(ap) if ctx != null and ctx.in_editor else _used(ap)
	if ap.is_inside_tree() and (blend or completion == Completion.RESTORE or (ctx != null and ctx.in_editor)):
		var pose := CineAnimPose.of(CineAnimPose.root_of(ap), used.values())
		st["pose"] = pose
		st["values"] = pose.read()
	return st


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
	if state.has("pose"):
		(state.pose as CineAnimPose).write(state["values"])   # stop() leaves the pose of the sequence


## The position in an animation for a section local time: wrapped when it loops, else held.
static func position_in(anim: Animation, local_t: float) -> float:
	var length := anim.length
	if length <= 0.0:
		return 0.0
	if anim.loop_mode != Animation.LOOP_NONE:
		return fposmod(local_t, length)
	return clampf(local_t, 0.0, length)


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	var ap := player_of(target)
	if ap == null:
		return
	# Sections with an animation the player does not have do not count.
	active = active.filter(func(a: Dictionary) -> bool:
		var n := StringName(str(a.section.params.get("animation", "")))
		return n != &"" and ap.has_animation(n))
	if active.is_empty():
		return
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if blend and has_overlap() and _evaluate_mixed(ap, active, ctx):
		return
	var best: Dictionary = active[0]
	for a in active:
		if float(a.weight) > float(best.weight) + 1e-6:
			best = a
	var name := StringName(str(best.section.params.get("animation", "")))
	if ap.current_animation != name:
		ap.play(name)
	ap.seek(position_in(ap.get_animation(name), float(best.local_t)), true)


## True when two sections can be active at the same time.
func has_overlap() -> bool:
	var list := sections.filter(func(s): return s != null)
	if list.size() < 2:
		return false
	for s: CineSection in list:
		if s.pre != CineSection.Extrap.NONE or s.post != CineSection.Extrap.NONE:
			return true
	list.sort_custom(func(a, b): return a.start < b.start)
	var end: float = list[0].end
	for i in range(1, list.size()):
		if list[i].start < end - 1e-6:
			return true
		end = maxf(end, list[i].end)
	return false


## Active sections bottom to top: the lower sub tracks (larger rows) first, in one sub track by start time.
static func layered(active: Array) -> Array:
	var out := active.duplicate()
	out.sort_custom(func(a, b):
		if a.section.row != b.section.row:
			return a.section.row > b.section.row
		return a.section.start < b.section.start)
	return out


func _state_key(ctx: CineContext) -> String:
	return "anim|%s|%s" % [id, ctx.current_binding]


## Mixes the active sections on the track's own AnimationTree. False when it cannot be made here.
func _evaluate_mixed(ap: AnimationPlayer, active: Array, ctx: CineContext) -> bool:
	var pre: Variant = ctx.pre.get(id)
	var root := CineAnimPose.root_of(ap)
	if root == null or ctx.player == null or not ctx.player.is_inside_tree() or not pre is Dictionary or not pre.has("pose"):
		return false
	var used := _used(ap)
	var key := _state_key(ctx)
	var st: Dictionary = ctx.track_state.get(key, {})
	if st.is_empty() or not is_instance_valid(st.tree) or st.used != used:
		if not st.is_empty() and is_instance_valid(st.tree):
			st.tree.free()
		var reset: Animation = ap.get_animation(&"RESET") if ap.has_animation(&"RESET") else null
		var all := used.duplicate()
		all[&"RESET"] = (pre.pose as CineAnimPose).reset_animation(reset, pre["values"], used.values())
		var made := CineAnimPose.make_tree(ctx.player, root, all)
		made.deterministic = true   # what no active section animates goes back to its reset value
		made.callback_mode_discrete = ap.callback_mode_discrete
		st = {"tree": made, "used": used, "graphs": {}, "graph": ""}
		ctx.track_state[key] = st
	var tree: AnimationTree = st.tree
	var list := layered(active)
	var names := list.map(func(a): return str(a.section.params.get("animation", "")))
	var graph := "\n".join(PackedStringArray(names))
	if st.graph != graph:
		if not st.graphs.has(graph):
			st.graphs[graph] = _graph(names)
		tree.tree_root = st.graphs[graph]
		st.graph = graph
	tree.active = true
	for i in list.size():
		tree.set("parameters/seek%d/seek_request" % i, position_in(ap.get_animation(names[i]), float(list[i].local_t)))
		if i > 0:
			tree.set("parameters/mix%d/blend_amount" % i, clampf(list[i].weight, 0.0, 1.0))
	tree.advance(0.0)
	return true


## anim0 -> seek0 -> mix1 (with seek1) -> mix2 (with seek2) ... -> output.
static func _graph(names: Array) -> AnimationNodeBlendTree:
	var g := AnimationNodeBlendTree.new()
	var out := ""
	for i in names.size():
		var a := AnimationNodeAnimation.new()
		a.animation = StringName(names[i])
		g.add_node("anim%d" % i, a)
		g.add_node("seek%d" % i, AnimationNodeTimeSeek.new())
		g.connect_node("seek%d" % i, 0, "anim%d" % i)
		if i == 0:
			out = "seek0"
			continue
		g.add_node("mix%d" % i, AnimationNodeBlend2.new())
		g.connect_node("mix%d" % i, 0, out)
		g.connect_node("mix%d" % i, 1, "seek%d" % i)
		out = "mix%d" % i
	g.connect_node("output", 0, out)
	return g


func ended(target: Object, ctx: CineContext) -> void:
	var made: Dictionary = ctx.track_state.get(_state_key(ctx), {})
	if not made.is_empty() and is_instance_valid(made.tree):
		made.tree.active = false
		made.tree.queue_free()
	ctx.track_state.erase(_state_key(ctx))
	# The sequence no longer drives it: its own processing comes back (RESTORE also puts back the
	# animation it had, in restore()).
	var ap := player_of(target)
	var st: Variant = ctx.pre.get(id)
	if ap != null and st is Dictionary:
		if completion == Completion.KEEP and ap.is_playing():
			ap.pause()   # keep the last pose shown (it would play on by itself otherwise)
		ap.callback_mode_process = st.mode
