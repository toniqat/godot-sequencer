extends "res://tests/test_base.gd"
## Camera cut blends (DESIGN_CAMERA 3, 6): the blend formula, arc blends, lock_prev.

const DT := 1.0 / 30.0

var out_cam: Camera3D


func before_each() -> void:
	out_cam = add_node(Camera3D.new(), "OutCam")


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.output_camera = out_cam
	return p


static func _looking(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(at - from, Vector3.UP), from)


func test_blend_midpoint_formula() -> void:
	var xa := _looking(Vector3(0, 1, 5), Vector3.ZERO)
	var xb := _looking(Vector3(4, 2, 0), Vector3(0, 1, 0))
	var b := CineBuilder.new(4.0, 30)
	var ca := b.spawn_camera("a", {"transform": xa, "fov": 40.0})
	var cb := b.spawn_camera("b", {"transform": xb, "fov": 70.0})
	b.cut(0.0, ca)
	b.cut(2.0, cb).blend_in(1.0)
	var p := _player(b.build())
	p.seek(2.5)
	var want := Transform3D(Basis(xa.basis.get_rotation_quaternion().slerp(xb.basis.get_rotation_quaternion(), 0.5)),
			xa.origin.lerp(xb.origin, 0.5))
	near_xf(out_cam.global_transform, want, 1e-4, "lerp / slerp at the middle")
	near(out_cam.fov, 55.0, 1e-3, "fov lerp")
	p.abort()


func _arc_seq(arc: Variant) -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var ca := b.spawn_camera("a", {"transform": _looking(Vector3(0, 0, 5), Vector3.ZERO)})
	var cb := b.spawn_camera("b", {"transform": _looking(Vector3(5, 0, 0), Vector3.ZERO)})
	b.cut(0.0, ca)
	var c := b.cut(2.0, cb).blend_in(2.0)
	if arc is String and arc == "hero":
		c.arc(h)
	elif arc != null:
		c.arc(arc)
	return b.build()


func test_arc_blend_keeps_distance_and_framing() -> void:
	add_node(Node3D.new(), "Hero")
	for arc in ["hero", &"auto"]:
		var p := _player(_arc_seq(arc))
		for t in [2.5, 3.0, 3.5]:
			p.seek(t)
			var xf := out_cam.global_transform
			near(xf.origin.length(), 5.0, 1e-3, "%s: on the circle at %.1f" % [arc, t])
			near((-xf.origin).normalized().dot(-xf.basis.z), 1.0, 1e-4, "%s: the pivot stays centred at %.1f" % [arc, t])
		p.abort()
	var q := _player(_arc_seq(null))
	q.seek(3.0)
	ok(q.context() != null and out_cam.global_position.length() < 4.0, "the straight blend cuts the corner")
	q.abort()


func _lock_seq(lock: bool) -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var ca := b.spawn_camera("a")
	b.transform(ca).pos_key(0.0, Vector3(0, 0, 5)).pos_key(4.0, Vector3(8, 0, 5))
	var cb := b.spawn_camera("b", {"transform": Transform3D(Basis.IDENTITY, Vector3(0, 3, 5))})
	b.cut(0.0, ca)
	var c := b.cut(2.0, cb).blend_in(2.0)
	if lock:
		c.lock_prev()
	return b.build()


func test_lock_prev_freezes_previous_camera() -> void:
	var p := _player(_lock_seq(true))
	p.seek(3.0)
	near_v3(out_cam.global_position, Vector3(4, 0, 5).lerp(Vector3(0, 3, 5), 0.5), 1e-4,
			"blends from camera a frozen at the cut start")
	var a := p.context().target(&"a") as Node3D
	near_v3(a.global_position, Vector3(6, 0, 5), 1e-4, "camera a itself is at its value now")
	p.abort()
	var q := _player(_lock_seq(false))
	q.seek(3.0)
	near_v3(out_cam.global_position, Vector3(6, 0, 5).lerp(Vector3(0, 3, 5), 0.5), 1e-4, "without: a keeps moving")
	q.abort()


func test_lock_prev_seek_equals_play() -> void:
	var p := _player(_lock_seq(true))
	p.play()
	while p.is_playing() and p.time < 3.2:
		p.advance(DT)
	var played := out_cam.global_transform
	var t := p.time
	p.abort()
	var q := _player(_lock_seq(true))
	q.seek(t)
	near_xf(out_cam.global_transform, played, 1e-5, "seek == play")
	q.seek(0.5)
	q.seek(t)
	near_xf(out_cam.global_transform, played, 1e-5, "again after a seek elsewhere")
	q.abort()


func test_view_crossing() -> void:
	var a := CineCameraState.new()
	a.transform = _looking(Vector3(0, 0, 5), Vector3(1, 0, 0))
	var b := CineCameraState.new()
	b.transform = _looking(Vector3(5, 0, 0), Vector3(1, 0, 0))
	var p: Variant = CineCameraState.view_crossing(a, b)
	ok(p is Vector3, "crossing found")
	if p is Vector3:
		near_v3(p, Vector3(1, 0, 0), 1e-4, "where both look")
	a.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))
	b.transform = Transform3D(Basis.IDENTITY, Vector3(3, 0, 5))
	ok(CineCameraState.view_crossing(a, b) == null, "parallel views: none")


func test_roll_and_dof() -> void:
	var b := CineBuilder.new(4.0, 30)
	var ca := b.spawn_camera("a", {"roll": 30.0, "focus_distance": 4.0})
	b.property(ca, "aperture").key(0.0, 0.0).key(2.0, 0.8)
	b.cut(0.0, ca)
	var own_attr := CameraAttributesPractical.new()
	out_cam.attributes = own_attr
	var p := _player(b.build())
	p.seek(0.0)
	near(rad_to_deg(out_cam.global_transform.basis.x.signed_angle_to(Vector3.RIGHT, Vector3.BACK)), -30.0, 1e-3, "roll")
	ok(out_cam.attributes == own_attr, "aperture 0: the camera's attributes untouched")
	p.seek(2.0)
	var attr := out_cam.attributes as CameraAttributesPractical
	ok(attr != null and attr != own_attr, "own attributes while DOF is used")
	if attr != null:
		ok(attr.dof_blur_far_enabled and attr.dof_blur_near_enabled, "blur on")
		near(attr.dof_blur_amount, 0.8, 1e-4, "amount = aperture")
		ok(attr.dof_blur_near_distance < 4.0 and attr.dof_blur_far_distance > 4.0, "focus inside the sharp band")
	p.seek(0.5)
	ok(attr != null and attr.dof_blur_far_enabled, "still ours at a small aperture")
	p.stop()
	ok(out_cam.attributes == own_attr, "put back when the player lets go")
	var got: Array = []
	var q := _player(b.build())
	q.dof_sink = func(cam: Camera3D, st: CineCameraState): got.append(st.aperture)
	q.seek(2.0)
	ok(got.size() == 1 and is_equal_approx(got[0], 0.8), "dof_sink receives the state")
	ok(out_cam.attributes == own_attr, "sink: attributes untouched")
	q.abort()


func test_guide_geometry() -> void:
	var ov := preload("res://addons/cine_sequencer/editor/viewport_overlay.gd")
	var r: Rect2 = ov.frame_rect(Vector2(1600, 900), 2.39)
	near(r.size.x, 1600.0, 1e-3, "wide frame: full width")
	near(r.size.y, 1600.0 / 2.39, 1e-3, "letterbox height")
	near(r.position.y, (900.0 - 1600.0 / 2.39) * 0.5, 1e-3, "centred")
	r = ov.frame_rect(Vector2(1600, 900), 4.0 / 3.0)
	near(r.size.y, 900.0, 1e-3, "narrow frame: full height")
	near(r.position.x, (1600.0 - 1200.0) * 0.5, 1e-3, "pillarbox")
	ok(ov.frame_rect(Vector2(10, 10), -1.0) == Rect2(0, 0, 10, 10), "no frame: the whole view")
	var s: Rect2 = ov.inset(Rect2(0, 0, 100, 50), 0.9)
	ok(s.is_equal_approx(Rect2(5, 2.5, 90, 45)), "safe frame inset")
	near(ov.ratio_of(0), ov.project_aspect(), 1e-6, "Project ratio")
