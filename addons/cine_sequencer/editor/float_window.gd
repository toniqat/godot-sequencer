@tool
extends Window
## Separate OS window that holds the Sequencer panel on Godot 4.5, where a bottom panel item cannot
## float (on 4.6+ the panel is an EditorDock with the editor's own "Make Floating"). Built like the
## editor's WindowWrapper: a "PanelForeground" background, small margins, and a helper node that
## hands key presses the panel did not use to the main editor window, so Ctrl+Z, Ctrl+S and the
## other editor shortcuts still work while this window has focus.
## Editor only, no class_name.


## Passes key and shortcut events the floating window did not handle to the main editor window.
class ShortcutRelay extends Node:
	func _ready() -> void:
		set_process_shortcut_input(true)

	func _shortcut_input(event: InputEvent) -> void:
		if not get_window().visible:
			return
		if not (event is InputEventKey or event is InputEventShortcut):
			return
		var main := EditorInterface.get_base_control().get_window()
		if main == null or main == get_window():
			return
		main.push_input(event)
		if main.is_input_handled():
			get_viewport().set_input_as_handled()


var _bg: Panel
var _margins: MarginContainer


func _init() -> void:
	title = "Sequencer"
	wrap_controls = true
	visible = false
	add_child(ShortcutRelay.new())
	_bg = Panel.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)
	_margins = MarginContainer.new()
	_margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_margins)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_ENTER_TREE:
		_apply_style()


func _apply_style() -> void:
	if _bg == null or not is_inside_tree():
		return
	var base := EditorInterface.get_base_control()
	if base.has_theme_stylebox(&"PanelForeground", &"EditorStyles"):
		_bg.add_theme_stylebox_override(&"panel", base.get_theme_stylebox(&"PanelForeground", &"EditorStyles"))
	var m := int(4 * EditorInterface.get_editor_scale())
	for side in ["left", "top", "right", "bottom"]:
		_margins.add_theme_constant_override("margin_" + side, m)


## Puts `content` in the window.
func hold(content: Control) -> void:
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_margins.add_child(content)


## Takes `content` back out of the window, without freeing it.
func release(content: Control) -> void:
	if content.get_parent() == _margins:
		_margins.remove_child(content)
