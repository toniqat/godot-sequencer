@tool
class_name CineTimeWarp
extends RefCounted
## The clock of a sequence played as a subsequence (DESIGN_RUNTIME 4.7, 5): its master Time tracks
## with scope "sequence" set how fast its time t runs against its clock c (dt / dc = scale(t), the
## same rule CinePlayer integrates for the root). The section of the parent gives the clock
## (clip_in + (parent t - start) * rate, so clip_in is in clock seconds); this maps the clock to
## the sequence time and back.
##
## A table of the clock at sequence times (even steps plus the places the scale may jump; the
## midpoint of each step), linear in between, monotonic because the scale is at least MIN_SCALE. Outside [0, length] the clock
## extends with the scale at the ends. A sequence without such a track is the identity.
## CineSequence.time_warp() keeps one and rebuilds it when the Time tracks change (fingerprint).

## The lowest scale a Time track gives (scope "sequence"): 0 would stop the time for good.
const MIN_SCALE := 0.01
const _SAMPLES_PER_FRAME := 2
const _MIN_SAMPLES := 16
const _MAX_SAMPLES := 8192

var identity := true
var fingerprint := 0
var length := 0.0
## Sequence times (sorted, from 0 to length) and the clock at each.
var _t := PackedFloat64Array()
var _clock := PackedFloat64Array()
var _scale_start := 1.0
var _scale_end := 1.0


## The Time tracks (scope "sequence", enabled, in no disabled folder) of seq's master tracks.
static func time_tracks(seq: CineSequence) -> Array:
	var out: Array = []
	if seq == null:
		return out
	for t in seq.master_tracks:
		if t is CineTimeTrack and t.enabled and t.scope == "sequence":
			out.append(t)
	if not out.is_empty() and not seq.folders.is_empty():
		var chains := seq.folder_chains()
		out = out.filter(func(t): return chains.get(t, []).all(func(f): return f.enabled))
	return out


## The scale of seq's time at its time t: the product of its Time tracks, at least MIN_SCALE.
static func scale_of(seq: CineSequence, t: float) -> float:
	return _scale(time_tracks(seq), t)


static func _scale(tracks: Array, t: float) -> float:
	if tracks.is_empty():
		return 1.0
	var s := 1.0
	for tr: CineTimeTrack in tracks:
		s *= tr.scale_at(t)
	return maxf(s, MIN_SCALE)


## What the warp of seq depends on (0 without Time tracks).
static func fingerprint_of(seq: CineSequence) -> int:
	var tracks := time_tracks(seq)
	if tracks.is_empty():
		return 0
	var parts: Array = [seq.length, seq.fps]
	for tr: CineTimeTrack in tracks:
		parts.append(tr.get_instance_id())
		for s in tr.sections:
			if s == null:
				continue
			parts.append([s.start, s.end, s.row, s.pre, s.post, s.clip_in, s.rate, s.blend, s.ease_in,
					s.ease_out, s.ease_in_curve, s.ease_out_curve])
			var c: CineChannel = s.channels.get(&"scale")
			if c != null:
				parts.append([c.default_value, c.times, c.values, c.interps, c.eases, c.tangent_modes,
						c.tan_in, c.tan_out, c.weight_in, c.weight_out])
	var h := hash(parts)
	return h if h != 0 else 1


static func build(seq: CineSequence) -> CineTimeWarp:
	var w := CineTimeWarp.new()
	w.fingerprint = fingerprint_of(seq)
	w.length = maxf(seq.length, 0.0) if seq != null else 0.0
	if w.fingerprint == 0:
		return w
	var tracks := time_tracks(seq)
	w.identity = false
	# Even steps plus every place the scale may jump (section edges, ease edges, key times), so a
	# constant scale between two of them is integrated exactly (midpoint of each step).
	var n := clampi(int(ceilf(w.length * maxi(seq.fps, 1) * _SAMPLES_PER_FRAME)), _MIN_SAMPLES, _MAX_SAMPLES)
	var pts: Array[float] = []
	for i in n + 1:
		pts.append(w.length * i / n)
	for tr: CineTimeTrack in tracks:
		for sec in tr.sections:
			if sec == null:
				continue
			pts.append_array([sec.start, sec.end, sec.start + sec.ease_in, sec.end - sec.ease_out])
			var c: CineChannel = sec.channels.get(&"scale")
			if c != null and absf(sec.rate) > 1e-9:
				for k in c.times:
					pts.append(sec.start + (k - sec.clip_in) / sec.rate)
	pts = pts.filter(func(x: float) -> bool: return x >= 0.0 and x <= w.length)
	pts.sort()
	var acc := 0.0
	w._t.append(0.0)
	w._clock.append(0.0)
	for i in range(1, pts.size()):
		var t0: float = w._t[w._t.size() - 1]
		var t1: float = pts[i]
		if t1 - t0 < 1e-9:
			continue
		acc += (t1 - t0) / _scale(tracks, (t0 + t1) * 0.5)
		w._t.append(t1)
		w._clock.append(acc)
	w._scale_start = _scale(tracks, 0.0)
	w._scale_end = _scale(tracks, w.length)
	return w


## Clock at sequence time t.
func clock_of(t: float) -> float:
	if identity:
		return t
	if t <= 0.0:
		return t / _scale_start
	var last := _t.size() - 1
	if t >= length or last < 1:
		return _clock[last] + (t - length) / _scale_end
	var i := clampi(_t.bsearch(t, true) - 1, 0, last - 1)
	var u := (t - _t[i]) / (_t[i + 1] - _t[i])
	return lerpf(_clock[i], _clock[i + 1], u)


## Sequence time at clock c.
func time_of(c: float) -> float:
	if identity:
		return c
	if c <= 0.0:
		return c * _scale_start
	var last := _clock.size() - 1
	if c >= _clock[last] or last < 1:
		return length + (c - _clock[last]) * _scale_end
	var i := clampi(_clock.bsearch(c, true) - 1, 0, last - 1)
	var u := (c - _clock[i]) / (_clock[i + 1] - _clock[i])
	return lerpf(_t[i], _t[i + 1], u)


## Clock length of the whole sequence (the period of a looping section).
func clock_length() -> float:
	return length if identity else _clock[_clock.size() - 1]
