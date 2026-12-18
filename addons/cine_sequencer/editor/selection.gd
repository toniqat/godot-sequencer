@tool
extends RefCounted
## Selection state of the sequencer panel (keys, sections, markers, the focused row) and the key
## clipboard. Pure data code, unit tested. Editor only, no class_name.
##
## A key: {track: CineTrack, section: CineSection, t: float (section local), channel: StringName
## (&"" = every channel of the section that has a key at t), item: bool (an item key, not a
## channel key)}.

signal changed

var keys: Array = []
var sections: Array = []          # CineSection
var markers: Array = []           # CineMarker
## Last clicked row target: a CineTrack, a CineBinding or null.
var track: CineTrack
var binding: CineBinding
## Copied keys: [{track, channel, item, dt (seconds after the first copied key), data}]
var clipboard: Array = []


static func key(t: CineTrack, s: CineSection, local_t: float, ch := &"", is_item := false) -> Dictionary:
	return {"track": t, "section": s, "t": local_t, "channel": ch, "item": is_item}


static func same_key(a: Dictionary, b: Dictionary) -> bool:
	return a.section == b.section and a.channel == b.channel and a.item == b.item \
			and absf(float(a.t) - float(b.t)) < 1e-4


func has_key(k: Dictionary) -> bool:
	for x in keys:
		if same_key(x, k):
			return true
	return false


func add_key(k: Dictionary) -> void:
	if not has_key(k):
		keys.append(k)
	changed.emit()


func toggle_key(k: Dictionary) -> void:
	for i in keys.size():
		if same_key(keys[i], k):
			keys.remove_at(i)
			changed.emit()
			return
	keys.append(k)
	changed.emit()


func set_keys(ks: Array) -> void:
	keys = ks.duplicate()
	changed.emit()


func select_section(s: CineSection, additive := false) -> void:
	if not additive:
		clear(false)
	if not sections.has(s):
		sections.append(s)
	changed.emit()


func toggle_section(s: CineSection) -> void:
	if sections.has(s):
		sections.erase(s)
	else:
		sections.append(s)
	changed.emit()


func select_marker(m: CineMarker, additive := false) -> void:
	if not additive:
		clear(false)
	if not markers.has(m):
		markers.append(m)
	changed.emit()


func clear(emit := true) -> void:
	keys.clear()
	sections.clear()
	markers.clear()
	if emit:
		changed.emit()


func is_empty() -> bool:
	return keys.is_empty() and sections.is_empty() and markers.is_empty()


## Drops selected things that no longer exist in the sequence (after undo or a reload).
func prune(seq: CineSequence) -> void:
	if seq == null:
		clear()
		return
	var live := {}
	for b in seq.all_bindings():
		for t in b.tracks:
			if t != null:
				for s in t.sections:
					live[s] = t
	for t in seq.master_tracks:
		if t != null:
			for s in t.sections:
				live[s] = t
	keys = keys.filter(func(k): return live.has(k.section) and live[k.section] == k.track)
	sections = sections.filter(func(s): return live.has(s))
	markers = markers.filter(func(m): return seq.markers.has(m))
	if track != null and seq.find_track(track.id) != track:
		track = null
	if binding != null and not seq.all_bindings().has(binding):
		binding = null
