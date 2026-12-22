extends "res://tests/test_base.gd"
## Editor data code without the editor: commands (undo / redo with a plain UndoRedo), key helpers,
## row layout, selection and clipboard.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


func _seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var box := b.possess("box", {path = "Box"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(4, 0, 0))
	b.property(box, "scale", TYPE_VECTOR3).key(0.0, Vector3.ONE).key(1.0, Vector3(2, 2, 2))
	b.event(1.5, &"ping")
	b.marker(&"gate", 3.0, CineMarker.Kind.GATE)
	return b.build()


func _cmd(seq: CineSequence) -> Commands:
	return Commands.new(ur, seq)


func test_snapshot_undo_redo() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var b := seq.bindings[0]
	cmd.rename(b, "Crate")
	eq(b.name, "Crate", "renamed")
	ok(cmd.dirty.has(seq), "dirty after edit")
	ur.undo()
	eq(b.name, "box", "undo rename")
	ur.redo()
	eq(b.name, "Crate", "redo rename")
	# No change: no action.
	var before := ur.get_history_count()
	cmd.begin("noop")
	cmd.touch(b)
	ok(not cmd.commit(), "unchanged commit returns false")
	eq(ur.get_history_count(), before, "no history entry for a no-op")


func test_add_remove_binding_and_track() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var nb := cmd.add_possess("Lamp", NodePath("Lamp"))
	eq(seq.bindings.size(), 2, "binding added")
	eq(String(nb.id), "lamp", "id from name")
	var nb2 := cmd.add_possess("Lamp", NodePath("Other/Lamp"))
	eq(String(nb2.id), "lamp_2", "unique id")
	var tr := cmd.add_track(nb, "Property", {property = "light_energy", value_type = TYPE_FLOAT})
	ok(tr is CinePropertyTrack, "property track")
	ok(tr.id != &"", "track id assigned")
	eq(tr.sections.size(), 1, "value track gets a full section")
	near(tr.sections[0].end, 4.0, 1e-6, "section over the sequence")
	ur.undo()
	eq(nb.tracks.size(), 0, "undo add track")
	ur.undo()
	ur.undo()
	eq(seq.bindings.size(), 1, "undo add bindings")
	ur.redo()
	eq(seq.bindings.size(), 2, "redo add binding")
	cmd.remove_binding(seq.bindings[1])
	eq(seq.bindings.size(), 1, "removed")
	ur.undo()
	eq(seq.bindings.size(), 2, "undo remove")
	# Master track and project track.
	var ev := cmd.add_track(null, "Event")
	ok(seq.master_tracks.has(ev), "master event track")
	cmd.move_binding(seq.bindings[1], -1)
	eq(String(seq.bindings[0].id), "lamp", "moved up")


func test_add_camera_and_cut() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var cam := cmd.add_camera(0.0, Transform3D(Basis(), Vector3(0, 1, 5)), 40.0)
	var cam2 := cmd.add_camera(2.0, Transform3D.IDENTITY)
	var cuts := seq.find_master("Camera Cut")
	ok(cuts != null, "cut track made")
	eq(cuts.sections.size(), 2, "two cuts")
	near(cuts.sections[0].end, 2.0, 1e-6, "first cut shortened")
	eq(cuts.sections[1].params.camera, cam2.id, "second cut camera")
	var p := make_player(seq)
	p.seek(1.0)
	var node: Node = p.context().target(cam.id)
	ok(node is CineCamera, "camera spawned")
	near_v3(node.global_position, Vector3(0, 1, 5), 1e-4, "camera keyed transform")
	near(node.fov, 40.0, 1e-4, "fov keyed")
	eq(p.context().camera_binding, cam.id, "cut 1 active")
	p.seek(3.0)
	eq(p.context().camera_binding, cam2.id, "cut 2 active")
	ur.undo()
	eq(cuts.sections.size(), 1, "undo second camera")
	near(cuts.sections[0].end, 4.0, 1e-6, "first cut restored")


func test_key_property_and_transform() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var b := seq.bindings[0]
	var tr := cmd.key_property(b, "light_energy", 2.5, 1.0)
	ok(tr != null and String(tr.property) == "light_energy", "track created")
	eq(tr.value_type, TYPE_FLOAT, "type from value")
	var c: CineChannel = tr.sections[0].channels[&"value"]
	eq(c.key_count(), 1, "one key")
	eq(c.interps[0], CineChannel.Interp.CUBIC, "new keys are cubic")
	cmd.key_property(b, "light_energy", 3.0, 1.0)
	eq(c.key_count(), 1, "same time replaces")
	near(c.values[0], 3.0, 1e-9, "value replaced")
	cmd.key_property(b, "visible", false, 2.0)
	var vt := cmd.find_property_track(b, "visible")
	eq(vt.sections[0].channels[&"value"].value_type, CineChannel.ValueType.BOOL, "bool channel")
	eq(vt.sections[0].channels[&"value"].interps[0], CineChannel.Interp.CONSTANT, "bool constant")
	# Transform: rotation stays continuous.
	var xf := Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(170), 0)), Vector3(1, 2, 3))
	var tt := cmd.key_transform(b, xf, 3.0)
	var s: CineSection = tt.sections[0]
	var lt := s.local_time(3.0)
	near(s.channels[&"loc.y"].sample(lt), 2.0, 1e-6, "loc keyed")
	near(s.channels[&"rot.y"].sample(lt), 170.0, 1e-3, "rot keyed")
	var xf2 := Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(-170), 0)), Vector3(1, 2, 3))
	cmd.key_transform(b, xf2, 3.5, ["rot"])
	near(s.channels[&"rot.y"].sample(s.local_time(3.5)), 190.0, 1e-3, "rotation unwrapped (-170 -> 190)")
	# Key outside every section stretches the nearest one, content stays in place.
	var pt := cmd.find_property_track(b, "scale")
	var ps: CineSection = pt.sections[0]
	cmd.begin("x")
	cmd.touch(ps)
	ps.start = 1.0
	ps.clip_in = 1.0
	cmd.commit()
	var before: float = ps.channels[&"x"].sample(ps.local_time(1.0))
	cmd.key_values(pt, 0.5, {&"x": 5.0})
	near(ps.start, 0.5, 1e-9, "section stretched")
	near(ps.channels[&"x"].sample(ps.local_time(1.0)), before, 1e-6, "existing keys in place")
	near(ps.channels[&"x"].sample(ps.local_time(0.5)), 5.0, 1e-6, "new key value")


func test_move_keys_and_items() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	var k := Selection.key(tt, s, 2.0)
	cmd.begin("Move keys")
	cmd.move_keys_live([k], 0.25)
	var moved := cmd.move_keys_live([k], 0.5)
	cmd.commit()
	near(moved[0].t, 2.5, 1e-9, "moved key time")
	eq(KeyOps.find_key(s.channels[&"loc.x"], 2.0), -1, "old time empty")
	ok(KeyOps.find_key(s.channels[&"loc.x"], 2.5) >= 0, "every channel moved")
	ok(KeyOps.find_key(s.channels[&"loc.z"], 2.5) >= 0, "every channel moved (z)")
	ur.undo()
	ok(KeyOps.find_key(s.channels[&"loc.x"], 2.0) >= 0, "undo move")
	# Two keys of one channel moved past each other keep both.
	var k0 := Selection.key(tt, s, 0.0)
	cmd.begin("Move")
	cmd.move_keys_live([k0, k], 2.0)
	cmd.commit()
	eq(s.channels[&"loc.x"].key_count(), 2, "both keys kept")
	near(s.channels[&"loc.x"].times[1], 4.0, 1e-9, "second key moved")
	ur.undo()
	# Alt drag copies.
	cmd.begin("Dup")
	cmd.move_keys_live([k], 1.0, true)
	cmd.commit()
	eq(s.channels[&"loc.x"].key_count(), 3, "duplicated key")
	# Items.
	var ev := seq.find_master("Event")
	var es: CineSection = ev.sections[0]
	var it_t: float = es.items[0].t
	cmd.begin("Move item")
	cmd.move_keys_live([Selection.key(ev, es, it_t, &"", true)], -0.5)
	cmd.commit()
	near(KeyOps.to_seq(es, es.items[0].t), 1.0, 1e-6, "item moved")
	eq(es.items[0].name, &"ping", "item data kept")
	cmd.delete_keys([Selection.key(ev, es, es.items[0].t, &"", true)])
	eq(es.items.size(), 0, "item deleted")
	ur.undo()
	eq(es.items.size(), 1, "undo delete item")


func test_interp_and_delete_selection() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	cmd.set_interp([Selection.key(tt, s, 0.0)], CineChannel.Interp.EASE, "out_back")
	eq(s.channels[&"loc.x"].interps[0], CineChannel.Interp.EASE, "ease set")
	eq(s.channels[&"loc.x"].eases[0], "out_back", "ease name")
	var only_x := Selection.key(tt, s, 0.0, &"loc.x")
	cmd.set_interp([only_x], CineChannel.Interp.CONSTANT)
	eq(s.channels[&"loc.x"].interps[0], CineChannel.Interp.CONSTANT, "channel key only")
	eq(s.channels[&"loc.y"].interps[0], CineChannel.Interp.EASE, "other channel untouched")
	var sel := Selection.new()
	sel.keys = [Selection.key(tt, s, 2.0)]
	sel.markers = [seq.markers[0]]
	sel.sections = [seq.bindings[0].find_track("Property").sections[0]]
	cmd.delete_selection(sel)
	eq(seq.markers.size(), 0, "marker deleted")
	eq(seq.bindings[0].find_track("Property").sections.size(), 0, "section deleted")
	eq(s.channels[&"loc.x"].key_count(), 1, "key deleted")
	ur.undo()
	eq(seq.markers.size(), 1, "undo marker")
	eq(s.channels[&"loc.x"].key_count(), 2, "undo key")
	sel.prune(seq)
	eq(sel.keys.size(), 1, "prune keeps live keys")


func test_sections_live_edits() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var pt := seq.bindings[0].find_track("Property")
	var s: CineSection = pt.sections[0]
	var v_at_1: float = s.channels[&"x"].sample(s.local_time(1.0))
	cmd.begin("Resize")
	cmd.resize_section_live(s, -1, 0.3)
	cmd.resize_section_live(s, -1, 0.5)
	cmd.commit()
	near(s.start, 0.5, 1e-9, "start trimmed")
	near(s.clip_in, 0.5, 1e-9, "clip_in follows")
	near(s.channels[&"x"].sample(s.local_time(1.0)), v_at_1, 1e-9, "content in place")
	cmd.begin("Ease")
	cmd.ease_section_live(s, -1, 1.0)
	cmd.commit()
	cmd.begin("Ease out")
	cmd.ease_section_live(s, 1, s.end - 0.25)
	cmd.commit()
	near(s.ease_in, 0.5, 1e-9, "ease in")
	near(s.ease_out, 0.25, 1e-9, "ease out")
	cmd.begin("Move")
	cmd.move_sections_live([s], 1.0, 1)
	cmd.commit()
	near(s.start, 1.5, 1e-9, "moved")
	eq(s.row, 1, "row")
	ur.undo()
	near(s.start, 0.5, 1e-9, "undo move")
	var ns := cmd.add_section(pt, 3.0, 0)
	near(ns.end, 4.0, 1e-9, "new section clipped to the sequence")
	cmd.begin("cancel")
	cmd.move_sections_live([ns], 5.0)
	cmd.cancel()
	near(ns.start, 3.0, 1e-9, "cancel reverts")


func test_markers() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var m := cmd.add_marker(1.0)
	eq(String(m.name), "marker1", "marker name")
	eq(seq.markers[0], m, "sorted first")
	cmd.begin("Move marker")
	cmd.move_markers_live([m], 2.5)
	cmd.commit()
	eq(seq.markers[1], m, "re-sorted after move")
	cmd.rename(m, "intro")
	eq(seq.find_marker(&"intro"), m, "rename")
	ur.undo()
	ur.undo()
	near(m.time, 1.0, 1e-9, "undo move")


func test_copy_paste() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	var clip := Commands.copy_keys([Selection.key(tt, s, 0.0), Selection.key(tt, s, 2.0)])
	eq(clip.size(), 2, "copied")
	var pasted := cmd.paste_keys(clip, 1.0)
	eq(pasted.size(), 2, "pasted")
	eq(s.channels[&"loc.x"].key_count(), 4, "keys added at 1 and 3")
	near(s.channels[&"loc.x"].sample(3.0), 4.0, 1e-6, "pasted value")
	# Paste on another binding's track of the same type when the source is gone.
	var b2 := cmd.add_possess("Other", NodePath("Other"))
	var t2 := cmd.add_track(b2, "Transform")
	cmd.remove_track(tt)
	var p2 := cmd.paste_keys(clip, 0.0, t2)
	eq(p2.size(), 2, "pasted on fallback")
	eq(t2.sections[0].channels[&"loc.x"].key_count(), 2, "fallback keys")


func test_rows_layout() -> void:
	var seq := _seq()
	var rows := Rows.new()
	rows.build(seq)
	eq(rows.rows[0].track, seq.master_tracks[0], "master track")
	eq(rows.rows[1].kind, "binding", "binding row")
	eq(rows.rows.size(), 4, "event, binding, 2 tracks")
	var tt := seq.bindings[0].find_track("Transform")
	rows.expanded[tt] = true
	rows.build(seq)
	eq(rows.rows.size(), 7, "transform groups shown (3)")
	eq(rows.rows[3].kind, "group", "group row")
	eq(rows.rows[3].label, "Position", "loc is shown as Position")
	eq(rows.rows[4].label, "Rotation", "second group")
	eq(rows.rows[3].channels, [&"loc.x", &"loc.y", &"loc.z"], "channels of the group")
	rows.expanded[Rows.group_key(tt, "Position")] = true
	rows.build(seq)
	eq(rows.rows.size(), 10, "X, Y, Z under Position")
	eq(rows.rows[4].channel, &"loc.x", "first channel row, stored name kept")
	eq(rows.rows[4].label, "X", "channel label")
	eq(rows.rows[4].depth, rows.rows[3].depth + 1, "channel under its group")
	eq(rows.index_of_track(tt), 2, "track row")
	eq(rows.index_of_track(tt, &"loc.y"), 5, "channel row")
	rows.collapsed[seq.bindings[0]] = true
	rows.build(seq)
	eq(rows.rows.size(), 2, "binding collapsed")
	var i := rows.row_at(rows.rows[1].y + 1.0)
	eq(i, 1, "row_at")
	seq.bindings[0].find_track("Property").sections[0].row = 2
	rows.collapsed.clear()
	rows.build(seq)
	var r: Dictionary = rows.rows[rows.index_of_track(seq.bindings[0].find_track("Property"))]
	eq(r.lanes, 3, "three lanes")


func test_editor_saves_authored() -> void:
	var seq := _seq()
	var path := "user://test_authored.tres"
	seq.authored = true
	ResourceSaver.save(seq, path)
	var b := CineBuilder.new(1.0, 30)
	expect_error("was edited in the editor (authored); not overwriting")
	ok(b.save(path) != OK, "builder refuses an authored file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- preview nodes in the scene ---------------------------------------------------------------------

const Preview := preload("res://addons/cine_sequencer/editor/preview.gd")


func _packed_names(root: Node) -> Array:
	var ps := PackedScene.new()
	ps.pack(root)
	var st := ps.get_state()
	var names := []
	for i in st.get_node_count():
		names.append(String(st.get_node_name(i)))
	return names


func test_preview_nodes_owned_between_saves() -> void:
	var root := add_node(Node3D.new(), "World")
	var box := Node3D.new()
	box.name = "Box"
	root.add_child(box)
	box.owner = root
	var stand_in := PackedScene.new()
	var body := Node3D.new()
	body.name = "Body"
	stand_in.pack(body)
	body.free()
	var b := CineBuilder.new(4.0, 30)
	var cam := b.spawn_camera("cam_a")
	b.transform(cam).pos_key(0.0, Vector3(0, 1, 5))
	b.track(cam, "Spawn").section(1.0, 3.0).channel_key(&"spawned", 1.0, 1.0, "constant")
	var hero := b.possess("hero", {preview = stand_in})
	b.transform(hero).pos_key(0.0, Vector3.ZERO)
	var seq := b.build()

	var pv := Preview.new()
	pv.open(seq, root, null)
	pv.seek(2.0)
	var cam_node := pv.node_of(cam.id)
	var hero_node := pv.node_of(hero.id)
	ok(cam_node != null and hero_node != null, "spawnable and stand-in resolved")
	eq(pv.player.owner, root, "preview player owned by the scene root")
	eq(cam_node.owner, root, "spawned camera owned by the scene root")
	eq(hero_node.owner, root, "stand-in owned by the scene root")
	ok(pv.is_preview_node(cam_node) and pv.is_preview_node(pv.player), "preview nodes are known")
	ok(not pv.is_preview_node(box), "a scene node is not a preview node")

	# A Spawn track takes the node out of the tree (it loses its owner) and puts it back.
	pv.seek(0.5)
	ok(not cam_node.is_inside_tree(), "camera despawned")
	pv.seek(2.0)
	eq(cam_node.owner, root, "owner given back after a respawn")

	# Around a save: nothing of the preview is packed, then everything is owned again.
	pv.restore()
	pv.set_scene_owned(false)
	eq(_packed_names(root), ["World", "Box"], "only the scene's own nodes are packed")
	pv.set_scene_owned(true)
	pv.reapply()
	eq(cam_node.owner, root, "owned again after the save")
	eq(pv.player.owner, root, "player owned again after the save")

	var player := pv.player
	pv.shutdown()
	ok(player.get_parent() == null, "player out of the scene at once on close")
	eq(_packed_names(root), ["World", "Box"], "nothing left behind after close")


# --- timeline and outliner widgets with a stand-in host -------------------------------------------

const FakeHost := preload("res://tests/support/fake_host.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")


func _widgets(seq: CineSequence) -> FakeHost:
	var host := FakeHost.new()
	tree.root.add_child(host)
	host.setup(seq, ur)
	var tl := TimelineView.new()
	tl.host = host
	tl.size = Vector2(1000, 400)
	host.add_child(tl)
	host.timeline = tl
	var ol := Outliner.new()
	ol.host = host
	ol.size = Vector2(250, 400)
	host.add_child(ol)
	host.outliner = ol
	tl.t0 = 0.0
	tl.pps = 100.0
	return host


func _mouse(tl: Control, pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT, mods := {}) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.button_index = button
	e.pressed = pressed
	e.shift_pressed = mods.get("shift", false)
	e.ctrl_pressed = mods.get("ctrl", false)
	e.alt_pressed = mods.get("alt", false)
	e.double_click = mods.get("double", false)
	tl._gui_input(e)


func _move(tl: Control, pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	tl._gui_input(e)


func test_timeline_drag_keys() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	var ri: int = host.rows.index_of_track(tt)
	ok(ri >= 0, "transform row")
	var keys: Array = tl.row_keys(ri)
	eq(keys.size(), 2, "two aggregated keys on the transform row")
	var k2: Dictionary = keys[1]
	near(k2.x, 200.0, 1e-3, "key x at 2 s")
	var h: Dictionary = tl.hit(Vector2(k2.x, k2.y))
	eq(h.kind, "key", "hit key")
	# Drag the key at 2 s by +50 px (0.5 s), snapped to frames.
	_mouse(tl, Vector2(k2.x, k2.y), true)
	_move(tl, Vector2(k2.x + 20, k2.y))
	_move(tl, Vector2(k2.x + 50.4, k2.y))
	_mouse(tl, Vector2(k2.x + 50.4, k2.y), false)
	var c: CineChannel = tt.sections[0].channels[&"loc.x"]
	near(c.times[1], 2.5, 1e-6, "key moved to 2.5 s")
	eq(host.sel.keys.size(), 1, "moved key selected")
	near(host.sel.keys[0].t, 2.5, 1e-6, "selection follows")
	ur.undo()
	near(c.times[1], 2.0, 1e-6, "undo drag")
	# Box select both keys, starting left of the section (keys now at x 50 and 250).
	tl.t0 = -0.5
	_mouse(tl, Vector2(20, k2.y - 8), true)
	_move(tl, Vector2(150, k2.y))
	_move(tl, Vector2(270, k2.y + 8))
	_mouse(tl, Vector2(270, k2.y + 8), false)
	eq(host.sel.keys.size(), 2, "box selected two keys")
	# Starting on an unselected section body box-selects too.
	host.sel.clear()
	_mouse(tl, Vector2(240, k2.y - 3), true)
	_move(tl, Vector2(260, k2.y + 5))
	_mouse(tl, Vector2(260, k2.y + 5), false)
	eq(host.sel.keys.size(), 1, "box from a section body")
	eq(host.sel.sections.size(), 0, "section not selected by a box")
	tl.t0 = 0.0
	# Escape cancels a drag.
	_mouse(tl, Vector2(k2.x, k2.y), true)
	_move(tl, Vector2(k2.x + 100, k2.y))
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	tl._gui_input(esc)
	_mouse(tl, Vector2(k2.x + 100, k2.y), false)
	near(c.times[1], 2.0, 1e-6, "cancelled drag reverted")
	# The ruler picks a frame, the playhead stays.
	host.time = 0.0
	_mouse(tl, Vector2(150, 5), true)
	_mouse(tl, Vector2(150, 5), false)
	near(host.time, 0.0, 1e-6, "no scrub by a click")
	near(host.picked_time, 1.5, 1e-6, "picked")


func test_timeline_sections_and_markers() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var pt := seq.bindings[0].find_track("Property")
	var ri: int = host.rows.index_of_track(pt)
	var s: CineSection = pt.sections[0]
	var rect: Rect2 = tl._section_rect(ri, s)
	var y := rect.get_center().y
	# Right edge resize: 4 s -> 3 s.
	eq(tl.hit(Vector2(rect.end.x - 1, y)).kind, "edge", "right edge")
	_mouse(tl, Vector2(rect.end.x - 1, y), true)
	_move(tl, Vector2(rect.end.x - 50, y))
	_move(tl, Vector2(300, y))
	_mouse(tl, Vector2(300, y), false)
	near(s.end, 3.0, 1e-6, "resized end")
	# Ease in from the top left corner.
	rect = tl._section_rect(ri, s)
	eq(tl.hit(Vector2(rect.position.x + 1, rect.position.y + 1)).kind, "ease", "ease handle")
	_mouse(tl, Vector2(rect.position.x + 1, rect.position.y + 1), true)
	_move(tl, Vector2(30, rect.position.y + 1))
	_move(tl, Vector2(50, rect.position.y + 1))
	_mouse(tl, Vector2(50, rect.position.y + 1), false)
	near(s.ease_in, 0.5, 1e-6, "ease in")
	# Move the section body by +1 s: click selects, then drag.
	rect = tl._section_rect(ri, s)
	var body := Vector2(rect.position.x + 120, y)
	eq(tl.hit(body).kind, "section", "section body")
	host.sel.clear()
	_mouse(tl, body, true)
	_mouse(tl, body, false)
	eq(host.sel.sections, [s], "click selects the section")
	_mouse(tl, body, true)
	_move(tl, body + Vector2(50, 0))
	_move(tl, body + Vector2(100, 0))
	_mouse(tl, body + Vector2(100, 0), false)
	near(s.start, 1.0, 1e-6, "section moved")
	eq(host.sel.sections, [s], "section selected")
	# Marker: double click the strip adds one, drag moves it.
	var my := TimelineView.RULER_H + 5.0
	_mouse(tl, Vector2(120, my), true, MOUSE_BUTTON_LEFT, {"double": true})
	_mouse(tl, Vector2(120, my), false)
	eq(seq.markers.size(), 2, "marker added")
	var m: CineMarker = seq.markers[0]
	near(m.time, 1.2, 1e-6, "marker at 1.2 s")
	_mouse(tl, Vector2(120, my), true)
	_move(tl, Vector2(140, my))
	_move(tl, Vector2(170, my))
	_mouse(tl, Vector2(170, my), false)
	near(m.time, 1.7, 1e-6, "marker moved")
	# Right click (press and release in place) opens the context menu; keys go to the host.
	_mouse(tl, Vector2(500, 2), true, MOUSE_BUTTON_RIGHT)
	ok(not host.log.has("menu ruler"), "no menu on the right press")
	_mouse(tl, Vector2(500, 2), false, MOUSE_BUTTON_RIGHT)
	ok(host.log.has("menu ruler"), "ruler menu")
	var k := InputEventKey.new()
	k.keycode = KEY_SPACE
	k.pressed = true
	tl._gui_input(k)
	ok(host.log.has("key Space"), "keys forwarded")
	# Drawing does not error.
	tl.queue_redraw()
	host.outliner.queue_redraw()
	await tree.process_frame
	await tree.process_frame


func test_outliner_rows() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	var tt := seq.bindings[0].find_track("Transform")
	var ri: int = host.rows.index_of_track(tt)
	var btns: Array = ol.row_buttons(ri)
	eq(btns.map(func(b): return b.name), ["lock", "enable", "prev", "key", "next", "channels"], "Transform: toggles (no pin under a binding), keys, channels +")
	ok(btns[5].rect.end.x <= ol.size.x - Outliner.RIGHT_W, "channels + left of the right block")
	near(btns[0].rect.position.x, 2.0 + Outliner.BTN_STEP, 1e-6, "lock keeps its column without the pin")
	eq(Rows.tier(host.rows.rows[ri]), 1, "a track of a top level binding: second tier")
	ok(btns[0].rect.end.x <= Outliner.LEFT_W, "toggles in the left block")
	var pbtns: Array = ol.row_buttons(host.rows.index_of_track(seq.bindings[0].find_track("Property")))
	eq(pbtns.map(func(b): return b.name), ["lock", "enable", "prev", "key", "next", "channels"], "left toggles, right keys, channels + beside them")
	ok(pbtns[5].rect.end.x <= ol.size.x - Outliner.RIGHT_W, "channels + left of the right block")
	ok(pbtns[2].rect.position.x >= ol.size.x - Outliner.RIGHT_W, "keys in the right block")
	var pri: int = host.rows.index_of_track(seq.bindings[0].find_track("Property"))
	var en: Dictionary = btns.filter(func(b): return b.name == "enable")[0]
	ok(not en.on, "enabled: the toggle is not lit")
	_mouse(ol, en.rect.get_center(), true)
	_mouse(ol, en.rect.get_center(), false)
	ok(not tt.enabled, "disabled from the outliner")
	ok(host.rows.rows[ri].off and host.rows.rows[ri].frozen, "row off and frozen")
	seq.bindings[0].find_track("Property").enabled = false
	host.rebuild_rows()
	var key_btn: Dictionary = ol.row_buttons(pri).filter(func(b): return b.name == "key")[0]
	ok(not key_btn.enabled, "no key button on a disabled track")
	seq.bindings[0].find_track("Property").enabled = true
	ur.undo()
	ok(tt.enabled, "undo disable")
	var lk: Dictionary = ol.row_buttons(ri).filter(func(b): return b.name == "lock")[0]
	_mouse(ol, lk.rect.get_center(), true)
	_mouse(ol, lk.rect.get_center(), false)
	ok(tt.locked, "locked from the outliner")
	ok(host.rows.rows[ri].frozen and not host.rows.rows[ri].off, "locked: frozen, still shown")
	ur.undo()
	# A binding row has the toggles, the keys and "+".
	var bb: Array = ol.row_buttons(host.rows.index_of_binding(seq.bindings[0]))
	eq(bb.map(func(b): return b.name), ["pin", "lock", "enable", "prev", "key", "next", "add"], "binding row buttons")
	eq(Rows.tier(host.rows.rows[host.rows.index_of_binding(seq.bindings[0])]), 0, "a top level binding: first tier")
	# Expand arrow shows the channels.
	var arrow: Rect2 = ol._arrow_rect(ri)
	_mouse(ol, arrow.get_center(), true)
	_mouse(ol, arrow.get_center(), false)
	ok(host.rows.expanded.has(tt), "expanded")
	eq(host.rows.rows[ri + 1].kind, "group", "group rows")
	eq(Outliner.row_label(host.rows.rows[ri + 1]), "Position", "group label")
	# The group arrow shows X, Y, Z.
	var garrow: Rect2 = ol._arrow_rect(ri + 1)
	_mouse(ol, garrow.get_center(), true)
	_mouse(ol, garrow.get_center(), false)
	eq(host.rows.rows[ri + 2].kind, "channel", "channel rows under the group")
	eq(Outliner.row_label(host.rows.rows[ri + 2]), "X", "channel label")
	eq(ol.row_buttons(ri + 2).map(func(b): return b.name), ["prev", "key", "next"], "a channel row has the keys")
	eq(ol.row_buttons(ri + 1).map(func(b): return b.name), ["prev", "key", "next", "channels"], "a group row has the keys and the channels +")
	ok(ol.row_buttons(ri + 1)[3].rect.end.x <= ol.size.x - Outliner.RIGHT_W, "group channels + left of the right block")
	_mouse(ol, garrow.get_center(), true)
	_mouse(ol, garrow.get_center(), false)
	eq(host.rows.rows[ri + 2].kind, "group", "group collapsed again")
	# Drag reorder: the Property track above the Transform track.
	var pt := seq.bindings[0].find_track("Property")
	var pi: int = host.rows.index_of_track(pt)
	var y_from: float = ol.row_rect(pi).get_center().y
	var y_to: float = ol.row_rect(ri).get_center().y
	_mouse(ol, Vector2(120, y_from), true)
	_move(ol, Vector2(120, y_from - 10))
	_move(ol, Vector2(120, y_to))
	_mouse(ol, Vector2(120, y_to), false)
	eq(seq.bindings[0].tracks[0], pt, "reordered")
	eq(Outliner.row_label(host.rows.rows[host.rows.index_of_binding(seq.bindings[0])]), "box", "binding label")


# --- pin, lock, enable, expand / collapse ------------------------------------------------------------

func test_channels_add_remove() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt: CineTrack = seq.bindings[0].find_track("Transform")
	var groups: Array = Rows.channel_menu(tt)
	eq(groups.map(func(e): return e.label), ["Position", "Rotation", "Scale"], "Transform lists its groups")
	ok(groups.all(func(e): return e.present), "all present")
	eq(Rows.channel_menu(tt, "Position").map(func(e): return e.label), ["X", "Y", "Z"], "a group lists its channels")
	ok(tt.sections[0].channels.has(&"loc.x"), "keys on loc.x")
	# Remove Position: its rows and keys go.
	cmd.set_channels_removed(tt, [&"loc.x", &"loc.y", &"loc.z"], true)
	ok(not tt.sections[0].channels.has(&"loc.x"), "keys of the removed channels deleted")
	ok(not Rows.channel_names(tt).has(&"loc.x"), "no row for a removed channel")
	ok(not Rows.channel_menu(tt)[0].present, "Position unchecked")
	# A removed channel is not keyed.
	cmd.key_transform(seq.bindings[0], Transform3D(Basis(), Vector3(1, 2, 3)), 1.0)
	ok(not tt.sections[0].channels.has(&"loc.x"), "not keyed while removed")
	ok(tt.sections[0].channels.has(&"rot.x"), "the other channels are keyed")
	ur.undo()
	ur.undo()
	ok(tt.sections[0].channels.has(&"loc.x"), "undo brings the keys back")
	eq(tt.removed_channels.size(), 0, "undo: nothing removed")
	# Remove one axis, then add it back (no keys).
	cmd.set_channels_removed(tt, [&"loc.y"], true)
	eq(Rows.channel_menu(tt, "Position").map(func(e): return e.present), [true, false, true], "Y removed")
	cmd.set_channels_removed(tt, [&"loc.y"], false)
	ok(Rows.channel_names(tt).has(&"loc.y"), "Y back")
	ok(not tt.sections[0].channels.has(&"loc.y"), "added back without keys")
	# A one value track has no channels menu; a Vector3 property has one.
	ok(Rows.has_channel_menu(seq.bindings[0].find_track("Property")), "Vector3 property: channels +")


func test_former_mute_and_solo() -> void:
	var tr := CineTrack.new()
	tr.set("muted", true)
	ok(not tr.enabled, "muted = true reads as disabled")
	tr.set("solo", true)
	ok(not tr._extra.has("solo"), "solo is dropped")
	var t2 := CineTrack.new()
	t2.set("muted", false)
	ok(t2.enabled, "muted = false reads as enabled")


func test_disabled_tracks_do_not_play() -> void:
	var box := add_node(Node3D.new(), "Box") as Node3D
	var seq := _seq()
	var p := make_player(seq)
	seq.bindings[0].find_track("Transform").enabled = false
	p.seek(2.0)
	near_v3(box.position, Vector3.ZERO, 1e-4, "disabled track skipped")
	seq.bindings[0].find_track("Transform").enabled = true
	seq.bindings[0].enabled = false
	p.seek(1.0)
	near_v3(box.position, Vector3.ZERO, 1e-4, "disabled binding: its tracks skipped")
	seq.bindings[0].enabled = true
	p.seek(2.0)
	near_v3(box.position, Vector3(4, 0, 0), 1e-4, "enabled again")


func test_locked_tracks_keep_their_keys() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var b := seq.bindings[0]
	var tt := b.find_track("Transform")
	var s: CineSection = tt.sections[0]
	var before: PackedFloat64Array = s.channels[&"loc.x"].times.duplicate()
	tt.locked = true
	ok(cmd.frozen(tt), "locked track is frozen")
	ok(cmd.key_values(tt, 3.0, {&"loc.x": 1.0}) == null, "no key on a locked track")
	cmd.key_transform(b, Transform3D(), 3.0)
	eq(s.channels[&"loc.x"].times, before, "key_transform refused")
	var k := Selection.key(tt, s, 0.0, &"", false)
	cmd.begin("Move keys")
	cmd.move_keys_live([k], 0.5)
	cmd.commit()
	eq(s.channels[&"loc.x"].times, before, "keys do not move")
	cmd.delete_keys([k])
	eq(s.channels[&"loc.x"].times, before, "keys are not deleted")
	cmd.begin("Move sections")
	cmd.move_sections_live([s], 1.0)
	cmd.commit()
	near(s.start, 0.0, 1e-5, "section does not move")
	ok(cmd.add_section(tt, 3.0) == null, "no section on a locked track")
	tt.locked = false
	# Through the binding: a locked binding freezes its tracks, a disabled one too.
	b.locked = true
	ok(cmd.frozen(tt), "binding lock reaches its tracks")
	ok(cmd.binding_frozen(b), "binding frozen")
	ok(cmd.key_property(b, "visible", false, 1.0) == null, "no new track on a locked binding")
	b.locked = false
	b.enabled = false
	ok(cmd.frozen(tt), "a disabled binding freezes its tracks")
	b.enabled = true
	ok(not cmd.frozen(tt), "free again")


func test_pins() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var rows := Rows.new()
	var b := seq.bindings[0]
	var pt := b.find_track("Property")
	cmd.set_pinned(pt, true)
	rows.build(seq)
	eq(rows.rows[0].track, pt, "pinned track first")
	ok(rows.rows[0].pinned and rows.rows[0].pin_root, "pinned root")
	near(rows.pinned_h, rows.rows[0].h, 1e-5, "pinned block height")
	eq(rows.rows.filter(func(r): return r.track == pt and r.kind == "track").size(), 1, "not listed twice")
	eq(rows.index_of_binding(b) > 0, true, "binding below the pin")
	# The pinned block does not scroll.
	near(rows.screen_y(0, 100.0), 0.0, 1e-5, "pinned row stays")
	var bi := rows.index_of_binding(b)
	near(rows.screen_y(bi, 100.0), rows.rows[bi].y - 100.0, 1e-5, "other rows scroll")
	eq(rows.row_at_screen(1.0, 100.0), 0, "row under the pinned block")
	eq(rows.row_at_screen(rows.pinned_h + 1.0, 0.0), rows.row_at(rows.pinned_h + 1.0), "row below it")
	# Pinning the binding brings its tracks; the track pin inside it is not shown again.
	cmd.set_pinned(b, true)
	rows.build(seq)
	eq(rows.rows[0].binding, b, "binding pinned")
	eq(rows.rows[0].kind, "binding", "binding row on top")
	ok(rows.rows.filter(func(r): return r.kind == "track" and r.binding == b).all(func(r): return r.pinned),
			"its tracks are pinned")
	# Order of the pins.
	cmd.set_pinned(seq.master_tracks[0], true)
	rows.build(seq)
	eq(rows.rows[0].binding, b, "binding first")
	cmd.move_pin(seq.master_tracks[0], b)
	rows.build(seq)
	eq(rows.rows[0].track, seq.master_tracks[0], "master track moved to the top")
	ur.undo()
	ur.undo()
	ur.undo()
	rows.build(seq)
	eq(seq.pins, [pt], "undo pins")
	cmd.set_pinned(pt, false)
	rows.build(seq)
	near(rows.pinned_h, 0.0, 1e-5, "nothing pinned")


func test_expand_collapse() -> void:
	var seq := _seq()
	var rows := Rows.new()
	var b := seq.bindings[0]
	var tt := b.find_track("Transform")
	rows.set_open(b, true)
	rows.build(seq)
	ok(rows.expanded.has(tt), "transform channels open")
	ok(rows.expanded.has(Rows.group_key(tt, "Position")), "groups open")
	ok(rows.index_of_track(tt, &"loc.y") >= 0, "channel rows shown")
	rows.set_open(b, false)
	rows.build(seq)
	ok(rows.collapsed.has(b), "binding closed")
	ok(not rows.expanded.has(tt), "its tracks closed")
	rows.set_all_open(seq, true)
	rows.build(seq)
	ok(not rows.collapsed.has(b), "all open")
	ok(rows.index_of_track(tt, &"loc.z") >= 0, "every channel shown")
	rows.set_all_open(seq, false)
	rows.build(seq)
	eq(rows.rows.map(func(r): return r.kind), ["track", "binding"], "all closed")


func test_key_times() -> void:
	var seq := _seq()
	var tt := seq.bindings[0].find_track("Transform")
	eq(Rows.key_times(tt), [0.0, 2.0], "transform key times")
	eq(Rows.key_times(seq.master_tracks[0]), [1.5], "event key time")
	eq(Rows.key_times(tt, &"", 0), [0.0, 2.0], "keys of section row 0")
	eq(Rows.key_times(tt, &"", 1), [], "no section on row 1")


# --- channel groups, colour tracks, sub tracks, cut blending ------------------------------------

const CounterTrack := preload("res://tests/support/counter_track.gd")


func test_group_keys() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	# A rotation key at 1 s, so the Position group does not show every key of the track.
	s.ensure_channel(&"rot.y").add_key(1.0, 90.0)
	host.rows.expanded[tt] = true
	host.rebuild_rows()
	var gi: int = host.rows.index_of_track(tt) + 1
	eq(host.rows.rows[gi].label, "Position", "position group row")
	var keys: Array = tl.row_keys(gi)
	eq(keys.size(), 2, "position keys only")
	eq(keys[1].keys.size(), 3, "a group key stands for x, y, z")
	eq(tl.row_keys(gi + 1).size(), 1, "rotation group: its one key")
	# Dragging the group key moves the three channels, not the rotation key.
	var k: Dictionary = keys[1]
	_mouse(tl, Vector2(k.x, k.y), true)
	eq(host.sel.keys.size(), 3, "x, y, z selected")
	_move(tl, Vector2(k.x + 20, k.y))
	_move(tl, Vector2(k.x + 50, k.y))
	_mouse(tl, Vector2(k.x + 50, k.y), false)
	near(s.channels[&"loc.x"].times[1], 2.5, 1e-6, "x moved")
	near(s.channels[&"loc.z"].times[1], 2.5, 1e-6, "z moved")
	near(s.channels[&"rot.y"].times[0], 1.0, 1e-6, "rotation untouched")
	ur.undo()
	near(s.channels[&"loc.y"].times[1], 2.0, 1e-6, "one undo step")


func test_color_component_tracks_become_color_tracks() -> void:
	eq(Array(CinePropertyTrack.color_component("color:a")), ["color", "a"], "color:a")
	eq(Array(CinePropertyTrack.color_component("material:albedo_color:g")), ["material:albedo_color", "g"], "nested")
	eq(CinePropertyTrack.color_component("position:x").size(), 0, "a vector component is not a colour")
	eq(CinePropertyTrack.color_component("color").size(), 0, "whole property")
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0)
	add_node(veil, "Veil")
	var build := func() -> CineSequence:
		var b := CineBuilder.new(2.0, 30)
		var v := b.possess("veil", {path = "Veil"})
		b.property(v, "color:a").key(0.0, 1.0).key(2.0, 0.0)
		b.property(v, "color:r").key(0.0, 0.0).key(2.0, 1.0)
		return b.build()
	# What the two component tracks play.
	var seq: CineSequence = build.call()
	var p := make_player(seq)
	p.seek(0.5)
	var want := veil.color
	p.abort()
	near(want.a, 0.75, 1e-6, "alpha animated")
	# Opened in the editor: one Color track with the channels r and a.
	seq = build.call()
	var id := seq.bindings[0].tracks[0].id
	eq(Commands.upgrade(seq), 2, "both tracks changed")
	eq(seq.bindings[0].tracks.size(), 1, "merged into one Color track")
	var tr: CinePropertyTrack = seq.bindings[0].tracks[0]
	eq(String(tr.property), "color", "the whole property")
	eq(tr.value_type, TYPE_COLOR, "Color track")
	eq(tr.id, id, "same track")
	var chans: Array = tr.sections[0].channels.keys()
	chans.sort()
	eq(chans, [&"a", &"r"], "only the keyed components")
	eq(Commands.upgrade(seq), 0, "nothing left to do")
	var p2 := make_player(seq)
	p2.seek(0.5)
	ok(veil.color.is_equal_approx(want), "same result as the component tracks")
	p2.abort()
	# Rows: Color > r, g, b, a. The bar is a gradient.
	var rows := Rows.new()
	rows.expanded[tr] = true
	rows.build(seq)
	eq(rows.rows.slice(2).map(func(r): return String(r.channel)), ["r", "g", "b", "a"], "r, g, b, a rows")
	eq(Outliner.track_label(tr), "Color", "track label")
	var c: Color = tr.section_color(tr.sections[0], 1.0, Color(0, 0.2, 0.4, 1))
	ok(c.is_equal_approx(Color(0.5, 0.2, 0.4, 0.5)), "keyed components from the keys, the others from the base")
	eq(seq.bindings[0].find_track("Transform"), null, "no transform track")
	var host := _widgets(seq)
	host.timeline.queue_redraw()
	await tree.process_frame
	await tree.process_frame
	# Keying one component goes to the Color track; a new "x:a" track is a Color track.
	var cmd := _cmd(seq)
	eq(cmd.key_property(seq.bindings[0], "color:g", 0.3, 1.0), tr, "color:g keys the Color track")
	near(tr.sections[0].channels[&"g"].sample(1.0), 0.3, 1e-6, "g keyed")
	var mt: CinePropertyTrack = cmd.key_property(seq.bindings[0], "modulate:a", 0.5, 1.0)
	eq([String(mt.property), mt.value_type], ["modulate", TYPE_COLOR], "new Color track for modulate:a")
	eq(mt.sections[0].channels.keys(), [&"a"], "only a keyed")
	var at := cmd.add_track(seq.bindings[0], "Property", {property = "self_modulate:a", value_type = TYPE_FLOAT})
	eq([String(at.property), at.value_type], ["self_modulate", TYPE_COLOR], "added track is a Color track")


func test_sub_tracks() -> void:
	CineRegistry.register_track(CounterTrack, {name = "Clips", lanes = true,
			section_defaults = {ease_in = 0.25, ease_in_curve = "in_out"}})
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var cmd = host.cmd
	var tr := cmd.add_track(seq.bindings[0], "Clips")
	var ti: int = host.rows.index_of_track(tr)
	ok(host.rows.rows[ti].laned, "header row")
	eq(host.rows.rows[ti + 1].kind, "subtrack", "one sub track to start with")
	eq(Outliner.row_label(host.rows.rows[ti + 1]), "Track 1", "sub track label")
	# "+" on the header adds a sub track.
	var add: Dictionary = host.outliner.row_buttons(ti).filter(func(b): return b.name == "add")[0]
	_mouse(host.outliner, add.rect.get_center(), true)
	_mouse(host.outliner, add.rect.get_center(), false)
	eq(Rows.lane_count(tr), 2, "sub track added")
	eq(host.rows.rows[ti + 2].lane, 1, "second sub track row")
	var a := cmd.add_section(tr, 0.0, 0, 2.0, {ease_in = 0.25, pose = "x"})
	var b := cmd.add_section(tr, 1.0, 1)
	near(a.ease_in, 0.25, 1e-9, "section property from opts")
	eq(a.params.get("pose"), "x", "param from opts")
	eq(Rows.row_sections(host.rows.rows[ti]).size(), 0, "the header draws no section")
	eq(Rows.row_sections(host.rows.rows[ti + 1]), [a], "clip on the first sub track")
	eq(Rows.row_sections(host.rows.rows[ti + 2]), [b], "clip on the second sub track")
	eq(host.outliner.row_buttons(ti + 1).map(func(x): return x.name), ["prev", "key", "next"], "a sub track row has the keys")
	# The clip is hit in its own row, and dragged at once (no need to select it first).
	var rect: Rect2 = tl._section_rect(ti + 2, b)
	near(rect.position.y, tl.row_top(ti + 2) + 2.0, 1e-6, "drawn in the sub track row")
	var body := rect.get_center()
	eq(tl.hit(body).get("section"), b, "hit")
	_mouse(tl, body, true)
	_move(tl, body + Vector2(30, -Rows.LANE_H))
	_move(tl, body + Vector2(50, -Rows.LANE_H))
	_mouse(tl, body + Vector2(50, -Rows.LANE_H), false)
	near(b.start, 1.5, 1e-6, "clip moved")
	eq(b.row, 0, "to the sub track above")
	# Two clips on one sub track: the later one is on top.
	eq(tl.hit(Vector2(tl.x_of(1.75), tl._section_rect(ti + 1, a).get_center().y)).get("section"), b, "later clip on top")
	# Blend handle: the top right corner sets the ease out.
	rect = tl._section_rect(ti + 1, b)
	_mouse(tl, Vector2(rect.end.x - 1, rect.position.y + 1), true)
	_move(tl, Vector2(rect.end.x - 30, rect.position.y + 1))
	_move(tl, Vector2(rect.end.x - 50, rect.position.y + 1))
	_mouse(tl, Vector2(rect.end.x - 50, rect.position.y + 1), false)
	near(b.ease_out, 0.5, 1e-6, "ease out from the top right corner")
	# Deleting the first sub track removes its clips and moves the rest up.
	cmd.add_section(tr, 0.0, 1)
	cmd.remove_lane(tr, 0)
	eq(tr.sections.size(), 1, "clips of the sub track deleted")
	eq(tr.sections[0].row, 0, "the sub track below moved up")
	ur.undo()
	eq(tr.sections.size(), 3, "undo")
	# The last sub track stays: Delete clears its clips.
	cmd.remove_lane(tr, 1)
	eq(Rows.lane_count(tr), 1, "one sub track left")
	cmd.remove_lane(tr, 0)
	eq(Rows.lane_count(tr), 1, "the last sub track stays")
	eq(tr.sections.size(), 0, "its clips cleared")
	ur.undo()
	ur.undo()
	eq(tr.sections.size(), 3, "undo clear and delete")
	# Collapsed: one row again, with every section.
	host.rows.collapsed[tr] = true
	host.rebuild_rows()
	var cr: Dictionary = host.rows.rows[host.rows.index_of_track(tr)]
	ok(cr.merged and cr.h == Rows.LANE_H, "collapsed: one row of one lane height")
	eq(Rows.row_sections(cr).size(), 0, "no section of its own to click")
	var tr2 := cmd.add_track(seq.bindings[0], "Clips")
	cmd.add_section(tr2, 0.0, 0, 2.0)
	cmd.add_section(tr2, 1.0, 1, 2.0)
	cmd.add_section(tr2, 5.0, 0, 1.0)
	eq(Rows.merged_spans(tr2), [[0.0, 3.0], [5.0, 6.0]], "overlapping clips of the sub tracks merged into spans")
	tl.queue_redraw()
	host.outliner.queue_redraw()
	await tree.process_frame
	await tree.process_frame


func test_cut_blending_from_the_corners() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var cmd = host.cmd
	cmd.add_camera(0.0, Transform3D.IDENTITY)
	cmd.add_camera(2.0, Transform3D.IDENTITY)
	var cuts := seq.find_master("Camera Cut")
	var c1: CineSection = cuts.sections[0]
	var c2: CineSection = cuts.sections[1]
	var ri: int = host.rows.index_of_track(cuts)
	var rect: Rect2 = tl._section_rect(ri, c2)
	var corner := Vector2(rect.position.x + 1, rect.position.y + 1)
	# Off: the corner resizes like the edge.
	ok(not Commands.can_blend(cuts, c2, -1), "blending is off by default")
	eq(tl.hit(corner).kind, "edge", "corner is an edge while blending is off")
	cmd.set_cut_blending(c2, true)
	eq(tl.hit(corner).kind, "ease", "corner is a blend handle once it is on")
	_mouse(tl, corner, true)
	_move(tl, corner + Vector2(30, 0))
	_move(tl, corner + Vector2(49, 0))
	_mouse(tl, corner + Vector2(49, 0), false)
	near(float(c2.params.get("blend_in", 0.0)), 0.5, 1e-6, "blend in from the cut before")
	near(c2.ease_in, 0.0, 1e-9, "not the section ease")
	near(c2.start, 2.0, 1e-9, "the cut did not move")
	near(Commands.blend_len(cuts, c2, -1), 0.5, 1e-6, "drawn length")
	# The cut blends at runtime.
	var p := make_player(seq)
	p.seek(2.25)
	ok(p.context().camera_out != null, "blending cut evaluates")
	p.abort()
	# First cut: from the game camera. Last cut: out to it. No right handle on a cut in the middle.
	eq(Commands.blend_param(cuts, c1, -1), "from_game", "first cut blends in from the game")
	eq(Commands.blend_param(cuts, c1, 1), "", "no blend out before another cut")
	eq(Commands.blend_param(cuts, c2, 1), "blend_out", "last cut blends out")
	ur.undo()
	near(float(c2.params.get("blend_in", 0.0)), 0.0, 1e-9, "undo the drag")
	ur.redo()
	cmd.set_cut_blending(c2, false)
	ok(not c2.params.has("blend_in"), "switching it off removes the blend")
	eq(tl.hit(corner).kind, "edge", "corner is an edge again")


func test_camera_cut_is_one_row() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var cmd = host.cmd
	cmd.add_camera(0.0, Transform3D.IDENTITY)
	cmd.add_camera(2.0, Transform3D.IDENTITY)
	var cuts := seq.find_master("Camera Cut")
	host.rows.build(seq)
	var r: Dictionary = host.rows.rows[0]
	eq(r.track, cuts, "the Camera Cut row comes first")
	ok(r.single, "one row")
	eq(r.depth, 0, "a top level row")
	near(r.h, Rows.THUMB_H, 1e-6, "thumbnail height")
	eq([host.rows.rows[1].track, host.rows.rows[1].depth], [seq.master_tracks[0], 0], "the other master tracks are top level rows too")
	ok(host.rows.rows.slice(1).all(func(x): return x.track != cuts), "no other row of the cut track")
	eq(Rows.lane_count(cuts), 1, "one lane")
	# A cut fills the row, and dragging it up or down keeps it on the row.
	var c2: CineSection = cuts.sections[1]
	var rect: Rect2 = tl._section_rect(0, c2)
	near(rect.size.y, Rows.THUMB_H - 4.0, 1e-6, "cut as high as the row")
	cmd.begin("Move sections")
	cmd.move_sections_live([c2], 0.0, 2)
	cmd.commit()
	eq(c2.row, 0, "the cut stays on the row")
	var c3: CineSection = cmd.add_section(cuts, 5.0, 3)
	eq(c3.row, 0, "a new cut on the row")


# --- scene node names, inspector names ------------------------------------------------------------

const NodeInfo := preload("res://addons/cine_sequencer/editor/node_info.gd")
const CurveView := preload("res://addons/cine_sequencer/editor/curve_view.gd")
const InspectorKeys := preload("res://addons/cine_sequencer/editor/inspector_keys.gd")


func test_inspector_names() -> void:
	var light := OmniLight3D.new()
	eq(NodeInfo.label(light, "light_energy"), "Light > Energy", "group prefix removed, group shown")
	eq(NodeInfo.label(light, "light_color:r"), "Light > Color:r", "sub path kept")
	eq(NodeInfo.label(light, "visible"), "Visibility > Visible", "group without a prefix")
	eq(NodeInfo.label(light, "no_such_thing"), "No Such Thing", "unknown property: capitalized")
	eq(NodeInfo.label(null, "light_energy"), "Light Energy", "no object: capitalized")
	var pos: Array = NodeInfo.entries(light).filter(func(e): return e.name == "position")
	eq(pos.size(), 1, "position is listed")
	eq(pos[0].category, "Node3D", "class of the property")
	eq(str(pos[0].path), str(["Transform"]), "group of the property")
	eq(pos[0].label, "Position", "label of the property")
	var energy: Array = NodeInfo.entries(light).filter(func(e): return e.name == "light_energy")
	eq(energy[0].category, "Light3D", "category of an inherited property")
	light.free()
	var cam := CineCamera.new()
	var fov: Array = NodeInfo.entries(cam).filter(func(e): return e.name == "fov")
	eq(fov[0].category, "CineCamera", "a class_name script: its class, not its file name")
	cam.free()


func test_outliner_shows_scene_names() -> void:
	var b := CineBuilder.new(4.0, 30)
	var lamp := b.possess("lamp", {path = "Lamp"})
	b.property(lamp, "light_energy", TYPE_FLOAT).key(0.0, 1.0)
	var seq := b.build()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	var bi: int = host.rows.index_of_binding(seq.bindings[0])
	var ti: int = host.rows.index_of_track(seq.bindings[0].tracks[0])
	eq(ol.label_of(host.rows.rows[bi]), "lamp", "not resolved: the binding name")
	eq(ol.label_of(host.rows.rows[ti]), "Light Energy", "not resolved: the property name")
	var node := OmniLight3D.new()
	node.name = "KitchenLamp"
	host.add_child(node)
	host.nodes[seq.bindings[0].id] = node
	eq(ol.label_of(host.rows.rows[bi]), "KitchenLamp", "the name of the scene node")
	eq(ol.label_of(host.rows.rows[ti]), "Light > Energy", "the inspector name")
	node.name = "Lamp2"
	eq(ol.label_of(host.rows.rows[bi]), "Lamp2", "follows a rename of the node")
	eq(seq.bindings[0].name, "lamp", "the stored binding name is not touched")
	seq.bindings[0].tracks[0].display_name = "Glow"
	eq(ol.label_of(host.rows.rows[ti]), "Glow", "a track renamed by the user keeps its name")


## A binding's tracks under the class (and inspector group) that has what they key.
func test_class_rows() -> void:
	var b := CineBuilder.new(4.0, 30)
	var lamp := b.possess("lamp", {path = "Lamp"})
	b.transform(lamp).pos_key(0.0, Vector3.ZERO)
	b.property(lamp, "light_energy", TYPE_FLOAT).key(0.0, 1.0).key(2.0, 0.0)
	b.property(lamp, "omni_range", TYPE_FLOAT).key(1.0, 1.0)
	b.property(lamp, "light_color", TYPE_COLOR).key(0.0, Color.RED)
	b.visibility(lamp).key(0.0, true, "constant")
	b.call_method(lamp, 0.5, "queue_redraw")
	var seq := b.build()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	host.rows.groups_fn = ol.groups_of
	host.rebuild_rows()
	ok(not host.rows.rows.any(func(r): return r.kind == "category"), "not resolved: no class rows")
	var node := OmniLight3D.new()
	node.name = "Lamp"
	host.add_child(node)
	host.nodes[lamp.id] = node
	host.rebuild_rows()
	var shape := func() -> String:
		return "|".join(PackedStringArray(host.rows.rows.map(func(r): return "%d%s" % [r.depth, ol.label_of(r)])))
	eq(shape.call(), "0Lamp|1Event|1Omni|2Range|1Light3D|2Light|3Energy|3Color|1Node3D|2Transform|2Visibility",
			"no row for the node's own class, its groups first, only classes with a track, a track without a place first")
	var row := func(text: String) -> int:
		for i in host.rows.rows.size():
			if ol.label_of(host.rows.rows[i]) == text:
				return i
		return -1
	# Keys of a class row, its selection, its curves.
	var li: int = row.call("Light3D")
	eq(host.timeline.row_keys(li).size(), 2, "one mark per key time of its tracks")
	ok(ol.row_buttons(li).any(func(x): return x.name == "key"), "key buttons")
	ok(not ol.row_buttons(li).any(func(x): return x.name in ["pin", "lock", "add"]), "no toggles of its own")
	host.row_clicked(li)
	ok(host.sel.row_selected(host.rows.rows[li]), "a class row can be selected")
	ok(not host.sel.row_selected(host.rows.rows[0]), "not its binding with it")
	var names := {}
	for c in CurveView.curves_for(host.sel, seq):
		names[c.track] = true
	eq(names.size(), 2, "the curves of its tracks only")
	host.sel.track = null
	ok(host.sel.row_selected(host.rows.rows[0]), "the binding row again")
	# Expand / collapse; the state lives across rebuilds.
	host.rows.toggle_row(host.rows.rows[li])
	host.rebuild_rows()
	eq(row.call("Energy"), -1, "collapsed")
	host.rows.set_open(lamp, true)
	host.rebuild_rows()
	ok(row.call("Energy") > 0, "opened with everything under the binding")
	host.rows.set_open(lamp, false)
	host.rebuild_rows()
	eq(host.rows.rows.size(), 1, "closed")
	host.rows.set_open(lamp, true)
	# The filter finds a class with its tracks, and a property with the rows above it.
	host.rows.label_fn = ol.label_of
	host.rows.filter = "light3d"
	host.rebuild_rows()
	ok(row.call("Energy") > 0 and row.call("Transform") < 0, "filter by class")
	host.rows.filter = "energy"
	host.rebuild_rows()
	eq(shape.call(), "0Lamp|1Light3D|2Light|3Energy|4value", "filter by property (its channel is open)")
	host.rows.filter = ""
	# Order: only among the tracks of the same group.
	var energy := host.cmd.find_property_track(lamp, "light_energy")
	var color := host.cmd.find_property_track(lamp, "light_color")
	eq(host.rows.sibling_delta(lamp, energy, 1), 2, "past the track of another class")
	eq(host.rows.sibling_delta(lamp, energy, -1), 0, "the first of its group")
	host.rebuild_rows()
	ol._reorder(row.call("Energy"), row.call("Transform"))
	eq(lamp.tracks.find(energy), 1, "not dragged into another class")
	ol._reorder(row.call("Energy"), row.call("Color"))
	ok(lamp.tracks.find(energy) > lamp.tracks.find(color), "dragged inside its group")
	# A spawnable that is gone for now keeps its rows; a project track says its own place.
	host.nodes.erase(lamp.id)
	host.rebuild_rows()
	ok(row.call("Light3D") > 0, "classes kept while the node is away")
	ol.clear_labels()
	host.rebuild_rows()
	ok(row.call("Light3D") > 0, "after a refresh too")
	CineRegistry.register_track(CineTrackHandler, {name = "Glow", inspector = "Light3D/Light"})
	var glow := CineRegistry.create_track("Glow")
	eq(str(NodeInfo.track_groups(NodeInfo.entries(node), [glow]).of[glow]), str(["Light3D", "Light"]), "registered place")
	var box := Node3D.new()
	ok(NodeInfo.track_groups(NodeInfo.entries(box), [glow]).of.is_empty(), "not on a node without that class")
	box.free()
	CineRegistry.unregister_track("Glow")


## The node's own class has no row; a class it inherits has, also when its own class shows nothing.
func test_own_class_has_no_row() -> void:
	var b := CineBuilder.new(4.0, 30)
	var cam := b.possess("cam", {path = "Cam"})
	b.transform(cam).pos_key(0.0, Vector3.ZERO)
	b.property(cam, "fov", TYPE_FLOAT).key(0.0, 50.0)
	var seq := b.build()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	host.rows.groups_fn = ol.groups_of
	var shape := func(node: Node) -> String:
		host.add_child(node)
		host.nodes[cam.id] = node
		host.rebuild_rows()
		return "|".join(PackedStringArray(host.rows.rows.map(func(r): return "%d%s" % [r.depth, ol.label_of(r)])))
	var cc := CineCamera.new()
	cc.name = "Cam"
	eq(shape.call(cc), "0Cam|1Fov|1Node3D|2Transform", "a script class")
	eq(host.rows.path_of(cam, cam.tracks[1]), ["CineCamera"], "the track keeps its place")
	# A collapsed state of the hidden row hides nothing.
	host.rows.set_open(cam, false)
	host.rows.collapsed.erase(cam)
	host.rebuild_rows()
	ok(host.rows.index_of_track(cam.tracks[1]) >= 0, "always shown")
	host.rows.expanded.clear()
	host.rows.collapsed.clear()
	cam.tracks.remove_at(1)
	var plain := Node3D.new()
	plain.name = "Plain"
	eq(shape.call(plain), "0Plain|1Transform", "a plain Node3D: no class row at all")
	eq(NodeInfo.own_class(plain), "Node3D", "built-in class")
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	eq(shape.call(mesh), "0Mesh|1Node3D|2Transform", "an inherited class keeps its row")


## The "+" is dim, brighter on the hovered and on the selected row.
func test_add_button_dim() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	var i: int = host.rows.index_of_binding(seq.bindings[0])
	var add := func() -> Dictionary:
		return ol.row_buttons(i).filter(func(x): return x.name == "add")[0]
	near(ol.add_alpha(i, add.call()), 0.2, 1e-6, "dim")
	_move(ol, Vector2(120, ol.row_rect(i).get_center().y))
	near(ol.add_alpha(i, add.call()), 0.55, 1e-6, "mouse on the row")
	_move(ol, add.call().rect.get_center())
	near(ol.add_alpha(i, add.call()), 0.95, 1e-6, "mouse on the button")
	ol.notification(Control.NOTIFICATION_MOUSE_EXIT)
	near(ol.add_alpha(i, add.call()), 0.2, 1e-6, "dim again")
	host.row_clicked(i)
	near(ol.add_alpha(i, add.call()), 0.55, 1e-6, "selected")
	host.row_clicked(i + 1)
	near(ol.add_alpha(i, add.call()), 0.2, 1e-6, "another row selected")


## Which inspector lines get the key icon.
func test_inspector_tracked() -> void:
	var b := CineBuilder.new(4.0, 30)
	var lamp := b.possess("lamp", {path = "Lamp"})
	b.transform(lamp).pos_key(0.0, Vector3.ZERO)
	b.property(lamp, "light_energy", TYPE_FLOAT).key(0.0, 1.0)
	var seq := b.build()
	var node := OmniLight3D.new()
	var p := FakePanel.new()
	p.cmd = _cmd(seq)
	p.b = seq.bindings[0]
	ok(InspectorKeys.is_tracked(p, node, TYPE_FLOAT, "light_energy"), "a Property track")
	ok(InspectorKeys.is_tracked(p, node, TYPE_VECTOR3, "rotation"), "the Transform track")
	ok(not InspectorKeys.is_tracked(p, node, TYPE_TRANSFORM3D, "transform"), "not the raw matrix")
	ok(not InspectorKeys.is_tracked(p, node, TYPE_FLOAT, "omni_range"), "no track")
	p.b = null
	ok(not InspectorKeys.is_tracked(p, node, TYPE_FLOAT, "light_energy"), "not bound")
	node.free()


class FakePanel extends RefCounted:
	var cmd: Object
	var b: CineBinding

	func binding_for_node(_n: Object) -> CineBinding:
		return b


func test_outliner_renames_in_place() -> void:
	var b := CineBuilder.new(4.0, 30)
	var lamp := b.possess("lamp", {path = "Lamp"})
	b.property(lamp, "light_energy", TYPE_FLOAT).key(0.0, 1.0)
	var seq := b.build()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	var bi: int = host.rows.index_of_binding(seq.bindings[0])
	var ti: int = host.rows.index_of_track(seq.bindings[0].tracks[0])
	var y: float = ol.row_rect(bi).get_center().y
	_mouse(ol, Vector2(120, y), true)
	_mouse(ol, Vector2(120, y), false)
	var dbl := InputEventMouseButton.new()
	dbl.button_index = MOUSE_BUTTON_LEFT
	dbl.pressed = true
	dbl.double_click = true
	dbl.position = Vector2(120, y)
	ol._gui_input(dbl)
	ok(ol.is_editing(), "double click opens the line edit")
	var ed: LineEdit = ol._edit
	eq(ed.text, "lamp", "it holds the shown name")
	ok(ed.position.x >= Outliner.LEFT_W and ed.get_rect().end.x <= ol.size.x - Outliner.RIGHT_W, "over the name only")
	ed.text = "Lamp Main"
	ol.finish_edit(true)
	ok(not ol.is_editing(), "closed")
	eq(seq.bindings[0].name, "Lamp Main", "applied through the host")
	ur.undo()
	eq(seq.bindings[0].name, "lamp", "one undo step")
	ol.edit_name(bi)
	ol._edit.text = "other"
	ol.finish_edit(false)
	eq(seq.bindings[0].name, "lamp", "cancel keeps the name")
	ol.edit_name(bi)
	ol.finish_edit(true)
	ok(not host.log.has("apply rename lamp"), "an unchanged name does nothing")
	ol.edit_name(ti)
	eq(ol._edit.text, "Light Energy", "a track row: its shown name")
	ol._edit.text = "Glow"
	ol.finish_edit(true)
	eq(seq.bindings[0].tracks[0].display_name, "Glow", "track renamed")
	var node := OmniLight3D.new()
	node.name = "Lamp_preview"
	host.add_child(node)
	host.nodes[seq.bindings[0].id] = node
	eq(ol.label_of(host.rows.rows[bi]), "Lamp_preview", "a resolved node (scene or preview): its name")
const Toolbar := preload("res://addons/cine_sequencer/editor/toolbar.gd")


func test_channel_rows_select_and_key() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	var tt := seq.bindings[0].find_track("Transform")
	host.rows.expanded[tt] = true
	host.rows.expanded[Rows.group_key(tt, "Position")] = true
	host.rebuild_rows()
	var ti: int = host.rows.index_of_track(tt)
	var gi := ti + 1
	var ci: int = host.rows.index_of_track(tt, &"loc.x")
	eq(host.rows.rows[gi].kind, "group", "group row")
	# A click on the name of a channel row selects that row (not its track row).
	var y: float = ol.row_rect(ci).get_center().y
	_mouse(ol, Vector2(140, y), true)
	_mouse(ol, Vector2(140, y), false)
	ok(host.sel.track == tt and host.sel.sub == "c:loc.x", "channel row focused")
	ok(host.sel.row_selected(host.rows.rows[ci]), "channel row selected")
	ok(not host.sel.row_selected(host.rows.rows[ti]), "its track row is not")
	_mouse(ol, Vector2(140, ol.row_rect(gi).get_center().y), true)
	_mouse(ol, Vector2(140, ol.row_rect(gi).get_center().y), false)
	ok(host.sel.row_selected(host.rows.rows[gi]) and not host.sel.row_selected(host.rows.rows[ci]), "group row selected")
	host.sel.track = tt
	eq(host.sel.sub, "", "setting the track clears the sub row")
	# The channel row's key buttons go to the host with the row.
	var kb: Dictionary = ol.row_buttons(ci).filter(func(b): return b.name == "key")[0]
	_mouse(ol, kb.rect.get_center(), true)
	_mouse(ol, kb.rect.get_center(), false)
	ok(host.log.has("key %d" % ci), "key action of the channel row")
	# Key times of one channel.
	tt.sections[0].ensure_channel(&"rot.y").add_key(1.0, 90.0)
	eq(Rows.key_times(tt, &"loc.x"), [0.0, 2.0], "loc.x key times")
	eq(Rows.key_times(tt, &"rot.y"), [1.0], "rot.y key times")
	eq(Rows.key_times(tt, &"scale.z"), [], "a channel without keys")
	await tree.process_frame


func test_rows_filter() -> void:
	var seq := _seq()
	var rows := Rows.new()
	var tt := seq.bindings[0].find_track("Transform")
	var pt := seq.bindings[0].find_track("Property")
	rows.build(seq)
	var all := rows.rows.size()
	var labels := func() -> Array: return rows.rows.map(func(r): return Rows.row_text(r))
	rows.filter = "SCALE"
	rows.build(seq)
	# The Property track on "scale" and the Scale group of the Transform track, with the rows above.
	eq(labels.call(), ["box", "Transform", "Scale", "scale"], "matches and the rows above them")
	ok(not rows.expanded.has(tt), "the user's expand state is untouched")
	ok(rows.row_open(rows.rows[1]), "the Transform track shows open while filtering")
	ok(not rows.row_open(rows.rows[2]), "a match keeps its own state (Scale closed)")
	var y := 0.0
	for r in rows.rows:
		near(r.y, y, 1e-6, "rows packed")
		y += r.h
	near(rows.height, y, 1e-6, "height of the filtered rows")
	# A binding that matches brings every row below it.
	rows.filter = "bo"
	rows.build(seq)
	eq(labels.call(), ["box", "Transform", "scale"], "binding match: its tracks")
	# Channel match: the track and the group opened up to it.
	rows.filter = "y"
	rows.build(seq)
	eq(labels.call(), ["box", "Transform", "Position", "Y", "Rotation", "Y", "Scale", "Y", "scale", "y"],
			"channel matches")
	rows.toggle_row(rows.rows[1])
	rows.build(seq)
	eq(labels.call(), ["box", "Transform", "scale", "y"], "a row opened by the filter closes")
	rows.filter = "nothing like it"
	rows.build(seq)
	eq(rows.rows.size(), 0, "no match: no rows")
	rows.filter = ""
	rows.build(seq)
	eq(rows.rows.size(), all, "filter cleared: every row")
	# The outliner's filter keeps the selection.
	var host := _widgets(seq)
	host.sel.track = pt
	host.rows.filter = "Position"
	host.rebuild_rows()
	eq(host.rows.index_of_track(pt), -1, "selected row filtered out")
	host.rows.filter = ""
	host.rebuild_rows()
	ok(host.sel.track == pt and host.sel.row_selected(host.rows.rows[host.rows.index_of_track(pt)]), "still selected")
	host.outliner.queue_redraw()
	await tree.process_frame


func test_recent_list() -> void:
	var l: Array = Toolbar.push_recent([], "res://a.tres", "res://s.tscn")
	l = Toolbar.push_recent(l, "res://b.tres", "")
	l = Toolbar.push_recent(l, "res://a.tres", "res://t.tscn")
	eq(l.map(func(e): return e.path), ["res://a.tres", "res://b.tres"], "most recent first, no duplicate")
	eq(l[0].scene, "res://t.tscn", "the scene it was last opened with")
	for i in 20:
		l = Toolbar.push_recent(l, "res://x%d.tres" % i, "")
	eq(l.size(), Toolbar.MAX_RECENT, "capped")
	l = Toolbar.push_recent(l, "res://new.tres", "", func(p): return p != "res://x19.tres")
	ok(not l.any(func(e): return e.path == "res://x19.tres"), "gone files dropped")


# --- UE style mouse and keys (UX review stage U1) -----------------------------------------------------

const Shortcuts := preload("res://addons/cine_sequencer/editor/shortcuts.gd")


func _wheel(c: Control, pos: Vector2, button: int, mods := {}) -> void:
	_mouse(c, pos, true, button, mods)
	_mouse(c, pos, false, button, mods)


func test_wheel_scrolls_rows() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var ol: Control = host.outliner
	tl.size = Vector2(1000, 100)   # lower than the rows, so they can scroll
	ol.size = Vector2(250, 100 - TimelineView.HEAD_H)
	ok(host.rows.height > tl.size.y - TimelineView.HEAD_H, "rows taller than the view")
	var t0: float = tl.t0
	var pps: float = tl.pps
	_wheel(tl, Vector2(300, 80), MOUSE_BUTTON_WHEEL_DOWN)
	var step: float = tl.scroll_y
	near(step, TimelineView.WHEEL_PX, 1e-6, "the wheel scrolls the rows")
	near(tl.t0, t0, 1e-9, "the wheel does not pan")
	near(tl.pps, pps, 1e-9, "the wheel does not zoom")
	ok(tl._zoom_target < 0.0, "no zoom started")
	_wheel(tl, Vector2(300, 80), MOUSE_BUTTON_WHEEL_UP)
	near(tl.scroll_y, 0.0, 1e-6, "and back")
	# The same distance over the outliner.
	_wheel(ol, Vector2(100, 20), MOUSE_BUTTON_WHEEL_DOWN)
	near(tl.scroll_y, step, 1e-6, "one tick over the outliner scrolls as far")
	_wheel(ol, Vector2(100, 20), MOUSE_BUTTON_WHEEL_UP)
	# Shift pans in time, Ctrl zooms.
	_wheel(tl, Vector2(300, 80), MOUSE_BUTTON_WHEEL_DOWN, {"shift": true})
	ok(tl.t0 > t0, "shift + wheel down pans later")
	near(tl.scroll_y, 0.0, 1e-6, "shift + wheel does not scroll rows")
	_wheel(tl, Vector2(300, 80), MOUSE_BUTTON_WHEEL_UP, {"ctrl": true})
	ok(tl._zoom_target > pps, "ctrl + wheel up zooms in")
	near(tl.scroll_y, 0.0, 1e-6, "ctrl + wheel does not scroll rows")


func test_right_drag_pans_and_middle_click_keys() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	var ri: int = host.rows.index_of_track(tt)
	var y: float = tl.row_top(ri) + host.rows.rows[ri].h * 0.5
	# Right drag: pans, no menu on release.
	_mouse(tl, Vector2(300, y), true, MOUSE_BUTTON_RIGHT)
	_move(tl, Vector2(301, y))
	near(tl.t0, 0.0, 1e-9, "inside the drag threshold nothing moves")
	_move(tl, Vector2(250, y))
	near(tl.t0, 0.5, 1e-6, "right drag pans in time")
	_mouse(tl, Vector2(250, y), false, MOUSE_BUTTON_RIGHT)
	eq(host.log.filter(func(l): return l.begins_with("menu")), [], "no menu after a right drag")
	eq(tl._drag, "", "pan ended")
	tl.t0 = 0.0
	# Right click in place: the menu, on release.
	_mouse(tl, Vector2(300, y), true, MOUSE_BUTTON_RIGHT)
	_move(tl, Vector2(301, y))
	_mouse(tl, Vector2(301, y), false, MOUSE_BUTTON_RIGHT)
	eq(host.log.filter(func(l): return l.begins_with("menu")).size(), 1, "menu after a right click")
	# Middle drag still pans; a middle click keys the lane under the mouse.
	_mouse(tl, Vector2(300, y), true, MOUSE_BUTTON_MIDDLE)
	_move(tl, Vector2(200, y))
	_mouse(tl, Vector2(200, y), false, MOUSE_BUTTON_MIDDLE)
	near(tl.t0, 1.0, 1e-6, "middle drag pans")
	eq(host.log.filter(func(l): return l.begins_with("key here")), [], "no key after a middle drag")
	tl.t0 = 0.0
	_mouse(tl, Vector2(330, y), true, MOUSE_BUTTON_MIDDLE)
	_mouse(tl, Vector2(330, y), false, MOUSE_BUTTON_MIDDLE)
	eq(host.log.filter(func(l): return l.begins_with("key here")), ["key here section 3.300"], "middle click keys")
	_mouse(tl, Vector2(330, 5), true, MOUSE_BUTTON_MIDDLE)
	_mouse(tl, Vector2(330, 5), false, MOUSE_BUTTON_MIDDLE)
	eq(host.log.filter(func(l): return l.begins_with("key here")).size(), 1, "not on the ruler")
	# A right press during a drag cancels it and opens no menu.
	var k: Dictionary = tl.row_keys(ri)[1]
	var c: CineChannel = tt.sections[0].channels[&"loc.x"]
	var menus: int = host.log.filter(func(l): return l.begins_with("menu")).size()
	_mouse(tl, Vector2(k.x, k.y), true)
	_move(tl, Vector2(k.x + 60, k.y))
	_mouse(tl, Vector2(k.x + 60, k.y), true, MOUSE_BUTTON_RIGHT)
	_mouse(tl, Vector2(k.x + 60, k.y), false, MOUSE_BUTTON_RIGHT)
	_mouse(tl, Vector2(k.x + 60, k.y), false)
	near(c.times[1], 2.0, 1e-6, "right press cancelled the key drag")
	eq(host.log.filter(func(l): return l.begins_with("menu")).size(), menus, "no menu after the cancel")
	# Outliner: a right click under the rows opens the Add menu.
	_mouse(host.outliner, Vector2(100, 390), true, MOUSE_BUTTON_RIGHT)
	ok(host.log.has("add menu"), "add menu on the empty outliner area")


func test_bounded_section_moves_at_once() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var cmd: Commands = host.cmd
	var pt := seq.bindings[0].find_track("Property")
	var s: CineSection = pt.sections[0]
	var ri: int = host.rows.index_of_track(pt)
	ok(tl.spans_sequence(s), "the builder's section covers the sequence")
	# Whole-sequence section, not selected: a drag box-selects, the section stays.
	var rect: Rect2 = tl._section_rect(ri, s)
	var y := rect.get_center().y
	_mouse(tl, Vector2(150, y - 4), true)
	_move(tl, Vector2(250, y + 4))
	_mouse(tl, Vector2(250, y + 4), false)
	near(s.start, 0.0, 1e-6, "a whole-sequence section does not move unselected")
	eq(host.sel.sections.size(), 0, "and is not selected by the box")
	# Bounded (1 s to 3 s), not selected: the drag moves it at once, one undo step.
	cmd.begin("Resize")
	cmd.resize_section_live(s, 1, 3.0)
	cmd.commit()
	cmd.begin("Move")
	cmd.move_sections_live([s], 0.5)
	cmd.commit()
	near(s.start, 0.5, 1e-6, "bounded start")
	ok(not tl.spans_sequence(s), "bounded now")
	host.sel.clear()
	rect = tl._section_rect(ri, s)
	var body := Vector2(rect.position.x + 130, y)
	eq(tl.hit(body).kind, "section", "section body")
	_mouse(tl, body, true)
	_move(tl, body + Vector2(40, 0))
	_move(tl, body + Vector2(100, 0))
	_mouse(tl, body + Vector2(100, 0), false)
	near(s.start, 1.5, 1e-6, "bounded section moved without selecting first")
	eq(host.sel.sections, [s], "and is selected")
	ur.undo()
	near(s.start, 0.5, 1e-6, "one undo step")
	# Ctrl + click still toggles instead of grabbing.
	host.sel.clear()
	_mouse(tl, body, true, MOUSE_BUTTON_LEFT, {"ctrl": true})
	_mouse(tl, body, false, MOUSE_BUTTON_LEFT, {"ctrl": true})
	eq(host.sel.sections, [s], "ctrl + click selects")


func _key(code: int, mods := {}) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code as Key
	e.pressed = true
	e.shift_pressed = mods.get("shift", false)
	e.ctrl_pressed = mods.get("ctrl", false)
	return e


func test_shortcut_table() -> void:
	var c := {"ctrl": true}
	var s := {"shift": true}
	var cs := {"ctrl": true, "shift": true}
	var table := [
		[KEY_SPACE, {}, "play"],
		[KEY_LEFT, {}, "step_back"], [KEY_RIGHT, {}, "step_forward"],
		[KEY_LEFT, s, "jump_back"], [KEY_RIGHT, s, "jump_forward"],
		[KEY_LEFT, c, "nudge_back"], [KEY_RIGHT, c, "nudge_forward"],
		[KEY_UP, {}, "go_start"], [KEY_UP, c, "go_end"],
		[KEY_PAGEUP, {}, "go_start"], [KEY_PAGEDOWN, {}, "go_end"],
		[KEY_COMMA, {}, "prev_key"], [KEY_PERIOD, {}, "next_key"],
		[KEY_COMMA, cs, "prev_marker"], [KEY_PERIOD, cs, "next_marker"],
		[KEY_COMMA, c, "trim_start"], [KEY_PERIOD, c, "trim_end"], [KEY_SLASH, c, "split"], [KEY_SLASH, {}, ""],
		[KEY_HOME, {}, "frame_range"], [KEY_HOME, c, ""], [KEY_END, {}, ""],
		[KEY_A, {}, "frame_all"], [KEY_A, c, ""],
		[KEY_F, {}, "frame_selection"], [KEY_F, c, "focus_filter"],
		[KEY_V, {}, "toggle_expand"], [KEY_V, s, "toggle_expand_deep"], [KEY_V, c, "paste"],
		[KEY_ENTER, {}, "key_track"], [KEY_S, {}, "key_transform"], [KEY_S, c, ""],
		[KEY_W, s, "key_loc"], [KEY_E, s, "key_rot"], [KEY_R, s, "key_scale"],
		[KEY_W, {}, ""], [KEY_E, {}, ""], [KEY_R, {}, ""],
		[KEY_M, {}, "add_marker"],
		[KEY_D, c, "duplicate"], [KEY_C, c, "copy"], [KEY_X, c, "cut"], [KEY_X, {}, ""],
		[KEY_C, s, "toggle_lock"], [KEY_P, s, "toggle_pilot"],
		[KEY_T, c, "focus_time"], [KEY_T, cs, "toggle_time_display"], [KEY_T, {}, ""],
		[KEY_DELETE, {}, "delete"], [KEY_F2, {}, "rename"],
		[KEY_I, {}, "selection_start"], [KEY_O, {}, "selection_end"], [KEY_I, c, ""], [KEY_O, c, ""],
		[KEY_BRACKETLEFT, {}, "range_start"], [KEY_BRACKETRIGHT, {}, "range_end"],
		[KEY_BRACKETLEFT, c, ""], [KEY_BRACKETRIGHT, c, ""],
		[KEY_MINUS, {}, "zoom_out"], [KEY_EQUAL, {}, "zoom_in"],
		[KEY_1, {}, "interp_auto"], [KEY_2, {}, "interp_user"], [KEY_3, {}, "interp_break"],
		[KEY_4, {}, "interp_linear"], [KEY_5, {}, "interp_constant"], [KEY_6, {}, "interp_ease"],
		[KEY_7, {}, ""], [KEY_Z, c, ""],
	]
	for row in table:
		eq(Shortcuts.action_of(_key(row[0], row[1])), row[2],
				"%s %s" % [OS.get_keycode_string(row[0]), row[1]])


func test_tangent_modes_keep_the_curve() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	var c: CineChannel = s.channels[&"loc.x"]
	# Three rising keys, cubic: the middle one has a slope.
	cmd.key_values(tt, 1.0, {&"loc.x": 1.0}, CineChannel.Interp.CUBIC)
	cmd.set_interp([Selection.key(tt, s, 0.0, &"loc.x"), Selection.key(tt, s, 1.0, &"loc.x")], CineChannel.Interp.CUBIC)
	eq(c.key_count(), 3, "three keys")
	eq(c.tangent_modes[1], CineChannel.TangentMode.AUTO, "auto by default")
	var before := [c.sample(0.4), c.sample(1.0), c.sample(1.6)]
	var mid := [Selection.key(tt, s, 1.0, &"loc.x")]
	cmd.set_interp(mid, CineChannel.Interp.CUBIC, "", CineChannel.TangentMode.USER)
	eq(c.tangent_modes[1], CineChannel.TangentMode.USER, "user tangents")
	ok(absf(c.tan_in[1]) > 0.1, "the automatic slope became the stored one")
	near(c.tan_out[1], c.tan_in[1], 1e-9, "user: one slope")
	near(c.sample(0.4), before[0], 1e-6, "curve unchanged before the key")
	near(c.sample(1.6), before[2], 1e-6, "curve unchanged after the key")
	cmd.set_interp(mid, CineChannel.Interp.CUBIC, "", CineChannel.TangentMode.BREAK)
	eq(c.tangent_modes[1], CineChannel.TangentMode.BREAK, "broken tangents")
	near(c.sample(1.6), before[2], 1e-6, "curve unchanged by break")
	# A stored slope stays when the neighbours move (auto would follow them).
	c.values[2] = 40.0
	var held: float = c.tan_in[1]
	near(c._slope_in(1), held, 1e-9, "the stored slope is used")
	cmd.set_interp(mid, CineChannel.Interp.CUBIC)
	eq(c.tangent_modes[1], CineChannel.TangentMode.AUTO, "back to auto")
	ok(absf(c._slope_in(1) - held) > 0.1, "auto follows the neighbours again")
	cmd.set_interp(mid, CineChannel.Interp.LINEAR)
	eq(c.interps[1], CineChannel.Interp.LINEAR, "linear")
	ur.undo()
	eq(c.interps[1], CineChannel.Interp.CUBIC, "undo")


func test_nudge_cut_and_jump_times() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var cmd: Commands = host.cmd
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	var c: CineChannel = s.channels[&"loc.x"]
	var frame := 1.0 / seq.fps
	# Nudge keys one frame, one undo step, the selection follows.
	host.sel.set_keys([Selection.key(tt, s, 2.0)])
	host.sel.keys = cmd.nudge(host.sel, frame)
	near(c.times[1], 2.0 + frame, 1e-6, "key nudged one frame")
	near(s.channels[&"loc.y"].times[1], 2.0 + frame, 1e-6, "every channel of the key")
	near(host.sel.keys[0].t, 2.0 + frame, 1e-6, "selection follows")
	ur.undo()
	near(c.times[1], 2.0, 1e-6, "undo nudge")
	# Without keys: the sections; without both: the markers.
	host.sel.clear()
	host.sel.select_section(s)
	cmd.nudge(host.sel, -frame)
	near(s.start, -frame, 1e-6, "section nudged")
	ur.undo()
	host.sel.clear()
	host.sel.select_marker(seq.markers[0])
	cmd.nudge(host.sel, frame)
	near(seq.markers[0].time, 3.0 + frame, 1e-6, "marker nudged")
	ur.undo()
	near(seq.markers[0].time, 3.0, 1e-6, "undo marker nudge")
	# Cut = copy + delete under its own action name.
	var keys := [Selection.key(tt, s, 2.0)]
	var clip := Commands.copy_keys(keys)
	cmd.delete_keys(keys, "Cut keys")
	eq(c.key_count(), 1, "cut removed the key")
	cmd.paste_keys(clip, 2.5)
	near(c.times[1], 2.5, 1e-6, "pasted at 2.5 s")
	ur.undo()
	ur.undo()
	near(c.times[1], 2.0, 1e-6, "undo cut")
	# Jump targets: keys (0, 1, 1.5 event, 2), section bounds (0, 4), the marker (3).
	var all: Array = tl.nav_times()
	near(TimelineView.next_time(all, 0.0, 1), 1.0, 1e-6, "next: the key at 1 s")
	near(TimelineView.next_time(all, 2.0, 1), 3.0, 1e-6, "next: the marker")
	near(TimelineView.next_time(all, 3.0, 1), 4.0, 1e-6, "next: the section end")
	ok(is_inf(TimelineView.next_time(all, 4.0, 1)), "nothing after the end")
	near(TimelineView.next_time(all, 4.0, -1), 3.0, 1e-6, "previous: the marker")
	near(TimelineView.next_time(all, 1.5, -1), 1.0, 1e-6, "previous: the key before")
	ok(is_inf(TimelineView.next_time(all, 0.0, -1)), "nothing before the start")
	var marks: Array = tl.nav_times(false, false, true)
	eq(marks.size(), 1, "markers only")
	near(TimelineView.next_time(marks, 0.0, 1), 3.0, 1e-6, "next marker")
	var only_keys: Array = tl.nav_times(true, false, false)
	ok(is_inf(TimelineView.next_time(only_keys, 2.0, 1)), "keys only: no bound after the last key")


const RangeBar := preload("res://addons/cine_sequencer/editor/range_bar.gd")
const Transport := preload("res://addons/cine_sequencer/editor/transport.gd")


func test_playback_range_handles() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var y := TimelineView.RULER_H - 3.0
	var pb := TimelineView.play_bounds(seq)
	near(pb.x, 0.0, 1e-6, "no range: from the start")
	near(pb.y, 4.0, 1e-6, "no range: to the end")
	eq(tl.hit(Vector2(2, y)).kind, "range", "start handle in the ruler")
	eq(tl.hit(Vector2(2, y)).edge, -1, "start edge")
	eq(tl.hit(Vector2(398, y)).edge, 1, "end handle")
	eq(tl.hit(Vector2(2, 5)).kind, "ruler", "above the handles: the ruler scrubs")
	# Drag the start handle to 1 s (snapped to frames), one undo step.
	_mouse(tl, Vector2(1, y), true)
	_move(tl, Vector2(40, y))
	_move(tl, Vector2(100.4, y))
	_mouse(tl, Vector2(100.4, y), false)
	near(seq.play_range.x, 1.0, 1e-6, "range start dragged")
	near(seq.play_range.y, 4.0, 1e-6, "range end at the sequence end")
	# The end handle, past the start: clamped one frame after it.
	_mouse(tl, Vector2(399, y), true)
	_move(tl, Vector2(300, y))
	_move(tl, Vector2(20, y))
	_mouse(tl, Vector2(20, y), false)
	near(seq.play_range.y, 1.0 + 1.0 / 30.0, 1e-6, "end stays after the start")
	ur.undo()
	near(seq.play_range.y, 4.0, 1e-6, "undo the end drag")
	ur.undo()
	eq(seq.play_range, Vector2(-1, -1), "undo the start drag: no range")
	# Covering the whole sequence stores "no range".
	eq(TimelineView.range_value(0.0, 4.0, seq), Vector2(-1, -1), "whole sequence = no range")
	eq(TimelineView.range_value(-2.0, 9.0, seq), Vector2(-1, -1), "clamped into the sequence")
	near(TimelineView.range_value(2.0, 2.0, seq).y, 2.0 + 1.0 / 30.0, 1e-6, "at least one frame")


func test_snap_options_and_follow_key() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	host.time = 1.0
	# Defaults: frame grid and the playhead are targets.
	near(tl.snap_time(1.04), 1.0, 1e-6, "snaps to the playhead")
	host.snap_opts = {"playhead": false, "keys": false, "markers": false}
	near(tl.snap_time(1.04), 1.033333, 1e-5, "frame grid only")
	host.snap_opts = {"frames": false, "playhead": false, "keys": false, "markers": false}
	near(tl.snap_time(1.04), 1.04, 1e-6, "nothing snaps")
	host.snap_opts = {"frames": false, "playhead": false, "keys": false}
	near(tl.snap_time(2.97), 3.0, 1e-6, "markers only")
	host.snap_opts = {}
	# Dragging keys moves the playhead to the grabbed key; the playhead is then no snap target.
	var tt := seq.bindings[0].find_track("Transform")
	var ri: int = host.rows.index_of_track(tt)
	var k2: Dictionary = tl.row_keys(ri)[1]
	host.time = 0.0
	_mouse(tl, Vector2(k2.x, k2.y), true)
	_move(tl, Vector2(k2.x + 10, k2.y))
	_move(tl, Vector2(k2.x + 13, k2.y))
	near(host.time, 2.133333, 1e-5, "playhead follows the key")
	_move(tl, Vector2(k2.x + 16, k2.y))
	_mouse(tl, Vector2(k2.x + 16, k2.y), false)
	near(tt.sections[0].channels[&"loc.x"].times[1], 2.166667, 1e-5, "the old playhead did not hold the key")
	ur.undo()
	host.snap_opts = {"follow_key": false}
	host.time = 0.5
	_mouse(tl, Vector2(k2.x, k2.y), true)
	_move(tl, Vector2(k2.x + 20, k2.y))
	_mouse(tl, Vector2(k2.x + 20, k2.y), false)
	near(host.time, 0.5, 1e-6, "follow off: the playhead stays")
	# Scrub snapping off: the ruler drag gives the raw time.
	host.snap_opts = {"scrub": false}
	host.time = 1.5
	_mouse(tl, Vector2(150, 5), true)
	_move(tl, Vector2(151.7, 5))
	_mouse(tl, Vector2(151.7, 5), false)
	near(host.time, 1.517, 1e-6, "scrub not snapped")
	# A marker dragged in small steps moves: it is no snap target of itself.
	host.snap_opts = {"playhead": false}
	var mk: CineMarker = seq.markers[0]
	var my := TimelineView.RULER_H + 5.0
	_mouse(tl, Vector2(300, my), true)
	for i in range(1, 5):
		_move(tl, Vector2(300 + i * 4, my))
	_mouse(tl, Vector2(316, my), false)
	near(mk.time, 3.166667, 1e-5, "marker moved in 4 px steps")


func test_range_bar() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var bar := RangeBar.new()
	bar.host = host
	bar.build()
	host.add_child(bar)
	bar.slider.size = Vector2(408, 20)   # 400 px of track
	# View 0 .. 10 s (1000 px at 100 px/s): the slider spans 0 .. 10 s, 40 px a second.
	near(tl.view_end(), 10.0, 1e-6, "view end")
	eq(bar.span(), Vector2(0, 10), "span: sequence and view")
	bar.refresh()
	eq(bar.view_start.text, "0", "view start field")
	eq(bar.view_end.text, "300", "view end field (frames)")
	eq(bar.play_end.text, "120", "play end: the sequence end")
	eq(bar.length_edit.text, "120", "length")
	# Zoom: the thumb's end from 10 s to 5 s.
	eq(bar.slider_hit(404.0), "end", "thumb end")
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = Vector2(404, 10)
	bar.slider_input(e)
	var m := InputEventMouseMotion.new()
	m.position = Vector2(204, 10)
	bar.slider_input(m)
	e.pressed = false
	bar.slider_input(e)
	near(tl.t0, 0.0, 1e-6, "start stays")
	near(tl.view_end(), 5.0, 1e-4, "view end dragged")
	# Pan: drag the middle by 40 px (1 s at the span at the press).
	var sp: Vector2 = bar.span()
	e.pressed = true
	e.position = Vector2(50, 10)
	eq(bar.slider_hit(50.0), "move", "inside the thumb")
	bar.slider_input(e)
	m.position = Vector2(50 + 400.0 / (sp.y - sp.x), 10)
	bar.slider_input(m)
	e.pressed = false
	bar.slider_input(e)
	near(tl.t0, 1.0, 1e-4, "panned one second")
	near(tl.view_end(), 6.0, 1e-4, "same zoom")
	# Fields: view, playback range (one undo step each), length.
	bar._typed(bar.view_start, "30")
	near(tl.t0, 1.0, 1e-4, "view start 30 f")
	bar._typed(bar.play_start, "15")
	near(seq.play_range.x, 0.5, 1e-6, "playback start typed")
	bar._typed(bar.play_end, "90")
	near(seq.play_range.y, 3.0, 1e-6, "playback end typed")
	bar._typed(bar.play_end, "abc")
	near(seq.play_range.y, 3.0, 1e-6, "not a number: nothing")
	ur.undo()
	near(seq.play_range.y, 4.0, 1e-6, "undo playback end")
	bar._typed(bar.length_edit, "150")
	near(seq.length, 5.0, 1e-6, "length typed")
	# Double click: the whole sequence.
	e.pressed = true
	e.double_click = true
	bar.slider_input(e)
	ok(tl.t0 < 0.0 and tl.view_end() > 5.0, "framed the sequence")
	bar.queue_redraw()
	bar.slider.queue_redraw()
	await tree.process_frame


func test_time_fields() -> void:
	eq(Transport.format_time(1.5, 30, true), "45", "frames")
	eq(Transport.format_time(-0.0001, 30, false), "0.000", "no -0")
	eq(Transport.format_time(1.23456, 30, false), "1.235", "seconds")
	near(Transport.parse_time(" 45 ", 30, true), 1.5, 1e-6, "frames typed")
	near(Transport.parse_time("1.25", 30, false), 1.25, 1e-6, "seconds typed")
	ok(is_nan(Transport.parse_time("x", 30, true)), "not a number")


func test_set_key_time_and_snap_to_frames() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var tt := seq.bindings[0].find_track("Transform")
	var s: CineSection = tt.sections[0]
	var x: Variant = s.channels[&"loc.x"]
	var keys := [Selection.key(tt, s, 0.0), Selection.key(tt, s, 2.0)]
	# The earliest key goes to the time; the other keeps its distance. One undo step.
	var moved := cmd.set_keys_time(keys, 0.5)
	near(x.times[0], 0.5, 1e-6, "first key at the time")
	near(x.times[1], 2.5, 1e-6, "second key keeps the distance")
	eq(moved.size(), 2, "keys returned")
	ur.undo()
	near(x.times[0], 0.0, 1e-6, "undo: one step")
	# Off-frame keys go to the nearest frame each (30 fps), in one undo step.
	var off := cmd.set_keys_time(keys, 0.012)
	near(x.times[1], 2.012, 1e-6, "keys off the frames")
	var snapped := cmd.snap_keys_to_frames(off, 30)
	near(x.times[0], 0.0, 1e-6, "0.012 -> frame 0")
	near(x.times[1], 2.0, 1e-6, "2.012 -> frame 60")
	near(s.channels[&"loc.z"].times[1], 2.0, 1e-6, "every channel of the key")
	near(float(snapped[1].t), 2.0, 1e-6, "returned keys at the new times")
	ur.undo()
	near(x.times[1], 2.012, 1e-6, "undo snap")
	# Items snap too.
	var ev := seq.find_master("Event")
	var es: CineSection = ev.sections[0]
	var it := cmd.set_keys_time([Selection.key(ev, es, es.items[0].t, &"", true)], 1.51)
	cmd.snap_keys_to_frames(it, 30)
	near(KeyOps.to_seq(es, es.items[0].t), 1.5, 1e-6, "an item snapped to frame 45")


func test_key_shapes_hover_and_bands() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	var ri: int = host.rows.index_of_track(tt)
	# Keys carry their interpolation for the shape (no colour any more).
	var k: Dictionary = tl.row_keys(ri)[0]
	ok(k.has("interp") and not k.has("color"), "key entry has interp")
	# Hover lights a key, and a drag clears the hover and shows a time tooltip.
	_move(tl, Vector2(k.x, k.y))
	eq(tl._hover.get("kind", ""), "key", "hovered key")
	ok(TimelineView._same_hover(tl._hover, tl.hit(Vector2(k.x, k.y))), "same hover")
	ok(not TimelineView._same_hover(tl._hover, {}), "different from nothing")
	_mouse(tl, Vector2(k.x, k.y), true)
	_move(tl, Vector2(k.x + 30, k.y))
	ok(tl._hover.is_empty(), "no hover while dragging")
	ok(tl._tip.begins_with("9") and tl._tip.contains("(+9)"), "tooltip frame and delta: " + tl._tip)
	_mouse(tl, Vector2(k.x + 30, k.y), false)
	eq(tl._tip, "", "tooltip gone after the drag")
	ur.undo()
	# The whole-sequence section of a plain track is a band; a clip row is not.
	var r: Dictionary = host.rows.rows[ri]
	ok(tl.is_band(r, tt.sections[0]), "transform section covering the sequence is a band")
	tt.sections[0].end = 2.0
	ok(not tl.is_band(r, tt.sections[0]), "a shorter section is a bar")
	# Ruler minor ticks: whole frames when showing frames, at least 6 px apart.
	tl.pps = 100.0
	var step: float = tl._tick_step()
	var n: int = tl._minor_count(step)
	ok(step / n * tl.pps >= 6.0, "minor ticks 6 px apart or more")
	eq(int(round(step * 30)) % n, 0, "minor ticks on whole frames")
	# Scaled metrics follow set_ui_scale.
	tl.set_ui_scale(2.0)
	near(tl.key_r, TimelineView.KEY_R * 2.0, 1e-6, "key radius scaled")
	near(tl.head_h, TimelineView.HEAD_H * 2.0, 1e-6, "head scaled")
	tl.set_ui_scale(1.0)
	host.outliner.set_ui_scale(2.0)
	near(host.outliner.left_w, Outliner.LEFT_W * 2.0, 1e-6, "outliner sizes scaled")
	host.outliner.set_ui_scale(1.0)


# --- UX review U4: summary keys, layer bars, key bars, value fields, row toggles ---------------------

## box: a Transform track (band, position keys at 0.5 and 1.5) and a scale Property track whose
## section is bounded (0.5 to 2.5, keys at 1.0 and 2.0 sequence time).
func _layer_seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var box := b.possess("box", {path = "Box"})
	b.transform(box).pos_key(0.5, Vector3.ZERO).pos_key(1.5, Vector3(4, 0, 0))
	b.property(box, "scale", TYPE_VECTOR3).key(1.0, Vector3.ONE).key(2.0, Vector3(2, 2, 2))
	var seq := b.build()
	var s: CineSection = seq.bindings[0].find_track("Property").sections[0]
	s.start = 0.5
	s.clip_in = 0.5
	s.end = 2.5
	return seq


## Key times of a track (one channel) as text, "0.500 1.500", for exact comparisons.
func _seq_times(tr: CineTrack, ch := &"") -> String:
	return " ".join(Rows.key_times(tr, ch).map(func(t): return "%.3f" % t))


func test_summary_keys_and_layer_bar() -> void:
	var seq := _layer_seq()
	var host := _widgets(seq)
	host.snap_on = false
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	var pt := seq.bindings[0].find_track("Property")
	var ps: CineSection = pt.sections[0]
	var bi: int = host.rows.index_of_binding(seq.bindings[0])
	# D6: one summary mark per key time of the tracks below, standing for every key there.
	var marks: Array = tl.row_keys(bi)
	eq(marks.map(func(m): return snappedf(m.t, 1e-4)), [0.5, 1.0, 1.5, 2.0], "summary key times")
	ok(marks.all(func(m): return m.summary), "summary marks")
	eq(marks[0].keys.size(), 1, "the transform key at 0.5")
	# Dragging a summary key moves every key at its time.
	var cy: float = tl.row_top(bi) + host.rows.rows[bi].h * 0.5
	_mouse(tl, Vector2(150, cy), true)
	eq(tl._press_hit.kind, "key", "summary key hit")
	_move(tl, Vector2(160, cy))
	_mouse(tl, Vector2(160, cy), false)
	eq(_seq_times(tt), "0.500 1.600", "summary key moved its transform keys")
	ok(host.sel.binding == seq.bindings[0] and host.sel.track == null, "binding row stays focused")
	ur.undo()
	eq(_seq_times(tt), "0.500 1.500", "undo")
	# E3: the layer bar spans the band keys and the bounded section.
	var lb: Dictionary = tl.layer_bar(bi)
	near(lb.layer.start, 0.5, 1e-6, "layer start")
	near(lb.layer.end, 2.5, 1e-6, "layer end (the bounded section's end)")
	eq(lb.layer.keys.size(), 2, "band keys in the layer")
	eq(lb.layer.sections, [ps], "bounded section in the layer")
	var by: float = lb.rect.get_center().y
	ok(by > cy + tl.key_r + 2.0, "bar under the summary keys")
	# Drag the middle: everything moves, one undo step.
	_mouse(tl, Vector2(125, by), true)
	eq(tl._press_hit.kind, "layer", "layer bar hit")
	eq(tl._press_hit.edge, 0, "its middle")
	_move(tl, Vector2(175, by))
	_mouse(tl, Vector2(175, by), false)
	eq(_seq_times(tt), "1.000 2.000", "band keys moved")
	near(ps.start, 1.0, 1e-6, "bounded section moved")
	near(ps.end, 3.0, 1e-6, "its length kept")
	eq(_seq_times(pt), "1.500 2.500", "its keys with it")
	eq(ur.get_current_action_name(), "Move layer", "one undo step")
	ur.undo()
	eq(_seq_times(tt), "0.500 1.500", "undo the move (one step)")
	near(ps.start, 0.5, 1e-6, "section back")
	# Drag the left end: scale around the right end.
	_mouse(tl, Vector2(50, by), true)
	eq(tl._press_hit.edge, -1, "left end")
	_move(tl, Vector2(0, by))
	_mouse(tl, Vector2(0, by), false)
	eq(_seq_times(tt), "0.000 1.250", "band keys scaled around the right end")
	near(ps.start, 0.0, 1e-6, "section start scaled")
	near(ps.end - ps.start, 2.0, 1e-6, "section length kept")
	ur.undo()
	# Moving stays inside the sequence.
	_mouse(tl, Vector2(125, by), true)
	_move(tl, Vector2(900, by))
	_mouse(tl, Vector2(900, by), false)
	near(ps.end, 4.0, 1e-6, "clamped at the sequence end")
	ur.undo()
	# Escape cancels a layer drag.
	_mouse(tl, Vector2(125, by), true)
	_move(tl, Vector2(175, by))
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	tl._gui_input(esc)
	eq(_seq_times(tt), "0.500 1.500", "cancelled")
	_mouse(tl, Vector2(175, by), false)
	# A locked track leaves the layer; a locked binding has no bar.
	tt.locked = true
	host.rebuild_rows()
	eq(tl.layer_bar(bi).layer.keys.size(), 0, "locked track's keys not in the layer")
	tt.locked = false
	seq.bindings[0].locked = true
	host.rebuild_rows()
	ok(tl.layer_bar(bi).is_empty(), "locked binding: no layer bar")
	seq.bindings[0].locked = false


func test_key_bars() -> void:
	var seq := _layer_seq()
	var host := _widgets(seq)
	host.snap_on = false
	var tl: Control = host.timeline
	var tt := seq.bindings[0].find_track("Transform")
	host.rows.set_open(tt, true)
	host.rebuild_rows()
	# loc.y holds 0 from 0.5 to 1.5: a bar; loc.x goes 0 -> 4: none; the track row: none (x differs).
	var ry: int = host.rows.index_of_track(tt, &"loc.y")
	var rx: int = host.rows.index_of_track(tt, &"loc.x")
	eq(tl.key_bars(ry).size(), 1, "bar between equal keys")
	eq(tl.key_bars(rx).size(), 0, "no bar between different values")
	eq(tl.key_bars(host.rows.index_of_track(tt)).size(), 0, "no bar on the track row")
	var kb: Dictionary = tl.key_bars(ry)[0]
	near(kb.x0, 50.0, 1e-3, "from the first key")
	near(kb.x1, 150.0, 1e-3, "to the second")
	# Dragging the bar moves both keys of that channel only.
	_mouse(tl, Vector2(100, kb.y), true)
	eq(tl._press_hit.kind, "keybar", "key bar hit")
	eq(host.sel.keys.size(), 2, "both keys selected")
	_move(tl, Vector2(120, kb.y))
	_mouse(tl, Vector2(120, kb.y), false)
	eq(_seq_times(tt, &"loc.y"), "0.700 1.700", "both keys moved")
	eq(_seq_times(tt, &"loc.x"), "0.500 1.500", "other channel untouched")
	ur.undo()
	eq(_seq_times(tt, &"loc.y"), "0.500 1.500", "undo")


func test_outliner_value_field() -> void:
	var seq := _layer_seq()
	var host := _widgets(seq)
	var ol: Control = host.outliner
	ol.size = Vector2(360, 400)
	var tt := seq.bindings[0].find_track("Transform")
	host.rows.set_open(tt, true)
	host.rebuild_rows()
	var ri: int = host.rows.index_of_track(tt, &"loc.x")
	host.values["%s|loc.x" % tt.id] = 1.25
	var vr: Rect2 = ol.value_rect(ri)
	ok(vr.size.x > 0.0, "a channel row has a value field")
	eq(ol.row_value(host.rows.rows[ri]), 1.25, "the value at the playhead")
	eq(Outliner.value_text(1.25), "1.25", "value text")
	eq(Outliner.value_text(-0.0001), "0", "no -0")
	eq(ol.value_rect(host.rows.index_of_binding(seq.bindings[0])).size.x, 0.0, "a binding row has none")
	# A drag keys the channel at the playhead, one undo step.
	host.time = 1.0
	_mouse(ol, vr.get_center(), true)
	_move(ol, vr.get_center() + Vector2(100, 0))
	_move(ol, vr.get_center() + Vector2(200, 0))
	_mouse(ol, vr.get_center() + Vector2(200, 0), false)
	eq(ur.get_current_action_name(), "Key value", "one undo step")
	var c: CineChannel = tt.sections[0].channels[&"loc.x"]
	var i := KeyOps.find_key(c, 1.0)
	ok(i >= 0, "keyed at the playhead")
	near(c.values[i], 1.25 + 200 * Outliner.VALUE_STEP, 1e-6, "value from the drag")
	ur.undo()
	eq(KeyOps.find_key(c, 1.0), -1, "undo removes the key")
	# A click opens the line edit; the typed expression is keyed.
	_mouse(ol, vr.get_center(), true)
	_mouse(ol, vr.get_center(), false)
	ok(ol._vedit != null, "line edit open")
	ol._vedit.text = "3 * 2"
	ol.finish_value_edit(true)
	near(c.values[KeyOps.find_key(c, 1.0)], 6.0, 1e-6, "typed value keyed")
	ur.undo()
	_mouse(ol, vr.get_center(), true)
	_mouse(ol, vr.get_center(), false)
	ol._vedit.text = "abc"
	ol.finish_value_edit(true)
	ok(host.warnings.back().begins_with("Not a number"), "bad text refused")
	# Locked: read only, a warning.
	tt.locked = true
	host.rebuild_rows()
	ok(not Outliner.value_editable(host.rows.rows[ri]), "locked: read only")
	var hist := ur.get_history_count()
	_mouse(ol, vr.get_center(), true)
	_move(ol, vr.get_center() + Vector2(50, 0))
	_mouse(ol, vr.get_center() + Vector2(50, 0), false)
	eq(ur.get_history_count(), hist, "nothing keyed")
	ok(host.warnings.back().contains("locked"), "warned")
	tt.locked = false
	# A narrow outliner keeps the name and drops the field.
	ol.size = Vector2(200, 400)
	eq(ol.value_rect(ri).size.x, 0.0, "narrow: no field")
	await tree.process_frame


func test_row_toggles() -> void:
	var seq := _seq()
	var cmd := _cmd(seq)
	var lamp := cmd.add_possess("Lamp", NodePath("Lamp"))
	var box := seq.bindings[0]
	var tt := box.find_track("Transform")
	var pt := box.find_track("Property")
	var rows := Rows.new()
	rows.build(seq)
	var all := rows.rows.size()
	var labels := func() -> Array: return rows.rows.map(func(r): return Rows.row_text(r))
	# Only keyed: the Lamp binding has nothing; inside Transform only Position has keys.
	rows.only_keyed = true
	rows.set_open(tt, true)
	rows.build(seq)
	ok(rows.index_of_binding(lamp) < 0, "binding without keys left out")
	ok(rows.index_of_binding(box) >= 0, "keyed binding kept")
	ok(labels.call().has("Position") and not labels.call().has("Rotation"), "only keyed groups")
	ok(labels.call().has("Event") and not labels.call().has("Master"), "the keyed event track, no master header")
	# Combined with the text filter.
	rows.filter = "pos"
	rows.build(seq)
	eq(labels.call(), ["box", "Transform", "Position", "X", "Y", "Z"], "text and only keyed (open group)")
	rows.filter = ""
	rows.only_keyed = false
	rows.set_open(tt, false)
	# Isolate a track: it and the rows above it (opened).
	rows.collapsed[box] = true
	rows.isolate = [pt]
	rows.build(seq)
	eq(labels.call(), ["box", "scale"], "isolated track with its binding opened")
	ok(rows.collapsed.has(box), "the user's state untouched")
	rows.isolate = [box]
	rows.collapsed.erase(box)
	rows.build(seq)
	eq(labels.call(), ["box", "Transform", "scale"], "isolated binding with its tracks")
	rows.isolate = []
	# Scene selection: only the selected bindings.
	rows.scene_only = true
	rows.build(seq)
	eq(rows.rows.size(), 0, "nothing selected: no rows")
	rows.scene_bindings = [lamp]
	rows.build(seq)
	eq(labels.call(), ["Lamp"], "the selected binding")
	rows.scene_only = false
	ok(not rows.toggles_on(), "all off")
	rows.build(seq)
	eq(rows.rows.size(), all, "every row again")


## UX review E12: a marker's comment, its hover tooltip, saved with the sequence.
func test_marker_comment_and_tooltip() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var m: CineMarker = seq.markers[0]
	var my := TimelineView.RULER_H + 5.0
	eq(tl._get_tooltip(Vector2(tl.x_of(m.time), my)), "Gate: gate at 90", "tooltip without a comment")
	host.cmd.set_props(m, {"comment": "wait for the door "}, "Marker comment")
	eq(tl._get_tooltip(Vector2(tl.x_of(m.time), my)), "Gate: gate at 90\nwait for the door", "tooltip with the comment")
	eq(tl._get_tooltip(Vector2(tl.x_of(1.0), my)), "", "no tooltip off a marker")
	ur.undo()
	eq(m.comment, "", "undo comment")
	ur.redo()
	var path := "user://test_marker_comment.tres"
	ResourceSaver.save(seq, path)
	var back: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	eq(back.markers[0].comment, "wait for the door ", "comment saved")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## UX review A6 / E8: Ctrl + drag of a section edge scales its time, Alt + drag of its body slips it.
func test_section_scale_and_slip() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	var pt := seq.bindings[0].find_track("Property")
	var ri: int = host.rows.index_of_track(pt)
	var s: CineSection = pt.sections[0]
	# Make it a bounded section 0..2 s (the keys are at local 0 and 1 s).
	host.cmd.set_props(s, {"end": 2.0, "ease_out": 0.4}, "Setup")
	var rect: Rect2 = tl._section_rect(ri, s)
	var y := rect.get_center().y
	eq(tl.hit(Vector2(rect.end.x - 1, y)).kind, "edge", "right edge")
	# Ctrl + drag the right edge from 2 s to 4 s: twice as long, half the rate.
	_mouse(tl, Vector2(rect.end.x - 1, y), true, MOUSE_BUTTON_LEFT, {"ctrl": true})
	_move(tl, Vector2(rect.end.x + 50, y))
	_move(tl, Vector2(400, y))
	_mouse(tl, Vector2(400, y), false)
	near(s.end, 4.0, 1e-6, "scaled end")
	near(s.rate, 0.5, 1e-6, "rate halved")
	near(s.clip_in, 0.0, 1e-6, "clip_in stays")
	near(s.ease_out, 0.8, 1e-6, "ease scales")
	near(s.local_time(2.0), 1.0, 1e-6, "the key at local 1 s now plays at 2 s")
	ur.undo()
	near(s.end, 2.0, 1e-6, "undo scale end")
	near(s.rate, 1.0, 1e-6, "undo scale rate")
	# Ctrl + drag the left edge from 0 to 1 s: the end stays, the local span stays.
	host.cmd.begin("Scale section")
	host.cmd.scale_section_live(s, -1, 1.0)
	host.cmd.commit()
	near(s.start, 1.0, 1e-6, "left edge scaled")
	near(s.rate, 2.0, 1e-6, "rate doubled")
	near(s.local_time(2.0), 2.0, 1e-6, "local time at the end stays")
	ur.undo()
	near(s.start, 0.0, 1e-6, "undo left scale")
	# Plain drag of the edge still trims (rate stays).
	rect = tl._section_rect(ri, s)
	_mouse(tl, Vector2(rect.end.x - 1, y), true)
	_move(tl, Vector2(rect.end.x - 30, y))
	_move(tl, Vector2(150, y))
	_mouse(tl, Vector2(150, y), false)
	near(s.end, 1.5, 1e-6, "trimmed")
	near(s.rate, 1.0, 1e-6, "trim keeps rate")
	ur.undo()
	# Alt + drag the body by +0.5 s: clip_in -0.5, edges stay, one undo step.
	rect = tl._section_rect(ri, s)
	var body := Vector2(rect.position.x + 60, y)
	eq(tl.hit(body).kind, "section", "body")
	_mouse(tl, body, true, MOUSE_BUTTON_LEFT, {"alt": true})
	_move(tl, body + Vector2(20, 0))
	_move(tl, body + Vector2(50, 0))
	_mouse(tl, body + Vector2(50, 0), false)
	near(s.clip_in, -0.5, 1e-6, "slipped")
	near(s.start, 0.0, 1e-6, "start stays")
	near(s.end, 2.0, 1e-6, "end stays")
	eq(host.sel.sections, [s], "slipped section selected")
	ur.undo()
	near(s.clip_in, 0.0, 1e-6, "undo slip")
	# A locked track does not slip.
	pt.locked = true
	_mouse(tl, body, true, MOUSE_BUTTON_LEFT, {"alt": true})
	_move(tl, body + Vector2(50, 0))
	_mouse(tl, body + Vector2(50, 0), false)
	near(s.clip_in, 0.0, 1e-6, "locked: no slip")
	pt.locked = false


## UX review E1: the selection range's bounds, the keys inside it, saved with the sequence.
func test_selection_range() -> void:
	var seq := _seq()
	var host := _widgets(seq)
	var tl: Control = host.timeline
	eq(TimelineView.selection_bounds(seq), Vector2(-1, -1), "none by default")
	seq.selection_range = Vector2(-1.0, 9.0)
	eq(TimelineView.selection_bounds(seq), Vector2(0.0, 4.0), "clamped into the sequence")
	# Keys: Transform at 0 and 2 s, scale property at 0 and 1 s, the event at 1.5 s.
	var ks: Array = tl.keys_in_time(0.5, 2.0)
	var times: Array = ks.map(func(e): return KeyOps.to_seq(e.section, float(e.t)))
	times.sort()
	ok(not times.is_empty() and times.all(func(t): return t >= 0.5 and t <= 2.0), "only keys inside")
	ok(times.has(1.0) and times.has(1.5) and times.has(2.0), "keys at 1, 1.5 and 2 s")
	for i in ks.size():
		for j in range(i + 1, ks.size()):
			ok(not Selection.same_key(ks[i], ks[j]), "each key once")
	eq(tl.keys_in_time(2.5, 2.9).size(), 0, "none in an empty span")
	# Drawing with a range does not error.
	tl.queue_redraw()
	await tree.process_frame
	var path := "user://test_selection_range.tres"
	seq.selection_range = Vector2(1.0, 2.0)
	ResourceSaver.save(seq, path)
	var back: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	eq(back.selection_range, Vector2(1.0, 2.0), "saved")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- shortcuts in EditorSettings (stage 8, DESIGN_EDITOR 13) -----------------------------------------

func test_shortcut_actions_agree_with_the_table() -> void:
	var Shortcuts = load("res://addons/cine_sequencer/editor/shortcuts.gd")
	var names := {}
	for a in Shortcuts.ACTIONS:
		ok(not names.has(a[0]), "one entry per action: " + a[0])
		names[a[0]] = true
		for k in a[2]:
			var e: InputEventKey = Shortcuts.key_event(k[0], k[1])
			# What the editor sends for Ctrl: ctrl_pressed.
			var ctrl := e.command_or_control_autoremap
			e.command_or_control_autoremap = false
			e.ctrl_pressed = ctrl
			eq(Shortcuts.action_of(e), a[0], "default key of " + a[0])
		eq(Shortcuts.default_shortcut(a[0]).events.size(), a[2].size(), "shortcut events " + a[0])


func test_rebound_shortcuts() -> void:
	var Shortcuts = load("res://addons/cine_sequencer/editor/shortcuts.gd")
	var defaults := func(action: String) -> Variant: return Shortcuts.default_shortcut(action).events
	eq(Shortcuts.custom_from(defaults), {}, "nothing rebound")
	var split_on_k: InputEventKey = Shortcuts.key_event(KEY_K, "")
	var custom: Dictionary = Shortcuts.custom_from(func(action: String) -> Variant:
		return [split_on_k] if action == "split" else Shortcuts.default_shortcut(action).events)
	eq(custom.keys(), ["split"], "split rebound")
	var k := InputEventKey.new()
	k.keycode = KEY_K
	eq(Shortcuts.action_with(k, custom), "split", "the new key")
	var old := InputEventKey.new()
	old.keycode = KEY_SLASH
	old.ctrl_pressed = true
	eq(Shortcuts.action_with(old, custom), "", "the old key no longer splits")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	eq(Shortcuts.action_with(space, custom), "play", "the others keep the table")
	eq(Shortcuts.custom_from(func(a): return null), {}, "not registered: none")


## The Pilot without an editor: a plain camera stands in for the editor view.
class FakeLock extends "res://addons/cine_sequencer/editor/viewport_lock.gd":
	var cam: Camera3D

	func editor_camera() -> Camera3D:
		return cam


## Closing the editor turns Pilot off: it says so only when Pilot was on (headless exports printed it).
func test_pilot_off_logs_only_when_it_was_on() -> void:
	var lock := FakeLock.new()
	var said: Array[String] = []
	lock.log_fn = func(msg: String) -> void: said.append(msg)
	lock.cam = Camera3D.new()
	lock.pilot_target = Camera3D.new()
	tree.root.add_child(lock.cam)
	tree.root.add_child(lock.pilot_target)
	lock.cam.fov = 50.0
	lock.pilot_target.fov = 30.0
	lock.set_pilot(false)
	eq(said.size(), 0, "silent when Pilot was off")
	lock.set_pilot(true)
	near(lock.cam.fov, 30.0, 1e-4, "looks through the target")
	lock.set_pilot(false)
	lock.set_pilot(false)
	eq(said.count("Pilot off"), 1, "said once")
	near(lock.cam.fov, 50.0, 1e-4, "fov put back")
	lock.cam.free()
	lock.pilot_target.free()
