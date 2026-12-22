@tool
extends RefCounted
## Viewport Pilot and Lock (DESIGN_EDITOR 9). Stage 0 spike: every Lock candidate (A / B / C / D)
## lives here so the adopted one can be kept and the rest deleted. Editor only, no class_name.
##
## Pilot: editor camera -> cut camera (public API).
## Lock:  cut camera -> editor view (no public API, candidates below).

enum LockMode { OFF, A_ATTACH_RID, B_WRITE_EDITOR_CAMERA, C_PREVIEW_CHECKBOX, D_CINEMATIC_PREVIEW }

const MODE_NAMES := ["Off", "A: attach camera RID", "B: write editor camera", "C: Preview checkbox",
	"D: Cinematic Preview"]

var viewport_index := 0
var lock_mode: LockMode = LockMode.OFF
## Camera moved by Pilot (a CineCamera or a Camera3D).
var pilot_target: Node3D
## Camera the view follows: the Camera3D the preview writes the cut result to (owner-less, inside
## the edited scene), or a camera node of the sequence (the outliner camera lock: a CineCamera or a
## Camera3D). Mode B follows any of them; A, C and D need a Camera3D.
var lock_camera: Node3D
var log_fn: Callable

var _pilot_on := false
var _saved_fov := -1.0
var _view_before: Transform3D
var _view_written: Transform3D
var _view_prev: Transform3D
var _await_snap := false
var _pre_draw_connected := false
var _ui_toggled: Object
var _saved_editor_xf: Transform3D
var _has_saved_xf := false


func _log(msg: String) -> void:
	print("[cine viewport] ", msg)
	if log_fn.is_valid():
		log_fn.call(msg)


func editor_viewport() -> SubViewport:
	return EditorInterface.get_editor_viewport_3d(viewport_index)


func editor_camera() -> Camera3D:
	var vp := editor_viewport()
	return vp.get_camera_3d() if vp != null else null


# --- Pilot ----------------------------------------------------------------------------------------
# The editor camera keeps its own navigation state (private), so a transform written to it lasts only
# until the next navigation input, when the view snaps back to where it was. Pilot therefore moves the
# target by how much the view moved each frame (relative follow), never by copying the view. A snap
# back of the view after the look-through write is not a move and is ignored.

## Pilot targets: cut cameras only.
static func is_pilot_target(n: Node) -> bool:
	return n is CineCamera or n is Camera3D


func set_pilot(on: bool) -> void:
	var cam := editor_camera()
	if on and (pilot_target == null or cam == null):
		_log("Pilot: select a camera (CineCamera / Camera3D) first")
		return
	if on and not is_pilot_target(pilot_target):
		_log("Pilot: %s is not a camera" % pilot_target.name)
		return
	var was_on := _pilot_on
	_pilot_on = on
	if on:
		# Look through the target once. _view_before is where the view snaps back to.
		_view_before = cam.global_transform
		_view_written = pilot_target.global_transform
		_view_prev = _view_written
		_await_snap = true
		_move_editor_camera_to(_view_written)
		_saved_fov = cam.fov
		cam.fov = pilot_target.fov
		_log("Pilot on: %s" % pilot_target.name)
	else:
		if _saved_fov > 0.0 and cam != null:
			cam.fov = _saved_fov
		_saved_fov = -1.0
		if was_on:
			_log("Pilot off")


func is_piloting() -> bool:
	return _pilot_on


func _move_editor_camera_to(xf: Transform3D) -> void:
	var cam := editor_camera()
	if cam != null:
		cam.global_transform = xf


func _pilot_process() -> void:
	if not _pilot_on or pilot_target == null or not is_instance_valid(pilot_target):
		return
	var cam := editor_camera()
	if cam == null:
		return
	var now := cam.global_transform
	if now.is_equal_approx(_view_prev):
		return
	if _await_snap:
		# First view change after the look-through write: if it lands nearer the view from before
		# Pilot, the editor snapped back; measure the move from there.
		_await_snap = false
		if now.origin.distance_to(_view_before.origin) < now.origin.distance_to(_view_written.origin):
			_view_prev = _view_before
	var delta := now * _view_prev.affine_inverse()
	pilot_target.global_transform = delta * pilot_target.global_transform
	_view_prev = now


# --- Lock -----------------------------------------------------------------------------------------

func set_lock(mode: LockMode) -> void:
	if mode == lock_mode:
		return
	_unlock()
	lock_mode = mode
	match mode:
		LockMode.A_ATTACH_RID:
			if not _pre_draw_connected:
				RenderingServer.frame_pre_draw.connect(_on_pre_draw)
				_pre_draw_connected = true
		LockMode.B_WRITE_EDITOR_CAMERA:
			var cam := editor_camera()
			if cam != null:
				_saved_editor_xf = cam.global_transform
				_has_saved_xf = true
		LockMode.C_PREVIEW_CHECKBOX:
			_lock_c()
		LockMode.D_CINEMATIC_PREVIEW:
			_lock_d()
	_log("Lock: " + MODE_NAMES[mode])


func _unlock() -> void:
	if _pre_draw_connected:
		RenderingServer.frame_pre_draw.disconnect(_on_pre_draw)
		_pre_draw_connected = false
	match lock_mode:
		LockMode.A_ATTACH_RID:
			var vp := editor_viewport()
			var cam := editor_camera()
			if vp != null and cam != null:
				RenderingServer.viewport_attach_camera(vp.get_viewport_rid(), cam.get_camera_rid())
		LockMode.B_WRITE_EDITOR_CAMERA:
			var cam := editor_camera()
			if cam != null and _has_saved_xf:
				cam.global_transform = _saved_editor_xf
			_has_saved_xf = false
		LockMode.C_PREVIEW_CHECKBOX, LockMode.D_CINEMATIC_PREVIEW:
			if _ui_toggled is BaseButton:
				_ui_toggled.button_pressed = false
			elif _ui_toggled is PopupMenu:
				_toggle_menu_item(_ui_toggled, "Cinematic Preview")
			_ui_toggled = null
			if is_instance_valid(lock_camera) and lock_camera is Camera3D:
				(lock_camera as Camera3D).current = false
	lock_mode = LockMode.OFF


## Called every editor frame by the panel.
func process() -> void:
	_pilot_process()
	# Lock + Pilot: the view is the piloted camera, so the lock does not write it back.
	if lock_mode == LockMode.B_WRITE_EDITOR_CAMERA and lock_camera != null and not _pilot_on:
		var cam := editor_camera()
		if cam != null:
			if not is_instance_valid(lock_camera) or not lock_camera.is_inside_tree():
				return
			cam.global_transform = lock_camera.global_transform
			var fov: Variant = lock_camera.get("fov")
			if fov != null:
				cam.fov = float(fov)


# A: re-attach our camera right before the frame draws, so the editor's own attach loses.
func _on_pre_draw() -> void:
	if lock_mode != LockMode.A_ATTACH_RID or lock_camera == null or not is_instance_valid(lock_camera) \
			or not lock_camera is Camera3D:
		return
	var vp := editor_viewport()
	if vp != null:
		RenderingServer.viewport_attach_camera(vp.get_viewport_rid(), (lock_camera as Camera3D).get_camera_rid())


# C: select the lock camera and press the viewport's "Preview" checkbox.
func _lock_c() -> void:
	if lock_camera == null:
		_log("C: no lock camera")
		return
	EditorInterface.edit_node(lock_camera)
	var box := _find_button(_viewport_container(), "Preview")
	if box == null:
		_log("C: Preview checkbox not found in the viewport UI")
		return
	await Engine.get_main_loop().process_frame
	box.button_pressed = true
	_ui_toggled = box
	_log("C: Preview checkbox found and pressed (visible=%s)" % box.is_visible_in_tree())


# D: make the lock camera current and turn on View > Cinematic Preview.
func _lock_d() -> void:
	if not lock_camera is Camera3D:
		_log("D: no lock camera")
		return
	(lock_camera as Camera3D).current = true
	var menu := _find_popup_with(_viewport_container(), "Cinematic Preview")
	if menu == null:
		_log("D: 'Cinematic Preview' menu item not found")
		return
	_toggle_menu_item(menu, "Cinematic Preview")
	_ui_toggled = menu
	_log("D: Cinematic Preview toggled")


func _toggle_menu_item(menu: PopupMenu, text: String) -> void:
	for i in menu.item_count:
		if menu.get_item_text(i).contains(text):
			menu.id_pressed.emit(menu.get_item_id(i))
			return


## The Node3DEditorViewport that hosts the SubViewport we lock.
func _viewport_container() -> Node:
	var vp := editor_viewport()
	var n: Node = vp
	# SubViewport -> SubViewportContainer -> Node3DEditorViewport
	for _i in 3:
		if n != null and n.get_parent() != null:
			n = n.get_parent()
	return n


static func _find_button(root: Node, text: String) -> BaseButton:
	if root == null:
		return null
	if root is BaseButton and root is Button and (root as Button).text == text:
		return root
	for c in root.get_children(true):
		var f := _find_button(c, text)
		if f != null:
			return f
	return null


static func _find_popup_with(root: Node, text: String) -> PopupMenu:
	if root == null:
		return null
	if root is PopupMenu:
		for i in root.item_count:
			if root.get_item_text(i).contains(text):
				return root
	for c in root.get_children(true):
		var f := _find_popup_with(c, text)
		if f != null:
			return f
	return null


func shutdown() -> void:
	set_pilot(false)
	_unlock()
