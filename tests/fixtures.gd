extends RefCounted
## The standard test sequence (ROADMAP stage 1 completion): two boxes, two cameras, an event, a
## gate, plus a light property, a Time track section and an Attach section so every built-in
## track takes part. Used by the unit tests and by tests/build_test_sequences.gd for the scene.

const LENGTH := 6.0


## Scene nodes the sequence binds to: Box1, Box2, Light, GameCamera (current) under root.
static func make_nodes(root: Node) -> Dictionary:
	var box1 := MeshInstance3D.new()
	box1.name = "Box1"
	box1.mesh = BoxMesh.new()
	root.add_child(box1)
	var box2 := MeshInstance3D.new()
	box2.name = "Box2"
	box2.mesh = BoxMesh.new()
	box2.position = Vector3(0, 0, -3)
	root.add_child(box2)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3(0, 3, 0)
	root.add_child(light)
	var game_cam := Camera3D.new()
	game_cam.name = "GameCamera"
	game_cam.transform = _look(Vector3(0, 4, 8), Vector3.ZERO)
	root.add_child(game_cam)
	if game_cam.is_inside_tree():
		game_cam.make_current()
	return {"box1": box1, "box2": box2, "light": light, "game_camera": game_cam}


## Recorder sources for the standard sequence (cine_tools): the boxes, the light and the camera
## that renders `node`'s viewport. Used by the test scene and the golden regression test.
static func record_sources(root: Node, node: Node) -> Array:
	return [
		{name = "box1", target = root.get_node("Box1"), sampler = "transform"},
		{name = "box2", target = root.get_node("Box2"), sampler = "transform"},
		{name = "light", target = root.get_node("Light"), sampler = "property:light_energy"},
		{name = "light_color", target = root.get_node("Light"), sampler = "property:light_color"},
		{name = "camera", sampler = "camera", target = func() -> Object:
			return node.get_viewport().get_camera_3d() if node.is_inside_tree() else null},
	]


static func build_sequence() -> CineSequence:
	var b := CineBuilder.new(LENGTH, 30)
	var box1 := b.possess("box1", {path = "Box1", required = true})
	var box2 := b.possess("box2", {path = "Box2"})
	var light := b.possess("light", {path = "Light"})
	var cam_a := b.spawn_camera("cam_a", {fov = 50.0})
	var cam_b := b.spawn_camera("cam_b", {fov = 35.0})

	b.transform(box1) \
		.pos_key(0.0, Vector3(-2, 0, 0)) \
		.pos_key(2.0, Vector3(2, 0, 0), "in_out") \
		.pos_key(4.0, Vector3(2, 1, 2), "cubic") \
		.pos_key(6.0, Vector3(0, 0, 2)) \
		.rot_key(0.0, Vector3(0, 0, 0)) \
		.rot_key(3.0, Vector3(0, 180, 0), "in_out_sine") \
		.rot_key(6.0, Vector3(20, 270, 0))
	b.transform(box2) \
		.pos_key(0.0, Vector3(0, 0, -3)) \
		.pos_key(3.0, Vector3(0, 2, -3), "out_back") \
		.rot_key(0.0, Vector3.ZERO) \
		.rot_key(3.0, Vector3(0, 90, 45), "linear") \
		.quat_interp()
	b.property(light, "light_energy").key(0.0, 1.0).key(2.5, 4.0, "in_quad").key(5.0, 0.5)
	b.property(light, "light_color", TYPE_COLOR).key(0.0, Color.WHITE).key(5.0, Color(1, 0.5, 0.2), "linear")

	b.transform(cam_a).xf_key(0.0, _look(Vector3(0, 2, 6), Vector3.ZERO)) \
		.xf_key(3.0, _look(Vector3(3, 2, 5), Vector3.ZERO), "in_out")
	b.transform(cam_b).xf_key(0.0, _look(Vector3(-4, 1.5, 0), Vector3(0, 0.5, 0))) \
		.xf_key(6.0, _look(Vector3(-3, 3, 3), Vector3(0, 0.5, 0)), "linear")
	b.property(cam_b, "fov").key(2.5, 35.0).key(6.0, 25.0, "in_out")
	b.cut(0.0, cam_a).from_game(0.5, "in_out")
	b.cut(2.5, cam_b).blend_in(1.0, "in_out").blend_out(1.0, "in_out")

	# Attach box2 to box1 between 4.0 and 5.0, easing in over 0.5 s.
	var att := b.track(box2, "Attach").section(4.0, 5.0, {ease_in = 0.5})
	att.param("parent", &"box1").param("offset", Transform3D(Basis(), Vector3(0, 1.5, 0)))

	# Half speed between 1.0 and 1.5 sequence seconds.
	var time_tr := b.track(null, "Time").section(1.0, 1.5)
	time_tr.channel_key(&"scale", 1.0, 0.5, "constant")

	b.event(1.0, &"hello", {args = [1]})
	b.event(3.0, &"at_gate", {on_skip = true})
	b.event(5.5, &"pickup", {on_skip = true, args = ["key"]})
	b.marker(&"start", 0.0)
	b.marker(&"wait", 3.0, CineMarker.Kind.GATE)
	b.marker(&"late", 4.5)
	return b.build()


static func _look(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis(), from).looking_at(at, Vector3.UP)
