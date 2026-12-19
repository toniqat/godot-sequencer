@tool
extends Node
## Update check and install from GitHub Releases. Editor only, no class_name.
## On editor start it asks the GitHub API for the latest release, silently: no message on network
## errors, no request when the project setting `cine_sequencer/update_check` is false (the
## development project turns it off). When the release is newer than plugin.cfg's version it emits
## `update_available`; the toolbar then shows its Update button. install() downloads the release
## asset `cine_sequencer-<version>.zip` (made by .github/workflows/release.yml), replaces
## res://addons/cine_sequencer/ with its `addons/cine_sequencer/` entries (files no longer in the
## release are deleted) and restarts the editor so every script loads fresh.

signal update_available(version: String, notes: String)
## Install progress or failure, for the toolbar status line.
signal message(text: String)

const REPO := "toniqat/godot-sequencer"
const API_LATEST := "https://api.github.com/repos/" + REPO + "/releases/latest"
const ADDON_DIR := "res://addons/cine_sequencer/"
const ZIP_PREFIX := "addons/cine_sequencer/"
const CHECK_SETTING := "cine_sequencer/update_check"
const TMP_ZIP := "user://cine_sequencer_update.zip"
## Seconds after editor start before the check, so it never slows the start.
const START_DELAY := 5.0

var latest_version := ""
var _asset_url := ""
var _busy := false


func _ready() -> void:
	if not ProjectSettings.has_setting(CHECK_SETTING):
		ProjectSettings.set_setting(CHECK_SETTING, true)
	ProjectSettings.set_initial_value(CHECK_SETTING, true)
	ProjectSettings.add_property_info({"name": CHECK_SETTING, "type": TYPE_BOOL})
	if not bool(ProjectSettings.get_setting(CHECK_SETTING, true)):
		return
	get_tree().create_timer(START_DELAY).timeout.connect(check)


static func current_version() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(ADDON_DIR + "plugin.cfg") != OK:
		return "0.0.0"
	return str(cfg.get_value("plugin", "version", "0.0.0"))


## -1, 0 or 1 like a <=> b. "v" prefix and a "-suffix" are ignored, missing parts count as 0.
static func compare_versions(a: String, b: String) -> int:
	var pa := a.trim_prefix("v").get_slice("-", 0).split(".")
	var pb := b.trim_prefix("v").get_slice("-", 0).split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


## Silent check: failures only print with --verbose.
func check() -> void:
	if _busy:
		return
	_busy = true
	var res := await _request(API_LATEST, "")
	_busy = false
	if res.is_empty():
		return
	var data: Variant = JSON.parse_string(res.body.get_string_from_utf8())
	if not data is Dictionary:
		print_verbose("[Sequencer] update check: bad response")
		return
	var tag := str(data.get("tag_name", ""))
	var url := ""
	for asset in data.get("assets", []):
		var n := str(asset.get("name", ""))
		if n.begins_with("cine_sequencer") and n.ends_with(".zip"):
			url = str(asset.get("browser_download_url", ""))
			break
	if tag == "" or url == "" or compare_versions(tag, current_version()) <= 0:
		return
	latest_version = tag.trim_prefix("v")
	_asset_url = url
	update_available.emit(latest_version, str(data.get("body", "")))


func install() -> void:
	if _busy or _asset_url == "":
		return
	_busy = true
	message.emit("Downloading Cine Sequencer %s..." % latest_version)
	var res := await _request(_asset_url, TMP_ZIP)
	_busy = false
	if res.is_empty():
		message.emit("Update download failed")
		return
	var err := extract(ProjectSettings.globalize_path(TMP_ZIP), ProjectSettings.globalize_path(ADDON_DIR))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_ZIP))
	if err != "":
		message.emit("Update failed: " + err)
		return
	print("[Sequencer] updated to ", latest_version, ", restarting the editor")
	# Restart instead of reloading in place: the running plugin's scripts were just replaced.
	EditorInterface.restart_editor(true)


## Writes the zip's addon files over root (an absolute folder) and deletes files of root the zip
## no longer has. Nothing is changed when the zip has no plugin.cfg. "" on success, else the error.
static func extract(zip_path: String, root: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "cannot open the zip"
	var files := {}
	for f in zip.get_files():
		if f.begins_with(ZIP_PREFIX) and not f.ends_with("/"):
			files[f.trim_prefix(ZIP_PREFIX)] = true
	if not files.has("plugin.cfg"):
		zip.close()
		return "no " + ZIP_PREFIX + "plugin.cfg in the zip"
	for rel in files:
		var path := root.path_join(rel)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var fa := FileAccess.open(path, FileAccess.WRITE)
		if fa == null:
			zip.close()
			return "cannot write " + rel
		fa.store_buffer(zip.read_file(ZIP_PREFIX + rel))
		fa.close()
	zip.close()
	for rel in _list_files(root, ""):
		if not files.has(rel):
			DirAccess.remove_absolute(root.path_join(rel))
	return ""


static func _list_files(root: String, sub: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(root.path_join(sub))
	if d == null:
		return out
	for f in d.get_files():
		out.append(sub.path_join(f) if sub != "" else f)
	for dir in d.get_directories():
		out.append_array(_list_files(root, sub.path_join(dir) if sub != "" else dir))
	return out


## GET with an HTTPRequest child. Returns {code, body} or {} on failure. download_file: write the
## body there instead.
func _request(url: String, download_file: String) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 30.0
	if download_file != "":
		req.download_file = download_file
	add_child(req)
	var headers := PackedStringArray(["User-Agent: cine-sequencer-updater",
			"Accept: application/vnd.github+json"])
	if req.request(url, headers) != OK:
		req.queue_free()
		return {}
	var r: Array = await req.request_completed
	req.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		print_verbose("[Sequencer] request failed: ", url, " result ", r[0], " code ", r[1])
		return {}
	return {"code": r[1], "body": r[3]}
