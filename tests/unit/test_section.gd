extends "res://tests/test_base.gd"
## Section local time, extrapolation, ease weights and the mixer (DESIGN_RUNTIME 3.4, 4.3).


func test_local_time() -> void:
	var s := CineSection.make(2.0, 4.0)
	s.clip_in = 1.0
	s.rate = 2.0
	near(s.local_time(3.0), 3.0, 1e-9, "clip_in + (t - start) * rate")
	ok(is_nan(s.active_local_time(1.0)), "inactive before (pre none)")
	ok(is_nan(s.active_local_time(5.0)), "inactive after (post none)")


func test_extrapolation() -> void:
	var s := CineSection.make(1.0, 3.0)
	s.pre = CineSection.Extrap.HOLD
	s.post = CineSection.Extrap.LOOP
	near(s.active_local_time(0.0), 0.0, 1e-9, "hold before")
	near(s.active_local_time(3.5), 0.5, 1e-9, "loop after")
	s.post = CineSection.Extrap.PINGPONG
	near(s.active_local_time(3.5), 1.5, 1e-9, "pingpong after")
	near(s.active_local_time(5.5), 0.5, 1e-9, "pingpong second pass")


func test_ease_weights() -> void:
	var s := CineSection.make(0.0, 4.0)
	s.ease_in = 1.0
	s.ease_out = 2.0
	near(s.weight_at(0.5), 0.5, 1e-9, "ease in linear")
	near(s.weight_at(2.0), 1.0, 1e-9, "full")
	near(s.weight_at(3.0), 0.5, 1e-9, "ease out linear")
	s.ease_in_curve = "in_quad"
	near(s.weight_at(0.5), 0.25, 1e-9, "ease in curve")


func _sec(s: float, e: float, value: float, blend := CineSection.Blend.ABSOLUTE) -> CineSection:
	var sec := CineSection.make(s, e)
	sec.blend = blend
	sec.ensure_channel(&"value").add_key(0.0, value)
	return sec


func test_mix_absolute_overlap() -> void:
	var tr := CinePropertyTrack.new()
	var a := tr.add_section(_sec(0.0, 4.0, 10.0))
	var b := tr.add_section(_sec(2.0, 6.0, 20.0))
	b.row = 1
	a.ease_out = 2.0
	b.ease_in = 2.0
	# t = 3: a weight .5, b weight .5 -> average 15.
	near(tr.mix(tr.active_at(3.0), &"value", 0.0), 15.0, 1e-9, "crossfade")
	near(tr.mix(tr.active_at(1.0), &"value", 0.0), 10.0, 1e-9, "a only")


func test_mix_base_fill_additive_relative() -> void:
	var tr := CinePropertyTrack.new()
	var a := tr.add_section(_sec(0.0, 4.0, 10.0))
	a.ease_in = 2.0
	near(tr.mix(tr.active_at(1.0), &"value", 2.0), 6.0, 1e-9, "missing weight filled with base")
	var add := tr.add_section(_sec(0.0, 4.0, 1.5, CineSection.Blend.ADDITIVE))
	add.row = 1
	near(tr.mix(tr.active_at(3.0), &"value", 2.0), 11.5, 1e-9, "additive on top")
	tr.sections.erase(add)
	# Relative: offset from the result at the section start (a at t=1 -> 6 with base 2).
	var rel := tr.add_section(_sec(1.0, 4.0, 3.0, CineSection.Blend.RELATIVE))
	rel.row = 1
	# t = 3: a (w 1) = 10 and rel (w 1) = 6 + 3 = 9 -> average 9.5.
	near(tr.mix(tr.active_at(3.0), &"value", 2.0), 9.5, 1e-9, "relative")
