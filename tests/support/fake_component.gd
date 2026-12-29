@tool
extends Node3D
## A component (DESIGN_RUNTIME 6.5) that writes down its calls. Its output is its place: x = value * 2, y
## follows value with a lag.

var value := 0.0
var order := 150
var calls: Array = []        # ["update", time, delta, snap], ["begin"], ["end"], ["capture"], ["restore", state]
var on_update := Callable()
var processed := 0


func _process(_delta: float) -> void:
	processed += 1


func _cine_order() -> int:
	return order


func _cine_begin() -> void:
	calls.append(["begin"])


func _cine_end() -> void:
	calls.append(["end"])


func _cine_capture() -> Variant:
	calls.append(["capture"])
	return position


func _cine_restore(state: Variant) -> void:
	calls.append(["restore", state])
	position = state


func _cine_update(time: float, delta: float, snap: bool) -> void:
	calls.append(["update", time, delta, snap])
	position.x = value * 2.0
	position.y = value if snap else lerpf(position.y, value, 1.0 - exp(-delta * 5.0))
	if on_update.is_valid():
		on_update.call()


func updates() -> Array:
	return calls.filter(func(c): return c[0] == "update")


func names() -> Array:
	return calls.map(func(c): return c[0])
