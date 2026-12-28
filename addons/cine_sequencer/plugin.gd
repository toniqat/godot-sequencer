@tool
extends EditorPlugin
## Editor entry point. Editor only (excluded from export): the "Sequencer" bottom panel
## (DESIGN_EDITOR 2), the inspector key buttons, and the save / run hooks that keep preview values
## out of the scene file (DESIGN_EDITOR 8).

const SequencerPanel := preload("res://addons/cine_sequencer/editor/panel.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")
const FloatWindow := preload("res://addons/cine_sequencer/editor/float_window.gd")
const Updater := preload("res://addons/cine_sequencer/editor/updater.gd")
const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")
const RenderMovie := preload("res://addons/cine_sequencer/editor/render_movie.gd")
const LiveEditor := preload("res://addons/cine_sequencer/editor/live_editor.gd")
const SequenceInspector := preload("res://addons/cine_sequencer/editor/sequence_inspector.gd")
const FileMenu := preload("res://addons/cine_sequencer/editor/file_menu.gd")
const CameraGizmo := preload("res://addons/cine_sequencer/editor/camera_gizmo.gd")

## Project metadata section for the floating window state (4.5 only).
const META_SECTION := "cine_sequencer"
const DEFAULT_FLOAT_SIZE := Vector2i(1200, 420)

var _panel: Control
var _button: Button
## Godot 4.6+: the EditorDock that holds the panel (bottom slot, can float). Null on 4.5, where the
## panel goes to the legacy bottom panel. Typed as Node so the script still parses on 4.5.
var _dock: Node
## Godot 4.5: the separate window the panel is in while it floats. Null while it is in the bottom panel.
var _float_win: Window
var _camera_gizmo: EditorNode3DGizmoPlugin
var _live: EditorDebuggerPlugin
var _sequence_inspector: SequenceInspector
## FileSystem dock entries: the context menu and its Create New submenu.
var _file_menus: Array[FileMenu] = []


func _enter_tree() -> void:
	if not ProjectSettings.has_setting(CineRegistry.REGISTER_SETTING):
		ProjectSettings.set_setting(CineRegistry.REGISTER_SETTING, "")
	ProjectSettings.set_initial_value(CineRegistry.REGISTER_SETTING, "")
	ProjectSettings.add_property_info({"name": CineRegistry.REGISTER_SETTING, "type": TYPE_STRING,
			"hint": PROPERTY_HINT_FILE, "hint_string": "*.gd"})
	if not ProjectSettings.has_setting(RenderMovie.TEMPLATE_SETTING):
		ProjectSettings.set_setting(RenderMovie.TEMPLATE_SETTING, "")
	ProjectSettings.set_initial_value(RenderMovie.TEMPLATE_SETTING, "")
	ProjectSettings.add_property_info({"name": RenderMovie.TEMPLATE_SETTING, "type": TYPE_STRING})
	if not ProjectSettings.has_setting(Toolbar.DEBUG_SETTING):
		ProjectSettings.set_setting(Toolbar.DEBUG_SETTING, false)
	ProjectSettings.set_initial_value(Toolbar.DEBUG_SETTING, false)
	ProjectSettings.add_property_info({"name": Toolbar.DEBUG_SETTING, "type": TYPE_BOOL})
	# Project tracks, adapters and eases, so previews and menus know them.
	CineRegistry.load_project_registration()
	_camera_gizmo = CameraGizmo.new()
	add_node_3d_gizmo_plugin(_camera_gizmo)
	# The lock's guides and click blocking work whatever is selected.
	set_force_draw_over_forwarding_enabled()
	set_input_event_forwarding_always_enabled()
	_panel = SequencerPanel.new()
	_panel.plugin = self
	_panel.custom_minimum_size = Vector2(0, 260)
	_add_panel()
	_panel.setup_editor()
	_add_file_entries()
	# Live link with the game the editor runs (TOOLS 5).
	_live = LiveEditor.new()
	add_debugger_plugin(_live)
	_panel.set_live(_live)
	# Silent update check against GitHub Releases (editor/updater.gd), freed with the panel.
	var updater := Updater.new()
	_panel.updater = updater
	updater.update_available.connect(_panel.show_update)
	updater.message.connect(_panel.log_line)
	_panel.add_child(updater)
	if can_float() and bool(_meta("floating", false)):
		set_floating.call_deferred(true)


func _exit_tree() -> void:
	_remove_file_entries()
	if _live != null:
		remove_debugger_plugin(_live)
		_live = null
	if _camera_gizmo != null:
		remove_node_3d_gizmo_plugin(_camera_gizmo)
		_camera_gizmo = null
	if _panel != null:
		_panel.shutdown()
		_remove_panel()
		_panel.queue_free()
		_panel = null
	# Drop the project's handlers and callables while their scripts are still alive: static
	# dictionaries holding them crash the editor at exit otherwise.
	CineRegistry.clear()


# What the editor offers for sequence files outside the panel (DESIGN_EDITOR 2.1).
func _add_file_entries() -> void:
	_sequence_inspector = SequenceInspector.new()
	_sequence_inspector.panel = _panel
	add_inspector_plugin(_sequence_inspector)
	for slot in [EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM,
			EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM_CREATE]:
		var menu := FileMenu.new()
		menu.panel = _panel
		menu.create = slot == EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM_CREATE
		add_context_menu_plugin(slot, menu)
		_file_menus.append(menu)


func _remove_file_entries() -> void:
	if _sequence_inspector != null:
		remove_inspector_plugin(_sequence_inspector)
		_sequence_inspector.panel = null
		_sequence_inspector = null
	for menu in _file_menus:
		remove_context_menu_plugin(menu)
		menu.panel = null
	_file_menus.clear()


func _handles(object: Object) -> bool:
	# The key inspector proxy keeps the panel open while it is inspected.
	return object is CineSequence or object is CinePlayer \
			or (object != null and object.get_script() == KeyInspector)


func _edit(object: Object) -> void:
	if _panel == null or object == null:
		return
	if object is CineSequence:
		_panel.edit_sequence(object)
	elif object is CinePlayer:
		_panel.open_sequence(object.sequence, object)


func _make_visible(visible: bool) -> void:
	if visible:
		show_panel()


## Brings the panel to the front wherever it is (dock, own window, bottom panel).
func show_panel() -> void:
	if _dock != null:
		_dock.call("make_visible")
	elif _float_win != null:
		_float_win.grab_focus()
	elif _button != null:
		make_bottom_panel_item_visible(_panel)


# The legacy add_control_to_bottom_panel wraps the panel in an EditorDock that allows only the
# horizontal layout, so it can never float. On 4.6+ build the dock ourselves with floating allowed.
func _add_panel() -> void:
	if not ClassDB.class_exists(&"EditorDock"):
		_button = add_control_to_bottom_panel(_panel, "Sequencer")
		return
	_dock = ClassDB.instantiate(&"EditorDock")
	_dock.set("title", "Sequencer")
	_dock.set("default_slot", ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_SLOT_BOTTOM"))
	_dock.set("available_layouts",
			ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_LAYOUT_HORIZONTAL")
			| ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_LAYOUT_FLOATING"))
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dock.add_child(_panel)
	call(&"add_dock", _dock)


func _remove_panel() -> void:
	if _dock != null:
		call(&"remove_dock", _dock)
		_dock.remove_child(_panel)
		_dock.queue_free()
		_dock = null
	elif _float_win != null:
		# Editor closing or plugin turned off while floating: keep "floating" so it reopens that way.
		_close_float_window()
	else:
		remove_control_from_bottom_panel(_panel)
		_button = null


# --- floating window (Godot 4.5) ---------------------------------------------------------------
# 4.5 has no EditorDock, so a bottom panel item cannot float. The panel moves into its own Window
# instead and back again. On 4.6+ the dock's own "Make Floating" does this and these do nothing.

## True when the toolbar's "float" button applies: 4.5 (no EditorDock) and the editor is not in
## single window mode (the editor's own floating panels need the same).
func can_float() -> bool:
	return _dock == null and EditorInterface.is_multi_window_enabled()


func is_floating() -> bool:
	return _float_win != null


func set_floating(on: bool) -> void:
	if _panel == null or on == is_floating() or (on and not can_float()):
		_panel_floating_changed()
		return
	if on:
		remove_control_from_bottom_panel(_panel)
		_button = null
		_float_win = FloatWindow.new()
		_float_win.close_requested.connect(set_floating.bind(false))
		EditorInterface.get_base_control().add_child(_float_win)
		_float_win.hold(_panel)
		var rect: Rect2i = _meta("window_rect", Rect2i())
		if rect.size.x > 0 and rect.size.y > 0:
			_float_win.initial_position = Window.WINDOW_INITIAL_POSITION_ABSOLUTE
			_float_win.position = rect.position
			_float_win.size = rect.size
		else:
			_float_win.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
			_float_win.size = Vector2i(Vector2(DEFAULT_FLOAT_SIZE) * EditorInterface.get_editor_scale())
		_float_win.show()
		_float_win.grab_focus()
		_set_meta("floating", true)
	else:
		_close_float_window()
		_panel.size_flags_horizontal = Control.SIZE_FILL
		_panel.size_flags_vertical = Control.SIZE_FILL
		_button = add_control_to_bottom_panel(_panel, "Sequencer")
		make_bottom_panel_item_visible(_panel)
		_set_meta("floating", false)
	_panel_floating_changed()


func _close_float_window() -> void:
	_set_meta("window_rect", Rect2i(_float_win.position, _float_win.size))
	_float_win.release(_panel)
	_float_win.queue_free()
	_float_win = null


func _panel_floating_changed() -> void:
	if _panel != null:
		_panel.floating_changed(is_floating())


func _meta(key: String, default: Variant) -> Variant:
	return EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, key, default)


func _set_meta(key: String, value: Variant) -> void:
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, key, value)


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if _panel != null:
		return _panel.forward_3d_gui_input(camera, event)
	return AFTER_GUI_INPUT_PASS


func _forward_3d_draw_over_viewport(overlay: Control) -> void:
	if _panel != null:
		_panel.draw_over_viewport(overlay)


# Preview state must never reach the scene file: restore before saving, re-apply after.
# _apply_changes runs before the scene is packed (_save_external_data runs after it), so this is
# where the preview nodes lose their owner. It also runs without a save: always re-apply.
func _apply_changes() -> void:
	if _panel != null:
		_panel.before_save()
		_panel.after_save.call_deferred()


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
