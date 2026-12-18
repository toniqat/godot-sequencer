@tool
extends RefCounted
## Row layout shared by the outliner and the timeline: master tracks first, then bindings with their
## tracks (children bindings nested), and the channel sub rows of expanded tracks.
## Pure data code (no editor API), unit tested. Editor only, no class_name.
##
## A row: {kind: "master" | "binding" | "track" | "channel", binding: CineBinding or null,
## track: CineTrack or null, channel: StringName, depth: int, y: float, h: float, lanes: int}
## lanes: section rows of a track (CineSection.row + 1), each LANE_H high.

const BINDING_H := 24.0
const LANE_H := 22.0
const CHANNEL_H := 18.0
const HEADER_H := 20.0

var rows: Array = []
var height := 0.0
## Objects (bindings, tracks) the user collapsed / expanded. Bindings start expanded, tracks collapsed.
var collapsed: Dictionary = {}
var expanded: Dictionary = {}


func build(seq: CineSequence) -> void:
	rows.clear()
	height = 0.0
	if seq == null:
		return
	if not seq.master_tracks.is_empty():
		_add({"kind": "master", "binding": null, "track": null, "channel": &"", "depth": 0, "h": HEADER_H, "lanes": 0})
		if not collapsed.has(&"__master"):
			for t in seq.master_tracks:
				if t != null:
					_add_track(null, t, 1)
	for b in seq.bindings:
		_add_binding(b, 0)


func _add_binding(b: CineBinding, depth: int) -> void:
	if b == null:
		return
	_add({"kind": "binding", "binding": b, "track": null, "channel": &"", "depth": depth, "h": BINDING_H, "lanes": 0})
	if collapsed.has(b):
		return
	for t in b.tracks:
		if t != null:
			_add_track(b, t, depth + 1)
	for c in b.children:
		_add_binding(c, depth + 1)


func _add_track(b: CineBinding, t: CineTrack, depth: int) -> void:
	var lanes := 1
	for s in t.sections:
		if s != null:
			lanes = maxi(lanes, s.row + 1)
	_add({"kind": "track", "binding": b, "track": t, "channel": &"", "depth": depth, "h": LANE_H * lanes, "lanes": lanes})
	if expanded.has(t):
		for n in channel_names(t):
			_add({"kind": "channel", "binding": b, "track": t, "channel": n, "depth": depth + 1, "h": CHANNEL_H, "lanes": 1})


func _add(r: Dictionary) -> void:
	r["y"] = height
	height += r.h
	rows.append(r)


## Channel names of a track: the declared ones, then any other found in its sections.
static func channel_names(t: CineTrack) -> Array:
	var out: Array = []
	for c in t.channels():
		out.append(StringName(c.name))
	for s in t.sections:
		if s == null:
			continue
		for n in s.channels:
			if not out.has(StringName(n)):
				out.append(StringName(n))
	return out


## True when the track has numeric keys that a channel sub row can show.
static func has_channels(t: CineTrack) -> bool:
	return not channel_names(t).is_empty()


func row_at(y: float) -> int:
	for i in rows.size():
		var r: Dictionary = rows[i]
		if y >= r.y and y < r.y + r.h:
			return i
	return -1


func index_of_track(t: CineTrack, channel := &"") -> int:
	for i in rows.size():
		if rows[i].track == t and rows[i].kind != "binding" and rows[i].channel == channel:
			return i
	return -1


func index_of_binding(b: CineBinding) -> int:
	for i in rows.size():
		if rows[i].kind == "binding" and rows[i].binding == b:
			return i
	return -1
