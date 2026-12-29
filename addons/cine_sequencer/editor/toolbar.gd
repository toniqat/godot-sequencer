@tool
extends HBoxContainer
## Sequencer toolbar (DESIGN_EDITOR 3), options only, in UE5 Sequencer order: Save, Sequence
## settings | Auto key | Snap toggle + snap options menu, the fps menu (frames / seconds and the
## frame rate) | Pilot, Lock | Stop at gates, the markers list, then the status line and the breadcrumb. The transport
## and the current time field are in the panel's footer and outliner header (transport.gd). With
## the project setting DEBUG_SETTING also the stage 0 lock candidates and spike tools. Buttons never
## take focus, so shortcuts keep going to the timeline.
## The buttons are flat icon buttons like the ones above the editor viewport, at the editor's own
## button height: the icons come from the editor theme ("EditorIcons") and the name is in the
## tooltip. Where the theme has no such icon (outside the editor) a button shows its text instead.
## The text controls (fps menu, breadcrumb, status) get lower style box margins so the bar is no
## higher than the icon buttons (_fit_height).
## The static helpers (make_button, make_toggle, apply_icons) are shared with transport.gd.
## Right end: the breadcrumb, two buttons "<scene icon> scene" > "<sequence icon> sequence *"
## (* = unsaved). The scene button lists recent scenes and Browse (panel.show_scene_menu(): picking
## one asks whether the open sequence moves to it), the sequence button the recent sequences and
## Browse (panel.show_recent(): picking one asks whether to open the scene saved with it).
## Editor only, no class_name.

const ViewportLock := preload("res://addons/cine_sequencer/editor/viewport_lock.gd")
const Overlay := preload("res://addons/cine_sequencer/editor/viewport_overlay.gd")

const ICON_TYPE := &"EditorIcons"
const META_ICON := &"cine_icon"
## On a button that shows its text beside the icon.
const META_KEEP_TEXT := &"cine_keep_text"
const MarkersPopup := preload("res://addons/cine_sequencer/editor/markers_popup.gd")
const META_TEXT := &"cine_text"
## Most entries of the recent sequences list.
const MAX_RECENT := 12
## Project setting (default off, registered by plugin.gd): shows the "Stage 0" spike menu and the
## Lock A to D candidates in place of the Lock toggle. Read when the toolbar is built.
const DEBUG_SETTING := "cine_sequencer/debug_tools"
## Snap options (panel.snap_opts keys) in the order of the snap menu, with their menu text.
const SNAP_OPTIONS := [["frames", "Snap to Frames"], ["keys", "Snap to Keys and Sections"],
		["markers", "Snap to Markers"], ["playhead", "Snap to the Playhead"], [],
		["scrub", "Snap while Scrubbing"], ["follow_key", "Playhead Follows the Dragged Key"]]
## Frame rates offered by the fps menu (the sequence's own is added when it is not one of them).
const FPS_VALUES := [12, 15, 24, 25, 30, 48, 50, 60, 120]
## What CineSequence.end_mode does, in the fps menu: [name, tooltip] by EndMode.
const END_MODES := [
	["Finish", "The playback ends: spawned nodes go, RESTORE tracks are put back"],
	["Hold", "Stops at the end state until the game stops it or plays it back (play_reverse)"],
	["Loop", "Starts again from the beginning"],
	["Ping Pong", "Plays back to the beginning, then again"],
]
## fps menu ids: show frames / seconds, END_ID + the end mode, then FPS_ID + the frame rate.
const ID_FRAMES := 0
const ID_SECONDS := 1
const END_ID := 10
const FPS_ID := 100
## Style boxes made lower by _fit_height().
const TEXT_STYLES := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]

var panel: Object

var snap_btn: Button
var snap_menu: MenuButton
var fps_menu: MenuButton
var autokey_btn: Button
var gates_btn: Button
var sim_btn: Button
var curves_btn: Button
var ripple_btn: Button
var check_btn: Button
var live_btn: Button
var sub_back_btn: Button
var view_menu: MenuButton
var markers_btn: Button
var markers_popup: PopupPanel
var pilot_btn: Button
## The Lock toggle users see, and the stage 0 lock candidates (only with DEBUG_SETTING).
var lock_btn: Button
var lock_opt: OptionButton
## Godot 4.5 only: move the panel to its own window and back. Hidden on 4.6+ (the dock floats).
var float_btn: Button
## Shown when the updater finds a newer release (panel.show_update). Click: install it.
var update_btn: Button
var status: Label
## Breadcrumb: two flat buttons (scene, sequence), each with an icon and a name in it.
var scene_btn: Button
var seq_btn: Button
var crumb_arrow: Label
var crumb_scene: Label
var crumb_scene_icon: TextureRect
var crumb_seq: Label
var crumb_seq_icon: TextureRect

var _fitting := false


func build() -> void:
	add_theme_constant_override("separation", 2)
	make_button(self, "Save", "Save", "Save the sequence (also on Ctrl+S)", func(): panel.save_sequences())
	make_button(self, "Tools", "Sequence", "Sequence settings (length, fps, preview scene) in the inspector", func(): panel.inspect_sequence())
	_sep()
	autokey_btn = make_toggle(self, "AutoKey", "Auto key", "Auto key: key changed values of animated properties at the playhead", func(on): panel.set_autokey(on))
	_sep()
	snap_btn = make_toggle(self, "Snap", "Snap", "Snap (the menu next to it picks what snaps)", func(on): panel.set_snap(on))
	snap_btn.set_pressed_no_signal(true)
	snap_menu = MenuButton.new()
	_tag(snap_menu, "", "v")
	snap_menu.remove_meta(META_ICON)
	snap_menu.tooltip_text = "Snapping options"
	snap_menu.get_popup().hide_on_checkable_item_selection = false
	snap_menu.about_to_popup.connect(_fill_snap_menu)
	snap_menu.get_popup().id_pressed.connect(_on_snap_id)
	add_child(snap_menu)
	fps_menu = MenuButton.new()
	_tag(fps_menu, "", "30 fps")
	fps_menu.remove_meta(META_ICON)
	fps_menu.tooltip_text = "Frame rate, whether times show as frames or seconds (Ctrl+Shift+T), and what the game does at the end"
	fps_menu.about_to_popup.connect(_fill_fps_menu)
	fps_menu.get_popup().id_pressed.connect(_on_fps_id)
	add_child(fps_menu)
	_sep()
	pilot_btn = make_toggle(self, "Camera3D", "Pilot", "Pilot: fly the selected camera with the editor view (Shift+P)", func(on): panel.set_pilot(on))
	# Users get one Lock toggle (candidate B, the one the outliner's camera button uses); the stage 0
	# candidates A to D and the spike menu show with the project setting DEBUG_SETTING.
	var debug := debug_tools()
	lock_btn = make_toggle(self, "Lock", "Lock", "Lock: the 3D view looks through the camera cut (Shift+C)", func(on):
		panel.set_lock(ViewportLock.LockMode.B_WRITE_EDITOR_CAMERA if on else ViewportLock.LockMode.OFF))
	lock_btn.visible = not debug
	lock_opt = OptionButton.new()
	lock_opt.visible = debug
	lock_opt.focus_mode = Control.FOCUS_NONE
	lock_opt.flat = true
	lock_opt.tooltip_text = "Viewport lock (stage 0 candidates, Shift+C toggles)"
	for n in ViewportLock.MODE_NAMES:
		lock_opt.add_item("Lock " + n if n == "Off" else n)
	lock_opt.item_selected.connect(func(i): panel.set_lock(i))
	add_child(lock_opt)
	sim_btn = make_toggle(self, "Timer", "Simulate", "Simulation preview: camera rig damping (Look-at, Framing) shows while playing. Off: every frame shows the settled framing", func(on): panel.set_simulate(on))
	curves_btn = make_toggle(self, "Curve", "Curves", "Curve editor window: the channels of the row picked in its tree as graphs (keys, tangents, framing)", func(on): panel.set_curves(on))
	live_btn = make_toggle(self, "Signals", "Live", "Live link: edits, scrubbing and play / pause reach the game the editor runs (Run Project). Seeking there does not fire game events", func(on): panel.set_live_on(on))
	live_btn.disabled = true
	check_btn = make_button(self, "StatusSuccess", "Check", "Sequence checks (missing nodes, cameras, sequences, ease presets, out of range sections, track checks). Click: the list", func(): panel.open_check_list())
	ripple_btn = make_toggle(self, "ShiftRight", "Ripple", "Ripple: deleting or trimming a section moves the later sections of its track with it", func(on): panel.ripple = on)
	view_menu = MenuButton.new()
	_tag(view_menu, "GuiVisibilityVisible", "View")
	view_menu.tooltip_text = "Camera view: guides over the locked view (frame, thirds, centre, safe frames), noise and shakes, the preview window, the 3D view to lock"
	view_menu.get_popup().hide_on_checkable_item_selection = false
	view_menu.about_to_popup.connect(_fill_view_menu)
	view_menu.get_popup().id_pressed.connect(_on_view_id)
	add_child(view_menu)
	_sep()
	gates_btn = make_toggle(self, "Breakpoint", "Stop at gates", "Stop at gates: playback waits at gates (off: gates open at once)", func(on): panel.set_stop_at_gates(on))
	markers_btn = make_button(self, "", "Markers", "Markers and gates by group: pick one to move the playhead to it, the eye hides it", func(): open_markers())
	markers_btn.set_meta(META_KEEP_TEXT, true)
	markers_popup = MarkersPopup.new()
	markers_popup.host = panel
	markers_btn.add_child(markers_popup)   # not a control of the bar
	_set_marker_icon()
	var spike := MenuButton.new()
	_tag(spike, "Debug", "Stage 0")
	spike.tooltip_text = "Stage 0 editor checks (see addons/cine_sequencer/README.md)"
	var pm := spike.get_popup()
	pm.add_item("Select stand-in", 0)
	pm.add_item("Undo history check", 1)
	pm.add_item("Restore now", 2)
	pm.add_item("Re-apply", 3)
	pm.id_pressed.connect(func(id): panel.spike(id))
	spike.visible = debug
	add_child(spike)
	float_btn = make_toggle(self, "MakeFloating", "Float", "Open the Sequencer in its own window (off: back to the bottom panel)", func(on): panel.set_floating(on))
	float_btn.visible = false
	update_btn = make_button(self, "AssetLib", "Update", "A newer Cine Sequencer is available", func(): panel.confirm_update())
	update_btn.visible = false
	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.clip_text = true
	status.modulate = Color(1, 1, 1, 0.7)
	add_child(status)
	_build_crumb()
	apply_icons(self)


func _build_crumb() -> void:
	scene_btn = _crumb_button("Scene. Click: recent scenes, or browse; the open sequence can move to the scene picked")
	scene_btn.pressed.connect(func(): panel.show_scene_menu(scene_btn))
	crumb_scene_icon = _crumb_icon(scene_btn.get_child(0))
	crumb_scene = _crumb_label(scene_btn.get_child(0))
	crumb_arrow = Label.new()
	crumb_arrow.text = ">"
	crumb_arrow.modulate = Color(1, 1, 1, 0.5)
	crumb_arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(crumb_arrow)
	# Stage 7: inside a subsequence, a button back to the parent before the sequence crumb.
	sub_back_btn = Button.new()
	_tag(sub_back_btn, "MoveUp", "Back")
	sub_back_btn.visible = false
	sub_back_btn.pressed.connect(func(): panel.exit_sub())
	add_child(sub_back_btn)
	seq_btn = _crumb_button("Sequence (* = unsaved). Click: recent sequences, or browse")
	seq_btn.pressed.connect(func(): panel.show_recent(seq_btn))
	crumb_seq_icon = _crumb_icon(seq_btn.get_child(0))
	crumb_seq = _crumb_label(seq_btn.get_child(0))
	set_crumb("", null, "No sequence", null, false)


## A flat breadcrumb button; its icon and name go in the box that is its first child. It fills the
## bar's height (a Button does not size to its children).
func _crumb_button(tip: String) -> Button:
	var b := Button.new()
	_tag(b, "", "")
	b.remove_meta(META_ICON)
	b.tooltip_text = tip
	add_child(b)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 6
	box.offset_right = -6
	b.add_child(box)
	return b


func _crumb_icon(box: Control) -> TextureRect:
	var t := TextureRect.new()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(16, 16) * _scale()
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(t)
	return t


func _crumb_label(box: Control) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	box.add_child(l)
	return l


## The Check button: an error / warning / ok icon and the counts.
func show_checks(errors: int, warnings: int) -> void:
	if check_btn == null:
		return
	var icon := "StatusError" if errors > 0 else ("StatusWarning" if warnings > 0 else "StatusSuccess")
	var text := "Check" if errors + warnings == 0 else "%d / %d" % [errors, warnings]
	retag(check_btn, icon, text)
	check_btn.tooltip_text = "Sequence checks: %d errors, %d warnings. Click: the list" % [errors, warnings]


## Inside a subsequence: shows the back button with the parent's name ("" hides it).
func set_sub_back(parent_name: String) -> void:
	if sub_back_btn == null:
		return
	sub_back_btn.visible = parent_name != ""
	sub_back_btn.tooltip_text = "Back to %s (the parent sequence)" % parent_name


## Shows "<scene icon> scene > <sequence icon> sequence" (dirty: a "*" after the sequence). An
## empty scene name shows "No scene".
func set_crumb(scene_name: String, scene_icon: Texture2D, seq_name: String, seq_icon: Texture2D, dirty: bool) -> void:
	var has_scene := scene_name != ""
	crumb_scene_icon.texture = scene_icon
	crumb_scene.text = scene_name if has_scene else "No scene"
	crumb_scene_icon.visible = has_scene and scene_icon != null
	crumb_seq.text = seq_name + (" *" if dirty else "")
	crumb_seq_icon.texture = seq_icon
	crumb_seq_icon.visible = seq_icon != null
	_fit_crumb()


func _fit_crumb() -> void:
	for b in [scene_btn, seq_btn]:
		var box: Control = b.get_child(0)
		b.custom_minimum_size = Vector2(box.get_combined_minimum_size().x + 12.0, box.get_combined_minimum_size().y)


## Recent sequences with path put first: [{path, scene}] -> the new list (no duplicate, at most
## MAX_RECENT, entries whose file is gone dropped when exists is given).
static func push_recent(list: Array, path: String, scene: String, exists := Callable()) -> Array:
	var out: Array = [{"path": path, "scene": scene}]
	for e in list:
		if not e is Dictionary or str(e.get("path", "")) == path or str(e.get("path", "")) == "":
			continue
		if exists.is_valid() and not exists.call(str(e.path)):
			continue
		out.append({"path": str(e.path), "scene": str(e.get("scene", ""))})
		if out.size() >= MAX_RECENT:
			break
	return out


static func debug_tools() -> bool:
	return bool(ProjectSettings.get_setting(DEBUG_SETTING, false))


## Shows a viewport lock mode (ViewportLock.LockMode) on the Lock toggle and the candidate list.
func show_lock(mode: int) -> void:
	lock_opt.select(mode)
	lock_btn.set_pressed_no_signal(mode != ViewportLock.LockMode.OFF)


static func _scale() -> float:
	return EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0


# --- view menu -----------------------------------------------------------------------------------------

const _VIEW_CHECKS := [[10, "thirds", "Thirds"], [11, "cross", "Centre Cross"], [12, "safe", "Safe Frames (90 % / 80 %)"]]


func _fill_view_menu() -> void:
	var pm := view_menu.get_popup()
	pm.clear()
	var o: Dictionary = panel.view_opts
	pm.add_separator("Frame")
	for i in Overlay.ASPECTS.size():
		pm.add_radio_check_item(Overlay.ASPECTS[i][0], i)
		pm.set_item_checked(pm.get_item_index(i), int(o.get("aspect", 0)) == i)
	pm.add_separator("Guides")
	for c in _VIEW_CHECKS:
		pm.add_check_item(c[2], c[0])
		pm.set_item_checked(pm.get_item_index(c[0]), bool(o.get(c[1], false)))
	pm.add_separator()
	pm.add_check_item("Show Noise and Shakes", 20)
	pm.set_item_checked(pm.get_item_index(20), bool(o.get("shake", true)))
	pm.add_check_item("Preview Window", 21)
	pm.set_item_checked(pm.get_item_index(21), bool(o.get("window", false)))
	pm.add_check_item("Cut Thumbnails", 22)
	pm.set_item_checked(pm.get_item_index(22), bool(o.get("thumbs", true)))
	pm.add_check_item("Motion Trail (selected binding)", 23)
	pm.set_item_checked(pm.get_item_index(23), bool(o.get("trail", false)))
	pm.add_item("Render Movie...", 50)
	pm.add_item("Live: Start in the Game", 51)
	pm.add_item("Save a Copy of the Sequence...", 52)
	pm.set_item_disabled(pm.get_item_index(51), not panel.live_connected())
	# RUNTIME 4.9: the flags the sequence's conditions read, toggled for the preview.
	var flags: Array = panel.condition_flags()
	if not flags.is_empty():
		pm.add_separator("Condition Flags")
		for i in flags.size():
			pm.add_check_item(flags[i][0], 100 + i)
			pm.set_item_checked(pm.get_item_index(100 + i), flags[i][1])
			pm.set_item_metadata(pm.get_item_index(100 + i), flags[i][0])
	pm.add_separator("Viewport")
	for i in 4:
		pm.add_radio_check_item("3D View %d" % (i + 1), 30 + i)
		pm.set_item_checked(pm.get_item_index(30 + i), int(o.get("viewport", 0)) == i)
	# TOOLS 3.4: a recording's Reference sequence over the preview.
	pm.add_separator("Ghost")
	var g: Object = panel.ghosts
	pm.add_item("Ghost: Open Recording..." if not g.is_open() else "Ghost: %s..." % String(g.path).get_file(), 40)
	pm.add_item("Ghost: Remove", 41)
	pm.set_item_disabled(pm.get_item_index(41), not g.is_open())
	pm.add_check_item("Lock to Reference Camera", 42)
	pm.set_item_checked(pm.get_item_index(42), panel.ghost_lock)
	pm.set_item_disabled(pm.get_item_index(42), g.camera() == null)


func _on_view_id(id: int) -> void:
	var o: Dictionary = panel.view_opts
	if id >= 100:
		var pm := view_menu.get_popup()
		var idx := pm.get_item_index(id)
		if idx >= 0:
			panel.set_preview_flag(str(pm.get_item_metadata(idx)), not pm.is_item_checked(idx))
	elif id < Overlay.ASPECTS.size():
		panel.set_view_opt("aspect", id)
	elif id == 40:
		panel.ghost_load_dialog()
	elif id == 41:
		panel.ghost_close()
	elif id == 42:
		panel.set_ghost_lock(not panel.ghost_lock)
	elif id >= 30:
		panel.set_view_opt("viewport", id - 30)
	elif id == 20:
		panel.set_view_opt("shake", not bool(o.get("shake", true)))
	elif id == 21:
		panel.set_view_opt("window", not bool(o.get("window", false)))
	elif id == 22:
		panel.set_view_opt("thumbs", not bool(o.get("thumbs", true)))
	elif id == 23:
		panel.set_view_opt("trail", not bool(o.get("trail", false)))
	elif id == 50:
		panel.ask_render_movie()
	elif id == 51:
		panel.live_start()
	elif id == 52:
		panel.save_copy_dialog()
	else:
		for c in _VIEW_CHECKS:
			if c[0] == id:
				panel.set_view_opt(c[1], not bool(o.get(c[1], false)))
	_fill_view_menu()


# --- snap and fps menus ------------------------------------------------------------------------------

func _fill_snap_menu() -> void:
	var pm := snap_menu.get_popup()
	pm.clear()
	var opts: Dictionary = panel.snap_opts
	for i in SNAP_OPTIONS.size():
		var o: Array = SNAP_OPTIONS[i]
		if o.is_empty():
			pm.add_separator()
			continue
		pm.add_check_item(o[1], i)
		pm.set_item_checked(pm.item_count - 1, bool(opts.get(o[0], true)))


func _on_snap_id(id: int) -> void:
	if id < 0 or id >= SNAP_OPTIONS.size() or SNAP_OPTIONS[id].is_empty():
		return
	var pm := snap_menu.get_popup()
	var idx := pm.get_item_index(id)
	var on := not pm.is_item_checked(idx)
	pm.set_item_checked(idx, on)
	panel.set_snap_option(SNAP_OPTIONS[id][0], on)


## Opens the list of markers and marker groups (markers_popup.gd). edit_group: a group to name.
func open_markers(edit_group := &"") -> void:
	markers_popup.ui_scale = _scale()
	markers_popup.open_under(markers_btn, edit_group)


## A marker flag (the editor theme has none), in the theme's text colour.
static func marker_icon(col: Color, px_scale: float) -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path fill="#%s" d="M3 1h2v14H3zM5 2l8 3.5L5 9z"/></svg>'
			% col.to_html(false), px_scale)
	return ImageTexture.create_from_image(img)


func _set_marker_icon() -> void:
	var col := get_theme_color(&"font_color", &"Label")
	markers_btn.set_meta(&"cine_texture", marker_icon(col, _scale()))


## The fps menu: frames / seconds (radio), the frame rates and the end modes (the sequence's checked).
func _fill_fps_menu() -> void:
	var pm := fps_menu.get_popup()
	pm.clear()
	pm.add_radio_check_item("Show Frames", ID_FRAMES)
	pm.set_item_checked(0, panel.show_frames)
	pm.add_radio_check_item("Show Seconds", ID_SECONDS)
	pm.set_item_checked(1, not panel.show_frames)
	pm.add_separator("Frame Rate")
	var seq: CineSequence = panel.sequence
	var cur: int = seq.fps if seq != null else 30
	var values: Array = FPS_VALUES.duplicate()
	if not values.has(cur):
		values.append(cur)
		values.sort()
	for v in values:
		pm.add_radio_check_item("%d fps" % v, FPS_ID + int(v))
		pm.set_item_checked(pm.item_count - 1, int(v) == cur)
	pm.add_separator("At the End (in the game)")
	for i in END_MODES.size():
		pm.add_radio_check_item(END_MODES[i][0], END_ID + i)
		var at := pm.item_count - 1
		pm.set_item_checked(at, seq != null and seq.end_mode == i)
		pm.set_item_tooltip(at, END_MODES[i][1])


func _on_fps_id(id: int) -> void:
	match id:
		ID_FRAMES:
			panel.set_show_frames(true)
		ID_SECONDS:
			panel.set_show_frames(false)
		_:
			if id > FPS_ID:
				panel.set_fps(id - FPS_ID)
			elif id >= END_ID:
				panel.set_end_mode(id - END_ID)


## The fps menu's text: the sequence's frame rate.
func update_fps(seq: CineSequence) -> void:
	fps_menu.text = ("%d fps" % seq.fps) if seq != null else "fps"


# --- buttons -----------------------------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		if markers_btn != null:
			_set_marker_icon()
		apply_icons(self)
		_apply_lock_icons()
		if snap_menu != null:
			snap_menu.icon = get_theme_icon(&"arrow", &"OptionButton") if has_theme_icon(&"arrow", &"OptionButton") else null
			snap_menu.text = "" if snap_menu.icon != null else "v"
		if not _fitting:
			_fitting = true
			_fit_height.call_deferred()


## The bar is as high as its icon buttons (the editor's button height): the text controls taller
## than that get their style boxes' top / bottom margins cut. Starts from the theme's own style
## boxes, so it can run again when the theme changes.
func _fit_height() -> void:
	_fitting = false
	if not is_inside_tree():
		return
	var texts: Array = [fps_menu, markers_btn, status, crumb_arrow, crumb_scene, crumb_seq]
	for c in texts:
		for st in TEXT_STYLES:
			c.remove_theme_stylebox_override(st)
	var h := 0.0
	for c in get_children():
		if c is Button and c.visible and c.icon != null and c.has_meta(META_ICON) and not c.has_meta(META_KEEP_TEXT):
			h = maxf(h, c.get_combined_minimum_size().y)
	if h <= 0.0:
		_fit_crumb()
		return
	for c in texts:
		var extra: float = c.get_combined_minimum_size().y - h
		if extra <= 0.0:
			continue
		for st in TEXT_STYLES:
			if not c.has_theme_stylebox(st):
				continue
			var sb: StyleBox = c.get_theme_stylebox(st)
			var lower := sb.duplicate() as StyleBox
			lower.content_margin_top = maxf(sb.get_margin(SIDE_TOP) - extra * 0.5, 0.0)
			lower.content_margin_bottom = maxf(sb.get_margin(SIDE_BOTTOM) - extra * 0.5, 0.0)
			c.add_theme_stylebox_override(st, lower)
	_fit_crumb()


func _apply_lock_icons() -> void:
	if lock_opt != null:
		for i in lock_opt.item_count:
			var n := "Unlock" if i == 0 else "Lock"
			lock_opt.set_item_icon(i, get_theme_icon(n, ICON_TYPE) if has_theme_icon(n, ICON_TYPE) else null)


## Sets the icon of every button made by make_button / make_toggle under box from the current
## theme (again when the editor theme changes). The theme is read through box: its children do not
## have it yet when box gets NOTIFICATION_THEME_CHANGED.
static func apply_icons(box: Control) -> void:
	for c in box.get_children():
		if c is Button and c.has_meta(META_ICON):
			apply_icon(c, box)


## Icon (or the text where the theme has none) of a button made by make_button; the theme is read
## through from (default: the button itself).
static func apply_icon(b: Button, from: Control = null) -> void:
	if from == null:
		from = b
	var n: String = b.get_meta(META_ICON)
	var icon: Texture2D = b.get_meta(&"cine_texture") if b.has_meta(&"cine_texture") else null
	if icon == null and n != "" and from.has_theme_icon(n, ICON_TYPE):
		icon = from.get_theme_icon(n, ICON_TYPE)
	if icon != null and b.has_meta(META_KEEP_TEXT):
		b.icon = icon
		b.text = b.get_meta(META_TEXT)
	elif icon != null:
		b.icon = icon
		b.text = ""
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	else:
		b.icon = null
		b.text = b.get_meta(META_TEXT)


static func _tag(b: Button, icon_name: String, text: String) -> void:
	b.set_meta(META_ICON, icon_name)
	b.set_meta(META_TEXT, text)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"FlatMenuButton" if b is MenuButton else &"FlatButton"


## Changes the icon / text of a button made by make_button (the play button's Play / Pause).
static func retag(b: Button, icon_name: String, text: String) -> void:
	_tag(b, icon_name, text)
	apply_icon(b, b.get_parent() as Control)


static func make_button(parent: Control, icon_name: String, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	_tag(b, icon_name, text)
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func make_toggle(parent: Control, icon_name: String, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	_tag(b, icon_name, text)
	b.tooltip_text = tip
	b.toggle_mode = true
	b.toggled.connect(cb)
	parent.add_child(b)
	return b


func _sep() -> void:
	var s := VSeparator.new()
	add_child(s)


## Dims every control that needs an open sequence (on: false when none is open). The breadcrumb
## (it opens one), the Float button and the status line stay as they are.
func set_sequence_enabled(on: bool) -> void:
	for c in get_children():
		if c == float_btn or c == update_btn or c == status or _is_crumb(c) or c == crumb_arrow:
			continue
		if c is BaseButton:
			c.disabled = not on   # the theme's disabled colours dim it
			continue
		if c is Control:
			c.modulate.a = 1.0 if on else 0.4


func _is_crumb(c: Control) -> bool:
	return c == scene_btn or c == seq_btn
