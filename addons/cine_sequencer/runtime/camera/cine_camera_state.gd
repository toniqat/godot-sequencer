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
## Pad motor levels (weak, strong) of the camera's shakes this frame: they blend with the cut.
var haptic := Vector2.ZERO


func copy() -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = transform
	s.fov = fov
	s.near = near
	s.far = far
	s.focus_distance = focus_distance
	s.aperture = aperture
	s.haptic = haptic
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
	s.haptic = a.haptic.lerp(b.haptic, w)
	return s


## Blend around a pivot (DESIGN_CAMERA 3, arc): the position moves on the sphere around the pivot
## (direction slerp, distance lerp) and the pivot's screen position moves straight from where a
## shows it to where b does, horizon level, roll lerped. pivot null: the straight blend.
static func blend_arc(a: CineCameraState, b: CineCameraState, w: float, pivot: Variant, aspect: float) -> CineCameraState:
	if a == null or b == null or not pivot is Vector3:
		return blend(a, b, w)
	var p: Vector3 = pivot
	var va := a.transform.origin - p
	var vb := b.transform.origin - p
	var la := va.length()
	var lb := vb.length()
	if la < 1e-4 or lb < 1e-4:
		return blend(a, b, w)
	var s := blend(a, b, w)
	var da := va / la
	var db := vb / lb
	var dir: Vector3
	if da.dot(db) < -0.9999:
		var axis := da.cross(Vector3.UP)
		if axis.length_squared() < 1e-8:
			axis = da.cross(Vector3.RIGHT)
		dir = da.rotated(axis.normalized(), PI * w)
	else:
		dir = da.slerp(db, w)
	var pos := p + dir.normalized() * lerpf(la, lb, w)
	var sa := _screen_of(a, p, aspect)
	var sb := _screen_of(b, p, aspect)
	var roll := lerpf(_roll_of(a.transform.basis), _roll_of(b.transform.basis), w)
	var basis := CineRigTrack.aim(pos, p, sa.lerp(sb, w), s.fov, aspect, roll)
	s.transform = Transform3D(basis.scaled(s.transform.basis.get_scale()), pos)
	return s


## Screen position (-1..1, y up) of a world point in a camera state (vertical fov).
static func _screen_of(c: CineCameraState, p: Vector3, aspect: float) -> Vector2:
	var v := c.transform.orthonormalized().affine_inverse() * p
	if v.z > -1e-6:
		return Vector2.ZERO
	var ty := tan(deg_to_rad(clampf(c.fov, 1.0, 179.0)) * 0.5)
	return Vector2(v.x / (-v.z * ty * aspect), v.y / (-v.z * ty))


## Roll of a camera basis in degrees (angle of its x axis out of the horizontal plane).
static func _roll_of(b: Basis) -> float:
	var x := b.orthonormalized().x
	var fwd := -b.orthonormalized().z
	var level := Vector3.UP.cross(-fwd) if absf(fwd.dot(Vector3.UP)) < 0.9999 else x
	if level.length_squared() < 1e-10:
		return 0.0
	level = level.normalized()
	return rad_to_deg(level.signed_angle_to(x, fwd * -1.0))


## The point between two views: middle of the closest points of their view rays, or null when the
## rays are parallel or meet behind a camera.
static func view_crossing(a: CineCameraState, b: CineCameraState) -> Variant:
	var p1 := a.transform.origin
	var d1 := -a.transform.basis.orthonormalized().z
	var p2 := b.transform.origin
	var d2 := -b.transform.basis.orthonormalized().z
	var r := p1 - p2
	var aa := d1.dot(d1)
	var bb := d1.dot(d2)
	var cc := d2.dot(d2)
	var dd := d1.dot(r)
	var ee := d2.dot(r)
	var den := aa * cc - bb * bb
	if absf(den) < 1e-6:
		return null
	var s := (bb * ee - cc * dd) / den
	var t := (aa * ee - bb * dd) / den
	if s <= 0.0 or t <= 0.0:
		return null
	return (p1 + d1 * s).lerp(p2 + d2 * t, 0.5)


static func from_camera(cam: Camera3D) -> CineCameraState:
	var s := CineCameraState.new()
	s.transform = cam.global_transform if cam.is_inside_tree() else cam.transform
	s.fov = cam.fov
	s.near = cam.near
	s.far = cam.far
	return s


## Depth of field on CameraAttributesPractical from focus_distance and aperture (DESIGN_CAMERA 2):
## aperture 0 turns both blurs off. The in-focus band around the focus distance narrows as the
## aperture opens; blur amount = aperture. CinePlayer.dof_sink replaces this mapping.
func apply_dof(attr: CameraAttributesPractical) -> void:
	var on := aperture > 0.0
	attr.dof_blur_far_enabled = on
	attr.dof_blur_near_enabled = on
	if not on:
		return
	var f := maxf(focus_distance, 0.01)
	var band := f * 0.5 * (1.0 - clampf(aperture, 0.0, 1.0)) + f * 0.02
	attr.dof_blur_far_distance = f + band
	attr.dof_blur_far_transition = maxf(f * 0.5, 0.01)
	attr.dof_blur_near_distance = maxf(f - band, 0.01)
	attr.dof_blur_near_transition = maxf((f - band) * 0.5, 0.01)
	attr.dof_blur_amount = clampf(aperture, 0.0, 1.0)


func apply_to(cam: Camera3D) -> void:
	if cam.is_inside_tree():
		cam.global_transform = transform.orthonormalized()
	else:
		cam.transform = transform.orthonormalized()
	cam.fov = fov
	cam.near = near
	cam.far = far
