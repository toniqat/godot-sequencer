extends "res://tests/test_base.gd"
## Curve filters (CineCurveFilter): unwrap, the Euler filter (turns and the YXZ flip, the same
## rotation after), Gaussian and Butterworth smoothing (noise reduced, ends pinned when keys go
## on, user tangents follow), and the curve commands with undo.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")
const Selection := preload("res://addons/cine_sequencer/editor/selection.gd")

var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()


func after_each() -> void:
	ur.free()
	super.after_each()


static func _chan(vals: Array, dt := 1.0 / 30.0) -> CineChannel:
	var c := CineChannel.make()
	for i in vals.size():
		c.add_key(i * dt, float(vals[i]), CineChannel.Interp.LINEAR)
	return c


static func _basis(e: Vector3) -> Basis:
	return Basis.from_euler(e * (PI / 180.0), EULER_ORDER_YXZ)


func test_unwrap_turns() -> void:
	var c := _chan([170.0, -175.0, -160.0, 190.0 - 360.0 * 2.0])
	var n := CineCurveFilter.unwrap(c, 0.0, 10.0, 360.0)
	eq(n, 3, "three keys moved")
	near(c.values[1], 185.0, 1e-9, "crossed 180 forward")
	near(c.values[2], 200.0, 1e-9, "follows")
	near(c.values[3], 190.0, 1e-9, "two turns back")
	var r := _chan([0.0, TAU - 0.1])
	CineCurveFilter.unwrap(r, 0.0, 10.0, TAU)
	near(r.values[1], -0.1, 1e-9, "radians")


func test_unwrap_range_only() -> void:
	var c := _chan([0.0, 350.0, 700.0, 10.0])
	CineCurveFilter.unwrap(c, 1.0 / 30.0, 2.0 / 30.0, 360.0)
	near(c.values[1], -10.0, 1e-9, "first of the range follows the key before")
	near(c.values[2], -20.0, 1e-9, "in range")
	near(c.values[3], 10.0, 1e-9, "after the range untouched")


func test_euler_flip_same_rotation() -> void:
	# A rotation crossing x = 90 written the other way: (x, y, z) then (180 - x, y + 180, z + 180).
	var ex := [80.0, 85.0, 180.0 - 89.0, 180.0 - 84.0]
	var ey := [10.0, 12.0, 14.0 + 180.0, 16.0 + 180.0 - 360.0]
	var ez := [5.0, 6.0, 7.0 + 180.0, 8.0 + 180.0]
	var cx := _chan(ex)
	var cy := _chan(ey)
	var cz := _chan(ez)
	var before: Array = []
	for i in 4:
		before.append(_basis(Vector3(cx.values[i], cy.values[i], cz.values[i])))
	var n := CineCurveFilter.euler_filter(cx, cy, cz, 0.0, 10.0)
	ok(n >= 2, "flipped keys changed (%d)" % n)
	for i in 4:
		var now := _basis(Vector3(cx.values[i], cy.values[i], cz.values[i]))
		ok(now.is_equal_approx(before[i]), "same rotation at key %d" % i)
	near(cx.values[2], 89.0, 1e-6, "x back on its side")
	near(cy.values[2], 14.0, 1e-6, "y continuous")
	near(cz.values[3], 8.0, 1e-6, "z continuous")
	ok(absf(cy.values[3] - cy.values[2]) < 5.0, "no turn between keys")


func test_euler_flip_tangent_sign() -> void:
	var cx := _chan([80.0, 180.0 - 85.0])
	var cy := _chan([0.0, 180.0])
	var cz := _chan([0.0, 180.0])
	cx.set_tangents(1, -30.0, -30.0)
	CineCurveFilter.euler_filter(cx, cy, cz, 0.0, 10.0)
	near(cx.values[1], 85.0, 1e-6, "flipped")
	near(cx.tan_in[1], 30.0, 1e-9, "x slope turned")


func test_euler_mixed_times_unwraps_only() -> void:
	var cx := _chan([0.0, 350.0])
	var cy := _chan([0.0, 10.0, 370.0])
	var n := CineCurveFilter.euler_filter(cx, cy, null, 0.0, 10.0)
	eq(n, 2, "each axis unwrapped")
	near(cx.values[1], -10.0, 1e-9, "x")
	near(cy.values[2], 10.0, 1e-9, "y")


func _noisy(count: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(sin(i * 0.1) + (0.3 if i % 2 == 0 else -0.3))
	return out


func _roughness(c: CineChannel) -> float:
	var r := 0.0
	for i in range(1, c.key_count() - 1):
		r += absf(c.values[i - 1] - 2.0 * c.values[i] + c.values[i + 1])
	return r


func test_gaussian_reduces_noise() -> void:
	var c := _chan(_noisy(60))
	var r0 := _roughness(c)
	var n := CineCurveFilter.smooth(c, 0.0, 10.0, CineCurveFilter.Smooth.GAUSSIAN, 2.0 / 30.0)
	ok(n > 50, "keys changed (%d)" % n)
	ok(_roughness(c) < r0 * 0.2, "smoother (%f < %f)" % [_roughness(c), r0])
	near(c.values[30], sin(3.0), 0.1, "follows the signal")


func test_butterworth_reduces_noise() -> void:
	var c := _chan(_noisy(90))
	var r0 := _roughness(c)
	CineCurveFilter.smooth(c, 0.0, 10.0, CineCurveFilter.Smooth.BUTTERWORTH, 2.0)
	ok(_roughness(c) < r0 * 0.2, "smoother (%f < %f)" % [_roughness(c), r0])
	for i in range(10, 80, 10):
		near(c.values[i], sin(i * 0.1), 0.12, "no lag at key %d" % i)
	var flat := _chan([2.0, 2.0, 2.0, 2.0, 2.0])
	CineCurveFilter.smooth(flat, 0.0, 10.0, CineCurveFilter.Smooth.BUTTERWORTH, 1.0)
	near(flat.values[2], 2.0, 1e-9, "a constant stays")


func test_smooth_pins_range_ends() -> void:
	var c := _chan([0.0, 5.0, -5.0, 5.0, -5.0, 0.0])
	var dt := 1.0 / 30.0
	CineCurveFilter.smooth(c, dt, 4.0 * dt, CineCurveFilter.Smooth.GAUSSIAN, dt)
	near(c.values[1], 5.0, 1e-9, "first of the range kept (keys before)")
	near(c.values[4], -5.0, 1e-9, "last of the range kept (keys after)")
	ok(absf(c.values[2]) < 5.0, "inside smoothed")
	near(c.values[0], 0.0, 1e-9, "outside untouched")
	var u := _chan([0.0, 4.0, 0.0, 4.0])
	u.set_tangents(1, 99.0, 99.0)
	CineCurveFilter.smooth(u, 0.0, 10.0, CineCurveFilter.Smooth.GAUSSIAN, dt)
	var m := (u.values[2] - u.values[0]) / (2.0 * dt)
	near(u.tan_in[1], m, 1e-6, "user tangent follows the new neighbours")
	eq(CineCurveFilter.smooth(_chan([1.0, 2.0]), 0.0, 1.0, CineCurveFilter.Smooth.GAUSSIAN, 1.0), 0, "two keys: nothing")


func test_commands_with_undo() -> void:
	var b := CineBuilder.new(2.0, 30)
	var box := b.possess("box", {path = "Box"})
	var tb := b.transform(box)
	tb.rot_key(0.0, Vector3(0, 170, 0)).rot_key(0.5, Vector3(0, -175, 0)).rot_key(1.0, Vector3(0, -160, 0))
	tb.pos_key(0.0, Vector3.ZERO).pos_key(0.5, Vector3(3, 0, 0)).pos_key(1.0, Vector3.ZERO)
	var seq := b.build()
	var cmd := Commands.new(ur, seq)
	var tr: CineTrack = seq.bindings[0].tracks[0]
	var s: CineSection = tr.sections[0]
	var keys := [Selection.key(tr, s, 0.0), Selection.key(tr, s, 0.5), Selection.key(tr, s, 1.0)]
	var cy: CineChannel = s.channels[&"rot.y"]
	var n := cmd.euler_filter_keys(keys)
	ok(n >= 2, "keys changed (%d)" % n)
	near(cy.values[1], 185.0, 1e-6, "unwrapped")
	near((s.channels[&"loc.x"] as CineChannel).values[1], 3.0, 1e-9, "position not an angle")
	ur.undo()
	near(cy.values[1], -175.0, 1e-6, "undo")
	var lx: CineChannel = s.channels[&"loc.x"]
	var n2 := cmd.smooth_keys([Selection.key(tr, s, 0.0, &"loc.x"), Selection.key(tr, s, 1.0, &"loc.x")],
			CineCurveFilter.Smooth.GAUSSIAN, 0.5)
	ok(n2 > 0, "smoothed")
	ok(lx.values[1] < 3.0, "peak lowered")
	eq((s.channels[&"loc.y"] as CineChannel).values.size(), 3, "other channel untouched")
	ur.undo()
	near(lx.values[1], 3.0, 1e-9, "undo smooth")
	eq(Commands.angle_period(tr, &"rot.x"), 360.0, "transform rotation degrees")
	var pt := CinePropertyTrack.new()
	pt.property = NodePath("rotation")
	eq(Commands.angle_period(pt, &"y"), TAU, "rotation radians")
	pt.property = NodePath("rotation_degrees")
	eq(Commands.angle_period(pt, &"y"), 360.0, "rotation_degrees")
	pt.property = NodePath("position")
	eq(Commands.angle_period(pt, &"y"), 0.0, "not an angle")
