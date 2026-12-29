@tool
class_name CineAnimTreeTrack
extends CineTrack
## Runs an AnimationTree (blend tree, state machine) on the sequence's time (RUNTIME 3.9). Its parameters are
## keyed with Property tracks on the same node; this track gives the commands a value cannot say.
##
## Target: the bound AnimationTree, else the bound node's first AnimationTree child.
## Section params: start_state (state of the root state machine the section starts in, "" = its own start),
## preroll_max (seconds, see below).
## Section items: {t, travel: state, machine: path of a nested state machine ("" = the root), oneshot: path of a
## OneShot node, request: "fire" | "abort" | "fade_out"}.
##
## What a tree shows depends on what it went through, so it is run from the section's start in fixed steps (STEP),
## with the parameters their tracks give at each step. The pose of every step is kept and the picture is between
## two of them: a seek, a scrub and reverse give what playing gives, and going back costs nothing. After a jump
## over more than preroll_max only that much before the new time is run (close, not exact).
##
## The steps run on a tree of the track's own with the same root (CineAnimPose.make_tree); the bound tree is not
## advanced. So its playback object says nothing during the sequence, and method and audio tracks do not fire. With
## completion KEEP its state machines start in the last state shown. Root motion is not applied: a Transform or Path
## track moves the character.

const STEP := 1.0 / 30.0
const REQUESTS := {"fire": AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE, "abort": AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT,
		"fade_out": AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT}


## The steps of one section made so far.
class Run:
	extends RefCounted
	var tree: AnimationTree        # the track's own
	var root: AnimationRootNode    # the bound tree's when the run started
	var frames: Array = []         # [[pose values, {playback parameter: state}], ...]
	var base := 0                  # step of frames[0]
	var good := 0                  # from this step on the frames can be shown (a run that began late settles first)
	var names: Array = []          # the parameters a user sets
	var playbacks: Array = []      # the parameters that are playback objects
	var sent := {}                 # parameter -> the value given last
	var mark := 0                  # hash of what the frames were made from (editor)
	var stale := false             # time jumped: look whether it was edited (editor)

	func last() -> int:
		return base + frames.size() - 1

	func clear() -> void:
		if is_instance_valid(tree):
			tree.active = false
			tree.queue_free()
		tree = null
		frames = []
		sent = {}


func wants_adapter() -> bool:
	return false


static func tree_of(target: Object) -> AnimationTree:
	if target is AnimationTree:
		return target
	if target is Node and is_instance_valid(target):
		for c in (target as Node).get_children():
			if c is AnimationTree:
				return c
	return null


func section_label(section: CineSection) -> String:
	var n := str(section.params.get("start_state", ""))
	return n if n != "" else "Animation Tree"


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key == null:
		return [
			{"name": "start_state", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": "$states"},
			{"name": "preroll_max", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE,
					"hint_string": "1,60,0.5,or_greater,suffix:s"},
		]
	return [
		{"name": "travel", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM_SUGGESTION, "hint_string": "$states"},
		{"name": "machine", "type": TYPE_STRING},
		{"name": "oneshot", "type": TYPE_STRING},
		{"name": "request", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": ",".join(REQUESTS.keys())},
	]


func validate(section: CineSection, ctx: CineContext) -> Array:
	var out: Array = []
	var longest := maxf(absf(section.local_time(section.start) - origin_of(section)),
			absf(section.local_time(section.end) - origin_of(section)))
	if longest > preroll_of(section) + 1e-4:
		out.append({"level": "info", "text": "The section runs %.1f s: after a jump only the last %.1f s before it are run (preroll_max)"
				% [longest, preroll_of(section)]})
	var node: Node = ctx.target(ctx.current_binding) if ctx != null else null
	if node == null:
		return out
	var tree := tree_of(node)
	if tree == null or tree.tree_root == null:
		out.append({"level": "warning", "text": "No AnimationTree with a root here"})
		return out
	if not tree.root_motion_track.is_empty():
		out.append({"level": "info", "text": "The root motion of the tree is not applied: move the character with a Transform or Path track"})
	var start := str(section.params.get("start_state", ""))
	if start != "" and not states_of(tree.tree_root).has(start):
		out.append({"level": "warning", "text": "The tree has no state '%s'" % start})
	for item in section.items:
		var to := str(item.get("travel", ""))
		var shot := str(item.get("oneshot", ""))
		if to != "" and not states_of(node_at(tree.tree_root, str(item.get("machine", "")))).has(to):
			out.append({"level": "warning", "text": "The tree has no state '%s'" % to})
		if shot != "" and not node_at(tree.tree_root, shot) is AnimationNodeOneShot:
			out.append({"level": "warning", "text": "The tree has no OneShot node '%s'" % shot})
	return out


# --- the tree's nodes -----------------------------------------------------------------------------------

## The node at a path of names ("Move/Jump") under a blend tree or state machine, root itself for "".
static func node_at(root: AnimationNode, path: String) -> AnimationNode:
	var node := root
	for n in path.split("/", false):
		var next: Variant = null
		if node is AnimationNodeStateMachine and (node as AnimationNodeStateMachine).has_node(n):
			next = (node as AnimationNodeStateMachine).get_node(n)
		elif node is AnimationNodeBlendTree and (node as AnimationNodeBlendTree).has_node(n):
			next = (node as AnimationNodeBlendTree).get_node(n)
		if next == null:
			return null
		node = next
	return node


## The state names of a state machine (none for another node).
static func states_of(node: AnimationNode) -> PackedStringArray:
	var out: PackedStringArray = []
	if node is AnimationNodeStateMachine:
		for p in node.get_property_list():
			var n := String(p.name)
			if n.begins_with("states/") and n.ends_with("/node"):
				var state := n.trim_prefix("states/").trim_suffix("/node")
				if state != "Start" and state != "End":
					out.append(state)
	return out


static func _playback_param(machine: String) -> String:
	return "parameters/" + (machine + "/" if machine != "" else "") + "playback"


## Names of the parameters a user sets (not the nodes' own state).
static func _parameters(tree: AnimationTree) -> Array:
	var out: Array = []
	for p in tree.get_property_list():
		if String(p.name).begins_with("parameters/") and p.type != TYPE_OBJECT \
				and p.usage & (PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_STORAGE) and not p.usage & PROPERTY_USAGE_READ_ONLY:
			out.append(String(p.name))
	return out


static func _playbacks(tree: AnimationTree) -> Array:
	var out: Array = []
	for p in tree.get_property_list():
		if String(p.name).begins_with("parameters/") and p.type == TYPE_OBJECT \
				and tree.get(p.name) is AnimationNodeStateMachinePlayback:
			out.append(String(p.name))
	return out


static func _read_parameters(tree: AnimationTree, names: Array) -> Dictionary:
	var out := {}
	for n in names:
		out[n] = tree.get(n)
	return out


static func _write_parameters(tree: AnimationTree, values: Dictionary) -> void:
	for n in values:
		tree.set(n, values[n])


# --- session ----------------------------------------------------------------------------------------------

func capture(target: Object, _ctx: CineContext) -> Variant:
	var tree := tree_of(target)
	if tree == null or not tree.is_inside_tree():
		return null
	var pose := CineAnimPose.of(CineAnimPose.root_of(tree), CineAnimPose.animations_of(tree).values())
	return {"mode": tree.callback_mode_process, "params": _read_parameters(tree, _parameters(tree)), "pose": pose, "values": pose.read()}


func restore(target: Object, state: Variant, _ctx: CineContext) -> void:
	var tree := tree_of(target)
	if tree == null or not state is Dictionary:
		return
	tree.callback_mode_process = state.mode
	_write_parameters(tree, state.params)
	(state.pose as CineAnimPose).write(state["values"])


## {section: Run} of this track in the session.
func _runs(ctx: CineContext) -> Dictionary:
	var key := "animtree|%s|%s" % [id, ctx.current_binding]
	if not ctx.track_state.has(key):
		ctx.track_state[key] = {}
	return ctx.track_state[key]


## {playback parameter: state} of the frame shown last.
func _shown_key(ctx: CineContext) -> String:
	return "animtree shown|%s|%s" % [id, ctx.current_binding]


func seeked(_target: Object, ctx: CineContext) -> void:
	for r: Run in _runs(ctx).values():
		r.stale = true


func ended(target: Object, ctx: CineContext) -> void:
	var tree := tree_of(target)
	var runs := _runs(ctx)
	var pre: Variant = ctx.pre.get(id)
	if tree != null and pre is Dictionary:
		tree.callback_mode_process = pre.mode
		var shown: Dictionary = ctx.track_state.get(_shown_key(ctx), {})
		if completion == Completion.KEEP and not ctx.in_editor:
			for n in shown:
				var pb := tree.get(n) as AnimationNodeStateMachinePlayback
				if pb != null and shown[n] != &"":
					pb.start(shown[n], true)
	ctx.track_state.erase(_shown_key(ctx))
	for r: Run in runs.values():
		r.clear()
	runs.clear()


func evaluate(_t: float, active: Array, target: Object, ctx: CineContext) -> void:
	var tree := tree_of(target)
	var pre: Variant = ctx.pre.get(id)
	if tree == null or tree.tree_root == null or not tree.is_inside_tree() or active.is_empty() or not pre is Dictionary \
			or ctx.player == null or not ctx.player.is_inside_tree() or ctx.evaluator == null:
		return
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var runs := _runs(ctx)
	var pose: CineAnimPose = pre.pose
	# The missing weight is the pose from before playback, not the one of the last frame.
	var out: Array = pre["values"]
	var shown := {}
	for a in CineAnimPlayerTrack.layered(active):
		var frame := _frame(a.section, a.local_t, tree, pose, ctx)
		if frame.is_empty():
			continue
		out = CineAnimPose.mix(out, frame[0], a.weight)
		shown = frame[1]
	pose.write(out)
	ctx.track_state[_shown_key(ctx)] = shown


# --- the steps ----------------------------------------------------------------------------------------------

## Section local time of step 0: where the content starts (clip_in may show it from a later point on).
static func origin_of(s: CineSection) -> float:
	return minf(0.0, minf(s.local_time(s.start), s.local_time(s.end)))


static func preroll_of(s: CineSection) -> float:
	return maxf(float(s.params.get("preroll_max", 10.0)), 1.0)


## [pose values, states] at section local time lt.
func _frame(s: CineSection, lt: float, tree: AnimationTree, pose: CineAnimPose, ctx: CineContext) -> Array:
	var x := maxf((lt - origin_of(s)) / STEP, 0.0)
	var i := int(floorf(x + 1e-4))
	var f := x - i
	if f < 1e-4:
		f = 0.0
	var r := _run(s, i, i + (1 if f > 0.0 else 0), tree, pose, ctx)
	if r == null:
		return []
	var a: Array = r.frames[i - r.base]
	return a if f == 0.0 else [CineAnimPose.mix(a[0], r.frames[i + 1 - r.base][0], f), a[1]]


## The section's run with the steps from `from` to `to` made.
func _run(s: CineSection, from: int, to: int, tree: AnimationTree, pose: CineAnimPose, ctx: CineContext) -> Run:
	var runs := _runs(ctx)
	var most := int(ceilf(preroll_of(s) / STEP))
	if not runs.has(s):
		runs[s] = Run.new()
	var r: Run = runs[s]
	var inputs: Array = []
	if ctx.in_editor and (r.stale or r.frames.is_empty()):
		inputs = _inputs(tree, ctx)
		var now := _fingerprint(s, inputs)
		if now != r.mark:
			r.clear()
			r.mark = now
	r.stale = false
	var fresh := r.frames.is_empty() or not is_instance_valid(r.tree) or r.root != tree.tree_root \
			or from < r.good or to - r.last() > most
	if not fresh and to <= r.last():
		return r
	var root := CineAnimPose.root_of(tree)
	if root == null:
		return null
	# The input tracks write the bound tree and the nodes they are on at other times: put both back after.
	if inputs.is_empty():
		inputs = _inputs(tree, ctx)
	if fresh:
		r.names = _parameters(tree)
	var params := _read_parameters(tree, r.names)
	var places := {}
	for e in inputs:
		if e.track is CinePathTrack:
			var n: Node3D = ctx.targets[e.binding]
			places[n] = n.global_transform
	var time := ctx.time
	var mode := ctx.mode
	var binding := ctx.current_binding
	if fresh:
		r.clear()
		r.base = maxi(0, from - most)
		r.good = 0 if r.base == 0 else r.base + most / 2
		r.root = tree.tree_root
		_begin(r, s, tree, root, pose, inputs, ctx)
	while r.last() < to:
		_step(r, s, r.last() + 1, tree, pose, inputs, ctx)
	if r.frames.size() > most * 3:
		var cut := r.frames.size() - most * 2
		r.frames = r.frames.slice(cut)
		r.base += cut
		r.good = maxi(r.good, r.base)
	ctx.evaluator.run_entries(inputs.filter(func(e): return e.track.type != ""), time, ctx)
	for n in places:
		n.global_transform = places[n]
	_write_parameters(tree, params)
	ctx.time = time
	ctx.mode = mode
	ctx.current_binding = binding
	return r


static func _local(s: CineSection, k: int) -> float:
	return origin_of(s) + k * STEP


## The parameters at step k: their tracks at that time, then the ones that changed go to the run's tree.
func _feed(r: Run, s: CineSection, k: int, tree: AnimationTree, inputs: Array, ctx: CineContext) -> void:
	var rate := s.rate if absf(s.rate) > 1e-9 else 1.0
	ctx.mode = CineContext.Mode.SEEK
	# Where their tracks have no section: the value from before playback.
	var pre: Dictionary = ctx.pre[id].params
	for e in inputs:
		for n in _written(e, tree, ctx):
			if pre.has(n):
				tree.set(n, pre[n])
	ctx.evaluator.run_entries(inputs, s.start + (_local(s, k) - s.clip_in) / rate, ctx)
	var now := _read_parameters(tree, r.names)
	for n in now:
		# A request is a command: only when it is new, the tree takes it back by itself.
		if not r.sent.has(n) or not is_same(r.sent[n], now[n]):
			r.tree.set(n, now[n])
	r.sent = now


## The first step of a run: the tree anew, in the state the section has there.
func _begin(r: Run, s: CineSection, tree: AnimationTree, root: Node, pose: CineAnimPose, inputs: Array, ctx: CineContext) -> void:
	r.tree = CineAnimPose.make_tree(ctx.player, root, CineAnimPose.animations_of(tree))
	for p in [&"deterministic", &"callback_mode_discrete", &"root_motion_track", &"root_motion_local"]:
		if p in tree:
			r.tree.set(p, tree.get(p))
	var expr := tree.get_node_or_null(tree.advance_expression_base_node)
	if expr != null:
		r.tree.advance_expression_base_node = r.tree.get_path_to(expr)
	r.tree.tree_root = tree.tree_root
	r.tree.active = true
	r.playbacks = _playbacks(r.tree)
	_feed(r, s, r.base, tree, inputs, ctx)
	var states := {}
	if str(s.params.get("start_state", "")) != "":
		states[""] = str(s.params.start_state)
	if r.base > 0:
		for item in s.items:
			if str(item.get("travel", "")) != "" and float(item.get("t", 0.0)) <= _local(s, r.base):
				states[str(item.get("machine", ""))] = str(item.travel)
	for machine in states:
		_move(r.tree, machine, states[machine], true)
	r.tree.advance(0.0)
	if r.base == 0 and _command(r.tree, s, -INF, _local(s, 0)):
		r.tree.advance(0.0)
	r.frames = [[pose.read(), _states(r)]]


func _step(r: Run, s: CineSection, k: int, tree: AnimationTree, pose: CineAnimPose, inputs: Array, ctx: CineContext) -> void:
	_feed(r, s, k, tree, inputs, ctx)
	_command(r.tree, s, _local(s, k - 1), _local(s, k))
	r.tree.advance(STEP)
	r.frames.append([pose.read(), _states(r)])


## Gives the commands of the items after `from` up to `to`. True when there was one.
func _command(tree: AnimationTree, s: CineSection, from: float, to: float) -> bool:
	var any := false
	for item in s.items:
		var t := float(item.get("t", 0.0))
		if t <= from + 1e-6 or t > to + 1e-6:
			continue
		any = true
		if str(item.get("travel", "")) != "":
			_move(tree, str(item.get("machine", "")), str(item.travel), false)
		var shot := str(item.get("oneshot", ""))
		if shot != "" and node_at(tree.tree_root, shot) is AnimationNodeOneShot:
			tree.set("parameters/%s/request" % shot, REQUESTS.get(str(item.get("request", "fire")), REQUESTS.fire))
	return any


static func _move(tree: AnimationTree, machine: String, state: String, at_once: bool) -> void:
	if not states_of(node_at(tree.tree_root, machine)).has(state):
		return   # Check tells it
	var pb := tree.get(_playback_param(machine)) as AnimationNodeStateMachinePlayback
	if pb == null:
		return
	if at_once:
		pb.start(state, true)
	else:
		pb.travel(state)


static func _states(r: Run) -> Dictionary:
	var out := {}
	for n in r.playbacks:
		out[n] = (r.tree.get(n) as AnimationNodeStateMachinePlayback).get_current_node()
	return out


## The tracks before this one, in the same sequence, that can write the tree's parameters: Property tracks on it,
## Path tracks with it as the speed property, project tracks on it or on what it is under.
func _inputs(tree: AnimationTree, ctx: CineContext) -> Array:
	var scope: Variant = null
	var order := get_order()
	for e in ctx.evaluator.entries:
		if e.track == self and e.binding == ctx.current_binding:
			scope = e.scope
			break
	var out: Array = []
	for e in ctx.evaluator.entries:
		var track: CineTrack = e.track
		if track == self or e.order >= order or e.scope != scope or e.binding == &"":
			continue
		var node: Variant = ctx.targets.get(e.binding)
		if node == null or not is_instance_valid(node):
			continue
		if track is CinePropertyTrack:
			if node == tree and String(track.property).begins_with("parameters/"):
				out.append(e)
		elif track is CinePathTrack:
			if node is Node3D and node.is_inside_tree() and not track.written_to(node, tree).is_empty():
				out.append(e)
		elif track.type != "" and (node == tree or node.is_ancestor_of(tree)):
			out.append(e)
	return out


## The parameters a Property or Path track of _inputs() writes.
static func _written(e: Dictionary, tree: AnimationTree, ctx: CineContext) -> Array:
	if e.track is CinePropertyTrack:
		return [String(e.track.property).get_slice(":", 0)]
	if e.track is CinePathTrack:
		return (e.track as CinePathTrack).written_to(ctx.targets[e.binding], tree)
	return []


## What the frames of a section depend on, for the editor: an edit does not start a new session.
func _fingerprint(s: CineSection, inputs: Array) -> int:
	var parts: Array = [s.start, s.end, s.clip_in, s.rate, s.params, s.items]
	for e in inputs:
		var track: CineTrack = e.track
		parts.append([track.enabled, track.settings])
		for x in track.sections:
			if x == null:
				continue
			parts.append([x.start, x.end, x.row, x.ease_in, x.ease_out, x.ease_in_curve, x.ease_out_curve, x.blend,
					x.clip_in, x.rate, x.pre, x.post, x.params, x.items])
			for n in x.channels:
				var c: CineChannel = x.channels[n]
				if c != null:
					parts.append([n, c.default_value, c.times, c.values, c.strings, c.interps, c.eases, c.tangent_modes,
							c.tan_in, c.tan_out, c.weight_in, c.weight_out])
	return hash(parts)
