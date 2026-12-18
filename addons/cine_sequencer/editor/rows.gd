@tool
extends RefCounted
## Row layout shared by the outliner and the timeline: master tracks first, then bindings with their
## tracks (children bindings nested), and under an expanded track its channel groups and channels
## (Transform > Position > X). A track type registered with `lanes` shows as a header row with one
## "subtrack" row per section row (the top one wins when clips overlap).
## Pure data code (no editor API), unit tested. Editor only, no class_name.
##
## A row: {kind: "master" | "binding" | "track" | "subtrack" | "group" | "channel",
## binding: CineBinding or null, track: CineTrack or null, channel: StringName, depth: int,
## y: float, h: float, lanes: int, laned: bool, lane: int, group: String, label: String,
## channels: Array}
## lanes: section rows drawn in a track row (CineSection.row + 1), each LANE_H high; 0 for the
## header of a laned track (its sections are in the subtrack rows). lane: the section row of a
## subtrack row. group / channels: name and channel names of a group row. label: row text of a
## group or channel row. single: the Camera Cut track, one row of THUMB_H at the very top (outside
## the master header) with no sub rows: every cut on it, drawn as camera thumbnails.
## off: the row's track or binding is disabled, itself or through a binding above it (nothing is
## drawn or edited on it). frozen: off or locked, itself or above (keys and sections stay as they
## are). pinned: the row is in the pinned block at the top (sequence.pins: a pinned binding brings
## its tracks and children); pin_root: the pinned binding / track itself.
##
## Pinned rows come first (y from 0 to pinned_h) and do not scroll; the other rows start at
## pinned_h and scroll under them. screen_y() / row_at_screen() convert with the scroll offset.

const BINDING_H := 36.0
const LANE_H := 34.0
const CHANNEL_H := 29.0
const HEADER_H := 31.0
## Height of the Camera Cut row (its thumbnails).
const THUMB_H := 77.0

var rows: Array = []
var height := 0.0
## Height of the pinned block at the top (0 when nothing is pinned).
var pinned_h := 0.0
## Objects (bindings, tracks) the user collapsed / expanded. Bindings and laned tracks start
## expanded, the channels of a track and channel groups (keyed by group_key) collapsed.
var collapsed: Dictionary = {}
var expanded: Dictionary = {}


func build(seq: CineSequence) -> void:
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
		_add({"kind": "master", "depth": 0, "h": HEADER_H, "lanes": 0})
		if not collapsed.has(&"__master"):
			for t in others:
				_add_track(null, t, 1, false, false)
	for b in seq.bindings:
		_add_binding(b, 0, false, false, pins)


var _pinned := false


func _add_single(t: CineTrack, off: bool, frozen: bool) -> void:
	off = off or not t.enabled
	_add({"kind": "track", "track": t, "depth": 0, "h": THUMB_H, "lanes": 1, "single": true,
			"off": off, "frozen": frozen or off or t.locked})


## pins: pinned objects; outside the pinned block they are left out of the list.
func _add_binding(b: CineBinding, depth: int, off: bool, frozen: bool, pins: Array) -> void:
	if b == null or (not _pinned and pins.has(b)):
		return
	off = off or not b.enabled
	frozen = frozen or off or b.locked
	_add({"kind": "binding", "binding": b, "depth": depth, "h": BINDING_H, "lanes": 0, "off": off,
			"frozen": frozen})
	if collapsed.has(b):
		return
	for t in b.tracks:
		if t != null and (_pinned or not pins.has(t)):
			_add_track(b, t, depth + 1, off, frozen)
	for c in b.children:
		_add_binding(c, depth + 1, off, frozen, pins)


func _add_track(b: CineBinding, t: CineTrack, depth: int, off: bool, frozen: bool) -> void:
	off = off or not t.enabled
	frozen = frozen or off or t.locked
	var f := {"off": off, "frozen": frozen}
	var lanes := lane_count(t)
	if is_laned(t) and not collapsed.has(t):
		_add(_with(f, {"kind": "track", "binding": b, "track": t, "depth": depth, "h": LANE_H, "lanes": 0, "laned": true}))
		for i in lanes:
			_add(_with(f, {"kind": "subtrack", "binding": b, "track": t, "depth": depth + 1, "h": LANE_H, "lanes": 1,
					"lane": i, "label": "Track %d" % (i + 1)}))
		return
	_add(_with(f, {"kind": "track", "binding": b, "track": t, "depth": depth, "h": LANE_H * lanes, "lanes": lanes}))
	if not expanded.has(t):
		return
	var entries := channel_entries(t)
	var i := 0
	while i < entries.size():
		var e: Dictionary = entries[i]
		if e.group == "":
			_add(_with(f, {"kind": "channel", "binding": b, "track": t, "channel": e.name, "depth": depth + 1,
					"h": CHANNEL_H, "lanes": 1, "label": e.label}))
			i += 1
			continue
		var members: Array = []
		while i < entries.size() and entries[i].group == e.group:
			members.append(entries[i])
			i += 1
		_add(_with(f, {"kind": "group", "binding": b, "track": t, "depth": depth + 1, "h": CHANNEL_H, "lanes": 1,
				"group": e.group, "label": e.group, "channels": members.map(func(m): return m.name)}))
		if expanded.has(group_key(t, e.group)):
			for m in members:
				_add(_with(f, {"kind": "channel", "binding": b, "track": t, "channel": m.name, "depth": depth + 2,
						"h": CHANNEL_H, "lanes": 1, "group": e.group, "label": m.label}))


static func _with(flags: Dictionary, r: Dictionary) -> Dictionary:
	r.merge(flags)
	return r


func _add(r: Dictionary) -> void:
	for k in ROW_DEFAULTS:
		if not r.has(k):
			r[k] = ROW_DEFAULTS[k]
	if not r.has("channels"):
		r["channels"] = []
	r["y"] = height
	r["pinned"] = _pinned
	height += r.h
	rows.append(r)


const ROW_DEFAULTS := {"binding": null, "track": null, "channel": &"", "laned": false, "lane": -1,
		"group": "", "label": "", "single": false, "off": false, "frozen": false, "pin_root": false}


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
## without duplicates.
static func key_times(t: CineTrack) -> Array:
	var seen := {}
	for s in t.sections:
		if s == null:
			continue
		var locals: Array = []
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
static func channel_entries(t: CineTrack) -> Array:
	var out: Array = []
	var seen := {}
	for c in t.channels():
		var n := StringName(c.name)
		seen[n] = true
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


## Channel names of a track: the declared ones, then any other found in its sections.
static func channel_names(t: CineTrack) -> Array:
	return channel_entries(t).map(func(e): return e.name)


## True when the track has numeric keys that a channel sub row can show.
static func has_channels(t: CineTrack) -> bool:
	return not channel_names(t).is_empty()


## Sections drawn in a row, in drawing order (a later start is drawn over an earlier one).
static func row_sections(r: Dictionary) -> Array:
	var out: Array = []
	if (r.kind != "track" and r.kind != "subtrack") or r.laned or r.get("off", false):
		return out
	for s in r.track.sections:
		if s != null and (r.kind == "track" or s.row == r.lane):
			out.append(s)
	out.sort_custom(func(a, b): return a.start < b.start)
	return out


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
