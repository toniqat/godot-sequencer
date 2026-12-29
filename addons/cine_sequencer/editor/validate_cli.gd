@tool
extends SceneTree
## Headless sequence check (DESIGN_EDITOR 12, stage 8):
##   godot --headless --path . -s res://addons/cine_sequencer/editor/validate_cli.gd -- [dir or file ...]
## Checks every CineSequence resource (.tres / .res) under the given folders (default res://), with
## the project's track registration (project setting cine_sequencer/register_script). A sequence
## with a preview_scene is checked against that scene's nodes. Prints one line per message and a
## summary; the exit code is 1 when there is an error. Editor only, no class_name.

const Validator := preload("res://addons/cine_sequencer/editor/validator.gd")


func _initialize() -> void:
	CineRegistry.load_project_registration()
	var targets := Array(OS.get_cmdline_user_args())
	if targets.is_empty():
		targets = ["res://"]
	var files: Array = []
	for t in targets:
		var p := str(t)
		if not p.begins_with("res://"):
			p = "res://" + p.trim_prefix("./")
		if p.get_extension() in ["tres", "res"]:
			files.append(p)
		else:
			_collect(p, files)
	var errors := 0
	var warnings := 0
	var checked := 0
	for f in files:
		var seq := ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_REUSE) as CineSequence
		if seq == null:
			continue
		checked += 1
		var resolve := Callable()
		var nodes := {}
		var others: Array = []
		var scene_root: Node = null
		if seq.preview_scene != "" and ResourceLoader.exists(seq.preview_scene):
			var ps := load(seq.preview_scene) as PackedScene
			if ps != null:
				scene_root = ps.instantiate()
				resolve = Validator.scene_resolver(seq, scene_root)
				nodes = Validator.scene_nodes(seq, scene_root)
				for sc in CineEvaluator.new(seq).scopes:
					others.append_array(Validator.scene_nodes(sc.seq, scene_root).values())
		var msgs := Validator.check(seq, resolve, nodes, others)
		if scene_root != null:
			scene_root.free()
		for line in Validator.format(msgs):
			print("%s: %s" % [f, line])
		errors += Validator.count(msgs, Validator.ERROR)
		warnings += Validator.count(msgs, Validator.WARNING)
	print("cine validate: %d sequences, %d errors, %d warnings" % [checked, errors, warnings])
	# Project callables in the registry's static variables crash at exit otherwise.
	CineRegistry.clear()
	quit(1 if errors > 0 else 0)


func _collect(dir: String, out: Array) -> void:
	if dir.begins_with("res://.godot") or dir.get_file().begins_with("."):
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension() in ["tres", "res"]:
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out)
