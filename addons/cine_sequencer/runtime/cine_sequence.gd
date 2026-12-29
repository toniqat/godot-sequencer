@tool
@icon("res://addons/cine_sequencer/cine_sequence.svg")
class_name CineSequence
extends Resource
## A cutscene asset: length, display fps, bindings with their tracks, master tracks and markers.
## Time is stored in seconds; fps is for display and snapping.

const FORMAT_VERSION := 1

## What playback does at its end (DESIGN_RUNTIME 7.3). FINISH: the session closes. HOLD: it stays open at
## the end state. LOOP: again from the other end. PINGPONG: back and forth.
enum EndMode { FINISH, HOLD, LOOP, PINGPONG }

@export var format_version: int = FORMAT_VERSION
@export var length: float = 5.0
@export var fps: int = 30
## Used when a CinePlayer plays this sequence (CinePlayer.end_mode can override it). The editor preview
## and a Sub / Shot section that plays it do not read it.
@export var end_mode: EndMode = EndMode.FINISH
@export var bindings: Array[CineBinding] = []
## Camera cuts, subsequences, shots, master events, time.
@export var master_tracks: Array[CineTrack] = []
@export var markers: Array[CineMarker] = []
## Editor marker groups in display order: {name: String, visible: bool}. The name "" is the default
## group (always there, listed here only once it was hidden). Hiding is for the editor only: the
## gates of a hidden group still work.
@export var marker_groups: Array = []
## Editor playback range (the runtime ignores it). Vector2(-1, -1) = whole sequence.
@export var play_range: Vector2 = Vector2(-1, -1)
## Editor selection range (I / O; the runtime ignores it): keys in it can be selected, playback can
## loop over it. Vector2(-1, -1) = none.
@export var selection_range: Vector2 = Vector2(-1, -1)
## Outliner folders (CineFolder), top level ones in display order: they group top level bindings and
## master tracks. The runtime only reads their enable state. Older files hold dictionaries
## ({name, color, items: [binding id...]}): migrate() turns them into CineFolder.
@export var folders: Array = []
## Editor colour labels (stage 8): binding or track id -> Color, a strip on the outliner row and a
## tint on the timeline lane. The runtime ignores it.
@export var labels: Dictionary = {}
## Editor outliner: bindings, tracks and folders pinned to the top of the outliner, in display order. The
## runtime ignores it.
@export var pins: Array = []
## Scene this sequence was made to be previewed in (editor hint).
@export var preview_scene: String = ""
## Set by the editor on the first edited save. CineBuilder refuses to overwrite such a file.
@export var authored: bool = false


## Upgrades data written by an older format. Call after loading (CinePlayer does).
func migrate() -> void:
	_upgrade_folders()
	if format_version < FORMAT_VERSION:
		_migrate(format_version)
		format_version = FORMAT_VERSION


func _migrate(_from: int) -> void:
	# No older formats yet. Add one step per version: if _from < 2: ...
	pass


## Folders saved as dictionaries become CineFolder. Told by the data, not by format_version: a file
## does not store that field while it has its default value.
func _upgrade_folders() -> void:
	if not folders.any(func(f): return f is Dictionary):
		return
	var out: Array = []
	for f in folders:
		if not f is Dictionary:
			out.append(f)
			continue
		var n := CineFolder.make(str(f.get("name", "Folder")))
		n.color = f.get("color", Color(0, 0, 0, 0))
		var ids: Array = (f.get("items", []) as Array).map(func(x): return String(x))
		for b in bindings:
			if b != null and ids.has(String(b.id)):
				n.items.append(b)
		out.append(n)
	folders = out


## Names of the marker groups in display order: the default one (&""), the ones in marker_groups,
## then any other a marker names.
func marker_group_names() -> Array[StringName]:
	var out: Array[StringName] = [&""]
	for g in marker_groups:
		var n := StringName(str(g.get("name", "")))
		if not out.has(n):
			out.append(n)
	for m in markers:
		if m != null and not out.has(m.group):
			out.append(m.group)
	return out


func marker_group_visible(group_name: StringName) -> bool:
	for g in marker_groups:
		if StringName(str(g.get("name", ""))) == group_name:
			return bool(g.get("visible", true))
	return true


## Markers the editor shows: not hidden, in a visible group.
func shown_markers() -> Array[CineMarker]:
	var on := {}
	for n in marker_group_names():
		on[n] = marker_group_visible(n)
	return markers.filter(func(m): return m != null and not m.hidden and on[m.group])


## Every folder, the ones inside others included (depth first).
func all_folders() -> Array:
	var out: Array = []
	for f in folders:
		if f is CineFolder:
			out.append_array(f.with_below())
	return out


## The folder that holds a top level binding, a master track or a folder, null for none.
func folder_of(obj: Resource) -> CineFolder:
	for f in all_folders():
		if f.items.has(obj) or f.folders.has(obj):
			return f
	return null


## The folders above each binding / master track in a folder: object -> [CineFolder...], outermost
## first. Objects in no folder are left out.
func folder_chains() -> Dictionary:
	var out := {}
	for f in folders:
		if f is CineFolder:
			_collect_chains(f, [], out)
	return out


func _collect_chains(f: CineFolder, above: Array, out: Dictionary) -> void:
	var chain := above + [f]
	for x in f.items:
		out[x] = chain
	for c in f.folders:
		if c != null:
			_collect_chains(c, chain, out)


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
