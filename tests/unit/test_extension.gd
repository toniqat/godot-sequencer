extends "res://tests/test_base.gd"
## Extension API (DESIGN_RUNTIME 6), from_current (4.4), Attach, Visibility, Spawn, Time world
## scope, Reference track and the evaluated hook (TOOLS 1), saving and loading.

const CounterTrack := preload("res://tests/support/counter_track.gd")
const FakeAdapter := preload("res://tests/support/fake_adapter.gd")
const DT := 1.0 / 30.0


func test_project_track_and_adapter() -> void:
	var made: Array = []
	CineRegistry.register_track(CounterTrack, {name = "Counter", menu = "Test/Counter", order = 10})
	CineRegistry.register_adapter(&"fake", func(node, _ctx):
		var a := FakeAdapter.new()
		a.node = node
		made.append(a)
		return a)
	ok(CineRegistry.track_names().has("Counter"), "listed")
	add_node(Node3D.new(), "Hero")
	var b := CineBuilder.new(2.0, 30)
	var hero := b.possess("hero", {path = "Hero", adapter = &"fake"})
	b.track(hero, "Counter").section(0.5, 2.0).key(0.5, "idle").key(1.0, "wave")
	var seq := b.build()
	eq(seq.find_binding(&"hero").tracks[0].type_name(), "Counter", "type_name from registry")
	var p := make_player(seq)
	p.seek(0.8)
	eq(made.size(), 1, "adapter made once")
	eq(made[0].pose, "idle", "track sees the adapter")
	p.seek(1.2)
	eq(made[0].pose, "wave", "later key")
	eq(made[0].seeks, 2, "seeked() on each seek")
	p.abort()
	ok(made[0].released, "cine_release on end")


## Built-in node tracks write to the node even when the binding has an adapter; project tracks and
## Event method calls get the adapter.
func test_node_tracks_on_adapter_binding() -> void:
	CineRegistry.register_track(CounterTrack, {name = "Counter", order = 10})
	var made: Array = []
	CineRegistry.register_adapter(&"fake", func(node, _ctx):
		var a := FakeAdapter.new()
		a.node = node
		made.append(a)
		return a)
	var n: Node3D = add_node(Node3D.new(), "Hero")
	n.position = Vector3(5, 0, 0)
	var b := CineBuilder.new(2.0, 30)
	var hero := b.possess("hero", {path = "Hero", adapter = &"fake"})
	b.transform(hero).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(2, 0, 0))
	b.property(hero, "visible", TYPE_BOOL).key(0.0, true).key(1.5, false)
	b.track(hero, "Counter").section(0.0, 2.0).key(0.0, "idle")
	var seq := b.build()
	seq.find_binding(&"hero").find_track("Transform").completion = CineTrack.Completion.RESTORE
	var p := make_player(seq)
	p.seek(1.0)
	near_v3(n.position, Vector3(1, 0, 0), 1e-4, "transform track moved the node")
	eq(made[0].pose, "idle", "project track still sees the adapter")
	p.seek(1.8)
	ok(not n.visible, "property track on the node")
	p.restore_all_captured()
	near_v3(n.position, Vector3(5, 0, 0), 1e-4, "restored on the node")
	ok(n.visible, "property restored")
	p.abort()


func test_missing_track_type_survives() -> void:
	var path := "user://cine_test/missing_type.tres"
	CineRegistry.register_track(CounterTrack, {name = "Counter"})
	var b := CineBuilder.new(2.0, 30)
	var hero := b.possess("hero", {path = "Hero"})
	var tb := b.track(hero, "Counter")
	tb.track.settings["pose_set"] = "daily"
	tb.section(0.0, 2.0).key(0.5, "wave")
	eq(b.save(path), OK, "saved")
	ok(not FileAccess.get_file_as_string(path).contains("counter_track.gd"), "file does not reference the handler script")
	# A project without the handler: the sequence still loads, the track is kept and skipped.
	CineRegistry.reset()
	var seq: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	ok(seq != null, "loads without the handler")
	var tr: CineTrack = seq.find_binding(&"hero").tracks[0]
	ok(tr.is_missing(), "marked missing")
	eq(tr.type_name(), "Counter", "type name kept")
	eq(tr.validate(tr.sections[0], null).size(), 1, "validator warns")
	add_node(Node3D.new(), "Hero")
	var p := make_player(seq)
	p.seek(1.0)
	ok(p.is_active(), "plays, skipping the missing track")
	p.abort()
	ResourceSaver.save(seq, path)
	var again: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var tr2: CineTrack = again.find_binding(&"hero").tracks[0]
	eq(tr2.settings.get("pose_set"), "daily", "settings survive a resave")
	eq(tr2.sections[0].items[0].value, "wave", "items survive a resave")


func test_custom_ease_override() -> void:
	CineRegistry.register_ease(&"in_out", func(u): return u * u)
	near(CineRegistry.apply_ease("in_out", 0.5), 0.25, 1e-9, "project overrides a default name")
	CineRegistry.reset()
	near(CineRegistry.apply_ease("in_out", 0.5), 0.5, 1e-9, "reset restores")


func test_from_current() -> void:
	var n := add_node(Node3D.new(), "Mover") as Node3D
	n.position = Vector3(10, 0, 0)
	var b := CineBuilder.new(3.0, 30)
	var m := b.possess("m", {path = "Mover"})
	var sec := b.track(m, "Transform").section(0.0, 3.0, {ease_in = 1.0, from_current = true})
	sec.channel_key(&"loc.x", 0.0, 0.0).channel_key(&"loc.x", 3.0, 0.0)
	var p := make_player(b.build())
	p.seek(0.0)
	near(n.position.x, 10.0, 1e-6, "starts at the captured value")
	p.seek(0.5)
	near(n.position.x, 5.0, 1e-6, "halfway through the ease in")
	p.seek(2.0)
	near(n.position.x, 0.0, 1e-6, "section value after the ease")
	p.abort()


func test_attach_visibility_spawn() -> void:
	var parent := add_node(Node3D.new(), "Parent") as Node3D
	parent.position = Vector3(5, 0, 0)
	var child := add_node(Node3D.new(), "Child") as Node3D
	var b := CineBuilder.new(3.0, 30)
	var pb := b.possess("parent", {path = "Parent"})
	var cb := b.possess("child", {path = "Child"})
	b.track(cb, "Attach").section(1.0, 2.0).param("parent", &"parent") \
		.param("offset", Transform3D(Basis(), Vector3(0, 1, 0)))
	b.visibility(cb).key(0.0, true).key(1.5, false)
	var marker_scene := PackedScene.new()
	var tmp := Node3D.new()
	tmp.name = "Marker"
	marker_scene.pack(tmp)
	tmp.free()
	var sp := b.spawn("marker", marker_scene)
	b.track(sp, "Spawn").section(0.5, 1.0).channel_key(&"spawned", 0.5, 1.0, "constant")
	var seq := b.build()
	seq.find_binding(&"marker").tracks[0].sections[0].channels[&"spawned"].value_type = CineChannel.ValueType.BOOL
	var p := make_player(seq)
	p.seek(1.2)
	near_v3(child.global_position, Vector3(5, 1, 0), 1e-5, "attached to the parent with offset")
	eq(child.visible, true, "visible before key")
	p.seek(1.6)
	eq(child.visible, false, "hidden after key")
	var inst: Node = p.context().spawned[&"marker"]
	ok(not inst.is_inside_tree(), "spawn outside its section")
	p.seek(0.7)
	ok(inst.is_inside_tree(), "spawn inside its section")
	p.abort()
	ok(not is_instance_valid(inst) or not inst.is_inside_tree(), "freed on abort")


func test_time_world_scope() -> void:
	var b := CineBuilder.new(2.0, 30)
	var tt := b.track(null, "Time")
	tt.track.scope = "world"
	tt.section(0.5, 1.5).channel_key(&"scale", 0.5, 0.25, "constant")
	var p := make_player(b.build())
	var got: Array = []
	p.time_scale_sink = func(s): got.append(s)
	p.play()
	for i in 70:
		p.advance(DT)
	ok(got.has(0.25), "slow motion sent")
	eq(got[-1], 1.0, "reset to 1 at the end")


func test_reference_track_and_evaluated_hook() -> void:
	var b := CineBuilder.new(1.0, 30)
	var r := b.track(null, "Reference")
	var sec := r.section(0.0, 1.0)
	sec.channel_key(&"pos.x", 0.0, 0.0, "linear").channel_key(&"pos.x", 1.0, 3.0)
	var seq := b.build()
	var ref: CineReferenceTrack = seq.master_tracks[0]
	near(ref.sample_all(0.5)[&"pos.x"], 1.5, 1e-9, "sample_all")
	var p := make_player(seq)
	var seen: Array = []
	p.evaluated.connect(func(t, _ctx): seen.append(t))
	p.play()
	p.advance(DT)
	eq(seen.size(), 2, "evaluated after each evaluation")


func test_save_load_roundtrip_and_authored() -> void:
	var path := "user://cine_test/roundtrip.tres"
	var b := CineBuilder.new(2.0, 24)
	var box := b.possess("box", {path = "Box"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(1, 2, 3), "in_out_sine")
	b.event(1.0, &"e", {on_skip = true})
	b.marker(&"g", 1.0, CineMarker.Kind.GATE)
	eq(b.save(path), OK, "saved")
	var seq: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	ok(seq != null, "loaded")
	eq(seq.fps, 24, "fps")
	var tr: CineTransformTrack = seq.find_binding(&"box").tracks[0]
	near(tr.sections[0].channels[&"loc.z"].sample(1.0), 1.5, 1e-9, "keys survive (in_out_sine midpoint)")
	eq(seq.markers[0].kind, CineMarker.Kind.GATE, "marker kind")
	eq(seq.master_tracks[0].sections[0].items[0].name, &"e", "event item")
	seq.authored = true
	ResourceSaver.save(seq, path)
	var b2 := CineBuilder.new(1.0, 30)
	expect_error("was edited in the editor (authored); not overwriting")
	eq(b2.save(path), ERR_ALREADY_EXISTS, "builder refuses an authored file")
	eq(b2.save(path, true), OK, "force overwrites")


func test_unknown_properties_kept() -> void:
	var path := "user://cine_test/extra.tres"
	var t := CinePropertyTrack.new()
	t.set("future_field", 42)
	eq(t._extra.get(&"future_field"), 42, "unknown property stored in _extra")
	var seq := CineSequence.new()
	seq.master_tracks.append(t)
	ResourceSaver.save(seq, path)
	var back: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	eq(back.master_tracks[0]._extra.get(&"future_field"), 42, "survives save / load")


func test_builtin_samplers() -> void:
	ok(CineRegistry.sampler_names().has(&"transform") and CineRegistry.sampler_names().has(&"camera"), "listed")
	var n: Node3D = add_node(Node3D.new(), "N")
	n.position = Vector3(1, 2, 3)
	n.rotation_degrees = Vector3(0, 90, 0)
	n.scale = Vector3(2, 2, 2)
	var t: Dictionary = CineRegistry.sampler(&"transform").call(n)
	near_v3(t.pos, Vector3(1, 2, 3), 1e-6, "pos")
	near(absf(t.rot.dot(Quaternion(Vector3.UP, PI / 2))), 1.0, 1e-6, "rot")
	near_v3(t.scale, Vector3(2, 2, 2), 1e-5, "scale")
	var cam: CineCamera = add_node(CineCamera.new(), "Cam")
	cam.fov = 42.0
	cam.aperture = 0.3
	var c: Dictionary = CineRegistry.sampler(&"camera").call(cam)
	eq(c.fov, 42.0, "CineCamera fov")
	near(c.aperture, 0.3, 1e-6, "CineCamera aperture")
	var c3: Camera3D = add_node(Camera3D.new(), "C3")
	c3.fov = 33.0
	var d: Dictionary = CineRegistry.sampler(&"camera").call(c3)
	ok(d.fov == 33.0 and not d.has("aperture"), "Camera3D")
	var p: Dictionary = CineRegistry.sampler(&"property:position:y").call(n)
	eq(p["position:y"], 2.0, "property sampler")
	ok(not CineRegistry.sampler(&"nope").is_valid(), "unknown sampler")
	CineRegistry.register_sampler(&"mine", func(o): return {"v": 1.0})
	eq(CineRegistry.sampler(&"mine").call(n), {"v": 1.0}, "project sampler")
	CineRegistry.reset()
	ok(not CineRegistry.sampler(&"mine").is_valid() and CineRegistry.sampler(&"transform").is_valid(),
			"reset keeps built-ins")
