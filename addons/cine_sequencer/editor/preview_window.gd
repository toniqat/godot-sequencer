@tool
extends Window
## Camera preview window (DESIGN_EDITOR 9.2, the fallback of the viewport lock): a SubViewport that
## shares the edited scene's 3D world and looks through `source` (the lock camera or the rig view)
## every frame, with the guides on top. The panel shows it while locked when the 3D editor is not
## on screen, or always with View > Preview Window. Editor only, no class_name.

const Overlay := preload("res://addons/cine_sequencer/editor/viewport_overlay.gd")

## The camera to look through (a Camera3D or any Node3D with a fov property).
var source: Node3D
## Guide options (viewport_overlay.gd DEFAULTS keys).
var guides: Dictionary = {}

var _vp: SubViewport
var _cam: Camera3D
var _over: Control


func _init() -> void:
	title = "Sequencer Camera"
	size = Vector2i(640, 360)
	min_size = Vector2i(240, 135)
	transient = true
	wrap_controls = false
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(box)
	_vp = SubViewport.new()
	_vp.handle_input_locally = false
	_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	box.add_child(_vp)
	_cam = Camera3D.new()
	_vp.add_child(_cam)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_over.draw.connect(func(): Overlay.draw(_over, guides))
	add_child(_over)
	close_requested.connect(hide)


## Shares the world of the editor's 3D view (the edited scene).
func attach_world() -> void:
	var ev := EditorInterface.get_editor_viewport_3d(0)
	if ev != null:
		_vp.world_3d = ev.find_world_3d()
	_cam.current = true


func _process(_delta: float) -> void:
	if not visible:
		return
	if source != null and is_instance_valid(source) and source.is_inside_tree():
		_cam.global_transform = source.global_transform.orthonormalized()
		var fov: Variant = source.get("fov")
		if fov != null:
			_cam.fov = float(fov)
		if source is Camera3D:
			_cam.near = (source as Camera3D).near
			_cam.far = (source as Camera3D).far
			_cam.attributes = (source as Camera3D).attributes
	_over.queue_redraw()
