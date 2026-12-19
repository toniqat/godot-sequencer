@tool
extends RefCounted
## The shortcut table (DESIGN_EDITOR 13, UE5 Sequencer defaults): a key event -> the name of the
## action the panel runs (panel.gd handle_key()). Pure data code (no editor API), unit tested.
## The place to read the table from EditorSettings later (stage 8).
## Editor only, no class_name.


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
