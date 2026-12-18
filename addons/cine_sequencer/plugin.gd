@tool
extends EditorPlugin
## Editor entry point. Editor only (excluded from export): the "Sequencer" bottom panel
## (DESIGN_EDITOR 2), the inspector key buttons, and the save / run hooks that keep preview values
## out of the scene file (DESIGN_EDITOR 8).

const SequencerPanel := preload("res://addons/cine_sequencer/editor/panel.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")

var _panel: Control
var _button: Button


func _enter_tree() -> void:
	if not ProjectSettings.has_setting(CineRegistry.REGISTER_SETTING):
		ProjectSettings.set_setting(CineRegistry.REGISTER_SETTING, "")
	ProjectSettings.set_initial_value(CineRegistry.REGISTER_SETTING, "")
	ProjectSettings.add_property_info({"name": CineRegistry.REGISTER_SETTING, "type": TYPE_STRING,
			"hint": PROPERTY_HINT_FILE, "hint_string": "*.gd"})
	# Project tracks, adapters and eases, so previews and menus know them.
	CineRegistry.load_project_registration()
	_panel = SequencerPanel.new()
	_panel.plugin = self
	_panel.custom_minimum_size = Vector2(0, 260)
	_button = add_control_to_bottom_panel(_panel, "Sequencer")
	_panel.setup_editor()


func _exit_tree() -> void:
	if _panel != null:
		_panel.shutdown()
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null
	# Drop the project's handlers and callables while their scripts are still alive: static
	# dictionaries holding them crash the editor at exit otherwise.
	CineRegistry.clear()


func _handles(object: Object) -> bool:
	# The key inspector proxy keeps the panel open while it is inspected.
	return object is CineSequence or object is CinePlayer \
			or (object != null and object.get_script() == KeyInspector)


func _edit(object: Object) -> void:
	if _panel == null or object == null:
		return
	if object is CineSequence:
		_panel.open_sequence(object, null)
	elif object is CinePlayer:
		_panel.open_sequence(object.sequence, object)


func _make_visible(visible: bool) -> void:
	if visible and _button != null:
		make_bottom_panel_item_visible(_panel)


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if _panel != null:
		return _panel.forward_3d_gui_input(camera, event)
	return AFTER_GUI_INPUT_PASS


func _forward_3d_draw_over_viewport(overlay: Control) -> void:
	if _panel != null:
		_panel.draw_over_viewport(overlay)


# Preview state must never reach the scene file: restore before saving, re-apply after.
func _apply_changes() -> void:
	if _panel != null:
		_panel.before_save()


func _save_external_data() -> void:
	if _panel != null:
		_panel.before_save()
		_panel.save_sequences()
		_panel.after_save.call_deferred()


func _build() -> bool:
	if _panel != null:
		_panel.restore_preview()
		_panel.after_save.call_deferred()
	return true


func _get_unsaved_status(for_scene: String) -> String:
	if _panel != null and for_scene == "":
		return _panel.unsaved_status()
	return ""
