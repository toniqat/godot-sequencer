extends Node3D
## Game side character logic, as a game would have it: pose changes with tweens and a walk with a
## length that depends on where the character stands. Not @tool on purpose (see
## character_rig.gd): in the editor this script is a placeholder and the sequencer never calls it.

signal walk_done

const Rig := preload("res://demo/character/character_rig.gd")
const DemoEase := preload("res://demo/demo_ease.gd")

## Walk speed, meters per second.
@export var speed := 1.6
## Walk cycle, steps per second (two steps per cycle).
@export var cadence := 1.8

var rig: RefCounted
var _pose_tween: Tween
var _walking := false
var _target := Vector3.ZERO
var _phase := 0.0


func _ready() -> void:
	rig = Rig.new(self)
	rig.set_pose(Rig.pose("idle"))


## Blends from the current pose to a named pose over `seconds` with a project ease.
func play_pose(pose_name: String, seconds: float, ease_name := "smooth") -> void:
	if _pose_tween != null:
		_pose_tween.kill()
		_pose_tween = null
	var to: Dictionary = Rig.pose(pose_name)
	if seconds <= 0.0:
		rig.set_pose(to)
		return
	var from: Dictionary = rig.get_pose()
	_pose_tween = create_tween()
	_pose_tween.tween_method(func(u: float) -> void:
		rig.set_pose(Rig.blend(from, to, DemoEase.apply(ease_name, u))), 0.0, 1.0, seconds)


## Turns to `target` and walks there at `speed`. The length depends on the distance. Returns the
## walk_done signal (emitted on arrival, in the frame the character arrives).
func walk_to(target: Vector3) -> Signal:
	if _pose_tween != null:
		_pose_tween.kill()
		_pose_tween = null
	_target = Vector3(target.x, global_position.y, target.z)
	var d := _target - global_position
	if d.length() > 1e-4:
		rotation.y = atan2(-d.x, -d.z)
	_phase = 0.0
	_walking = true
	return walk_done


func is_walking() -> bool:
	return _walking


## Ends a walk at once, at the target (skip).
func finish_walk() -> void:
	if not _walking:
		return
	_walking = false
	global_position = _target
	rig.set_pose(Rig.pose("idle"))


## Stops a walk where the character is (cutscene aborted).
func stop_walk() -> void:
	if not _walking:
		return
	_walking = false
	rig.set_pose(Rig.pose("idle"))


func _process(delta: float) -> void:
	if not _walking:
		return
	var pos := global_position.move_toward(_target, speed * delta)
	global_position = pos
	var left := pos.distance_to(_target)
	_phase += delta * cadence * PI
	# The swing fades out over the last 40 cm, so the walk ends exactly in the idle pose.
	var amp := clampf(left / 0.4, 0.0, 1.0)
	var p: Dictionary = Rig.pose("idle")
	var s := sin(_phase) * amp
	p[&"LLeg"] = Quaternion.from_euler(Vector3(deg_to_rad(28.0 * s), 0, 0))
	p[&"RLeg"] = Quaternion.from_euler(Vector3(deg_to_rad(-28.0 * s), 0, 0))
	p[&"LShin"] = Quaternion.from_euler(Vector3(deg_to_rad(-20.0 * maxf(-s, 0.0)), 0, 0))
	p[&"RShin"] = Quaternion.from_euler(Vector3(deg_to_rad(-20.0 * maxf(s, 0.0)), 0, 0))
	p[&"LArm"] = p[&"LArm"] * Quaternion.from_euler(Vector3(deg_to_rad(-18.0 * s), 0, 0))
	p[&"RArm"] = p[&"RArm"] * Quaternion.from_euler(Vector3(deg_to_rad(18.0 * s), 0, 0))
	rig.set_pose(p)
	if left <= 1e-5:
		_walking = false
		rig.set_pose(Rig.pose("idle"))
		walk_done.emit()
