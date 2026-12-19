extends "res://tests/test_base.gd"
## editor/updater.gd without the network: version comparison and installing a release zip into a
## scratch folder (files written, stale files deleted, a zip without plugin.cfg refused).

const Updater := preload("res://addons/cine_sequencer/editor/updater.gd")
const TMP := "user://test_updater/"


func test_compare_versions() -> void:
	eq(Updater.compare_versions("0.1.0", "0.1.0"), 0, "same")
	eq(Updater.compare_versions("v0.2.0", "0.1.9"), 1, "v prefix, minor beats patch")
	eq(Updater.compare_versions("0.1.10", "0.1.9"), 1, "numeric, not text")
	eq(Updater.compare_versions("1.0", "1.0.0"), 0, "missing part is 0")
	eq(Updater.compare_versions("0.2.0-beta", "0.2.0"), 0, "suffix ignored")
	eq(Updater.compare_versions("0.1.0", "0.2.0"), -1, "older")


func test_current_version_reads_plugin_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.load("res://addons/cine_sequencer/plugin.cfg")
	eq(Updater.current_version(), str(cfg.get_value("plugin", "version")), "plugin.cfg version")


func _zip(path: String, files: Dictionary) -> void:
	var z := ZIPPacker.new()
	z.open(path)
	for f in files:
		z.start_file(f)
		z.write_file(str(files[f]).to_utf8_buffer())
		z.close_file()
	z.close()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func test_extract_replaces_addon() -> void:
	var base := ProjectSettings.globalize_path(TMP)
	var root := base.path_join("addon")
	DirAccess.make_dir_recursive_absolute(root.path_join("old"))
	FileAccess.open(root.path_join("plugin.cfg"), FileAccess.WRITE).store_string("old cfg")
	FileAccess.open(root.path_join("old/stale.gd"), FileAccess.WRITE).store_string("stale")
	var zp := base.path_join("r.zip")
	_zip(zp, {
		"addons/cine_sequencer/plugin.cfg": "new cfg",
		"addons/cine_sequencer/runtime/a.gd": "a",
		"addons/other/x.gd": "not ours",
		"README.md": "outside",
	})
	eq(Updater.extract(zp, root), "", "no error")
	eq(_read(root.path_join("plugin.cfg")), "new cfg", "overwritten")
	eq(_read(root.path_join("runtime/a.gd")), "a", "new file in a new folder")
	ok(not FileAccess.file_exists(root.path_join("old/stale.gd")), "stale file deleted")
	ok(not FileAccess.file_exists(root.path_join("x.gd")), "other addon not extracted")
	ok(not FileAccess.file_exists(root.path_join("README.md")), "zip root not extracted")

	_zip(zp, {"addons/cine_sequencer/runtime/a.gd": "broken"})
	ok(Updater.extract(zp, root) != "", "zip without plugin.cfg refused")
	eq(_read(root.path_join("runtime/a.gd")), "a", "nothing changed")
	_remove_tree(base)


static func _remove_tree(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in d.get_directories():
		_remove_tree(dir.path_join(sub))
	DirAccess.remove_absolute(dir)
