@tool
class_name CineRegistry
extends RefCounted
## Global registry for track types, node types, binding adapters, easing presets, samplers and time sources.
## The plugin never references project code: a project registers its own types here once at
## startup (and in the editor through the project setting "cine_sequencer/register_script").

const BUILTIN_TRACKS := {
	"Property": "res://addons/cine_sequencer/runtime/tracks/property_track.gd",
	"Transform": "res://addons/cine_sequencer/runtime/tracks/transform_track.gd",
	"Visibility": "res://addons/cine_sequencer/runtime/tracks/visibility_track.gd",
	"Spawn": "res://addons/cine_sequencer/runtime/tracks/spawn_track.gd",
	"Attach": "res://addons/cine_sequencer/runtime/tracks/attach_track.gd",
	"Event": "res://addons/cine_sequencer/runtime/tracks/event_track.gd",
	"Time": "res://addons/cine_sequencer/runtime/tracks/time_track.gd",
	"Reference": "res://addons/cine_sequencer/runtime/tracks/reference_track.gd",
	"Camera Cut": "res://addons/cine_sequencer/runtime/camera/camera_cut_track.gd",
	"Noise": "res://addons/cine_sequencer/runtime/camera/noise_track.gd",
	"Shake": "res://addons/cine_sequencer/runtime/camera/shake_track.gd",
	"Haptic": "res://addons/cine_sequencer/runtime/tracks/haptic_track.gd",
	"Rig Rail": "res://addons/cine_sequencer/runtime/camera/rigs/rig_rail_track.gd",
	"Rig Orbit": "res://addons/cine_sequencer/runtime/camera/rigs/rig_orbit_track.gd",
	"Rig Framing": "res://addons/cine_sequencer/runtime/camera/rigs/rig_framing_track.gd",
	"Rig Look-at": "res://addons/cine_sequencer/runtime/camera/rigs/rig_look_at_track.gd",
	"Sub": "res://addons/cine_sequencer/runtime/tracks/sub_track.gd",
	"Shot": "res://addons/cine_sequencer/runtime/tracks/shot_track.gd",
	"Audio": "res://addons/cine_sequencer/runtime/tracks/audio_track.gd",
	"Animation Player": "res://addons/cine_sequencer/runtime/tracks/anim_player_track.gd",
	"Animation Tree": "res://addons/cine_sequencer/runtime/tracks/anim_tree_track.gd",
	"Path": "res://addons/cine_sequencer/runtime/tracks/path_track.gd",
	"Bone": "res://addons/cine_sequencer/runtime/tracks/bone_track.gd",
}

const BUILTIN_INFO := {
	"Property": {"menu": "Property", "order": -200},
	"Transform": {"menu": "Transform", "order": -200},
	"Visibility": {"menu": "Visibility", "order": -200},
	"Spawn": {"menu": "Spawn", "order": -300},
	"Attach": {"menu": "Attach", "order": 200},
	"Event": {"menu": "Event", "order": 1000, "master_ok": true},
	"Time": {"menu": "Time", "order": -1000, "master": true},
	"Reference": {"menu": "Reference", "order": -200},
	"Camera Cut": {"menu": "Camera/Camera Cut", "order": 400, "master": true},
	# Noise and Shake of a camera, before the cuts (they read both).
	"Noise": {"menu": "Camera/Noise", "order": 300, "section_defaults": {"preset": "handheld_normal"}},
	"Shake": {"menu": "Camera/Shake", "order": 310,
			"section_defaults": {"preset": "impact_heavy", "strength": 1.0, "haptic": 0.0}},
	"Haptic": {"menu": "Haptic", "order": 460, "master": true},
	# Rigs: after Transform / Attach (they start from the keyed camera), before Noise and the cuts;
	# position rigs before Look-at so Rail + Look-at combine.
	"Rig Rail": {"menu": "Camera/Rig/Rail", "order": 250, "section_defaults": {"units": "ratio", "orient": "path"}},
	"Rig Orbit": {"menu": "Camera/Rig/Orbit", "order": 250, "section_defaults": {"space": "world"}},
	"Rig Framing": {"menu": "Camera/Rig/Framing", "order": 260,
			"section_defaults": {"targets": [], "yaw_space": "world", "fit": "distance"}},
	"Rig Look-at": {"menu": "Camera/Rig/Look-at", "order": 270},
	# Subsequences: the track itself does nothing, its child's tracks keep their own order.
	# Sub on a binding: the child's first binding plays on it (UE Template Sequence).
	"Sub": {"menu": "Subsequence", "order": -500, "master_ok": true},
	"Shot": {"menu": "Shot", "order": -500, "master": true},
	# Stage 8: sound clips (master or on a binding), an AnimationPlayer's animations.
	"Audio": {"menu": "Audio", "order": 900, "master_ok": true, "lanes": true},
	"Animation Player": {"menu": "Animation Player", "order": 100, "lanes": true},
	# After what writes its parameters, before components (150) and Attach.
	"Animation Tree": {"menu": "Animation Tree", "order": 120, "section_defaults": {"preroll_max": 10.0}},
	# After Transform (it may start from the keys), before project tracks (a walk animation reads
	# the speed it writes) and Attach.
	# Bone poses of a Skeleton3D (made by baking an imported animation), right after Transform.
	"Bone": {"menu": "Bone (Skeleton)", "order": -190},
	"Path": {"menu": "Path Follow", "order": -100,
			"section_defaults": {"units": "ratio", "orient": "yaw", "face": "-z", "speed_scale": 1.0}},
}

static var _tracks: Dictionary = {}        # name -> {script, info} (built-in) or {handler, info}
static var _aliases: Dictionary = {}       # former track name -> registered name
static var _nodes: Dictionary = {}         # name -> CineNodeType
static var _node_aliases: Dictionary = {}  # former node type name -> registered name
static var _adapters: Dictionary = {}      # name -> Callable(node, ctx) -> Object
static var _eases: Dictionary = {}         # name -> Callable(u) -> float
static var _samplers: Dictionary = {}      # name -> Callable(target) -> Dictionary
static var _time_sources: Dictionary = {}  # name -> Callable() -> float
static var _builtins_done := false


static func _ensure_builtins() -> void:
	if _builtins_done:
		return
	_builtins_done = true
	for n in BUILTIN_TRACKS:
		if not _tracks.has(n):
			var info: Dictionary = BUILTIN_INFO[n].duplicate()
			info["name"] = n
			info["builtin"] = true
			_tracks[n] = {"script": load(BUILTIN_TRACKS[n]), "info": info}
	for n in CineEase.NAMES:
		if not _eases.has(n):
			_eases[n] = CineEase.callable_for(n)
	for a in CineEase.ALIASES:
		if not _eases.has(a):
			_eases[a] = CineEase.callable_for(a)
	if not _samplers.has(&"transform"):
		_samplers[&"transform"] = sample_transform
	if not _samplers.has(&"camera"):
		_samplers[&"camera"] = sample_camera


# --- tracks -------------------------------------------------------------------------------------

## Registers a project track type. handler: a CineTrackHandler instance, or a script extending
## CineTrackHandler. info keys: name (required, stored in the sequence: do not rename), menu,
## binding_filter: Callable(node) -> bool, master: bool, order: int (evaluation order, default 0),
## color: Color, icon: Texture2D, aliases: former names of the type (sequences saved with one
## still load; the editor rewrites them to `name`), lanes: bool (the editor shows the track as a
## header with sub tracks of clips, the top one wins), section_defaults: Dictionary (fields and
## params of a section the editor adds), inspector: String ("Class/Group": where the outliner shows
## the track, next to the properties the inspector shows there; "" = right under the binding).
static func register_track(handler: Variant, info: Dictionary) -> void:
	_ensure_builtins()
	var n: String = info.get("name", "")
	assert(n != "", "register_track: info.name is required")
	assert(not BUILTIN_TRACKS.has(n), "register_track: '%s' is a built-in track name" % n)
	var h: Object = handler.new() if handler is Script else handler
	assert(h is CineTrackHandler, "register_track: handler must extend CineTrackHandler")
	var i := info.duplicate()
	if not i.has("order"):
		i["order"] = 0
	_tracks[n] = {"handler": h, "info": i}
	for a in i.get("aliases", []):
		_aliases[str(a)] = n


static func unregister_track(name: String) -> void:
	if not BUILTIN_TRACKS.has(name):
		_tracks.erase(name)
		for a in _aliases.keys():
			if _aliases[a] == name:
				_aliases.erase(a)


## The registered name for a track type name (a former name gives the current one).
static func canonical_track_name(name: String) -> String:
	return _aliases.get(name, name)


static func track_handler(name: String) -> CineTrackHandler:
	_ensure_builtins()
	var e: Dictionary = _tracks.get(canonical_track_name(name), {})
	return e.get("handler")


static func track_names() -> PackedStringArray:
	_ensure_builtins()
	return PackedStringArray(_tracks.keys())


## Script of a built-in track (null for project tracks).
static func track_script(name: String) -> Script:
	_ensure_builtins()
	var e: Dictionary = _tracks.get(name, {})
	return e.get("script")


static func track_info(name: String) -> Dictionary:
	_ensure_builtins()
	var e: Dictionary = _tracks.get(canonical_track_name(name), {})
	return e.get("info", {})


## Name of a built-in track instance, by its script ("" when unknown).
static func name_of_track(track: Object) -> String:
	_ensure_builtins()
	var s: Script = track.get_script()
	for n in _tracks:
		if _tracks[n].get("script") == s:
			return n
	return ""


## A new track of a registered type: the built-in subclass, or CineTrack data with `type` set.
static func create_track(name: String) -> CineTrack:
	var s := track_script(name)
	if s != null:
		return s.new()
	if track_handler(name) != null:
		var t := CineTrack.new()
		t.type = canonical_track_name(name)
		return t
	push_error("CineRegistry: unknown track type '%s'" % name)
	return null


# --- node types ---------------------------------------------------------------------------------

## Registers a node type of the project: the editor's Add menu offers it, a binding made with it
## stores its name (CineBinding.spawn_type) and the player asks it for the node. type: a CineNodeType
## instance, or a script extending CineNodeType.
static func register_node(type: Variant) -> void:
	var t: Object = type.new() if type is Script else type
	assert(t is CineNodeType, "register_node: the type must extend CineNodeType")
	var n: String = t.type_name()
	assert(n != "", "register_node: type_name() is required")
	_nodes[n] = t
	for a in t.aliases():
		_node_aliases[str(a)] = n


static func unregister_node(name: String) -> void:
	_nodes.erase(name)
	for a in _node_aliases.keys():
		if _node_aliases[a] == name:
			_node_aliases.erase(a)


## The node type registered under a name (or a former name of it), null when there is none.
static func node_type(name: String) -> CineNodeType:
	return _nodes.get(name, _nodes.get(_node_aliases.get(name, "")))


## Registered node types by their menu path.
static func node_types() -> Array:
	var out := _nodes.values()
	out.sort_custom(func(a, b): return a.menu_path().naturalnocasecmp_to(b.menu_path()) < 0)
	return out


# --- adapters -----------------------------------------------------------------------------------

static func register_adapter(name: StringName, factory: Callable) -> void:
	_adapters[name] = factory


static func adapter_factory(name: StringName) -> Callable:
	return _adapters.get(name, Callable())


# --- easing -------------------------------------------------------------------------------------

static func register_ease(name: StringName, fn: Callable) -> void:
	_ensure_builtins()
	_eases[String(name)] = fn


static func has_ease(name: String) -> bool:
	_ensure_builtins()
	return _eases.has(name)


static func ease_names() -> PackedStringArray:
	_ensure_builtins()
	return PackedStringArray(_eases.keys())


## Applies a preset. Unknown names fall back to linear (the validator reports them).
static func apply_ease(name: String, u: float) -> float:
	_ensure_builtins()
	if name == "" or name == "linear":
		return u
	var fn: Callable = _eases.get(name, Callable())
	if not fn.is_valid():
		return u
	return fn.call(u)


# --- samplers and time sources ------------------------------------------------------------------

## Registers a sampler for the recorder (cine_tools): Callable(target: Object) -> Dictionary of
## channel name -> float, int, bool, String, Vector2, Vector3, Quaternion or Color.
## Built-in: "transform", "camera" and "property:<path>" (any property, by name).
static func register_sampler(name: StringName, sampler: Callable) -> void:
	_ensure_builtins()
	_samplers[name] = sampler


## The sampler registered under name. "property:<path>" returns a sampler reading that property
## (or indexed path, "position:x") into one channel named after the path.
static func sampler(name: StringName) -> Callable:
	_ensure_builtins()
	if _samplers.has(name):
		return _samplers[name]
	var s := String(name)
	if s.begins_with("property:") and s.length() > 9:
		var path := s.substr(9)
		return func(target: Object) -> Dictionary:
			return {path: target.get_indexed(NodePath(path)) if target != null else null}
	return Callable()


static func sampler_names() -> Array:
	_ensure_builtins()
	return _samplers.keys()


## Built-in sampler "transform": global position, rotation and scale of a Node3D (pos, rot, scale).
static func sample_transform(target: Object) -> Dictionary:
	var n := target as Node3D
	if n == null:
		return {}
	var xf := n.global_transform if n.is_inside_tree() else n.transform
	return {"pos": xf.origin, "rot": xf.basis.get_rotation_quaternion(), "scale": xf.basis.get_scale()}


## Built-in sampler "camera": a Camera3D or a CineCamera (pos, rot, fov; plus focus_distance and
## aperture for a CineCamera).
static func sample_camera(target: Object) -> Dictionary:
	var st: CineCameraState
	if target is CineCamera:
		st = target.state()
	elif target is Camera3D:
		st = CineCameraState.from_camera(target)
	else:
		return {}
	var out := {"pos": st.transform.origin, "rot": st.transform.basis.get_rotation_quaternion(), "fov": st.fov}
	if target is CineCamera:
		out["focus_distance"] = st.focus_distance
		out["aperture"] = st.aperture
	return out


static func register_time_source(name: StringName, source: Callable) -> void:
	_time_sources[name] = source


static func time_source(name: StringName) -> Callable:
	return _time_sources.get(name, Callable())


## Project setting naming the project's registration script: a script with a static
## `register()` that calls the register_* functions.
const REGISTER_SETTING := "cine_sequencer/register_script"


## Runs the project's registration script named by the project setting REGISTER_SETTING (the
## editor plugin calls this; a game may call it at startup instead of calling its script
## directly). Returns false when the setting is empty or the script has no static register().
static func load_project_registration() -> bool:
	var path := str(ProjectSettings.get_setting(REGISTER_SETTING, ""))
	if path == "":
		return false
	var script := load(path) as Script
	if script == null:
		push_error("CineRegistry: cannot load the register script '%s'" % path)
		return false
	for m in script.get_script_method_list():
		if m.name == "register" and (int(m.flags) & METHOD_FLAG_STATIC):
			script.call("register")
			return true
	push_error("CineRegistry: '%s' has no static func register()" % path)
	return false


## Test helper: forget everything a project registered and restore the built-in set.
static func reset() -> void:
	clear()
	_ensure_builtins()


## Empties the registry, built-ins included (they come back on the next use). The editor plugin
## calls it on exit: scripts and callables left in static variables crash the editor at exit.
static func clear() -> void:
	_tracks.clear()
	_aliases.clear()
	_nodes.clear()
	_node_aliases.clear()
	_adapters.clear()
	_eases.clear()
	_samplers.clear()
	_time_sources.clear()
	_builtins_done = false
	CineImpulse.clear()
	CineNoiseProfile.clear_cache()
