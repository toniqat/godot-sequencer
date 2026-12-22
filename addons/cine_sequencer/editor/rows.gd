@tool
extends RefCounted
## Row layout shared by the outliner and the timeline: master tracks first, then bindings with their
## tracks (children bindings nested), and under an expanded track its channel groups and channels
## (Transform > Position > X). A track type registered with `lanes` shows as a header row with one
## "subtrack" row per section row (the top one wins when clips overlap).
## Pure data code (no editor API), unit tested. Editor only, no class_name.
##
## Under a binding whose node is known the tracks sit where the inspector shows what they key: a row
## per class (Node3D) and per inspector group in it (Humanoid > Gaze), in the inspector's order
## (groups_fn). Tracks with no place in the inspector (Event, Attach ...) come first, right under the
## binding. Only a view: the tracks stay in binding.tracks, and only groups with a track have a row.
##
## A row: {kind: "master" | "folder" | "binding" | "category" | "track" | "subtrack" | "group" | "channel",
## binding: CineBinding or null, track: CineTrack or null, channel: StringName, depth: int,
## y: float, h: float, lanes: int, laned: bool, lane: int, group: String, label: String,
## channels: Array, path: Array, tracks: Array}
## path: the class and inspector groups of a category row, or of a track row (those above it);
## tracks: every track under a category row.
## lanes: section rows drawn in a track row (CineSection.row + 1), each lane_h high; 0 for the
## header of a laned track (its sections are in the subtrack rows). lane: the section row of a
## subtrack row. merged: a collapsed laned track, one row that draws merged_spans() of its sub
## tracks (no section of its own to click or drag, its keys on the middle line). group / channels: name and channel names of a group row. label: row text of a
## group or channel row. single: the Camera Cut track, one row of thumb_h at the very top (outside
## the master header) with no sub rows: every cut on it, drawn as camera thumbnails.
## off: the row's track or binding is disabled, itself or through a binding above it (nothing is
## drawn or edited on it). frozen: off or locked, itself or above (keys and sections stay as they
## are). pinned: the row is in the pinned block at the top (sequence.pins: a pinned binding brings
## its tracks and children); pin_root: the pinned binding / track itself.
##
## Pinned rows come first (y from 0 to pinned_h) and do not scroll; the other rows start at
## pinned_h and scroll under them. screen_y() / row_at_screen() convert with the scroll offset.
##
## Folders (stage 8, sequence.folders): after the master tracks, one "folder" row per folder (label:
## its name, folder: its dictionary) with its top level bindings one level deeper (top: true, they
## can still be pinned); the bindings in no folder follow. Collapsed folders: collapsed["folder:<name>"].
##
## filter: the outliner's search text. When set, only rows whose text (label_fn(row), the stored
## binding name) holds it are kept, with the rows above them (opened for the time of the filter,
## the user's expand state is not touched) and every row below them. Empty: every row.
##
## Row toggles (the filter drop-down, UX review E6), combined with the text and with each other:
## isolate (bindings / tracks: only they and the rows under them), scene_only (only the bindings in
## scene_bindings, the nodes selected in the scene, and the rows under them), only_keyed (only rows
## with content: keys, item keys or bounded sections; a binding with such a row below it). A row
## that fails them is left out, the rows above a kept row stay (opened when they fail themselves).

## Row heights (unscaled pixels): bindings, tracks and sub tracks, channel groups and channels,
## the Master header.
const BINDING_H := 28.0
const LANE_H := 26.0
const CHANNEL_H := 22.0
const HEADER_H := 26.0
## Height of the Camera Cut row (its thumbnails).
const THUMB_H := 77.0

## Editor scale (EditorInterface.get_editor_scale(); 1 in tests): the rows are the height
## constants above times it (binding_h, lane_h, channel_h, header_h, thumb_h).
var scale := 1.0:
	set(v):
		scale = maxf(v, 0.1)
		binding_h = BINDING_H * scale
		lane_h = LANE_H * scale
		channel_h = CHANNEL_H * scale
		header_h = HEADER_H * scale
		thumb_h = THUMB_H * scale
var binding_h := BINDING_H
var lane_h := LANE_H
var channel_h := CHANNEL_H
var header_h := HEADER_H
var thumb_h := THUMB_H

var rows: Array = []
var height := 0.0
## Height of the pinned block at the top (0 when nothing is pinned).
var pinned_h := 0.0
## Objects (bindings, tracks) the user collapsed / expanded. Bindings and laned tracks start
## expanded, the channels of a track and channel groups (keyed by group_key) collapsed.
var collapsed: Dictionary = {}
var expanded: Dictionary = {}
## Search text of the outliner ("" = no filter), case is ignored.
var filter := ""
## Text of a row for the filter: (row) -> String. Unset: row_text().
var label_fn: Callable
## Where the tracks of a binding sit in the inspector: (binding) -> {order: [class names, the
## inspector's order], of: {track: [class, group, ...]}}. Unset, or a track left out: no class rows.
var groups_fn: Callable
## While filtering: rows (row_key) opened because a match is below them.
var _force_open: Dictionary = {}
## While filtering: rows the user closed (not opened again until the filter text changes).
var _filter_closed: Dictionary = {}
var _filter_of_closed := ""
var _all_open := false
## Row toggles (see the header): bindings / tracks to isolate (empty: off), only the bindings of the
## scene selection, only rows with content.
var isolate: Array = []
var scene_only := false
var scene_bindings: Array = []
var only_keyed := false
var _seq_len := 0.0
var _parents: Dictionary = {}


## True when a row toggle is on.
func toggles_on() -> bool:
	return not isolate.is_empty() or scene_only or only_keyed


func build(seq: CineSequence) -> void:
	_force_open.clear()
	var f := filter.strip_edges().to_lower()
	if f != _filter_of_closed:
		_filter_closed.clear()
		_filter_of_closed = f
	if seq == null or (f == "" and not toggles_on()):
		_build(seq)
		return
	_seq_len = seq.length
	_parents = parent_map(seq)
	# Pass 1, every row open: which rows match, which are above / below a match.
	_all_open = true
	_build(seq)
	_all_open = false
	var keep := {}
	var stack: Array = []   # rows above the current one, by depth (one pass per block)
	var under := -1         # depth of the match the current rows are below, -1 for none
	var was_pinned := true
	for r in rows:
		if r.pinned != was_pinned:
			stack.clear()
			under = -1
			was_pinned = r.pinned
		while not stack.is_empty() and int(stack.back().depth) >= int(r.depth):
			stack.pop_back()
		if under >= 0 and int(r.depth) <= under:
			under = -1
		var key: Variant = row_key(r)
		var passes := _passes(r)
		if under >= 0:
			if passes:
				keep[key] = true
		elif passes and (f == "" or _matches(r, f)):
			keep[key] = true
			under = int(r.depth)
			for a in stack:
				var ak: Variant = row_key(a)
				keep[ak] = true
				# Opened: above a text match, or kept only because of the row below it.
				if (f != "" or not _passes(a)) and not _filter_closed.has(ak):
					_force_open[ak] = true
		stack.append(r)
	# Pass 2: the user's expand state, matches opened up to, the rest left out.
	_build(seq)
	var out: Array = []
	height = 0.0
	pinned_h = 0.0
	for r in rows:
		if not keep.has(row_key(r)):
			continue
		r.y = height
		height += r.h
		if r.pinned:
			pinned_h = height
		out.append(r)
	rows = out


## True when a row passes the row toggles (always when none is on).
func _passes(r: Dictionary) -> bool:
	if not isolate.is_empty() and not _in_set(r, isolate):
		return false
	if scene_only and not _in_set(r, scene_bindings):
		return false
	if only_keyed and not has_content(r, _seq_len):
		return false
	return true


## True when the row's track, its binding or a binding above it is in set.
func _in_set(r: Dictionary, set: Array) -> bool:
	if r.kind == "master" or r.kind == "folder":
		return false
	if r.track != null and set.has(r.track):
		return true
	var b: Variant = r.binding
	while b != null:
		if set.has(b):
			return true
		b = _parents.get(b)
	return false


## True when a row has something on it: keys, item keys or bounded sections (clips, cuts, events:
## not a section that only covers the whole sequence); a binding when a track below it has. The
## Master header has none of its own (it stays above a master track that has).
static func has_content(r: Dictionary, seq_len: float) -> bool:
	match r.kind:
		"master", "folder":
			return false
		"binding":
			return _binding_content(r.binding, seq_len)
		"category":
			return r.tracks.any(func(t): return track_has_content(t, seq_len))
		"track":
			return track_has_content(r.track, seq_len)
		"subtrack":
			return r.track.sections.any(func(s): return s != null and s.row == r.lane)
		"group":
			return r.channels.any(func(n): return not key_times(r.track, n).is_empty())
		"channel":
			return not key_times(r.track, r.channel).is_empty()
	return true


static func _binding_content(b: CineBinding, seq_len: float) -> bool:
	for t in b.tracks:
		if t != null and track_has_content(t, seq_len):
			return true
	for c in b.children:
		if c != null and _binding_content(c, seq_len):
			return true
	return false


static func track_has_content(t: CineTrack, seq_len: float) -> bool:
	if not key_times(t).is_empty():
		return true
	for s in t.sections:
		if s != null and (is_laned(t) or is_single(t) or not (s.start <= 1e-4 and s.end >= seq_len - 1e-4)):
			return true
	return false


func _matches(r: Dictionary, f: String) -> bool:
	var text: String = label_fn.call(r) if label_fn.is_valid() else row_text(r)
	if text.to_lower().contains(f):
		return true
	return r.kind == "binding" and r.binding.name.to_lower().contains(f)


## Text of a row from the sequence alone (the outliner shows scene node names instead).
static func row_text(r: Dictionary) -> String:
	match r.kind:
		"master":
			return "Master"
		"binding":
			return r.binding.name if r.binding.name != "" else String(r.binding.id)
		"track":
			if r.track.display_name != "":
				return r.track.display_name
			return String(r.track.property) if r.track is CinePropertyTrack else r.track.type_name()
		"channel":
			return r.label if r.label != "" else String(r.channel)
	return r.label


## A key that names a row across rebuilds: the binding / track itself, else a string.
static func row_key(r: Dictionary) -> Variant:
	match r.kind:
		"binding":
			return r.binding
		"track":
			return r.track
		"master":
			return &"__master"
		"folder":
			return folder_key(r.label)
		"category":
			return category_key(r.binding, r.path)
	return "%d|%s" % [r.track.get_instance_id(), sub_key(r)]


## Which sub row of its track a row is: "" for the track row, "g:<group>", "c:<channel>",
## "l:<lane>" for a channel group, a channel, a sub track; "p:<path>" for a class / inspector group
## row (of its binding, it has no track).
static func sub_key(r: Dictionary) -> String:
	match r.kind:
		"group":
			return "g:" + str(r.group)
		"channel":
			return "c:" + String(r.channel)
		"subtrack":
			return "l:%d" % r.lane
		"category":
			return "p:" + "/".join(PackedStringArray(r.path))
	return ""


## True when the row's children are shown (its expand arrow points down).
func row_open(r: Dictionary) -> bool:
	if _all_open or _force_open.has(row_key(r)):
		return true
	match r.kind:
		"binding":
			return not collapsed.has(r.binding)
		"master":
			return not collapsed.has(&"__master")
		"folder":
			return not collapsed.has(folder_key(r.label))
		"category":
			return not collapsed.has(category_key(r.binding, r.path))
		"track":
			if is_laned(r.track):
				return not collapsed.has(r.track)
			return expanded.has(r.track)
		"group":
			return expanded.has(group_key(r.track, r.group))
	return false


## Opens or closes one row (its expand arrow). A row opened by the filter closes.
func toggle_row(r: Dictionary) -> void:
	var open := not row_open(r)
	var key: Variant = row_key(r)
	if _force_open.has(key):
		_force_open.erase(key)
		_filter_closed[key] = true
	elif open:
		_filter_closed.erase(key)
	match r.kind:
		"binding":
			_set_flag(collapsed, r.binding, not open)
		"master":
			_set_flag(collapsed, &"__master", not open)
		"folder":
			_set_flag(collapsed, folder_key(r.label), not open)
		"category":
			_set_flag(collapsed, category_key(r.binding, r.path), not open)
		"track":
			if is_laned(r.track):
				_set_flag(collapsed, r.track, not open)
			else:
				_set_flag(expanded, r.track, open)
		"group":
			_set_flag(expanded, group_key(r.track, r.group), open)


func _build(seq: CineSequence) -> void:
	rows.clear()
	height = 0.0
	pinned_h = 0.0
	if seq == null:
		return
	var parents := parent_map(seq)
	var pins := pin_roots(seq, parents)
	_pinned = true
	for p in pins:
		var chain := chain_of(p, parents)
		var off := false
		var frozen := false
		for b in chain:
			off = off or not b.enabled
			frozen = frozen or off or b.locked
		var first := rows.size()
		if p is CineBinding:
			_add_binding(p, 0, off, frozen, pins)
		elif is_single(p):
			_add_single(p, off, frozen)
		else:
			_add_track(chain.back() if not chain.is_empty() else null, p, 0, off, frozen)
		if rows.size() > first:
			rows[first]["pin_root"] = true
	_pinned = false
	pinned_h = height
	var others: Array = []
	for t in seq.master_tracks:
		if t == null or pins.has(t):
			continue
		if is_single(t):
			_add_single(t, false, false)
		else:
			others.append(t)
	if not others.is_empty():
		_add({"kind": "master", "depth": 0, "h": header_h, "lanes": 0})
		if _open(&"__master", not collapsed.has(&"__master")):
			for t in others:
				_add_track(null, t, 1, false, false)
	var in_folder := {}
	for f in seq.folders:
		for id in f.get("items", []):
			in_folder[String(id)] = true
	for f in seq.folders:
		var key := folder_key(str(f.get("name", "")))
		_add({"kind": "folder", "folder": f, "depth": 0, "h": binding_h, "lanes": 0, "label": str(f.get("name", ""))})
		if not _open(key, not collapsed.has(key)):
			continue
		var ids: Array = (f.get("items", []) as Array).map(func(x): return String(x))
		for b in seq.bindings:
			if b != null and ids.has(String(b.id)):
				_add_binding(b, 1, false, false, pins, true)
	for b in seq.bindings:
		if b != null and not in_folder.has(String(b.id)):
			_add_binding(b, 0, false, false, pins, true)


var _pinned := false


## The colour label of a row (Color(0, 0, 0, 0) for none): a folder's colour, the label of its
## binding / track (sequence.labels by id). Rows under a labelled row do not repeat it.
static func label_color(seq: CineSequence, r: Dictionary) -> Color:
	if seq == null:
		return Color(0, 0, 0, 0)
	if r.kind == "folder" and r.folder != null:
		return r.folder.get("color", Color(0, 0, 0, 0))
	var obj: Resource = r.binding if r.kind == "binding" else (r.track if r.kind == "track" else null)
	if obj != null:
		return seq.labels.get(obj.id, Color(0, 0, 0, 0))
	return Color(0, 0, 0, 0)


## The collapsed key of a folder row.
static func folder_key(folder_name: String) -> String:
	return "folder:" + folder_name


func _add_single(t: CineTrack, off: bool, frozen: bool) -> void:
	off = off or not t.enabled
	_add({"kind": "track", "track": t, "depth": 0, "h": thumb_h, "lanes": 1, "single": true,
			"off": off, "frozen": frozen or off or t.locked})


## pins: pinned objects; outside the pinned block they are left out of the list.
func _add_binding(b: CineBinding, depth: int, off: bool, frozen: bool, pins: Array, top := false) -> void:
	if b == null or (not _pinned and pins.has(b)):
		return
	off = off or not b.enabled
	frozen = frozen or off or b.locked
	_add({"kind": "binding", "binding": b, "depth": depth, "h": binding_h, "lanes": 0, "off": off,
			"frozen": frozen, "top": top})
	if not _open(b, not collapsed.has(b)):
		return
	_add_node(b, _track_tree(b, b.tracks.filter(func(t): return t != null and (_pinned or not pins.has(t)))),
			depth + 1, off, frozen)
	for c in b.children:
		_add_binding(c, depth + 1, off, frozen, pins)


## Class and inspector group of every track of a binding (groups_fn), {order: [], of: {}} without.
func _groups_of(b: CineBinding) -> Dictionary:
	var g: Variant = groups_fn.call(b) if groups_fn.is_valid() and b != null else null
	return g if g is Dictionary else {"order": [], "of": {}}


## The class / inspector group path of a track ([] for none): tracks with the same path are
## siblings in the outliner.
func path_of(b: CineBinding, t: CineTrack) -> Array:
	return _groups_of(b).of.get(t, [])


## Index delta in binding.tracks that moves t one place up (dir -1) / down (1) among the rows it
## shows with (the tracks with the same path), 0 when it is the first / last of them.
func sibling_delta(b: CineBinding, t: CineTrack, dir: int) -> int:
	var of: Dictionary = _groups_of(b).of
	var i := b.tracks.find(t)
	var j := i + dir
	while i >= 0 and j >= 0 and j < b.tracks.size():
		if of.get(b.tracks[j], []) == of.get(t, []):
			return j - i
		j += dir
	return 0


## The tracks as a tree of classes and inspector groups: {path, tracks (all below), items}. An item
## is a track or such a node, in track order; the classes in the inspector's order, after the tracks
## that have none.
func _track_tree(b: CineBinding, tracks: Array) -> Dictionary:
	var g := _groups_of(b)
	var top := {"path": [], "tracks": tracks, "items": []}
	var nodes := {"": top}
	for t in tracks:
		var path: Array = g.of.get(t, [])
		var node := top
		for i in path.size():
			var p: Array = path.slice(0, i + 1)
			var key := "/".join(PackedStringArray(p))
			if not nodes.has(key):
				nodes[key] = {"path": p, "tracks": [], "items": []}
				node.items.append(nodes[key])
			node = nodes[key]
			node.tracks.append(t)
		node.items.append(t)
	var loose: Array = top.items.filter(func(x): return x is CineTrack)
	var classes: Array = top.items.filter(func(x): return x is Dictionary)
	var ordered: Array = []
	for c in g.order:
		ordered.append_array(classes.filter(func(x): return x.path[0] == c))
	ordered.append_array(classes.filter(func(x): return not g.order.has(x.path[0])))
	top.items = loose + ordered
	return top


func _add_node(b: CineBinding, node: Dictionary, depth: int, off: bool, frozen: bool) -> void:
	for x in node.items:
		if x is CineTrack:
			_add_track(b, x, depth, off, frozen, node.path)
			continue
		_add({"kind": "category", "binding": b, "depth": depth, "h": lane_h, "lanes": 0, "off": off,
				"frozen": frozen, "label": x.path.back(), "path": x.path, "tracks": x.tracks})
		if _open(category_key(b, x.path), not collapsed.has(category_key(b, x.path))):
			_add_node(b, x, depth + 1, off, frozen)


## The collapsed key of a class / inspector group row.
static func category_key(b: CineBinding, path: Array) -> String:
	return "path:%d|%s" % [b.get_instance_id(), "/".join(PackedStringArray(path))]


func _add_track(b: CineBinding, t: CineTrack, depth: int, off: bool, frozen: bool, path := []) -> void:
	off = off or not t.enabled
	frozen = frozen or off or t.locked
	var f := {"off": off, "frozen": frozen, "path": path}
	var lanes := lane_count(t)
	if is_laned(t) and _open(t, not collapsed.has(t)):
		_add(_with(f, {"kind": "track", "binding": b, "track": t, "depth": depth, "h": lane_h, "lanes": 0, "laned": true}))
		for i in lanes:
			_add(_with(f, {"kind": "subtrack", "binding": b, "track": t, "depth": depth + 1, "h": lane_h, "lanes": 1,
					"lane": i, "label": "Track %d" % (i + 1)}))
		return
	if is_laned(t):
		# Collapsed: one row, the sub tracks' clips merged into spans (merged_spans).
		_add(_with(f, {"kind": "track", "binding": b, "track": t, "depth": depth, "h": lane_h, "lanes": 1,
				"merged": true}))
		return
	_add(_with(f, {"kind": "track", "binding": b, "track": t, "depth": depth, "h": lane_h * lanes, "lanes": lanes}))
	if not _open(t, expanded.has(t)):
		return
	var entries := channel_entries(t)
	var i := 0
	while i < entries.size():
		var e: Dictionary = entries[i]
		if e.group == "":
			_add(_with(f, {"kind": "channel", "binding": b, "track": t, "channel": e.name, "depth": depth + 1,
					"h": channel_h, "lanes": 1, "label": e.label}))
			i += 1
			continue
		var members: Array = []
		while i < entries.size() and entries[i].group == e.group:
			members.append(entries[i])
			i += 1
		_add(_with(f, {"kind": "group", "binding": b, "track": t, "depth": depth + 1, "h": channel_h, "lanes": 1,
				"group": e.group, "label": e.group, "channels": members.map(func(m): return m.name)}))
		if _open("%d|g:%s" % [t.get_instance_id(), e.group], expanded.has(group_key(t, e.group))):
			for m in members:
				_add(_with(f, {"kind": "channel", "binding": b, "track": t, "channel": m.name, "depth": depth + 2,
						"h": channel_h, "lanes": 1, "group": e.group, "label": m.label}))


## The user's state of a row (state), opened while filtering (row_key key).
func _open(key: Variant, state: bool) -> bool:
	return state or _all_open or _force_open.has(key)


static func _with(flags: Dictionary, r: Dictionary) -> Dictionary:
	r.merge(flags)
	return r


func _add(r: Dictionary) -> void:
	for k in ROW_DEFAULTS:
		if not r.has(k):
			r[k] = ROW_DEFAULTS[k]
	for k in ["channels", "path", "tracks"]:
		if not r.has(k):
			r[k] = []
	r["y"] = height
	r["pinned"] = _pinned
	height += r.h
	rows.append(r)


const ROW_DEFAULTS := {"binding": null, "track": null, "channel": &"", "laned": false, "lane": -1,
		"group": "", "label": "", "single": false, "merged": false, "off": false, "frozen": false, "pin_root": false,
		"top": false, "folder": null}


# --- structure helpers ----------------------------------------------------------------------------

## Object -> the binding that holds it: a track -> its binding, a binding -> its parent binding.
## Master tracks and top level bindings are not in the map.
static func parent_map(seq: CineSequence) -> Dictionary:
	var out := {}
	for b in seq.all_bindings():
		for t in b.tracks:
			if t != null:
				out[t] = b
		for c in b.children:
			if c != null:
				out[c] = b
	return out


## Bindings above obj, outermost first (a track's own binding last).
static func chain_of(obj: Object, parents: Dictionary) -> Array:
	var out: Array = []
	var p: Variant = parents.get(obj)
	while p != null:
		out.push_front(p)
		p = parents.get(p)
	return out


## The pins of the sequence that are still in it and not inside another pinned binding, in order.
static func pin_roots(seq: CineSequence, parents: Dictionary) -> Array:
	var out: Array = []
	for p in seq.pins:
		if p == null or out.has(p):
			continue
		if not (parents.has(p) or (p is CineTrack and seq.master_tracks.has(p))
				or (p is CineBinding and seq.bindings.has(p))):
			continue
		var inside := false
		for b in chain_of(p, parents):
			if seq.pins.has(b):
				inside = true
				break
		if not inside:
			out.append(p)
	return out


## True when the track cannot be edited: locked or disabled, itself or a binding above it.
static func is_frozen(seq: CineSequence, t: CineTrack) -> bool:
	if t == null:
		return false
	if t.locked or not t.enabled:
		return true
	for b in chain_of(t, parent_map(seq)):
		if b.locked or not b.enabled:
			return true
	return false


# --- expand / collapse ----------------------------------------------------------------------------

## Opens (open = true) or closes a binding or track and everything under it: child bindings,
## tracks, laned tracks, channel groups.
func set_open(obj: Object, open: bool) -> void:
	if obj is CineBinding:
		_set_flag(collapsed, obj, not open)
		var of: Dictionary = _groups_of(obj).of
		for t in of:
			for i in of[t].size():
				_set_flag(collapsed, category_key(obj, of[t].slice(0, i + 1)), not open)
		for t in obj.tracks:
			if t != null:
				set_open(t, open)
		for c in obj.children:
			set_open(c, open)
	elif obj is CineTrack:
		if is_single(obj):
			return
		if is_laned(obj):
			_set_flag(collapsed, obj, not open)
			return
		if not has_channels(obj):
			return
		_set_flag(expanded, obj, open)
		var groups := {}
		for e in channel_entries(obj):
			if e.group != "":
				groups[e.group] = true
		for g in groups:
			_set_flag(expanded, group_key(obj, g), open)


## Opens or closes every row of the sequence (the Master header included).
func set_all_open(seq: CineSequence, open: bool) -> void:
	_set_flag(collapsed, &"__master", not open)
	for f in seq.folders:
		_set_flag(collapsed, folder_key(str(f.get("name", ""))), not open)
	for t in seq.master_tracks:
		if t != null:
			set_open(t, open)
	for b in seq.bindings:
		if b != null:
			set_open(b, open)


static func _set_flag(set: Dictionary, key: Variant, on: bool) -> void:
	if on:
		set[key] = true
	else:
		set.erase(key)


# --- key times ------------------------------------------------------------------------------------

## Sequence times of the keys of a track (channel keys and item keys inside their section), sorted,
## without duplicates. channel: only the keys of that channel. lane >= 0: only the sections of that
## section row (a sub track).
static func key_times(t: CineTrack, channel := &"", lane := -1) -> Array:
	var seen := {}
	for s in t.sections:
		if s == null or (lane >= 0 and s.row != lane):
			continue
		var locals: Array = []
		if channel != &"":
			if s.channels.has(channel):
				locals.append_array(Array(s.channels[channel].times))
		else:
			for c in s.channels.values():
				locals.append_array(Array(c.times))
			for it in s.items:
				locals.append(float(it.get("t", 0.0)))
		for lt in locals:
			var st := s.start + (float(lt) - s.clip_in) / (s.rate if absf(s.rate) > 1e-9 else 1.0)
			if st >= s.start - 1e-4 and st <= s.end + 1e-4:
				seen[snappedf(st, 1e-6)] = true
	var out := seen.keys()
	out.sort()
	return out


# --- screen coordinates ---------------------------------------------------------------------------

## Top of row i on screen (0 = top of the row area) with the rows scrolled by scroll.
func screen_y(i: int, scroll: float) -> float:
	var r: Dictionary = rows[i]
	return float(r.y) if r.pinned else float(r.y) - scroll


## Row at a screen y (0 = top of the row area), -1 for none.
func row_at_screen(y: float, scroll: float) -> int:
	if y < pinned_h:
		return row_at(y)
	return row_at(y + scroll)


## Key of a channel group in `expanded`.
static func group_key(t: CineTrack, group: String) -> String:
	return "%d/%s" % [t.get_instance_id(), group]


## True for the Camera Cut track: one row (no sub rows, no section rows, no channels), its cuts
## drawn as thumbnails of what the camera sees.
static func is_single(t: CineTrack) -> bool:
	return t is CineCameraCutTrack


## True for a track type registered with `lanes`: clips on sub tracks.
static func is_laned(t: CineTrack) -> bool:
	return bool(CineRegistry.track_info(t.type_name()).get("lanes", false))


## Section rows of a track: the highest row in use, and for a laned track the sub tracks the user
## added (track.settings.lanes).
static func lane_count(t: CineTrack) -> int:
	var lanes := 1
	if is_single(t):
		return lanes
	if is_laned(t):
		lanes = maxi(lanes, int(t.settings.get("lanes", 1)))
	for s in t.sections:
		if s != null:
			lanes = maxi(lanes, s.row + 1)
	return lanes


## Channels of a track in row order: [{name: StringName, label: String, group: String}]. The
## declared ones (with their group and label), then any other found in its sections.
## Channels in the track's removed_channels are left out.
static func channel_entries(t: CineTrack) -> Array:
	var out: Array = []
	var seen := {}
	for c in t.channels():
		var n := StringName(c.name)
		seen[n] = true
		if t.removed_channels.has(String(n)):
			continue
		out.append({"name": n, "label": str(c.get("label", n)), "group": str(c.get("group", ""))})
	for s in t.sections:
		if s == null:
			continue
		for n in s.channels:
			var sn := StringName(n)
			if not seen.has(sn):
				seen[sn] = true
				out.append({"name": sn, "label": String(sn), "group": ""})
	return out


## What the "+" (channels) menu of a track row (group == "") or of a group row lists:
## [{label, names (channel names), present}]. A track with groups lists its groups, other tracks
## their channels; a group lists its channels. present: every name of it has a row.
static func channel_menu(t: CineTrack, group := "") -> Array:
	var out: Array = []
	var shown := {}
	for e in channel_entries(t):
		shown[e.name] = true
	var decl: Array = []
	for c in t.channels():
		decl.append({"name": StringName(c.name), "label": str(c.get("label", c.name)), "group": str(c.get("group", ""))})
	for e in channel_entries(t):
		if not decl.any(func(d): return d.name == e.name):
			decl.append(e)
	var groups := {}
	for d in decl:
		if group != "":
			if d.group == group:
				out.append({"label": d.label, "names": [d.name], "present": shown.has(d.name)})
		elif d.group != "":
			if not groups.has(d.group):
				groups[d.group] = {"label": d.group, "names": [], "present": true}
				out.append(groups[d.group])
			groups[d.group].names.append(d.name)
			groups[d.group].present = groups[d.group].present and shown.has(d.name)
		else:
			out.append({"label": d.label, "names": [d.name], "present": shown.has(d.name)})
	return out


## True when the "+" (channels) menu of the track row has something to choose from: two entries or
## more (a one value track keeps its channel).
static func has_channel_menu(t: CineTrack) -> bool:
	return not is_laned(t) and not is_single(t) and channel_menu(t).size() >= 2


## Channel names of a track: the declared ones, then any other found in its sections.
static func channel_names(t: CineTrack) -> Array:
	return channel_entries(t).map(func(e): return e.name)


## True when the track's channels are in groups (Transform > Position > X): its key buttons are
## on the channel rows, not on the track row.
static func has_groups(t: CineTrack) -> bool:
	return channel_entries(t).any(func(e): return e.group != "")


## True when the track has numeric keys that a channel sub row can show.
static func has_channels(t: CineTrack) -> bool:
	return not channel_names(t).is_empty()


## Time spans covered by any section of a track, overlapping / touching ones merged, in order:
## [[start, end], ...]. What a collapsed laned track row draws.
static func merged_spans(t: CineTrack) -> Array:
	var spans: Array = []
	for s in t.sections:
		if s != null:
			spans.append([s.start, s.end])
	spans.sort_custom(func(a, b): return a[0] < b[0])
	var out: Array = []
	for sp in spans:
		if not out.is_empty() and sp[0] <= out.back()[1] + 1e-6:
			out.back()[1] = maxf(out.back()[1], sp[1])
		else:
			out.append([sp[0], sp[1]])
	return out


## Sections drawn in a row, in drawing order (a later start is drawn over an earlier one).
static func row_sections(r: Dictionary) -> Array:
	var out: Array = []
	if (r.kind != "track" and r.kind != "subtrack") or r.laned or r.get("merged", false) or r.get("off", false):
		return out
	for s in r.track.sections:
		if s != null and (r.kind == "track" or s.row == r.lane):
			out.append(s)
	out.sort_custom(func(a, b): return a.start < b.start)
	return out


## Background tier of a row: 0 for a top level row (depth 0: bindings, the Master header, pinned
## roots, the Camera Cut row), 1 for the rows right below one (depth 1), 2 for everything deeper.
## The outliner and the timeline shade them bright, less bright, dark.
static func tier(r: Dictionary) -> int:
	return mini(int(r.depth), 2)


## True when the row can be pinned: a top level row (depth 0) or a master track. Rows under a
## binding (its tracks, child bindings) have no pin.
static func can_pin(r: Dictionary) -> bool:
	if r.kind != "binding" and r.kind != "track":
		return false
	return int(r.depth) == 0 or r.get("top", false) or (r.kind == "track" and r.binding == null)


func row_at(y: float) -> int:
	for i in rows.size():
		var r: Dictionary = rows[i]
		if y >= r.y and y < r.y + r.h:
			return i
	return -1


## Row of a track (channel == &"") or of one of its channels.
func index_of_track(t: CineTrack, channel := &"") -> int:
	for i in rows.size():
		var r: Dictionary = rows[i]
		if r.track != t or r.channel != channel:
			continue
		if (channel == &"" and r.kind == "track") or (channel != &"" and r.kind == "channel"):
			return i
	return -1


func index_of_binding(b: CineBinding) -> int:
	for i in rows.size():
		if rows[i].kind == "binding" and rows[i].binding == b:
			return i
	return -1
