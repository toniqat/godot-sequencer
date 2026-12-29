@tool
class_name CineContext
extends RefCounted
## State handed to every track during evaluation: resolved bindings, origin, clocks, captured
## pre-animated values and the camera result. One context lives for one playback.

enum Mode { PLAY, SEEK, SKIP }

var sequence: CineSequence
var player: Node
## The evaluator running this playback (tracks that read another time use it: lock_prev).
var evaluator: CineEvaluator
## Editor preview. The one place editor specific branches read from (DESIGN_RUNTIME 4.1).
var in_editor := false
var origin := Transform3D.IDENTITY
## Sequence time (stops at gates) and wall time since play started (never stops).
var time := 0.0
var wall := 0.0
var prev_time := 0.0
var dt := 0.0
## Which way playback runs: 1 forward, -1 in reverse. dt and wall count up either way. At a gate
## prev_time == time, so the two times do not tell it.
var direction := 1
## How fast the evaluated sequence's time runs against the wall clock (negative in reverse): play_rate, the root's Time
## tracks and, in a subsequence, the sections' rates and the child's Time tracks. Audio pitch
## follows it.
var speed := 1.0
var mode: Mode = Mode.PLAY
## True while time is held at a gate (or at the end of a hold_until_done section) this frame.
## Sections that start exactly at the held time have not started yet (DESIGN_RUNTIME 4.6); in reverse,
## those that end there.
var holding := false
## Binding of the track being evaluated (&"" for master tracks).
var current_binding: StringName = &""
## binding id -> Node (the resolved or spawned node). Ids of a subsequence's bindings are scoped
## ("<track id>@<section index>/<child id>").
var targets: Dictionary = {}
## While a subsequence's track evaluates: its binding ids -> the ids they play under (see bid()).
## Empty at the root.
var id_map: Dictionary = {}
## While a subsequence's track evaluates: the value scales of its Sub sections (RUNTIME 5.1,
## {loc, rot, scale, props: {path: k}}), empty at the root. Transform and Property tracks apply them.
var value_scale: Dictionary = {}
## binding id -> Object returned by the binding's adapter factory
var adapters: Dictionary = {}
## binding id -> spawned instance (kept even while removed from the tree by a Spawn track)
var spawned: Dictionary = {}
## binding id -> Node the spawned instance is added under while it exists
var spawn_parents: Dictionary = {}
## Spawned nodes under an Empty's node (node -> true): their Transform is relative to that node.
var nested: Dictionary = {}
## binding id -> id of the Empty it is spawned under.
var nest_of: Dictionary = {}
## Editor preview: CineFolder -> the Node that stands for it in the scene tree.
var folder_nodes: Dictionary = {}
## track id -> captured pre-animated state
var pre: Dictionary = {}
## Gates opened during this pass (cleared when a new pass starts).
var gates_open: Dictionary = {}
## Free form flags a project can use.
var flags: Dictionary = {}
## Condition flags read once in this playback (CineCondition, every_frame off): name -> bool.
var condition_cache: Dictionary = {}
## Per track runtime objects of this session (stage 8: the Audio track's sound players), keyed by
## the track (its own key format).
var track_state: Dictionary = {}
## Attachments made for sockets that name a bone: "<skeleton id>/<bone>" -> BoneAttachment3D under the player.
var bone_sockets: Dictionary = {}
## Camera: result of the cut track this frame (null = no cut active) and its camera binding.
var camera_out: CineCameraState
var camera_binding: StringName = &""
## () -> {transform: Transform3D, fov: float} for gameplay blend in / out.
var game_camera: Callable
## Captured game camera state at play start (blend in when game_camera is not set).
var game_camera_at_start: CineCameraState
## Camera binding id -> CineShakeOffset of its Noise tracks this frame (the Camera Cut track adds
## it to that camera's value). Cleared before every evaluation.
var camera_noise: Dictionary = {}
## Camera binding id -> {offset: CineShakeOffset, haptic: Vector2 (weak, strong)} of its Shake tracks
## this frame, used and cleared as camera_noise.
var camera_shake: Dictionary = {}
## Camera binding id -> CineCameraState made by its rig tracks this frame (DESIGN_CAMERA 4). The
## Camera Cut track uses it instead of the camera node's own value. Cleared before every
## evaluation.
var camera_rig: Dictionary = {}
## Camera Cut lock_prev: cut section -> the previous camera's state at that section's start.
## Cleared by a seek.
var cut_freeze: Dictionary = {}
## Rig damping state ("<track id>/<binding>/<key>" -> value). Cleared by a seek.
var rig_memory: Dictionary = {}
## False in the editor preview with "Show Noise and Shakes" off: the cut result without Noise and
## Shake (haptics still computed, the editor never sends them).
var show_shake := true
## Damping shows in the editor preview only when this is on (the toolbar's simulation preview).
var simulate := false
## Width / height of the output picture, for rigs that place things on screen.
var aspect := 16.0 / 9.0
## (from: Vector3, to: Vector3) -> Variant: the first hit point (Vector3) or null. Framing's
## collide option uses it; empty = a physics ray in the player's world (CinePlayer.camera_ray).
var ray_fn: Callable
## Haptic level this frame (pad motors 0..1), summed by the Haptic and Shake tracks. Reset before
## every evaluation; the player sends it while playing.
var haptic_weak := 0.0
var haptic_strong := 0.0
## Seconds time has held at gates since play started or the last seek. Noise keeps moving on it
## so a handheld camera does not freeze during a wait.
var held_time := 0.0


## True when rig damping runs this frame: playing (either way) with a step, and in the editor only
## with the simulation preview on. Otherwise rigs show their converged value.
func damping_active() -> bool:
	return mode == Mode.PLAY and dt > 0.0 and (not in_editor or simulate)


## First hit of a ray (ray_fn, else physics in the player's world excluding `exclude` RIDs), or
## null.
func cast_ray(from: Vector3, to: Vector3, exclude: Array[RID] = []) -> Variant:
	if ray_fn.is_valid():
		return ray_fn.call(from, to)
	var world: World3D = null
	if player is Node and player.is_inside_tree():
		var vp: Viewport = player.get_viewport()
		world = vp.find_world_3d() if vp != null else null
	if world == null or world.direct_space_state == null:
		return null
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = exclude
	var hit := world.direct_space_state.intersect_ray(q)
	return hit.get("position") if not hit.is_empty() else null


## The id a binding id names in this context: inside a subsequence its scoped (or mapped) id. Tracks
## that hold other bindings' ids (camera cuts, rigs, attach) look them up through this.
func bid(binding_id: StringName) -> StringName:
	return id_map.get(binding_id, binding_id)


## The bound node (null when unbound or already freed, as at the end of a session in teardown).
func target(binding_id: StringName) -> Node:
	var n: Variant = targets.get(bid(binding_id))
	return n if n != null and is_instance_valid(n) else null


## The adapter object of a binding, or the node itself when it has no adapter.
func adapter(binding_id: StringName) -> Object:
	var id := bid(binding_id)
	if adapters.has(id):
		var a: Variant = adapters[id]
		return a if a != null and is_instance_valid(a) else null
	return target(binding_id)


## What a track writes to: the adapter for tracks that want it (project tracks, Event method
## calls), the node itself for the built-in node tracks (Transform, Property...).
func track_target(track: CineTrack, binding_id: StringName) -> Object:
	if binding_id == &"":
		return null
	return adapter(binding_id) if track.wants_adapter() else target(binding_id)


## A node that follows a bone of a skeleton, made once in a session under the player. null without a player in
## the tree or when the bone does not exist. It moves when the skeleton updates (CineAttachTrack.refresh_bones).
func bone_socket(skeleton: Skeleton3D, bone: String) -> BoneAttachment3D:
	if player == null or not player.is_inside_tree() or skeleton == null or not skeleton.is_inside_tree() \
			or skeleton.find_bone(bone) < 0:
		return null
	var key := "%d/%s" % [skeleton.get_instance_id(), bone]
	var made: Variant = bone_sockets.get(key)
	if made != null and is_instance_valid(made):
		if made.get_skeleton() == skeleton:
			return made
		made.free()   # the skeleton is at another place in the tree now
	var a := BoneAttachment3D.new()
	a.name = "_CineSocket"
	player.add_child(a, false, Node.INTERNAL_MODE_BACK)
	a.set_use_external_skeleton(true)
	a.set_external_skeleton(a.get_path_to(skeleton))
	a.bone_name = bone
	bone_sockets[key] = a
	return a


## Session end.
func free_bone_sockets() -> void:
	for a in bone_sockets.values():
		if is_instance_valid(a):
			a.queue_free()
	bone_sockets.clear()


## A condition flag (CineCondition): live from the player (CinePlayer.flag_fn, else
## CinePlayer.flags) when live, else the value read the first time in this playback.
func flag(flag_name: StringName, live := false) -> bool:
	if not live and condition_cache.has(flag_name):
		return condition_cache[flag_name]
	var v := read_flag(flag_name)
	if not live:
		condition_cache[flag_name] = v
	return v


func read_flag(flag_name: StringName) -> bool:
	if player == null:
		return false
	var fn: Variant = player.get("flag_fn")
	if fn is Callable and (fn as Callable).is_valid():
		return bool((fn as Callable).call(flag_name))
	var d: Variant = player.get("flags")
	if d is Dictionary:
		return bool(d.get(flag_name, d.get(String(flag_name), false)))
	return false


## A value scale of the subsequence being evaluated: "loc", "rot", "scale" (1 when none).
func scale_of(kind: String) -> float:
	return float(value_scale.get(kind, 1.0)) if not value_scale.is_empty() else 1.0


## The value scale of a property path in the subsequence being evaluated (1 when none).
func prop_scale(path: String) -> float:
	if value_scale.is_empty():
		return 1.0
	var props: Dictionary = value_scale.get("props", {})
	return float(props.get(path, 1.0))


func is_gate_open(gate_name: StringName) -> bool:
	return gates_open.has(gate_name)


## Emits a named event or calls a method on the target, honouring the editor flag.
func fire(item: Dictionary, target_obj: Object, extra_args: Array = []) -> void:
	if in_editor and not item.get("editor", false):
		return
	var args: Array = item.get("args", []).duplicate()
	args.append_array(extra_args)
	var impulse: Variant = item.get("impulse")
	if impulse is CineShakePattern or ((impulse is String or impulse is StringName) and str(impulse) != ""):
		CineImpulse.emit(_impulse_position(target_obj), impulse, float(item.get("strength", 1.0)),
				float(item.get("radius", 0.0)))
		if str(item.get("method", "")) == "" and StringName(item.get("name", &"")) == &"":
			return
	var method: String = item.get("method", "")
	if method != "" and target_obj != null:
		if target_obj.has_method(method):
			target_obj.callv(method, args)
		else:
			push_warning("CineSequencer: '%s' has no method '%s'" % [target_obj, method])
		return
	var event_name: StringName = item.get("name", &"")
	if event_name != &"" and player != null and player.has_signal("event"):
		player.emit_signal("event", event_name, args)


## Where an Event key's impulse comes from: the bound node, else the camera, else the origin.
func _impulse_position(target_obj: Object) -> Vector3:
	var n: Node3D = target_obj as Node3D
	if n == null and current_binding != &"":
		n = target(current_binding) as Node3D
	if n != null:
		return n.global_position if n.is_inside_tree() else n.position
	if camera_out != null:
		return camera_out.transform.origin
	return origin.origin


## Game camera state now (from the callback, else the state captured at play start).
func game_camera_state() -> CineCameraState:
	if game_camera.is_valid():
		var d: Dictionary = game_camera.call()
		var s := CineCameraState.new()
		s.transform = d.get("transform", Transform3D.IDENTITY)
		s.fov = d.get("fov", 75.0)
		return s
	return game_camera_at_start
