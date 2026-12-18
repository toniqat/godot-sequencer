@tool
class_name CineShakeOffset
extends RefCounted
## An offset added on top of a camera value: position in camera space (metres), rotation in
## degrees (x pitch, y yaw, z roll, camera local), FOV in degrees. Noise, Shake and Impulse all
## produce one (DESIGN_CAMERA 5).

var position := Vector3.ZERO
var rotation := Vector3.ZERO
var fov := 0.0


func is_zero() -> bool:
	return position.is_zero_approx() and rotation.is_zero_approx() and is_zero_approx(fov)


## Adds o * w to this offset.
func add(o: CineShakeOffset, w := 1.0) -> void:
	if o == null:
		return
	position += o.position * w
	rotation += o.rotation * w
	fov += o.fov * w


func scaled(w: float) -> CineShakeOffset:
	var o := CineShakeOffset.new()
	o.add(self, w)
	return o


func add_axis(axis: CineShakeLayer.Axis, v: float) -> void:
	match axis:
		CineShakeLayer.Axis.POS_X: position.x += v
		CineShakeLayer.Axis.POS_Y: position.y += v
		CineShakeLayer.Axis.POS_Z: position.z += v
		CineShakeLayer.Axis.ROT_X: rotation.x += v
		CineShakeLayer.Axis.ROT_Y: rotation.y += v
		CineShakeLayer.Axis.ROT_Z: rotation.z += v
		CineShakeLayer.Axis.FOV: fov += v


## A copy of state with this offset applied in the camera's own frame.
func apply(state: CineCameraState) -> CineCameraState:
	var s := state.copy()
	if is_zero():
		return s
	var b := s.transform.basis
	var r := Basis.from_euler(Vector3(deg_to_rad(rotation.x), deg_to_rad(rotation.y), deg_to_rad(rotation.z)))
	s.transform = Transform3D(b * r, s.transform.origin + b.orthonormalized() * position)
	s.fov = clampf(s.fov + fov, 1.0, 179.0)
	return s
