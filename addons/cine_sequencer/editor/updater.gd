@tool
extends Node
## Update check and install from GitHub Releases. Editor only, no class_name.
## On editor start it asks the GitHub API for the latest release, silently: no message on network
## errors, no request when the project setting `cine_sequencer/update_check` is false (the
## development project turns it off). The request is throttled together with the other toniqat
## plugins (see "Shared throttle"): the starts in between use the cached answer. When the release is
## newer than plugin.cfg's version it emits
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

# --- Shared throttle ---------------------------------------------------------------------------------
# One file in the editor data folder, shared by every project and every toniqat plugin. Keep these
# rules the same in each plugin's updater (godot-haptics: android/addon/Haptics/updater.gd).
#   [round] opened    unix time a plugin last found its check due
#   [<REPO>] checked  unix time of this plugin's last answered check
#   [<REPO>] ...      the answer, cached for the starts that skip the request
# A plugin asks GitHub when its own check is older than CHECK_INTERVAL, or when another plugin
# opened a round in this editor start (after this process started): the requests then go out
# together, and nothing is asked again for CHECK_INTERVAL.
const STATE_FILE := "toniqat_update_check.cfg"
const CHECK_INTERVAL := 6 * 3600

var latest_version := ""
var _asset_url := ""
var _busy := false
var _due := false


func _ready() -> void:
	if not ProjectSettings.has_setting(CHECK_SETTING):
		ProjectSettings.set_setting(CHECK_SETTING, true)
	ProjectSettings.set_initial_value(CHECK_SETTING, true)
	ProjectSettings.add_property_info({"name": CHECK_SETTING, "type": TYPE_BOOL})
	if not bool(ProjectSettings.get_setting(CHECK_SETTING, true)):
		return
	var now := int(Time.get_unix_time_from_system())
	var state := _load_state()
	_due = is_due(state, REPO, now)
	if _due:
		# Before the delay: plugins that are not due see the round whatever the load order.
		state.set_value("round", "opened", now)
		_save_state(state)
	get_tree().create_timer(START_DELAY).timeout.connect(check)


static func is_due(state: ConfigFile, id: String, now: int) -> bool:
	var age := now - int(state.get_value(id, "checked", 0))
	return age < 0 or age >= CHECK_INTERVAL


## True when a round was opened since this editor started (`started`: unix time, see _started()).
static func round_open(state: ConfigFile, started: int) -> bool:
	return int(state.get_value("round", "opened", 0)) >= started


## Unix time this process started, a second early for the rounding.
static func _started() -> int:
	return int(Time.get_unix_time_from_system() - Time.get_ticks_msec() / 1000.0) - 1


static func _state_path() -> String:
	return EditorInterface.get_editor_paths().get_data_dir().path_join(STATE_FILE)


static func _load_state() -> ConfigFile:
	var state := ConfigFile.new()
	state.load(_state_path())
	return state


## Loads again before writing: another plugin may have saved since.
static func _save_state(changes: ConfigFile) -> void:
	var state := _load_state()
	for section in changes.get_sections():
		for key in changes.get_section_keys(section):
			state.set_value(section, key, changes.get_value(section, key))
	state.save(_state_path())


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


## Tag, zip url and notes of a releases/latest answer. Tag "" when it is not one.
static func parse_release(body: String) -> Dictionary:
	# Not JSON.parse_string: that one prints an error for a body that is not JSON.
	var json := JSON.new()
	var data: Variant = json.data if json.parse(body) == OK else null
	if not data is Dictionary:
		return {"tag": "", "url": "", "notes": ""}
	var url := ""
	var assets: Variant = data.get("assets", [])
	if assets is Array:
		for asset in assets:
			if not asset is Dictionary:
				continue
			var n := str(asset.get("name", ""))
			if n.begins_with("cine_sequencer") and n.ends_with(".zip"):
				url = str(asset.get("browser_download_url", ""))
				break
	var notes: Variant = data.get("body", "")
	return {"tag": str(data.get("tag_name", "")), "url": url, "notes": str(notes) if notes != null else ""}


## Silent check: failures only print with --verbose. Asks GitHub when the shared throttle allows
## it, else reads the cached answer.
func check() -> void:
	if _busy:
		return
	_busy = true
	var now := int(Time.get_unix_time_from_system())
	var state := _load_state()
	if _due or round_open(state, _started()):
		var res := await _request(API_LATEST, "")
		if not res.is_empty():
			var rel := parse_release((res.body as PackedByteArray).get_string_from_utf8())
			if str(rel.tag) == "":
				print_verbose("[Sequencer] update check: bad response")
			else:
				var changes := ConfigFile.new()
				changes.set_value(REPO, "checked", now)
				for key in rel:
					changes.set_value(REPO, key, rel[key])
				_save_state(changes)
				state = _load_state()
	_busy = false
	var tag := str(state.get_value(REPO, "tag", ""))
	var url := str(state.get_value(REPO, "url", ""))
	if tag == "" or url == "" or compare_versions(tag, current_version()) <= 0:
		return
	latest_version = tag.trim_prefix("v")
	_asset_url = url
	update_available.emit(latest_version, str(state.get_value(REPO, "notes", "")))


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
