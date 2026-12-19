extends "res://tests/test_base.gd"
## Stage 8 live link (TOOLS 5): the game side's message handling (CineLive) and the editor's live
## copy of a sequence (subsequences copied in). The debugger connection itself is a GUI check.

const LiveEditor := preload("res://addons/cine_sequencer/editor/live_editor.gd")


func after_each() -> void:
	CineLive._players.clear()
	super.after_each()


func _seq(x_end: float) -> CineSequence:
	var b := CineBuilder.new(2.0, 30)
	var box := b.possess("box", {path = "LiveBox"})
	b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(x_end, 0, 0), "linear")
	return b.build()


func test_reload_seek_and_state() -> void:
	var seq := _seq(2.0)
	seq.take_over_path("res://live_test/cut.tres")
	var box := add_node(Node3D.new(), "LiveBox") as Node3D
	var p := make_player(seq)
	CineLive._players.append(p)
	p.play()
	p.advance(0.5)
	eq(CineLive.path_of(p), "res://live_test/cut.tres", "path")
	# The editor's edit: the box goes to 4 instead of 2.
	# (Not take_over_path: that would take the file's path away from the playing sequence.)
	var edited := _seq(4.0)
	var file := LiveEditor.save_live_copy(edited)
	ok(file.begins_with("user://cine_live/"), "saved copy " + file)
	ok(CineLive._capture("reload", ["res://live_test/cut.tres", file]), "reload handled")
	near(p.time, 0.5, 1e-6, "same time after the reload")
	near(box.position.x, 1.0, 1e-4, "the edited sequence shows")
	eq(CineLive.path_of(p), "res://live_test/cut.tres", "still known by its file")
	ok(CineLive._capture("seek", ["res://live_test/cut.tres", 1.5]), "seek handled")
	ok(p.is_paused(), "paused by the seek")
	near(box.position.x, 3.0, 1e-4, "at the sought time")
	CineLive._capture("play", ["res://live_test/cut.tres"])
	ok(not p.is_paused(), "play resumes")
	CineLive._capture("seek", ["res://other.tres", 0.0])
	near(p.time, 1.5, 1e-6, "another path is left alone")
	var st := CineLive.state_of(p)
	eq(st[0], "res://live_test/cut.tres", "state path")
	near(float(st[1]), 1.5, 1e-6, "state time")
	eq(st[5], [], "every binding found")
	ok(not CineLive._capture("nope", []), "unknown message")
	p.abort()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


func test_live_copy_takes_subsequences_in() -> void:
	var child := _seq(1.0)
	child.take_over_path("res://live_test/child.tres")
	var pb := CineBuilder.new(3.0, 30)
	var s := pb.sub(0.0, 2.0, child)
	var root := pb.build()
	root.take_over_path("res://live_test/root.tres")
	var c := LiveEditor.live_copy(root)
	var cc := CineSubTrack.sequence_of(c.master_tracks[0].sections[0])
	ok(cc != child and cc != null, "the child is copied")
	eq(cc.resource_path, "", "embedded, not a file reference")
	eq(CineSubTrack.sequence_of(s), child, "the edited sequence is untouched")
	var file := LiveEditor.save_live_copy(root)
	var text := FileAccess.get_file_as_string(file)
	ok(not text.contains("live_test/child.tres"), "the file does not point at the child's file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
