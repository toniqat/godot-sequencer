@tool
class_name CineSequence
extends Resource
## A cutscene asset: length, display fps, bindings with their tracks, master tracks and markers.
## Time is stored in seconds; fps is for display and snapping.

const FORMAT_VERSION := 1

@export var format_version: int = FORMAT_VERSION
@export var length: float = 5.0
@export var fps: int = 30
@export var bindings: Array[CineBinding] = []
## Camera cuts, subsequences, shots, master events, time.
@export var master_tracks: Array[CineTrack] = []
@export var markers: Array[CineMarker] = []
## Editor playback range (the runtime ignores it). Vector2(-1, -1) = whole sequence.
@export var play_range: Vector2 = Vector2(-1, -1)
## Editor selection range (I / O; the runtime ignores it): keys in it can be selected, playback can
## loop over it. Vector2(-1, -1) = none.
@export var selection_range: Vector2 = Vector2(-1, -1)
## Editor outliner folders (stage 8): [{name: String, color: Color, items: [binding id...]}], top
## level bindings grouped under a folder row, in this order. The runtime ignores it.
@export var folders: Array = []
## Editor colour labels (stage 8): binding or track id -> Color, a strip on the outliner row and a
## tint on the timeline lane. The runtime ignores it.
@export var labels: Dictionary = {}
## Editor outliner: bindings and tracks pinned to the top of the outliner, in display order. The
## runtime ignores it.
@export var pins: Array = []
## Scene this sequence was made to be previewed in (editor hint).
@export var preview_scene: String = ""
## Set by the editor on the first edited save. CineBuilder refuses to overwrite such a file.
@export var authored: bool = false


## Upgrades data written by an older format. Call after loading (CinePlayer does).
func migrate() -> void:
	if format_version < FORMAT_VERSION:
		_migrate(format_version)
		format_version = FORMAT_VERSION


func _migrate(_from: int) -> void:
	# No older formats yet. Add one step per version: if _from < 2: ...
	pass


func find_binding(binding_id: StringName) -> CineBinding:
	for b in all_bindings():
		if b.id == binding_id:
			return b
	return null


## Every binding, children included (depth first).
func all_bindings() -> Array[CineBinding]:
	var out: Array[CineBinding] = []
	for b in bindings:
		_collect(b, out)
	return out


func _collect(b: CineBinding, out: Array[CineBinding]) -> void:
	if b == null:
		return
	out.append(b)
	for c in b.children:
		_collect(c, out)


func find_track(track_id: StringName) -> CineTrack:
	for t in master_tracks:
		if t != null and t.id == track_id:
			return t
	for b in all_bindings():
		for t in b.tracks:
			if t != null and t.id == track_id:
				return t
	return null


func find_master(type_name: String) -> CineTrack:
	for t in master_tracks:
		if t != null and t.type_name() == type_name:
			return t
	return null


func find_marker(marker_name: StringName) -> CineMarker:
	for m in markers:
		if m != null and m.name == marker_name:
			return m
	return null


func add_marker(m: CineMarker) -> CineMarker:
	markers.append(m)
	markers.sort_custom(func(a, b): return a.time < b.time)
	return m


## Assigns ids to tracks that have none ("t1", "t2", ... in document order).
func ensure_ids() -> void:
	var used := {}
	var all: Array = []
	for b in all_bindings():
		all.append_array(b.tracks)
	all.append_array(master_tracks)
	for t in all:
		if t != null and t.id != &"":
			used[t.id] = true
	var n := 1
	for t in all:
		if t == null or t.id != &"":
			continue
		while used.has(StringName("t%d" % n)):
			n += 1
		t.id = StringName("t%d" % n)
		used[t.id] = true


## Frame snapping helper.
func snap(t: float) -> float:
	return round(t * fps) / float(fps)


var _time_warp: CineTimeWarp


## The clock of this sequence as a subsequence (its Time tracks, CineTimeWarp), rebuilt when they
## changed.
func time_warp() -> CineTimeWarp:
	var fp := CineTimeWarp.fingerprint_of(self)
	if _time_warp == null or _time_warp.fingerprint != fp or (fp == 0 and _time_warp.length != length):
		_time_warp = CineTimeWarp.build(self)
	return _time_warp
