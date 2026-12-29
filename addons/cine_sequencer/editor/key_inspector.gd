@tool
extends RefCounted
## Proxy object shown in the inspector for what is selected in the timeline (DESIGN_EDITOR 6):
## channel keys (time, values, interpolation, ease), an item key (time and the track's
## key_properties, or every field of the item), a section (timing, blend, extrapolation, hold and
## the track's key_properties stored in params) or a marker. Every change goes through commands.gd.
##
## key_properties hint strings may name lists the proxy fills in: "$bindings" (binding ids),
## "$cameras" (camera binding ids), "$eases" (ease preset names), and from the nodes in the scene
## "$bones:<param>" (the bones of the binding in that param, RUNTIME 3.11), "$animations", "$states" (of the
## track's AnimationPlayer / AnimationTree). Editor only, no class_name.

const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")

const INTERP_HINT := "Constant,Linear,Ease,Cubic"
const SECTION_PROPS := ["start", "end", "row", "ease_in", "ease_out", "ease_in_curve", "ease_out_curve",
		"blend", "from_current", "clip_in", "rate", "pre", "post", "hold_until_done", "hold_gate"]

var cmd: Commands
var mode := ""           # "keys", "item", "section", "marker" or ""
var keys: Array = []
var section: CineSection
var track: CineTrack
var marker: CineMarker
## Called after the proxy moved a key (new selection entries).
var on_keys_moved: Callable
## (binding id) -> Node: what a binding is in the preview (null: unknown). Set by the panel.
var node_of: Callable


func setup(commands: Commands, sel) -> void:
	_take(commands, sel)
	_layout = _get_property_list().hash()
	notify_property_list_changed()


## Follows an edit or a drag step. True when only values can have changed: the fields that show them
## are enough to refresh. Else the inspector was told to build its fields again (slow).
func follow(commands: Commands, sel) -> bool:
	if not sel.is_empty():
		_take(commands, sel)   # moved keys are new entries of the selection
	var layout := _get_property_list().hash()
	if layout == _layout:
		return true
	_layout = layout
	notify_property_list_changed()
	return false


## hash() of the property list the inspector was last told about.
var _layout := 0


## Lets go of everything, called when the plugin exits. The .NET editor makes a C# wrapper of every
## object the inspector shows. It keeps this RefCounted alive until the C# language shuts down, after
## GDScript did: a lambda freed only then reads its freed script and crashes the editor
## (DESIGN_EDITOR 8.2).
func release() -> void:
	on_keys_moved = Callable()
	node_of = Callable()
	_drop()
	cmd = null
	notify_property_list_changed()   # the inspector can still show it when only the plugin is turned off


func _drop() -> void:
	keys = []
	section = null
	track = null
	marker = null
	mode = ""


func _take(commands: Commands, sel) -> void:
	_drop()
	cmd = commands
	if sel.keys.size() > 0:
		keys = sel.keys.duplicate()
		var all_items := true
		for k in keys:
			if not k.item:
				all_items = false
		if keys.size() == 1 and all_items:
			mode = "item"
			section = keys[0].section
			track = keys[0].track
		elif not all_items:
			keys = keys.filter(func(k): return not k.item)
			mode = "keys"
	elif sel.sections.size() == 1:
		mode = "section"
		section = sel.sections[0]
		track = cmd.track_of_section(section)
	elif sel.markers.size() == 1:
		mode = "marker"
		marker = sel.markers[0]


func is_empty() -> bool:
	return mode == ""


# --- property list --------------------------------------------------------------------------------

func _get_property_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cmd == null or cmd.sequence == null:
		return out
	match mode:
		"keys":
			out.append(_cat("Keys (%d)" % keys.size()))
			if keys.size() == 1:
				out.append(_p("time", TYPE_FLOAT, PROPERTY_HINT_NONE, "suffix:s"))
			out.append(_p("interpolation", TYPE_INT, PROPERTY_HINT_ENUM, INTERP_HINT))
			if _any_ease():
				out.append(_p("ease", TYPE_STRING, PROPERTY_HINT_ENUM, _eases_hint()))
			if keys.size() == 1:
				for c in _channels_of(keys[0]):
					out.append(_value_prop(c[0], c[1]))
		"item":
			out.append(_cat("Key"))
			out.append(_p("time", TYPE_FLOAT, PROPERTY_HINT_NONE, "suffix:s"))
			var item := _item()
			var props := _key_props(item)
			if props.is_empty():
				for n in item:
					if n != "t":
						out.append(_p("item/" + str(n), typeof(item[n])))
			else:
				for p in props:
					out.append(_p("item/" + str(p.name), int(p.get("type", TYPE_STRING)), int(p.get("hint", 0)),
							_fill_hint(str(p.get("hint_string", "")))))
		"section":
			out.append(_cat("Section"))
			for n in SECTION_PROPS:
				var info := _section_info(n)
				out.append(_p("section/" + n, info.type, info.get("hint", 0), info.get("hint_string", "")))
			var props := _key_props(null)
			if not props.is_empty():
				out.append(_cat(track.type_name() if track != null else "Parameters"))
				for p in props:
					out.append(_p("params/" + str(p.name), int(p.get("type", TYPE_STRING)), int(p.get("hint", 0)),
							_fill_hint(str(p.get("hint_string", "")))))
		"marker":
			out.append(_cat("Marker"))
			out.append(_p("marker/name", TYPE_STRING_NAME))
			out.append(_p("marker/time", TYPE_FLOAT, PROPERTY_HINT_NONE, "suffix:s"))
			out.append(_p("marker/kind", TYPE_INT, PROPERTY_HINT_ENUM, "Label,Gate,Loop Gate"))
			out.append(_p("marker/color", TYPE_COLOR))
			out.append(_p("marker/group", TYPE_STRING_NAME, PROPERTY_HINT_ENUM_SUGGESTION,
					",".join(PackedStringArray(cmd.sequence.marker_group_names().filter(func(n): return n != &"")))))
			out.append(_p("marker/comment", TYPE_STRING, PROPERTY_HINT_MULTILINE_TEXT))
			if marker.is_gate():
				# Flags as "a, !b": time passes without open_gate() while they hold (RUNTIME 7.3).
				out.append(_p("marker/pass_condition", TYPE_STRING, PROPERTY_HINT_PLACEHOLDER_TEXT, "flags: a, !b"))
			if marker.kind == CineMarker.Kind.LOOP_GATE:
				out.append(_p("marker/loop_from", TYPE_FLOAT, PROPERTY_HINT_NONE, "suffix:s"))
	return out


static func _p(n: String, type: int, hint := 0, hint_string := "") -> Dictionary:
	return {"name": n, "type": type, "hint": hint, "hint_string": hint_string, "usage": PROPERTY_USAGE_EDITOR}


static func _cat(n: String) -> Dictionary:
	return {"name": n, "type": TYPE_NIL, "usage": PROPERTY_USAGE_CATEGORY}


func _section_info(n: String) -> Dictionary:
	match n:
		"row":
			return {"type": TYPE_INT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,16,1"}
		"ease_in_curve", "ease_out_curve":
			return {"type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": _eases_hint()}
		"blend":
			return {"type": TYPE_INT, "hint": PROPERTY_HINT_ENUM, "hint_string": "Absolute,Additive,Relative"}
		"pre", "post":
			return {"type": TYPE_INT, "hint": PROPERTY_HINT_ENUM, "hint_string": "None,Hold,Loop,Ping Pong"}
		"from_current", "hold_until_done":
			return {"type": TYPE_BOOL}
		"hold_gate":
			return {"type": TYPE_STRING_NAME}
	return {"type": TYPE_FLOAT, "hint": PROPERTY_HINT_NONE, "hint_string": "suffix:s" if n != "rate" else ""}


func _value_prop(name: StringName, c: CineChannel) -> Dictionary:
	match c.value_type:
		CineChannel.ValueType.BOOL:
			return _p("value/" + String(name), TYPE_BOOL)
		CineChannel.ValueType.INT:
			return _p("value/" + String(name), TYPE_INT)
		CineChannel.ValueType.STRING:
			return _p("value/" + String(name), TYPE_STRING)
	return _p("value/" + String(name), TYPE_FLOAT)


func _eases_hint() -> String:
	var names := Array(CineRegistry.ease_names())
	names.sort()
	if not names.has("linear"):
		names.push_front("linear")
	return ",".join(names)


func _fill_hint(h: String) -> String:
	if cmd == null or cmd.sequence == null:
		return "" if h == "$bindings" or h == "$cameras" else (_eases_hint() if h == "$eases" else h)
	match h:
		"$eases":
			return _eases_hint()
		"$bindings":
			var ids: PackedStringArray = []
			for b in cmd.sequence.all_bindings():
				ids.append(String(b.id))
			return ",".join(ids)
		"$cameras":
			var ids: PackedStringArray = []
			for b in cmd.camera_bindings():
				ids.append(String(b.id))
			return ",".join(ids)
	if h.begins_with("$"):
		return ",".join(_scene_names(h))
	return h


## The names of a "$bones:<param>", "$animations" or "$states" hint, none while the node is not there.
func _scene_names(h: String) -> PackedStringArray:
	if section == null or not node_of.is_valid():
		return []
	if h.begins_with("$bones:"):
		var names: PackedStringArray = []
		var parent: Node = node_of.call(StringName(str(section.params.get(h.trim_prefix("$bones:"), ""))))
		var sk := CineAttachTrack.skeleton_of(parent, str(section.params.get("socket", "")))
		if sk != null:
			for i in sk.get_bone_count():
				names.append(sk.get_bone_name(i))
		return names
	var b := cmd.binding_of_track(track) if track != null else null
	var node: Node = node_of.call(b.id) if b != null else null
	if h == "$animations":
		var ap := CineAnimPlayerTrack.player_of(node)
		return ap.get_animation_list() if ap != null else PackedStringArray()
	if h == "$states":
		var tree := CineAnimTreeTrack.tree_of(node)
		var machine := str(_item().get("machine", "")) if mode == "item" else ""
		return CineAnimTreeTrack.states_of(CineAnimTreeTrack.node_at(tree.tree_root, machine)) if tree != null else PackedStringArray()
	return []


func _key_props(item: Variant) -> Array:
	if track == null:
		return []
	return track.key_properties(section, item)


## [[channel name, CineChannel], ...] holding a key for a selected key.
func _channels_of(k: Dictionary) -> Array:
	var out: Array = []
	var s: CineSection = k.section
	for n in s.channels:
		if k.channel != &"" and n != k.channel:
			continue
		var c: CineChannel = s.channels[n]
		if KeyOps.find_key(c, float(k.t)) >= 0:
			out.append([StringName(n), c])
	return out


func _any_ease() -> bool:
	for k in keys:
		for c in Commands.key_channels(k):
			var i := KeyOps.find_key(c, float(k.t))
			if i >= 0 and c.interps[i] == CineChannel.Interp.EASE:
				return true
	return false


func _item() -> Dictionary:
	if section == null or keys.is_empty():
		return {}
	var i := KeyOps.find_item(section, float(keys[0].t))
	return section.items[i] if i >= 0 else {}


# --- get / set -------------------------------------------------------------------------------------

func _get(property: StringName) -> Variant:
	var p := String(property)
	match mode:
		"keys", "item":
			if keys.is_empty():
				return null
			var k: Dictionary = keys[0]
			if p == "time":
				return KeyOps.to_seq(k.section, float(k.t))
			if p == "interpolation" or p == "ease":
				for c in Commands.key_channels(k):
					var i := KeyOps.find_key(c, float(k.t))
					if i >= 0:
						return c.interps[i] if p == "interpolation" else c.eases[i]
				return null
			if p.begins_with("value/"):
				var c: CineChannel = k.section.channels.get(StringName(p.substr(6)))
				if c == null:
					return null
				var i := KeyOps.find_key(c, float(k.t))
				if i < 0:
					return null
				match c.value_type:
					CineChannel.ValueType.BOOL:
						return c.values[i] >= 0.5
					CineChannel.ValueType.INT:
						return int(round(c.values[i]))
					CineChannel.ValueType.STRING:
						return c.strings[i]
				return c.values[i]
			if p.begins_with("item/"):
				return _item().get(p.substr(5))
		"section":
			if p.begins_with("section/"):
				return section.get(p.substr(8))
			if p.begins_with("params/"):
				return section.params.get(p.substr(7))
		"marker":
			if p == "marker/pass_condition":
				return CineCondition.to_text(marker.pass_condition)
			if p.begins_with("marker/"):
				return marker.get(p.substr(7))
	return null


func _set(property: StringName, value: Variant) -> bool:
	if cmd == null or cmd.sequence == null:
		return false   # the inspector still shows it after the sequence was closed
	var p := String(property)
	# Keys and sections of a locked or disabled track stay as they are.
	if mode != "marker":
		var tr: CineTrack = keys[0].track if not keys.is_empty() else track
		if tr != null and cmd.frozen(tr):
			return true
	match mode:
		"keys", "item":
			if keys.is_empty():
				return false
			if p == "time":
				var dt := float(value) - KeyOps.to_seq(keys[0].section, float(keys[0].t))
				cmd.begin("Move key", UndoRedo.MERGE_ENDS)
				keys = cmd.move_keys_live(keys, dt)
				cmd.commit()
				if on_keys_moved.is_valid():
					on_keys_moved.call(keys)
				return true
			if p == "interpolation":
				var ease_name := ""
				cmd.set_interp(keys, int(value), ease_name)
				notify_property_list_changed()
				return true
			if p == "ease":
				cmd.set_interp(keys, CineChannel.Interp.EASE, str(value))
				return true
			if p.begins_with("value/"):
				var k: Dictionary = keys[0]
				var c: CineChannel = k.section.channels.get(StringName(p.substr(6)))
				var i := KeyOps.find_key(c, float(k.t)) if c != null else -1
				if i < 0:
					return false
				cmd.begin("Edit key value", UndoRedo.MERGE_ENDS)
				cmd.touch(c)
				match c.value_type:
					CineChannel.ValueType.STRING:
						c.strings[i] = str(value)
					CineChannel.ValueType.BOOL:
						c.values[i] = 1.0 if bool(value) else 0.0
					_:
						c.values[i] = float(value)
				cmd.commit()
				return true
			if p.begins_with("item/"):
				var i := KeyOps.find_item(section, float(keys[0].t))
				if i < 0:
					return false
				cmd.begin("Edit key", UndoRedo.MERGE_ENDS)
				cmd.touch(section)
				section.items[i][p.substr(5)] = value
				cmd.commit()
				return true
		"section":
			if p.begins_with("section/"):
				cmd.set_props(section, {p.substr(8): value}, "Edit section", UndoRedo.MERGE_ENDS)
				return true
			if p == "params/sequence" and cmd.track_of_section(section) is CineSubTrack:
				# A subsequence: refused when the sequence would play itself.
				if not cmd.set_sub_sequence(section, value as CineSequence):
					push_warning("CineSequencer: that sequence would play itself: refused")
				return true
			if p.begins_with("params/"):
				cmd.begin("Edit section", UndoRedo.MERGE_ENDS)
				cmd.touch(section)
				section.params[p.substr(7)] = value
				cmd.commit()
				return true
		"marker":
			if p.begins_with("marker/"):
				var n := p.substr(7)
				cmd.begin("Edit marker", UndoRedo.MERGE_ENDS)
				cmd.touch(marker)
				cmd.touch(cmd.sequence)
				marker.set(n, CineCondition.make(str(value)) if n == "pass_condition" else value)
				if n == "time":
					cmd.sequence.markers.sort_custom(func(a, b): return a.time < b.time)
				cmd.commit()
				if n == "kind":
					notify_property_list_changed()
				return true
	return false
