@tool
class_name CineImpulse
extends RefCounted
## One-off camera shocks fired by game code, VFX or an Event key (DESIGN_CAMERA 5.3).
##
##   CineImpulse.emit(boss.global_position, "impact_heavy", 1.0, 30.0)
##
## Every playing CinePlayer receives it (shake on its output camera, scaled by shake_scale and
## by distance; haptics scaled by haptic_scale). Game cameras outside a sequence can listen:
##
##   CineImpulse.add_listener(func(imp: Dictionary): my_camera_shaker.push(imp))
##   # each frame: CineImpulse.offset_of(imp, now - imp.time, cam.global_position).apply(...)
##
## Impulses depend on when they are fired, not on sequence time: a seek past an Event key that
## fires one does not replay it (a documented non deterministic effect, DESIGN_RUNTIME 4.8).

static var _receivers: Array = []     # WeakRef to CinePlayer
static var _listeners: Array = []     # Callable(impulse: Dictionary)
static var _next_seed := 1


## Fires an impulse at a world position. pattern: a CineShakePattern or a preset name.
## radius: distance where it fades to 0 (0 = no falloff). Returns the impulse dictionary
## {pattern, strength, position, radius, seed, time}.
static func emit(position: Vector3, pattern: Variant, strength := 1.0, radius := 0.0) -> Dictionary:
	var p := CineShakePattern.resolve(pattern)
	if p == null:
		push_warning("CineImpulse: unknown shake pattern '%s'" % str(pattern))
		return {}
	var imp := {
		"pattern": p, "strength": strength, "position": position, "radius": radius,
		"seed": _next_seed, "time": Time.get_ticks_msec() / 1000.0,
	}
	_next_seed += 1
	var alive: Array = []
	for w in _receivers:
		var r: Object = w.get_ref()
		if r != null:
			alive.append(w)
			r.receive_impulse(imp)
	_receivers = alive
	for l in _listeners.duplicate():
		if l.is_valid():
			l.call(imp)
		else:
			_listeners.erase(l)
	return imp


## Length of an impulse in seconds.
static func length_of(imp: Dictionary) -> float:
	var p: CineShakePattern = imp.get("pattern")
	if p == null:
		return 0.0
	return p.length_for(CineShakePattern.DEFAULT_IMPULSE_LENGTH)


## Distance falloff 0..1 of an impulse for a listener at listener_pos (null: no falloff).
static func attenuation(imp: Dictionary, listener_pos: Variant) -> float:
	var radius: float = imp.get("radius", 0.0)
	if radius <= 0.0 or not (listener_pos is Vector3):
		return 1.0
	var d: float = (listener_pos as Vector3).distance_to(imp.get("position", Vector3.ZERO))
	var u := clampf(1.0 - d / radius, 0.0, 1.0)
	return u * u


## Envelope * strength * falloff at `elapsed` seconds after the impulse fired.
static func weight_of(imp: Dictionary, elapsed: float, listener_pos: Variant = null) -> float:
	var p: CineShakePattern = imp.get("pattern")
	if p == null:
		return 0.0
	return p.envelope(elapsed, length_of(imp)) * float(imp.get("strength", 1.0)) * attenuation(imp, listener_pos)


## Camera offset of an impulse `elapsed` seconds after it fired.
static func offset_of(imp: Dictionary, elapsed: float, listener_pos: Variant = null) -> CineShakeOffset:
	var p: CineShakePattern = imp.get("pattern")
	var w := weight_of(imp, elapsed, listener_pos)
	if p == null or w <= 0.0:
		return CineShakeOffset.new()
	return p.sample(elapsed, int(imp.get("seed", 0)), w)


## Players register while they play (CinePlayer does this itself).
static func add_receiver(player: Object) -> void:
	for w in _receivers:
		if w.get_ref() == player:
			return
	_receivers.append(weakref(player))


static func remove_receiver(player: Object) -> void:
	_receivers = _receivers.filter(func(w): return w.get_ref() != null and w.get_ref() != player)


static func add_listener(listener: Callable) -> void:
	if not _listeners.has(listener):
		_listeners.append(listener)


static func remove_listener(listener: Callable) -> void:
	_listeners.erase(listener)


## Forget receivers and listeners (CineRegistry.clear calls this: callables left in static
## variables crash the engine at exit).
static func clear() -> void:
	_receivers.clear()
	_listeners.clear()
