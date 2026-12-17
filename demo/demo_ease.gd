@tool
extends RefCounted
## The demo project's own easing functions. Its code cutscenes use them directly, and
## demo_register.gd registers them with CineRegistry under the same names, so a sequence key with
## ease "smooth" follows exactly the curve the code used (DESIGN_RUNTIME 3.6).

const NAMES := ["smooth", "snap"]


## Smoothstep.
static func smooth(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


## Fast start, long settle (quintic out).
static func snap(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 5.0)


static func apply(ease_name: String, u: float) -> float:
	match ease_name:
		"smooth":
			return smooth(u)
		"snap":
			return snap(u)
	return clampf(u, 0.0, 1.0)
