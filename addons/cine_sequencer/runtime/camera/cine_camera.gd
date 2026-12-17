@tool
class_name CineCamera
extends Node3D
## A cut camera. It renders nothing: it only holds the values the Camera Cut track reads and
## blends into CinePlayer.output_camera. Animate it with Transform / Property tracks.

@export_range(1.0, 179.0, 0.1) var fov := 60.0
@export var near := 0.05
@export var far := 4000.0
@export var focus_distance := 10.0
@export_range(0.0, 1.0, 0.001) var aperture := 0.0


func state() -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = global_transform if is_inside_tree() else transform
	s.fov = fov
	s.near = near
	s.far = far
	s.focus_distance = focus_distance
	s.aperture = aperture
	return s
