@tool
class_name CineMarker
extends Resource
## A named point in time. label: a name for play_range / seek_marker and snapping. gate: time
## cannot pass this point until the gate is opened. loop_gate: until opened, time loops over
## [loop_from, time]. Gates work in both directions of playback (DESIGN_RUNTIME 7.3).

enum Kind { LABEL, GATE, LOOP_GATE }

@export var name: StringName = &""
@export var time: float = 0.0
@export var kind: Kind = Kind.LABEL
@export var color: Color = Color(0.9, 0.75, 0.3)
## A note for the people editing the sequence (shown on hover in the editor). Not used at run time.
@export_multiline var comment: String = ""
## Editor: the group it is listed in (CineSequence.marker_groups), &"" for the default one.
@export var group: StringName = &""
## Editor: not shown on the timeline. A hidden gate still works.
@export var hidden: bool = false
## loop_gate only: where the loop jumps back to.
@export var loop_from: float = 0.0
## Gates only: while this condition (CineCondition) holds, time passes without open_gate(). {} = none: only
## open_gate() lets it pass. Its flags are read every time, whatever every_frame says.
@export var pass_condition: Dictionary = {}


static func make(marker_name: StringName, t: float, marker_kind: Kind = Kind.LABEL) -> CineMarker:
	var m := CineMarker.new()
	m.name = marker_name
	m.time = t
	m.kind = marker_kind
	return m


func is_gate() -> bool:
	return kind != Kind.LABEL
