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

const BINDING_H := 36.0
const LANE_H := 34.0
const CHANNEL_H := 29.0
const HEADER_H := 31.0
## Height of the Camera Cut row (its thumbnails).
const THUMB_H := 77.0

var rows: Array = []
var height := 0.0
## Objects (bindings, tracks) the user collapsed / expanded. Bindings and laned tracks start
## expanded, the channels of a track and channel groups (keyed by group_key) collapsed.
var collapsed: Dictionary = {}
var expanded: Dictionary = {}


func build(seq: CineSequence) -> void:
	rows.clear()
	height = 0.0
	if seq == null:
		return
	var others: Array = []
	for t in seq.master_tracks:
		if t == null:
			continue
		if is_single(t):
			_add({"kind": "track", "track": t, "depth": 0, "h": THUMB_H, "lanes": 1, "single": true})
		else:
			others.append(t)
	if not others.is_empty():
		_add({"kind": "master", "depth": 0, "h": HEADER_H, "lanes": 0})
		if not collapsed.has(&"__master"):
			for t in others:
				_add_track(null, t, 1)
	for b in seq.bindings:
		_add_binding(b, 0)


func _add_binding(b: CineBinding, depth: int) -> void:
	if b == null:
		return
	_add({"kind": "binding", "binding": b, "depth": depth, "h": BINDING_H, "lanes": 0})
	if collapsed.has(b):
		return
	for t in b.tracks:
		if t != null:
			_add_track(b, t, depth + 1)
	for c in b.children:
		_add_binding(c, depth + 1)


func _add_track(b: CineBinding, t: CineTrack, depth: int) -> void:
	var lanes := lane_count(t)
	if is_laned(t) and not collapsed.has(t):
		_add({"kind": "track", "binding": b, "track": t, "depth": depth, "h": LANE_H, "lanes": 0, "laned": true})
		for i in lanes:
			_add({"kind": "subtrack", "binding": b, "track": t, "depth": depth + 1, "h": LANE_H, "lanes": 1,
					"lane": i, "label": "Track %d" % (i + 1)})
		return
	_add({"kind": "track", "binding": b, "track": t, "depth": depth, "h": LANE_H * lanes, "lanes": lanes})
	if not expanded.has(t):
		return
	var entries := channel_entries(t)
	var i := 0
	while i < entries.size():
		var e: Dictionary = entries[i]
		if e.group == "":
			_add({"kind": "channel", "binding": b, "track": t, "channel": e.name, "depth": depth + 1,
					"h": CHANNEL_H, "lanes": 1, "label": e.label})
			i += 1
			continue
		var members: Array = []
		while i < entries.size() and entries[i].group == e.group:
			members.append(entries[i])
			i += 1
		_add({"kind": "group", "binding": b, "track": t, "depth": depth + 1, "h": CHANNEL_H, "lanes": 1,
				"group": e.group, "label": e.group, "channels": members.map(func(m): return m.name)})
		if expanded.has(group_key(t, e.group)):
			for m in members:
				_add({"kind": "channel", "binding": b, "track": t, "channel": m.name, "depth": depth + 2,
						"h": CHANNEL_H, "lanes": 1, "group": e.group, "label": m.label})


func _add(r: Dictionary) -> void:
	for k in ROW_DEFAULTS:
		if not r.has(k):
			r[k] = ROW_DEFAULTS[k]
	if not r.has("channels"):
		r["channels"] = []
	r["y"] = height
	height += r.h
	rows.append(r)


const ROW_DEFAULTS := {"binding": null, "track": null, "channel": &"", "laned": false, "lane": -1,
		"group": "", "label": "", "single": false}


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
	if (r.kind != "track" and r.kind != "subtrack") or r.laned:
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
