extends SceneTree
## Golden regression checks through real frames (docs/TOOLS.md 4.1, 4.5):
##   godot --headless --path . -s res://tests/run_golden.gd [-- --case=<name>] [--update]
##
## Cases:
##   standard  the test scene (standard sequence) against tests/golden/standard.golden.json
##   pickup    demo cutscene A, sequence version, against demo/golden/pickup.golden.json: the
##             recording of the code version (demo/cutscenes/pickup_code.gd), compared with
##             --align markers (the walk is a gate)
##   camera    demo cutscene C (shots, camera rigs, the orbit shot's own Time track) against
##             demo/golden/camera.golden.json, a recording of itself
##
## For each case:
## 1. Runs the scene twice with --fixed-fps 30 and the Take Recorder (separate processes).
## 2. The two recordings must be identical (determinism, diff --exact).
## 3. The recording must match the golden within the default tolerances.
##    --update writes the golden instead, from the case's reference run (for pickup: the code
##    version), after a deliberate change of the result.
## Exit code 0 when every case passes, 1 otherwise.

const Diff := preload("res://addons/cine_tools/golden/diff.gd")
const Recording := preload("res://addons/cine_tools/recorder/recording.gd")
const OUT := "user://golden_run"

const CASES := {
	"standard": {
		"scene": "", "args": ["--mode=play", "--quit"], "record": "standard",
		"golden": "res://tests/golden/standard.golden.json", "align": "",
	},
	"pickup": {
		"scene": "res://demo/world/demo_world.tscn", "args": ["--cutscene=pickup", "--quit"], "record": "pickup",
		"golden": "res://demo/golden/pickup.golden.json", "align": "markers",
		"reference_args": ["--cutscene=pickup_code", "--quit"], "reference_record": "pickup_code",
	},
	"camera": {
		"scene": "res://demo/world/demo_world.tscn", "args": ["--cutscene=camera", "--quit"], "record": "camera",
		"golden": "res://demo/golden/camera.golden.json", "align": "",
	},
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var update := args.has("--update")
	var only := ""
	for a in args:
		if a.begins_with("--case="):
			only = a.substr(7)
	var ok := true
	for case_name in CASES:
		if only != "" and case_name != only:
			continue
		print("== %s" % case_name)
		if not _run_case(case_name, CASES[case_name], update):
			ok = false
	print("golden: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


## Runs the scene once with the recorder. Returns the recording or null.
func _record(c: Dictionary, user_args: Array, record_name: String, out_dir: String) -> RefCounted:
	var path := "%s/%s.golden.json" % [out_dir, record_name]
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--fixed-fps", "30"]
	if c.scene != "":
		args.append(c.scene)
	args.append("--")
	args.append_array(user_args)
	args.append_array(["--cine-record=" + record_name, "--cine-out=" + out_dir])
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	var rec := Recording.load_json(path)
	if rec == null:
		printerr("run failed (exit %d):\n%s" % [code, "\n".join(output)])
	return rec


func _run_case(case_name: String, c: Dictionary, update: bool) -> bool:
	var runs: Array = []
	for i in 2:
		var rec := _record(c, c.args, c.record, "%s/%s/%d" % [OUT, case_name, i + 1])
		if rec == null:
			return false
		print("run %d: %d frames, %d events" % [i + 1, rec.frames, rec.events.size()])
		runs.append(rec)

	print("determinism (run 1 vs run 2, exact):")
	var same := Diff.compare(runs[0], runs[1], Diff.exact_opts())
	print(Diff.format_report(same, false))

	if update:
		var ref: RefCounted = runs[0]
		if c.has("reference_args"):
			ref = _record(c, c.reference_args, c.reference_record, "%s/%s/reference" % [OUT, case_name])
			if ref == null:
				return false
		DirAccess.make_dir_recursive_absolute(str(c.golden).get_base_dir())
		var err: Error = ref.save_json(c.golden)
		print("golden written: %s (%s)" % [c.golden, error_string(err)])
		if err != OK or not same.ok:
			return false

	var golden := Recording.load_json(c.golden)
	if golden == null:
		printerr("no golden at %s: run with -- --update" % c.golden)
		return false
	print("golden vs run 1%s:" % (" (align %s)" % c.align if c.align != "" else ""))
	var vs := Diff.compare(golden, runs[0], {"align": c.align})
	print(Diff.format_report(vs, false))
	return same.ok and vs.ok
