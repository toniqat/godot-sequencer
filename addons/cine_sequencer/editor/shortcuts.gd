@tool
extends RefCounted
## The shortcut table (DESIGN_EDITOR 13, UE5 Sequencer defaults): a key event -> the name of the
## action the panel runs (panel.gd handle_key()). Pure data code (no editor API), unit tested.
## Stage 8: every action is also an editor shortcut "cine_sequencer/<action>" (Editor Settings >
## Shortcuts, where it can be rebound) when the editor has EditorSettings.add_shortcut; a rebound
## action uses its new keys only (action_with), the others keep this table.
## Editor only, no class_name.

## The actions with their labels and default keys: [action, label, [[keycode, mods]...]], mods "C"
## Ctrl / Cmd, "S" Shift. Must agree with action_of() (unit tested).
const ACTIONS := [
	["play", "Play / Pause", [[KEY_SPACE, ""]]],
	["step_back", "Frame Back", [[KEY_LEFT, ""]]],
	["step_forward", "Frame Forward", [[KEY_RIGHT, ""]]],
	["jump_back", "10 Frames Back", [[KEY_LEFT, "S"]]],
	["jump_forward", "10 Frames Forward", [[KEY_RIGHT, "S"]]],
	["nudge_back", "Nudge Selection Back", [[KEY_LEFT, "C"]]],
	["nudge_forward", "Nudge Selection Forward", [[KEY_RIGHT, "C"]]],
	["go_start", "To the Start", [[KEY_UP, ""], [KEY_PAGEUP, ""]]],
	["go_end", "To the End", [[KEY_UP, "C"], [KEY_PAGEDOWN, ""]]],
	["prev_key", "Previous Key", [[KEY_COMMA, ""]]],
	["next_key", "Next Key", [[KEY_PERIOD, ""]]],
	["prev_marker", "Previous Marker", [[KEY_COMMA, "CS"]]],
	["next_marker", "Next Marker", [[KEY_PERIOD, "CS"]]],
	["trim_start", "Trim Start to the Playhead", [[KEY_COMMA, "C"]]],
	["trim_end", "Trim End to the Playhead", [[KEY_PERIOD, "C"]]],
	["split", "Split at the Playhead", [[KEY_SLASH, "C"]]],
	["range_start", "Playback Range Start", [[KEY_BRACKETLEFT, ""]]],
	["range_end", "Playback Range End", [[KEY_BRACKETRIGHT, ""]]],
	["selection_start", "Selection Range Start", [[KEY_I, ""]]],
	["selection_end", "Selection Range End", [[KEY_O, ""]]],
	["frame_range", "Frame the Playback Range", [[KEY_HOME, ""]]],
	["frame_all", "Frame All", [[KEY_A, ""]]],
	["frame_selection", "Frame the Selection", [[KEY_F, ""]]],
	["zoom_out", "Zoom Out", [[KEY_MINUS, ""], [KEY_KP_SUBTRACT, ""]]],
	["zoom_in", "Zoom In", [[KEY_EQUAL, ""], [KEY_KP_ADD, ""]]],
	["toggle_expand", "Expand / Collapse Row", [[KEY_V, ""]]],
	["toggle_expand_deep", "Expand / Collapse Row and Below", [[KEY_V, "S"]]],
	["rename", "Rename Row", [[KEY_F2, ""]]],
	["key_track", "Key the Selected Track", [[KEY_ENTER, ""], [KEY_KP_ENTER, ""]]],
	["key_transform", "Key Transform", [[KEY_S, ""]]],
	["key_loc", "Key Location", [[KEY_W, "S"]]],
	["key_rot", "Key Rotation", [[KEY_E, "S"]]],
	["key_scale", "Key Scale", [[KEY_R, "S"]]],
	["add_marker", "Add Marker", [[KEY_M, ""]]],
	["cut", "Cut", [[KEY_X, "C"]]],
	["copy", "Copy", [[KEY_C, "C"]]],
	["paste", "Paste", [[KEY_V, "C"]]],
	["duplicate", "Duplicate", [[KEY_D, "C"]]],
	["delete", "Delete", [[KEY_DELETE, ""], [KEY_BACKSPACE, ""]]],
	["interp_auto", "Cubic (auto)", [[KEY_1, ""]]],
	["interp_user", "Cubic (user)", [[KEY_2, ""]]],
	["interp_break", "Cubic (break)", [[KEY_3, ""]]],
	["interp_linear", "Linear", [[KEY_4, ""]]],
	["interp_constant", "Constant", [[KEY_5, ""]]],
	["interp_ease", "Ease", [[KEY_6, ""]]],
	["focus_time", "Focus the Time Field", [[KEY_T, "C"]]],
	["toggle_time_display", "Frames / Seconds", [[KEY_T, "CS"]]],
	["focus_filter", "Focus the Row Filter", [[KEY_F, "C"]]],
	["toggle_lock", "Viewport Lock", [[KEY_C, "S"]]],
	["toggle_pilot", "Pilot", [[KEY_P, "S"]]],
]
const SETTING_PREFIX := "cine_sequencer/"


static func key_event(keycode: int, mods: String) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = keycode
	e.command_or_control_autoremap = mods.contains("C")
	e.shift_pressed = mods.contains("S")
	e.pressed = true
	return e


## A Shortcut with an action's default keys.
static func default_shortcut(action: String) -> Shortcut:
	for a in ACTIONS:
		if a[0] == action:
			var sc := Shortcut.new()
			sc.resource_name = a[1]
			var evs: Array = []
			for k in a[2]:
				evs.append(key_event(k[0], k[1]))
			sc.events = evs
			return sc
	return null


## Same key and modifiers (Ctrl and Cmd count as one).
static func same_key(a: InputEventKey, b: InputEventKey) -> bool:
	var ca := a.ctrl_pressed or a.meta_pressed or a.command_or_control_autoremap
	var cb := b.ctrl_pressed or b.meta_pressed or b.command_or_control_autoremap
	return a.keycode == b.keycode and ca == cb and a.shift_pressed == b.shift_pressed and a.alt_pressed == b.alt_pressed


## The action of a key press with the user's rebound actions (custom: action -> [InputEventKey]): a
## rebound action answers to its new keys only, the rest go by action_of().
static func action_with(e: InputEventKey, custom: Dictionary) -> String:
	for action in custom:
		for ev in custom[action]:
			if ev is InputEventKey and same_key(ev, e):
				return action
	var a := action_of(e)
	return "" if custom.has(a) else a


## The actions whose keys in EditorSettings differ from the defaults: action -> [InputEventKey].
## get_events: (action) -> Array of events, or null when the action is not registered.
static func custom_from(get_events: Callable) -> Dictionary:
	var out := {}
	for a in ACTIONS:
		var evs: Variant = get_events.call(a[0])
		if evs == null:
			continue
		var defaults: Array = default_shortcut(a[0]).events
		var same: bool = (evs as Array).size() == defaults.size()
		if same:
			for i in defaults.size():
				if not (evs[i] is InputEventKey and same_key(evs[i], defaults[i])):
					same = false
					break
		if not same:
			out[a[0]] = (evs as Array).filter(func(x): return x is InputEventKey)
	return out


## The action of a key press, "" when the key is not a sequencer shortcut (the event then goes on
## to the editor). Ctrl stands for Ctrl or Cmd.
static func action_of(e: InputEventKey) -> String:
	var ctrl := e.ctrl_pressed or e.meta_pressed
	var shift := e.shift_pressed
	match e.keycode:
		KEY_SPACE:
			return "play"
		KEY_LEFT:
			return "nudge_back" if ctrl else ("jump_back" if shift else "step_back")
		KEY_RIGHT:
			return "nudge_forward" if ctrl else ("jump_forward" if shift else "step_forward")
		KEY_UP:
			return "go_end" if ctrl else "go_start"
		KEY_PAGEUP:
			return "go_start"
		KEY_PAGEDOWN:
			return "go_end"
		KEY_COMMA:
			if ctrl:
				return "prev_marker" if shift else "trim_start"
			return "prev_key"
		KEY_PERIOD:
			if ctrl:
				return "next_marker" if shift else "trim_end"
			return "next_key"
		KEY_SLASH:
			return "split" if ctrl and not shift else ""
		KEY_HOME:
			return "" if ctrl else "frame_range"
		KEY_A:
			return "" if ctrl else "frame_all"
		KEY_F:
			return "focus_filter" if ctrl else "frame_selection"
		KEY_V:
			if ctrl:
				return "paste"
			return "toggle_expand_deep" if shift else "toggle_expand"
		KEY_ENTER, KEY_KP_ENTER:
			return "key_track"
		KEY_S:
			return "" if ctrl or shift else "key_transform"
		KEY_W:
			return "key_loc" if shift and not ctrl else ""
		KEY_E:
			return "key_rot" if shift and not ctrl else ""
		KEY_R:
			return "key_scale" if shift and not ctrl else ""
		KEY_M:
			return "" if ctrl else "add_marker"
		KEY_D:
			return "duplicate" if ctrl else ""
		KEY_C:
			if ctrl:
				return "copy"
			return "toggle_lock" if shift else ""
		KEY_X:
			return "cut" if ctrl else ""
		KEY_T:
			if not ctrl:
				return ""
			return "toggle_time_display" if shift else "focus_time"
		KEY_P:
			return "toggle_pilot" if shift and not ctrl else ""
		KEY_DELETE, KEY_BACKSPACE:
			return "delete"
		KEY_F2:
			return "rename"
		KEY_I:
			return "" if ctrl or shift else "selection_start"
		KEY_O:
			return "" if ctrl or shift else "selection_end"
		KEY_BRACKETLEFT:
			return "" if ctrl else "range_start"
		KEY_BRACKETRIGHT:
			return "" if ctrl else "range_end"
		KEY_MINUS, KEY_KP_SUBTRACT:
			return "" if ctrl else "zoom_out"
		KEY_EQUAL, KEY_KP_ADD:
			return "" if ctrl else "zoom_in"
		KEY_1:
			return "" if ctrl else "interp_auto"
		KEY_2:
			return "" if ctrl else "interp_user"
		KEY_3:
			return "" if ctrl else "interp_break"
		KEY_4:
			return "" if ctrl else "interp_linear"
		KEY_5:
			return "" if ctrl else "interp_constant"
		KEY_6:
			return "" if ctrl else "interp_ease"
	return ""
