extends Node
## Stand-in for the sequencer panel (the host of timeline_view.gd and outliner.gd) in headless
## tests: same members, no editor API.

const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")

var sequence: CineSequence
var rows := Rows.new()
var sel := Selection.new()
var cmd: Commands
var time := 0.0
var snap_on := true
var show_frames := true
## Snap menu options (timeline_view.gd SNAP_DEFAULTS keys); a missing key counts as its default.
var snap_opts: Dictionary = {}
var timeline: Control
var outliner: Control
var log: Array = []
## Nodes the bindings "resolved" to (binding id -> Node): the outliner shows their names.
var nodes: Dictionary = {}
## Values of the outliner's value fields: "<track id>|<channel>" -> float (missing: no value).
var values: Dictionary = {}
var warnings: Array = []
var picked_time := -1.0


func setup(seq: CineSequence, ur: UndoRedo) -> void:
	sequence = seq
	cmd = Commands.new(ur, seq)
	cmd.edited.connect(func():
		if not cmd.is_open():
			sel.prune(sequence)
			rows.build(sequence))
	rows.build(seq)


func scrub(t: float) -> void:
	time = t
	log.append("scrub %.3f" % t)

func edited_live() -> void:
	log.append("live")

func selection_changed() -> void:
	log.append("selection")

func open_context_menu(h: Dictionary, _pos: Vector2) -> void:
	log.append("menu " + str(h.kind))

func handle_key(e: InputEventKey) -> bool:
	log.append("key %s" % OS.get_keycode_string(e.keycode))
	return true

func pick_time(t: float) -> void:
	picked_time = t

func scroll_changed() -> void:
	pass

func key_here(h: Dictionary) -> void:
	log.append("key here %s %.3f" % [h.kind, h.t])

func open_add_menu(_pos: Vector2) -> void:
	log.append("add menu")

func edit_marker(_m: CineMarker) -> void:
	log.append("edit marker")

func section_double_clicked(_s: CineSection) -> void:
	pass

func row_clicked(i: int) -> void:
	log.append("row %d" % i)
	var r: Dictionary = rows.rows[i]
	sel.track = r.track
	sel.sub = Rows.sub_key(r)
	sel.tracks = r.tracks
	sel.binding = r.binding
	sel.folder = r.folder

func row_key_action(i: int, action: String) -> void:
	log.append("%s %d" % [action, i])

func open_row_menu(i: int, _pos: Vector2) -> void:
	log.append("row menu %d" % i)

func open_add_track_menu(_b: CineBinding, _pos: Vector2) -> void:
	log.append("add track menu")

func rename_row(i: int) -> void:
	log.append("rename %d" % i)
	outliner.edit_name(i)

func apply_rename(target: Resource, new_name: String) -> void:
	log.append("apply rename " + new_name)
	cmd.rename(target, new_name)

func rebuild_rows() -> void:
	rows.build(sequence)

func node_of_binding(b: CineBinding, _scene_only := false) -> Node:
	return nodes.get(b.id) if b != null else null

func time_text(t: float) -> String:
	return str(roundi(t * sequence.fps))

func go_marker(i: int) -> void:
	log.append("go marker %d" % i)

func set_play_range(a: float, b: float) -> void:
	cmd.set_props(sequence, {"play_range": TimelineView.range_value(a, b, sequence)}, "Playback range")

func set_length(v: float) -> void:
	cmd.set_props(sequence, {"length": v}, "Sequence length")

func channel_value_now(tr: CineTrack, ch: StringName) -> Variant:
	return values.get("%s|%s" % [tr.id, ch])

func warn(msg: String, _error := false) -> void:
	warnings.append(msg)
