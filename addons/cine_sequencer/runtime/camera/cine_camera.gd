@tool
class_name CineCamera
extends Node3D
## A cut camera. It renders nothing: it only holds the values the Camera Cut track reads and
## blends into CinePlayer.output_camera. Animate it with Transform / Property tracks (DESIGN_CAMERA 2).
## Keyable values: the transform, fov, near, far, roll (degrees around the view axis, on top of the
## rotation), focus_distance and aperture (depth of field: 0 = off, 1 = the strongest blur).
## The editor draws its frustum and focus distance (editor/camera_gizmo.gd).

@export_range(1.0, 179.0, 0.1) var fov := 60.0:
	set(v):
		fov = v
		update_gizmos()
@export var near := 0.05
@export var far := 4000.0
@export_range(-180.0, 180.0, 0.1, "suffix:°") var roll := 0.0
@export var focus_distance := 10.0:
	set(v):
		focus_distance = v
		update_gizmos()
@export_range(0.0, 1.0, 0.001) var aperture := 0.0:
	set(v):
		aperture = v
		update_gizmos()


func state() -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = global_transform if is_inside_tree() else transform
	if roll != 0.0:
		s.transform.basis = s.transform.basis * Basis(Vector3.BACK, deg_to_rad(roll))
	s.fov = fov
	s.near = near
	s.far = far
	s.focus_distance = focus_distance
	s.aperture = aperture
	return s
