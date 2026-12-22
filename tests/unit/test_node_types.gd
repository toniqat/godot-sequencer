extends "res://tests/test_base.gd"
## Node types a project registers for its sequences (CineNodeType, DESIGN_RUNTIME 6.4).

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Preview := preload("res://addons/cine_sequencer/editor/preview.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")
const PanelType := preload("res://tests/support/panel_type.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()
	CineRegistry.register_node(PanelType)


func after_each() -> void:
	ur.free()
	CineRegistry.unregister_node("Panel")
	super.after_each()


func test_registry() -> void:
	eq(CineRegistry.node_types().map(func(t): return t.type_name()).has("Panel"), true, "listed")
	eq(CineRegistry.node_type("Panel").menu_path(), "Screen/Panel", "by name")
	eq(CineRegistry.node_type("Old Panel"), CineRegistry.node_type("Panel"), "by a former name")
	eq(CineRegistry.node_type("Nope"), null, "unknown")
	CineRegistry.unregister_node("Panel")
	eq([CineRegistry.node_type("Panel"), CineRegistry.node_type("Old Panel")], [null, null], "unregistered")


func test_add_play_and_undo() -> void:
	var seq := CineBuilder.new(4.0, 30).build()
	var cmd := Commands.new(ur, seq)
	var sig := Preview.signature(seq)
	var b := cmd.add_node("Panel")
	eq([b.id, b.name, b.spawn_type, b.kind], [&"panel", "Panel", "Panel", CineBinding.Kind.SPAWN], "the binding")
	ok(not b.is_empty_node(), "no Empty")
	ok(Preview.signature(seq) != sig, "the preview starts again")
	var color: CinePropertyTrack = b.find_track("Property")
	eq([String(color.property), color.value_type], ["color", TYPE_COLOR], "the default track")
	near(color.sections[0].channels[&"a"].values[0], 0.5, 1e-6, "keyed at the start")
	ok(b.find_track("Visibility") != null and b.tracks.all(func(t): return t.id != &""), "every default track, with ids")
	eq(cmd.add_node("Panel").id, &"panel_2", "a second one")
	ur.undo()
	eq(seq.bindings, [b], "undo")
	var p := make_player(seq)
	p.seek(1.0)
	var n: Node = p.context().targets[b.id]
	ok(n is ColorRect and n.color.is_equal_approx(Color(1, 0, 0, 0.5)), "spawned and keyed")
	p.abort()
	ok(not is_instance_valid(n) or n.is_queued_for_deletion(), "freed at the end")
	ur.undo()
	eq(seq.bindings.size(), 0, "one undo step")
	eq(cmd.add_node("Nope"), null, "an unknown type adds nothing")


func test_in_an_empty_and_builder() -> void:
	var bl := CineBuilder.new(2.0, 30)
	var made := bl.spawn_node("panel", "Panel")
	var seq := bl.build()
	eq([made.spawn_type, made.tracks.size()], ["Panel", 0], "builder")
	var cmd := Commands.new(ur, seq)
	var e := cmd.add_empty(&"Control")
	var b := cmd.add_node("Panel", e)
	eq(e.children, [b], "made in the Empty")
	ok(cmd.can_move_to_empty(made, e), "or dragged into it")
	var p := make_player(seq)
	p.seek(0.5)
	eq(p.context().targets[b.id].get_parent(), p.context().targets[e.id], "spawned under it")
	p.abort()


func test_saved_without_the_type() -> void:
	var seq := CineBuilder.new(2.0, 30).build()
	Commands.new(ur, seq).add_node("Panel")
	var path := "user://test_node_types.tres"
	eq(ResourceSaver.save(seq, path), OK, "saved")
	ok(not FileAccess.get_file_as_string(path).contains("panel_type.gd"), "no project script in the file")
	CineRegistry.unregister_node("Panel")
	var l := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CineSequence
	eq([l.bindings[0].spawn_type, l.bindings[0].tracks.size()], ["Panel", 2], "the data is kept")
	var p := make_player(l)
	p.seek(0.5)
	eq(p.context().targets.get(&"panel"), null, "nothing spawned")
	p.abort()
	eq(Validator.check(l).filter(func(m): return str(m.text).contains("'Panel'")).size(), 1, "the validator says so")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
