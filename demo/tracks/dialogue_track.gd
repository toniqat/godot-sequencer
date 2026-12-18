@tool
extends CineTrackHandler
## Project track "Dialogue": one line per section, shown on a Label (the bound node).
##
## Section params: speaker (String), text (String), cps (characters per second for the type on
## effect; default the track setting "cps", else 40; 0 shows the line at once). The text types on
## as a function of section local time. Use hold_until_done with a hold_gate per line: time stops
## at the section end until the game opens the gate (the player pressed a key).
##
## No active section: the label is hidden.

const DEFAULT_CPS := 40.0


func always_evaluate() -> bool:
	return true


func evaluate(track: CineTrack, _t: float, active: Array, target: Object, _ctx: CineContext) -> void:
	var label := target as Label
	if label == null:
		return
	if active.is_empty():
		label.visible = false
		return
	var a: Dictionary = active.back()
	var s: CineSection = a.section
	var text := line_text(s)
	label.text = text
	label.visible = true
	var cps: float = s.params.get("cps", track.settings.get("cps", DEFAULT_CPS))
	if cps <= 0.0:
		label.visible_characters = -1
	else:
		var n := int(floor(maxf(a.local_t, 0.0) * cps))
		label.visible_characters = -1 if n >= text.length() else n


static func line_text(s: CineSection) -> String:
	var speaker := str(s.params.get("speaker", ""))
	var text := str(s.params.get("text", ""))
	return text if speaker == "" else "%s: %s" % [speaker, text]


func capture(_track: CineTrack, target: Object, _ctx: CineContext) -> Variant:
	var label := target as Label
	if label == null:
		return null
	return {"text": label.text, "visible": label.visible, "visible_characters": label.visible_characters}


func restore(_track: CineTrack, target: Object, state: Variant, _ctx: CineContext) -> void:
	var label := target as Label
	if label == null or not state is Dictionary:
		return
	label.text = state.text
	label.visible = state.visible
	label.visible_characters = state.visible_characters


func section_label(_track: CineTrack, section: CineSection) -> String:
	return line_text(section)


## The line is the section: its fields are section params (key is always null, there are no item keys).
func key_properties(_track: CineTrack, _section: CineSection, _key: Variant) -> Array:
	return [
		{"name": "speaker", "type": TYPE_STRING},
		{"name": "text", "type": TYPE_STRING, "hint": PROPERTY_HINT_MULTILINE_TEXT},
		{"name": "cps", "type": TYPE_FLOAT, "hint": PROPERTY_HINT_RANGE, "hint_string": "0,200,1"},
	]


func validate(_track: CineTrack, section: CineSection, _ctx: CineContext) -> Array:
	var out: Array = []
	if str(section.params.get("text", "")) == "":
		out.append({"level": "warning", "text": "Dialogue line has no text"})
	if section.hold_until_done and section.hold_gate == &"":
		out.append({"level": "error", "text": "hold_until_done without a hold_gate"})
	return out
