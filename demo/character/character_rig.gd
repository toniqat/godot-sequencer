extends RefCounted
## Wrapper around a character node tree (character.tscn): reads and writes joint rotations and
## knows the named poses. This is the object the "character" adapter hands to the Pose track.
##
## Deliberately not @tool: an @tool script may still create it with new() in the editor and call
## it (DESIGN_RUNTIME 6.2). The character node's own script (demo_character.gd) is not @tool
## either, so in the editor it is a placeholder and must not be called; the adapter builds a rig
## on the node tree instead.
##
## A pose is a Dictionary joint name -> Quaternion with every joint of JOINTS.

const JOINTS: Array[StringName] = [&"Torso", &"Head", &"LArm", &"LForearm", &"RArm", &"RForearm",
		&"LLeg", &"LShin", &"RLeg", &"RShin"]

## Named poses: joint -> euler degrees (YXZ, like Node3D.rotation_degrees). Missing joints are 0.
## The character faces -Z; +X is its right. Arms and legs hang along -Y, so +X rotation swings
## them forward and +Z rotation lifts the right arm sideways (-Z the left one).
const POSES := {
	"rest": {},
	"idle": {"LArm": Vector3(0, 0, -6), "RArm": Vector3(0, 0, 6), "LForearm": Vector3(12, 0, 0),
			"RForearm": Vector3(12, 0, 0)},
	"look_left": {"Torso": Vector3(0, 14, 0), "Head": Vector3(-5, 50, 0), "LArm": Vector3(0, 0, -6),
			"RArm": Vector3(0, 0, 6), "LForearm": Vector3(12, 0, 0), "RForearm": Vector3(12, 0, 0)},
	"look_right": {"Torso": Vector3(0, -14, 0), "Head": Vector3(-5, -50, 0), "LArm": Vector3(0, 0, -6),
			"RArm": Vector3(0, 0, 6), "LForearm": Vector3(12, 0, 0), "RForearm": Vector3(12, 0, 0)},
	"crouch": {"Torso": Vector3(-38, 0, 0), "Head": Vector3(20, 0, 0), "LArm": Vector3(25, 0, -8),
			"RArm": Vector3(70, 0, 4), "RForearm": Vector3(20, 0, 0), "LLeg": Vector3(55, 0, 0),
			"LShin": Vector3(-80, 0, 0), "RLeg": Vector3(55, 0, 0), "RShin": Vector3(-80, 0, 0)},
	"hold_up": {"Head": Vector3(15, 0, 0), "RArm": Vector3(150, 0, 0), "RForearm": Vector3(15, 0, 0),
			"LArm": Vector3(0, 0, -10), "LForearm": Vector3(12, 0, 0)},
	"wave": {"RArm": Vector3(0, 0, 150), "RForearm": Vector3(0, 0, 30), "LArm": Vector3(0, 0, -6),
			"LForearm": Vector3(12, 0, 0), "Head": Vector3(0, 0, 8)},
	"talk": {"Head": Vector3(-6, 0, -4), "RArm": Vector3(35, 0, 12), "RForearm": Vector3(55, 0, 0),
			"LArm": Vector3(0, 0, -8), "LForearm": Vector3(12, 0, 0)},
	"point": {"Torso": Vector3(0, -10, 0), "RArm": Vector3(85, 0, 0), "RForearm": Vector3(5, 0, 0),
			"LArm": Vector3(0, 0, -6), "LForearm": Vector3(12, 0, 0)},
	"shrug": {"Head": Vector3(0, 0, 10), "LArm": Vector3(15, 0, -35), "RArm": Vector3(15, 0, 35),
			"LForearm": Vector3(70, 0, 0), "RForearm": Vector3(70, 0, 0)},
}

var node: Node3D
var joints: Dictionary = {}


func _init(character: Node3D) -> void:
	node = character
	for j in JOINTS:
		var n := character.find_child(String(j), true, false) as Node3D
		if n != null:
			joints[j] = n


## Camera rig sockets (DESIGN_CAMERA 4): "head", "chest", "hips", "feet" or a joint name. World
## position, or null when unknown.
func socket_position(socket: String) -> Variant:
	match socket.to_lower():
		"head":
			var h: Node3D = joints.get(&"Head")
			return h.to_global(Vector3(0, 0.1, 0)) if h != null else null
		"chest":
			var t: Node3D = joints.get(&"Torso")
			return t.to_global(Vector3(0, 0.4, 0)) if t != null else null
		"hips":
			return node.to_global(Vector3(0, 0.95, 0))
		"feet":
			return node.global_position
	var j: Node3D = joints.get(StringName(socket))
	return j.global_position if j != null else null


static func has_pose(pose_name: String) -> bool:
	return POSES.has(pose_name)


static func pose_names() -> PackedStringArray:
	return PackedStringArray(POSES.keys())


## The named pose as quaternions (unknown names give the rest pose).
static func pose(pose_name: String) -> Dictionary:
	var src: Dictionary = POSES.get(pose_name, {})
	var out := {}
	for j in JOINTS:
		var deg: Vector3 = src.get(String(j), Vector3.ZERO)
		out[j] = Quaternion.from_euler(deg * (PI / 180.0))
	return out


## Joint by joint slerp from a to b.
static func blend(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	if w <= 0.0:
		return a
	if w >= 1.0:
		return b
	var out := {}
	for j in JOINTS:
		var qa: Quaternion = a.get(j, Quaternion.IDENTITY)
		var qb: Quaternion = b.get(j, Quaternion.IDENTITY)
		out[j] = qa.slerp(qb, w)
	return out


func get_pose() -> Dictionary:
	var out := {}
	for j in JOINTS:
		var n: Node3D = joints.get(j)
		out[j] = n.quaternion if n != null else Quaternion.IDENTITY
	return out


func set_pose(p: Dictionary) -> void:
	for j in joints:
		if p.has(j):
			joints[j].quaternion = p[j]


## Called by the sequencer when a playback ends (nothing to release here).
func cine_release() -> void:
	pass


## Sampler "character" (recorder): root position / rotation and every joint rotation.
static func sample(target: Object) -> Dictionary:
	var n := target as Node3D
	if n == null:
		return {}
	var xf := n.global_transform if n.is_inside_tree() else n.transform
	var out := {"root.pos": xf.origin, "root.rot": xf.basis.get_rotation_quaternion()}
	for j in JOINTS:
		var jn := n.find_child(String(j), true, false) as Node3D
		if jn != null:
			out[String(j)] = jn.quaternion
	return out
