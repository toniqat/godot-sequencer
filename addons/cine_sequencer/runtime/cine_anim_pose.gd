@tool
class_name CineAnimPose
extends RefCounted
## What a set of animations writes (DESIGN_RUNTIME 3.9, 3.10): the bones, node transforms, blend shapes and
## properties their tracks lead to. read() takes the values, write() puts them back, mix() blends two readings.
## The animation tracks use it to put a pose back at the end, and the Animation Tree track to keep the poses it made.
##
## Also makes the AnimationTree nodes those tracks work with (make_tree). They live under the CinePlayer without an
## owner, so they are never saved.

enum { BONE_POS, BONE_ROT, BONE_SCALE, NODE_POS, NODE_ROT, NODE_SCALE, SHAPE, VALUE }

## [[kind, object, bone / shape index or property path, track path, track type], ...]
var entries: Array = []


## animations: Animation objects, their paths start at root.
static func of(root: Node, animations: Array) -> CineAnimPose:
	var out := CineAnimPose.new()
	if root == null:
		return out
	var seen := {}
	for a: Animation in animations:
		if a == null:
			continue
		for i in a.get_track_count():
			var type := a.track_get_type(i)
			var path := a.track_get_path(i)
			var key := "%d %s" % [type, path]
			if seen.has(key):
				continue
			seen[key] = true
			out._add(root, type, path)
	return out


func _add(root: Node, type: int, path: NodePath) -> void:
	var node := root.get_node_or_null(NodePath(String(path.get_concatenated_names())))
	if node == null:
		return
	var sub := String(path.get_concatenated_subnames())
	match type:
		Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D:
			var part: int = type - Animation.TYPE_POSITION_3D
			if sub != "" and node is Skeleton3D:
				var bone := (node as Skeleton3D).find_bone(sub)
				if bone >= 0:
					entries.append([BONE_POS + part, node, bone, path, type])
			elif node is Node3D:
				entries.append([NODE_POS + part, node, 0, path, type])
		Animation.TYPE_BLEND_SHAPE:
			if node is MeshInstance3D:
				var shape := (node as MeshInstance3D).find_blend_shape_by_name(StringName(sub))
				if shape >= 0:
					entries.append([SHAPE, node, shape, path, type])
		Animation.TYPE_VALUE, Animation.TYPE_BEZIER:
			var found := root.get_node_and_resource(path)
			var object: Object = found[1] if found[1] != null else found[0]
			var prop: NodePath = found[2]
			if object != null and not prop.is_empty():
				entries.append([VALUE, object, prop, path, type])


func read() -> Array:
	var out: Array = []
	out.resize(entries.size())
	for i in entries.size():
		var e: Array = entries[i]
		if not is_instance_valid(e[1]):
			continue
		match e[0]:
			BONE_POS:
				out[i] = e[1].get_bone_pose_position(e[2])
			BONE_ROT:
				out[i] = e[1].get_bone_pose_rotation(e[2])
			BONE_SCALE:
				out[i] = e[1].get_bone_pose_scale(e[2])
			NODE_POS:
				out[i] = e[1].position
			NODE_ROT:
				out[i] = e[1].quaternion
			NODE_SCALE:
				out[i] = e[1].scale
			SHAPE:
				out[i] = e[1].get_blend_shape_value(e[2])
			VALUE:
				out[i] = e[1].get_indexed(e[2])
	return out


func write(values: Array) -> void:
	for i in mini(entries.size(), values.size()):
		var e: Array = entries[i]
		var v: Variant = values[i]
		if v == null or not is_instance_valid(e[1]):
			continue
		match e[0]:
			BONE_POS:
				e[1].set_bone_pose_position(e[2], v)
			BONE_ROT:
				e[1].set_bone_pose_rotation(e[2], v)
			BONE_SCALE:
				e[1].set_bone_pose_scale(e[2], v)
			NODE_POS:
				e[1].position = v
			NODE_ROT:
				e[1].quaternion = v
			NODE_SCALE:
				e[1].scale = v
			SHAPE:
				e[1].set_blend_shape_value(e[2], v)
			VALUE:
				e[1].set_indexed(e[2], v)


## Between two readings of the same pose object. What has no value in between (bool, String, objects) comes from a.
static func mix(a: Array, b: Array, f: float) -> Array:
	if f <= 0.0:
		return a
	if f >= 1.0:
		return b
	var out: Array = []
	out.resize(a.size())
	for i in a.size():
		var x: Variant = a[i]
		var y: Variant = b[i]
		if typeof(x) != typeof(y):
			out[i] = x
			continue
		match typeof(x):
			TYPE_QUATERNION:
				out[i] = (x as Quaternion).normalized().slerp((y as Quaternion).normalized(), f)
			TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_BASIS:
				out[i] = lerp(x, y, f)
			_:
				out[i] = x
	return out


# --- the mixers -------------------------------------------------------------------------------------

## The mixer that has the animations of an AnimationTree: its AnimationPlayer when it names one.
static func source_of(mixer: AnimationMixer) -> AnimationMixer:
	if mixer is AnimationTree and not (mixer as AnimationTree).anim_player.is_empty():
		var ap := mixer.get_node_or_null((mixer as AnimationTree).anim_player) as AnimationPlayer
		if ap != null:
			return ap
	return mixer


## The node the animation paths of a mixer start at.
static func root_of(mixer: AnimationMixer) -> Node:
	var m := source_of(mixer)
	return m.get_node_or_null(m.root_node)


## {name: Animation} of a mixer. names: only these (empty: all).
static func animations_of(mixer: AnimationMixer, names: Array = []) -> Dictionary:
	var m := source_of(mixer)
	var out := {}
	for n in (names if not names.is_empty() else Array(m.get_animation_list())):
		if m.has_animation(n):
			out[StringName(n)] = m.get_animation(n)
	return out


## An AnimationTree under parent that is advanced by hand, with these animations ({name: Animation}) on root. It
## calls no methods and plays no sounds: the sequence has its own tracks for that, and time is run over again here.
static func make_tree(parent: Node, root: Node, animations: Dictionary) -> AnimationTree:
	var t := AnimationTree.new()
	t.name = "_CineAnimTree"
	t.active = false
	t.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var libs := {}
	for n in animations:
		var parts := String(n).rsplit("/", true, 1)
		var lib_name := StringName(parts[0]) if parts.size() > 1 else &""
		if not libs.has(lib_name):
			libs[lib_name] = AnimationLibrary.new()
		(libs[lib_name] as AnimationLibrary).add_animation(StringName(parts[-1]), _quiet(animations[n]))
	for n in libs:
		t.add_animation_library(n, libs[n])
	parent.add_child(t, false, Node.INTERNAL_MODE_BACK)
	t.root_node = t.get_path_to(root)
	return t


static func _quiet(a: Animation) -> Animation:
	var out := a
	for i in a.get_track_count():
		if a.track_get_type(i) in [Animation.TYPE_METHOD, Animation.TYPE_AUDIO, Animation.TYPE_ANIMATION]:
			if out == a:
				out = a.duplicate()
			out.track_set_enabled(i, false)
	return out


## source's RESET animation (null: none) plus the values read before playback, for the tracks it does not have. An
## AnimationTree fills in what an animation leaves out from it, else with zeros. Bones are left to their rest pose.
## Only tracks that one of the animations in used has: the tree writes every track it knows.
func reset_animation(source: Animation, values: Array, used: Array) -> Animation:
	var out: Animation = source.duplicate() if source != null else Animation.new()
	for i in range(out.get_track_count() - 1, -1, -1):
		if not _has_track(used, out.track_get_path(i), out.track_get_type(i)):
			out.remove_track(i)
	for i in mini(entries.size(), values.size()):
		var e: Array = entries[i]
		var v: Variant = values[i]
		if v == null or e[0] <= BONE_SCALE or out.find_track(e[3], e[4]) >= 0 \
				or not _has_track(used, e[3], e[4]):
			continue
		var ti := out.add_track(e[4])
		out.track_set_path(ti, e[3])
		match e[4]:
			Animation.TYPE_POSITION_3D:
				out.position_track_insert_key(ti, 0.0, v)
			Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(ti, 0.0, v)
			Animation.TYPE_SCALE_3D:
				out.scale_track_insert_key(ti, 0.0, v)
			Animation.TYPE_BLEND_SHAPE:
				out.blend_shape_track_insert_key(ti, 0.0, v)
			Animation.TYPE_BEZIER:
				out.bezier_track_insert_key(ti, 0.0, float(v))
			_:
				out.track_insert_key(ti, 0.0, v)
	return out


static func _has_track(animations: Array, path: NodePath, type: int) -> bool:
	return animations.any(func(a: Animation) -> bool: return a.find_track(path, type) >= 0)
