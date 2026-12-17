extends SceneTree
## Golden regression check through real frames (docs/TOOLS.md 4.1):
##   godot --headless --path . -s res://tests/run_golden.gd [-- --update]
##
## 1. Runs the test scene twice with --fixed-fps 30 and the Take Recorder (separate processes).
## 2. The two recordings must be identical (determinism, diff --exact).
## 3. The recording must match tests/golden/standard.golden.json within the default tolerances.
##    --update writes the recording there instead (after a deliberate change of the result).
## Exit code 0 on success, 1 on failure.

const Diff := preload("res://addons/cine_tools/golden/diff.gd")
const Recording := preload("res://addons/cine_tools/recorder/recording.gd")
const GOLDEN := "res://tests/golden/standard.golden.json"
const NAME := "standard"
const OUT := "user://golden_run"


func _initialize() -> void:
	var update := OS.get_cmdline_user_args().has("--update")
	var runs: Array = []
	for i in 2:
		var out_dir := "%s/%d" % [OUT, i + 1]
		var path := "%s/%s.golden.json" % [out_dir, NAME]
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--fixed-fps", "30",
				"--", "--mode=play", "--quit", "--cine-record=" + NAME, "--cine-out=" + out_dir]
		var output: Array = []
		var code := OS.execute(OS.get_executable_path(), args, output, true)
		var rec := Recording.load_json(path)
		if rec == null:
			printerr("run %d failed (exit %d):\n%s" % [i + 1, code, "\n".join(output)])
			quit(1)
			return
		print("run %d: %d frames, %d events" % [i + 1, rec.frames, rec.events.size()])
		runs.append(rec)

	print("determinism (run 1 vs run 2, exact):")
	var same := Diff.compare(runs[0], runs[1], Diff.exact_opts())
	print(Diff.format_report(same, false))

	if update:
		DirAccess.make_dir_recursive_absolute(GOLDEN.get_base_dir())
		var err: Error = runs[0].save_json(GOLDEN)
		print("golden written: %s (%s)" % [GOLDEN, error_string(err)])
		quit(0 if same.ok and err == OK else 1)
		return

	var golden := Recording.load_json(GOLDEN)
	if golden == null:
		printerr("no golden at %s: run with -- --update" % GOLDEN)
		quit(1)
		return
	print("golden vs run 1:")
	var vs := Diff.compare(golden, runs[0])
	print(Diff.format_report(vs, false))
	quit(0 if same.ok and vs.ok else 1)
