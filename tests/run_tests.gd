extends SceneTree
## Headless unit test runner.
##   godot --headless --path . -s res://tests/run_tests.gd [-- <name filter>]
## Exit code 0 when every check passes, 1 otherwise.
## Errors logged while a test runs are checked too: a script error (null call, bad index...)
## fails the test, and so does a push_error the test did not declare with expect_error().

const DIR := "res://tests/unit/"


## Collects the errors logged while a test runs. Called from any thread, hence the mutex.
class ErrorLog extends Logger:
	var _mutex := Mutex.new()
	var _errors: Array[Dictionary] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var where := "%s:%d" % [file.get_file(), line]
		for bt in script_backtraces:
			if bt != null and bt.get_frame_count() > 0:
				where = "%s:%d" % [bt.get_frame_file(0).get_file(), bt.get_frame_line(0)]
				break
		_mutex.lock()
		_errors.append({type = error_type, text = rationale if rationale != "" else code, where = where})
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	## The errors logged since the last call.
	func take() -> Array[Dictionary]:
		_mutex.lock()
		var out := _errors
		_errors = []
		_mutex.unlock()
		return out


var _log := ErrorLog.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.add_logger(_log)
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
		if script == null or not script.can_instantiate():
			# A parse error: the file's tests would be skipped without a word.
			if filter == "" or f.contains(filter):
				total += 1
				failed += 1
				print("  FAIL %s: does not load (parse error?)" % f)
			continue
		for m in script.get_script_method_list():
			var mname: String = m.name
			if not mname.begins_with("test_"):
				continue
			if filter != "" and not (f + ":" + mname).contains(filter):
				continue
			var t: RefCounted = script.new()
			t.tree = self
			_log.take()
			t.before_each()
			# Await: a test that awaits frames must finish before its checks are read
			# (and before it is freed, which leaks on 4.5).
			await t.call(mname)
			t.after_each()
			await process_frame
			_check_errors(t, _log.take())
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
	OS.remove_logger(_log)
	quit(1 if failed > 0 else 0)


## Matches the logged errors against the test's expect_error() list: a script error always
## fails, a push_error must match an expected part, an expected part must be seen as often as declared.
func _check_errors(t: RefCounted, errors: Array[Dictionary]) -> void:
	var expected: Array = t.expected_errors
	for x in expected:
		x.seen = 0
	for e in errors:
		if e.type == Logger.ERROR_TYPE_SCRIPT:
			t.failures.append("script error at %s: %s" % [e.where, e.text])
			continue
		var matched := false
		for x in expected:
			if String(e.text).contains(x.part):
				x.seen += 1
				matched = true
				break
		if not matched:
			t.failures.append("unexpected error at %s: %s" % [e.where, e.text])
	for x in expected:
		t.checks += 1
		if x.seen != x.count:
			t.failures.append("expected the error '%s' %d time(s), got %d" % [x.part, x.count, x.seen])
