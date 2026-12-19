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


## Index of the key at time t (-1 when none).
func _index_at(t: float) -> int:
	var i := _find_insert(t)
	return i if i < times.size() and absf(times[i] - t) < _EPS else -1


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


# --- curve tools (editor curve view, recording bake) ----------------------------------------------

## Turns the ease segment from key i to i + 1 into the weighted cubic segment that follows it most
## closely: for a grid of handle lengths, the two control heights by least squares on samples of
## the ease; the best pair wins. Key i gets its out slope and weight, key i + 1 its in slope and
## weight, as broken user tangents; the other sides keep their slopes. Returns false when the
## segment is not an ease segment.
func ease_to_cubic(i: int) -> bool:
	if i < 0 or i >= times.size() - 1 or interps[i] != Interp.EASE:
		return false
	var v0 := values[i]
	var v1 := values[i + 1]
	var dt := times[i + 1] - times[i]
	if dt <= _EPS:
		return false
	var keep_in := _slope_in(i)
	var keep_out := _slope_out(i + 1)
	var n := 40
	var target := PackedFloat64Array()
	for k in n + 1:
		target.append(CineRegistry.apply_ease(eases[i], float(k) / n))
	# Normalised segment (x and y in 0..1): handles (a, p) and (1 - b, q).
	var best := [INF, 1.0 / 3.0, 1.0 / 3.0, 0.0, 1.0]
	var steps := 12
	for ia in range(1, steps + 1):
		for ib in range(1, steps + 1):
			var ha := float(ia) / steps
			var hb := float(ib) / steps
			var a11 := 0.0
			var a12 := 0.0
			var a22 := 0.0
			var r1 := 0.0
			var r2 := 0.0
			var ss := PackedFloat64Array()
			for k in n + 1:
				var x := float(k) / n
				var sv := _solve_bezier_x(0.0, ha, 1.0 - hb, 1.0, x)
				ss.append(sv)
				var is_ := 1.0 - sv
				var b1 := 3.0 * is_ * is_ * sv
				var b2 := 3.0 * is_ * sv * sv
				var rest := target[k] - sv * sv * sv
				a11 += b1 * b1
				a12 += b1 * b2
				a22 += b2 * b2
				r1 += b1 * rest
				r2 += b2 * rest
			var det := a11 * a22 - a12 * a12
			if absf(det) < 1e-12:
				continue
			var p := (r1 * a22 - r2 * a12) / det
			var q := (a11 * r2 - a12 * r1) / det
			var err := 0.0
			for k in n + 1:
				err = maxf(err, absf(_bezier(0.0, p, q, 1.0, ss[k]) - target[k]))
			if err < best[0]:
				best = [err, ha, hb, p, q]
	var ha: float = best[1]
	var hb: float = best[2]
	var dv := v1 - v0
	interps[i] = Interp.CUBIC
	eases[i] = ""
	tangent_modes[i] = TangentMode.BREAK
	tan_in[i] = keep_in
	tan_out[i] = float(best[3]) * dv / (ha * dt)
	weight_out[i] = ha * dt
	tangent_modes[i + 1] = TangentMode.BREAK
	tan_in[i + 1] = (1.0 - float(best[4])) * dv / (hb * dt)
	tan_out[i + 1] = keep_out
	weight_in[i + 1] = hb * dt
	return true


## Few keys whose curve stays within `tolerance` of the samples: starts from the first and last
## sample and adds the worst sample as a key until every sample is within the tolerance. Each key
## is cubic with a user tangent from the samples' slope there (one sided at the ends), so straight
## runs need no extra keys. times must be sorted.
static func fit(t_in: PackedFloat64Array, v_in: PackedFloat64Array, tolerance: float) -> CineChannel:
	var c := CineChannel.make()
	var n := t_in.size()
	if n == 0:
		return c
	var put := func(k: int) -> void:
		var lo := maxi(k - 1, 0)
		var hi := mini(k + 1, n - 1)
		var span := t_in[hi] - t_in[lo]
		var m := 0.0 if span <= _EPS else (v_in[hi] - v_in[lo]) / span
		var j := c.add_key(t_in[k], v_in[k], Interp.CUBIC)
		c.set_tangents(j, m, m)
	put.call(0)
	if n > 1:
		put.call(n - 1)
	for _guard in n:
		var worst := tolerance
		var at := -1
		for k in n:
			var e := absf(c.sample(t_in[k]) - v_in[k])
			if e > worst:
				worst = e
				at = k
		if at < 0:
			break
		put.call(at)
	return c


## Reduces the keys between local times a and b (inclusive) to the fewest that stay within
## `tolerance` of the curve as it is now (sampled at every key and between keys). Keys outside
## [a, b] are untouched. Returns the number of keys removed.
func reduce_range(a: float, b: float, tolerance: float) -> int:
	var first := -1
	var last := -1
	for i in times.size():
		if times[i] >= a - _EPS and times[i] <= b + _EPS:
			if first < 0:
				first = i
			last = i
	if first < 0 or last - first < 2:
		return 0
	var ts := PackedFloat64Array()
	var vs := PackedFloat64Array()
	for i in range(first, last):
		var t0 := times[i]
		var t1 := times[i + 1]
		for s in 4:
			var t := lerpf(t0, t1, s / 4.0)
			ts.append(t)
			vs.append(sample(t))
	ts.append(times[last])
	vs.append(values[last])
	var keep_last_interp := interps[last]
	# The sides facing out of the range keep their slopes, so the curve outside does not change.
	var outer_in := _slope_in(first)
	var outer_out := _slope_out(last)
	var before := last - first + 1
	var f := fit(ts, vs, tolerance)
	for i in range(last, first - 1, -1):
		remove_key(i)
	for k in f.key_count():
		var j := add_key(f.times[k], f.values[k], f.interps[k])
		tangent_modes[j] = f.tangent_modes[k]
		tan_in[j] = f.tan_in[k]
		tan_out[j] = f.tan_out[k]
	var fi := _index_at(f.times[0])
	var li := _index_at(f.times[f.key_count() - 1])
	if fi >= 0:
		tangent_modes[fi] = TangentMode.BREAK
		tan_in[fi] = outer_in
	if li >= 0:
		# The last kept key goes on into the keys after b as before.
		interps[li] = keep_last_interp
		tangent_modes[li] = TangentMode.BREAK
		tan_out[li] = outer_out
	return before - f.key_count()
