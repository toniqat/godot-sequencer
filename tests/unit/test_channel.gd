extends "res://tests/test_base.gd"
## Key interpolation (DESIGN_RUNTIME 3.6).


func _chan(interp: CineChannel.Interp, ease_name := "") -> CineChannel:
	var c := CineChannel.new()
	c.add_key(0.0, 0.0, interp, ease_name)
	c.add_key(2.0, 10.0, interp, ease_name)
	return c


func test_empty_and_clamp() -> void:
	var c := CineChannel.make(CineChannel.ValueType.FLOAT, 3.0)
	near(c.sample(1.0), 3.0, 1e-9, "empty -> default")
	c = _chan(CineChannel.Interp.LINEAR)
	near(c.sample(-1.0), 0.0, 1e-9, "before first key")
	near(c.sample(5.0), 10.0, 1e-9, "after last key")


func test_constant_linear_ease() -> void:
	near(_chan(CineChannel.Interp.CONSTANT).sample(1.9), 0.0, 1e-9, "constant holds")
	near(_chan(CineChannel.Interp.LINEAR).sample(0.5), 2.5, 1e-9, "linear")
	near(_chan(CineChannel.Interp.EASE, "in_out_quad").sample(0.5), 10.0 * 0.125, 1e-9, "ease in_out_quad u=.25")
	near(_chan(CineChannel.Interp.EASE, "in_out").sample(1.0), 5.0, 1e-9, "in_out alias midpoint")


func test_cubic_hermite() -> void:
	var c := _chan(CineChannel.Interp.CUBIC)
	# Auto tangents are flat at the end keys: smoothstep.
	var u := 0.25
	near(c.sample(0.5), 10.0 * (3.0 * u * u - 2.0 * u * u * u), 1e-9, "flat ends = smoothstep")
	# User tangents: slope 5 (= linear) on both keys gives a straight line.
	c.set_tangents(0, 5.0, 5.0)
	c.set_tangents(1, 5.0, 5.0)
	near(c.sample(0.5), 2.5, 1e-9, "user tangents matching the line")


func test_weighted_default_equals_hermite() -> void:
	var a := _chan(CineChannel.Interp.CUBIC)
	a.set_tangents(0, 3.0, 3.0)
	a.set_tangents(1, -1.0, -1.0)
	var b := a.duplicate(true)
	b.weight_out[0] = 2.0 / 3.0
	b.weight_in[1] = 2.0 / 3.0
	for i in 21:
		var t := i * 0.1
		near(b.sample(t), a.sample(t), 1e-5, "weighted dt/3 == hermite at %.1f" % t)


func test_auto_slope_no_overshoot() -> void:
	var c := CineChannel.new()
	c.add_key(0.0, 0.0, CineChannel.Interp.CUBIC)
	c.add_key(1.0, 1.0, CineChannel.Interp.CUBIC)
	c.add_key(2.0, 1.0, CineChannel.Interp.CUBIC)
	for i in 21:
		ok(c.sample(i * 0.1) <= 1.0 + 1e-9, "no overshoot at %.1f" % (i * 0.1))


func test_discrete_types() -> void:
	var s := CineChannel.make(CineChannel.ValueType.STRING)
	s.add_key(0.0, "a")
	s.add_key(1.0, "b")
	eq(s.sample_variant(0.99), "a", "string before")
	eq(s.sample_variant(1.0), "b", "string at key")
	var b := CineChannel.make(CineChannel.ValueType.BOOL)
	b.add_key(0.0, false, CineChannel.Interp.LINEAR)
	b.add_key(1.0, true)
	eq(b.sample_variant(0.9), false, "bool is constant even when asked linear")
	eq(b.sample_variant(1.0), true, "bool at key")


func test_insert_replace_and_random_access() -> void:
	var c := CineChannel.new()
	for t in [3.0, 1.0, 2.0, 0.0]:
		c.add_key(t, t * 10.0)
	eq(c.times, PackedFloat64Array([0.0, 1.0, 2.0, 3.0]), "sorted")
	c.add_key(2.0, 99.0)
	eq(c.key_count(), 4, "same time replaces")
	near(c.sample(2.0), 99.0, 1e-9, "replaced value")
	# Index cache must not break random access.
	for t in [2.5, 0.5, 2.9, 0.1, 1.5]:
		var i := int(floor(t))
		var expect := lerpf(c.values[i], c.values[i + 1], t - i)
		near(c.sample(t), expect, 1e-9, "random access %.1f" % t)
