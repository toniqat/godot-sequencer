@tool
class_name CineCameraState
extends RefCounted
## A camera value: what a cut camera, a blend or the game camera produces for one frame.

var transform := Transform3D.IDENTITY
var fov := 60.0
var near := 0.05
var far := 4000.0
var focus_distance := 10.0
var aperture := 0.0


func copy() -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = transform
	s.fov = fov
	s.near = near
	s.far = far
	s.focus_distance = focus_distance
	s.aperture = aperture
	return s


## Position lerp, rotation slerp, the rest lerp.
static func blend(a: CineCameraState, b: CineCameraState, w: float) -> CineCameraState:
	if a == null:
		return b.copy()
	if b == null:
		return a.copy()
	var s := CineCameraState.new()
	var qa := a.transform.basis.get_rotation_quaternion()
	var qb := b.transform.basis.get_rotation_quaternion()
	var scale_a := a.transform.basis.get_scale()
	var scale_b := b.transform.basis.get_scale()
	s.transform = Transform3D(Basis(qa.slerp(qb, w)).scaled(scale_a.lerp(scale_b, w)),
			a.transform.origin.lerp(b.transform.origin, w))
	s.fov = lerpf(a.fov, b.fov, w)
	s.near = lerpf(a.near, b.near, w)
	s.far = lerpf(a.far, b.far, w)
	s.focus_distance = lerpf(a.focus_distance, b.focus_distance, w)
	s.aperture = lerpf(a.aperture, b.aperture, w)
	return s


static func from_camera(cam: Camera3D) -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = cam.global_transform if cam.is_inside_tree() else cam.transform
	s.fov = cam.fov
	s.near = cam.near
	s.far = cam.far
	return s


func apply_to(cam: Camera3D) -> void:
	if cam.is_inside_tree():
		cam.global_transform = transform.orthonormalized()
	else:
		cam.transform = transform.orthonormalized()
	cam.fov = fov
	cam.near = near
	cam.far = far
