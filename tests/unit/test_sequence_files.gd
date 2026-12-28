extends "res://tests/test_base.gd"
## editor/sequence_files.gd and the inspector header: a sequence file is told from other resources by
## its header (.tres, .res, compressed .res), target folder, summary, the header buttons, the Open list.

const SequenceFiles := preload("res://addons/cine_sequencer/editor/sequence_files.gd")
const SequenceInspector := preload("res://addons/cine_sequencer/editor/sequence_inspector.gd")
const SequencePicker := preload("res://addons/cine_sequencer/editor/sequence_picker.gd")
const TMP := "user://test_sequence_files/"


class FakePanel extends RefCounted:
	signal edited
	var cmd: Object = self
	var scene := ""
	var calls: Array = []

	func saved_scene_of(_seq: CineSequence) -> String:
		return scene

	func open_in_sequencer(seq: CineSequence) -> void:
		calls.append(["open", seq])

	func open_with_scene(seq: CineSequence) -> void:
		calls.append(["scene", seq])


func _save(res: Resource, file: String, flags := 0) -> String:
	DirAccess.make_dir_recursive_absolute(TMP)
	var path := TMP + file
	eq(ResourceSaver.save(res, path, flags), OK, "saved " + file)
	return path


func test_is_sequence_file() -> void:
	var seq := CineSequence.new()
	seq.bindings = [CineBinding.new()]
	var other := CineBinding.new()   # a script class too
	var paths := {
		_save(seq, "a.tres"): true,
		_save(seq, "a.res"): true,
		_save(seq, "packed.res", ResourceSaver.FLAG_COMPRESS): true,
		_save(seq, "big.res", ResourceSaver.FLAG_SAVE_BIG_ENDIAN): true,
		_save(other, "b.tres"): false,
		_save(other, "b.res"): false,
		_save(Gradient.new(), "c.tres"): false,
		_save(Gradient.new(), "c.res"): false,
	}
	var empty := TMP + "empty.res"
	FileAccess.open(empty, FileAccess.WRITE).close()
	paths[empty] = false
	var cut := TMP + "cut.res"
	var f := FileAccess.open(cut, FileAccess.WRITE)
	f.store_string("RSRC")
	f.close()
	paths[cut] = false
	paths[TMP + "missing.tres"] = false
	paths["res://tests/scenes/demo.tscn"] = false
	paths["res://tests/sequences/standard.tres"] = true
	for p in paths:
		eq(SequenceFiles.is_sequence_file(p), paths[p], p)
	for p: String in paths:
		if p.begins_with(TMP) and FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	DirAccess.remove_absolute(TMP)


func test_folder_of() -> void:
	eq(SequenceFiles.folder_of([]), "res://", "nothing selected")
	eq(SequenceFiles.folder_of(["res://tests/"]), "res://tests/", "folder")
	eq(SequenceFiles.folder_of(["res://tests"]), "res://tests", "folder without the slash")
	eq(SequenceFiles.folder_of(["res://tests/test_base.gd"]), "res://tests", "file")


func test_header() -> void:
	var seq := CineSequence.new()
	var panel := FakePanel.new()
	var h := SequenceInspector.Header.new(panel, seq)
	eq(h.info.text, "5.00 s, 30 fps, 0 bindings, 0 tracks", "summary")
	ok(h.scene_btn.disabled, "no scene: nothing to open with")
	h._ready()
	seq.length = 2.0
	var b := CineBinding.new()
	b.tracks = [CineTrack.new()]
	seq.bindings = [b]
	panel.scene = "res://tests/scenes/demo.tscn"
	panel.edited.emit()
	eq(h.info.text, "2.00 s, 30 fps, 1 binding, 1 track", "follows an edit")
	eq(h.scene_label.text, "Scene: demo.tscn", "scene")
	ok(not h.scene_btn.disabled, "scene button on")
	h.open_btn.pressed.emit()
	h.scene_btn.pressed.emit()
	eq(panel.calls, [["open", seq], ["scene", seq]], "buttons")
	h.free()
	panel.edited.emit()   # a freed header is not called
	panel.cmd = null


func test_picker() -> void:
	var paths: Array[String] = ["res://b/shot10.tres", "res://a/shot2.res", "res://a/intro.tres"]
	var order := SequencePicker.ordered(paths, ["res://gone.tres", "res://b/shot10.tres"])
	eq(order, ["res://b/shot10.tres", "res://a/intro.tres", "res://a/shot2.res"] as Array[String], "recent, then by name")
	ok(SequencePicker.matches("res://a/Shot2.res", "shot a/"), "every word, any case")
	ok(not SequencePicker.matches("res://a/Shot2.res", "shot b/"), "a word missing")
	var d := SequencePicker.new()
	var got: Array = []
	d.picked.connect(func(p): got.append(p))
	d.show_paths(order)
	eq(d.list.item_count, 3, "all listed")
	var down := InputEventKey.new()
	down.keycode = KEY_DOWN
	down.pressed = true
	d._on_filter_input(down)
	d.confirmed.emit()
	eq(got, ["res://a/intro.tres"], "down, then open")
	d.filter.text = "shot2"
	d._on_filter_changed("shot2")
	d.confirmed.emit()
	eq(got[-1], "res://a/shot2.res", "filtered")
	d.filter.text = "nothing"
	d._on_filter_changed("nothing")
	ok(d.get_ok_button().disabled, "no match: nothing to open")
	d.confirmed.emit()
	eq(got.size(), 2, "no match opens nothing")
	d.free()
