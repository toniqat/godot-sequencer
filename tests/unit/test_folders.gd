extends "res://tests/test_base.gd"
## Outliner folders (CineFolder, DESIGN_EDITOR 4): nesting, master tracks, pin / lock / enable, drag
## and drop, the enable state in playback, files of the former format.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")
const Outliner := preload("res://addons/cine_sequencer/editor/outliner.gd")
const TimelineView := preload("res://addons/cine_sequencer/editor/timeline_view.gd")
const Preview := preload("res://addons/cine_sequencer/editor/preview.gd")
const FakeHost := preload("res://tests/support/fake_host.gd")

var ur: UndoRedo
var a1: CineBinding
var a2: CineBinding
var c1: CineBinding


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


## Three bindings (a1 with a Transform track) and an Event master track.
func _seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	a1 = b.possess("a1", {path = "A1"})
	a2 = b.possess("a2", {path = "A2"})
	c1 = b.possess("c1", {path = "C1"})
	b.transform(a1).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(4, 0, 0))
	b.event(1.0, &"hello")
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
	host.add_child(tl)
	host.timeline = tl
	var ol := Outliner.new()
	ol.host = host
	ol.size = Vector2(300, 600)
	host.add_child(ol)
	host.outliner = ol
	return host


func _click(ol: Control, pos: Vector2, double := false) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = pos
		e.pressed = pressed
		e.double_click = double and pressed
		ol._gui_input(e)


## Drags the row of obj to y.
func _drag(host: FakeHost, obj: Resource, y: float) -> void:
	var ol: Control = host.outliner
	var from := Vector2(150, ol.row_rect(_row(host, obj)).get_center().y)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = from
	e.pressed = true
	ol._gui_input(e)
	for to in [from.y + 10.0, y]:
		var m := InputEventMouseMotion.new()
		m.position = Vector2(150, to)
		ol._gui_input(m)
	e = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = Vector2(150, y)
	ol._gui_input(e)


func _row(host: FakeHost, obj: Resource) -> int:
	for i in host.rows.rows.size():
		if Outliner.row_object(host.rows.rows[i]) == obj:
			return i
	return -1


func _mid(host: FakeHost, obj: Resource) -> float:
	return host.outliner.row_rect(_row(host, obj)).get_center().y


func _kinds(rows: Object) -> Array:
	return rows.rows.map(func(r): return "%s:%d" % [r.kind, r.depth])


func test_nested_rows_and_master_tracks() -> void:
	var seq := _seq()
	var ev: CineTrack = seq.master_tracks[0]
	var cmd = Commands.new(ur, seq)
	var outer: CineFolder = cmd.add_folder("Outer", null, [a1, ev])
	var inner: CineFolder = cmd.add_folder("Inner", outer, [a2])
	var rows = Rows.new()
	rows.build(seq)
	eq(_kinds(rows), ["folder:0", "folder:1", "binding:2", "track:1", "binding:1", "track:2", "binding:0"],
			"folders first, then master tracks, then bindings")
	eq(cmd.folder_of(inner), outer, "nested")
	ok(not cmd.can_move_to_folder(outer, inner), "not into a folder below it")
	ok(not cmd.can_move_to_folder(outer, outer), "not into itself")
	ok(not cmd.can_move_to_folder(a1.tracks[0], outer), "not a track of a binding")
	rows.toggle_row(rows.rows[0])
	rows.build(seq)
	eq(_kinds(rows), ["folder:0", "binding:0"], "closed")
	rows.set_all_open(seq, true)
	rows.isolate = [inner]
	rows.build(seq)
	eq(rows.rows.map(func(r): return r.label if r.kind == "folder" else r.binding.name), ["Outer", "Inner", "a2"], "isolate a folder")
	rows.isolate = []
	cmd.remove_folder(outer)
	eq(seq.folders, [inner], "the inner folder goes up")
	eq(cmd.folder_of(a1), null, "its bindings go up")
	ur.undo()
	eq(seq.folders, [outer], "undo")
	eq(cmd.folder_of(inner), outer, "undo keeps the nesting")
	cmd.remove_folder(inner)
	eq(cmd.folder_of(a2), outer, "to the folder above")
	cmd.remove_binding(a2)
	ok(not outer.items.has(a2), "a deleted binding leaves its folder")
	ur.undo()
	ok(outer.items.has(a2), "undo delete")


func test_lock_enable_pin() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	var outer: CineFolder = cmd.add_folder("Outer", null, [c1])
	cmd.add_folder("Inner", outer, [a1])
	var tr: CineTrack = a1.tracks[0]
	var ol: Control = host.outliner
	var btn := func(n: String) -> Vector2:
		return ol.row_buttons(_row(host, outer)).filter(func(b): return b.name == n)[0].rect.get_center()
	eq(ol.row_buttons(_row(host, outer)).map(func(b): return b.name), ["pin", "lock", "enable"], "folder buttons")
	_click(ol, btn.call("lock"))
	ok(outer.locked and cmd.frozen(tr) and cmd.binding_frozen(a1), "lock reaches the inner folder")
	ok(host.rows.rows[_row(host, a1)].frozen and not host.rows.rows[_row(host, a1)].off, "row frozen")
	ok(not a1.locked, "the binding's own state stays")
	ur.undo()
	ok(not cmd.frozen(tr), "undo lock")
	_click(ol, btn.call("enable"))
	ok(not outer.enabled and host.rows.rows[_row(host, a1)].off, "disabled")
	ur.undo()
	_click(ol, btn.call("pin"))
	eq(_kinds(host.rows).slice(0, 3), ["folder:0", "folder:1", "binding:2"], "pinned with what is in it")
	ok(host.rows.rows[_row(host, a1)].pinned and not host.rows.rows[_row(host, a2)].pinned, "only the folder")
	cmd.remove_folder(outer)
	ok(seq.pins.is_empty(), "a removed folder is not pinned")


func test_enable_in_playback() -> void:
	var seq := _seq()
	var ev: CineTrack = seq.master_tracks[0]
	var cmd = Commands.new(ur, seq)
	var sig := Preview.signature(seq)
	var outer: CineFolder = cmd.add_folder("Outer")
	cmd.add_folder("Inner", outer, [a1, ev])
	ok(Preview.signature(seq) != sig, "the preview starts again when folders change")
	var entries: Array = CineEvaluator.new(seq).entries
	eq(entries.size(), 2, "two tracks")
	ok(entries.all(func(e): return CineEvaluator.is_on(e)), "on")
	outer.enabled = false
	ok(not entries.any(func(e): return CineEvaluator.is_on(e)), "off through the outer folder")


func test_enable_time_track() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var tt: CineTrack = cmd.add_track(null, "Time")
	tt.scope = "sequence"
	var f: CineFolder = cmd.add_folder("F", null, [tt])
	eq(CineTimeWarp.time_tracks(seq), [tt], "on")
	f.enabled = false
	eq(CineTimeWarp.time_tracks(seq), [], "off with its folder")


func test_drag_and_drop() -> void:
	var seq := _seq()
	var ev: CineTrack = seq.master_tracks[0]
	var host := _host(seq)
	var cmd = host.cmd
	var f: CineFolder = cmd.add_folder("F")
	var g: CineFolder = cmd.add_folder("G")
	_drag(host, a1, _mid(host, f))
	eq(cmd.folder_of(a1), f, "a binding onto a folder")
	_drag(host, ev, _mid(host, f))
	eq(cmd.folder_of(ev), f, "a master track onto a folder")
	_drag(host, c1, _mid(host, a1))
	eq(cmd.folder_of(c1), f, "among the rows of a folder")
	eq(seq.bindings, [c1, a1, a2], "in the place of that row")
	_drag(host, a1, _mid(host, c1))
	eq(seq.bindings, [a1, c1, a2], "reorder inside the folder")
	_drag(host, a1, _mid(host, a2))
	eq(cmd.folder_of(a1), null, "onto a top level row: out")
	ur.undo()
	eq(cmd.folder_of(a1), f, "one undo step")
	_drag(host, a1, 590.0)
	eq(cmd.folder_of(a1), null, "onto the empty area: out")
	_drag(host, g, _mid(host, f))
	eq(cmd.folder_of(g), f, "a folder into a folder")
	_drag(host, f, _mid(host, g))
	eq(seq.folders, [f], "not into itself")
	_drag(host, g, host.outliner.row_rect(_row(host, f)).position.y + 2.0)
	eq(seq.folders, [g, f], "the upper edge: before it")
	host.rows.collapsed[f] = true
	host.rebuild_rows()
	_drag(host, a2, _mid(host, f))
	ok(_row(host, a2) >= 0, "a closed folder opens for what went in")
	host.outliner.queue_redraw()
	await tree.process_frame


func test_rename_select_and_steps() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	var f: CineFolder = cmd.add_folder("F", null, [a2])
	var ol: Control = host.outliner
	var i := _row(host, f)
	_click(ol, Vector2(150, _mid(host, f)))
	ok(host.sel.row_selected(host.rows.rows[i]), "a folder row can be selected")
	_click(ol, Vector2(150, _mid(host, a2)))
	ok(not host.sel.row_selected(host.rows.rows[i]), "and left")
	_click(ol, Vector2(150, _mid(host, f)), true)
	ok(ol.is_editing(), "double click renames")
	ol._edit.text = "Cast"
	ol.finish_edit(true)
	eq(f.name, "Cast", "renamed")
	eq(cmd.sibling_step(a1, 1), 2, "steps over the binding in a folder")
	eq(cmd.sibling_step(a2, 1), 0, "alone in its folder")
	ok(ol._expanded(host.rows.rows[i]), "open icon")
	_click(ol, ol._arrow_rect(i).get_center())
	ok(not ol._expanded(host.rows.rows[i]), "closed icon")


func test_old_format_and_file() -> void:
	var seq := _seq()
	seq.folders = [{"name": "Actors", "color": Color.RED, "items": [&"a1", &"gone"]}]
	seq.migrate()
	var f: CineFolder = seq.folders[0]
	eq([f.name, f.color, f.items], ["Actors", Color.RED, [a1]], "dictionary to CineFolder")
	f.items.append(seq.master_tracks[0])
	f.folders.append(CineFolder.make("In"))
	f.locked = true
	seq.pins = [f]
	var path := "user://test_folders.tres"
	eq(ResourceSaver.save(seq, path), OK, "saved")
	var l := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
	var lf: CineFolder = l.folders[0]
	ok(lf.items[0] == l.bindings[0] and lf.items[1] == l.master_tracks[0], "items are the file's own objects")
	ok(lf.locked and lf.folders[0].name == "In" and l.pins[0] == lf, "state, nesting and pin saved")
	DirAccess.remove_absolute(path)


func test_camera_cut_in_a_folder() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	cmd.add_camera(0.0, Transform3D.IDENTITY)
	var cuts := seq.find_master("Camera Cut")
	var f: CineFolder = cmd.add_folder("F")
	_drag(host, cuts, _mid(host, f))
	eq(cmd.folder_of(cuts), f, "dragged into a folder")
	var r: Dictionary = host.rows.rows[_row(host, cuts)]
	ok(r.single and r.depth == 1, "one row under the folder")
	_drag(host, cuts, 590.0)
	eq(cmd.folder_of(cuts), null, "and out")


func test_empty_holds_spawned_nodes() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	var e: CineBinding = cmd.add_empty()
	var cam: CineBinding = cmd.add_camera(0.0, Transform3D(Basis(), Vector3(0, 0, 5)))
	ok(e.is_empty_node() and e.find_track("Transform") != null, "an Empty with a Transform track")
	eq([e.id, e.name], [&"empty_node", "Empty Node"], "its name")
	ok(not cmd.can_move_to_empty(a1, e), "not a node of the scene")
	ok(not cmd.can_move_to_empty(e, e), "not itself")
	_drag(host, cam, _mid(host, e))
	eq(e.children, [cam], "dragged into the Empty")
	ok(not seq.bindings.has(cam), "out of the top level")
	var inner: CineBinding = cmd.add_empty(&"Node3D", e)
	ok(not cmd.can_move_to_empty(e, inner), "not into one it holds")
	_drag(host, inner, _mid(host, cam))
	ok(e.children == [inner, cam] or e.children == [cam, inner], "stays in it")
	var f: CineFolder = cmd.add_folder("F")
	_drag(host, cam, _mid(host, f))
	ok(cmd.folder_of(cam) == f and seq.bindings.has(cam) and not e.children.has(cam), "from the Empty into a folder")
	ur.undo()
	ok(e.children.has(cam) and not f.items.has(cam), "one undo step")
	_drag(host, cam, 590.0)
	ok(seq.bindings.has(cam) and not e.children.has(cam), "onto the empty area: out")


func _play(seq: CineSequence, editor: bool) -> CinePlayer:
	var p := CinePlayer.new()
	p.sequence = seq
	p.in_editor = editor
	tree.root.add_child(p)
	p.seek(1.0)
	return p


func test_empty_moves_and_hides_its_nodes() -> void:
	var b := CineBuilder.new(4.0, 30)
	var seq := b.build()
	var cmd = Commands.new(ur, seq)
	var e: CineBinding = cmd.add_empty()
	var cam: CineBinding = cmd.add_camera(0.0, Transform3D(Basis(), Vector3(0, 0, 5)))
	cmd.move_to_empty(cam, e)
	cmd.key_values(e.find_track("Transform"), 0.0, {&"loc.x": 10.0})
	var vis: CineTrack = cmd.add_track(e, "Visibility")
	cmd.key_values(vis, 0.0, {&"visible": false})
	var p := _play(seq, false)
	p.origin = Transform3D(Basis(), Vector3(0, 100, 0))
	p.abort()
	p.seek(1.0)
	var en: Node3D = p.context().targets[e.id]
	var cn: Node3D = p.context().targets[cam.id]
	eq(cn.get_parent(), en, "spawned under the Empty")
	near_v3(cn.position, Vector3(0, 0, 5), 1e-4, "keys relative to the Empty")
	near_v3(cn.global_position, Vector3(10, 100, 5), 1e-4, "moves with it, the origin once")
	ok(not cn.is_visible_in_tree(), "hidden with it")
	var st: Variant = p.context().evaluator.read_binding_at(cam.id, 1.0, p.context(), func(): return cn.global_position)
	near_v3(st, Vector3(10, 100, 5), 1e-4, "read at another time")
	p.abort()
	ok(not is_instance_valid(cn) or cn.is_queued_for_deletion(), "freed")
	p.queue_free()


func test_kept_spawn_leaves_the_empty() -> void:
	var seq := CineBuilder.new(1.0, 30).build()
	var cmd = Commands.new(ur, seq)
	var e: CineBinding = cmd.add_empty()
	var cam: CineBinding = cmd.add_camera(0.0, Transform3D(Basis(), Vector3(0, 0, 5)))
	cmd.move_to_empty(cam, e)
	cmd.key_values(e.find_track("Transform"), 0.0, {&"loc.x": 10.0})
	var st: CineTrack = cmd.add_track(cam, "Spawn")
	st.completion = CineTrack.Completion.KEEP
	cmd.key_values(st, 0.0, {&"spawned": true})
	var p := _play(seq, false)
	var cn: Node3D = p.context().targets[cam.id]
	p._end(false)
	ok(is_instance_valid(cn) and cn.get_parent() == p, "kept, out of the freed Empty")
	near_v3(cn.global_position, Vector3(10, 0, 5), 1e-3, "in its place")
	p.queue_free()


func test_folder_nodes_in_the_preview() -> void:
	var seq := CineBuilder.new(4.0, 30).build()
	var cmd = Commands.new(ur, seq)
	var cam: CineBinding = cmd.add_camera(0.0, Transform3D.IDENTITY)
	var outer: CineFolder = cmd.add_folder("Outer")
	var inner: CineFolder = cmd.add_folder("Inner", outer, [cam])
	var sig := Preview.signature(seq)
	cmd.rename(inner, "Cams")
	ok(Preview.signature(seq) != sig, "a rename makes the nodes again")
	var p := _play(seq, true)
	eq(String(p.get_path_to(p.context().targets[cam.id])), "Outer/Cams/" + String(cam.id), "nested as in the outliner")
	p.abort()
	eq(p.get_children().filter(func(c): return not c is Camera3D and not c.is_queued_for_deletion()).size(), 0, "gone with the session")
	p.in_editor = false
	p.seek(1.0)
	eq(p.context().targets[cam.id].get_parent(), p, "no folder nodes in the game")
	p.abort()
	p.queue_free()


func test_bind_at_runtime() -> void:
	var seq := CineBuilder.new(4.0, 30).build()
	var cmd = Commands.new(ur, seq)
	var hero: CineBinding = cmd.add_possess("Hero", NodePath("Hero"))
	var root := Node.new()
	tree.root.add_child(root)
	var n := Node3D.new()
	n.name = "Hero"
	root.add_child(n)
	var target := func(editor: bool, bound: Node) -> Node:
		var p := CinePlayer.new()
		p.sequence = seq
		p.lookup_root = root
		p.in_editor = editor
		if bound != null:
			p.bind(hero.id, bound)
		root.add_child(p)
		p.seek(0.0)
		var out: Node = p.context().targets.get(hero.id)
		p.abort()
		p.free()
		return out
	eq(target.call(false, null), n, "found by its path")
	cmd.set_props(hero, {"runtime_bound": true})
	eq(target.call(false, null), null, "the game has to bind it")
	eq(target.call(true, null), n, "the preview still shows the scene node")
	eq(target.call(false, root), root, "bound")
	ok(hero.waits_for_bind(), "listed as a runtime binding")
	root.queue_free()


func test_sub_track_names() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	var au: CineTrack = cmd.add_track(null, "Audio")
	cmd.add_lane(au)
	cmd.add_lane(au)
	var row := func(lane: int) -> int:
		for i in host.rows.rows.size():
			var r: Dictionary = host.rows.rows[i]
			if r.kind == "subtrack" and r.track == au and r.lane == lane:
				return i
		return -1
	eq(host.rows.rows[row.call(1)].label, "Track 2", "default name")
	var ol: Control = host.outliner
	ol.edit_name(row.call(1))
	ok(ol.is_editing(), "a sub track row can be renamed")
	ol._edit.text = "Voice"
	ol.finish_edit(true)
	eq(host.rows.rows[row.call(1)].label, "Voice", "renamed")
	eq(host.rows.rows[row.call(0)].label, "Track 1", "only that one")
	eq(Commands.copy_track(au).settings.lane_names, {1: "Voice"}, "copied with the track")
	cmd.remove_lane(au, 0)
	eq(host.rows.rows[row.call(0)].label, "Voice", "moves up with its row")
	ur.undo()
	cmd.rename_lane(au, 1, "")
	ok(not au.settings.has("lane_names"), "the default again")


func test_buttons_of_the_selected_node_only() -> void:
	var seq := _seq()
	var host := _host(seq)
	var cmd = host.cmd
	var f: CineFolder = cmd.add_folder("F", null, [a1])
	var ol: Control = host.outliner
	var alpha := func(obj: Resource, button := "lock") -> float:
		var i := _row(host, obj)
		return ol.button_alpha(i, ol.row_buttons(i).filter(func(b): return b.name == button)[0], ol.family_rows())
	eq([alpha.call(a1), alpha.call(f), alpha.call(a2)], [0.0, 0.0, 0.0], "nothing selected: hidden")
	host.row_clicked(_row(host, a1))
	ok(alpha.call(a1) > alpha.call(a1.tracks[0]) and alpha.call(a1.tracks[0]) > 0.0, "its tracks dim")
	ok(alpha.call(f) > 0.0, "the folder above dim")
	eq(alpha.call(a2), 0.0, "another node hidden")
	host.row_clicked(_row(host, a1.tracks[0]))
	ok(alpha.call(a1) > 0.0 and alpha.call(a2) == 0.0, "from a track of the node")
	var i := _row(host, a2)
	ol._update_hover(ol.row_buttons(i).filter(func(b): return b.name == "lock")[0].rect.get_center())
	ok(alpha.call(a2, "lock") > 0.9, "the icon under the mouse bright")
	ok(alpha.call(a2, "enable") > 0.0 and alpha.call(a2, "enable") < 0.5, "the others of that row dim")
	ol.queue_redraw()
	await tree.process_frame
