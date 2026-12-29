extends "res://tests/test_base.gd"
## The editor side of the animation tracks and bone sockets (RUNTIME 3.9 to 3.11): new tracks, clips that are
## dragged over each other, the lists in the inspector, the checks with the scene's nodes.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const KeyInspector := preload("res://addons/cine_sequencer/editor/key_inspector.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")
const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")
const Rows := preload("res://addons/cine_sequencer/editor/rows.gd")

var seq: CineSequence
var bind: CineBinding
var ur: UndoRedo
var cmd: Commands


func before_each() -> void:
	var b := CineBuilder.new(6.0, 30)
	bind = b.possess("hero", {path = "Hero"})
	seq = b.build()
	ur = UndoRedo.new()
	cmd = Commands.new(ur, seq)


func after_each() -> void:
	cmd = null
	ur.free()
	super()


func _clips() -> Array:
	var tr := cmd.add_track(bind, "Animation Player")
	ok(tr.blend, "a new track mixes")
	ok(Rows.is_laned(tr), "clips on sub tracks")
	return [cmd.add_section(tr, 0.0), cmd.add_section(tr, 2.0)]


func test_dragging_a_clip_over_another_fades_it() -> void:
	var c := _clips()
	cmd.begin("Move sections")
	cmd.move_sections_live([c[1]], -0.3)
	near(c[1].ease_in, 0.3, 1e-9, "as long as the overlap")
	cmd.move_sections_live([c[1]], -0.8)
	near(c[1].ease_in, 0.8, 1e-9, "follows the drag")
	cmd.commit()
	near(c[0].ease_in, 0.0, 1e-9, "the lower one keeps its own")
	cmd.begin("Move sections")
	cmd.move_sections_live([c[0]], 0.3)
	cmd.commit()
	near(c[1].ease_in, 1.1, 1e-9, "also when the other one moves")
	ur.undo()
	near(c[1].ease_in, 0.8, 1e-9, "one undo step")
	cmd.begin("Move sections")
	cmd.move_sections_live([c[1]], 0.8)
	cmd.commit()
	near(c[1].ease_in, 0.0, 1e-9, "apart again: no fade")


func test_resizing_and_other_cases() -> void:
	var c := _clips()
	cmd.begin("Resize section")
	cmd.resize_section_live(c[0], 1, 2.5)
	cmd.commit()
	near(c[1].ease_in, 0.5, 1e-9, "the earlier one made longer")
	cmd.set_props(c[1], {"ease_in": 0.2}, "Edit section")
	cmd.begin("Move sections")
	cmd.move_sections_live(c, 1.0)
	cmd.commit()
	near(c[1].ease_in, 0.2, 1e-9, "a fade set by hand stays while the overlap does not change")
	cmd.begin("Move sections")
	cmd.move_sections_live([c[1]], 0.0, 1)
	cmd.commit()
	near(c[1].ease_in, 0.0, 1e-9, "on another sub track: not on the same one any more")
	var tr := cmd.track_of_section(c[0]) as CineAnimPlayerTrack
	tr.blend = false
	cmd.begin("Move sections")
	cmd.move_sections_live([c[1]], -0.5, -1)
	cmd.commit()
	near(c[1].ease_in, 0.0, 1e-9, "a track that does not mix is left alone")


func test_new_tree_track_has_a_section() -> void:
	var tr := cmd.add_track(bind, "Animation Tree")
	eq(tr.sections.size(), 1, "over the whole sequence")
	near(tr.sections[0].end, 6.0, 1e-9, "its end")
	near(tr.sections[0].params.preroll_max, 10.0, 1e-9, "with the defaults")
	cmd.add_item(tr, 1.0, {"travel": "run"})
	eq(tr.sections[0].items.size(), 1, "a command key goes into it")


func _hint(ins, prop: String) -> String:
	for p in ins._get_property_list():
		if p.name == prop:
			return p.hint_string
	return "(missing)"


func test_inspector_lists() -> void:
	var hero := add_node(Node3D.new(), "Hero")
	var sk := Skeleton3D.new()
	sk.add_bone("root")
	sk.add_bone("hand")
	hero.add_child(sk)
	var ap := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	lib.add_animation(&"walk", Animation.new())
	ap.add_animation_library(&"", lib)
	hero.add_child(ap)
	var sm := AnimationNodeStateMachine.new()
	sm.add_node("run", AnimationNodeAnimation.new())
	var tree_node := AnimationTree.new()
	tree_node.tree_root = sm
	hero.add_child(tree_node)
	var ins := KeyInspector.new()
	ins.node_of = func(id): return hero if id == &"hero" else null
	var sel := Selection.new()
	var at := cmd.add_track(bind, "Attach")
	var s := cmd.add_section(at, 0.0)
	sel.sections.assign([s])
	ins.setup(cmd, sel)
	eq(_hint(ins, "params/bone"), "", "no parent yet")
	s.params["parent"] = &"hero"
	eq(_hint(ins, "params/bone"), "root,hand", "the parent's bones")
	sel.sections.assign([cmd.add_section(cmd.add_track(bind, "Animation Player"), 0.0)])
	ins.setup(cmd, sel)
	eq(_hint(ins, "params/animation"), "walk", "the player's animations")
	var tt := cmd.add_track(bind, "Animation Tree")
	sel.sections.assign([tt.sections[0]])
	ins.setup(cmd, sel)
	eq(_hint(ins, "params/start_state"), "run", "the tree's states")
	ins.release()
	eq(ins.node_of.is_valid(), false, "lets go of the panel")


func test_checks_with_the_scene() -> void:
	var hero := add_node(Node3D.new(), "Hero")
	hero.add_child(Skeleton3D.new())
	var at := cmd.add_track(bind, "Attach")
	cmd.add_section(at, 0.0, 0, 2.0, {"parent": &"hero", "bone": "tail"})
	cmd.add_track(bind, "Animation Tree")
	var texts := Validator.check(seq, Callable(), {bind: hero}).map(func(m): return m.text)
	ok(texts.any(func(t): return t.contains("no bone 'tail'")), "the bone: %s" % [texts])
	ok(texts.any(func(t): return t.contains("No AnimationTree")), "the tree")
	texts = Validator.check(seq).map(func(m): return m.text)
	ok(not texts.any(func(t): return t.contains("tail")), "without a scene: not known")
