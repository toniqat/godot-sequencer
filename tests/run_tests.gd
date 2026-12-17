extends SceneTree
## Headless unit test runner.
##   godot --headless --path . -s res://tests/run_tests.gd [-- <name filter>]
## Exit code 0 when every check passes, 1 otherwise.

const DIR := "res://tests/unit/"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var files: Array = []
	for f in DirAccess.get_files_at(DIR):
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()
	var total := 0
	var failed := 0
	var checks := 0
	for f in files:
		var script: GDScript = load(DIR + f)
		for m in script.get_script_method_list():
			var mname: String = m.name
			if not mname.begins_with("test_"):
				continue
			if filter != "" and not (f + ":" + mname).contains(filter):
				continue
			var t: RefCounted = script.new()
			t.tree = self
			t.before_each()
			t.call(mname)
			t.after_each()
			await process_frame
			total += 1
			checks += t.checks
			if t.failures.is_empty():
				print("  ok   %s:%s (%d)" % [f, mname, t.checks])
			else:
				failed += 1
				print("  FAIL %s:%s" % [f, mname])
				for msg in t.failures:
					print("         " + msg)
	print("%d tests, %d checks, %d failed" % [total, checks, failed])
	CineRegistry.clear()
	quit(1 if failed > 0 else 0)
