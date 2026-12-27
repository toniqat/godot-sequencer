extends "res://tests/test_base.gd"
## What keeps the editor fast with many nodes, and the states it used to trip over: a new order without
## a new preview session (DESIGN_EDITOR 8.1), lookups that must agree with the plain search, nodes freed
## from outside, an undo or a closed sequence in the middle of a drag.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")
const KeyOps := preload("res://addons/cine_sequencer/editor/key_ops.gd")
const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")
const Preview := preload("res://addons/cine_sequencer/editor/preview.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const FakeHost := preload("res://tests/support/fake_host.gd")

var ur: UndoRedo
var root: Node3D


func before_each() -> void:
	ur = UndoRedo.new()
	root = Node3D.new()
	root.name = "Root"
	tree.root.add_child(root)
	for i in 3:
		var n := MeshInstance3D.new()
		n.name = "N%d" % i
		root.add_child(n)
		n.owner = root


func after_each() -> void:
	ur.free()
	root.free()
	super.after_each()


## Three scene nodes with a Transform and two tracks on one property, two spawned cameras.
func _seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	for i in 3:
		var h := b.possess("n%d" % i, {path = "N%d" % i})
		b.transform(h).pos_key(0.0, Vector3.ZERO).pos_key(4.0, Vector3(i + 1, 0, 0))
		b.property(h, "transparency").key(0.0, 0.2)
		b.property(h, "transparency").key(0.0, 0.7)
	for i in 2:
		b.transform(b.spawn_camera("c%d" % i, {fov = 50.0})).pos_key(0.0, Vector3(0, i, 0))
	var seq := b.build()
	seq.ensure_ids()
	return seq


func _host(seq: CineSequence) -> FakeHost:
	var host := FakeHost.new()
	tree.root.add_child(host)
	host.setup(seq, ur)
	var tl := TimelineView.new()
	tl.host = host
	tl.size = Vector2(1000, 600)
	tl.t0 = 0.0
	tl.pps = 100.0
	host.add_child(tl)
	host.timeline = tl
	var ol := Outliner.new()
	ol.host = host
	ol.size = Vector2(300, 600)
	host.add_child(ol)
	host.outliner = ol
	return host


func _button(c: Control, p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = p
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	c._gui_input(e)


func _motion(c: Control, p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	c._gui_input(e)


func test_reorder_keeps_the_session() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var pv = Preview.new()
	pv.open(seq, root, null)
	pv.seek(2.0)
	var ctx = pv.context()
	var cam: Node = pv.node_of(seq.bindings[3].id)
	var n0: MeshInstance3D = root.get_node("N0")
	var sig := Preview.signature(seq)

	cmd.move_binding(seq.bindings[4], 0)
	cmd.move_track(seq.bindings[1].tracks[1], 1)
	eq(Preview.signature(seq), sig, "an order is not a structure")
	pv.refresh()
	ok(pv.context() == ctx, "the same session")
	ok(pv.node_of(&"c0") == cam, "the spawned node stays")

	# The result is what a new session gives, for the tracks of one property too (the later one wins).
	var before := n0.transparency
	pv.player.restore_all_captured()
	pv.player.abort()
	pv.player.seek(2.0)
	near(n0.transparency, before, 1e-6, "as in a new session")
	near(n0.position.x, 0.5, 1e-4, "still animated")
	pv.close()
	near(n0.position.x, 0.0, 1e-5, "and restored at the end")
	near(n0.transparency, 0.0, 1e-6, "the value from before the preview")


func test_reorder_sorts_entries_and_nodes() -> void:
	var seq := _seq()
	var pv = Preview.new()
	pv.open(seq, root, null)
	pv.seek(1.0)
	seq.bindings.reverse()
	pv.refresh()
	var fresh := CineEvaluator.new(seq)
	eq(pv.player._evaluator.entries.map(func(e): return e.track.id), fresh.entries.map(func(e): return e.track.id),
			"entries in the order of a new evaluator")
	ok(pv.node_of(&"c1").get_index() < pv.node_of(&"c0").get_index(), "spawned siblings in the new order")
	pv.close()


func test_structure_still_restarts() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var sig := Preview.signature(seq)
	seq.bindings[0].tracks[0].enabled = false
	ok(Preview.signature(seq) != sig, "a track switched off")
	seq.bindings[0].tracks[0].enabled = true
	var f: CineFolder = cmd.add_folder("F", null, [seq.bindings[0]])
	sig = Preview.signature(seq)
	f.enabled = false
	ok(Preview.signature(seq) != sig, "a folder switched off")
	sig = Preview.signature(seq)
	cmd.move_to_folder([seq.bindings[0]], null)
	ok(Preview.signature(seq) != sig, "a binding taken out of a folder that is off")


## Two tracks swapping their bindings is not an order.
func test_track_belongs_to_its_binding() -> void:
	var seq := _seq()
	var sig := Preview.signature(seq)
	var t: CineTrack = seq.bindings[0].tracks[0]
	seq.bindings[0].tracks[0] = seq.bindings[1].tracks[0]
	seq.bindings[1].tracks[0] = t
	ok(Preview.signature(seq) != sig, "the session starts again")


func test_nodes_freed_from_outside() -> void:
	var seq := _seq()
	var pv = Preview.new()
	pv.open(seq, root, null)
	pv.seek(1.0)
	pv.node_of(&"c0").free()
	ok(pv.node_of(&"c0") == null, "no node instead of an error")
	pv.seek(2.0)
	root.get_node("N1").free()
	pv.seek(3.0)
	ok(pv.node_of(&"n1") == null, "the same for a scene node")
	pv.close()
	ok(root.get_node_or_null("N0") != null and pv.context() == null, "the session ends as usual")


func test_undo_in_a_drag() -> void:
	var seq := _seq()
	var host := _host(seq)
	var s: CineSection = seq.bindings[0].tracks[0].sections[0]
	host.cmd.set_props(s, {"start": 0.5}, "Edit section")
	host.cmd.begin("Move sections")
	host.cmd.touch(s)
	s.start = 1.5
	host.timeline._drag = "sections"
	ur.undo()
	ok(not host.cmd.is_open(), "the undo closes the open edit")
	near(s.start, 0.0, 1e-6, "and works on the state before the drag")
	_motion(host.timeline, Vector2(300, 100))
	eq(host.timeline._drag, "", "the drag stops")
	near(s.start, 0.0, 1e-6, "and changes nothing any more")
	host.free()


func test_rows_change_in_a_row_drag() -> void:
	var seq := _seq()
	var host := _host(seq)
	var ol = host.outliner
	var i: int = host.rows.rows.find_custom(func(r): return r.kind == "binding" and r.binding == seq.bindings[2])
	ol._drag_row = i
	ol._drag_obj = seq.bindings[2]
	ol._drag_serial = host.rows.serial
	seq.bindings.push_front(seq.bindings.pop_back())
	host.rows.build(seq)
	ok(ol._follow_drag(), "found again")
	ok(host.rows.rows[ol._drag_row].binding == seq.bindings[3], "at its new row")
	seq.bindings.remove_at(3)
	host.rows.build(seq)
	ok(not ol._follow_drag() and ol._drag_row == -1, "a removed row ends the drag")
	host.free()


func test_wrong_kind_and_closed_sequence() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var ev := CineEventTrack.new()
	seq.master_tracks.append(ev)
	seq.ensure_ids()
	var f: CineFolder = cmd.add_folder("F", null, [ev])
	cmd.move_to_folder([seq.bindings[0]], f, ev)
	ok(f.items.has(seq.bindings[0]), "a binding dropped on a master track goes into its folder")
	cmd.remove_binding(CineBinding.make(&"gone"))
	cmd.move_binding(CineBinding.make(&"gone"), 1)
	eq(seq.bindings.size(), 5, "a binding that is not in the sequence: nothing happens")

	var sel := Selection.new()
	var marker := CineMarker.new()
	seq.markers.append(marker)
	sel.markers = [marker]
	var proxy := KeyInspector.new()
	proxy.setup(cmd, sel)
	ok(not proxy.get_property_list().is_empty(), "a marker in the inspector")
	cmd.sequence = null
	eq(proxy._get_property_list().size(), 0, "no error after the sequence was closed")
	ok(not proxy._set(&"marker/comment", "x"), "nor when a field is still edited")
	eq(cmd.camera_bindings().size(), 0, "no cameras")


func test_lookups_agree_with_a_plain_search() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var c := CineChannel.new()
	var d := CineChannel.new()
	for i in 200:
		c.add_key(rng.randf() * 10.0, 0.0)
		d.add_key(c.times[rng.randi() % c.times.size()] if i % 2 else rng.randf() * 10.0, 0.0)
	var u := KeyOps.union_times([c, null, d])
	for t in c.times:
		eq(KeyOps.find_key(c, t), c.times.find(t), "find_key")
		ok(KeyOps.has_time(u, t, 2e-4), "in the union")
	eq(KeyOps.find_key(c, 11.0), -1, "past the end")
	eq(KeyOps.find_key(CineChannel.new(), 0.0), -1, "no keys")
	for i in range(1, u.size()):
		ok(u[i] - u[i - 1] > 1e-4, "sorted, no doubles")

	var s := CineSection.new()
	var sel := Selection.new()
	for t in c.times:
		sel.add_key(Selection.key(null, s, t, &"x", false))
	for i in 200:
		var k := Selection.key(null, s, c.times[i % c.times.size()] + rng.randf_range(-3e-4, 3e-4), &"x", false)
		eq(sel.has_key(k), sel.keys.any(func(o): return Selection.same_key(o, k)), "has_key")
	ok(not sel.has_key(Selection.key(null, s, c.times[0], &"y", false)), "another channel")
	sel.keys = []
	ok(not sel.has_key(Selection.key(null, s, c.times[0], &"x", false)), "assigning keys resets the lookup")


func test_visible_rows() -> void:
	var seq := _seq()
	var host := _host(seq)
	host.cmd.set_pinned(seq.bindings[1], true)
	host.rows.build(seq)
	var rows = host.rows
	for y in range(-5, int(rows.height) + 40, 7):
		var want := -1
		for i in rows.rows.size():
			if y >= rows.rows[i].y and y < rows.rows[i].y + rows.rows[i].h:
				want = i
		eq(rows.row_at(y), want, "row_at %d" % y)
	for scroll in [0.0, 30.0, 95.0]:
		var got: Array = rows.shown_range(false, scroll, 120.0)
		for i in rows.rows.size():
			var r: Dictionary = rows.rows[i]
			var y: float = r.y - scroll
			if not r.pinned and y + r.h > rows.pinned_h and y < 120.0:
				ok(got.has(i), "row %d is drawn at scroll %d" % [i, scroll])
		ok(rows.shown_range(true, scroll, 120.0).all(func(i): return rows.rows[i].pinned), "pinned rows apart")
	host.free()


## Long frames, as while the editor scans files.
func _wait(pv, frames: int) -> void:
	for i in frames:
		pv.own_waiting(0.5)


## Godot 4.7's Scene dock breaks when a row goes to index 0 of a parent that has rows, and when rows come
## and go quickly: a hidden first child, and new nodes listed only after a while without changes.
func test_scene_dock_is_spared() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var pv = Preview.new()
	pv.own_delay = 0.15
	pv.open(seq, root, null)
	pv.seek(1.0)
	var first: Node = pv.player.get_child(0)
	ok(first.owner == null, "a hidden child takes index 0")
	_wait(pv, 4)
	var cam: Node = pv.node_of(&"c0")
	ok(cam.owner == null and pv.is_preview_node(cam), "new nodes wait, long frames or not, and are known already")
	_wait(pv, 4)
	ok(cam.owner == root and pv.player.owner == root, "listed after own_delay")

	cmd.set_props(seq.bindings[0], {"enabled": false}, "Enable")
	pv.refresh()
	cam = pv.node_of(&"c0")
	_wait(pv, 4)
	ok(cam.owner == null, "a new session waits again")
	ok(pv.player.get_child(0) == first and cam.get_index() > 0, "the hidden child stays the first")
	_wait(pv, 4)
	ok(cam.owner == root, "listed again")

	pv.set_scene_owned(false)
	_wait(pv, 8)
	ok(cam.owner == null and pv.player.owner == null, "never while the scene is saved")
	pv.set_scene_owned(true)
	_wait(pv, 8)
	ok(cam.owner == root, "back after the save")
	pv.shutdown()


func test_inspector_follows_a_drag() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var tr: CineTrack = seq.bindings[0].tracks[0]
	var s: CineSection = tr.sections[0]
	var sel := Selection.new()
	sel.keys = [Selection.key(tr, s, 4.0, s.channels.keys()[0], false)]
	var proxy := KeyInspector.new()
	proxy.setup(cmd, sel)
	var told := [0]
	proxy.property_list_changed.connect(func(): told[0] += 1)
	cmd.begin("Move keys")
	sel.keys = cmd.move_keys_live(sel.keys, -1.0)
	ok(proxy.follow(cmd, sel), "a moved key: only values")
	near(proxy.get("time"), 3.0, 1e-6, "the key where the drag has it")
	eq(told[0], 0, "the inspector keeps its fields")
	cmd.commit()
	cmd.set_interp(sel.keys, CineChannel.Interp.EASE, "")
	ok(not proxy.follow(cmd, sel), "a new field (ease): the list is another one")
	eq(told[0], 1, "the inspector is told once")
	ok(proxy.follow(cmd, sel), "and not again")


## The .NET editor keeps the proxy past the end of GDScript (DESIGN_EDITOR 8.2): nothing may be left in it.
func test_released_inspector_proxy_holds_nothing() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var tr: CineTrack = seq.bindings[0].tracks[0]
	var s: CineSection = tr.sections[0]
	var marker := CineMarker.new()
	seq.markers.append(marker)
	var by_key := Selection.new()
	by_key.keys = [Selection.key(tr, s, 4.0, s.channels.keys()[0], false)]
	var by_section := Selection.new()
	by_section.sections = [s]
	var by_marker := Selection.new()
	by_marker.markers = [marker]
	for sel in [by_key, by_section, by_marker]:
		var proxy := KeyInspector.new()
		proxy.on_keys_moved = func(_ks): pass
		proxy.setup(cmd, sel)
		ok(not proxy.is_empty(), "shown")
		proxy.release()
		for p in proxy.get_property_list():
			if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v: Variant = proxy.get(p.name)
				ok(not (v is Object or v is Callable and not v.is_null() or v is Array and not v.is_empty()
						or v is Dictionary and not v.is_empty()), "%s is let go" % p.name)
		ok(proxy.is_empty(), "nothing to show")
		eq(proxy._get_property_list().size(), 0, "no fields")
		ok(proxy._get(&"section/start") == null, "no error when the inspector still reads it")
		ok(not proxy._set(&"section/start", 1.0), "nor when it still writes")
