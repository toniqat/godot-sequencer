@tool
class_name CineSection
extends Resource
## A span of time on a track. Holds the section's numeric channels (keys in section local time),
## non numeric keys (items) and track specific parameters (params).
##
## Local time = clip_in + (t - start) * rate. Outside [start, end] the section is active only
## when pre / post extrapolation is not NONE.

enum Blend { ABSOLUTE, ADDITIVE, RELATIVE }
enum Extrap { NONE, HOLD, LOOP, PINGPONG }

@export var start: float = 0.0
@export var end: float = 1.0
@export var row: int = 0
@export var ease_in: float = 0.0
@export var ease_out: float = 0.0
@export var ease_in_curve: String = "linear"
@export var ease_out_curve: String = "linear"
@export var blend: Blend = Blend.ABSOLUTE
## Blend in from the value captured when playback started (see DESIGN_RUNTIME 4.4).
@export var from_current: bool = false
@export var clip_in: float = 0.0
@export var rate: float = 1.0
@export var pre: Extrap = Extrap.NONE
@export var post: Extrap = Extrap.NONE
## Time holds at the section end until the gate named hold_gate is opened.
@export var hold_until_done: bool = false
@export var hold_gate: StringName = &""
## Channel name -> CineChannel. The track type defines the names.
@export var channels: Dictionary = {}
## Non numeric keys, each a Dictionary with at least "t" (local seconds). Event keys, pose keys...
@export var items: Array[Dictionary] = []
## Track specific settings (camera binding of a cut, attach parent, property scope...).
@export var params: Dictionary = {}
## Condition of the section (CineCondition). {} = always.
@export var condition: Dictionary = {}


static func make(s: float, e: float) -> CineSection:
	var sec := CineSection.new()
	sec.start = s
	sec.end = e
	return sec


func length() -> float:
	return end - start


func local_time(t: float) -> float:
	return clip_in + (t - start) * rate


## Section local time for sequence time t, applying extrapolation. Returns NAN when the section
## is not active at t.
func active_local_time(t: float) -> float:
	var span := end - start
	if t >= start and t <= end:
		return local_time(t)
	var mode := pre if t < start else post
	match mode:
		Extrap.NONE:
			return NAN
		Extrap.HOLD:
			return local_time(clampf(t, start, end))
		Extrap.LOOP:
			if span <= 0.0:
				return local_time(start)
			return local_time(start + fposmod(t - start, span))
		Extrap.PINGPONG:
			if span <= 0.0:
				return local_time(start)
			var p := fposmod(t - start, span * 2.0)
			return local_time(start + (p if p <= span else span * 2.0 - p))
	return NAN


## Ease in / out weight at sequence time t (1 outside the ease ranges and in extrapolation).
func weight_at(t: float) -> float:
	var w := 1.0
	if ease_in > 0.0 and t >= start and t < start + ease_in:
		w *= CineRegistry.apply_ease(ease_in_curve, clampf((t - start) / ease_in, 0.0, 1.0))
	if ease_out > 0.0 and t <= end and t > end - ease_out:
		w *= CineRegistry.apply_ease(ease_out_curve, clampf((end - t) / ease_out, 0.0, 1.0))
	return w


func channel(name: StringName) -> CineChannel:
	return channels.get(name)


## Returns the channel, creating it when missing.
func ensure_channel(name: StringName, type: CineChannel.ValueType = CineChannel.ValueType.FLOAT,
		default := 0.0) -> CineChannel:
	var c: CineChannel = channels.get(name)
	if c == null:
		c = CineChannel.make(type, default)
		channels[name] = c
	return c


func add_item(item: Dictionary) -> void:
	var t: float = item.get("t", 0.0)
	var i := 0
	while i < items.size() and float(items[i].get("t", 0.0)) <= t:
		i += 1
	items.insert(i, item)
