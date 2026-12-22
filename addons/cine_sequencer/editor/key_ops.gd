@tool
extends RefCounted
## Key level helpers for the editor: read, insert, move and remove keys of a CineChannel with every
## per key field (interpolation, ease, tangents, weights), and the item keys of a section.
## Pure data code (no editor API), unit tested. Editor only, no class_name.

const EPS := 1e-6


## Every field of key i.
static func key_record(c: CineChannel, i: int) -> Dictionary:
	return {
		"t": c.times[i],
		"v": c.values[i],
		"s": c.strings[i] if c.value_type == CineChannel.ValueType.STRING and i < c.strings.size() else "",
		"interp": c.interps[i],
		"ease": c.eases[i],
		"tmode": c.tangent_modes[i],
		"tin": c.tan_in[i],
		"tout": c.tan_out[i],
		"win": c.weight_in[i],
		"wout": c.weight_out[i],
	}


## Inserts a key from a record (replaces a key at the same time). Returns its index.
static func insert_record(c: CineChannel, rec: Dictionary) -> int:
	var value: Variant = rec.get("s", "") if c.value_type == CineChannel.ValueType.STRING else rec.get("v", 0.0)
	var i := c.add_key(float(rec.t), value, int(rec.get("interp", CineChannel.Interp.LINEAR)), str(rec.get("ease", "")))
	if c.value_type != CineChannel.ValueType.STRING:
		c.values[i] = float(rec.get("v", 0.0))
	c.tangent_modes[i] = int(rec.get("tmode", CineChannel.TangentMode.AUTO))
	c.tan_in[i] = float(rec.get("tin", 0.0))
	c.tan_out[i] = float(rec.get("tout", 0.0))
	c.weight_in[i] = float(rec.get("win", 0.0))
	c.weight_out[i] = float(rec.get("wout", 0.0))
	return i


## Index of the key at local time t (-1 when none).
static func find_key(c: CineChannel, t: float, eps := 1e-4) -> int:
	# The times are sorted: the first one not before t - eps, or none.
	var i := c.times.bsearch(t - eps)
	return i if i < c.times.size() and absf(c.times[i] - t) <= eps else -1


## Moves the keys at the given local times by dt. Keys landing on another key replace it.
## Returns the new times (same order as `at`).
static func move_keys(c: CineChannel, at: Array, dt: float) -> Array:
	var recs: Array = []
	var idx: Array = []
	for t in at:
		var i := find_key(c, float(t))
		if i >= 0 and not idx.has(i):
			idx.append(i)
			recs.append(key_record(c, i))
	idx.sort()
	for k in range(idx.size() - 1, -1, -1):
		c.remove_key(idx[k])
	var out: Array = []
	for r in recs:
		r.t = float(r.t) + dt
		insert_record(c, r)
		out.append(r.t)
	return out


static func remove_keys(c: CineChannel, at: Array) -> void:
	var idx: Array = []
	for t in at:
		var i := find_key(c, float(t))
		if i >= 0 and not idx.has(i):
			idx.append(i)
	idx.sort()
	for k in range(idx.size() - 1, -1, -1):
		c.remove_key(idx[k])


## Sets the interpolation (and ease preset) of the keys at the given local times. tangent: the
## CineChannel.TangentMode of a cubic key (auto by default; user / break keep the current slopes).
static func set_interp(c: CineChannel, at: Array, interp: int, ease_name := "",
		tangent: int = CineChannel.TangentMode.AUTO) -> void:
	for t in at:
		var i := find_key(c, float(t))
		if i < 0:
			continue
		if c.is_discrete():
			c.interps[i] = CineChannel.Interp.CONSTANT
			continue
		c.interps[i] = interp
		if interp == CineChannel.Interp.EASE:
			c.eases[i] = ease_name if ease_name != "" else (c.eases[i] if c.eases[i] != "" else "in_out")
		if interp == CineChannel.Interp.CUBIC:
			c.set_tangent_mode(i, tangent)


## Sorted unique key times over the given channels (local seconds).
static func union_times(channels: Array) -> PackedFloat64Array:
	var all := PackedFloat64Array()
	for c in channels:
		if c != null:
			all.append_array(c.times)
	all.sort()
	var out := PackedFloat64Array()
	var last := -INF
	for t in all:
		if t - last > 1e-4:
			out.append(t)
			last = t
	return out


static func has_time(arr, t: float, eps := 1e-4) -> bool:
	for x in arr:
		if absf(float(x) - t) <= eps:
			return true
	return false


# --- item keys (events, poses) ---------------------------------------------------------------------

static func find_item(s: CineSection, t: float, eps := 1e-4) -> int:
	for i in s.items.size():
		if absf(float(s.items[i].get("t", 0.0)) - t) <= eps:
			return i
	return -1


static func move_items(s: CineSection, at: Array, dt: float) -> Array:
	var moved: Array = []
	var idx: Array = []
	for t in at:
		var i := find_item(s, float(t))
		if i >= 0 and not idx.has(i):
			idx.append(i)
	idx.sort()
	for k in range(idx.size() - 1, -1, -1):
		moved.append(s.items[idx[k]].duplicate(true))
		s.items.remove_at(idx[k])
	moved.reverse()
	var out: Array = []
	for it in moved:
		it["t"] = float(it.get("t", 0.0)) + dt
		s.add_item(it)
		out.append(it.t)
	return out


static func remove_items(s: CineSection, at: Array) -> void:
	var idx: Array = []
	for t in at:
		var i := find_item(s, float(t))
		if i >= 0 and not idx.has(i):
			idx.append(i)
	idx.sort()
	for k in range(idx.size() - 1, -1, -1):
		s.items.remove_at(idx[k])


# --- time conversion ------------------------------------------------------------------------------

## Sequence time of a section local time.
static func to_seq(s: CineSection, local_t: float) -> float:
	var r := s.rate if absf(s.rate) > 1e-9 else 1.0
	return s.start + (local_t - s.clip_in) / r


static func to_local(s: CineSection, seq_t: float) -> float:
	return s.local_time(seq_t)
