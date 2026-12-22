extends "res://tests/test_base.gd"
## Stage 8 copies: duplicate / copy / paste tracks, duplicate bindings, a sequence saved as a copy.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


func _seq() -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var box := b.possess("box", {path = "Box"})
	b.property(box, "position:x").key(0.0, 0.0).key(2.0, 4.0)
	var kid := CineBinding.make(&"lamp", CineBinding.Kind.POSSESS)
	kid.name = "Lamp"
	box.children.append(kid)
	b.visibility(kid).key(1.0, false)
	b.event(1.0, &"hello")
	var seq := b.build()
	seq.ensure_ids()
	seq.labels = {&"box": Color.RED, box.tracks[0].id: Color.BLUE}
	var fo := CineFolder.make("Actors")
	fo.items.append(box)
	seq.folders = [fo]
	return seq


func _ch(tr: CineTrack) -> CineChannel:
	var sec: CineSection = tr.sections[0]
	return sec.channels.values()[0]


func test_duplicate_track_is_independent() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var box: CineBinding = seq.bindings[0]
	var tr: CineTrack = box.tracks[0]
	var n: CineTrack = cmd.duplicate_track(tr)
	eq(box.tracks.size(), 2, "added to the same binding")
	eq(box.tracks[1], n, "next to the original")
	ok(n.id != &"" and n.id != tr.id, "own id")
	eq(String(n.get("property")), "position:x", "same property")
	eq(seq.labels.get(n.id), Color.BLUE, "label copied")
	ok(n.sections[0] != tr.sections[0], "own section")
	_ch(n).values[1] = 9.0
	near(_ch(n).sample(2.0), 9.0, 1e-6, "the copy changed")
	near(_ch(tr).sample(2.0), 4.0, 1e-6, "the original curve is untouched")
	ur.undo()
	eq(box.tracks.size(), 1, "one undo step")


func test_copy_paste_tracks() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var box: CineBinding = seq.bindings[0]
	var lamp: CineBinding = box.children[0]
	var ev: CineTrack = seq.master_tracks[0]
	var clip := [Commands.copy_track(box.tracks[0]), Commands.copy_track(ev)]
	var made: Array = cmd.paste_tracks(clip, lamp)
	eq(made.size(), 2, "a property and an event track fit on a binding")
	eq(lamp.tracks.size(), 3, "pasted")
	var made2: Array = cmd.paste_tracks(clip, lamp)
	ok(made2[0] != made[0], "a second paste makes new copies")
	var ids := {}
	for b in seq.all_bindings():
		for t in b.tracks:
			ids[t.id] = true
	for t in seq.master_tracks:
		ids[t.id] = true
	eq(ids.size(), 7, "every track id unique")
	var cut := CineRegistry.create_track("Camera Cut")
	eq(cmd.paste_tracks([cut], lamp).size(), 0, "a master only track does not go on a binding")
	eq(cmd.paste_tracks([cut], null).size(), 1, "it goes on the master")
	eq(cmd.paste_tracks([Commands.copy_track(box.tracks[0])], null).size(), 0, "a node track does not go on the master")


func test_duplicate_binding() -> void:
	var seq := _seq()
	var cmd = Commands.new(ur, seq)
	var box: CineBinding = seq.bindings[0]
	var n: CineBinding = cmd.duplicate_binding(box)
	eq(seq.bindings.size(), 2, "added next to it")
	eq(seq.bindings[1], n, "right after")
	eq(n.id, &"box_2", "new id")
	eq(n.name, "%s copy" % box.name, "name")
	eq(n.children.size(), 1, "child copied")
	eq(n.children[0].id, &"lamp_2", "child id")
	ok(n.tracks[0].id != box.tracks[0].id, "track ids are new")
	eq(seq.labels.get(&"box_2"), Color.RED, "binding label copied")
	eq(seq.labels.get(n.tracks[0].id), Color.BLUE, "track label copied")
	eq(cmd.folder_of(n), seq.folders[0], "same folder")
	eq(n.lookup, box.lookup, "same node lookup")
	n.lookup["path"] = "Other"
	eq(str(box.lookup.path), "Box", "own lookup")
	var n3: CineBinding = cmd.duplicate_binding(box)
	eq(n3.id, &"box_3", "next free id")
	ur.undo()
	ur.undo()
	eq(seq.bindings.size(), 1, "undo")
	eq(seq.folders[0].items.size(), 1, "folder back")


func test_saved_copy_is_its_own_file() -> void:
	var seq := _seq()
	var a := "user://test_copy_a.tres"
	var c := "user://test_copy_b.tres"
	eq(ResourceSaver.save(seq, a), OK, "save")
	var loaded := ResourceLoader.load(a, "", ResourceLoader.CACHE_MODE_REPLACE) as CineSequence
	eq(ResourceSaver.save(loaded, c), OK, "save a copy")
	eq(loaded.resource_path, a, "the original keeps its path")
	var copy := ResourceLoader.load(c, "", ResourceLoader.CACHE_MODE_REPLACE) as CineSequence
	ok(copy != null and copy != loaded, "loads as another sequence")
	var t1: CineTrack = copy.bindings[0].tracks[0]
	ok(t1 != loaded.bindings[0].tracks[0], "own tracks")
	ok(t1.resource_path.begins_with(c) or t1.resource_path == "", "its tracks live in the copy's file")
	_ch(t1).values[1] = 9.0
	near(_ch(t1).sample(2.0), 9.0, 1e-6, "the copy changed")
	near(_ch(loaded.bindings[0].tracks[0]).sample(2.0), 4.0, 1e-6, "the original is untouched")
	DirAccess.remove_absolute(a)
	DirAccess.remove_absolute(c)
