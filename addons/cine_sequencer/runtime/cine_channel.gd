@tool
class_name CineChannel
extends Resource
## One animated scalar: a sorted list of keys and how to interpolate between them.
## Keys live in packed arrays (diff friendly text, fast loading). Key times are section local
## seconds. Vectors and colors are split into one channel per component by the tracks.

enum Interp { CONSTANT, LINEAR, EASE, CUBIC }
enum TangentMode { AUTO, USER, BREAK }
enum ValueType { FLOAT, BOOL, INT, STRING }

const _EPS := 1e-6

@export var value_type: ValueType = ValueType.FLOAT
@export var default_value: float = 0.0
@export var times := PackedFloat64Array()
@export var values := PackedFloat64Array()
## Only for ValueType.STRING (values then holds 0).
@export var strings := PackedStringArray()
## Interpolation from key i to key i + 1.
@export var interps := PackedByteArray()
## Easing preset name per key, used when interps[i] == EASE.
@export var eases := PackedStringArray()
@export var tangent_modes := PackedByteArray()
## Slopes in value per second. Ignored for AUTO keys (computed on the fly).
@export var tan_in := PackedFloat64Array()
@export var tan_out := PackedFloat64Array()
## Weighted tangent lengths in seconds. 0 means the default (a third of the segment), which is
## the plain Hermite curve.
@export var weight_in := PackedFloat64Array()
@export var weight_out := PackedFloat64Array()

var _cache_i := 0


static func make(type: ValueType = ValueType.FLOAT, default := 0.0) -> CineChannel:
	var c := CineChannel.new()
	c.value_type = type
	c.default_value = default
	return c


func key_count() -> int:
	return times.size()


func is_discrete() -> bool:
	return value_type != ValueType.FLOAT


## Inserts a key (or replaces the key at the same time). Discrete channels force CONSTANT.
## Returns the key index.
func add_key(t: float, value: Variant, interp: Interp = Interp.LINEAR, ease_name := "") -> int:
	if is_discrete():
		interp = Interp.CONSTANT
	var fv := 0.0
	var sv := ""
	match value_type:
		ValueType.STRING:
			sv = str(value)
		ValueType.BOOL:
			fv = 1.0 if bool(value) else 0.0
		_:
			fv = float(value)
	var i := _find_insert(t)
	if i < times.size() and absf(times[i] - t) < _EPS:
		values[i] = fv
		if value_type == ValueType.STRING:
			strings[i] = sv
		interps[i] = interp
		eases[i] = ease_name
		return i
	times.insert(i, t)
	values.insert(i, fv)
	if value_type == ValueType.STRING:
		strings.insert(i, sv)
	interps.insert(i, interp)
	eases.insert(i, ease_name)
	tangent_modes.insert(i, TangentMode.AUTO)
	tan_in.insert(i, 0.0)
	tan_out.insert(i, 0.0)
	weight_in.insert(i, 0.0)
	weight_out.insert(i, 0.0)
	return i


func remove_key(i: int) -> void:
	times.remove_at(i)
	values.remove_at(i)
	if value_type == ValueType.STRING:
		strings.remove_at(i)
	interps.remove_at(i)
	eases.remove_at(i)
	tangent_modes.remove_at(i)
	tan_in.remove_at(i)
	tan_out.remove_at(i)
	weight_in.remove_at(i)
	weight_out.remove_at(i)
	_cache_i = 0


## Sets user tangents on key i (slopes in value per second).
func set_tangents(i: int, in_slope: float, out_slope: float, broken := false) -> void:
	tangent_modes[i] = TangentMode.BREAK if broken else TangentMode.USER
	tan_in[i] = in_slope
	tan_out[i] = out_slope if broken else in_slope


## Changes the tangent mode of key i without changing the curve: leaving AUTO keeps the automatic
## slope as the stored one, USER makes both sides the incoming slope.
func set_tangent_mode(i: int, mode: int) -> void:
	if tangent_modes[i] == mode:
		return
	if mode != TangentMode.AUTO:
		var slope_in := _slope_in(i)
		var slope_out := _slope_out(i)
		tan_in[i] = slope_in
		tan_out[i] = slope_out if mode == TangentMode.BREAK else slope_in
	tangent_modes[i] = mode


func _find_insert(t: float) -> int:
	var lo := 0
	var hi := times.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if times[mid] < t - _EPS:
			lo = mid + 1
		else:
			hi = mid
	return lo


## Index of the key at or before t (-1 when t is before the first key).
func segment_index(t: float) -> int:
	var n := times.size()
	if n == 0 or t < times[0]:
		return -1
	if t >= times[n - 1]:
		return n - 1
	var i := clampi(_cache_i, 0, n - 2)
	# Neighbourhood search from the last index first: playback moves forward a little each frame.
	if times[i] <= t and t < times[i + 1]:
		return i
	if i + 2 < n and times[i + 1] <= t and t < times[i + 2]:
		_cache_i = i + 1
		return i + 1
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if times[mid] <= t:
			lo = mid
		else:
			hi = mid
	_cache_i = lo
	return lo


## Float value at t (bool / int return 0 or 1 / the integer as float).
func sample(t: float) -> float:
	var n := times.size()
	if n == 0:
		return default_value
	var i := segment_index(t)
	if i < 0:
		return values[0]
	if i >= n - 1:
		return values[n - 1]
	var t0 := times[i]
	var t1 := times[i + 1]
	var v0 := values[i]
	var v1 := values[i + 1]
	var dt := t1 - t0
	if dt <= _EPS:
		return v1
	var u := (t - t0) / dt
	match interps[i]:
		Interp.CONSTANT:
			return v0
		Interp.LINEAR:
			return lerpf(v0, v1, u)
		Interp.EASE:
			return lerpf(v0, v1, CineRegistry.apply_ease(eases[i], u))
		_:
			return _cubic(i, t, u, dt)


## Value at t with the channel's own type (bool, int, String or float).
func sample_variant(t: float) -> Variant:
	match value_type:
		ValueType.BOOL:
			return sample(t) >= 0.5
		ValueType.INT:
			return int(round(sample(t)))
		ValueType.STRING:
			if strings.is_empty():
				return ""
			return strings[maxi(segment_index(t), 0)]
	return sample(t)


## For interpolating several channels together (quaternion rotation): the key index before t and
## the eased 0..1 progress to the next key, following this channel's interpolation mode.
func segment_alpha(t: float) -> Vector2:
	var n := times.size()
	var i := segment_index(t)
	if n < 2 or i < 0:
		return Vector2(0, 0)
	if i >= n - 1:
		return Vector2(n - 1, 0)
	var dt := times[i + 1] - times[i]
	var u := 0.0 if dt <= _EPS else (t - times[i]) / dt
	match interps[i]:
		Interp.CONSTANT:
			u = 0.0
		Interp.EASE:
			u = CineRegistry.apply_ease(eases[i], u)
		Interp.CUBIC:
			# Normalised cubic progress: the curve between the two values, rescaled to 0..1.
			var dv := values[i + 1] - values[i]
			if absf(dv) > _EPS:
				u = (_cubic(i, t, u, dt) - values[i]) / dv
	return Vector2(i, u)


func _slope_out(i: int) -> float:
	if tangent_modes[i] == TangentMode.AUTO:
		return _auto_slope(i)
	return tan_out[i]


func _slope_in(i: int) -> float:
	if tangent_modes[i] == TangentMode.AUTO:
		return _auto_slope(i)
	return tan_in[i]


## Catmull-Rom slope, flat at the ends and at local extrema (no overshoot past a key).
func _auto_slope(i: int) -> float:
	var n := times.size()
	if i <= 0 or i >= n - 1:
		return 0.0
	var a := values[i - 1]
	var b := values[i]
	var c := values[i + 1]
	if (b - a) * (c - b) <= 0.0:
		return 0.0
	var span := times[i + 1] - times[i - 1]
	if span <= _EPS:
		return 0.0
	return (c - a) / span


func _cubic(i: int, t: float, u: float, dt: float) -> float:
	var v0 := values[i]
	var v1 := values[i + 1]
	var m0 := _slope_out(i)
	var m1 := _slope_in(i + 1)
	var w0 := weight_out[i]
	var w1 := weight_in[i + 1]
	if w0 <= 0.0 and w1 <= 0.0:
		# Hermite.
		var u2 := u * u
		var u3 := u2 * u
		return (2.0 * u3 - 3.0 * u2 + 1.0) * v0 + (u3 - 2.0 * u2 + u) * dt * m0 \
				+ (-2.0 * u3 + 3.0 * u2) * v1 + (u3 - u2) * dt * m1
	# Weighted: 2D Bezier, solve x(s) = t for s.
	if w0 <= 0.0:
		w0 = dt / 3.0
	if w1 <= 0.0:
		w1 = dt / 3.0
	var t0 := times[i]
	var x1 := t0 + w0
	var x2 := t0 + dt - w1
	var y1 := v0 + m0 * w0
	var y2 := v1 - m1 * w1
	var s := _solve_bezier_x(t0, x1, x2, t0 + dt, t)
	var is_ := 1.0 - s
	return is_ * is_ * is_ * v0 + 3.0 * is_ * is_ * s * y1 + 3.0 * is_ * s * s * y2 + s * s * s * v1


static func _bezier(a: float, b: float, c: float, d: float, s: float) -> float:
	var is_ := 1.0 - s
	return is_ * is_ * is_ * a + 3.0 * is_ * is_ * s * b + 3.0 * is_ * s * s * c + s * s * s * d


static func _solve_bezier_x(a: float, b: float, c: float, d: float, x: float) -> float:
	var lo := 0.0
	var hi := 1.0
	var s := (x - a) / maxf(d - a, _EPS)
	for _k in 32:
		var xs := _bezier(a, b, c, d, s)
		if absf(xs - x) < 1e-7:
			return s
		if xs < x:
			lo = s
		else:
			hi = s
		s = (lo + hi) * 0.5
	return s
