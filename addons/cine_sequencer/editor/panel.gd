@tool
extends VBoxContainer
## Bottom panel "Sequencer" (DESIGN_EDITOR 2 to 8): toolbar, outliner (with the time field in its
## header and the transport under it), timeline (with the range bar under it), the key inspector
## proxy, context menus, shortcuts, keying from the scene, auto key, save and reload from disk.
## Edits go through commands.gd, the preview through preview.gd. Editor only, no class_name.

const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")
const Transport := preload("res://addons/cine_sequencer/editor/transport.gd")
const RangeBar := preload("res://addons/cine_sequencer/editor/range_bar.gd")
const EmptyState := preload("res://addons/cine_sequencer/editor/empty_state.gd")
const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const CurveView := preload("res://addons/cine_sequencer/editor/curve_view.gd")
const CurveWindow := preload("res://addons/cine_sequencer/editor/curve_window.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")
const Preview := preload("res://addons/cine_sequencer/editor/preview.gd")
const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")
const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")
const SequencePicker := preload("res://addons/cine_sequencer/editor/sequence_picker.gd")
const InspectorKeys := preload("res://addons/cine_sequencer/editor/inspector_keys.gd")
const Thumbnails := preload("res://addons/cine_sequencer/editor/thumbnails.gd")
const Ghosts := preload("res://addons/cine_sequencer/editor/ghosts.gd")
const NodeInfo := preload("res://addons/cine_sequencer/editor/node_info.gd")
const Shortcuts := preload("res://addons/cine_sequencer/editor/shortcuts.gd")
const Overlay := preload("res://addons/cine_sequencer/editor/viewport_overlay.gd")
const PreviewWindow := preload("res://addons/cine_sequencer/editor/preview_window.gd")
const MotionTrail := preload("res://addons/cine_sequencer/editor/motion_trail.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")
const RenderMovie := preload("res://addons/cine_sequencer/editor/render_movie.gd")
const LiveEditor := preload("res://addons/cine_sequencer/editor/live_editor.gd")

## Editor theme icons of the built-in tracks (a project track: `icon` in its register_track info)
## and of the value type of a Property track.
const TRACK_ICONS := {"Transform": "Transform3D", "Visibility": "GuiVisibilityVisible",
		"Camera Cut": "Camera3D", "Event": "Signal", "Spawn": "Instance", "Attach": "BoneAttachment3D",
		"Time": "Timer", "Reference": "Curve", "Noise": "NoiseTexture2D", "Shake": "CameraAttributesPractical",
		"Haptic": "InputEventJoypadMotion", "Rig Rail": "Path3D", "Rig Orbit": "ToolRotate",
		"Rig Framing": "Camera3D", "Rig Look-at": "LookAtModifier3D", "Animation Player": "AnimationPlayer",
		"Animation Tree": "AnimationTree"}
const TYPE_ICONS := {TYPE_BOOL: "bool", TYPE_INT: "int", TYPE_FLOAT: "float", TYPE_STRING: "String",
		TYPE_STRING_NAME: "StringName", TYPE_VECTOR2: "Vector2", TYPE_VECTOR3: "Vector3",
		TYPE_VECTOR4: "Vector4", TYPE_COLOR: "Color"}
## How long a message stays in the toolbar.
const STATUS_SECONDS := 6.0
## Shift + Left / Right: frames the playhead jumps.
const JUMP_FRAMES := 10
## - / =: zoom factor per key press.
const KEY_ZOOM := 1.5
## Project metadata (editor settings, not in the project files) of the recent sequences list.
const META_SECTION := "cine_sequencer"
const META_RECENT := "recent_sequences"
## Project metadata of the snap toggle and the snap menu options: {on, <SNAP_DEFAULTS keys>}.
const META_SNAP := "snap"
const META_VIEW := "view"
## Most scene children listed in the "Child node" menu.
const MAX_CHILD_ITEMS := 200
## Inspector properties of a Node3D that add (channels of) the Transform track.
const TRANSFORM_PARTS := {"position": CineTransformTrack.LOC, "rotation": CineTransformTrack.ROT,
		"scale": CineTransformTrack.SCL}
## Track types listed first in a binding's "+" menu, right under "Property".
const TOP_TYPES := ["Transform", "Visibility", "Attach"]
## Colours of a marker's "Color" menu (UX review E12). The first is CineMarker's default.
const MARKER_COLORS := [["Yellow", Color(0.9, 0.75, 0.3)], ["Orange", Color(0.95, 0.5, 0.2)],
		["Red", Color(0.9, 0.3, 0.3)], ["Pink", Color(0.9, 0.45, 0.7)], ["Purple", Color(0.6, 0.45, 0.9)],
		["Blue", Color(0.35, 0.55, 0.95)], ["Cyan", Color(0.3, 0.8, 0.85)], ["Green", Color(0.45, 0.8, 0.4)],
		["Gray", Color(0.65, 0.65, 0.65)]]

var plugin: EditorPlugin
## editor/updater.gd, set by plugin.gd. Null in tests (no update button then).
var updater: Node

# Host interface for the outliner and the timeline.
var sequence: CineSequence
var rows := Rows.new()
var sel := Selection.new()
var cmd: Commands
var time := 0.0
var snap_on := true
## Snap menu options (TimelineView.SNAP_DEFAULTS keys), kept per project in the editor metadata.
var snap_opts: Dictionary = TimelineView.SNAP_DEFAULTS.duplicate()
var show_frames := true
var autokey := false
## Playback loops over the selection range (UX review E1). Not saved.
var loop_selection := false
## Ripple edits (toolbar Ripple, DESIGN_EDITOR 5.1): deleting / trimming sections moves the later
## sections of their track.
var ripple := false
var timeline: TimelineView
## The curve editor (DESIGN_EDITOR 10): its own window (curve_window.gd), shown by the toolbar's
## Curves toggle; curve_view is the window's curve view.
var curve_view: CurveView
var _curve_win: CurveWindow
var outliner: Outliner
var thumbs: Thumbnails

var preview := Preview.new()
var proxy := KeyInspector.new()
var inspector_plugin: InspectorKeys

var _toolbar: Toolbar
var _transport: Transport
var _range_bar: RangeBar
var _empty: EmptyState
var _vscroll: VScrollBar
var _add_btn: MenuButton
var _filter: LineEdit
var _row_filter_btn: MenuButton   # the row toggles (rows.gd: isolate, only keyed, scene selection)
var _opening_recent := false
var _menu: PopupMenu
var _row_menu: PopupMenu
var _menu_actions: Dictionary = {}
var _menu_next_id := 0
var _rename_dlg: ConfirmationDialog
var _rename_edit: LineEdit
var _rename_target: Resource
var _preview_names: Dictionary = {}  # see _sync_preview_names()
var _prop_dlg: ConfirmationDialog
var _prop_filter: LineEdit
var _prop_list: ItemList
var _prop_binding: CineBinding
var _file_dlg: EditorFileDialog
var _reload_dlg: ConfirmationDialog
var _scene_dlg: ConfirmationDialog       # "change the scene of the sequence?"
var _seq_dlg: ConfirmationDialog         # "open the scene saved with the sequence?"
var _scene_file_dlg: EditorFileDialog
var _seq_file_dlg: EditorFileDialog
var _seq_picker: SequencePicker
## Ghost overlay of a recording (TOOLS 3.4): View > Ghost.
var ghosts := Ghosts.new()
var ghost_lock := false
var _ghost_dlg: EditorFileDialog
var _new_seq_dlg: EditorFileDialog
var _copy_seq_dlg: EditorFileDialog
var _track_clip: Array = []   # copy_tracks: track copies for "Paste tracks"
var _time_dlg: ConfirmationDialog       # "Set key time..."
var _time_dlg_edit: LineEdit
var _color_popup: PopupPanel            # the folder colour picker, made on first use
var _color_picker: ColorPicker
var _color_folder: CineFolder
var _num_dlg: ConfirmationDialog        # insert time / scale key times
var _num_dlg_edit: LineEdit
var _num_dlg_ok: Callable
var _cond_dlg: ConfirmationDialog       # "Condition..."
var _cond_edit: LineEdit
var _cond_every: CheckBox
var _cond_ok: Callable
var _pending_scene := ""
var _pending_seq := ""
var _pending_seq_scene := ""
var _lock: ViewportLock
var _last_lock := ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA
## Outliner camera lock: the camera binding or the Camera Cut track the 3D view looks through, null
## when off (one at a time, not saved).
var _cam_lock: Resource
## View menu options (kept in the project metadata, META_VIEW): guides (viewport_overlay.gd keys),
## shake (show Noise and Shake in the preview), window (the preview window always while locked),
## viewport (the 3D view the lock and Pilot use).
var view_opts := {"aspect": 0, "thirds": false, "cross": false, "safe": false, "shake": true,
		"window": false, "viewport": 0, "curve_sync": false}
var _preview_win: Window
## Sequence checks (DESIGN_EDITOR 12): the last messages, recomputed a second after an edit.
var checks: Array = []
var _checks_dirty := true
var _checks_wait := 0.0
var _check_popup: PopupPanel
var _check_list: ItemList
## Motion Trail (View menu, DESIGN_EDITOR 9.3): the selected binding's path in the 3D view.
var _trail := MotionTrail.new()
var _trail_dirty := true
var _trail_wait := 0.0
## While a trail key is dragged: {index, start: world position, values: {channel: value}, node}.
var _trail_drag := {}
var _overlay_lock := -1
var _scene_player: CinePlayer
## Entered subsequences (stage 7): [{seq: the parent sequence, section: the Sub / Shot section}],
## root first. `sequence` is then the edited child; the preview plays the root.
var _sub_stack: Array = []
var _mtime: Dictionary = {}          # path -> modified time at load / save
var _eval_xf: Dictionary = {}        # Node3D -> global transform written by the last evaluation
var _connected_ur := false
var _sync_wait := 0.0                # seconds to the next _sync_scene_nodes()
var _sync_ctx: CineContext           # the preview session it last looked at
var _edit_frame := -1                # frame whose edit was shown already (_on_edited)
var _proxy_dirty := false            # the key inspector's values are to be read again
var _proxy_fields: Array[Node] = []   # the inspector's fields of the proxy
var _node_sig := 0                   # names / parents of the bound scene nodes at the last check


func _ready() -> void:
	add_theme_constant_override("separation", 0)
	rows.scale = _editor_scale()
	_lock = ViewportLock.new()
	_lock.log_fn = log_line
	_toolbar = Toolbar.new()
	_toolbar.panel = self
	_toolbar.build()
	add_child(_toolbar)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = int(360 * _editor_scale())   # outliner width
	add_child(split)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.custom_minimum_size.x = 200 * _editor_scale()
	split.add_child(left)
	# Like the Scene dock's top bar: a flat "+" icon button, then the filter box; then the current
	# time field (UE: top left).
	var head := HBoxContainer.new()
	head.custom_minimum_size.y = TimelineView.HEAD_H * _editor_scale()
	head.add_theme_constant_override("separation", 2)
	left.add_child(head)
	_add_btn = MenuButton.new()
	_add_btn.text = "+"
	_add_btn.flat = true
	_add_btn.focus_mode = Control.FOCUS_NONE
	_add_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add_btn.tooltip_text = "Add: the node selected in the scene, a spawnable, an Empty Node, a camera, a node type of the project, master tracks, a folder"
	_add_btn.set_disable_shortcuts(true)   # its accelerators are only shown, the panel keys them
	_add_btn.about_to_popup.connect(_fill_add_menu)
	_add_btn.get_popup().id_pressed.connect(_on_menu_id)
	head.add_child(_add_btn)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter Rows"
	_filter.tooltip_text = "Show only the rows whose name holds this text (and the rows above / below them)"
	_filter.clear_button_enabled = true
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_filter.text_changed.connect(set_filter)
	_filter.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE and _filter.text != "":
			_filter.clear()
			set_filter("")
			_filter.accept_event())
	head.add_child(_filter)
	_row_filter_btn = MenuButton.new()
	_row_filter_btn.text = "Filter"
	_row_filter_btn.flat = true
	_row_filter_btn.focus_mode = Control.FOCUS_NONE
	_row_filter_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row_filter_btn.tooltip_text = "Show only some rows: the isolated ones, rows with keys, the nodes selected in the scene"
	_row_filter_btn.about_to_popup.connect(_fill_row_filter_menu)
	_row_filter_btn.get_popup().id_pressed.connect(_on_menu_id)
	head.add_child(_row_filter_btn)
	_transport = Transport.new()
	_transport.panel = self
	_transport.build()
	head.add_child(_transport.picked_label)
	head.add_child(_transport.time_edit)
	outliner = Outliner.new()
	outliner.host = self
	outliner.set_ui_scale(_editor_scale())
	rows.label_fn = outliner.label_of
	rows.groups_fn = outliner.groups_of
	outliner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(outliner)
	# The transport under the outliner (UE: bottom left).
	left.add_child(_transport)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 0)
	split.add_child(right)
	var lanes := HBoxContainer.new()
	lanes.add_theme_constant_override("separation", 0)
	lanes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(lanes)
	timeline = TimelineView.new()
	timeline.host = self
	timeline.set_ui_scale(_editor_scale())
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lanes.add_child(timeline)
	# Over the timeline while no sequence is open.
	_empty = EmptyState.new()
	_empty.host = self
	_empty.build()
	timeline.add_child(_empty)
	_vscroll = VScrollBar.new()
	_vscroll.value_changed.connect(func(v):
		timeline.set_scroll_y(v)
		outliner.queue_redraw())
	lanes.add_child(_vscroll)
	timeline.resized.connect(_update_scroll)
	# The range bar under the timeline, in the transport's row.
	_range_bar = RangeBar.new()
	_range_bar.host = self
	_range_bar.build()
	right.add_child(_range_bar)
	timeline.draw.connect(_range_bar.refresh)
	_fit_footer.call_deferred()

	thumbs = Thumbnails.new()
	thumbs.preview = preview
	preview.own_delay = 0.15
	thumbs.pixel_h = int((Rows.THUMB_H - 6.0) * _editor_scale())
	thumbs.can_render = func() -> bool:
		return timeline._drag == "" and not cmd.is_open() and not _lock.is_piloting()
	thumbs.updated.connect(timeline.queue_redraw)
	add_child(thumbs)

	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu_id)
	add_child(_menu)
	# The row menu: its Pin / Lock / Enable check items toggle and keep it open.
	_row_menu = PopupMenu.new()
	_row_menu.hide_on_checkable_item_selection = false
	_row_menu.id_pressed.connect(_on_menu_id)
	add_child(_row_menu)
	_build_dialogs()
	_curve_win = CurveWindow.new()
	add_child(_curve_win)
	_curve_win.build(self)
	curve_view = _curve_win.curve_view
	timeline.draw.connect(_curve_win.refresh)

	cmd = Commands.new(null, null)
	cmd.edited.connect(_on_edited)
	sel.changed.connect(func():
		timeline.queue_redraw()
		outliner.queue_redraw()
		_curve_win.refresh())
	proxy.node_of = preview.node_of
	proxy.on_keys_moved = func(ks):
		sel.keys = ks
		timeline.queue_redraw()
	preview.time_changed.connect(_on_time_changed)
	_update_enabled()
	set_process(true)


## The editor's display scale (1 outside the editor): the drawn parts' sizes are multiplied by it.
static func _editor_scale() -> float:
	return EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0


func setup_editor() -> void:
	cmd.ur = plugin.get_undo_redo()
	if not _connected_ur:
		_connected_ur = true
		plugin.get_undo_redo().history_changed.connect(_on_history_changed)
		EditorInterface.get_inspector().property_edited.connect(_on_inspector_edited)
		_register_shortcuts()
		EditorInterface.get_editor_settings().settings_changed.connect(_read_shortcuts)
		EditorInterface.get_resource_filesystem().filesystem_changed.connect(_on_filesystem_changed)
		# A saved script can change what the inspector lists for a node.
		EditorInterface.get_resource_filesystem().filesystem_changed.connect(_clear_labels)
		plugin.scene_changed.connect(_on_scene_changed)
		EditorInterface.get_selection().selection_changed.connect(_on_scene_selection_changed)
		plugin.scene_closed.connect(func(_p): _on_scene_changed(EditorInterface.get_edited_scene_root()))
	inspector_plugin = InspectorKeys.new()
	inspector_plugin.panel = self
	plugin.add_inspector_plugin(inspector_plugin)
	_toolbar.float_btn.visible = plugin.can_float()
	_load_snap()
	_load_view()
	_curve_win.set_sync(bool(view_opts.curve_sync), false)
	_filter.right_icon = _theme_icon("Search")
	var filter_icon := _theme_icon("AnimationFilter")
	if filter_icon != null:
		_row_filter_btn.icon = filter_icon
		_row_filter_btn.text = ""
		_row_filter_btn.theme_type_variation = &"FlatMenuButton"
	var add_icon := _theme_icon("Add")
	if add_icon != null:
		_add_btn.icon = add_icon
		_add_btn.text = ""
		_add_btn.theme_type_variation = &"FlatMenuButton"


## A refusal or a problem (a locked track, nothing to key, a missing file): the status line, and a
## toast in the editor's toaster (a warning, or an error), which is harder to miss.
func warn(msg: String, error := false) -> void:
	log_line(msg)
	if Engine.is_editor_hint() and EditorInterface.has_method(&"get_editor_toaster"):
		var toaster: Object = EditorInterface.call(&"get_editor_toaster")
		if toaster != null and toaster.has_method(&"push_toast"):
			toaster.call(&"push_toast", "Sequencer: " + msg, 2 if error else 1)   # EditorToaster.SEVERITY_*


## Prints a message and shows it in the toolbar for a few seconds (status: false prints only).
func log_line(msg: String, status := true) -> void:
	print("[Sequencer] ", msg)
	if not status or _toolbar == null or _toolbar.status == null:
		return
	_toolbar.status.text = msg
	if is_inside_tree():
		get_tree().create_timer(STATUS_SECONDS).timeout.connect(func():
			if is_instance_valid(_toolbar) and _toolbar.status.text == msg:
				_toolbar.status.text = "")


# --- update ------------------------------------------------------------------------------------------

## updater.update_available: show the toolbar's Update button.
func show_update(version: String, notes: String) -> void:
	_toolbar.update_btn.visible = true
	_toolbar.update_btn.tooltip_text = "Cine Sequencer %s is available (installed: %s). Click to install" % [
			version, updater.current_version()]
	_toolbar.update_btn.set_meta(&"notes", notes)


func confirm_update() -> void:
	if updater == null:
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = "Update Cine Sequencer"
	var notes := str(_toolbar.update_btn.get_meta(&"notes", "")).strip_edges()
	dlg.dialog_text = "Install Cine Sequencer %s (installed: %s)?\n\nres://addons/cine_sequencer/ is replaced and the editor restarts (open scenes are saved).%s" % [
			updater.latest_version, updater.current_version(),
			("\n\n" + notes.left(1500)) if notes != "" else ""]
	dlg.ok_button_text = "Install and Restart"
	dlg.confirmed.connect(func(): updater.install())
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free())
	EditorInterface.get_base_control().add_child(dlg)
	dlg.popup_centered(Vector2i(Vector2(520, 0) * EditorInterface.get_editor_scale()))


# --- opening -----------------------------------------------------------------------------------------

func open_sequence(seq: CineSequence, scene_player: CinePlayer) -> void:
	# The temporary preview player shows in the Scene dock: selecting it is not "open from a player".
	if scene_player != null and preview.is_preview_node(scene_player):
		return
	if seq == sequence and scene_player == _scene_player and preview.is_ready() and _sub_stack.is_empty():
		return
	_stop_drags()
	if _lock.is_piloting():
		_lock.set_pilot(false)
	_toolbar.pilot_btn.set_pressed_no_signal(false)
	if _cam_lock != null:
		_set_camera_lock(null)
	preview.close()
	preview.set_focus([])
	_sub_stack.clear()
	_toolbar.set_sub_back("")
	thumbs.clear()
	sequence = seq
	_scene_player = scene_player
	_checks_dirty = true
	_checks_wait = 0.5
	if seq == null:
		checks = []
		_toolbar.show_checks(0, 0)
	cmd.sequence = seq
	pick_time(-1.0)
	sel.clear(false)
	rows.collapsed.clear()
	rows.expanded.clear()
	rows.isolate = []   # objects of the sequence left
	_update_row_filter_btn()
	if seq == null:
		_refresh_view()
		return
	seq.migrate()
	seq.ensure_ids()
	# Former track type names, "color:a" tracks -> Color tracks: the sequence then needs a save.
	var upgraded := Commands.upgrade(seq)
	if upgraded > 0:
		cmd.dirty[seq] = true
	if seq.resource_path != "":
		_mtime[seq.resource_path] = FileAccess.get_modified_time(seq.resource_path)
	_apply_range()
	_open_preview()
	_refresh_view()
	_remember_recent()
	timeline.frame_range(0.0, seq.length)
	var root := EditorInterface.get_edited_scene_root()
	if seq.preview_scene != "" and root != null and root.scene_file_path != seq.preview_scene:
		log_line("This sequence was made to be previewed in %s" % seq.preview_scene)


## Drops every running mouse drag and the edit it holds open, before the panel shows another sequence:
## the views would go on with rows and keys of the old one.
func _stop_drags() -> void:
	timeline._cancel_drag()
	outliner.stop_drag()
	_curve_win.timeline._cancel_drag()
	_curve_win.outliner.stop_drag()
	curve_view.stop_drag()
	_trail_drag = {}
	if cmd.is_open():
		cmd.cancel()


func _open_preview() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if sequence == null:
		return
	if root == null:
		warn("Open a scene to preview the sequence on.")
		return
	preview.open(root_sequence(), root, _scene_player)
	preview.player.editor_shake = bool(view_opts.shake)
	_lock.lock_camera = preview.lock_camera
	if _cam_lock != null:
		_apply_camera_lock()
	if not preview.player.evaluated.is_connected(_on_evaluated):
		preview.player.evaluated.connect(_on_evaluated)
	log_line("Opened %s on %s" % [_seq_title(), root.name], false)


## The value captured for a track when the preview started (the timeline tints gradient bars with
## the colour components the track does not key).
func track_base(tr: CineTrack) -> Variant:
	return preview.pre_of(tr) if preview.is_ready() else null


func _seq_title() -> String:
	if sequence == null:
		return "No sequence"
	var n := sequence.resource_path.get_file() if sequence.resource_path != "" else "(unsaved sequence)"
	return n + (" (*)" if cmd.dirty.has(sequence) else "")


# --- breadcrumb and recent sequences ---------------------------------------------------------------

## The toolbar's "scene > sequence *" from the edited scene and the open sequence.
func _update_crumb() -> void:
	if _toolbar == null or _toolbar.seq_btn == null:
		return
	var root := EditorInterface.get_edited_scene_root() if Engine.is_editor_hint() else null
	var scene_name := ""
	if root != null:
		scene_name = root.scene_file_path.get_file().get_basename() if root.scene_file_path != "" else String(root.name)
	var seq_name := "No sequence"
	if sequence != null:
		var path := sequence.resource_path
		if not _sub_stack.is_empty():
			seq_name = _sub_path_label()
		elif path == "" or path.contains("::"):
			seq_name = "%s (in the scene)" % (_scene_player.name if _scene_player != null else "sequence")
		else:
			seq_name = path.get_file().get_basename()
	elif _scene_player != null:
		seq_name = "CinePlayer has no sequence"
	var res_icon := SequenceFiles.icon()
	_toolbar.set_crumb(scene_name, _theme_icon("PackedScene"), seq_name,
			res_icon if res_icon != null else _theme_icon("Object"),
			sequence != null and cmd.dirty.has(sequence))
	_toolbar.scene_btn.tooltip_text = "%s\nClick: recent scenes, or browse (the open sequence can move to it)" % [
			root.scene_file_path if root != null else "(no scene)"]
	_toolbar.seq_btn.tooltip_text = "%s\nClick: sequences opened recently in this project, or browse" % [
			sequence.resource_path if sequence != null else "(no sequence)"]


static func _is_file_sequence(seq: CineSequence) -> bool:
	return seq != null and seq.resource_path != "" and not seq.resource_path.contains("::")


func _recent() -> Array:
	return EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, META_RECENT, [])


## Puts the open sequence (a .tres of its own) first in the recent list, with the edited scene.
func _remember_recent() -> void:
	if not Engine.is_editor_hint() or not _is_file_sequence(sequence):
		return
	var root := EditorInterface.get_edited_scene_root()
	var scene := root.scene_file_path if root != null else ""
	var list := Toolbar.push_recent(_recent(), sequence.resource_path, scene, FileAccess.file_exists)
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, META_RECENT, list)


## The sequence button's menu: the recent sequences of this project (the open one greyed out),
## then every sequence of the project (Open) and the file dialog (Browse).
func show_recent(btn: Control) -> void:
	_menu_reset(_menu)
	var icon := SequenceFiles.icon()
	var list := _recent().filter(func(e): return e is Dictionary and FileAccess.file_exists(str(e.get("path", ""))))
	for e in list:
		var path := str(e.path)
		var scene := str(e.get("scene", ""))
		var text := path.get_file().get_basename()
		if scene != "":
			text += "   (%s)" % scene.get_file().get_basename()
		var current := sequence != null and sequence.resource_path == path
		_menu_add(_menu, text, func(): pick_sequence(path), current, icon)
		_menu.set_item_tooltip(_menu.item_count - 1, path + ("\nScene: " + scene if scene != "" else ""))
	if not list.is_empty():
		_menu.add_separator()
	_menu_add(_menu, "Open...", open_sequence_dialog, false, icon)
	_menu_add(_menu, "Browse...", func(): _seq_file_dlg.popup_file_dialog(), false, _theme_icon("Load"))
	_popup(btn.get_screen_position() + Vector2(0, btn.size.y))


## The recent sequences of this project ([{path, scene}], the empty state lists them).
func recent_sequences() -> Array:
	return _recent() if Engine.is_editor_hint() else []


## The list of the CineSequence files in the project.
func open_sequence_dialog() -> void:
	_seq_picker.open(_recent().filter(func(e): return e is Dictionary).map(func(e): return str(e.get("path", ""))),
			_editor_scale())


## folder: where the dialog starts ("" = where it was last).
func new_sequence_dialog(folder := "") -> void:
	if folder != "":
		_new_seq_dlg.current_dir = folder
	_new_seq_dlg.popup_file_dialog()


## Creates a sequence file at path (previewed on the edited scene, marked authored so the builder
## does not overwrite it) and opens it.
func create_sequence(path: String) -> void:
	var seq := CineSequence.new()
	seq.authored = true
	var root := EditorInterface.get_edited_scene_root()
	if root != null and root.scene_file_path != "":
		seq.preview_scene = root.scene_file_path
	var err := ResourceSaver.save(seq, path)
	if err != OK:
		warn("Could not save %s (%s)" % [path, error_string(err)], true)
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as CineSequence
	if loaded != null:
		EditorInterface.edit_resource(loaded)
		open_sequence(loaded, null)


## The scene button's menu: scenes open in the editor and scenes of the recent sequences (the edited
## one greyed out), then Browse.
func show_scene_menu(btn: Control) -> void:
	_menu_reset(_menu)
	var icon := _theme_icon("PackedScene")
	var root := EditorInterface.get_edited_scene_root()
	var current := root.scene_file_path if root != null else ""
	var scenes: Array = []
	if sequence != null and sequence.preview_scene != "":
		scenes.append(sequence.preview_scene)
	for p in EditorInterface.get_open_scenes():
		scenes.append(str(p))
	for e in _recent():
		if e is Dictionary:
			scenes.append(str(e.get("scene", "")))
	var seen := {}
	for p in scenes:
		if p == "" or seen.has(p) or not FileAccess.file_exists(p):
			continue
		seen[p] = true
		var path: String = p
		var text := path.get_file().get_basename()
		if sequence != null and path == sequence.preview_scene:
			text += "   (scene of the sequence)"
		_menu_add(_menu, text, func(): pick_scene(path), path == current, icon)
		_menu.set_item_tooltip(_menu.item_count - 1, path)
	if not seen.is_empty():
		_menu.add_separator()
	_menu_add(_menu, "Browse...", func(): _scene_file_dlg.popup_file_dialog(), false, _theme_icon("Load"))
	_popup(btn.get_screen_position() + Vector2(0, btn.size.y))


## A scene picked from the scene button: with a sequence open, asks whether the sequence moves to
## it (its preview scene changes) or the scene only opens.
func pick_scene(path: String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root != null and root.scene_file_path == path:
		return
	if sequence == null:
		_open_scene(path)
		return
	_pending_scene = path
	_scene_dlg.dialog_text = "Change the scene of %s to %s?\n\nChange: the sequence is previewed in this scene from now on (saved with the sequence).\nOpen only: opens the scene, the sequence keeps its scene." % [
			_seq_title(), path.get_file()]
	_scene_dlg.popup_centered()


func _open_scene(path: String) -> void:
	if FileAccess.file_exists(path):
		EditorInterface.open_scene_from_path(path)


## The open sequence moves to the scene: its preview_scene (an undo step) and the scene opened.
func _change_sequence_scene(path: String) -> void:
	if sequence != null and sequence.preview_scene != path:
		cmd.set_props(sequence, {"preview_scene": path}, "Sequence scene")
	_open_scene(path)


## A sequence picked from the sequence button: when the scene saved with it (its preview scene,
## else the scene it was last edited in) is not the edited one, asks whether to open that scene.
func pick_sequence(path: String) -> void:
	if not FileAccess.file_exists(path):
		warn("%s is gone" % path)
		return
	var seq := load(path) as CineSequence
	if seq == null:
		warn("%s is not a sequence" % path)
		return
	if _other_scene_of(seq) == "":
		open_sequence(seq, null)
	else:
		_ask_scene(seq)


## The editor edits a sequence (double click in the FileSystem dock): like pick_sequence(), but it
## does not ask for the sequence that is open already or that a CinePlayer of the edited scene plays.
func edit_sequence(seq: CineSequence) -> void:
	if root_sequence() == seq or _other_scene_of(seq) == "" \
			or _plays(EditorInterface.get_edited_scene_root(), seq):
		open_sequence(seq, null)
		return
	# Deferred: the editor is still switching to the resource, and the caller may open it itself.
	_ask_scene_unless_open.call_deferred(seq)


func _ask_scene_unless_open(seq: CineSequence) -> void:
	if root_sequence() != seq:
		_ask_scene(seq)


static func _plays(node: Node, seq: CineSequence) -> bool:
	if node == null:
		return false
	if node is CinePlayer and node.sequence == seq:
		return true
	return node.get_children().any(func(c): return _plays(c, seq))


## The scene saved with a sequence when it is not the edited one, else "". Only for a sequence with
## a file of its own.
func _other_scene_of(seq: CineSequence) -> String:
	if not _is_file_sequence(seq):
		return ""
	var scene := saved_scene_of(seq)
	var root := EditorInterface.get_edited_scene_root()
	return "" if root != null and root.scene_file_path == scene else scene


func _ask_scene(seq: CineSequence) -> void:
	var path := seq.resource_path
	var scene := saved_scene_of(seq)
	_pending_seq = path
	_pending_seq_scene = scene
	_seq_dlg.dialog_text = "Open %s with the scene saved with it (%s)?\n\nOpen scene: switches to that scene.\nKeep scene: previews it in the scene open now." % [
			path.get_file(), scene.get_file()]
	_seq_dlg.popup_centered()


## Inspector header "Open in Sequencer": on the scene open now, without asking.
func open_in_sequencer(seq: CineSequence) -> void:
	open_sequence(seq, null)
	plugin.show_panel()


## Inspector header "Open with Scene".
func open_with_scene(seq: CineSequence) -> void:
	var scene := saved_scene_of(seq)
	if _is_file_sequence(seq):
		open_recent(seq.resource_path, scene)
	else:   # inside a scene or another sequence: there is no file to load
		_open_scene(scene)
		open_sequence(seq, null)
	plugin.show_panel()


## FileSystem dock menu "Open in Sequencer".
func open_file_in_sequencer(path: String) -> void:
	plugin.show_panel()
	pick_sequence(path)


## The scene a sequence goes with: its preview_scene, else the scene of its recent entry.
func saved_scene_of(seq: CineSequence) -> String:
	if seq.preview_scene != "" and FileAccess.file_exists(seq.preview_scene):
		return seq.preview_scene
	for e in _recent():
		if e is Dictionary and str(e.get("path", "")) == seq.resource_path:
			var sc := str(e.get("scene", ""))
			return sc if FileAccess.file_exists(sc) else ""
	return ""


## Opens a sequence, first opening the scene (when given, it exists and another scene is edited).
func open_recent(path: String, scene: String) -> void:
	if not FileAccess.file_exists(path):
		warn("%s is gone" % path)
		return
	var root := EditorInterface.get_edited_scene_root()
	if scene != "" and FileAccess.file_exists(scene) and (root == null or root.scene_file_path != scene):
		# The scene switch must not record the sequence open now with the new scene.
		_opening_recent = true
		EditorInterface.open_scene_from_path(scene)
		_opening_recent = false
	var seq := load(path) as CineSequence
	if seq == null:
		warn("%s is not a sequence" % path)
		return
	open_sequence(seq, null)


func shutdown() -> void:
	if inspector_plugin != null and plugin != null:
		plugin.remove_inspector_plugin(inspector_plugin)
		inspector_plugin = null
	if _connected_ur and plugin != null:
		var ur := plugin.get_undo_redo()
		if ur.history_changed.is_connected(_on_history_changed):
			ur.history_changed.disconnect(_on_history_changed)
		var insp := EditorInterface.get_inspector()
		if insp.property_edited.is_connected(_on_inspector_edited):
			insp.property_edited.disconnect(_on_inspector_edited)
		var fs := EditorInterface.get_resource_filesystem()
		for fn in [_on_filesystem_changed, _clear_labels]:
			if fs.filesystem_changed.is_connected(fn):
				fs.filesystem_changed.disconnect(fn)
	if _lock != null:
		_lock.shutdown()
	if _preview_win != null and is_instance_valid(_preview_win):
		_preview_win.queue_free()
	_preview_win = null
	if _curve_win != null and is_instance_valid(_curve_win):
		_curve_win.hide()
	ghosts.close()
	preview.shutdown()
	proxy.release()


func _on_scene_changed(_root: Node) -> void:
	if sequence == null or _opening_recent:
		_update_crumb()
		return
	_scene_player = null
	_stop_drags()
	preview.close()
	thumbs.clear()
	_open_preview()
	_remember_recent()
	_update_crumb()
	thumbs.invalidate()
	timeline.queue_redraw()


# --- refresh -------------------------------------------------------------------------------------------

func _on_edited() -> void:
	if cmd.is_open():
		return   # live drag step: edited_live() handles it
	_edit_frame = Engine.get_process_frames()
	sel.prune(sequence)
	_refresh_view(false)
	preview.refresh()
	thumbs.invalidate()
	_trail_dirty = true
	_checks_dirty = true
	_checks_wait = 1.0
	_live_reload = true


## Any undo history of the editor changed (a scene edit too). An edit of the sequence itself was shown
## by _on_edited() just before.
func _on_history_changed() -> void:
	if sequence == null:
		return
	if _edit_frame == Engine.get_process_frames():
		_edit_frame = -1
		return
	_refresh_view()
	preview.refresh()
	thumbs.invalidate()


func edited_live() -> void:
	_live_reload = true   # sent at most ten times a second while dragging
	_apply_range()   # a ruler handle drag changes the playback range
	preview.refresh()
	thumbs.invalidate()
	# A clip dragged below the last sub track needs its row while the drag goes on. Other steps leave
	# the rows as they are.
	if rows.toggles_on() or rows.built_layout != Rows.layout_sig(sequence):
		rows.build(sequence)
		_update_scroll()
	outliner.queue_redraw()
	_proxy_dirty = true


## The outliner's search box: rows are filtered by name (rows.gd filter). The selection stays.
func set_filter(text: String) -> void:
	rows.filter = text
	rebuild_rows()


# --- row toggles (UX review E6) -----------------------------------------------------------------------

## The filter drop-down next to the search box: check items for the row toggles of rows.gd, and
## "Show All" to switch them off. They last for the session (not saved) and combine with the text.
func _fill_row_filter_menu() -> void:
	var m := _row_filter_btn.get_popup()
	_menu_reset(m)
	_menu_check(m, "Isolate Selected Rows", not rows.isolate.is_empty(),
			func(): set_isolate(rows.isolate.is_empty()), "AnimationFilter")
	_menu_check(m, "Only Rows with Keys", rows.only_keyed, func(): set_only_keyed(not rows.only_keyed), "KeyValue")
	_menu_check(m, "Only the Scene Selection", rows.scene_only, func(): set_scene_only(not rows.scene_only),
			"ListSelect")
	m.add_separator()
	_menu_add(m, "Show All Rows", func(): show_all_rows(), not rows.toggles_on(), "GuiVisibilityVisible")


## Isolate: only the selected rows (the focused track or binding, the tracks of the selected keys and
## sections) and what is under them. Taken when switched on; nothing selected: refused.
func set_isolate(on: bool) -> void:
	if on:
		var objs := isolate_targets()
		if objs.is_empty():
			warn("Select rows, keys or sections to isolate")
			return
		rows.isolate = objs
	else:
		rows.isolate = []
	_row_toggles_changed()


## The objects "Isolate Selected Rows" keeps.
func isolate_targets() -> Array:
	var out: Array = []
	if sel.track != null:
		out.append(sel.track)
	elif sel.binding != null:
		out.append(sel.binding)
	elif sel.folder != null:
		out.append(sel.folder)
	for k in sel.keys:
		if not out.has(k.track):
			out.append(k.track)
	for s in sel.sections:
		var tr := cmd.track_of_section(s)
		if tr != null and not out.has(tr):
			out.append(tr)
	return out


func set_only_keyed(on: bool) -> void:
	rows.only_keyed = on
	_row_toggles_changed()


## Only the bindings of the nodes selected in the scene (followed while on).
func set_scene_only(on: bool) -> void:
	rows.scene_only = on
	_update_scene_bindings()
	_row_toggles_changed()


func show_all_rows() -> void:
	rows.isolate = []
	rows.only_keyed = false
	rows.scene_only = false
	_row_toggles_changed()


func _row_toggles_changed() -> void:
	_update_row_filter_btn()
	rebuild_rows()


## The filter button is lit (accent) while a toggle is on.
func _update_row_filter_btn() -> void:
	if _row_filter_btn == null:
		return
	var on := rows.toggles_on()
	_row_filter_btn.modulate = outliner.pal.accent.lightened(0.2) if on else Color.WHITE
	_row_filter_btn.tooltip_text = "Row filters are on (Show All Rows switches them off)" if on \
			else "Show only some rows: the isolated ones, rows with keys, the nodes selected in the scene"


func _update_scene_bindings() -> void:
	var out: Array = []
	if rows.scene_only and Engine.is_editor_hint():
		for n in EditorInterface.get_selection().get_selected_nodes():
			var b := binding_for_node(n)
			if b != null and not out.has(b):
				out.append(b)
	rows.scene_bindings = out


func _on_scene_selection_changed() -> void:
	if rows.scene_only and sequence != null:
		_update_scene_bindings()
		rebuild_rows()


func rebuild_rows() -> void:
	rows.build(sequence)
	_update_scroll()
	timeline.queue_redraw()
	outliner.queue_redraw()


## labels: the nodes may have changed, what the inspector lists for them is read again (slow with many
## nodes). Not after an edit of the sequence.
func _refresh_view(labels := true) -> void:
	_apply_range()
	if labels:
		_clear_labels()
	rows.build(sequence)
	_update_scroll()
	_update_crumb()
	_update_enabled()
	_transport.update_time(time, sequence, show_frames, preview.is_playing())
	_toolbar.update_fps(sequence)
	_range_bar.refresh()
	timeline.queue_redraw()
	outliner.queue_redraw()
	_refresh_proxy_values()
	curves_changed()


func _clear_labels() -> void:
	outliner.clear_labels()
	_curve_win.outliner.clear_labels()


## Dims the toolbar, the "+" button and the filter box while no sequence is open.
func _update_enabled() -> void:
	var on := sequence != null
	_toolbar.set_sequence_enabled(on)
	_transport.set_sequence_enabled(on)
	_curve_win.set_sequence_enabled(on)
	_range_bar.set_sequence_enabled(on)
	_add_btn.disabled = not on
	_empty.visible = not on
	if not on:
		_empty.refresh()
	_filter.editable = on
	_filter.modulate.a = 1.0 if on else 0.4
	_row_filter_btn.disabled = not on
	if not on and _filter.text != "":
		_filter.clear()
		set_filter("")


func _update_scroll() -> void:
	if _vscroll == null or timeline == null:
		return
	var page := maxf(timeline.size.y - timeline.head_h, 1.0)
	_vscroll.max_value = maxf(rows.height + 20.0, page)
	_vscroll.page = page
	_vscroll.set_value_no_signal(timeline.scroll_y)


func scroll_changed() -> void:
	_vscroll.set_value_no_signal(timeline.scroll_y)
	outliner.queue_redraw()
	timeline.queue_redraw()


func _process(_delta: float) -> void:
	if _lock != null:
		_lock.process()
		_update_view_extras()
	preview.process()
	_update_ghosts()
	if preview.is_playing():
		_transport.update_time(time, sequence, show_frames, true)
	_check_gizmo_edits()
	preview.own_waiting(_delta)
	if sequence != null and preview.lost_player() and EditorInterface.get_edited_scene_root() == preview.root():
		var t := time
		_open_preview()
		scrub(t)
	# Ten times a second, and right away for the nodes of a new preview session.
	_sync_wait -= _delta
	if _sync_wait <= 0.0 or preview.context() != _sync_ctx:
		_sync_wait = 0.1
		_sync_ctx = preview.context()
		_sync_scene_nodes()
	# Once a frame, however many mouse moves there were.
	if _proxy_dirty:
		_proxy_dirty = false
		_refresh_proxy_values()
	_update_trail(_delta)
	_update_checks(_delta)
	_update_live(_delta)


# --- sequence checks (stage 8, DESIGN_EDITOR 12) ------------------------------------------------------

func run_checks() -> Array:
	if sequence == null:
		checks = []
	else:
		var resolve := func(b: CineBinding) -> int:
			if not preview.is_ready():
				return -1
			return 1 if preview.node_of(b.id) != null else 0
		var nodes := {}
		var bound: Array = []
		if preview.is_ready() and preview.context() != null:
			for b in sequence.all_bindings():
				var n: Node = preview.node_of(b.id) if b != null else null
				if n != null:
					nodes[b] = n
			bound = preview.context().targets.values().filter(func(n): return is_instance_valid(n))
		checks = Validator.check(sequence, resolve, nodes, bound)
	_toolbar.show_checks(Validator.count(checks, Validator.ERROR), Validator.count(checks, Validator.WARNING))
	return checks


func _update_checks(delta: float) -> void:
	if not _checks_dirty or sequence == null or cmd.is_open() or preview.is_playing():
		return
	_checks_wait -= delta
	if _checks_wait > 0.0:
		return
	_checks_dirty = false
	run_checks()


## The Check button: the messages in a list; picking one selects what it is about and moves the
## playhead there.
func open_check_list() -> void:
	run_checks()
	if _check_popup == null:
		_check_popup = PopupPanel.new()
		_check_list = ItemList.new()
		_check_list.custom_minimum_size = Vector2(560, 220) * EditorInterface.get_editor_scale()
		_check_list.item_selected.connect(_on_check_picked)
		_check_popup.add_child(_check_list)
		add_child(_check_popup)
	_check_list.clear()
	if checks.is_empty():
		_check_list.add_item("No problems found", _theme_icon("StatusSuccess"), false)
	for m in checks:
		var icon := {"error": "StatusError", "warning": "StatusWarning"}.get(m.level, "NodeInfo")
		_check_list.add_item(m.text, _theme_icon(icon))
	var b: Button = _toolbar.check_btn
	_check_popup.popup(Rect2i(Vector2i(b.get_screen_position() + Vector2(0, b.size.y)), Vector2i.ZERO))


func _on_check_picked(i: int) -> void:
	if i < 0 or i >= checks.size():
		return
	var m: Dictionary = checks[i]
	if m.section != null:
		sel.select_section(m.section)
	elif m.marker != null:
		sel.select_marker(m.marker)
	else:
		sel.clear(false)
		sel.track = m.track
		sel.binding = m.binding
		sel.sub = ""
	selection_changed()
	if not is_nan(float(m.t)):
		scrub(clampf(float(m.t), 0.0, sequence.length))
	if m.section != null:
		timeline.frame_range(m.section.start, m.section.end)


# --- shortcuts in EditorSettings (stage 8, DESIGN_EDITOR 13) -------------------------------------------

## Actions rebound in Editor Settings > Shortcuts: action -> [InputEventKey].
var _custom_keys := {}


## Registers every action as an editor shortcut "cine_sequencer/<action>" (rebindable in Editor
## Settings > Shortcuts) when the editor can (EditorSettings.add_shortcut); then reads them.
func _register_shortcuts() -> void:
	var es := EditorInterface.get_editor_settings()
	if not es.has_method("add_shortcut"):
		return
	for a in Shortcuts.ACTIONS:
		var path: String = Shortcuts.SETTING_PREFIX + a[0]
		if not es.call("has_shortcut", path):
			es.call("add_shortcut", path, Shortcuts.default_shortcut(a[0]))
	_read_shortcuts()


func _read_shortcuts() -> void:
	var es := EditorInterface.get_editor_settings()
	if not es.has_method("get_shortcut"):
		return
	_custom_keys = Shortcuts.custom_from(func(action: String) -> Variant:
		var path := Shortcuts.SETTING_PREFIX + action
		if not es.call("has_shortcut", path):
			return null
		var sc: Shortcut = es.call("get_shortcut", path)
		return sc.events if sc != null else [])


# --- live link (stage 8, TOOLS 5) ---------------------------------------------------------------------

var _live: EditorDebuggerPlugin
var _live_on := false
var _live_reload := false
var _live_seek := NAN
var _live_wait := 0.0
var _live_was_playing := false
## The game's last state: [path, time, playing, paused, waiting, unresolved ids].
var live_state: Array = []


func set_live(live: EditorDebuggerPlugin) -> void:
	_live = live
	live.sessions_changed.connect(_on_live_sessions)
	live.state_received.connect(_on_live_state)


func live_connected() -> bool:
	return _live != null and _live.is_connected_to_game()


func _on_live_sessions() -> void:
	var on := live_connected()
	_toolbar.live_btn.disabled = not on
	if not on:
		_toolbar.live_btn.set_pressed_no_signal(false)
		_live_on = false
		live_state = []
		_toolbar.live_btn.text = "Live" if _toolbar.live_btn.icon == null else ""
	log_line("Live: the game is %s" % ("running" if on else "stopped"))


func set_live_on(on: bool) -> void:
	_live_on = on and live_connected()
	if _live_on:
		_live_reload = true
		_live_wait = 0.0


## The path the game knows the edited cutscene by: the root sequence's file.
func _live_path() -> String:
	var r := root_sequence()
	return r.resource_path if r != null else ""


func live_start() -> void:
	if live_connected() and sequence != null:
		_live.send("cine:start", [_live_path()])


## Sends what changed, at most ten times a second (an edit: the copy; a scrub: the time).
func _update_live(delta: float) -> void:
	if not _live_on or sequence == null:
		return
	var playing := preview.is_playing()
	if playing != _live_was_playing:
		_live_was_playing = playing
		_live.send("cine:play" if playing else "cine:pause", [_live_path()])
	_live_wait -= delta
	if _live_wait > 0.0:
		return
	if _live_reload:
		_live_reload = false
		_live_wait = 0.1
		var file := LiveEditor.save_live_copy(root_sequence())
		if file != "":
			_live.send("cine:reload", [_live_path(), file])
	elif not is_nan(_live_seek):
		_live.send("cine:seek", [_live_path(), _live_seek])
		_live_seek = NAN
		_live_wait = 0.1


func _on_live_state(data: Array) -> void:
	live_state = data
	if data.size() < 6 or str(data[0]) != _live_path():
		return
	var tip := "Live: game at %s, %s" % [Transport.format_time(float(data[1]), sequence.fps if sequence else 30, show_frames),
			"playing" if bool(data[2]) and not bool(data[3]) else "paused"]
	if bool(data[4]):
		tip += ", waiting at a gate"
	if not (data[5] as Array).is_empty():
		tip += ", not found: " + ", ".join(PackedStringArray(data[5]))
	_toolbar.live_btn.tooltip_text = tip


# --- movie render (stage 8, DESIGN_EDITOR 12) ---------------------------------------------------------

var _render_dlg: ConfirmationDialog
var _render_out: LineEdit
var _render_fps: SpinBox
var _render_w: SpinBox
var _render_h: SpinBox
var _render_range: OptionButton


## View > Render Movie...: output file, fps, resolution, range; then runs the game with Movie Maker.
func ask_render_movie() -> void:
	if sequence == null:
		return
	var template := str(ProjectSettings.get_setting(RenderMovie.TEMPLATE_SETTING, ""))
	if template.strip_edges() == "":
		warn("Render Movie: set the project setting %s (how the game plays one sequence and quits)" % RenderMovie.TEMPLATE_SETTING, true)
		return
	if sequence.resource_path == "" or sequence.resource_path.contains("::"):
		warn("Render Movie: save the sequence to its own file first")
		return
	if _render_dlg == null:
		_render_dlg = ConfirmationDialog.new()
		_render_dlg.title = "Render Movie"
		_render_dlg.ok_button_text = "Render"
		var g := GridContainer.new()
		g.columns = 2
		_render_dlg.add_child(g)
		var add_row := func(label: String, c: Control):
			var l := Label.new()
			l.text = label
			g.add_child(l)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			g.add_child(c)
		_render_out = LineEdit.new()
		_render_out.custom_minimum_size.x = 360 * EditorInterface.get_editor_scale()
		add_row.call("Output (.avi or .png)", _render_out)
		_render_fps = SpinBox.new()
		_render_fps.min_value = 1
		_render_fps.max_value = 240
		add_row.call("FPS", _render_fps)
		_render_w = SpinBox.new()
		_render_w.max_value = 16384
		_render_h = SpinBox.new()
		_render_h.max_value = 16384
		add_row.call("Width (0 = project)", _render_w)
		add_row.call("Height", _render_h)
		_render_range = OptionButton.new()
		_render_range.add_item("Whole sequence", 0)
		_render_range.add_item("Playback range", 1)
		add_row.call("Range ({start} / {end})", _render_range)
		_render_dlg.confirmed.connect(_launch_render)
		add_child(_render_dlg)
	_render_out.text = RenderMovie.default_output(sequence)
	_render_fps.value = sequence.fps
	_render_range.select(1 if sequence.play_range.y >= 0.0 else 0)
	_render_dlg.popup_centered()


## The arguments of the render the dialog describes.
func render_args() -> PackedStringArray:
	var pb := TimelineView.play_bounds(sequence) if _render_range.selected == 1 else Vector2(0.0, sequence.length)
	var scene := ""
	var root := EditorInterface.get_edited_scene_root()
	if root != null:
		scene = root.scene_file_path
	var values := RenderMovie.values_for(sequence, scene, pb.x, pb.y)
	return RenderMovie.build_args(str(ProjectSettings.get_setting(RenderMovie.TEMPLATE_SETTING, "")), values,
			_render_out.text, int(_render_fps.value), Vector2i(int(_render_w.value), int(_render_h.value)),
			ProjectSettings.globalize_path("res://"))


func _launch_render() -> void:
	DirAccess.make_dir_recursive_absolute(_render_out.text.get_base_dir())
	var args := render_args()
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		warn("Render Movie: could not start the game", true)
		return
	log_line("Rendering to %s (process %d): %s" % [_render_out.text, pid, " ".join(args)])


# --- Motion Trail (stage 8, DESIGN_EDITOR 9.3) ----------------------------------------------------------

## The binding the trail follows: the selected binding, else the selected track's.
func _trail_binding() -> CineBinding:
	if sel.binding != null:
		return sel.binding
	if sel.track != null:
		return cmd.binding_of_track(sel.track)
	return null


func _trail_id(b: CineBinding) -> StringName:
	var sc := preview.focus_scope()
	return CineEvaluator.scoped_id(sc, b.id) if sc != null else b.id


## Recomputes the trail after an edit or a selection change (at most 4 times a second, not while
## playing or dragging one of its keys).
func _update_trail(delta: float) -> void:
	var on := bool(view_opts.get("trail", false)) and sequence != null and preview.is_ready()
	if not on:
		if not _trail.is_empty():
			_trail.clear()
			if plugin != null:
				plugin.update_overlays()
		return
	var b := _trail_binding()
	if b != _trail.binding:
		_trail_dirty = true
	if not _trail_dirty or preview.is_playing() or not _trail_drag.is_empty():
		return
	_trail_wait -= delta
	if _trail_wait > 0.0:
		return
	_trail_wait = 0.25
	_trail_dirty = false
	var node := preview.node_of(b.id) as Node3D if b != null else null
	if node == null:
		_trail.clear()
	else:
		var pb := TimelineView.play_bounds(sequence)
		_trail.compute(b, _trail_id(b), node, preview.context(),
				MotionTrail.sample_times(pb.x, pb.y, sequence.fps), preview.to_root)
	if plugin != null:
		plugin.update_overlays()


## The editor 3D view an overlay or camera belongs to, and the overlay / viewport size ratio.
static func _view_scale(vp: Viewport) -> Vector2:
	var c := vp.get_parent() as Control if vp != null else null
	if c == null or vp.get_visible_rect().size.x <= 0.0:
		return Vector2.ONE
	return c.size / vp.get_visible_rect().size


func _trail_input(camera: Camera3D, event: InputEvent) -> bool:
	if _trail.keys.is_empty() or camera == null:
		return false
	var scale := _view_scale(camera.get_viewport())
	if not _trail_drag.is_empty() and not cmd.is_open():
		_trail_drag = {}   # an undo ended the edit
	if event is InputEventMouseMotion:
		if _trail_drag.is_empty():
			var h := _trail.key_at(camera, event.position, scale)
			if h != _trail.hover:
				_trail.hover = h
				plugin.update_overlays()
			return false
		var k: Dictionary = _trail.keys[_trail_drag.index]
		var p: Variant = MotionTrail.drag_point(camera, _trail_drag.start, event.position, scale)
		if p == null:
			return true
		var d := MotionTrail.local_delta(k.track, _trail_drag.node, preview.context().origin, p - _trail_drag.start,
				preview.context().nested.has(_trail_drag.node))
		var vals := {}
		for i in 3:
			var n: StringName = MotionTrail.LOC[i]
			if _trail_drag.values.has(n):
				vals[n] = float(_trail_drag.values[n]) + d[i]
		cmd.set_key_values_live(k.section, k.local_t, vals)
		k.pos = p
		plugin.update_overlays()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var i := _trail.key_at(camera, event.position, scale)
			if i < 0:
				return false
			var k: Dictionary = _trail.keys[i]
			if cmd.frozen(k.track):
				warn("Motion Trail: the track is locked")
				return true
			var vals := {}
			for n in MotionTrail.LOC:
				var c: CineChannel = k.section.channels.get(n)
				if c != null:
					var ki := KeyOps.find_key(c, k.local_t)
					vals[n] = c.values[ki] if ki >= 0 else c.sample(k.local_t)
			_trail_drag = {"index": i, "start": k.pos, "values": vals, "node": preview.node_of(_trail.binding.id)}
			cmd.begin("Move trail key")
			return true
		if not _trail_drag.is_empty():
			_trail_drag = {}
			cmd.commit()
			_trail_dirty = true
			_trail_wait = 0.0
			return true
	return false


func _on_time_changed(t: float) -> void:
	time = t
	if _live_on and not preview.is_playing():
		_live_seek = preview.to_root(t)
	_transport.update_time(time, sequence, show_frames, preview.is_playing())
	timeline.follow_time(time, preview.is_playing())
	timeline.queue_redraw()


# --- scene nodes of the bindings ---------------------------------------------------------------------

## The node a binding resolved to in the preview. scene_only: null for a stand-in or a spawned
## node (the outliner shows the name of a scene node, the binding's own name for those).
func node_of_binding(b: CineBinding, scene_only := false) -> Node:
	if b == null or not preview.is_ready():
		return null
	var n := preview.node_of(b.id)
	if n == null or not n.is_inside_tree():
		return null
	if scene_only and preview.is_preview_node(n):
		return null
	return n


func _theme_icon(icon_name: String) -> Texture2D:
	if icon_name == "":
		return null
	var th := EditorInterface.get_editor_theme()
	if th == null or not th.has_icon(icon_name, &"EditorIcons"):
		return null
	return th.get_icon(icon_name, &"EditorIcons")


## A square of colour c, as a menu icon.
static func _swatch(c: Color) -> Texture2D:
	var px := int(12 * (EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0))
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


## Editor icon of a node's class (of the nearest base class that has one).
func class_icon(node: Object) -> Texture2D:
	var c := node.get_class() if node != null else ""
	while c != "":
		var icon := _theme_icon(c)
		if icon != null:
			return icon
		c = ClassDB.get_parent_class(c)
	return _theme_icon("Node")


## Icon of a registered node type: its own, else the class of node (null: a node it makes, once).
func node_type_icon(nt: CineNodeType, node: Node = null) -> Texture2D:
	if nt == null:
		return _theme_icon("NodeWarning")
	var own: Variant = nt.icon()
	var tex: Texture2D = own if own is Texture2D else _theme_icon(str(own))
	if tex != null:
		return tex
	if node != null:
		return class_icon(node)
	if not _type_icons.has(nt):
		var made := nt.create()
		_type_icons[nt] = class_icon(made)
		if made != null:
			made.free()
	return _type_icons[nt]


var _type_icons: Dictionary = {}   # CineNodeType without an icon of its own -> class icon


## Icon of an outliner row: the class of the bound node, the value type of a Property track, the
## track type's icon.
func row_icon(r: Dictionary) -> Texture2D:
	match r.kind:
		"category":
			if r.path.size() > 1:
				return null   # an inspector group
			var own := _theme_icon(r.label)   # a built-in class; a script class: its node's
			return own if own != null else class_icon(node_of_binding(r.binding))
		"binding":
			var b: CineBinding = r.binding
			var n := node_of_binding(b)
			if b.is_empty_node():
				return _theme_icon("Node")   # the white circle, whatever its class
			if b.spawn_type != "":
				return node_type_icon(CineRegistry.node_type(b.spawn_type), n)
			if n != null:
				return class_icon(n)
			# A scene node that was not found (renamed while the sequence was closed, another scene).
			if b.kind == CineBinding.Kind.POSSESS and not b.lookup.is_empty() and preview.is_ready():
				return _theme_icon("NodeWarning")
			return _theme_icon("Node")
		"track":
			var tr: CineTrack = r.track
			if tr is CinePropertyTrack:
				return _theme_icon(TYPE_ICONS.get(int(tr.value_type), ""))
			var tn := tr.type_name()
			return _theme_icon(str(CineRegistry.track_info(tn).get("icon", TRACK_ICONS.get(tn, ""))))
	return null


## Follows the scene: a bound node renamed or moved in the Scene dock keeps its binding (the
## lookup path / unique name is rewritten, the sequence then needs a save) and the outliner shows
## the new name. Checked by _process(): a hash of the names and parents.
func _sync_scene_nodes() -> void:
	if sequence == null or not preview.is_ready() or not preview.player.is_active() or cmd.is_open():
		return
	var renamed := _sync_preview_names()
	var sig: Array = []
	_collect_node_sig(sequence.bindings, sig)
	sig.sort()   # a new order of the rows is not a change of the scene
	var h := hash(sig)
	if h == _node_sig:
		if renamed:
			_refresh_view()
		return
	_node_sig = h
	if _fix_lookups(sequence.bindings, preview.player._lookup_base()):
		cmd.dirty[sequence] = true
		preview.refresh()
	_refresh_view()


## The name a preview node of a binding carries: the binding's name as a node name, else its id.
static func preview_node_name(b: CineBinding) -> String:
	var n := b.name.validate_node_name()
	return n if n != "" else String(b.id).validate_node_name()


## The preview's temporary nodes (spawnables, stand-ins; the runtime names them after the id) carry
## their binding's name, so the outliner, the Scene dock and the binding agree. Renamed in the
## outliner: the node follows. Renamed in the Scene dock: the binding follows (an undo step).
## _preview_names: node instance id -> [name asked for, name the node got] (a sibling of the same
## name makes Godot pick another). True when a name changed.
func _sync_preview_names() -> bool:
	var ctx := preview.player.context()
	if ctx == null:
		return false
	var changed := false
	var seen: Dictionary = {}
	var by_id := {}
	if not ctx.spawned.is_empty():
		for b in sequence.all_bindings():
			by_id[b.id] = b
	for id in ctx.spawned:
		var b: CineBinding = by_id.get(id)
		if b == null or not is_instance_valid(ctx.spawned[id]):
			continue
		var n: Node = ctx.spawned[id]
		var key := n.get_instance_id()
		var want := preview_node_name(b)
		var had: Array = _preview_names.get(key, [])
		if had.size() == 2 and had[0] == want and String(n.name) != had[1]:
			var renamed := String(n.name)
			if renamed.begins_with("@"):  # an automatic name, not one a user typed
				n.name = had[1]
				seen[key] = had
				continue
			cmd.rename(b, renamed)
			want = preview_node_name(b)
			changed = true
		elif had.size() != 2 or had[0] != want:
			if String(n.name) != want:
				n.name = want
				changed = true
		seen[key] = [want, String(n.name)]
	for f: CineFolder in ctx.folder_nodes:
		if not is_instance_valid(ctx.folder_nodes[f]):
			continue
		var n: Node = ctx.folder_nodes[f]
		var had: Array = _preview_names.get(n.get_instance_id(), [])
		seen[n.get_instance_id()] = [f.name, String(n.name)]
		if had.size() == 2 and had[0] == f.name and String(n.name) != had[1] and not String(n.name).begins_with("@"):
			cmd.rename(f, String(n.name))
			_preview_names = seen
			return true   # a new session made new nodes
	_preview_names = seen
	return changed


func _collect_node_sig(list: Array, sig: Array) -> void:
	for b in list:
		if b == null:
			continue
		var n := node_of_binding(b, true)
		if n == null:
			sig.append(hash([b.id]))
		else:
			sig.append(hash([b.id, n.get_instance_id(), n.name,
					n.get_parent().get_instance_id() if n.get_parent() != null else 0]))
		_collect_node_sig(b.children, sig)


## Rewrites the lookups that no longer lead to the node their binding holds. base: where the
## paths of the list start (the lookup root, or the node of the parent binding).
func _fix_lookups(list: Array, base: Node) -> bool:
	var changed := false
	for b in list:
		if b == null:
			continue
		var n := node_of_binding(b, true)
		if n != null and base != null and b.kind == CineBinding.Kind.POSSESS:
			var lookup: Dictionary = b.lookup.duplicate()
			if lookup.has("path"):
				if base.get_node_or_null(NodePath(str(lookup.path))) != n and (base == n or base.is_ancestor_of(n)):
					lookup["path"] = String(base.get_path_to(n))
			elif lookup.has("unique"):
				if str(lookup.unique) != String(n.name) and n.unique_name_in_owner:
					lookup["unique"] = String(n.name)
			if var_to_str(lookup) != var_to_str(b.lookup):
				b.lookup = lookup
				b.emit_changed()
				changed = true
		if _fix_lookups(b.children, n):
			changed = true
	return changed


# --- selection and the inspector proxy ----------------------------------------------------------------

func selection_changed() -> void:
	timeline.queue_redraw()
	outliner.queue_redraw()
	curves_changed()
	if sel.is_empty():
		return
	proxy.setup(cmd, sel)
	if not proxy.is_empty():
		EditorInterface.inspect_object(proxy, "", true)


## Shows the current values of the selected key, section or marker. Only the fields are read again
## while the property list stays the same: the inspector making all of them anew takes many times longer.
func _refresh_proxy_values() -> void:
	if proxy.is_empty() or not proxy.follow(cmd, sel):
		return
	var insp := EditorInterface.get_inspector()
	if insp == null or insp.get_edited_object() != proxy:
		return
	if _proxy_fields.is_empty() or not _proxy_fields.all(func(f): return is_instance_valid(f) and f.is_inside_tree()):
		_proxy_fields = insp.find_children("*", "EditorProperty", true, false)
	for f: EditorProperty in _proxy_fields:
		if f.get_edited_object() == proxy:
			f.update_property()


func row_clicked(i: int) -> void:
	var r: Dictionary = rows.rows[i]
	sel.track = r.track
	sel.sub = Rows.sub_key(r)
	sel.tracks = r.tracks
	sel.binding = r.binding
	sel.folder = r.folder
	if r.kind == "binding":
		sel.track = null
		var n := preview.node_of(r.binding.id)
		if n != null and n.is_inside_tree():
			EditorInterface.edit_node(n)
		else:
			EditorInterface.inspect_object(r.binding, "", true)
	timeline.queue_redraw()
	outliner.queue_redraw()
	curves_changed()


func section_double_clicked(s: CineSection) -> void:
	if cmd.track_of_section(s) is CineSubTrack:
		enter_sub(s)
		return
	timeline.frame_range(s.start, s.end)


# --- subsequences (stage 7, DESIGN_EDITOR 2) --------------------------------------------------------

## A file dialog for the child sequence of a Sub / Shot section (refuses cycles).
func _pick_sub_sequence(s: CineSection) -> void:
	var dlg := EditorFileDialog.new()
	dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dlg.add_filter("*.tres, *.res", "Sequences")
	dlg.file_selected.connect(func(path):
		var child := load(path) as CineSequence
		if child == null:
			warn("%s is not a sequence" % path.get_file())
		elif not cmd.set_sub_sequence(s, child):
			warn("%s would play itself: refused" % path.get_file())
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_file_dialog()


## The sequence the preview plays: the root while a subsequence is edited.
func root_sequence() -> CineSequence:
	return _sub_stack[0].seq if not _sub_stack.is_empty() else sequence


## Edits the child of a Sub / Shot section in the parent's context: the preview keeps playing the
## root (the parent's time mapping, binding map and offset apply) and the timeline shows the child.
func enter_sub(s: CineSection) -> void:
	var child := CineSubTrack.sequence_of(s)
	if child == null:
		warn("The section has no sequence: pick one in the inspector")
		return
	_sub_stack.append({"seq": sequence, "section": s})
	_show_sub(child)


## Back to a parent: level 0 is the root.
func exit_sub(level := -1) -> void:
	if _sub_stack.is_empty():
		return
	if level < 0:
		level = _sub_stack.size() - 1
	var seq: CineSequence = _sub_stack[level].seq
	_sub_stack.resize(level)
	_show_sub(seq)


func _show_sub(seq: CineSequence) -> void:
	_stop_drags()
	sequence = seq
	cmd.sequence = seq
	pick_time(-1.0)
	seq.migrate()
	seq.ensure_ids()
	sel.clear(false)
	rows.collapsed.clear()
	rows.expanded.clear()
	rows.isolate = []
	var chain: Array = []
	for e in _sub_stack:
		chain.append(e.section)
	preview.set_focus(chain)
	time = preview.time()
	_toolbar.set_sub_back(_seq_name(_sub_stack.back().seq) if not _sub_stack.is_empty() else "")
	_apply_range()
	_refresh_view()
	timeline.frame_range(0.0, seq.length)
	curves_changed()


## Names of the sequences from the root to the edited one ("root > child").
func _sub_path_label() -> String:
	var names: PackedStringArray = []
	for e in _sub_stack:
		names.append(_seq_name(e.seq))
	names.append(_seq_name(sequence))
	return " > ".join(names)


static func _seq_name(seq: CineSequence) -> String:
	if seq == null:
		return "?"
	var p := seq.resource_path
	if p == "" or p.contains("::"):
		return "(embedded)"
	return p.get_file().get_basename()


## The thumbnails of the Camera Cut row (timeline), null when they are off (View > Cut Thumbnails)
## or a subsequence is edited (they render the root's cuts).
func cut_thumbs() -> Object:
	if not bool(view_opts.get("thumbs", true)) or not _sub_stack.is_empty():
		return null
	return thumbs


func edit_marker(m: CineMarker) -> void:
	sel.select_marker(m)
	selection_changed()


## A time as the time fields show it (frames or seconds).
func time_text(t: float) -> String:
	return Transport.format_time(t, sequence.fps if sequence != null else 30, show_frames)


## The toolbar's Markers list: the marker at index i is selected and the playhead goes to it.
func go_marker(i: int) -> void:
	if sequence == null or i < 0 or i >= sequence.markers.size():
		return
	var m: CineMarker = sequence.markers[i]
	edit_marker(m)
	scrub(m.time)


# --- time and transport -----------------------------------------------------------------------------

func scrub(t: float) -> void:
	time = clampf(t, 0.0, sequence.length if sequence else 0.0)
	preview.seek(time)
	_transport.update_time(time, sequence, show_frames, false)
	timeline.follow_time(time, false)
	timeline.queue_redraw()
	_proxy_dirty = true


func toggle_play() -> void:
	if sequence == null:
		return
	preview.toggle_play()
	_transport.update_time(time, sequence, show_frames, preview.is_playing())


func step_frames(n: int) -> void:
	if sequence == null:
		return
	var f: float = roundf(time * sequence.fps) + n
	scrub(f / float(sequence.fps))


func go_start() -> void:
	if sequence != null:
		scrub(preview.range_a)


func go_end() -> void:
	if sequence != null:
		scrub(preview.range_end())


func set_snap(on: bool) -> void:
	snap_on = on
	_save_snap()


## A snap menu option (TimelineView.SNAP_DEFAULTS key) on or off.
func set_snap_option(option: String, on: bool) -> void:
	snap_opts[option] = on
	_save_snap()


func _save_snap() -> void:
	if not Engine.is_editor_hint():
		return
	var d := snap_opts.duplicate()
	d["on"] = snap_on
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, META_SNAP, d)


func _load_snap() -> void:
	var d: Variant = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, META_SNAP, {})
	if not d is Dictionary:
		return
	snap_on = bool(d.get("on", true))
	for k in TimelineView.SNAP_DEFAULTS:
		snap_opts[k] = bool(d.get(k, TimelineView.SNAP_DEFAULTS[k]))
	_toolbar.snap_btn.set_pressed_no_signal(snap_on)


## The fps menu: the sequence's frame rate (one undo step). Key times stay (they are in seconds).
func set_fps(v: int) -> void:
	if sequence != null and v > 0 and v != sequence.fps:
		cmd.set_props(sequence, {"fps": v}, "Frame rate")


## The fps menu's "At the End": what a CinePlayer does at the sequence's end (the preview has its Loop).
func set_end_mode(v: int) -> void:
	if sequence != null and v != sequence.end_mode:
		cmd.set_props(sequence, {"end_mode": v}, "End mode")


## The range bar's length field.
func set_length(v: float) -> void:
	if sequence != null and v > 0.0 and not is_equal_approx(v, sequence.length):
		cmd.set_props(sequence, {"length": v}, "Sequence length")


## Previous / next key, section bound or marker (the transport, , and .).
func jump_key(dir: int) -> void:
	if sequence != null:
		_jump(timeline.nav_times(), dir)


## The transport footer and the range bar share a row: both as high as the taller one.
func _fit_footer() -> void:
	if _transport == null or _range_bar == null:
		return
	_transport.custom_minimum_size.y = 0
	_range_bar.custom_minimum_size.y = 0
	var h := maxf(_transport.get_combined_minimum_size().y, _range_bar.get_combined_minimum_size().y)
	_transport.custom_minimum_size.y = h
	_range_bar.custom_minimum_size.y = h


func set_autokey(on: bool) -> void:
	autokey = on
	# What the preview wrote is the reference for detecting user edits.
	preview.reapply()


func set_loop(on: bool) -> void:
	_transport.loop_btn.set_pressed_no_signal(on)
	preview.loop = on
	_apply_range()
	_curve_win.refresh()


## The transport's Loop toggle (shared by the curve editor window's transport).
func loop_on() -> bool:
	return _transport.loop_btn.button_pressed


## The outliner filter text, and setting it from the curve editor window's filter box.
func filter_text() -> String:
	return _filter.text


func set_filter_text(text: String) -> void:
	if _filter.text != text:
		_filter.text = text
	set_filter(text)


func sequence_title() -> String:
	return _seq_title()


## Loops playback over the selection range (the ruler menu), back to the playback range when off.
func set_loop_selection(on: bool) -> void:
	loop_selection = on
	_apply_range()
	timeline.queue_redraw()


func set_stop_at_gates(on: bool) -> void:
	preview.stop_at_gates = on


## Toolbar "Simulate": rig damping plays in the preview (CinePlayer.simulate_damping).
func set_simulate(on: bool) -> void:
	preview.set_simulate(on)


# --- ghosts (TOOLS 3.4) ---------------------------------------------------------------------------------

func ghost_load_dialog() -> void:
	if _ghost_dlg == null:
		_ghost_dlg = EditorFileDialog.new()
		_ghost_dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_ghost_dlg.access = EditorFileDialog.ACCESS_FILESYSTEM
		_ghost_dlg.title = "Ghost: open a recording (.ref.tres)"
		_ghost_dlg.add_filter("*.tres, *.res", "Reference sequences")
		_ghost_dlg.file_selected.connect(ghost_open)
		add_child(_ghost_dlg)
	_ghost_dlg.popup_file_dialog()


## Shows a recording's Reference sequence as ghosts on the edited scene.
func ghost_open(path: String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		warn("Ghost: open a scene first")
		return
	var bindings: Array = sequence.all_bindings() if sequence != null else []
	var n := ghosts.open(path, root, func(id): return preview.node_of(id) if preview.is_ready() else null, bindings)
	if n == 0:
		warn("Ghost: no Reference tracks in %s" % path.get_file())
		ghosts.close()
		return
	ghosts.update(time)
	log_line("Ghost: %s (%d sources)" % [path.get_file(), n])


func ghost_close() -> void:
	set_ghost_lock(false)
	ghosts.close()


## Locks the view to the recording's camera (on) or back to the cut / the lock it had (off).
func set_ghost_lock(on: bool) -> void:
	var cam := ghosts.camera()
	if on and cam == null:
		warn("Ghost: the recording has no camera")
		on = false
	if on == ghost_lock:
		return
	ghost_lock = on
	ghosts.set_wire_visible(not on)
	if on:
		_lock.lock_camera = cam
		_lock.set_lock(ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA)
		_toolbar.show_lock(ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA)
	elif _cam_lock != null:
		_apply_camera_lock()
	else:
		_lock.lock_camera = preview.lock_camera
		_lock.set_lock(ViewportLock.LockMode.OFF)
		_toolbar.show_lock(ViewportLock.LockMode.OFF)


func _update_ghosts() -> void:
	if not ghosts.is_open():
		return
	if not ghosts.root_valid(EditorInterface.get_edited_scene_root()):
		ghost_close()
		return
	ghosts.update(time)


# --- curve view (DESIGN_EDITOR 10) ---------------------------------------------------------------------

## Opens the curve editor window (on) or closes it (off).
func set_curves(on: bool) -> void:
	if on:
		_curve_win.open()
	else:
		_curve_win.hide()
	if _toolbar.curves_btn.button_pressed != on:
		_toolbar.curves_btn.set_pressed_no_signal(on)
	curves_changed()
	if on:
		curve_view.frame_all(false)
		curve_view.grab_focus()


func curves_open() -> bool:
	return _curve_win != null and _curve_win.visible


## True while the curve editor window has the keyboard (its shortcuts frame / zoom the curves).
func _curves_focused() -> bool:
	return curves_open() and _curve_win.has_focus()


## The timeline the zoom / framing shortcuts act on: the curve window's while it has focus.
func _key_timeline() -> TimelineView:
	return _curve_win.timeline if _curves_focused() else timeline


## "Sync with Sequencer" of the curve editor window (kept in the project metadata).
func set_curve_sync(on: bool) -> void:
	set_view_opt("curve_sync", on)
	_curve_win.set_sync(on)


## Rebuilds the curve list from the curve window's row (the sequencer's when synced) and, synced,
## the selected channel keys (not synced, a key picked in the sequencer adds no curve here).
func curves_changed() -> void:
	if curve_view == null or not curves_open():
		return
	if sequence == null:
		curve_view.set_curves([])
		return
	curve_view.empty_text = _curve_win.empty_text()
	curve_view.set_curves(CurveView.curves_for(_curve_win.source(), sequence,
			sel.keys if _curve_win.sync else []))
	_curve_win.refresh()


## The selected channel keys the curve tools act on.
func _curve_keys() -> Array:
	return sel.keys.filter(func(k): return not k.item)


## Whether a curve tool (curve_tool) has something to act on.
func curve_tool_ok(tool_name: String) -> bool:
	var n := _curve_keys().size()
	match tool_name:
		"frame_all":
			return true
		"reduce_fine", "reduce_medium", "reduce_coarse", "smooth_gaussian", "smooth_butterworth":
			return n >= 3
	return n > 0


## A curve tool on the selected keys (the curve menu and the curve window's toolbar): framing,
## interpolation / tangent modes, flatten, weighted, ease to Bezier, reduce, Euler, smooth.
func curve_tool(tool_name: String) -> void:
	if sequence == null:
		return
	var keys := _curve_keys()
	var Interp := CineChannel.Interp
	var TM := CineChannel.TangentMode
	match tool_name:
		"frame_selection":
			curve_view.frame_selection()
		"frame_all":
			curve_view.frame_all()
		"auto":
			cmd.set_interp(keys, Interp.CUBIC, "", TM.AUTO)
		"user":
			cmd.set_interp(keys, Interp.CUBIC, "", TM.USER)
		"break":
			cmd.set_interp(keys, Interp.CUBIC, "", TM.BREAK)
		"linear":
			cmd.set_interp(keys, Interp.LINEAR)
		"constant":
			cmd.set_interp(keys, Interp.CONSTANT)
		"flatten":
			cmd.flatten_keys(keys)
		"weighted":
			cmd.set_weighted(keys, true)
		"unweighted":
			cmd.set_weighted(keys, false)
		"bezier":
			cmd.convert_to_bezier(keys)
		"reduce_fine", "reduce_medium", "reduce_coarse":
			var tol: float = {"reduce_fine": 0.002, "reduce_medium": 0.01, "reduce_coarse": 0.04}[tool_name]
			log_line("Reduce keys: %d removed" % cmd.reduce_keys(keys, tol, true))
		"euler":
			log_line("Euler filter: %d keys changed" % cmd.euler_filter_keys(keys))
		"smooth_gaussian":
			ask_smooth(keys, CineCurveFilter.Smooth.GAUSSIAN)
		"smooth_butterworth":
			ask_smooth(keys, CineCurveFilter.Smooth.BUTTERWORTH)


## The curve view's right click menu at a screen position.
func open_curve_menu(pos: Vector2) -> void:
	_menu_reset(_menu)
	var items := [["Cubic (Auto)", "auto", "CurveAuto"], ["Cubic (User)", "user", "CurveIn"],
			["Cubic (Break)", "break", "CurveOut"], ["Linear", "linear", "CurveLinear"],
			["Constant", "constant", "CurveConstant"], [],
			["Flatten Tangents", "flatten"], ["Weighted Tangents", "weighted"],
			["Unweighted Tangents", "unweighted"], ["Convert Ease to Bezier", "bezier"], [],
			["Reduce Keys (Fine)", "reduce_fine"], ["Reduce Keys (Medium)", "reduce_medium"],
			["Reduce Keys (Coarse)", "reduce_coarse"], ["Euler Filter", "euler"],
			["Smooth (Gaussian)...", "smooth_gaussian"], ["Smooth (Butterworth)...", "smooth_butterworth"], [],
			["Frame Selection", "frame_selection", null, KEY_F], ["Frame All", "frame_all", null, KEY_A]]
	for it in items:
		if it.is_empty():
			_menu.add_separator()
			continue
		var tool_name: String = it[1]
		_menu_add(_menu, it[0], func(): curve_tool(tool_name), not curve_tool_ok(tool_name),
				it[2] if it.size() > 2 else null, it[3] if it.size() > 3 else 0)
	_menu_check(_menu, "Normalized View", curve_view.normalized, func():
		curve_view.set_normalized(not curve_view.normalized)
		_curve_win.refresh())
	_popup(pos)


func set_show_frames(on: bool) -> void:
	show_frames = on
	_transport.update_picked(picked_time, sequence, show_frames)
	_curve_win.transport.update_picked(picked_time, sequence, show_frames)
	_transport.update_time(time, sequence, show_frames, preview.is_playing())
	timeline.queue_redraw()
	_range_bar.refresh()


func time_typed(text: String) -> void:
	if sequence == null:
		return
	var v := Transport.parse_time(text, sequence.fps, show_frames)
	if not is_nan(v):
		scrub(v)
	if _curves_focused():
		curve_view.grab_focus()
	else:
		timeline.grab_focus()


## The preview plays the playback range, or loops over the selection range when loop_selection
## is on and there is one (UX review E1).
func _apply_range() -> void:
	if sequence == null:
		return
	# The preview plays the root: a subsequence's ranges go there in root time (its section).
	var sub := not _sub_stack.is_empty()
	var sr := TimelineView.selection_bounds(sequence)
	if loop_selection and sr.y > sr.x:
		preview.range_a = preview.to_root(sr.x)
		preview.range_b = preview.to_root(sr.y)
		preview.loop = true
		return
	var pb := TimelineView.play_bounds(sequence)
	preview.range_a = preview.to_root(pb.x)
	preview.range_b = preview.to_root(pb.y) if sequence.play_range.y >= 0.0 or sub else -1.0
	preview.loop = _transport.loop_btn.button_pressed if _transport != null else preview.loop


# --- shortcuts (DESIGN_EDITOR 13, only while the panel has focus) -----------------------------------

func handle_key(e: InputEventKey) -> bool:
	if sequence == null:
		return false
	var cubic := CineChannel.Interp.CUBIC
	match Shortcuts.action_with(e, _custom_keys):
		"play":
			toggle_play()
		"step_back":
			step_frames(-1)
		"step_forward":
			step_frames(1)
		"jump_back":
			step_frames(-JUMP_FRAMES)
		"jump_forward":
			step_frames(JUMP_FRAMES)
		"nudge_back":
			nudge_selection(-1)
		"nudge_forward":
			nudge_selection(1)
		"prev_key":
			jump_key(-1)
		"next_key":
			jump_key(1)
		"prev_marker":
			_jump(timeline.nav_times(false, false, true), -1)
		"next_marker":
			_jump(timeline.nav_times(false, false, true), 1)
		"go_start":
			go_start()
		"go_end":
			go_end()
		"frame_range":
			frame_play_range()
		"frame_all":
			if _curves_focused():
				curve_view.frame_all()
			else:
				timeline.frame_range(0.0, sequence.length)
		"frame_selection":
			if _curves_focused():
				curve_view.frame_selection()
			else:
				frame_selection()
		"zoom_out":
			_zoom_key(1.0 / KEY_ZOOM)
		"zoom_in":
			_zoom_key(KEY_ZOOM)
		"toggle_expand":
			toggle_selected_row(false)
		"toggle_expand_deep":
			toggle_selected_row(true)
		"rename":
			rename_selected()
		"selection_start":
			set_selection_start(time)
		"selection_end":
			set_selection_end(time)
		"range_start":
			set_range_start(time)
		"range_end":
			set_range_end(time)
		"key_track":
			key_selected_track()
		"key_transform":
			key_selected_binding_transform()
		"key_loc":
			key_selected_binding_transform(["loc"])
		"key_rot":
			key_selected_binding_transform(["rot"])
		"key_scale":
			key_selected_binding_transform(["scale"])
		"add_marker":
			cmd.add_marker(time)
		"duplicate":
			_copy()
			_paste(time + 1.0 / sequence.fps)
		"copy":
			_copy()
		"cut":
			_cut()
		"paste":
			_paste(time)
		"delete":
			delete_selected()
		"split":
			split_at_playhead()
		"trim_start":
			trim_at_playhead(-1)
		"trim_end":
			trim_at_playhead(1)
		"toggle_lock":
			toggle_lock()
		"toggle_pilot":
			_toolbar.pilot_btn.button_pressed = not _toolbar.pilot_btn.button_pressed
		"focus_time":
			_transport.time_edit.grab_focus()
			_transport.time_edit.select_all()
		"toggle_time_display":
			set_show_frames(not show_frames)
		"focus_filter":
			_filter.grab_focus()
			_filter.select_all()
		"interp_auto":
			cmd.set_interp(sel.keys, cubic, "", CineChannel.TangentMode.AUTO)
		"interp_user":
			cmd.set_interp(sel.keys, cubic, "", CineChannel.TangentMode.USER)
		"interp_break":
			cmd.set_interp(sel.keys, cubic, "", CineChannel.TangentMode.BREAK)
		"interp_linear":
			cmd.set_interp(sel.keys, CineChannel.Interp.LINEAR)
		"interp_constant":
			cmd.set_interp(sel.keys, CineChannel.Interp.CONSTANT)
		"interp_ease":
			cmd.set_interp(sel.keys, CineChannel.Interp.EASE)
		_:
			return false
	return true


func delete_selected() -> void:
	if sel.is_empty():
		var r := _selected_row()
		if r.is_empty():
			return
		if r.kind == "track":
			cmd.remove_track(r.track)
		elif r.kind == "subtrack":
			cmd.remove_lane(r.track, r.lane)
		elif (r.kind == "channel" or r.kind == "group") and not cmd.frozen(r.track):
			cmd.set_channels_removed(r.track, [r.channel] if r.kind == "channel" else r.channels, true)
		elif r.kind == "binding":
			cmd.remove_binding(r.binding)
		elif r.kind == "folder":
			cmd.remove_folder(r.folder)
		return
	if ripple and sel.keys.is_empty() and sel.markers.is_empty() and not sel.sections.is_empty():
		cmd.ripple_delete_sections(sel.sections)
	else:
		cmd.delete_selection(sel)
	sel.clear()


# --- time editing (stage 8, DESIGN_EDITOR 5.1) ------------------------------------------------------

## The sections an edit at the playhead works on: the selected ones under it, else the ones under
## it on the selected track's row.
func _sections_at_playhead() -> Array:
	var out: Array = []
	for s in sel.sections:
		if time > s.start + 1e-4 and time < s.end - 1e-4:
			out.append(s)
	if out.is_empty():
		var r := _selected_row()
		var tr: CineTrack = r.get("track")
		if tr != null:
			for s in tr.sections:
				if s != null and time > s.start + 1e-4 and time < s.end - 1e-4:
					out.append(s)
	return out


## Ctrl + /: splits the sections at the playhead (selected, else the selected track's).
func split_at_playhead() -> void:
	var secs := _sections_at_playhead()
	if secs.is_empty():
		warn("Split: select a section under the playhead")
		return
	for s in secs:
		cmd.split_section(s, time)


## Ctrl + , / Ctrl + .: trims the start / end of the sections at the playhead to it (ripple when the
## toolbar's Ripple is on).
func trim_at_playhead(edge: int) -> void:
	var secs := _sections_at_playhead()
	if secs.is_empty():
		warn("Trim: select a section under the playhead")
		return
	for s in secs:
		cmd.trim_section(s, edge, time, ripple)


## A one-field dialog: label, initial text, then ok(text).
func _ask_number(title: String, text: String, ok: Callable) -> void:
	_num_dlg.title = title
	_num_dlg_edit.text = text
	_num_dlg_ok = ok
	_num_dlg.popup_centered()
	_num_dlg_edit.grab_focus()
	_num_dlg_edit.select_all()


## Condition dialog (RUNTIME 4.9): flags as "a, !b" (all must hold, "!" inverts) and "every
## frame"; ok gets the condition ({} when the text is empty).
func ask_condition(title: String, cond: Dictionary, ok: Callable) -> void:
	_cond_dlg.title = title
	_cond_edit.text = CineCondition.to_text(cond)
	_cond_every.button_pressed = bool(cond.get("every_frame", false))
	_cond_ok = ok
	_cond_dlg.popup_centered()
	_cond_edit.grab_focus()
	_cond_edit.select_all()


## True when a section plays under the preview's condition flags (the timeline dims it otherwise).
func section_live(tr: CineTrack, s: CineSection) -> bool:
	return preview.section_live(tr, s)


## View > Condition Flags: every flag the sequence's conditions read, on in the preview or not.
func condition_flags() -> Array:
	var out: Array = []
	var root := root_sequence()
	for n in CineCondition.flags_of(root if root != null else sequence):
		out.append([n, bool(preview.flags.get(n, false))])
	return out


func set_preview_flag(flag_name: String, on: bool) -> void:
	preview.set_flag(flag_name, on)
	timeline.queue_redraw()


## Curve menu "Smooth...": asks the strength (Gaussian: width in frames, Butterworth: cutoff in Hz)
## and smooths the selected keys (Commands.smooth_keys).
func ask_smooth(keys: Array, kind: CineCurveFilter.Smooth) -> void:
	var gauss := kind == CineCurveFilter.Smooth.GAUSSIAN
	_ask_number("Smooth: width in frames" if gauss else "Smooth: cutoff in Hz", "2" if gauss else "3", func(txt):
		var v := float(txt) if String(txt).is_valid_float() else NAN
		if is_nan(v) or v <= 0.0:
			warn("Smooth: give a number above 0")
			return
		var strength := v / float(maxi(sequence.fps, 1)) if gauss else v
		log_line("Smooth: %d keys changed" % cmd.smooth_keys(keys, kind, strength)))


## Ruler menu "Insert Time...": a time (frames or seconds, as the time field) at t.
func ask_insert_time(t: float) -> void:
	_ask_number("Insert Time at %s" % Transport.format_time(t, sequence.fps, show_frames),
			Transport.format_time(1.0, sequence.fps, show_frames), func(txt):
		var d := Transport.parse_time(txt, sequence.fps, show_frames)
		if not is_nan(d) and d > 0.0:
			cmd.insert_time(t, d))


## Key menu "Scale Key Times...": a percentage around the earliest selected key.
func ask_scale_keys() -> void:
	if sel.keys.is_empty():
		return
	var pivot := _first_key_time()
	_ask_number("Scale Key Times (percent, from the first key)", "100", func(txt):
		var f := float(txt) / 100.0 if txt.is_valid_float() else 0.0
		if f > 0.0:
			sel.set_keys(cmd.scale_keys(sel.keys, pivot, f))
			selection_changed())


func _selected_row() -> Dictionary:
	for r in rows.rows:
		if sel.row_selected(r):
			return r
	return {}


## Moves the playhead to the closest of the given times before / after it.
func _jump(times: Array, dir: int) -> void:
	var t := TimelineView.next_time(times, time, dir)
	if not is_inf(t):
		scrub(t)


## Home: fits the playback range in the view, the whole sequence when no range is set.
func frame_play_range() -> void:
	var tl := _key_timeline()
	if sequence.play_range.y >= 0.0:
		tl.frame_range(maxf(sequence.play_range.x, 0.0), sequence.play_range.y)
	else:
		tl.frame_range(0.0, sequence.length)


## - / =: zooms around the playhead (around the middle of the view when it is out of view).
func _zoom_key(factor: float) -> void:
	var tl := _key_timeline()
	var x: float = tl.x_of(time)
	tl.smooth_zoom_at(factor, x if x >= 0.0 and x <= tl.size.x else tl.size.x * 0.5)


## Ctrl + Left / Right: moves the selected keys (else the sections, else the markers) by frames.
func nudge_selection(frames: int) -> void:
	if sel.is_empty():
		return
	sel.keys = cmd.nudge(sel, frames / float(sequence.fps))
	selection_changed()


## [ / ]: the playback range starts / ends at t. The other end stays, or goes to the end / start of
## the sequence when it would be on the wrong side.
func set_range_start(t: float) -> void:
	var b: float = TimelineView.play_bounds(sequence).y
	set_play_range(t, b if b > t else sequence.length)


func set_range_end(t: float) -> void:
	var a: float = TimelineView.play_bounds(sequence).x
	set_play_range(a if a < t else 0.0, t)


func frame_selection() -> void:
	var a := INF
	var b := -INF
	for k in sel.keys:
		var t := KeyOps.to_seq(k.section, float(k.t))
		a = minf(a, t)
		b = maxf(b, t)
	for s in sel.sections:
		a = minf(a, s.start)
		b = maxf(b, s.end)
	for m in sel.markers:
		a = minf(a, m.time)
		b = maxf(b, m.time)
	if is_inf(a):
		timeline.frame_range(0.0, sequence.length)
	elif b - a < 0.2:
		timeline.frame_range(a - 0.5, b + 0.5)
	else:
		timeline.frame_range(a, b)


func _copy() -> void:
	sel.clipboard = Commands.copy_keys(sel.keys)
	log_line("Copied %d key(s)" % sel.clipboard.size())


## Ctrl + X: copies the selected keys and removes them.
func _cut() -> void:
	if sel.keys.is_empty():
		return
	_copy()
	cmd.delete_keys(sel.keys, "Cut keys")
	sel.set_keys([])
	selection_changed()


func _paste(at: float) -> void:
	if sel.clipboard.is_empty():
		return
	var pasted := cmd.paste_keys(sel.clipboard, at, sel.track)
	sel.set_keys(pasted)
	selection_changed()


# --- keying (DESIGN_EDITOR 6) ----------------------------------------------------------------------------

## The binding a scene node is bound to in the preview (or null).
func binding_for_node(node: Object) -> CineBinding:
	if sequence == null or not preview.is_ready():
		return null
	var id := preview.binding_of_node(node)
	return sequence.find_binding(id) if id != &"" else null


## The node a binding resolved to (Property tracks write to the node, not the adapter).
func _target_of(b: CineBinding) -> Object:
	return preview.node_of(b.id)


func _local_xf(node: Node3D, tr: CineTransformTrack) -> Transform3D:
	var ctx := preview.context()
	if (tr != null and not tr.use_origin) or (ctx != null and ctx.nested.has(node)):
		return node.transform
	var origin := ctx.origin if ctx != null else Transform3D.IDENTITY
	return origin.affine_inverse() * node.global_transform


func key_node_transform(node: Object, parts := ["loc", "rot", "scale"], merge := 0) -> void:
	var b := binding_for_node(node)
	if b == null or not node is Node3D:
		return
	var tr := b.find_track("Transform") as CineTransformTrack
	cmd.key_transform(b, _local_xf(node, tr), time, parts, merge)
	_eval_xf[node] = _seen_xf(node)


func key_node_property(node: Object, prop: String, merge := 0) -> void:
	var b := binding_for_node(node)
	if b == null:
		return
	var target := _target_of(b)
	if target == null:
		target = node
	var v: Variant = target.get_indexed(NodePath(prop))
	if v == null:
		warn("%s has no property '%s'" % [b.id, prop])
		return
	cmd.key_property(b, prop, v, time, merge)


## Enter: key the selected track at the playhead with the current value. row: the section row
## (sub track) a new section goes to.
func key_selected_track(row := 0) -> void:
	var tr := sel.track
	if tr == null:
		return
	key_track(tr, row)


## Keys a track at the playhead with the current value of its node (the row "key" button, Enter).
func key_track(tr: CineTrack, row := 0) -> void:
	if cmd.frozen(tr):
		warn("Track is locked or disabled")
		return
	var b := cmd.binding_of_track(tr)
	var node: Node = preview.node_of(b.id) if b != null else null
	if tr is CineTransformTrack:
		if node is Node3D:
			key_node_transform(node)
	elif tr is CinePropertyTrack:
		if node != null:
			key_node_property(node, String(tr.property))
	elif tr is CineVisibilityTrack:
		if node != null:
			cmd.key_values(tr, time, {&"visible": node.visible})
	elif tr is CineSpawnTrack:
		cmd.key_values(tr, time, {&"spawned": true})
	elif tr is CineEventTrack:
		cmd.add_item(tr, time, {"name": &"event"})
	elif tr is CineCameraCutTrack:
		add_cut_at(tr, time)
	elif tr is CineShakeTrack:
		add_section_at(tr, time, row)
	elif tr is CineHapticTrack:
		cmd.add_item(tr, time, {"kind": &"medium", "weak": 0.4, "strong": 0.6, "ms": 100})
	else:
		var props := tr.key_properties(null, {})
		# Fields that do not depend on the key belong to the section (one line of dialogue...).
		var section_props := tr.key_properties(null, null)
		if not props.is_empty() and str(props.map(func(p): return p.name)) == str(section_props.map(func(p): return p.name)):
			props = []
		if props.is_empty() and not tr.channels().is_empty():
			var vals := {}
			for c in tr.channels():
				vals[StringName(c.name)] = c.get("default", 0.0)
			cmd.key_values(tr, time, vals)
		elif props.is_empty():
			add_section_at(tr, time, row)
		else:
			var item := {}
			for p in props:
				item[p.name] = _default_for(p)
			cmd.add_item(tr, time, item)


## The camera bindings (children too): spawned cameras and scene cameras.
func camera_list() -> Array:
	return sequence.all_bindings().filter(func(b): return is_camera_binding(b))


## A new cut at t. cam: the camera (null: the first one of the sequence).
func add_cut_at(tr: CineTrack, t: float, cam: CineBinding = null) -> void:
	if cam == null and not camera_list().is_empty():
		cam = camera_list()[0]
	if cmd.add_cut(tr, t, cam) == null:
		warn("A cut starts at this frame already")


## The cameras a cut can show: the sequence's camera bindings, then the CineCamera nodes of the scene
## without one (picking one binds it). s: the cut to change, null: a new cut at t.
func _fill_cut_camera_menu(m: PopupMenu, tr: CineTrack, s: CineSection, t: float) -> void:
	var pick := func(cam: CineBinding):
		if s != null:
			cmd.set_cut_camera(s, cam)
		else:
			add_cut_at(tr, t, cam)
	var cur := StringName(str(s.params.get("camera", ""))) if s != null else &""
	for b: CineBinding in camera_list():
		_menu_check(m, timeline.camera_name(b.id), s != null and b.id == cur, pick.bind(b), "Camera3D")
	var root := preview.root()
	var free: Array = []
	if root != null:
		free = root.find_children("*", "Node3D", true, false).filter(func(n):
			return n is CineCamera and can_bind(n) and binding_for_node(n) == null)
	if not free.is_empty() and m.item_count > 0:
		m.add_separator("In the scene")
	for n: Node in free:
		var path := root.get_path_to(n)
		_menu_check(m, String(n.name), false, func(): pick.call(cmd.make_possess(n.name, path)), "Camera3D")
	if m.item_count == 0:
		_menu_add(m, "No CineCamera in the scene", Callable(), true)


## A new section of a track at t: the track type's section_defaults (register_track info) and the
## first choice of each enum field of the section (a clip starts with a pose, not an empty name).
func add_section_at(tr: CineTrack, t: float, row := 0) -> CineSection:
	var opts: Dictionary = CineRegistry.track_info(tr.type_name()).get("section_defaults", {}).duplicate(true)
	for p in tr.key_properties(null, null):
		var hs := str(p.get("hint_string", ""))
		if int(p.get("hint", 0)) == PROPERTY_HINT_ENUM and hs != "" and not hs.begins_with("$") \
				and not opts.has(str(p.name)):
			opts[str(p.name)] = hs.split(",")[0]
	return cmd.add_section(tr, t, maxi(row, 0), 2.0, opts)


static func _default_for(p: Dictionary) -> Variant:
	var hs := str(p.get("hint_string", ""))
	if int(p.get("hint", 0)) == PROPERTY_HINT_ENUM and hs != "" and not hs.begins_with("$"):
		return hs.split(",")[0]
	match int(p.get("type", TYPE_STRING)):
		TYPE_FLOAT:
			return 0.2 if str(p.name) == "blend" else 0.0
		TYPE_INT:
			return 0
		TYPE_BOOL:
			return false
		TYPE_STRING:
			return "smooth" if str(p.name) == "ease" else ""
	return null


## S: key the transform of the selected binding (or of the selected track's binding).
func key_selected_binding_transform(parts := ["loc", "rot", "scale"]) -> void:
	var b := sel.binding
	if b == null and sel.track != null:
		b = cmd.binding_of_track(sel.track)
	if b == null:
		return
	var node := preview.node_of(b.id)
	if node is Node3D:
		key_node_transform(node, parts)


func _on_inspector_edited(property: String) -> void:
	var obj := EditorInterface.get_inspector().get_edited_object()
	if obj == null or sequence == null:
		return
	if _belongs_to_sequence(obj):
		# A binding, track or the sequence edited directly in the inspector.
		cmd.dirty[sequence] = true
		_refresh_view()
		preview.refresh()
		return
	if not autokey or not obj is Node:
		return
	var b := binding_for_node(obj)
	if b == null:
		return
	if obj is Node3D and property in ["position", "rotation", "rotation_degrees", "scale", "transform",
			"quaternion", "global_position", "global_rotation", "global_transform"]:
		if b.find_track("Transform") != null:
			key_node_transform(obj, ["loc", "rot", "scale"], UndoRedo.MERGE_ENDS)
	elif cmd.find_property_track(b, property) != null:
		key_node_property(obj, property, UndoRedo.MERGE_ENDS)


func _belongs_to_sequence(obj: Object) -> bool:
	if obj == sequence:
		return true
	if obj is CineBinding:
		return sequence.all_bindings().has(obj)
	if obj is CineTrack:
		return cmd.owner_of_track(obj) != null
	if obj is CineMarker:
		return sequence.markers.has(obj)
	return false


static func _has_rig(b: CineBinding) -> bool:
	for tr in b.tracks:
		if tr is CineRigTrack:
			return true
	return false


## The camera lock on a rigged camera binding looks through preview.rig_view: its rig result.
func _update_rig_view(ctx: CineContext) -> void:
	if not _cam_lock is CineBinding or ctx == null or not _has_rig(_cam_lock):
		return
	var st: CineCameraState = ctx.camera_rig.get(_cam_lock.id)
	if st == null:
		st = CineRigTrack.state_of(ctx.target(_cam_lock.id))
	var view := preview.rig_view_camera()
	if st != null and view != null:
		st.apply_to(view)


func _on_evaluated(_t: float, ctx: CineContext) -> void:
	# The outliner's value fields show the evaluated values.
	outliner.queue_redraw()
	_update_rig_view(ctx)
	_eval_xf.clear()
	for b in sequence.all_bindings():
		if b.find_track("Transform") == null:
			continue
		var n := ctx.target(b.id) as Node3D
		if n != null and is_instance_valid(n) and n.is_inside_tree():
			_eval_xf[n] = _seen_xf(n)


## Auto key of gizmo moves and Pilot: a bound node whose transform differs from what the preview
## wrote was moved by the user.
func _check_gizmo_edits() -> void:
	if not autokey or sequence == null or not preview.is_ready() or preview.is_playing() or cmd.is_open():
		return
	var nodes: Array = EditorInterface.get_selection().get_selected_nodes()
	if _lock.is_piloting() and _lock.pilot_target != null:
		nodes.append(_lock.pilot_target)
	for n in nodes:
		if not n is Node3D or not _eval_xf.has(n) or not is_instance_valid(n):
			continue
		var xf: Transform3D = _eval_xf[n]
		var cur := _seen_xf(n)
		if cur.origin.distance_to(xf.origin) > 1e-5 or not cur.basis.is_equal_approx(xf.basis):
			key_node_transform(n, ["loc", "rot", "scale"], UndoRedo.MERGE_ENDS)
			_eval_xf[n] = _seen_xf(n)


## The transform that tells a user's move from the preview's: in an Empty the node's own one (moving
## the Empty is no edit of what is in it), else the global one.
func _seen_xf(n: Node3D) -> Transform3D:
	var ctx := preview.context()
	return n.transform if ctx != null and ctx.nested.has(n) else n.global_transform


# --- menus -------------------------------------------------------------------------------------------

func _menu_reset(m: PopupMenu) -> void:
	m.clear()
	for c in m.get_children():
		if c is PopupMenu:
			c.queue_free()
	_menu_actions.clear()
	_menu_next_id = 0


## An entry: icon a Texture2D or an editor icon name; accel a key (with KEY_MASK_CTRL...) shown at
## the right like the editor's own menus.
func _menu_add(m: PopupMenu, text: String, cb: Callable, disabled := false, icon: Variant = null,
		accel: int = 0) -> int:
	var id := _menu_next_id
	_menu_next_id += 1
	m.add_item(text, id)
	var idx := m.get_item_index(id)
	m.set_item_disabled(idx, disabled)
	_menu_decorate(m, idx, icon, accel)
	_menu_actions[id] = cb
	return id


func _menu_check(m: PopupMenu, text: String, on: bool, cb: Callable, icon: Variant = null) -> int:
	var id := _menu_next_id
	_menu_next_id += 1
	m.add_check_item(text, id)
	var idx := m.get_item_index(id)
	m.set_item_checked(idx, on)
	_menu_decorate(m, idx, icon, 0)
	_menu_actions[id] = cb
	return id


func _menu_decorate(m: PopupMenu, idx: int, icon: Variant, accel: int) -> void:
	var tex: Texture2D = _theme_icon(icon) if icon is String else icon
	if tex != null:
		m.set_item_icon(idx, tex)
		m.set_item_icon_max_width(idx, int(16 * EditorInterface.get_editor_scale()))
	if accel != 0:
		m.set_item_accelerator(idx, accel as Key)


func _menu_sub(m: PopupMenu, text: String, icon: Variant = null) -> PopupMenu:
	var sub := PopupMenu.new()
	sub.id_pressed.connect(_on_menu_id)
	m.add_child(sub)
	m.add_submenu_node_item(text, sub)
	_menu_decorate(m, m.item_count - 1, icon, 0)
	return sub


func _on_menu_id(id: int) -> void:
	var cb: Callable = _menu_actions.get(id, Callable())
	if cb.is_valid():
		cb.call()


func _popup(pos: Vector2) -> void:
	_menu.position = Vector2i(pos)
	_menu.reset_size()
	_menu.popup()


func _fill_add_menu() -> void:
	_fill_add_items(_add_btn.get_popup())


## The Add menu at a screen position (right click on the empty outliner area).
func open_add_menu(pos: Vector2) -> void:
	_fill_add_items(_menu)
	_popup(pos)


func _fill_add_items(m: PopupMenu) -> void:
	_menu_reset(m)
	var none := sequence == null
	_add_bind_item(m)
	_menu_add(m, "Spawnable from a scene file...", _ask_spawn_scene, none, "PackedScene")
	if not none:
		_fill_empty_menu(_menu_sub(m, "Empty Node", "Node"), null)
	_menu_add(m, "Camera (at the editor view)", _add_camera, none, "Camera3D")
	if not none and not CineRegistry.node_types().is_empty():
		m.add_separator()
		_fill_node_types(m, null)
	m.add_separator()
	if not none:
		_fill_track_menu(_menu_sub(m, "Master track", "Add"), null)
		if not _track_clip.is_empty():
			_menu_add(m, "Paste Master Tracks", func(): _paste_tracks(null), false, "ActionPaste")
	_menu_add(m, "Folder", func(): new_folder(sel.folder), none, "FolderCreate")


## The node types the project registered (CineRegistry.register_node), nested by their menu path.
## parent: the Empty the new node goes in, null for the top level.
func _fill_node_types(m: PopupMenu, parent: CineBinding) -> void:
	var subs := {}
	for nt: CineNodeType in CineRegistry.node_types():
		var parts := nt.menu_path().split("/")
		var target := m
		for i in parts.size() - 1:
			var key := "/".join(parts.slice(0, i + 1))
			if not subs.has(key):
				subs[key] = _menu_sub(target, parts[i])
			target = subs[key]
		_menu_add(target, parts[-1], func(): add_project_node(nt.type_name(), parent), false, node_type_icon(nt))


func add_project_node(type_name: String, parent: CineBinding = null) -> CineBinding:
	var b := cmd.add_node(type_name, parent)
	if b != null:
		select_binding(b)
	return b


## The nodes an Empty can be. parent: the Empty the new one goes in, null for the top level.
func _fill_empty_menu(m: PopupMenu, parent: CineBinding) -> void:
	for c in CineBinding.EMPTY_CLASSES:
		_menu_add(m, String(c), func():
			var b := cmd.add_empty(c, parent)
			rows.collapsed.erase(parent)
			select_binding(b), false, String(c))


## A node of the edited scene that a binding can be made for: not the root, not a node of the preview.
func can_bind(n: Node) -> bool:
	return n != null and n != preview.root() and n.owner != null and not preview.is_preview_node(n)


## The first entry of the Add menu: "Bind <node>" for the nodes selected in the Scene dock. Disabled
## without a selection, and for nodes that cannot be bound.
func _add_bind_item(m: PopupMenu) -> void:
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	if nodes.is_empty():
		_menu_add(m, "Bind the Node Selected in the Scene", _add_selected_nodes, true, "Node")
		return
	var able: Array = nodes.filter(func(n): return binding_for_node(n) != null or can_bind(n))
	var first: Node = nodes[0] if able.is_empty() else able[0]
	var label := "Bind %s" % first.name
	if able.size() > 1:
		label += " and %d more" % (able.size() - 1)
	_menu_add(m, label, _add_selected_nodes, sequence == null or preview.root() == null or able.is_empty(), class_icon(first))


## Binds the nodes selected in the scene. The ones that have a binding are not bound again: when none
## is new, the binding is selected in the outliner.
func _add_selected_nodes() -> void:
	var root := preview.root()
	if root == null:
		warn("Open a scene first")
		return
	var added: CineBinding = null
	var there: CineBinding = null
	for n in EditorInterface.get_selection().get_selected_nodes():
		var b := binding_for_node(n)
		if b != null:
			there = b if there == null else there
		elif can_bind(n):
			added = cmd.add_possess(n.name, root.get_path_to(n))
	if added != null or there != null:
		select_binding(added if added != null else there)
	else:
		warn("Select nodes of the scene in the Scene dock first")


## Selects a binding's row, the rows above it opened, and scrolls to it.
func select_binding(b: CineBinding) -> void:
	var parents := Rows.parent_map(sequence)
	for up in Rows.chain_of(b, parents):
		if up != b:
			rows.collapsed.erase(up)
	rebuild_rows()
	var i := rows.index_of_binding(b)
	if i < 0:
		warn("%s is left out by the outliner's filter" % b.name)
		return
	row_clicked(i)
	timeline.show_row(i)


## Adds a track of a registered type and selects its row.
func add_track(binding: CineBinding, type_name: String, opts := {}) -> CineTrack:
	var tr := cmd.add_track(binding, type_name, opts)
	select_track(tr)
	return tr


## Selects a track's row, the rows above it opened, and scrolls to it.
func select_track(tr: CineTrack) -> void:
	if tr == null:
		return
	for up in Rows.chain_of(tr, Rows.parent_map(sequence)):
		rows.collapsed.erase(up)
	var b := cmd.binding_of_track(tr)
	if b != null:
		# The class / inspector group rows it sits under.
		var path := rows.path_of(b, tr)
		for i in path.size():
			rows.collapsed.erase(Rows.category_key(b, path.slice(0, i + 1)))
	rebuild_rows()
	var i := rows.index_of_track(tr)
	if i < 0:
		warn("%s is left out by the outliner's filter" % track_title(tr))
		return
	sel.clear(false)
	row_clicked(i)
	timeline.show_row(i)


func _ask_spawn_scene() -> void:
	_file_dlg.popup_file_dialog()


func _add_camera() -> void:
	var cam := _lock.editor_camera()
	var ctx := preview.context()
	var origin := ctx.origin if ctx != null else Transform3D.IDENTITY
	var xf := origin.affine_inverse() * cam.global_transform if cam != null else Transform3D(Basis(), Vector3(0, 1.6, 4))
	select_binding(cmd.add_camera(time, xf, cam.fov if cam != null else 50.0))


## Track types for a binding (master tracks when binding is null), nested by their menu path.
## For a binding that resolved to a node, also what the node itself offers: its inspector
## properties on top (a Property track each; a Node3D's Position / Rotation / Scale give the
## Transform track, Visible the Visibility track) and its children in the scene (a child binding
## each) at the bottom.
func _fill_track_menu(m: PopupMenu, binding: CineBinding) -> void:
	var node: Node = preview.node_of(binding.id) if binding != null else null
	if node != null:
		_fill_property_menu(_menu_sub(m, "Property", "Edit"), binding, node)
	_fill_type_menu(m, binding, node)
	if node == null:
		return
	var scene_node := node_of_binding(binding, true)
	if scene_node != null:
		m.add_separator()
		_fill_child_menu(_menu_sub(m, "Child node", "Node"), binding, scene_node)


## The animatable properties of the node as the inspector lists them: class > group > property.
func _fill_property_menu(m: PopupMenu, binding: CineBinding, node: Node) -> void:
	var by_category := {}
	var order: Array = []
	for e in NodeInfo.entries(node):
		var n: String = e.name
		if not InspectorKeys.ANIMATABLE.has(int(e.type)) or n.begins_with("metadata/"):
			continue
		# Position, rotation and scale of a Node3D stay (they add the Transform track), the rest of
		# its transform properties are not keyed one by one.
		if node is Node3D and InspectorKeys.TRANSFORM_PROPS.has(n) and not TRANSFORM_PARTS.has(n):
			continue
		if not by_category.has(e.category):
			by_category[e.category] = []
			order.append(e.category)
		by_category[e.category].append(e)
	if order.is_empty():
		_menu_add(m, "(no animatable property)", Callable(), true)
		_add_path_item(m, binding)
		return
	# The inspector shows the node's own class first, the property list has it last.
	order.reverse()
	for cat in order:
		var cm := _menu_sub(m, str(cat))
		var subs := {}
		for e in by_category[cat]:
			var target := cm
			var key := ""
			for part in e.path:
				key += "/" + part
				if not subs.has(key):
					subs[key] = _menu_sub(target, part)
				target = subs[key]
			var prop: String = e.name
			var icon := _theme_icon(TYPE_ICONS.get(int(e.type), ""))
			if node is Node3D and TRANSFORM_PARTS.has(prop):
				_menu_add(target, e.label, func(): _add_transform_part(binding, prop),
						_has_transform_part(binding, prop), icon)
			elif prop == "visible" and (node is Node3D or node is CanvasItem):
				_menu_add(target, e.label, func(): add_track(binding, "Visibility"),
						binding.find_track("Visibility") != null, icon)
			else:
				_menu_add(target, e.label, func(): _add_property_track_for(binding, prop),
						cmd.find_property_track(binding, prop) != null, icon)
	_add_path_item(m, binding)


## Whether the Transform track has the channels of an inspector property (position, rotation,
## scale): there is one and the user did not remove them.
func _has_transform_part(binding: CineBinding, prop: String) -> bool:
	var tr := binding.find_track("Transform")
	if tr == null:
		return false
	for n in TRANSFORM_PARTS[prop]:
		if tr.removed_channels.has(String(n)):
			return false
	return true


## Inspector Position / Rotation / Scale: adds the whole Transform track, or, when it is there,
## adds back the channels of that property the user removed.
func _add_transform_part(binding: CineBinding, prop: String) -> void:
	var tr := binding.find_track("Transform")
	if tr == null:
		add_track(binding, "Transform")
	else:
		cmd.set_channels_removed(tr, TRANSFORM_PARTS[prop], false)
		select_track(tr)


## The last entry of "Property": the dialog that lists the raw property names and takes a
## typed path (a sub property such as position:x).
func _add_path_item(m: PopupMenu, binding: CineBinding) -> void:
	m.add_separator()
	_menu_add(m, "Type a path...", func(): _ask_property(binding), false, _theme_icon("Edit"))


## The descendants of the node in the scene, indented like the Scene dock. Those already bound are
## greyed out.
func _fill_child_menu(m: PopupMenu, binding: CineBinding, node: Node) -> void:
	var count := [0]
	_fill_child_items(m, binding, node, node, 0, count)
	if count[0] == 0:
		_menu_add(m, "(no child node)", Callable(), true)
	elif count[0] > MAX_CHILD_ITEMS:
		_menu_add(m, "... (more: select them in the Scene dock, then \"Child binding from the scene selection\")",
				Callable(), true)


func _fill_child_items(m: PopupMenu, binding: CineBinding, top: Node, node: Node, depth: int, count: Array) -> void:
	for c in node.get_children():
		# Only nodes saved with the scene: no preview node, no node a tool script made.
		if c.owner == null or preview.is_preview_node(c):
			continue
		count[0] += 1
		if count[0] > MAX_CHILD_ITEMS:
			return
		var child: Node = c
		_menu_add(m, "    ".repeat(depth) + String(c.name), func(): _add_child_binding(binding, top, child),
				binding_for_node(c) != null, class_icon(c))
		_fill_child_items(m, binding, top, c, depth + 1, count)


## Track types: the node tracks of TOP_TYPES first, a separator, then the others by menu path.
func _fill_type_menu(m: PopupMenu, binding: CineBinding, node: Node) -> void:
	var names := Array(CineRegistry.track_names())
	names.sort_custom(func(a, b): return str(CineRegistry.track_info(a).get("menu", a)) < str(CineRegistry.track_info(b).get("menu", b)))
	var top := TOP_TYPES.filter(func(n): return names.has(n))
	var rest := names.filter(func(n): return not TOP_TYPES.has(n))
	var subs := {}
	var shown := [false, false]   # an item of the top group, of the rest
	for n in top + rest:
		var in_top := TOP_TYPES.has(n)
		var info := CineRegistry.track_info(n)
		var master_only: bool = info.get("master", false)
		var master_ok: bool = master_only or info.get("master_ok", false)
		if binding == null and not master_ok:
			continue
		if binding != null and master_only:
			continue
		if n == "Spawn" and (binding == null or binding.kind != CineBinding.Kind.SPAWN):
			continue
		# Property tracks come from "Property" (its last entry types a path), and so do
		# Transform (a Node3D's Position / Rotation / Scale) and Visibility (its Visible).
		if n == "Property":
			continue
		if n == "Transform" and node is Node3D:
			continue
		if n == "Visibility" and (node is Node3D or node is CanvasItem):
			continue
		# Noise, Shake and the rigs drive a cut camera: camera bindings only.
		if (n == "Noise" or n == "Shake" or n.begins_with("Rig ")) and (binding == null or not (node is Camera3D or node is CineCamera
				or cmd.camera_bindings().has(binding))):
			continue
		var filt: Callable = info.get("binding_filter", Callable())
		if binding != null and node != null and filt.is_valid() and not filt.call(node):
			continue
		if not in_top and not shown[1] and (shown[0] or m.item_count > 0):
			m.add_separator()
		shown[0 if in_top else 1] = true
		var path: String = info.get("menu", n)
		var parts := path.split("/")
		var target := m
		for i in parts.size() - 1:
			var key := "/".join(parts.slice(0, i + 1))
			if not subs.has(key):
				subs[key] = _menu_sub(target, parts[i])
			target = subs[key]
		var type_name: String = n
		_menu_add(target, parts[-1], func(): add_track(binding, type_name))


func open_add_track_menu(binding: CineBinding, pos: Vector2) -> void:
	_menu_reset(_menu)
	_fill_track_menu(_menu, binding)
	_popup(pos)


## Colour labels offered in the row menus (name, colour; alpha 0 = none).
const LABEL_COLORS := [["None", Color(0, 0, 0, 0)], ["Red", Color(0.9, 0.3, 0.3)], ["Orange", Color(0.95, 0.6, 0.25)],
		["Yellow", Color(0.9, 0.85, 0.3)], ["Green", Color(0.4, 0.8, 0.4)], ["Cyan", Color(0.35, 0.8, 0.85)],
		["Blue", Color(0.4, 0.55, 0.95)], ["Purple", Color(0.7, 0.45, 0.9)], ["Grey", Color(0.6, 0.6, 0.6)]]


func _fill_label_menu(m: PopupMenu, current: Color, apply: Callable) -> void:
	for e in LABEL_COLORS:
		var c: Color = e[1]
		var id := _menu_check(m, e[0], current.is_equal_approx(c) or (current.a <= 0.0 and c.a <= 0.0), func(): apply.call(c))
		if c.a > 0.0:
			var img := Image.create(12, 12, false, Image.FORMAT_RGBA8)
			img.fill(c)
			m.set_item_icon(m.get_item_index(id), ImageTexture.create_from_image(img))


## Folder submenu of a top level binding, a master track or a folder: the folders it can go in
## (checked: its own), New Folder, No Folder.
func _fill_folder_menu(m: PopupMenu, obj: Resource) -> void:
	var cur := cmd.folder_of(obj)
	var chains := Rows.parent_map(sequence)
	var any := false
	for f in sequence.all_folders():
		if not cmd.can_move_to_folder(obj, f):
			continue
		any = true
		var names: Array = Rows.chain_of(f, chains).map(func(x): return x.name)
		_menu_check(m, " / ".join(names + [f.name]), f == cur, func(): cmd.move_to_folder([obj], f))
	if any:
		m.add_separator()
	_menu_add(m, "New Folder", func(): new_folder(cur, [obj]), false, "FolderCreate")
	_menu_add(m, "No Folder", func(): cmd.move_to_folder([obj], null),
			cur == null and cmd.empty_of(obj) == null, "Clear")


## Makes a folder in parent (null: at the top level) holding objs, and edits its name in place.
func new_folder(parent: CineFolder = null, objs: Array = []) -> void:
	if sequence == null:
		return
	var f := cmd.add_folder(cmd.unique_folder_name(), parent, objs)
	var up := parent
	while up != null:
		rows.collapsed.erase(up)
		up = cmd.folder_of(up)
	rebuild_rows()
	var i := rows.index_of_folder(f)
	if i >= 0:   # -1: left out by the outliner's filter
		row_clicked(i)
		outliner.edit_name(i)


## The colour picker of a folder at a screen position. The colour shows while it is picked; closing
## the picker makes it one undo step.
func edit_folder_color(folder: CineFolder, pos: Vector2) -> void:
	if _color_popup == null:
		_color_popup = PopupPanel.new()
		_color_picker = ColorPicker.new()
		_color_picker.edit_alpha = false
		_color_picker.can_add_swatches = false
		for e in LABEL_COLORS:
			if e[1].a > 0.0:
				_color_picker.add_preset(e[1])
		_color_popup.add_child(_color_picker)
		_color_picker.color_changed.connect(func(c: Color):
			if _color_folder == null or not cmd.is_open():
				return
			cmd.set_props_live(_color_folder, {"color": Color(c, 1.0)})
			outliner.queue_redraw()
			timeline.queue_redraw())
		_color_popup.popup_hide.connect(func():
			if _color_folder != null and cmd.is_open():
				cmd.commit()
			_color_folder = null)
		add_child(_color_popup)
	_color_folder = folder
	_color_picker.color = Outliner.folder_color(folder)
	cmd.begin("Folder colour")
	_color_popup.position = Vector2i(pos)
	_color_popup.reset_size()
	_color_popup.popup()


## The row menu (outliner right click): a PopupMenu like the editor's own, an icon on every entry,
## shortcuts as accelerators, Pin / Lock / Enable as check items that keep it open.
func open_row_menu(i: int, pos: Vector2) -> void:
	var r: Dictionary = rows.rows[i]
	var m := _row_menu
	_menu_reset(m)
	match r.kind:
		"folder":
			var fo: CineFolder = r.folder
			_menu_add(m, "New Folder Inside", func(): new_folder(fo), false, "FolderCreate")
			_menu_add(m, "Rename", func(): rename_row(i), false, "Rename")
			_menu_add(m, "Set Color...", func(): edit_folder_color(fo, pos), false, "ColorPick")
			_fill_label_menu(_menu_sub(m, "Color Presets", "ColorPick"), fo.color,
					func(c): cmd.set_props(fo, {"color": c}, "Folder colour"))
			var fup := cmd.sibling_step(fo, -1)
			var fdown := cmd.sibling_step(fo, 1)
			_menu_add(m, "Move up", func(): cmd.move_folder(fo, fup), fup == 0, "MoveUp")
			_menu_add(m, "Move down", func(): cmd.move_folder(fo, fdown), fdown == 0, "MoveDown")
			_fill_folder_menu(_menu_sub(m, "Move to Folder", "Folder"), fo)
			m.add_separator()
			_add_flag_toggles(m, fo)
			m.add_separator()
			_menu_add(m, "Remove Folder (keep its contents)", func(): cmd.remove_folder(fo), false, "Remove", KEY_DELETE)
		"binding":
			var b: CineBinding = r.binding
			_fill_track_menu(_menu_sub(m, "Add track", "Add"), b)
			var key_xf := func():
				var n := preview.node_of(b.id)
				if n is Node3D:
					key_node_transform(n)
			_menu_add(m, "Key transform", key_xf, false, "Key", KEY_S)
			m.add_separator()
			_menu_add(m, "Rename", func(): rename_row(i), false, "Rename")
			_menu_add(m, "Edit binding in the inspector", func(): EditorInterface.inspect_object(b, "", true), false, "Edit")
			var select := func():
				var n := preview.node_of(b.id)
				if n != null:
					EditorInterface.edit_node(n)
			_menu_add(m, "Select in the scene", select, false, "ToolSelect")
			if b.is_empty_node():
				_fill_empty_menu(_menu_sub(m, "New Empty Node Inside", "Node"), b)
				if not CineRegistry.node_types().is_empty():
					_fill_node_types(_menu_sub(m, "New Project Node Inside", "Add"), b)
			else:
				_menu_add(m, "Child binding from the scene selection", func(): _add_child_bindings(b), false, "Node")
			if b.kind == CineBinding.Kind.POSSESS:
				# The game gives the node: CinePlayer.bind(id, node). Without a lookup there is no other way.
				_menu_check(m, "Bind at Runtime", b.waits_for_bind(), func():
					cmd.set_props(b, {"runtime_bound": not b.runtime_bound}, "Bind at runtime"), "NodeDisabled")
				m.set_item_disabled(m.item_count - 1, b.lookup.is_empty())
				m.set_item_tooltip(m.item_count - 1, "In the game the node comes from CinePlayer.bind(\"%s\", node). The scene node is only used here, for the preview" % b.id)
			_fill_bake_menu(m, b)
			var bup := cmd.sibling_step(b, -1)
			var bdown := cmd.sibling_step(b, 1)
			_menu_add(m, "Move up", func(): cmd.move_binding(b, bup), bup == 0, "MoveUp")
			_menu_add(m, "Move down", func(): cmd.move_binding(b, bdown), bdown == 0, "MoveDown")
			if cmd.can_move_to_folder(b):
				_fill_folder_menu(_menu_sub(m, "Folder", "Folder"), b)
			_fill_label_menu(_menu_sub(m, "Colour Label", "ColorPick"), sequence.labels.get(b.id, Color(0, 0, 0, 0)),
					func(c): cmd.set_label(b, c))
			m.add_separator()
			_menu_add(m, "Duplicate binding", func(): select_binding(cmd.duplicate_binding(b)), false, "Duplicate")
			_menu_add(m, "Copy its tracks", func(): copy_tracks(b.tracks), b.tracks.is_empty(), "ActionCopy")
			_menu_add(m, "Paste tracks", func(): _paste_tracks(b), _track_clip.is_empty(), "ActionPaste")
			m.add_separator()
			_add_flag_toggles(m, b, Rows.can_pin(r))
			m.add_separator()
			_menu_add(m, "Delete binding", func(): cmd.remove_binding(b), false, "Remove", KEY_DELETE)
		"track", "channel", "group", "subtrack":
			var tr: CineTrack = r.track
			var lane: int = maxi(r.lane, 0)
			var frozen: bool = cmd.frozen(tr)
			var sub_row: bool = r.kind == "channel" or r.kind == "group"
			# The same as the row's key button (a channel row keys its channel only).
			_menu_add(m, "Add key at the playhead", func(): row_key_action(i, "key"), frozen, "Key")
			if tr is CineCameraCutTrack:
				var cut: CineSection = null
				for s in tr.sections:
					if s != null and s.start <= time + 1e-6 and time < s.end and (cut == null or s.start > cut.start):
						cut = s
				_fill_cut_camera_menu(_menu_sub(m, "Camera at the Playhead", "Camera3D"), tr, cut, time)
				m.set_item_disabled(m.item_count - 1, frozen)
			if Rows.is_laned(tr):
				_menu_add(m, "Add sub track", func(): cmd.add_lane(tr), frozen, "Add")
			if tr is CineReferenceTrack and r.kind == "track":
				# TOOLS 3.5: the recording as keys of Transform / Property tracks.
				_menu_add(m, "Bake to Keys", func():
					var made := cmd.bake_reference(tr)
					log_line("Bake to keys: %d tracks" % made.size()), frozen or r.binding == null, "Bake")
			if r.kind == "track":
				_menu_add(m, "Condition...", func():
					ask_condition("Track Condition", tr.condition, func(c): cmd.set_condition(tr, c)), frozen, "Script")
			if r.kind == "subtrack":
				_menu_add(m, "Row Condition...", func():
					ask_condition("Row Condition", CineCondition.row_condition(tr, lane),
							func(c): cmd.set_row_condition(tr, lane, c)), frozen, "Script")
			if r.kind == "subtrack":
				# The last sub track stays: its clips are cleared.
				var del_label := "Delete sub track" if Rows.lane_count(tr) > 1 else "Clear sub track"
				_menu_add(m, del_label, func(): cmd.remove_lane(tr, lane), frozen, "Remove", KEY_DELETE)
			m.add_separator()
			_add_flag_toggles(m, tr, r.kind == "track" and Rows.can_pin(r))
			m.add_separator()
			if not sub_row:
				_menu_add(m, "Rename", func(): rename_row(i), false, "Rename")
				# Past the tracks shown in other classes / groups.
				var up := rows.sibling_delta(r.binding, tr, -1) if r.binding != null else cmd.sibling_step(tr, -1)
				var down := rows.sibling_delta(r.binding, tr, 1) if r.binding != null else cmd.sibling_step(tr, 1)
				_menu_add(m, "Move up", func(): cmd.move_track(tr, up), up == 0, "MoveUp")
				_menu_add(m, "Move down", func(): cmd.move_track(tr, down), down == 0, "MoveDown")
				if r.kind == "track" and cmd.can_move_to_folder(tr):
					_fill_folder_menu(_menu_sub(m, "Folder", "Folder"), tr)
				_fill_label_menu(_menu_sub(m, "Colour Label", "ColorPick"), sequence.labels.get(tr.id, Color(0, 0, 0, 0)),
						func(c): cmd.set_label(tr, c))
				_menu_add(m, "Duplicate track", func(): select_track(cmd.duplicate_track(tr)), false, "Duplicate")
				_menu_add(m, "Copy track", func(): copy_tracks([tr]), false, "ActionCopy")
				m.add_separator()
				_menu_add(m, "Delete track", func(): cmd.remove_track(tr), false, "Remove", KEY_DELETE)
			else:
				# Removes the channel (the group's channels) with its keys; the "+" adds it back.
				var names: Array = [r.channel] if r.kind == "channel" else r.channels
				_menu_add(m, "Delete", func(): cmd.set_channels_removed(tr, names, true), frozen, "Remove", KEY_DELETE)
	# Expand / collapse with everything under the row (Shift + V toggles it; V toggles the row alone).
	var obj: Resource = Outliner.row_object(r) if r.kind != "category" else null
	if obj == null:
		obj = r.track
	var open := rows.row_open(r)
	m.add_separator()
	if r.kind == "category":
		_menu_add(m, "Collapse" if open else "Expand", func(): _open_category(r, not open), false,
				"CollapseTree" if open else "ExpandTree", KEY_MASK_SHIFT | KEY_V)
	else:
		_menu_add(m, "Expand", func(): _open_subtree(obj, true), obj == null, "ExpandTree", 0 if open else KEY_MASK_SHIFT | KEY_V)
		_menu_add(m, "Collapse", func(): _open_subtree(obj, false), obj == null, "CollapseTree", KEY_MASK_SHIFT | KEY_V if open else 0)
	_menu_add(m, "Expand all", func(): expand_all(true), false, "ExpandTree")
	_menu_add(m, "Collapse all", func(): expand_all(false), false, "CollapseTree")
	m.position = Vector2i(pos)
	m.reset_size()
	m.popup()


## Track clipboard (stage 8): copies of tracks, pasted with the binding row menu / the Add menu.
func copy_tracks(trs: Array) -> void:
	_track_clip = []
	for tr in trs:
		if tr is CineTrack:
			_track_clip.append(Commands.copy_track(tr))
	log_line("Copied %d track%s" % [_track_clip.size(), "" if _track_clip.size() == 1 else "s"])


func _paste_tracks(b: CineBinding) -> void:
	var made := cmd.paste_tracks(_track_clip, b)
	if not made.is_empty():
		select_track(made[0])
	var skipped := _track_clip.size() - made.size()
	if skipped > 0:
		warn("%d track%s do not fit here (master only / binding only)" % [skipped, "" if skipped == 1 else "s"])


## Writes the open sequence (the root, with what is not saved yet) to another file and opens the
## copy. Embedded subsequences are copied in; subsequences with their own file stay shared.
func save_sequence_copy(path: String) -> void:
	var root := root_sequence()
	if root == null:
		return
	var err := ResourceSaver.save(root, path)
	if err != OK:
		warn("Could not save %s (%s)" % [path, error_string(err)], true)
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as CineSequence
	if loaded != null:
		EditorInterface.edit_resource(loaded)
		open_sequence(loaded, null)
		log_line("Copy saved: %s" % path)


func save_copy_dialog() -> void:
	if sequence == null:
		return
	var base := root_sequence().resource_path
	if base != "":
		_copy_seq_dlg.current_path = base.get_basename() + "_copy." + base.get_extension()
	_copy_seq_dlg.popup_file_dialog()


## The outliner's channels "+": the channels of a track row (its groups for Transform) or of a
## group row, checked when present. Picking one adds it back, or removes it with its keys.
func open_channel_menu(r: Dictionary, pos: Vector2) -> void:
	var tr: CineTrack = r.track
	if tr == null:
		return
	_menu_reset(_menu)
	var group: String = r.group if r.kind == "group" else ""
	for e in Rows.channel_menu(tr, group):
		var names: Array = e.names
		var present: bool = e.present
		_menu_check(_menu, e.label, present, func():
			cmd.set_channels_removed(tr, names, present)
			if not present:
				rows.expanded[tr] = true
				if group != "":
					rows.expanded[Rows.group_key(tr, group)] = true
				rebuild_rows())
	_popup(pos)


## Pin / Lock / Enable of a binding, track or folder (the outliner's left toggles): check items that toggle
## and keep the menu open. pin false: no Pin item (rows under a binding, Rows.can_pin).
func _add_flag_toggles(m: PopupMenu, obj: Resource, pin := true) -> void:
	var flags := [
		["Pin", "Pin", func(): return sequence.pins.has(obj),
			func(): cmd.set_pinned(obj, not sequence.pins.has(obj))],
		["Lock", "Lock", func(): return obj.locked,
			func(): cmd.set_props(obj, {"locked": not obj.locked}, "Unlock" if obj.locked else "Lock")],
		["Enable", "GuiVisibilityVisible", func(): return obj.enabled,
			func(): cmd.set_props(obj, {"enabled": not obj.enabled}, "Enable" if not obj.enabled else "Disable")],
	]
	if not pin:
		flags.remove_at(0)
	for f in flags:
		var get_on: Callable = f[2]
		var toggle: Callable = f[3]
		var box := [-1]   # the item's id, known once it is added
		box[0] = _menu_check(m, f[0], get_on.call(), func():
			toggle.call()
			var idx := m.get_item_index(box[0])
			if idx >= 0:
				m.set_item_checked(idx, get_on.call()), f[1])


# --- expand / collapse ------------------------------------------------------------------------------

## V: opens or closes the selected row. deep (Shift + V): with everything under it.
func toggle_selected_row(deep: bool) -> void:
	var r := _selected_row()
	if r.is_empty():
		warn("Select a row in the outliner first")
		return
	if deep and r.kind == "category":
		_open_category(r, not rows.row_open(r))
	elif deep:
		var obj := Outliner.row_object(r)
		_open_subtree(obj if obj != null else r.track, not rows.row_open(r))
	else:
		rows.toggle_row(r)
		rebuild_rows()


## F2: renames the selected row in place (a channel / group row: its track).
func rename_selected() -> void:
	var r := _selected_row()
	if r.is_empty():
		return
	if r.kind == "binding":
		outliner.edit_name(rows.index_of_binding(r.binding))
	elif r.kind == "folder":
		outliner.edit_name(rows.index_of_folder(r.folder))
	elif r.kind == "subtrack":
		outliner.edit_name(rows.rows.find(r))
	elif r.track != null:
		_rename_track(r.track)


## A class / inspector group row with its tracks.
func _open_category(r: Dictionary, open: bool) -> void:
	if rows.row_open(r) != open:
		rows.toggle_row(r)
	for t in r.tracks:
		rows.set_open(t, open)
	rebuild_rows()


func _open_subtree(obj: Resource, open: bool) -> void:
	if obj == null:
		return
	rows.set_open(obj, open)
	rebuild_rows()


## The row menu's Expand all / Collapse all: opens or closes every row.
func expand_all(open: bool) -> void:
	if sequence == null:
		return
	rows.set_all_open(sequence, open)
	rebuild_rows()


# --- row key buttons ------------------------------------------------------------------------------

## The outliner's right block: "prev" / "next" move the playhead to the previous / next key of the
## row's track (of every track under a binding row, of one channel on a channel row), "key" keys it
## (every track of a binding, one channel on a channel row).
func row_key_action(i: int, action: String) -> void:
	var r: Dictionary = rows.rows[i]
	if r.kind == "channel" or r.kind == "group":
		_channel_key_action(r, action)
		return
	var tracks: Array = []
	if r.kind == "binding":
		_tracks_under(r.binding, tracks)
	elif r.kind == "category":
		tracks.append_array(r.tracks)
	elif r.track != null:
		tracks.append(r.track)
	if action == "key":
		var keyed := 0
		for tr in tracks:
			if not cmd.frozen(tr) and not (r.kind == "binding" and cmd.binding_of_track(tr) != r.binding):
				key_track(tr, maxi(r.lane, 0))
				keyed += 1
		if keyed == 0:
			warn("Nothing to key on this row")
		return
	var dir := -1 if action == "prev" else 1
	var best := INF if dir > 0 else -INF
	var parents := Rows.parent_map(sequence)
	var lane: int = r.lane if r.kind == "subtrack" else -1
	for tr in tracks:
		if not tr.enabled or Rows.chain_of(tr, parents).any(func(b): return not b.enabled):
			continue
		for t in Rows.key_times(tr, &"", lane):
			if dir > 0 and t > time + 1e-4 and t < best:
				best = t
			elif dir < 0 and t < time - 1e-4 and t > best:
				best = t
	if is_inf(best):
		log_line("No %s key" % ("previous" if dir < 0 else "next"))
		return
	scrub(best)


## A channel row (its channel) or a channel group row (Position: X / Y / Z).
func _channel_key_action(r: Dictionary, action: String) -> void:
	var tr: CineTrack = r.track
	var names: Array = [r.channel] if r.kind == "channel" else r.channels
	if action == "key":
		if cmd.frozen(tr):
			warn("Track is locked or disabled")
			return
		var vals := {}
		for c in names:
			var v: Variant = channel_value_now(tr, c)
			if v != null:
				vals[c] = v
		if vals.is_empty():
			warn("No value to key for %s" % r.label)
			return
		cmd.key_values(tr, time, vals)
		return
	var dir := -1 if action == "prev" else 1
	var best := INF if dir > 0 else -INF
	var times: Array = []
	for c in names:
		times.append_array(Rows.key_times(tr, c))
	for t in times:
		if dir > 0 and t > time + 1e-4 and t < best:
			best = t
		elif dir < 0 and t < time - 1e-4 and t > best:
			best = t
	if is_inf(best):
		log_line("No %s key" % ("previous" if dir < 0 else "next"))
		return
	scrub(best)


## The current value of one channel of a track, from its node (a Transform channel relative to the
## origin, rotation kept continuous with the curve), else the channel's default. null: no node.
func channel_value_now(tr: CineTrack, channel: StringName) -> Variant:
	var b := cmd.binding_of_track(tr)
	var node: Node = preview.node_of(b.id) if b != null else null
	if tr is CineTransformTrack:
		if not node is Node3D:
			return null
		var xf := _local_xf(node, tr)
		var axis := ["x", "y", "z"].find(String(channel).get_extension())
		if axis < 0:
			return null
		if String(channel).begins_with("loc"):
			return xf.origin[axis]
		if String(channel).begins_with("scale"):
			return xf.basis.get_scale()[axis]
		var v: float = CineTransformTrack.euler_deg(xf)[axis]
		for sec in tr.sections:
			if sec != null and sec.channels.has(channel) and time >= sec.start - 1e-6 and time <= sec.end + 1e-6:
				var c: CineChannel = sec.channels[channel]
				if c.key_count() > 0:
					v += 360.0 * round((c.sample(sec.local_time(time)) - v) / 360.0)
				break
		return v
	if tr is CinePropertyTrack:
		if node == null:
			return null
		var target := _target_of(b)
		if target == null:
			target = node
		var val: Variant = target.get_indexed(NodePath(String(tr.property)))
		if val == null:
			return null
		return Commands.components(val, tr.value_type).get(channel)
	for c in tr.channels():
		if StringName(c.name) == channel:
			return c.get("default", 0.0)
	return 0.0


## Tracks of a binding and of its children.
static func _tracks_under(b: CineBinding, out: Array) -> void:
	for t in b.tracks:
		if t != null:
			out.append(t)
	for c in b.children:
		if c != null:
			_tracks_under(c, out)


# --- camera lock (outliner) -----------------------------------------------------------------------

## True when a binding's node is a camera (a CineCamera or a Camera3D, a spawned CineCamera).
func is_camera_binding(b: CineBinding) -> bool:
	var n := node_of_binding(b)
	if n != null:
		return ViewportLock.is_pilot_target(n)
	return b.kind == CineBinding.Kind.SPAWN and b.spawn_class == &"CineCamera"


func camera_locked(r: Dictionary) -> bool:
	return _cam_lock != null and _cam_lock == (r.binding if r.kind == "binding" else r.track)


## The camera button of a camera binding or the Camera Cut row: the 3D view looks through that
## camera (the cut result for the Camera Cut row) at the playhead. One at a time; again: off.
func toggle_camera_lock(r: Dictionary) -> void:
	var obj: Resource = r.binding if r.kind == "binding" else r.track
	_set_camera_lock(null if _cam_lock == obj else obj)


func _set_camera_lock(obj: Resource) -> void:
	_cam_lock = obj
	_apply_camera_lock()
	outliner.queue_redraw()


func _apply_camera_lock() -> void:
	if _cam_lock == null:
		_lock.set_lock(ViewportLock.LockMode.OFF)
		_lock.lock_camera = preview.lock_camera
		_toolbar.show_lock(ViewportLock.LockMode.OFF)
		return
	var target: Node3D = preview.lock_camera
	if _cam_lock is CineBinding:
		target = node_of_binding(_cam_lock) as Node3D
		if target != null and _has_rig(_cam_lock):
			# A rigged camera: the node keeps its keys, the view follows the rig result.
			target = preview.rig_view_camera()
			_update_rig_view(preview.context())
	if target == null:
		warn("Camera lock: the camera is not in the preview")
		_cam_lock = null
		_apply_camera_lock()
		return
	_lock.lock_camera = target
	_lock.set_lock(ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA)
	_toolbar.show_lock(ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA)
	log_line("Camera lock: %s" % (target.name if _cam_lock is CineBinding else "Camera Cut"))


func open_context_menu(h: Dictionary, pos: Vector2) -> void:
	_menu_reset(_menu)
	var t := picked_time if picked_time >= 0.0 else timeline.snap_time(h.t)
	var at := _at_text(t)
	match h.kind:
		"key":
			var ks := sel.keys.duplicate()
			# As UE: Properties first (the keys' fields in the inspector).
			_menu_add(_menu, "Properties", func():
				proxy.setup(cmd, sel)
				if not proxy.is_empty():
					EditorInterface.inspect_object(proxy, "", true), false, "Tools")
			var im := _menu_sub(_menu, "Interpolation", "InterpCubic")
			var cubic := CineChannel.Interp.CUBIC
			_menu_add(im, "Cubic (auto)", func(): cmd.set_interp(ks, cubic, "", CineChannel.TangentMode.AUTO), false, "InterpCubic", KEY_1)
			_menu_add(im, "Cubic (user)", func(): cmd.set_interp(ks, cubic, "", CineChannel.TangentMode.USER), false, "InterpCubic", KEY_2)
			_menu_add(im, "Cubic (break)", func(): cmd.set_interp(ks, cubic, "", CineChannel.TangentMode.BREAK), false, "InterpCubic", KEY_3)
			_menu_add(im, "Linear", func(): cmd.set_interp(ks, CineChannel.Interp.LINEAR), false, "InterpLinear", KEY_4)
			_menu_add(im, "Constant", func(): cmd.set_interp(ks, CineChannel.Interp.CONSTANT), false, "TrackDiscrete", KEY_5)
			var em := _menu_sub(im, "Ease (6)", "Curve")
			var eases := Array(CineRegistry.ease_names())
			eases.sort()
			for e in eases:
				var en: String = e
				_menu_add(em, en, func(): cmd.set_interp(ks, CineChannel.Interp.EASE, en), false, "Curve")
			_menu.add_separator()
			_menu_add(_menu, "Cut", _cut, false, "ActionCut", KEY_MASK_CTRL | KEY_X)
			_menu_add(_menu, "Copy", _copy, false, "ActionCopy", KEY_MASK_CTRL | KEY_C)
			_menu_add(_menu, "Paste at %s" % at, func(): _paste(t), sel.clipboard.is_empty(), "ActionPaste")
			_menu_add(_menu, "Duplicate", func():
				# A copy one frame after the earliest selected key.
				_copy()
				_paste(_first_key_time() + 1.0 / sequence.fps), false, "Duplicate")
			_menu.add_separator()
			_menu_add(_menu, "Set Key Time...", _ask_key_time, false, "Time")
			_menu_add(_menu, "Move to the Playhead", func():
				sel.set_keys(cmd.set_keys_time(ks, time))
				selection_changed(), false, "ArrowRight")
			_menu_add(_menu, "Scale Key Times...", ask_scale_keys, ks.size() < 2, "DistractionFree")
			_menu_add(_menu, "Snap to Frame", func():
				sel.set_keys(cmd.snap_keys_to_frames(ks, sequence.fps))
				selection_changed(), false, "Snap")
			_menu.add_separator()
			_menu_add(_menu, "Delete", delete_selected, false, "Remove", KEY_DELETE)
		"section", "edge", "ease":
			var s: CineSection = h.section
			var tr: CineTrack = rows.rows[h.row].track
			_add_track_item(tr, t, s.row)
			if tr is CineCameraCutTrack:
				_fill_cut_camera_menu(_menu_sub(_menu, "Camera", "Camera3D"), tr, s, t)
				_menu.set_item_disabled(_menu.item_count - 1, cmd.frozen(tr))
			if not tr is CineCameraCutTrack:
				_menu_add(_menu, "Add Section at %s (new row)" % at, func(): add_section_at(tr, t, s.row + 1), cmd.frozen(tr), "Add")
			_menu_add(_menu, "Condition...", func():
				ask_condition("Section Condition", s.condition, func(c): cmd.set_condition(s, c)), cmd.frozen(tr), "Script")
			if tr is CineSubTrack:
				_menu_add(_menu, "Enter Subsequence", func(): enter_sub(s), CineSubTrack.sequence_of(s) == null, "Forward")
				_menu_add(_menu, "Set Sequence...", func(): _pick_sub_sequence(s), cmd.frozen(tr), "Load")
				_menu_add(_menu, "Fit to the Child", func(): cmd.fit_sub_to_child(s),
						cmd.frozen(tr) or CineSubTrack.sequence_of(s) == null or s.rate <= 1e-9, "ExpandTree")
			if tr is CineShotTrack:
				var takes: Array = s.params.get("takes", [])
				_menu_add(_menu, "New Take", func():
					var nt := cmd.new_take(s)
					if nt == null:
						warn("New take: the shot's sequence needs its own file")
					else:
						log_line("New take: %s" % nt.resource_path), cmd.frozen(tr), "Duplicate")
				if takes.size() > 1:
					var tm := _menu_sub(_menu, "Switch Take", "Reload")
					for i in takes.size():
						var tk: CineSequence = takes[i]
						var label := "t%02d  %s" % [i + 1, _seq_name(tk)]
						_menu_check(tm, label, i == int(s.params.get("take_index", 0)), func(): cmd.switch_take(s, i))
					var dm := _menu_sub(_menu, "Delete Take", "Remove")
					for i in takes.size():
						_menu_add(dm, "t%02d  %s" % [i + 1, _seq_name(takes[i])], func(): cmd.delete_take(s, i), cmd.frozen(tr))
			if tr is CineCameraCutTrack:
				_menu_add(_menu, "Refresh thumbnails", func(): thumbs.invalidate(true), false, "Reload")
				# Off by default: with it on, the top corners of the cut set its blend.
				var blending := Commands.cut_blending(s)
				_menu_check(_menu, "Blending (drag the top corners)", blending, func():
					cmd.set_cut_blending(s, not blending), "Blend")
			if not s.items.is_empty() and tr.handler() != null and not tr.handler().to_clips(tr, s).is_empty():
				_menu_add(_menu, "Convert keys to clips", func():
					cmd.convert_to_clips(tr, s)
					sel.clear(), cmd.frozen(tr), "Animation")
			var under := t > s.start + 1e-4 and t < s.end - 1e-4
			_menu_add(_menu, "Split at %s" % at, func(): cmd.split_section(s, t), cmd.frozen(tr) or not under, "Split")
			_menu_add(_menu, "Trim Start to %s" % at, func(): cmd.trim_section(s, -1, t, ripple), cmd.frozen(tr) or not under, "PageFirst")
			_menu_add(_menu, "Trim End to %s" % at, func(): cmd.trim_section(s, 1, t, ripple), cmd.frozen(tr) or not under, "PageLast")
			var secs: Array = sel.sections.duplicate() if sel.sections.has(s) else [s]
			_menu_add(_menu, "Align Start to %s" % at, func(): cmd.align_sections(secs, t, -1), false, "ArrowLeft")
			_menu_add(_menu, "Align End to %s" % at, func(): cmd.align_sections(secs, t, 1), false, "ArrowRight")
			_menu_check(_menu, "Hold until done", s.hold_until_done, func():
				cmd.set_props(s, {"hold_until_done": not s.hold_until_done}, "Hold until done"), "Pause")
			_menu_add(_menu, "Edit in the inspector", func():
				sel.select_section(s)
				selection_changed(), false, "Edit")
			_menu.add_separator()
			_menu_add(_menu, "Delete section", func():
				sel.select_section(s)
				delete_selected(), false, "Remove")
		"marker":
			var mk: CineMarker = h.marker
			_menu_add(_menu, "Rename", func(): _ask_rename(mk, String(mk.name)), false, "Rename")
			var km := _menu_sub(_menu, "Kind", _marker_icon())
			_menu_add(km, "Label", func(): cmd.set_props(mk, {"kind": CineMarker.Kind.LABEL}, "Marker kind"), false, "Label")
			_menu_add(km, "Gate", func(): cmd.set_props(mk, {"kind": CineMarker.Kind.GATE}, "Marker kind"), false, "Breakpoint")
			_menu_add(km, "Loop gate", func(): cmd.set_props(mk, {"kind": CineMarker.Kind.LOOP_GATE}, "Marker kind"), false, "Loop")
			var cm := _menu_sub(_menu, "Color", "ColorPick")
			for c in MARKER_COLORS:
				_menu_add(cm, c[0], func(): cmd.set_props(mk, {"color": c[1]}, "Marker color"), false, _swatch(c[1]))
			var gm := _menu_sub(_menu, "Group", "Folder")
			for g in sequence.marker_group_names():
				_menu_check(gm, "(Default)" if g == &"" else String(g), mk.group == g, func(): cmd.set_marker_group([mk], g))
			gm.add_separator()
			_menu_add(gm, "New Group", func(): _toolbar.open_markers(cmd.add_marker_group("Group", [mk])), false, "FolderCreate")
			_menu_add(_menu, "Edit in the inspector", func(): edit_marker(mk), false, "Edit")
			_menu.add_separator()
			_menu_add(_menu, "Delete marker", func():
				sel.select_marker(mk)
				delete_selected(), false, "Remove")
		"markers":
			_add_marker_items(t)
		"ruler":
			_add_marker_items(t)
			_menu.add_separator()
			_menu_add(_menu, "Set playback range start here", func(): set_range_start(t), false, "PageFirst")
			_menu_add(_menu, "Set playback range end here", func(): set_range_end(t), false, "PageLast")
			_menu_add(_menu, "Clear playback range", func(): set_play_range(-1.0, -1.0), false, "Clear")
			_menu.add_separator()
			var has_sel := TimelineView.selection_bounds(sequence).y >= 0.0
			_menu_add(_menu, "Set selection range start here", func(): set_selection_start(t), false, "ArrowLeft", KEY_I)
			_menu_add(_menu, "Set selection range end here", func(): set_selection_end(t), false, "ArrowRight", KEY_O)
			_menu_add(_menu, "Select keys in the selection range", func(): select_keys_in_selection(), not has_sel, "ToolSelect")
			_menu_check(_menu, "Loop the selection range", loop_selection, func(): set_loop_selection(not loop_selection), "Loop")
			_menu_add(_menu, "Clear selection range", func(): set_selection_range(-1.0, -1.0), not has_sel, "Clear")
			_menu.add_separator()
			_menu_add(_menu, "Set sequence length here", func(): cmd.set_props(sequence, {"length": maxf(t, 0.1)}, "Sequence length"), false, "Time")
			_menu_add(_menu, "Insert Time here...", func(): ask_insert_time(t), false, "Add")
			var sb := TimelineView.selection_bounds(sequence)
			_menu_add(_menu, "Delete the Selection Range's Time", func(): cmd.delete_time(sb.x, sb.y), not has_sel, "Remove")
		"lane":
			var r: Dictionary = rows.rows[h.row] if h.row >= 0 else {}
			var tr: CineTrack = r.get("track")
			if tr != null:
				var lane: int = maxi(r.lane, 0)
				_add_track_item(tr, t, lane)
				if tr is CineCameraCutTrack:
					_fill_cut_camera_menu(_menu_sub(_menu, "Add Cut to Camera", "Camera3D"), tr, null, t)
					_menu.set_item_disabled(_menu.item_count - 1, cmd.frozen(tr))
				else:
					_menu_add(_menu, "Add Section at %s" % at, func(): add_section_at(tr, t, lane), cmd.frozen(tr), "Add")
			_menu_add(_menu, "Paste at %s" % at, func(): _paste(t), sel.clipboard.is_empty(), "ActionPaste")
		_:
			return
	_popup(pos)


## The frame a click in the timeline picked (either button), apart from the playhead: a white line, and
## its number in the outliner's header. The context menu acts on it, shortcuts act at the playhead.
## < 0: none.
var picked_time := -1.0


func pick_time(t: float) -> void:
	var to := -1.0
	if sequence != null and t >= 0.0:
		var fps := float(sequence.fps)
		to = clampf(roundf(t * fps) / fps, 0.0, sequence.length)
	if to == picked_time:
		return
	picked_time = to
	_transport.update_picked(to, sequence, show_frames)
	_curve_win.transport.update_picked(to, sequence, show_frames)
	timeline.queue_redraw()
	_curve_win.timeline.queue_redraw()


func _marker_icon() -> Texture2D:
	return Toolbar.marker_icon(get_theme_color(&"font_color", &"Label"), EditorInterface.get_editor_scale())


func _add_marker_items(t: float) -> void:
	_menu_add(_menu, "Add Marker at %s" % _at_text(t), func(): cmd.add_marker(t), false, _marker_icon())
	_menu_add(_menu, "Add Gate at %s" % _at_text(t), func():
		cmd.add_marker(t, CineMarker.Kind.GATE, cmd.unique_marker_name("gate")), false, "Breakpoint")


## "Frame 255" ("8.50 s" while seconds are shown).
func _at_text(t: float) -> String:
	return "Frame %s" % time_text(t) if show_frames else "%s s" % time_text(t)


## "Add <track> at Frame N", with the icon of the track's node (a master track: its own).
func _add_track_item(tr: CineTrack, t: float, row: int) -> void:
	var b := cmd.binding_of_track(tr)
	var icon: Texture2D = class_icon(node_of_binding(b)) if b != null else row_icon({"kind": "track", "track": tr})
	_menu_add(_menu, "Add %s at %s" % [track_title(tr), _at_text(t)], _key_track_at.bind(tr, t, row), cmd.frozen(tr),
			icon if icon != null else _theme_icon("Key"))


## Sequence time of the earliest selected key (INF with none).
func _first_key_time() -> float:
	var first := INF
	for k in sel.keys:
		first = minf(first, KeyOps.to_seq(k.section, float(k.t)))
	return first


## "Set Key Time...": asks a time for the earliest selected key (the others keep their distance).
func _ask_key_time() -> void:
	if sel.keys.is_empty():
		return
	_time_dlg_edit.text = Transport.format_time(_first_key_time(), sequence.fps, show_frames)
	_time_dlg.dialog_text = "Time of the first selected key (%s):" % ("frames" if show_frames else "seconds")
	_time_dlg.popup_centered()
	_time_dlg_edit.grab_focus()
	_time_dlg_edit.select_all()


## A middle click on a lane or a section (timeline hit): keys its track at the mouse.
func key_here(h: Dictionary) -> void:
	var r: Dictionary = rows.rows[h.row] if h.row >= 0 else {}
	var tr: CineTrack = r.get("track")
	if tr == null:
		return
	if cmd.frozen(tr):
		warn("The track is locked")
		return
	var s: CineSection = h.get("section")
	_key_track_at(tr, timeline.snap_time(h.t), s.row if s != null else maxi(r.lane, 0))


## Keys a track at t (t < 0: at the playhead). row: the section row for a new section.
## The playhead comes back to where it was.
func _key_track_at(tr: CineTrack, t: float, row := 0) -> void:
	var back := time
	if t >= 0.0:
		scrub(t)
	sel.track = tr
	key_selected_track(row)
	if t >= 0.0:
		scrub(back)


## I / O: the selection range (UX review E1) starts / ends at t, the other end as for the playback
## range ([ / ]). One undo step each.
func set_selection_start(t: float) -> void:
	var sr := TimelineView.selection_bounds(sequence)
	set_selection_range(t, sr.y if sr.y > t else sequence.length)


func set_selection_end(t: float) -> void:
	var sr := TimelineView.selection_bounds(sequence)
	set_selection_range(sr.x if sr.x < t and sr.y >= 0.0 else 0.0, t)


## Sets the selection range (one undo step), clamped into the sequence and one frame long at least;
## b < 0 clears it.
func set_selection_range(a: float, b: float) -> void:
	if sequence == null:
		return
	var v := Vector2(-1, -1)
	if b >= 0.0:
		var frame := 1.0 / float(maxi(sequence.fps, 1))
		a = clampf(a, 0.0, maxf(sequence.length - frame, 0.0))
		v = Vector2(a, clampf(b, minf(a + frame, sequence.length), sequence.length))
	if v != sequence.selection_range:
		cmd.set_props(sequence, {"selection_range": v}, "Selection range")
	_apply_range()
	timeline.queue_redraw()


## Selects every key of the shown rows inside the selection range (the ruler menu).
func select_keys_in_selection() -> void:
	var sr := TimelineView.selection_bounds(sequence)
	if sr.y < sr.x:
		return
	sel.set_keys(timeline.keys_in_time(sr.x, sr.y))
	selection_changed()
	timeline.queue_redraw()


## Sets the playback range (one undo step), clamped into the sequence; covering the whole sequence
## stores "no range" (TimelineView.range_value).
## b < 0 clears it.
func set_play_range(a: float, b: float) -> void:
	if sequence == null:
		return
	var v := TimelineView.range_value(a, b, sequence) if b >= 0.0 else Vector2(-1, -1)
	if v != sequence.play_range:
		cmd.set_props(sequence, {"play_range": v}, "Playback range")
	_apply_range()


func _add_child_bindings(parent: CineBinding) -> void:
	var pnode := preview.node_of(parent.id)
	if pnode == null:
		return
	for n in EditorInterface.get_selection().get_selected_nodes():
		if n != pnode and pnode.is_ancestor_of(n):
			_add_child_binding(parent, pnode, n)


## Binding row menu "Bake Animation" (RUNTIME 3.8): the animations of the AnimationPlayers at and under
## the bound node (an imported FBX / glTF scene's), baked to keys from the playhead; "Reduce Keys"
## (kept for the session) fits few keys, off keys every frame.
func _fill_bake_menu(m: PopupMenu, b: CineBinding) -> void:
	var node := preview.node_of(b.id)
	if node == null:
		return
	var players: Array = node.find_children("*", "AnimationPlayer", true, false)
	if node is AnimationPlayer:
		players.push_front(node)
	var items: Array = []
	for ap: AnimationPlayer in players:
		for an in ap.get_animation_list():
			if an != "RESET":
				items.append([ap, an])
	if items.is_empty():
		return
	var sub := _menu_sub(m, "Bake Animation", "Bake")
	_menu_check(sub, "Reduce Keys", bake_reduce, func(): bake_reduce = not bake_reduce)
	sub.add_separator()
	for e in items:
		var ap: AnimationPlayer = e[0]
		var an: StringName = e[1]
		var label := String(an) if players.size() == 1 else "%s: %s" % [ap.name, an]
		_menu_add(sub, label, func(): bake_animation(b, node, ap, an), cmd.binding_frozen(b))


var bake_reduce := true


func bake_animation(b: CineBinding, node: Node, ap: AnimationPlayer, anim_name: StringName) -> void:
	var root := ap.get_node_or_null(ap.root_node)
	var anim := ap.get_animation(anim_name)
	var r := cmd.bake_animation(b, node, root, anim, time, 0.001 if bake_reduce else 0.0)
	rebuild_rows()
	log_line("Bake animation '%s': %d tracks, %d new bindings%s" % [anim_name, r.tracks.size(), r.bindings.size(),
			"" if r.skipped.is_empty() else ", %d skipped" % r.skipped.size()])
	for why in r.skipped:
		print("Sequencer: bake skipped %s" % why)
	if not r.tracks.is_empty():
		log_line("Baked from the playhead. An AnimationPlayer that autoplays would play over the keys in the game")


## A binding of a node below the node of `parent`, looked up from that node.
func _add_child_binding(parent: CineBinding, pnode: Node, n: Node) -> void:
	if not is_instance_valid(pnode) or not is_instance_valid(n) or binding_for_node(n) != null:
		return
	var b := CineBinding.make(cmd.unique_binding_id(n.name), CineBinding.Kind.POSSESS)
	b.name = n.name
	b.lookup = {"path": String(pnode.get_path_to(n))}
	select_binding(cmd.add_binding(b, parent))


static func track_title(tr: CineTrack) -> String:
	return Outliner.track_label(tr)


# --- dialogs ----------------------------------------------------------------------------------------

func _build_dialogs() -> void:
	_rename_dlg = ConfirmationDialog.new()
	_rename_dlg.title = "Rename"
	_rename_edit = LineEdit.new()
	_rename_edit.custom_minimum_size.x = 260
	_rename_dlg.add_child(_rename_edit)
	_rename_dlg.register_text_enter(_rename_edit)
	_rename_dlg.confirmed.connect(func():
		if _rename_target != null and _rename_edit.text.strip_edges() != "":
			_apply_rename(_rename_target, _rename_edit.text.strip_edges()))
	add_child(_rename_dlg)

	_prop_dlg = ConfirmationDialog.new()
	_prop_dlg.title = "Add property track"
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(320, 360)
	_prop_filter = LineEdit.new()
	_prop_filter.placeholder_text = "Filter, or type a path (position:x)"
	_prop_filter.text_changed.connect(func(_t): _fill_props())
	vb.add_child(_prop_filter)
	_prop_list = ItemList.new()
	_prop_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_prop_list.item_activated.connect(func(_i):
		_prop_dlg.hide()
		_add_property_track())
	vb.add_child(_prop_list)
	_prop_dlg.add_child(vb)
	_prop_dlg.register_text_enter(_prop_filter)
	_prop_dlg.confirmed.connect(_add_property_track)
	add_child(_prop_dlg)

	_file_dlg = EditorFileDialog.new()
	_file_dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dlg.add_filter("*.tscn, *.scn", "Scenes")
	_file_dlg.file_selected.connect(func(path):
		var scene := load(path) as PackedScene
		if scene != null:
			select_binding(cmd.add_spawn(scene, path.get_file().get_basename())))
	add_child(_file_dlg)

	_scene_dlg = ConfirmationDialog.new()
	_scene_dlg.title = "Change the sequence's scene"
	_scene_dlg.ok_button_text = "Change"
	_scene_dlg.add_button("Open only", true, "open_only")
	_scene_dlg.confirmed.connect(func(): _change_sequence_scene(_pending_scene))
	_scene_dlg.custom_action.connect(func(_a):
		_scene_dlg.hide()
		_open_scene(_pending_scene))
	add_child(_scene_dlg)

	_seq_dlg = ConfirmationDialog.new()
	_seq_dlg.title = "Open the sequence's scene"
	_seq_dlg.ok_button_text = "Open scene"
	_seq_dlg.add_button("Keep scene", true, "keep")
	_seq_dlg.confirmed.connect(func(): open_recent(_pending_seq, _pending_seq_scene))
	_seq_dlg.custom_action.connect(func(_a):
		_seq_dlg.hide()
		open_recent(_pending_seq, ""))
	add_child(_seq_dlg)

	_scene_file_dlg = EditorFileDialog.new()
	_scene_file_dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_scene_file_dlg.add_filter("*.tscn, *.scn", "Scenes")
	_scene_file_dlg.file_selected.connect(pick_scene)
	add_child(_scene_file_dlg)

	_seq_file_dlg = EditorFileDialog.new()
	_seq_file_dlg.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_seq_file_dlg.add_filter(SequenceFiles.FILTER, "Sequences")
	_seq_file_dlg.file_selected.connect(pick_sequence)
	add_child(_seq_file_dlg)

	_seq_picker = SequencePicker.new()
	_seq_picker.picked.connect(pick_sequence)
	add_child(_seq_picker)

	_new_seq_dlg = EditorFileDialog.new()
	_new_seq_dlg.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	_new_seq_dlg.title = "New Sequence"
	_new_seq_dlg.add_filter(SequenceFiles.FILTER, "Sequences")
	_new_seq_dlg.file_selected.connect(create_sequence)
	add_child(_new_seq_dlg)

	_copy_seq_dlg = EditorFileDialog.new()
	_copy_seq_dlg.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	_copy_seq_dlg.title = "Save a Copy of the Sequence"
	_copy_seq_dlg.add_filter(SequenceFiles.FILTER, "Sequences")
	_copy_seq_dlg.file_selected.connect(save_sequence_copy)
	add_child(_copy_seq_dlg)

	_time_dlg = ConfirmationDialog.new()
	_time_dlg.title = "Set Key Time"
	_time_dlg_edit = LineEdit.new()
	_time_dlg_edit.custom_minimum_size.x = 160
	_time_dlg.add_child(_time_dlg_edit)
	_time_dlg.register_text_enter(_time_dlg_edit)
	_time_dlg.confirmed.connect(func():
		var v := Transport.parse_time(_time_dlg_edit.text, sequence.fps, show_frames) if sequence != null else NAN
		if not is_nan(v) and not sel.keys.is_empty():
			sel.set_keys(cmd.set_keys_time(sel.keys, v))
			selection_changed())
	add_child(_time_dlg)

	_cond_dlg = ConfirmationDialog.new()
	var cbox := VBoxContainer.new()
	var chelp := Label.new()
	chelp.text = "Flags, all must hold (\"!\" inverts): a, !b\nEmpty: always plays."
	cbox.add_child(chelp)
	_cond_edit = LineEdit.new()
	_cond_edit.custom_minimum_size.x = 260
	cbox.add_child(_cond_edit)
	_cond_every = CheckBox.new()
	_cond_every.text = "Check every frame (else once when playback starts)"
	cbox.add_child(_cond_every)
	_cond_dlg.add_child(cbox)
	_cond_dlg.register_text_enter(_cond_edit)
	_cond_dlg.confirmed.connect(func():
		if _cond_ok.is_valid():
			_cond_ok.call(CineCondition.make(_cond_edit.text, _cond_every.button_pressed)))
	add_child(_cond_dlg)

	_num_dlg = ConfirmationDialog.new()
	_num_dlg_edit = LineEdit.new()
	_num_dlg_edit.custom_minimum_size.x = 160
	_num_dlg.add_child(_num_dlg_edit)
	_num_dlg.register_text_enter(_num_dlg_edit)
	_num_dlg.confirmed.connect(func():
		if _num_dlg_ok.is_valid():
			_num_dlg_ok.call(_num_dlg_edit.text))
	add_child(_num_dlg)

	_reload_dlg = ConfirmationDialog.new()
	_reload_dlg.title = "Sequence changed on disk"
	_reload_dlg.ok_button_text = "Reload"
	_reload_dlg.confirmed.connect(_reload_from_disk)
	_reload_dlg.canceled.connect(func():
		if sequence != null and sequence.resource_path != "":
			_mtime[sequence.resource_path] = FileAccess.get_modified_time(sequence.resource_path))
	add_child(_reload_dlg)


## Renames a binding / track / folder row in place, in the outliner (double click, the row menu).
func rename_row(i: int) -> void:
	var r: Dictionary = rows.rows[i]
	if Outliner.can_rename(r):
		outliner.edit_name(i)


## Renames the row of a track (from a channel / group row).
func _rename_track(tr: CineTrack) -> void:
	var i := rows.index_of_track(tr)
	if i >= 0:
		outliner.edit_name(i)
	else:
		_ask_rename(tr, track_title(tr))


## Called by the outliner's in-place rename.
func apply_rename(target: Resource, new_name: String) -> void:
	_apply_rename(target, new_name)


## A binding of a scene node: the node itself is renamed (an undo step of the scene), the outliner
## shows its name and _sync_scene_nodes() rewrites the lookup. A binding without one (a spawnable,
## a stand-in, not resolved): the stored name, kept a valid node name; the preview's node follows
## (_sync_preview_names()). A track: its display name.
func _apply_rename(target: Resource, new_name: String) -> void:
	if target is CineBinding:
		new_name = new_name.validate_node_name()
		if new_name == "":
			return
	var n: Node = node_of_binding(target, true) if target is CineBinding else null
	if n == null:
		if target is CineBinding and new_name == target.name:
			return
		cmd.rename(target, new_name)
		if target is CineBinding and preview.is_ready():
			_sync_preview_names()
			_refresh_view()
		return
	if new_name == String(n.name):
		return
	var ur := plugin.get_undo_redo()
	ur.create_action("Rename node '%s'" % n.name, UndoRedo.MERGE_DISABLE, n)
	ur.add_do_property(n, "name", new_name)
	ur.add_undo_property(n, "name", n.name)
	ur.commit_action()


func _ask_rename(target: Resource, current: String) -> void:
	_rename_target = target
	_rename_edit.text = current
	_rename_dlg.popup_centered()
	_rename_edit.select_all()
	_rename_edit.grab_focus()


func _ask_property(binding: CineBinding) -> void:
	_prop_binding = binding
	_prop_filter.text = ""
	_fill_props()
	_prop_dlg.popup_centered()
	_prop_filter.grab_focus()


func _prop_target() -> Object:
	if _prop_binding == null:
		return null
	return _target_of(_prop_binding)


func _fill_props() -> void:
	_prop_list.clear()
	var target := _prop_target()
	if target == null:
		return
	var f := _prop_filter.text.strip_edges().to_lower()
	var names: Array = []
	for p in target.get_property_list():
		if not (int(p.usage) & PROPERTY_USAGE_EDITOR) or not InspectorKeys.ANIMATABLE.has(int(p.type)):
			continue
		var n: String = p.name
		if n.begins_with("metadata/") or (f != "" and not n.to_lower().contains(f)):
			continue
		names.append(n)
	names.sort()
	for n in names:
		_prop_list.add_item(n)


func _add_property_track() -> void:
	var target := _prop_target()
	if target == null:
		return
	var path := ""
	var picked := _prop_list.get_selected_items()
	if not picked.is_empty():
		path = _prop_list.get_item_text(picked[0])
	else:
		path = _prop_filter.text.strip_edges()
	if path == "":
		return
	_add_property_track_for(_prop_binding, path)


## A Property track on a property path of the node the binding resolved to.
func _add_property_track_for(binding: CineBinding, path: String) -> void:
	var target := _target_of(binding)
	if target == null:
		return
	var v: Variant = target.get_indexed(NodePath(path))
	if v == null:
		warn("'%s' is not a property of %s" % [path, binding.id])
		return
	var type := typeof(v)
	if type == TYPE_STRING_NAME:
		type = TYPE_STRING
	add_track(binding, "Property", {"property": path, "value_type": type})


# --- viewport ------------------------------------------------------------------------------------------

func set_pilot(on: bool) -> void:
	if on and sequence == null:
		_toolbar.pilot_btn.set_pressed_no_signal(false)
		return
	var target: Node3D = null
	var skipped := ""
	# Lock + Pilot: fly the camera the view looks through (UE): the locked camera binding, else
	# the camera cut to now.
	if _lock.lock_mode != ViewportLock.LockMode.OFF and preview.is_ready() and preview.player.is_active():
		var lctx := preview.context()
		if _cam_lock is CineBinding:
			target = lctx.target(_cam_lock.id) as Node3D
		elif lctx.camera_binding != &"":
			target = lctx.target(lctx.camera_binding) as Node3D
	for n in EditorInterface.get_selection().get_selected_nodes():
		if target != null:
			break
		if ViewportLock.is_pilot_target(n):
			target = n
			break
		if n is Node3D and skipped == "":
			skipped = n.name
	if target == null and preview.is_ready() and preview.player.is_active():
		var ctx := preview.context()
		var cam_id := ctx.camera_binding
		if cam_id != &"":
			target = ctx.target(cam_id) as Node3D
		if target == null:
			for b in sequence.all_bindings():
				var n: Node = ctx.target(b.id)
				if n is CineCamera:
					target = n
					break
	if on and target == null and skipped != "":
		warn("Pilot moves cameras only (%s is not a camera)" % skipped)
	if on and target != null and sequence != null:
		for b in sequence.all_bindings():
			if node_of_binding(b) == target and _has_rig(b):
				warn("Pilot: a rig drives %s; Pilot moves its own keys, the rig result does not follow" % target.name)
				break
	_lock.pilot_target = target
	_lock.set_pilot(on)
	_toolbar.pilot_btn.set_pressed_no_signal(_lock.is_piloting())


func set_lock(mode: int) -> void:
	if ghost_lock:
		# The toolbar Lock takes the view back from the reference camera.
		ghost_lock = false
		ghosts.set_wire_visible(true)
	if sequence == null and mode != ViewportLock.LockMode.OFF:
		_toolbar.show_lock(ViewportLock.LockMode.OFF)
		return
	if mode != ViewportLock.LockMode.OFF:
		_last_lock = mode
	# The toolbar Lock always shows the cut result: the outliner lock follows it (Camera Cut row).
	_cam_lock = null
	if sequence != null and mode != ViewportLock.LockMode.OFF:
		for t in sequence.master_tracks:
			if t is CineCameraCutTrack:
				_cam_lock = t
	_lock.lock_camera = preview.lock_camera
	_lock.set_lock(mode)
	outliner.queue_redraw()


func toggle_lock() -> void:
	if sequence == null:
		return
	var m := ViewportLock.LockMode.OFF if _lock.lock_mode != ViewportLock.LockMode.OFF else _last_lock
	_toolbar.show_lock(m)
	set_lock(m)


## While the view is locked (and not piloting) a left click does not pick: the view shows the cut
## camera, not the editor camera the picking would use (DESIGN_EDITOR 9.2).
func forward_3d_gui_input(_camera: Camera3D, event: InputEvent) -> int:
	if bool(view_opts.get("trail", false)) and _trail_input(_camera, event):
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _lock != null and _lock.lock_mode != ViewportLock.LockMode.OFF and not _lock.is_piloting() \
			and event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Guides over the locked 3D view (View menu).
func draw_over_viewport(overlay: Control) -> void:
	if not _trail.is_empty():
		for i in 4:
			var vp := EditorInterface.get_editor_viewport_3d(i)
			if vp != null and vp.get_parent() != null and vp.get_parent().get_parent() != null \
					and vp.get_parent().get_parent().is_ancestor_of(overlay):
				_trail.draw(overlay, vp.get_camera_3d(), _view_scale(vp))
				break
	if _lock == null or _lock.lock_mode == ViewportLock.LockMode.OFF:
		return
	if not _overlay_matches(overlay):
		return
	Overlay.draw(overlay, view_opts)


## True when the overlay belongs to the 3D view the lock uses (each view has its own overlay; the
## SubViewport's container's parent, the 3D view, holds both).
func _overlay_matches(overlay: Control) -> bool:
	var vp := _lock.editor_viewport()
	var n: Node = vp
	for _i in 3:
		if n == null:
			return false
		if n.is_ancestor_of(overlay):
			return true
		n = n.get_parent()
	return false


func _load_view() -> void:
	var d: Variant = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, META_VIEW, {})
	if d is Dictionary:
		view_opts.merge(d, true)
	_lock.viewport_index = int(view_opts.viewport)


func set_view_opt(key: String, value: Variant) -> void:
	view_opts[key] = value
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, META_VIEW, view_opts.duplicate())
	match key:
		"thumbs":
			timeline.queue_redraw()
		"trail":
			_trail_dirty = true
			_trail_wait = 0.0
		"shake":
			if preview.is_ready():
				preview.player.editor_shake = bool(value)
				preview.refresh()
		"viewport":
			var mode := _lock.lock_mode
			var piloting := _lock.is_piloting()
			_lock.set_pilot(false)
			_lock.set_lock(ViewportLock.LockMode.OFF)
			_lock.viewport_index = int(value)
			_lock.set_lock(mode)
			if piloting:
				set_pilot(true)
	_update_view_extras(true)


## Redraws the guides when the lock changes, and shows the preview window while locked when the
## locked 3D view is not on screen (another main screen) or View > Preview Window is on.
func _update_view_extras(force := false) -> void:
	var mode := int(_lock.lock_mode)
	if force or mode != _overlay_lock:
		_overlay_lock = mode
		if plugin != null:
			plugin.update_overlays()
	var locked := mode != ViewportLock.LockMode.OFF
	var vp := _lock.editor_viewport() if locked else null
	var container := vp.get_parent() as Control if vp != null else null
	var view_shown := container != null and container.is_visible_in_tree()
	var want := locked and preview.is_ready() and (bool(view_opts.window) or not view_shown)
	if want and (_preview_win == null or not is_instance_valid(_preview_win)):
		_preview_win = PreviewWindow.new()
		EditorInterface.get_base_control().add_child(_preview_win)
		_preview_win.attach_world()
		_preview_win.hide()
	if _preview_win == null or not is_instance_valid(_preview_win):
		return
	_preview_win.source = _lock.lock_camera
	_preview_win.guides = view_opts
	if want and not _preview_win.visible:
		_preview_win.attach_world()
		_preview_win.popup_centered()
	elif not want and _preview_win.visible:
		_preview_win.hide()


## Toolbar "float" button (Godot 4.5): the plugin moves the panel to its own window or back.
func set_floating(on: bool) -> void:
	plugin.set_floating(on)


## Called by the plugin after the panel moved, so the button shows where it is.
func floating_changed(on: bool) -> void:
	if _toolbar != null and _toolbar.float_btn != null:
		_toolbar.float_btn.set_pressed_no_signal(on)


func inspect_sequence() -> void:
	if sequence != null:
		EditorInterface.inspect_object(sequence, "", true)


## Stage 0 spike tools (DESIGN_EDITOR 7, 8).
func spike(id: int) -> void:
	match id:
		0:
			var ctx := preview.context()
			if ctx == null:
				log_line("No preview session")
				return
			for bid in ctx.spawned:
				var n: Variant = ctx.spawned[bid]
				if is_instance_valid(n) and n.is_inside_tree():
					EditorInterface.edit_node(n)
					log_line("Selected spawned '%s'. Is a gizmo shown, can it be moved?" % bid)
					return
			log_line("Nothing spawned in this preview")
		1:
			if sequence == null:
				return
			var ur := plugin.get_undo_redo()
			var scene_hist := ur.get_object_history_id(EditorInterface.get_edited_scene_root())
			var seq_hist := ur.get_object_history_id(sequence)
			cmd.set_props(sequence, {"length": sequence.length + 1.0}, "Cine: length +1 s (undo test)")
			log_line("history id: scene=%d sequence=%d. Length +1 s: press Ctrl+Z in the 3D view, then in this panel" % [scene_hist, seq_hist])
		2:
			restore_preview()
		3:
			after_save()


# --- save and disk ----------------------------------------------------------------------------------------

func before_save() -> void:
	restore_preview()
	preview.set_scene_owned(false)
	_eval_xf.clear()


func restore_preview() -> void:
	preview.restore()


func after_save() -> void:
	preview.set_scene_owned(true)
	preview.reapply()


func save_sequences() -> void:
	for seq in cmd.dirty.keys():
		if not is_instance_valid(seq):
			continue
		if seq.resource_path == "" or seq.resource_path.contains("::"):
			# A child embedded in another sequence's file: saving the root saves it.
			var root_seq := root_sequence()
			if root_seq != seq and root_seq != null and root_seq.resource_path != "" and not root_seq.resource_path.contains("::"):
				cmd.dirty.erase(seq)
				cmd.dirty[root_seq] = true
				seq = root_seq
			else:
				continue
		seq.authored = true
		var found := Validator.check(seq)
		if Validator.count(found, Validator.ERROR) > 0:
			warn("%s: %d errors in the sequence checks (Check button)" % [seq.resource_path.get_file(), Validator.count(found, Validator.ERROR)])
		var err := ResourceSaver.save(seq)
		if err == OK:
			_mtime[seq.resource_path] = FileAccess.get_modified_time(seq.resource_path)
			cmd.dirty.erase(seq)
		if err == OK:
			log_line("Saved %s" % seq.resource_path)
		else:
			warn("Could not save %s (%s)" % [seq.resource_path, error_string(err)], true)
	_update_crumb()


func unsaved_status() -> String:
	var names: PackedStringArray = []
	for seq in cmd.dirty:
		if is_instance_valid(seq):
			names.append(seq.resource_path.get_file())
	if names.is_empty():
		return ""
	return "Save changes to the sequence(s) %s before closing?" % ", ".join(names)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_check_disk()
	elif what == NOTIFICATION_THEME_CHANGED:
		_fit_footer.call_deferred()


func _on_filesystem_changed() -> void:
	_check_disk.call_deferred(true)


## Asks to reload a sequence changed outside the sequencer, only when it has unsaved changes. Without
## them it is reloaded at once: the editor reloads a changed .tres in place by itself, so there is
## nothing to choose. That waits for the editor's scan (scanned): on focus in the editor has not
## reloaded yet, and its reload would swap the tracks under the rows built here.
func _check_disk(scanned := false) -> void:
	if sequence == null or sequence.resource_path == "" or _reload_dlg.visible:
		return
	var path := sequence.resource_path
	if not FileAccess.file_exists(path):
		return
	var mt := FileAccess.get_modified_time(path)
	if _mtime.has(path) and mt > int(_mtime[path]):
		if not cmd.dirty.has(sequence):
			if scanned:
				_reload_from_disk()
			return
		_reload_dlg.dialog_text = "%s was changed outside the sequencer (a builder script, git).\nReload it? Unsaved changes and the sequencer undo steps of it are lost." % path.get_file()
		_reload_dlg.popup_centered()


func _reload_from_disk() -> void:
	if sequence == null:
		return
	var path := sequence.resource_path
	var seq := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as CineSequence
	if seq == null:
		# Half written or broken: what is open stays, asked again at the next change.
		_mtime[path] = FileAccess.get_modified_time(path)
		warn("Could not reload %s" % path.get_file(), true)
		return
	preview.close()
	_mtime[path] = FileAccess.get_modified_time(path)
	cmd.dirty.erase(sequence)
	var ur := plugin.get_undo_redo()
	var hist := ur.get_object_history_id(sequence)
	ur.get_history_undo_redo(hist).clear_history()
	var player := _scene_player
	sequence = null
	open_sequence(seq, player)
	log_line("Reloaded %s" % path.get_file())
