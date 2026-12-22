extends "res://tests/test_base.gd"
## Marker groups and their list, markers in the ruler, camera cuts at the picked frame.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const MarkersPopup := preload("res://addons/cine_sequencer/editor/markers_popup.gd")
const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")
const FakeHost := preload("res://tests/support/fake_host.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


func _host() -> FakeHost:
	var seq := CineBuilder.new(10.0, 30).build()
	var host := FakeHost.new()
	tree.root.add_child(host)
	host.setup(seq, ur)
	var tl := TimelineView.new()
	tl.host = host
	tl.size = Vector2(1000, 600)
	host.add_child(tl)
	host.timeline = tl
	return host


func test_groups() -> void:
	var host := _host()
	var seq: CineSequence = host.sequence
	var cmd = host.cmd
	var a: CineMarker = cmd.add_marker(1.0)
	var b: CineMarker = cmd.add_marker(2.0)
	eq(seq.marker_group_names(), [&""], "the default group")
	var g: StringName = cmd.add_marker_group("Group", [b])
	eq([g, b.group, a.group], [&"Group 1", &"Group 1", &""], "a new group takes the marker")
	cmd.set_marker_group_visible(g, false)
	eq(seq.shown_markers(), [a], "hidden with its group")
	eq(host.timeline.nav_times(false, false, true), [1.0], "no jump to a hidden marker")
	ok(host.timeline.hit(Vector2(host.timeline.x_of(2.0), 40)).kind != "marker", "not clickable")
	ok(cmd.rename_marker_group(g, "Beats"), "renamed")
	eq([b.group, seq.marker_group_visible(&"Beats")], [&"Beats", false], "with its markers and state")
	ok(not cmd.rename_marker_group(&"Beats", ""), "not to nothing")
	cmd.remove_marker_group(&"Beats")
	eq([b.group, seq.marker_group_names()], [&"", [&""]], "its markers go to the default group")
	ur.undo()
	eq(b.group, &"Beats", "undo")
	cmd.set_marker_group_visible(&"", false)
	var c: CineMarker = cmd.add_marker(3.0)
	ok(seq.shown_markers().has(c), "adding a marker shows the default group again")
	var path := "user://test_markers.tres"
	ResourceSaver.save(seq, path)
	var l := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
	ok(not l.marker_group_visible(&"Beats") and l.markers[1].group == &"Beats", "saved")
	DirAccess.remove_absolute(path)


func test_gate_of_a_hidden_group_still_holds() -> void:
	var host := _host()
	host.cmd.add_marker(1.0, CineMarker.Kind.GATE, &"wait")
	host.cmd.set_marker_group_visible(&"", false)
	eq(host.sequence.shown_markers(), [], "hidden")
	ok(host.sequence.find_marker(&"wait").is_gate(), "still a gate of the sequence")


func test_popup_tree() -> void:
	var host := _host()
	var cmd = host.cmd
	var a: CineMarker = cmd.add_marker(1.0)
	var b: CineMarker = cmd.add_marker(2.0)
	var g: StringName = cmd.add_marker_group("Group", [b])
	var pop := MarkersPopup.new()
	pop.host = host
	host.add_child(pop)
	pop.fill()
	var groups := pop.tree.get_root().get_children()
	eq(groups.map(func(x): return x.get_text(1)), ["(Default)", "Group 1"], "groups")
	eq(groups[0].get_child(0).get_text(1), "marker1", "its marker")
	eq([groups[0].get_child(0).get_text(2), groups[0].get_child(0).get_text_alignment(2)], ["30", HORIZONTAL_ALIGNMENT_RIGHT],
			"the frame at the right")
	host.sel.select_marker(b)
	pop.toggle_eye(g)
	ok(not host.sequence.shown_markers().has(b) and host.sel.markers.is_empty(), "the eye hides the group")
	pop.toggle_eye(g)
	pop.toggle_eye(a)
	eq(host.sequence.shown_markers(), [b], "the eye of one marker")
	ok(pop.item_of(b) != null and pop.item_of(g) != null, "rows by what they stand for")
	ok(Toolbar.marker_icon(Color.WHITE, 1.0).get_width() == 16, "marker icon")


func test_flags_in_the_ruler() -> void:
	var host := _host()
	var tl: Control = host.timeline
	var m: CineMarker = host.cmd.add_marker(2.0)
	host.time = 5.0
	eq(tl.hit(Vector2(tl.x_of(2.0) + 3, 5)).kind, "marker", "the flag at the top of the ruler")
	eq(tl.hit(Vector2(tl.x_of(2.0) + 3, 24)).kind, "ruler", "below it the ruler")
	eq(tl.hit(Vector2(tl.x_of(2.0), 40)).get("marker"), m, "the strip as before")
	host.time = 2.0
	eq(tl.hit(Vector2(tl.x_of(2.0) + 3, 5)).kind, "ruler", "the playhead's head comes first")
	host.time = 5.0
	var name_rect: Rect2 = tl.marker_name_rect(m)
	ok(name_rect.position.x > tl.x_of(2.0) + 8.0 and name_rect.size.x > 10.0, "the name right of the flag")
	eq(tl.hit(Vector2(name_rect.get_center().x, 5)).get("marker"), m, "clickable too")
	host.cmd.add_marker(2.2)
	ok(tl.marker_name_rect(m).end.x < tl.x_of(2.2), "cut off at the next marker")
	host.picked_time = 3.0
	tl.queue_redraw()
	await tree.process_frame


func test_click_picks_the_frame() -> void:
	var host := _host()
	var tl: Control = host.timeline
	var click := func(button: int, x: float) -> void:
		for pressed in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = button
			e.position = Vector2(x, 300)
			e.pressed = pressed
			tl._gui_input(e)
	click.call(MOUSE_BUTTON_RIGHT, tl.x_of(4.0))
	near(host.picked_time, 4.0, 1e-3, "picked")
	near(host.time, 0.0, 1e-6, "the playhead stays")
	click.call(MOUSE_BUTTON_LEFT, tl.x_of(2.0))
	near(host.picked_time, 2.0, 1e-3, "a left click picks too")
	near(host.time, 0.0, 1e-6, "the playhead stays")


func test_only_the_playhead_scrubs() -> void:
	var host := _host()
	var tl: Control = host.timeline
	var press := func(p: Vector2, on: bool) -> void:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p
		e.pressed = on
		tl._gui_input(e)
	var move := func(p: Vector2) -> void:
		var e := InputEventMouseMotion.new()
		e.position = p
		tl._gui_input(e)
	var x: float = tl.x_of(1.0)
	host.time = 1.0
	# The ruler: the picked frame follows the mouse.
	press.call(Vector2(tl.x_of(3.0), 5), true)
	move.call(Vector2(tl.x_of(4.0), 5))
	press.call(Vector2(tl.x_of(4.0), 5), false)
	near(host.time, 1.0, 1e-6, "a ruler drag leaves the playhead")
	near(host.picked_time, 4.0, 1e-3, "and moves the picked frame")
	# The head, then the line over the rows, grabbed 2 px off: no jump on the press.
	for y in [5.0, 300.0]:
		host.time = 1.0
		press.call(Vector2(x + 2, y), true)
		near(host.time, 1.0, 1e-6, "a press does not move it")
		move.call(Vector2(x + 102, y))
		press.call(Vector2(x + 102, y), false)
		near(host.time, 2.0, 1e-6, "dragged (y %d)" % y)
	near(host.picked_time, 4.0, 1e-3, "the picked frame stays")
	# Frame by frame: the playhead does not snap to itself.
	host.time = 1.0
	press.call(Vector2(x, 5), true)
	move.call(Vector2(tl.x_of(1.0 + 1.0 / 30.0), 5))
	press.call(Vector2(x, 5), false)
	near(host.time, 1.0 + 1.0 / 30.0, 1e-4, "one frame")
	# A key on the playhead is dragged, not the playhead.
	var cam: CineBinding = host.cmd.add_camera(0.0, Transform3D.IDENTITY)
	host.time = 0.0
	var ri: int = host.rows.index_of_track(cam.find_track("Transform"))
	var k: Dictionary = tl.row_keys(ri)[0]
	var h: Dictionary = tl.hit(Vector2(k.x, k.y))
	ok(h.kind == "key" and not tl.on_playhead(Vector2(k.x, k.y), h), "the key comes first")


func test_cuts() -> void:
	var host := _host()
	var seq: CineSequence = host.sequence
	var cmd = host.cmd
	var c1: CineBinding = cmd.add_camera(0.0, Transform3D.IDENTITY)
	var cuts := seq.find_master("Camera Cut")
	var scene_cam: CineBinding = cmd.make_possess("Shot camera", NodePath("Shot camera"))
	ok(not seq.bindings.has(scene_cam), "not added yet")
	var cut: CineSection = cmd.add_cut(cuts, 8.5, scene_cam)
	near(cuts.sections[0].end, 8.5, 1e-6, "the cut before ends there")
	near(cut.end, 10.0, 1e-6, "the new one takes the rest")
	ok(seq.bindings.has(scene_cam), "its camera is bound")
	eq(cmd.add_cut(cuts, 8.5, c1), null, "one cut a frame")
	eq(host.timeline.camera_name(cut.params.camera), "Shot camera", "the camera's name on the thumbnail")
	ur.undo()
	ok(not seq.bindings.has(scene_cam) and is_equal_approx(cuts.sections[0].end, 10.0), "one undo step")
	cmd.set_cut_camera(cuts.sections[0], scene_cam)
	eq(cuts.sections[0].params.camera, scene_cam.id, "another camera for a cut")
	ok(seq.bindings.has(scene_cam), "bound with it")
	var n := Node3D.new()
	n.name = "Renamed"
	host.add_child(n)
	host.nodes[scene_cam.id] = n
	eq(host.timeline.camera_name(scene_cam.id), "Renamed", "the node's name when it is there")


func test_playhead_line_in_the_curve_view() -> void:
	var host := _host()
	var cv: Control = load("res://addons/cine_sequencer/editor/curve_view.gd").new()
	cv.host = host
	cv.tl = host.timeline
	cv.size = Vector2(1000, 300)
	host.add_child(cv)
	host.time = 1.0
	var x: float = host.timeline.x_of(1.0)
	for on in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = Vector2(x + (0.0 if on else 100.0), 100)
		e.pressed = on
		if not on:
			var m := InputEventMouseMotion.new()
			m.position = e.position
			cv._gui_input(m)
		cv._gui_input(e)
	near(host.time, 2.0, 1e-6, "scrubbed")
