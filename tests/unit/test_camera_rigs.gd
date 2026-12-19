extends "res://tests/test_base.gd"
## Camera rigs (DESIGN_CAMERA 4, 6): Rail, Orbit, Look-at, Framing; rig sections blending with the
## camera's keys; damping only while playing; seek == play.

const DT := 1.0 / 30.0
const CAM_XF := Transform3D(Basis.IDENTITY, Vector3(0, 2, 10))

var out_cam: Camera3D


func before_each() -> void:
	out_cam = add_node(Camera3D.new(), "OutCam")


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.output_camera = out_cam
	return p


func _actor(node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	return add_node(n, node_name)


## Screen position (-1..1, y up) of a world point seen by a camera state.
static func project(xf: Transform3D, fov: float, aspect: float, p: Vector3) -> Vector2:
	var c := xf.affine_inverse() * p
	var ty := tan(deg_to_rad(fov) * 0.5)
	return Vector2(c.x / (-c.z * ty * aspect), c.y / (-c.z * ty))


func _play_to(p: CinePlayer, t: float) -> void:
	p.play()
	while p.is_playing() and p.time < t - 1e-6:
		p.advance(minf(DT, t - p.time))


func test_orbit_matches_spherical_formula() -> void:
	var hero := _actor("Hero", Vector3(1, 0, -2))
	var b := CineBuilder.new(4.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.orbit(cam, h, 0.0, 4.0).channel_key(&"yaw", 0.0, 0.0).channel_key(&"yaw", 4.0, 180.0) \
			.channel_key(&"pitch", 0.0, 20.0).channel_key(&"distance", 0.0, 5.0) \
			.channel_key(&"height", 0.0, 1.5)
	var p := _player(b.build())
	for t in [0.0, 1.0, 2.5, 4.0]:
		p.seek(t)
		var yaw := deg_to_rad(180.0 * t / 4.0)
		var pitch := deg_to_rad(20.0)
		var c := hero.position + Vector3(0, 1.5, 0)
		var want := c + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * 5.0
		var xf := out_cam.global_transform
		near_v3(xf.origin, want, 1e-3, "orbit position at %.1f" % t)
		near((c - xf.origin).normalized().dot(-xf.basis.z), 1.0, 1e-4, "looks at the centre at %.1f" % t)
		near(xf.basis.x.y, 0.0, 1e-4, "level horizon at %.1f" % t)
	hero.position = Vector3(5, 0, 0)
	p.seek(0.0)
	near_v3(out_cam.global_position, Vector3(5, 1.5, 0) + Vector3(0, sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0))) * 5.0,
			1e-3, "follows the centre")
	p.abort()


func test_orbit_target_space() -> void:
	var hero := _actor("Hero", Vector3.ZERO)
	hero.rotation.y = PI * 0.5   # forward (-Z) now points to -X
	var b := CineBuilder.new(2.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.orbit(cam, h, 0.0, 2.0, {"space": "target"}).channel_key(&"distance", 0.0, 3.0)
	var p := _player(b.build())
	p.seek(1.0)
	near_v3(out_cam.global_position, Vector3(-3, 0, 0), 1e-3, "yaw 0 in front of the target")
	p.abort()


func test_rig_blends_with_keys_by_section_ease() -> void:
	var hero := _actor("Hero", Vector3.ZERO)
	var b := CineBuilder.new(4.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	var s := b.orbit(cam, h, 2.0, 4.0, {"ease_in": 1.0}).channel_key(&"distance", 2.0, 3.0)
	s.channel_key(&"yaw", 2.0, 90.0)
	var p := _player(b.build())
	p.seek(1.0)
	near_xf(out_cam.global_transform, CAM_XF, 1e-4, "before the rig section: keys")
	p.seek(3.5)
	near_v3(out_cam.global_position, Vector3(3, 0, 0), 1e-3, "inside: the rig")
	p.seek(2.5)
	near_v3(out_cam.global_position, CAM_XF.origin.lerp(Vector3(3, 0, 0), 0.5), 1e-3, "half way through the ease")
	var cam_node := p.context().target(&"cam") as Node3D
	near_xf(cam_node.global_transform, CAM_XF, 1e-4, "the camera node keeps its keyed transform")
	p.abort()


func _rail_scene() -> Path3D:
	var path := Path3D.new()
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3(0, 0, 0))
	path.curve.add_point(Vector3(10, 0, 0))
	path.position = Vector3(0, 3, 0)
	return add_node(path, "Rail")


func test_rail_position_and_orientation() -> void:
	_rail_scene()
	var b := CineBuilder.new(4.0, 30)
	var rail := b.possess("rail", {"path": "Rail"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.rail(cam, rail, 0.0, 4.0).channel_key(&"position", 0.0, 0.0).channel_key(&"position", 4.0, 1.0) \
			.channel_key(&"offset.y", 0.0, 1.0)
	var p := _player(b.build())
	p.seek(1.0)
	near_v3(out_cam.global_position, Vector3(2.5, 4, 0), 1e-2, "a quarter along, raised by offset")
	near_v3(-out_cam.global_transform.basis.z, Vector3(1, 0, 0), 1e-3, "looks along the rail")
	p.abort()
	var b2 := CineBuilder.new(4.0, 30)
	var rail2 := b2.possess("rail", {"path": "Rail"})
	var cam2 := b2.spawn_camera("cam", {"transform": CAM_XF})
	b2.cut(0.0, cam2)
	b2.rail(cam2, rail2, 0.0, 4.0, {"units": "meters", "orient": "keys"}).channel_key(&"position", 0.0, 7.0)
	var q := _player(b2.build())
	q.seek(2.0)
	near_v3(out_cam.global_position, Vector3(7, 3, 0), 1e-2, "metres")
	near_v3(-out_cam.global_transform.basis.z, Vector3(0, 0, -1), 1e-4, "keys keep the rotation")
	q.abort()


func test_rail_plus_look_at() -> void:
	_rail_scene()
	var hero := _actor("Hero", Vector3(5, 0, -6))
	var b := CineBuilder.new(4.0, 30)
	var rail := b.possess("rail", {"path": "Rail"})
	var h := b.possess("hero", {"path": "Hero"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.rail(cam, rail, 0.0, 4.0).channel_key(&"position", 0.0, 0.0).channel_key(&"position", 4.0, 1.0)
	b.look_at(cam, h, 0.0, 4.0)
	var p := _player(b.build())
	for t in [0.5, 2.0, 3.5]:
		p.seek(t)
		var xf := out_cam.global_transform
		near_v3(xf.origin, Vector3(10.0 * t / 4.0, 3, 0), 1e-2, "on the rail at %.1f" % t)
		near((hero.position - xf.origin).normalized().dot(-xf.basis.z), 1.0, 1e-4, "watches the hero at %.1f" % t)
	p.abort()


func test_look_at_screen_position() -> void:
	var hero := _actor("Hero", Vector3(2, 1, -4))
	var b := CineBuilder.new(2.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF, "fov": 50.0})
	b.cut(0.0, cam)
	b.look_at(cam, h, 0.0, 2.0).channel_key(&"screen.x", 0.0, 0.4).channel_key(&"screen.y", 0.0, -0.3)
	var p := _player(b.build())
	p.seek(1.0)
	var aspect := p.context().aspect
	var sp := project(out_cam.global_transform, 50.0, aspect, hero.position)
	near(sp.x, 0.4, 1e-3, "screen x")
	near(sp.y, -0.3, 1e-3, "screen y")
	near(out_cam.global_transform.basis.x.y, 0.0, 1e-4, "level horizon")
	p.abort()


func _two_actor_framing(params := {}, damping := 0.0) -> Array:
	var a := _actor("A", Vector3(-1, 0, 0))
	var c := _actor("B", Vector3(2, 0, 1))
	var b := CineBuilder.new(4.0, 30)
	var ba := b.possess("a", {"path": "A"})
	var bb := b.possess("b", {"path": "B"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF, "fov": 40.0})
	b.cut(0.0, cam)
	var s := b.framing(cam, [{"binding": ba, "radius": 0.5}, {"binding": bb, "radius": 0.5}], 0.0, 4.0, params)
	s.channel_key(&"screen.x", 0.0, -0.3).channel_key(&"screen.y", 0.0, 0.1).channel_key(&"size", 0.0, 0.5) \
			.channel_key(&"yaw", 0.0, 30.0).channel_key(&"pitch", 0.0, 15.0)
	if damping > 0.0:
		s.channel_key(&"damping", 0.0, damping)
	return [b.build(), a, c]


func test_framing_screen_position_and_bounds() -> void:
	for space in ["world", "line", "target_forward"]:
		var r := _two_actor_framing({"yaw_space": space})
		var a: Node3D = r[1]
		var c: Node3D = r[2]
		var p := _player(r[0])
		p.seek(2.0)
		var xf := out_cam.global_transform
		var fov := out_cam.fov
		var aspect := p.context().aspect
		var g := CineRigFramingTrack.group_sphere([{"p": a.position, "r": 0.5, "w": 1.0},
				{"p": c.position, "r": 0.5, "w": 1.0}])
		var sp := project(xf, fov, aspect, g[0])
		near(sp.x, -0.3, 1e-3, space + ": centre on screen x")
		near(sp.y, 0.1, 1e-3, space + ": centre on screen y")
		for n in [a, c]:
			var q := project(xf, fov, aspect, n.position)
			ok(absf(q.x) < 1.0 and absf(q.y) < 1.0, space + ": target inside the frame " + str(q))
		var dist := -(xf.affine_inverse() * (g[0] as Vector3)).z   # view depth of the centre
		near(g[1] / (dist * tan(deg_to_rad(fov) * 0.5)), 0.5, 1e-3, space + ": group size")
		near(xf.basis.x.y, 0.0, 1e-4, space + ": level horizon")
		p.abort()
		for ch in tree.root.get_children():
			if ch != out_cam:
				tree.root.remove_child(ch)
				ch.free()


func test_framing_line_space_keeps_order() -> void:
	var r := _two_actor_framing({"yaw_space": "line"})
	var p := _player(r[0])
	# yaw 30 still keeps the first target left of the second
	p.seek(1.0)
	var xf := out_cam.global_transform
	var qa := project(xf, out_cam.fov, p.context().aspect, (r[1] as Node3D).position)
	var qb := project(xf, out_cam.fov, p.context().aspect, (r[2] as Node3D).position)
	ok(qa.x < qb.x, "first target on the left")
	p.abort()


func test_framing_fit_fov() -> void:
	var r := _two_actor_framing({"fit": "fov"})
	var seq: CineSequence = r[0]
	var sec: CineSection = seq.find_binding(&"cam").find_track("Rig Framing").sections[0]
	CineBuilder.add_key(sec.ensure_channel(&"distance"), 0.0, 12.0)
	var p := _player(seq)
	p.seek(1.0)
	var g := CineRigFramingTrack.group_sphere([{"p": (r[1] as Node3D).position, "r": 0.5, "w": 1.0},
			{"p": (r[2] as Node3D).position, "r": 0.5, "w": 1.0}])
	near(-(out_cam.global_transform.affine_inverse() * (g[0] as Vector3)).z, 12.0, 1e-3, "keeps the distance")
	near(g[1] / (12.0 * tan(deg_to_rad(out_cam.fov) * 0.5)), 0.5, 1e-3, "fov fits the size")
	p.abort()


func test_framing_damping_and_seek_reset() -> void:
	var r := _two_actor_framing({}, 0.5)
	var b: Node3D = r[2]
	var p := _player(r[0])
	_play_to(p, 1.0)
	var settled := out_cam.global_position
	b.position += Vector3(3, 0, 0)
	p.advance(DT)
	var lagged := out_cam.global_position
	var t := p.time
	p.abort()
	var q := _player(r[0])
	q.seek(t)
	var converged := out_cam.global_position
	ok(lagged.distance_to(converged) > 0.05, "playing: the camera lags behind the move")
	ok(lagged.distance_to(settled) > 1e-4, "but it starts to follow")
	q.abort()
	# Seek after the move: converged at once.
	var q2 := _player(r[0])
	q2.play()
	q2.advance(DT)
	q2.seek(t)
	near_v3(out_cam.global_position, converged, 1e-4, "a seek shows the converged value")
	q2.abort()


func test_framing_dead_zone_holds_still() -> void:
	var r := _two_actor_framing({"dead_zone": Vector2(0.3, 0.3)}, 0.2)
	var b: Node3D = r[2]
	var p := _player(r[0])
	_play_to(p, 1.0)
	var before := out_cam.global_position
	b.position += Vector3(0.05, 0, 0)   # a small drift, inside the dead zone
	p.advance(DT)
	var moved := out_cam.global_transform.basis.inverse() * (out_cam.global_position - before)
	near(moved.x, 0.0, 1e-4, "small drift: no sideways move")
	near(moved.y, 0.0, 1e-4, "small drift: no vertical move")
	p.abort()


func test_damping_off_in_editor_unless_simulated() -> void:
	var r := _two_actor_framing({}, 0.5)
	var b: Node3D = r[2]
	var p := _player(r[0])
	p.in_editor = true
	_play_to(p, 1.0)
	b.position += Vector3(3, 0, 0)
	p.advance(DT)
	var editor_pos := out_cam.global_position
	var t := p.time
	p.abort()
	var q := _player(r[0])
	q.in_editor = true
	q.seek(t)
	near_v3(editor_pos, out_cam.global_position, 1e-4, "editor preview: converged")
	q.abort()
	b.position -= Vector3(3, 0, 0)
	var s := _player(r[0])
	s.in_editor = true
	s.simulate_damping = true
	_play_to(s, 1.0)
	b.position += Vector3(3, 0, 0)
	s.advance(DT)
	var sim := out_cam.global_position
	s.abort()
	var q2 := _player(r[0])
	q2.in_editor = true
	q2.seek(t)
	ok(sim.distance_to(out_cam.global_position) > 0.05, "simulation preview: damped")
	q2.abort()


func test_framing_collide_with_ray_fn() -> void:
	var r := _two_actor_framing({"collide": true, "collide_margin": 0.0})
	var p := _player(r[0])
	p.seek(1.0)
	var free_pos := out_cam.global_position
	var g := CineRigFramingTrack.group_sphere([{"p": (r[1] as Node3D).position, "r": 0.5, "w": 1.0},
			{"p": (r[2] as Node3D).position, "r": 0.5, "w": 1.0}])
	var c: Vector3 = g[0]
	var wall: Vector3 = c.lerp(free_pos, 0.5)
	p.abort()
	var q := _player(r[0])
	q.camera_ray = func(from: Vector3, to: Vector3) -> Variant:
		return from.lerp(to, 0.5)
	q.seek(1.0)
	near_v3(out_cam.global_position, wall, 1e-3, "pulled in front of the obstacle")
	q.abort()


func test_rig_seek_equals_play() -> void:
	var hero := _actor("Hero", Vector3(1, 0, -2))
	_rail_scene()
	var b := CineBuilder.new(4.0, 30)
	var h := b.possess("hero", {"path": "Hero"})
	var rail := b.possess("rail", {"path": "Rail"})
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	var cam2 := b.spawn_camera("cam2", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.cut(2.0, cam2).blend_in(1.0)
	b.rail(cam, rail, 0.0, 4.0).channel_key(&"position", 0.0, 0.0).channel_key(&"position", 4.0, 1.0)
	b.look_at(cam, h, 0.0, 4.0)
	b.orbit(cam2, h, 0.0, 4.0).channel_key(&"yaw", 0.0, 0.0).channel_key(&"yaw", 4.0, 90.0)
	var seq := b.build()
	var p := _player(seq)
	_play_to(p, 2.6)
	var played := out_cam.global_transform
	var t := p.time
	p.abort()
	var q := _player(seq)
	q.seek(t)
	near_xf(out_cam.global_transform, played, 1e-5, "seek == play through a blend of rigged cameras")
	q.abort()
	ok(hero != null, "hero")


func test_rig_save_load_and_validate() -> void:
	var b := CineBuilder.new(2.0, 30)
	var cam := b.spawn_camera("cam")
	b.rig(cam, "Rig Framing", 0.0, 2.0)
	b.rig(cam, "Rig Rail", 0.0, 2.0)
	var seq := b.build()
	var path := "user://_rig_test.tres"
	eq(ResourceSaver.save(seq, path), OK, "save")
	var back: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var tr: CineTrack = back.find_binding(&"cam").find_track("Rig Framing")
	ok(tr is CineRigFramingTrack, "framing track loads")
	eq(tr.sections[0].params.get("fit"), "distance", "defaults kept")
	ok(not tr.validate(tr.sections[0], null).is_empty(), "no targets: error")
	var rl: CineTrack = back.find_binding(&"cam").find_track("Rig Rail")
	ok(not rl.validate(rl.sections[0], null).is_empty(), "no path: error")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
