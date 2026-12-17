@tool
class_name CineEase
extends RefCounted
## Default easing presets. Each preset maps u in [0, 1] to [0, 1] (back may overshoot).
## Registered into CineRegistry under the names listed in NAMES. A project can override any of
## them with CineRegistry.register_ease() so the curves match its own easing code exactly.

const NAMES := [
	"linear",
	"in_quad", "out_quad", "in_out_quad",
	"in_cubic", "out_cubic", "in_out_cubic",
	"in_quart", "out_quart", "in_out_quart",
	"in_expo", "out_expo", "in_out_expo",
	"in_back", "out_back", "in_out_back",
	"in_sine", "out_sine", "in_out_sine",
]

## Short aliases. "in", "out" and "in_out" mean the cubic curves.
const ALIASES := {"in": "in_cubic", "out": "out_cubic", "in_out": "in_out_cubic"}

const _BACK_C1 := 1.70158
const _BACK_C2 := _BACK_C1 * 1.525
const _BACK_C3 := _BACK_C1 + 1.0


static func callable_for(name: String) -> Callable:
	var key: String = ALIASES.get(name, name)
	if not NAMES.has(key):
		return Callable()
	return Callable(CineEase, "_" + key)


static func _linear(u: float) -> float:
	return u


static func _in_quad(u: float) -> float:
	return u * u


static func _out_quad(u: float) -> float:
	return 1.0 - (1.0 - u) * (1.0 - u)


static func _in_out_quad(u: float) -> float:
	return 2.0 * u * u if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 2.0) / 2.0


static func _in_cubic(u: float) -> float:
	return u * u * u


static func _out_cubic(u: float) -> float:
	return 1.0 - pow(1.0 - u, 3.0)


static func _in_out_cubic(u: float) -> float:
	return 4.0 * u * u * u if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 3.0) / 2.0


static func _in_quart(u: float) -> float:
	return u * u * u * u


static func _out_quart(u: float) -> float:
	return 1.0 - pow(1.0 - u, 4.0)


static func _in_out_quart(u: float) -> float:
	return 8.0 * pow(u, 4.0) if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 4.0) / 2.0


static func _in_expo(u: float) -> float:
	return 0.0 if u <= 0.0 else pow(2.0, 10.0 * u - 10.0)


static func _out_expo(u: float) -> float:
	return 1.0 if u >= 1.0 else 1.0 - pow(2.0, -10.0 * u)


static func _in_out_expo(u: float) -> float:
	if u <= 0.0:
		return 0.0
	if u >= 1.0:
		return 1.0
	return pow(2.0, 20.0 * u - 10.0) / 2.0 if u < 0.5 else (2.0 - pow(2.0, -20.0 * u + 10.0)) / 2.0


static func _in_back(u: float) -> float:
	return _BACK_C3 * u * u * u - _BACK_C1 * u * u


static func _out_back(u: float) -> float:
	return 1.0 + _BACK_C3 * pow(u - 1.0, 3.0) + _BACK_C1 * pow(u - 1.0, 2.0)


static func _in_out_back(u: float) -> float:
	if u < 0.5:
		return (pow(2.0 * u, 2.0) * ((_BACK_C2 + 1.0) * 2.0 * u - _BACK_C2)) / 2.0
	return (pow(2.0 * u - 2.0, 2.0) * ((_BACK_C2 + 1.0) * (u * 2.0 - 2.0) + _BACK_C2) + 2.0) / 2.0


static func _in_sine(u: float) -> float:
	return 1.0 - cos(u * PI / 2.0)


static func _out_sine(u: float) -> float:
	return sin(u * PI / 2.0)


static func _in_out_sine(u: float) -> float:
	return -(cos(PI * u) - 1.0) / 2.0
