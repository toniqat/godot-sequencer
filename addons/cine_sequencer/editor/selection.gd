@tool
extends RefCounted
## Selection state of the sequencer panel (keys, sections, markers, the focused row) and the key
## clipboard. Pure data code, unit tested. Editor only, no class_name.
##
## A key: {track: CineTrack, section: CineSection, t: float (section local), channel: StringName
## (&"" = every channel of the section that has a key at t), item: bool (an item key, not a
## channel key)}.

signal changed


## A set of keys with same_key() as its equality: has() looks at a few buckets, not at every key.
class KeySet:
	extends RefCounted
	const BUCKET := 1e-4   # same_key()'s tolerance: an equal key is in the same or the next bucket
	var _map: Dictionary = {}

	func _init(from: Array = []) -> void:
		for k in from:
			add(k)

	func add(k: Dictionary) -> void:
		var id := [k.section, k.channel, k.item, floori(float(k.t) / BUCKET)]
		if _map.has(id):
			_map[id].append(float(k.t))
		else:
			_map[id] = [float(k.t)]

	func has(k: Dictionary) -> bool:
		if _map.is_empty():
			return false
		var t := float(k.t)
		var b := floori(t / BUCKET)
		for i in [b, b - 1, b + 1]:
			for x in _map.get([k.section, k.channel, k.item, i], []):
				if absf(x - t) < BUCKET:
					return true
		return false


const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")

## Assign a new array to change it from outside (the lookup of has_key() follows the assignment).
var keys: Array = []:
	set(v):
		keys = v
		_set = null
var _set: KeySet                  # keys as a set, made on use
var sections: Array = []          # CineSection
var markers: Array = []           # CineMarker
## Last clicked row target: a CineTrack, a CineBinding or null. Setting track clears sub and folder.
var track: CineTrack:
	set(v):
		track = v
		sub = ""
		tracks = []
		folder = null
var binding: CineBinding
## The clicked folder row (no track and no binding then).
var folder: CineFolder
## The sub row of `track` that was clicked (Rows.sub_key: a channel group, a channel, a sub track),
## "" for the track row itself. Without a track: the class / inspector group row of `binding`.
var sub := ""
## The tracks of that class / inspector group row (the curve editor shows only theirs).
var tracks: Array = []
## Copied keys: [{track, channel, item, dt (seconds after the first copied key), data}]
var clipboard: Array = []


static func key(t: CineTrack, s: CineSection, local_t: float, ch := &"", is_item := false) -> Dictionary:
	return {"track": t, "section": s, "t": local_t, "channel": ch, "item": is_item}


static func same_key(a: Dictionary, b: Dictionary) -> bool:
	return a.section == b.section and a.channel == b.channel and a.item == b.item \
			and absf(float(a.t) - float(b.t)) < 1e-4


func has_key(k: Dictionary) -> bool:
	if _set == null:
		_set = KeySet.new(keys)
	return _set.has(k)


func add_key(k: Dictionary) -> void:
	add_keys([k])


## Adds several keys, one change signal.
func add_keys(ks: Array) -> void:
	for k in ks:
		if not has_key(k):
			keys.append(k)
			_set.add(k)
	changed.emit()


func toggle_key(k: Dictionary) -> void:
	for i in keys.size():
		if same_key(keys[i], k):
			keys.remove_at(i)
			_set = null
			changed.emit()
			return
	keys.append(k)
	_set = null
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
	_set = null
	sections.clear()
	markers.clear()
	if emit:
		changed.emit()


## True when row r (a rows.gd row) is the focused row: the track row, one of its sub rows (by
## sub), or a binding row while no track is focused.
func row_selected(r: Dictionary) -> bool:
	match r.kind:
		"folder":
			return r.folder == folder and track == null and binding == null
		"binding":
			return r.binding == binding and track == null and sub == ""
		"category":
			return r.binding == binding and track == null and Rows.sub_key(r) == sub
		"track", "group", "channel", "subtrack":
			return r.track == track and track != null and Rows.sub_key(r) == sub
	return false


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
	if folder != null and not seq.all_folders().has(folder):
		folder = null
