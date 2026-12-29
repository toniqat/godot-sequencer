@tool
extends Node
## A component of the character (DESIGN_RUNTIME 6.5): turns the head by yaw and pitch on top of whatever
## poses it. The game sets the values, or a sequence keys them (a child binding with Property tracks); the
## sequencer then calls _cine_update after it wrote them. It uses nothing of the plugin.
##
## @tool so the editor preview shows it. In the editor outside a preview it does nothing: _process returns.

@export_range(0.0, 1.0, 0.01) var weight := 0.0
## Degrees, + is to the character's left.
@export_range(-90.0, 90.0, 0.1) var yaw := 0.0
## Degrees, + is up.
@export_range(-60.0, 60.0, 0.1) var pitch := 0.0
## Seconds the head takes to follow (about). 0: at once.
@export_range(0.0, 2.0, 0.01) var lag := 0.0

var _head: Node3D
var _angles := Vector2.ZERO
## The head's rotation without the gaze, and what was written over it. A head that is not at _written was
## posed anew since: that is the new base. So updating twice does not turn it twice.
var _base := Quaternion.IDENTITY
var _written := Quaternion.IDENTITY
var _turned := false


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		_cine_update(0.0, delta, false)


func _cine_update(_time: float, delta: float, snap: bool) -> void:
	var head := _find_head()
	if head == null:
		return
	var want := Vector2(pitch, yaw) * weight
	_angles = want if snap or lag <= 0.0 else _angles.lerp(want, 1.0 - exp(-delta / lag))
	if not _turned or head.quaternion != _written:
		_base = head.quaternion
	if _angles.length() < 1e-4:
		if _turned:
			head.quaternion = _base
		_turned = false
		return
	head.quaternion = _base * Quaternion.from_euler(Vector3(deg_to_rad(_angles.x), deg_to_rad(_angles.y), 0.0))
	_written = head.quaternion
	_turned = true


func _cine_capture() -> Variant:
	var head := _find_head()
	return head.quaternion if head != null else null


func _cine_restore(state: Variant) -> void:
	var head := _find_head()
	if head != null and state is Quaternion:
		head.quaternion = state
	_turned = false


func _find_head() -> Node3D:
	if _head == null or not is_instance_valid(_head):
		_head = get_parent().find_child("Head", true, false) as Node3D
	return _head
