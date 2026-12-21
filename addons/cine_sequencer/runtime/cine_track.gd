@tool
class_name CineTrack
extends Resource
## A track: sections plus the behaviour that turns "the sections active at time t" into changes on
## its target (a bound node, an adapter object, or nothing for master tracks).
##
## Built-in tracks are subclasses inside the plugin. Project tracks are plain CineTrack resources
## with `type` set to the registered name; their behaviour comes from the CineTrackHandler
## registered under that name (DESIGN_RUNTIME 6). When no handler is registered the track is
## "missing": it loads, saves back unchanged and is skipped by the evaluator.

enum Completion { KEEP, RESTORE }

## Registered type name of a project track ("" for built-in subclasses).
@export var type: String = ""
@export var id: StringName = &""
@export var display_name: String = ""
@export var sections: Array[CineSection] = []
## False: the track is off (skipped in the game and the editor preview, hidden in the timeline,
## not editable). Replaces the former `muted` (read on load as enabled = not muted).
@export var enabled: bool = true
## Editor only: keys and sections cannot be added or changed.
@export var locked: bool = false
@export var completion: Completion = Completion.KEEP
## Editor only: declared channels the user removed from the track (the outliner's "+" menu). They
## get no row and are not keyed; their keys were deleted when they were removed.
@export var removed_channels: PackedStringArray = []
## When false the editor preview skips this track (game only effects).
@export var eval_in_editor: bool = true
## Track level settings of project tracks (the handler defines the keys).
@export var settings: Dictionary = {}
## Condition of the whole track (CineCondition: {all: [{flag, invert}], every_frame}). {} = always.
@export var condition: Dictionary = {}
## Conditions of track rows: row (int, CineSection.row) -> condition. A section plays only when its
## own condition and its row's hold.
@export var row_conditions: Dictionary = {}
## Properties this script does not know (written by a newer or a different version) are kept here
## and saved back, so data survives a round trip.
@export var _extra: Dictionary = {}


func _set(property: StringName, value: Variant) -> bool:
	# Unknown stored property: keep it instead of dropping it.
	if property.begins_with("metadata/") or property == &"script":
		return false
	# Former flags: mute became enabled, solo was removed.
	if property == &"muted":
		enabled = not bool(value)
		return true
	if property == &"solo":
		return true
	for p in get_property_list():
		if p.name == property:
			return false
	_extra[property] = value
	return true


# --- behaviour (built-in subclasses override, project tracks forward to their handler) ----------

## active: [{section: CineSection, local_t: float, weight: float}, ...] sorted by row.
func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void:
	var h := handler()
	if h != null:
		h.evaluate(self, t, active, target, ctx)


## Pre-animated state of the target, used by restore and as the blend base.
func capture(target: Object, ctx: CineContext) -> Variant:
	var h := handler()
	return h.capture(self, target, ctx) if h != null else null


func restore(target: Object, state: Variant, ctx: CineContext) -> void:
	var h := handler()
	if h != null:
		h.restore(self, target, state, ctx)


## Called after a discontinuous time jump (seek, scrub, skip, loop gate wrap).
func seeked(target: Object, ctx: CineContext) -> void:
	var h := handler()
	if h != null:
		h.seeked(self, target, ctx)


## Called when the player pauses (on) or resumes (stage 8: the Audio track pauses its sounds).
func paused(_target: Object, _ctx: CineContext, _on: bool) -> void:
	pass


## Called for every track when the playback session ends (finish, stop, abort, reload), before the
## restore: free what the track made, put back what it took over.
func ended(_target: Object, _ctx: CineContext) -> void:
	pass


## [{name: StringName, type: CineChannel.ValueType, default: float, min: float, max: float}]
## Optional, for the editor outliner: group (channels with the same group name sit under one
## row: "Position" > X, Y, Z) and label (the row text instead of the channel name).
func channels() -> Array:
	var h := handler()
	return h.channels(self) if h != null else []


func section_label(section: CineSection) -> String:
	var h := handler()
	return h.section_label(self, section) if h != null else ""


## The colour a section stands for at section local time, or null. The editor draws sections that
## give one as a colour gradient. base: the value captured when the preview started (may be null).
func section_color(section: CineSection, local_t: float, base: Variant) -> Variant:
	var h := handler()
	return h.section_color(self, section, local_t, base) if h != null else null


## Editable fields shown in the editor inspector: key == null for a selected section (the fields
## are stored in section.params), an item Dictionary for a selected item key (stored in the item).
## [{name, type, hint, hint_string}]. Hint strings "$bindings", "$cameras", "$eases" are filled in
## by the editor.
func key_properties(section: CineSection, key: Variant) -> Array:
	var h := handler()
	return h.key_properties(self, section, key) if h != null else []


## Validator messages: [{level: "error" | "warning" | "info", text: String}]
func validate(section: CineSection, ctx: CineContext) -> Array:
	var h := handler()
	if h == null and type != "":
		return [{"level": "warning", "text": "Track type '%s' is not registered" % type}]
	return h.validate(self, section, ctx) if h != null else []


## Editor "Bake" command: precompute runtime dependent data.
func bake(section: CineSection, ctx: CineContext) -> void:
	var h := handler()
	if h != null:
		h.bake(self, section, ctx)


## When true the track receives the binding's adapter object (CineBinding.adapter), when false the
## bound node itself. Project tracks and the Event track want the adapter; the built-in node tracks
## (Transform, Property, Visibility, Attach, Spawn, Reference) override this to get the node.
func wants_adapter() -> bool:
	return true


## When true the evaluator skips the track if its binding did not resolve. Master tracks and
## tracks that work without a target return false.
func wants_target() -> bool:
	var h := handler()
	return h.wants_target() if h != null else true


## When true the track is evaluated even with no active section (it needs to see the gaps).
func always_evaluate() -> bool:
	var h := handler()
	return h.always_evaluate() if h != null else false


# --- helpers -------------------------------------------------------------------------------------

## The registered handler of a project track (null for built-ins and missing types).
func handler() -> CineTrackHandler:
	if type == "":
		return null
	return CineRegistry.track_handler(type)


## A project track whose type is not registered: kept as data, not evaluated.
func is_missing() -> bool:
	return type != "" and handler() == null


func type_name() -> String:
	if type != "":
		return CineRegistry.canonical_track_name(type)
	return CineRegistry.name_of_track(self)


func get_order() -> int:
	return int(CineRegistry.track_info(type_name()).get("order", 0))


## The sections whose conditions (their own and their row's) hold in this playback, for tracks
## that read their sections directly (Camera Cut, Event).
func live_sections(ctx: CineContext) -> Array:
	var out: Array = []
	for s in sections:
		if s != null and CineCondition.section_passes(self, s, ctx):
			out.append(s)
	return out


func add_section(s: CineSection) -> CineSection:
	sections.append(s)
	return s


## Active sections at sequence time t with their local time and weight, sorted by row.
func active_at(t: float) -> Array:
	var out: Array = []
	for s in sections:
		if s == null:
			continue
		var lt := s.active_local_time(t)
		if is_nan(lt):
			continue
		out.append({"section": s, "local_t": lt, "weight": s.weight_at(t)})
	if out.size() > 1:
		out.sort_custom(func(a, b): return a.section.row < b.section.row)
	return out


## Mixes one numeric channel over the active sections (DESIGN_RUNTIME 4.3).
## absolute: weighted average, the missing weight is filled with base.
## additive: value * weight added on top.
## relative: like absolute, but the value is an offset from the result at the section start.
## k: a value scale (RUNTIME 5.1): each sample becomes around + (value - around) * k.
func mix(active: Array, channel_name: StringName, base: float, k := 1.0, around := 0.0) -> float:
	var abs_sum := 0.0
	var w_sum := 0.0
	var add := 0.0
	var found := false
	for a in active:
		var s: CineSection = a.section
		var c: CineChannel = s.channels.get(channel_name)
		if c == null:
			continue
		found = true
		var v := c.sample(a.local_t)
		if k != 1.0:
			v = around + (v - around) * k
		var w: float = a.weight
		match s.blend:
			CineSection.Blend.ADDITIVE:
				add += v * w
			CineSection.Blend.RELATIVE:
				var ref := _mix_without_relative(active_at(s.start), channel_name, base, k, around)
				abs_sum += (ref + v) * w
				w_sum += w
			_:
				abs_sum += v * w
				w_sum += w
	if not found:
		return base
	var result: float
	if w_sum >= 1.0:
		result = abs_sum / w_sum
	else:
		result = abs_sum + base * (1.0 - w_sum)
	return result + add


func _mix_without_relative(active: Array, channel_name: StringName, base: float, k := 1.0, around := 0.0) -> float:
	var filtered: Array = []
	for a in active:
		if a.section.blend != CineSection.Blend.RELATIVE:
			filtered.append(a)
	return mix(filtered, channel_name, base, k, around)


## True when any active section has the channel (so the track should write that value).
static func has_channel(active: Array, channel_name: StringName) -> bool:
	for a in active:
		if a.section.channels.has(channel_name):
			return true
	return false


## Mixed value of a discrete channel (bool / int / String): the top row with the highest weight wins.
static func pick(active: Array, channel_name: StringName, fallback: Variant) -> Variant:
	var best: Variant = fallback
	var best_w := -1.0
	for a in active:
		var c: CineChannel = a.section.channels.get(channel_name)
		if c == null:
			continue
		if a.weight >= best_w:
			best_w = a.weight
			best = c.sample_variant(a.local_t)
	return best
