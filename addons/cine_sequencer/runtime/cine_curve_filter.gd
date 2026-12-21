@tool
class_name CineCurveFilter
extends RefCounted
## Curve filters for the curve editor (DESIGN_RUNTIME 3.6): the Euler filter (rotation keys that
## jump by a turn or flip to the equivalent Euler triple) and smoothing (Gaussian, Butterworth).
## They work on the keys of a channel between two local times (inclusive), next to
## CineChannel.reduce_range. Each returns the number of keys whose value changed.

enum Smooth { GAUSSIAN, BUTTERWORTH }

const _EPS := 1e-6


## Key index range [first, last] of the keys between local times a and b, or [-1, -1].
static func key_span(c: CineChannel, a: float, b: float) -> Vector2i:
	var first := -1
	var last := -1
	for i in c.key_count():
		if c.times[i] >= a - _EPS and c.times[i] <= b + _EPS:
			if first < 0:
				first = i
			last = i
	return Vector2i(first, last)


## The value nearest to `ref` that equals v plus a whole number of periods.
static func nearest_turn(v: float, ref: float, period: float) -> float:
	return v + roundf((ref - v) / period) * period


## Unwraps an angle channel: each key in [a, b] moves by whole periods (360 for degrees, TAU for
## radians) to be the nearest to the key before it. The first key of the range follows the key
## before the range when there is one. Slopes do not change.
static func unwrap(c: CineChannel, a: float, b: float, period := 360.0) -> int:
	var span := key_span(c, a, b)
	if span.x < 0:
		return 0
	var changed := 0
	for i in range(maxi(span.x, 1), span.y + 1):
		var v := nearest_turn(c.values[i], c.values[i - 1], period)
		if absf(v - c.values[i]) > _EPS:
			c.values[i] = v
			changed += 1
	return changed


## Euler filter of a rotation in degrees with the YXZ order of Node3D (x is the middle axis):
## at every key time in [a, b] it picks, of (x, y, z) and the same rotation (180 - x, y + 180,
## z + 180), the one nearest to the key before (after unwrapping each axis by whole turns). The
## three channels need the same key times there; otherwise each one is only unwrapped. A flipped
## key's x slopes change sign. Channels may be null (missing axes count as 0 and are not written).
static func euler_filter(cx: CineChannel, cy: CineChannel, cz: CineChannel, a: float, b: float) -> int:
	var chans := [cx, cy, cz]
	if not _same_times(chans, a, b):
		var n := 0
		for c in chans:
			if c != null:
				n += unwrap(c, a, b, 360.0)
		return n
	var ref: CineChannel = null
	for c in chans:
		if c != null:
			ref = c
			break
	if ref == null:
		return 0
	var span := key_span(ref, a, b)
	if span.x < 0:
		return 0
	var changed := 0
	for i in range(maxi(span.x, 1), span.y + 1):
		var prev := Vector3(_v(cx, i - 1), _v(cy, i - 1), _v(cz, i - 1))
		var cur := Vector3(_v(cx, i), _v(cy, i), _v(cz, i))
		var plain := _near3(cur, prev)
		var flip := _near3(Vector3(180.0 - cur.x, cur.y + 180.0, cur.z + 180.0), prev)
		var flipped := _dist(flip, prev) + 1e-3 < _dist(plain, prev)
		var pick := flip if flipped else plain
		var any := false
		for k in 3:
			var c: CineChannel = chans[k]
			if c != null and absf(c.values[i] - pick[k]) > _EPS:
				c.values[i] = pick[k]
				any = true
		if flipped and cx != null and cx.tangent_modes[i] != CineChannel.TangentMode.AUTO:
			cx.tan_in[i] = -cx.tan_in[i]
			cx.tan_out[i] = -cx.tan_out[i]
		if any:
			changed += 1
	return changed


static func _v(c: CineChannel, i: int) -> float:
	return c.values[i] if c != null else 0.0


static func _near3(v: Vector3, ref: Vector3) -> Vector3:
	return Vector3(nearest_turn(v.x, ref.x, 360.0), nearest_turn(v.y, ref.y, 360.0), nearest_turn(v.z, ref.z, 360.0))


static func _dist(p: Vector3, q: Vector3) -> float:
	return absf(p.x - q.x) + absf(p.y - q.y) + absf(p.z - q.z)


static func _same_times(chans: Array, a: float, b: float) -> bool:
	var ref := PackedFloat64Array()
	var have := false
	for c in chans:
		if c == null:
			continue
		var t := PackedFloat64Array()
		for x in c.times:
			if x >= a - _EPS and x <= b + _EPS:
				t.append(x)
		if not have:
			ref = t
			have = true
			continue
		if t.size() != ref.size():
			return false
		for i in t.size():
			if absf(t[i] - ref[i]) > 1e-4:
				return false
	return have


## Smooths the key values in [a, b] (at least 3 keys). GAUSSIAN: strength is the width (sigma) in
## seconds, a time weighted average of the keys within 3 sigma. BUTTERWORTH: strength is the cutoff
## frequency in Hz, a second order low pass run forward and backward (no lag) over the keys as
## evenly spaced samples (their mean spacing), the ends padded by reflection. The end keys of the
## range stay where they are when keys continue past them, so the curve outside does not move.
## Keys with user / broken tangents get the slope of their new neighbours (user mode).
static func smooth(c: CineChannel, a: float, b: float, kind: Smooth, strength: float) -> int:
	if c.is_discrete():
		return 0
	var span := key_span(c, a, b)
	if span.x < 0 or span.y - span.x < 2 or strength <= 0.0:
		return 0
	var ts := c.times.slice(span.x, span.y + 1)
	var vs := c.values.slice(span.x, span.y + 1)
	var out := _gaussian(ts, vs, strength) if kind == Smooth.GAUSSIAN else _butterworth(ts, vs, strength)
	var pin_first := span.x > 0
	var pin_last := span.y < c.key_count() - 1
	var changed := 0
	for k in out.size():
		if (k == 0 and pin_first) or (k == out.size() - 1 and pin_last):
			continue
		var i := span.x + k
		if absf(c.values[i] - out[k]) > _EPS:
			c.values[i] = out[k]
			changed += 1
	for i in range(span.x, span.y + 1):
		if c.tangent_modes[i] != CineChannel.TangentMode.AUTO:
			var lo := maxi(i - 1, 0)
			var hi := mini(i + 1, c.key_count() - 1)
			var dt := c.times[hi] - c.times[lo]
			var m := 0.0 if dt <= _EPS else (c.values[hi] - c.values[lo]) / dt
			c.set_tangents(i, m, m)
	return changed


static func _gaussian(ts: PackedFloat64Array, vs: PackedFloat64Array, sigma: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(vs.size())
	var reach := sigma * 3.0
	for i in vs.size():
		var sw := 0.0
		var sv := 0.0
		for j in vs.size():
			var d := ts[j] - ts[i]
			if absf(d) > reach:
				continue
			var w := exp(-d * d / (2.0 * sigma * sigma))
			sw += w
			sv += w * vs[j]
		out[i] = sv / sw if sw > 0.0 else vs[i]
	return out


static func _butterworth(ts: PackedFloat64Array, vs: PackedFloat64Array, cutoff: float) -> PackedFloat64Array:
	var n := vs.size()
	var mean_dt := (ts[n - 1] - ts[0]) / float(n - 1)
	if mean_dt <= _EPS:
		return vs.duplicate()
	var fs := 1.0 / mean_dt
	var fc := minf(cutoff, fs * 0.45)
	var k := tan(PI * fc / fs)
	var norm := 1.0 / (1.0 + sqrt(2.0) * k + k * k)
	var b0 := k * k * norm
	var coef := [b0, 2.0 * b0, b0, 2.0 * (k * k - 1.0) * norm, (1.0 - sqrt(2.0) * k + k * k) * norm]
	# Odd reflection at both ends keeps the end values and slopes through the filter's start up.
	var pad := mini(n - 1, 12)
	var x := PackedFloat64Array()
	for i in range(pad, 0, -1):
		x.append(2.0 * vs[0] - vs[i])
	x.append_array(vs)
	for i in range(1, pad + 1):
		x.append(2.0 * vs[n - 1] - vs[n - 1 - i])
	x = _biquad(x, coef)
	x.reverse()
	x = _biquad(x, coef)
	x.reverse()
	return x.slice(pad, pad + n)


static func _biquad(x: PackedFloat64Array, c: Array) -> PackedFloat64Array:
	var y := PackedFloat64Array()
	y.resize(x.size())
	# Start as if the first value had always been there (no step at the start).
	var x1 := x[0]
	var x2 := x[0]
	var y1 := x[0]
	var y2 := x[0]
	for i in x.size():
		var v: float = c[0] * x[i] + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x[i]
		y2 = y1
		y1 = v
		y[i] = v
	return y
