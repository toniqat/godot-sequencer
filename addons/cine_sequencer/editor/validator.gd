@tool
extends RefCounted
## Sequence checks (DESIGN_EDITOR 12, stage 8) shared by the editor's Check list and the headless
## CLI (validate_cli.gd). Pure data code (no editor API), unit tested. Editor only, no class_name.
##
## A message: {level: "error" | "warning" | "info", text: String, binding: CineBinding or null,
## track: CineTrack or null, section: CineSection or null, marker: CineMarker or null,
## t: sequence time to jump to (NAN when none)}.

const ERROR := "error"
const WARNING := "warning"
const INFO := "info"


static func _msg(level: String, text: String, extra := {}) -> Dictionary:
	var m := {"level": level, "text": text, "binding": null, "track": null, "section": null,
			"marker": null, "t": NAN}
	m.merge(extra, true)
	return m


## Every check of a sequence. resolve: (CineBinding) -> int, how a possess binding resolves in the
## scene: 1 found, 0 not found, -1 unknown (no scene: the check is left out). Default: unknown.
## nodes: {CineBinding: Node}, the nodes found, for the component checks (RUNTIME 6.5) and the tracks' own
## (CineContext.target). also_bound: other
## bound nodes (those of the subsequences).
static func check(seq: CineSequence, resolve: Callable = Callable(), nodes: Dictionary = {}, also_bound: Array = []) -> Array:
	var out: Array = []
	if seq == null:
		return out
	var ctx := CineContext.new()
	ctx.sequence = seq
	for b in nodes:
		ctx.targets[b.id] = nodes[b]
	var eps := 1e-4
	# Bindings.
	for b in seq.all_bindings():
		if b == null:
			continue
		var bx := {"binding": b}
		if b.kind == CineBinding.Kind.POSSESS and not b.runtime_bound and resolve.is_valid():
			var r := int(resolve.call(b))
			if r == 0:
				if b.required and b.preview_template == null:
					out.append(_msg(ERROR, "Binding '%s' is required and is not found in the scene (no lookup match, no preview stand-in)" % _bname(b), bx))
				elif not b.lookup.is_empty():
					out.append(_msg(WARNING, "Binding '%s' is not found in the scene" % _bname(b), bx))
		if b.kind == CineBinding.Kind.SPAWN and b.template == null and b.spawn_class == &"" and b.spawn_type == "":
			out.append(_msg(ERROR, "Spawnable '%s' has no scene or class to spawn" % _bname(b), bx))
		if b.kind == CineBinding.Kind.SPAWN and b.template == null and b.spawn_type != "" and CineRegistry.node_type(b.spawn_type) == null:
			out.append(_msg(WARNING, "Node type '%s' of '%s' is not registered (its data is kept, nothing is spawned)" % [b.spawn_type, _bname(b)], bx))
	_check_components(nodes, also_bound, out)
	# Tracks and sections.
	for tr in _all_tracks(seq):
		var b := _binding_of(seq, tr)
		var tx := {"binding": b, "track": tr}
		if tr.is_missing():
			out.append(_msg(WARNING, "Track type '%s' is not registered (its data is kept)" % tr.type, tx))
			continue
		if tr is CineShakeTrack and b == null:
			# One message for the track, not one per section.
			out.append(_msg(WARNING, "Shake is on the master and does not play: copy the track and paste it on the camera it shakes", tx))
			continue
		for s: CineSection in tr.sections:
			if s == null:
				continue
			var sx := {"binding": b, "track": tr, "section": s, "t": s.start}
			if s.end > seq.length + eps or s.start < -eps:
				out.append(_msg(WARNING, "%s: a section (%.2f to %.2f s) is outside the sequence (0 to %.2f s)" % [_tname(tr), s.start, s.end, seq.length], sx))
			for e in [s.ease_in_curve, s.ease_out_curve]:
				if e != "" and not CineRegistry.has_ease(e):
					out.append(_msg(ERROR, "%s: ease preset '%s' is not registered" % [_tname(tr), e], sx))
			for k in ["blend_curve", "blend_out_curve"]:
				var e := str(s.params.get(k, ""))
				if e != "" and not CineRegistry.has_ease(e):
					out.append(_msg(ERROR, "%s: blend curve '%s' is not registered" % [_tname(tr), e], sx))
			for n in s.channels:
				var c: CineChannel = s.channels[n]
				if c == null:
					continue
				for i in c.key_count():
					if c.interps[i] == CineChannel.Interp.EASE and c.eases[i] != "" and not CineRegistry.has_ease(c.eases[i]):
						out.append(_msg(ERROR, "%s %s: ease preset '%s' is not registered" % [_tname(tr), n, c.eases[i]],
								{"binding": b, "track": tr, "section": s, "t": KeyOpsLite.to_seq(s, c.times[i])}))
						break
			if tr is CineSubTrack:
				var child := CineSubTrack.sequence_of(s)
				if child == null:
					out.append(_msg(ERROR, "%s: the section has no sequence (or its file is missing)" % _tname(tr), sx))
				elif CineSubTrack.would_cycle(seq, child):
					out.append(_msg(ERROR, "%s: '%s' plays this sequence again (a cycle)" % [_tname(tr), child.resource_path.get_file()], sx))
				elif b != null and CineSubTrack.template_binding(child) == null:
					out.append(_msg(WARNING, "%s: the child has no binding to play on '%s'" % [_tname(tr), b.name], sx))
				elif b != null and child.bindings.size() > 1:
					out.append(_msg(INFO, "%s: only the child's first binding plays on '%s', the others on their own" % [_tname(tr), b.name], sx))
			ctx.current_binding = b.id if b != null else &""
			for m in tr.validate(s, ctx):
				out.append(_msg(str(m.get("level", WARNING)), "%s: %s" % [_tname(tr), str(m.get("text", ""))], sx))
	# Markers.
	for m: CineMarker in seq.markers:
		if m == null:
			continue
		var mx := {"marker": m, "t": m.time}
		if m.time > seq.length + eps or m.time < -eps:
			out.append(_msg(WARNING, "Marker '%s' at %.2f s is outside the sequence" % [m.name, m.time], mx))
		if m.kind != CineMarker.Kind.LABEL and not _gate_held(seq, m):
			var text := "Gate '%s' at %.2f s waits until the game opens it (CinePlayer.open_gate)" % [m.name, m.time]
			if not CineCondition.is_empty(m.pass_condition):
				text += " or its pass condition holds (%s)" % CineCondition.to_text(m.pass_condition)
			out.append(_msg(INFO, text, mx))
	return out


## The components among the bound nodes, and those under them that nothing binds.
static func _check_components(nodes: Dictionary, also_bound: Array, out: Array) -> void:
	var seen := {}
	for n in nodes.values() + also_bound:
		seen[n] = true
	var told := {}
	for b: CineBinding in nodes:
		var node: Node = nodes[b]
		if node == null:
			continue
		var bx := {"binding": b}
		if CineComponents.script_has(node, &"_cine_update") and not told.has(node):
			told[node] = true
			if not CineComponents.runs_in_editor(node):
				out.append(_msg(WARNING, "Component '%s' is not @tool: the preview does not show it" % _bname(b), bx))
			if not (CineComponents.script_has(node, &"_cine_capture") and CineComponents.script_has(node, &"_cine_restore")):
				out.append(_msg(WARNING, "Component '%s' has no _cine_capture / _cine_restore: what the preview changes may be saved with the scene" % _bname(b), bx))
		var stack: Array = node.get_children()
		while not stack.is_empty():
			var c: Node = stack.pop_back()
			if seen.has(c):
				continue   # bound itself: what is under it is looked at there
			seen[c] = true
			if CineComponents.script_has(c, &"_cine_update"):
				out.append(_msg(INFO, "'%s' under '%s' is a component without a binding: the sequencer does not update it" % [c.name, _bname(b)], bx))
			stack.append_array(c.get_children())


## True when a section opens the gate itself (hold_until_done / hold_gate at the gate's time).
static func _gate_held(seq: CineSequence, m: CineMarker) -> bool:
	for tr in _all_tracks(seq):
		for s: CineSection in tr.sections:
			if s == null:
				continue
			if s.hold_gate == m.name:
				return true
			if s.hold_until_done and absf(s.end - m.time) < 1e-3:
				return true
	return false


## A resolve callable for check() from a scene instance (the CLI): the binding lookups (path, unique
## name, group) as CinePlayer does them, a child binding under its parent's node. Bindings under a
## spawnable (no node without playing) are unknown.
static func scene_resolver(seq: CineSequence, root: Node) -> Callable:
	var found := {}
	for b in seq.bindings:
		_resolve_into(b, root, root, found, {})
	return func(b: CineBinding) -> int: return int(found.get(b, -1))


## The nodes of the bindings in a scene instance, for check(): {CineBinding: Node}.
static func scene_nodes(seq: CineSequence, root: Node) -> Dictionary:
	var nodes := {}
	for b in seq.bindings:
		_resolve_into(b, root, root, {}, nodes)
	return nodes


static func _resolve_into(b: CineBinding, base: Node, root: Node, found: Dictionary, nodes: Dictionary) -> void:
	if b == null:
		return
	var node: Node = null
	if b.kind == CineBinding.Kind.POSSESS and base != null:
		if b.lookup.has("path"):
			node = base.get_node_or_null(NodePath(str(b.lookup.path)))
		elif b.lookup.has("unique"):
			node = base.get_node_or_null(NodePath("%" + str(b.lookup.unique)))
		elif b.lookup.has("group") and root.is_inside_tree():
			node = root.get_tree().get_first_node_in_group(StringName(str(b.lookup.group)))
		found[b] = 1 if node != null else 0
		if node != null:
			nodes[b] = node
	for c in b.children:
		_resolve_into(c, node, root, found, nodes)


static func count(msgs: Array, level: String) -> int:
	return msgs.filter(func(m): return m.level == level).size()


## One line per message: "<level>: <text>".
static func format(msgs: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for m in msgs:
		out.append("%s: %s" % [m.level, m.text])
	return out


static func _all_tracks(seq: CineSequence) -> Array:
	var out: Array = []
	for t in seq.master_tracks:
		if t != null:
			out.append(t)
	for b in seq.all_bindings():
		for t in b.tracks:
			if t != null:
				out.append(t)
	return out


static func _binding_of(seq: CineSequence, tr: CineTrack) -> CineBinding:
	for b in seq.all_bindings():
		if b.tracks.has(tr):
			return b
	return null


static func _bname(b: CineBinding) -> String:
	return b.name if b.name != "" else String(b.id)


static func _tname(tr: CineTrack) -> String:
	if tr.display_name != "":
		return tr.display_name
	if tr is CinePropertyTrack:
		return "Property %s" % tr.property
	return tr.type_name()


class KeyOpsLite:
	static func to_seq(s: CineSection, lt: float) -> float:
		return s.start + (lt - s.clip_in) / (s.rate if absf(s.rate) > 1e-9 else 1.0)
