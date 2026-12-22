extends "res://tests/test_base.gd"
## Camera noise, Shake track, impulses and haptics (DESIGN_CAMERA 5).

const DT := 1.0 / 30.0
const CAM_XF := Transform3D(Basis.IDENTITY, Vector3(0, 2, 6))

var out_cam: Camera3D
var requests: Array = []


func before_each() -> void:
	out_cam = add_node(Camera3D.new(), "OutCam")
	requests.clear()


## 4 s: one cut to cam (0..4), an impact_heavy shake of cam 1.0..1.6 linked to haptics, a pulse at 2.0,
## a rumble 3.0..3.5. noise: handheld on cam over the whole cut.
func _build(noise := false, shake := true) -> CineSequence:
	var b := CineBuilder.new(4.0, 30)
	var cam := b.spawn_camera("cam", {"fov": 50.0, "transform": CAM_XF})
	b.cut(0.0, cam)
	if shake:
		b.shake(cam, 1.0, 1.6, "impact_heavy", {"haptic": 1.0})
	if noise:
		b.noise(cam, 0.0, 4.0, "handheld_normal")
	b.haptic_pulse(2.0, "heavy")
	b.haptic_rumble(3.0, 3.5, 0.4, 0.2)
	return b.build()


func _player(seq: CineSequence) -> CinePlayer:
	var p := make_player(seq)
	p.output_camera = out_cam
	p.haptic_sink = func(r: Dictionary): requests.append([p.time, r])
	return p


## Output camera transform after playing from 0 to t at a fixed step.
func _play_to(p: CinePlayer, t: float) -> Transform3D:
	p.play()
	while p.is_playing() and p.time < t - 1e-6:
		p.advance(minf(DT, t - p.time))
	return out_cam.global_transform


func test_noise_function() -> void:
	near(CineShakeLayer.noise1(3, 5.0), 0.0, 1e-9, "zero at integers")
	near(CineShakeLayer.noise1(3, 5.37), CineShakeLayer.noise1(3, 5.37), 0.0, "same seed, same value")
	ok(not is_equal_approx(CineShakeLayer.noise1(3, 5.37), CineShakeLayer.noise1(4, 5.37)), "seed changes it")
	var lo := 1.0
	var hi := -1.0
	for i in 2000:
		var v := CineShakeLayer.noise1(7, i * 0.0137)
		lo = minf(lo, v)
		hi = maxf(hi, v)
	ok(lo >= -1.0 and hi <= 1.0, "in -1..1 (%f, %f)" % [lo, hi])
	ok(hi - lo > 0.5, "has range")
	for n in CineNoiseProfile.PRESETS:
		ok(CineNoiseProfile.preset(n) != null, "noise preset " + n)
	for n in CineShakePattern.SHAKE_PRESETS:
		ok(CineShakePattern.shake_preset(n) != null, "shake preset " + n)
	ok(CineShakePattern.shake_preset("nope") == null, "unknown preset")


func test_envelope() -> void:
	var p := CineShakePattern.new()
	p.duration = 1.0
	p.blend_in = 0.0
	p.blend_out = 0.0
	p.decay = 1.0
	near(p.envelope(0.0, 1.0), 1.0, 1e-9, "start")
	near(p.envelope(0.5, 1.0), 0.5, 1e-9, "linear decay")
	near(p.envelope(1.5, 1.0), 0.0, 1e-9, "after the end")
	p.decay = 0.0
	p.blend_in = 0.2
	near(p.envelope(0.1, 1.0), 0.5, 1e-9, "blend in")


func test_shake_moves_camera_only_in_section() -> void:
	var p := _player(_build())
	p.seek(0.5)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "before the shake")
	p.seek(1.13)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "shaken inside the section")
	p.seek(2.0)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "after the shake")
	p.abort()


## Two cameras, a shake on a over 0..4, cut from a to b at 2 s with a 1 s blend.
func _two_cams(blend: float) -> CinePlayer:
	var b := CineBuilder.new(4.0, 30)
	var one := b.spawn_camera("one", {"transform": CAM_XF})
	var two := b.spawn_camera("two", {"transform": CAM_XF})
	b.cut(0.0, one)
	b.cut(2.0, two).blend_in(blend)
	b.shake(one, 0.0, 4.0, "earthquake", {"haptic": 1.0})
	return _player(b.build())


func test_shake_only_while_its_camera_is_cut_to() -> void:
	var p := _two_cams(0.0)
	p.seek(1.53)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "the shaken camera")
	var full: float = p.context().haptic_strong
	ok(full > 0.0, "vibrates")
	p.seek(2.53)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "the other camera is still")
	near(p.context().haptic_strong, 0.0, 1e-9, "no vibration")
	p.shake_scale = 0.0
	p.seek(1.53)
	near(p.context().haptic_strong, full, 1e-6, "shake_scale does not touch the vibration")
	p.abort()
	var q := _two_cams(1.0)
	q.seek(2.0)
	var start: float = q.context().haptic_strong
	q.seek(2.5)
	ok(q.context().haptic_strong > 0.0 and q.context().haptic_strong < start, "fades with the blend")
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "the shake too")
	q.abort()


func test_master_shake_does_not_play() -> void:
	var seq := _build(false, false)
	var tr := CineRegistry.create_track("Shake")
	tr.sections.append(CineSection.make(1.0, 1.6))
	tr.sections[0].params = {"preset": "impact_heavy", "haptic": 1.0}
	seq.master_tracks.append(tr)
	seq.ensure_ids()
	var p := _player(seq)
	p.seek(1.13)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "no shake")
	p.abort()
	var msgs: Array = load("res://addons/cine_sequencer/editor/validator.gd").check(seq)
	eq(msgs.filter(func(m): return str(m.text).contains("Shake is on the master")).size(), 1, "the validator says so")
	ok(load("res://addons/cine_sequencer/editor/commands.gd").track_fits(tr, true), "can be pasted on a camera")
	ok(not load("res://addons/cine_sequencer/editor/commands.gd").track_fits(tr, false), "not on the master")


func test_shake_seek_equals_play() -> void:
	var p := _player(_build(true))
	var played := _play_to(p, 1.2)
	var t := p.time
	p.abort()
	var q := _player(_build(true))
	q.seek(t)
	near_xf(out_cam.global_transform, played, 1e-5, "seek == play (noise + shake)")
	q.abort()


func test_shake_scale() -> void:
	var p := _player(_build())
	p.shake_scale = 0.0
	p.seek(1.13)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "shake_scale 0: no shake")
	p.shake_scale = 0.5
	p.seek(1.13)
	var half := out_cam.global_transform
	p.shake_scale = 1.0
	p.seek(1.13)
	var full := out_cam.global_transform
	ok(CAM_XF.origin.distance_to(full.origin) > CAM_XF.origin.distance_to(half.origin), "half scale shakes less")
	p.abort()


func test_noise_only_on_its_camera_and_not_scaled() -> void:
	var p := _player(_build(true, false))
	p.shake_scale = 0.0
	p.seek(1.3)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "noise ignores shake_scale")
	var tr: CineNoiseTrack = p.sequence.find_binding(&"cam").find_track("Noise")
	tr.follows_shake_scale = true
	p.seek(1.4)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "follows_shake_scale")
	p.abort()


func test_haptics_while_playing() -> void:
	var p := _player(_build())
	_play_to(p, 4.0)
	var kinds := requests.filter(func(r): return r[1].has("kind"))
	eq(kinds.size(), 1, "one pulse")
	if kinds.size() == 1:
		near(kinds[0][0], 2.0, DT + 1e-6, "pulse at 2.0")
		eq(kinds[0][1].kind, &"heavy", "pulse kind")
	var shake_rumble := requests.filter(func(r): return r[1].has("weak") and r[0] > 1.0 and r[0] < 1.6)
	ok(shake_rumble.size() >= 2, "shake drives the motors (%d)" % shake_rumble.size())
	var rumble := requests.filter(func(r): return r[1].has("weak") and r[0] > 3.0 and r[0] <= 3.5)
	ok(rumble.size() >= 2, "rumble section (%d)" % rumble.size())
	if not rumble.is_empty():
		near(rumble[0][1].weak, 0.4, 1e-5, "rumble weak")
		near(rumble[0][1].strong, 0.2, 1e-5, "rumble strong")
	ok(requests.any(func(r): return r[1].has("stop") and r[0] > 1.0 and r[0] < 2.0), "stops after the shake")
	ok(requests.size() < 60, "refresh is throttled (%d requests)" % requests.size())


func test_haptic_scale_and_off() -> void:
	var p := _player(_build())
	p.haptic_scale = 0.5
	_play_to(p, 3.4)
	var rumble := requests.filter(func(r): return r[1].has("weak") and r[0] > 3.0)
	ok(not rumble.is_empty(), "rumble sent")
	if not rumble.is_empty():
		near(rumble[0][1].weak, 0.2, 1e-5, "scaled by haptic_scale")
	p.abort()
	requests.clear()
	var q := _player(_build())
	q.haptics_enabled = false
	_play_to(q, 4.0)
	eq(requests.size(), 0, "haptics_enabled off")


func test_no_haptics_on_seek_or_in_editor() -> void:
	var p := _player(_build())
	p.seek(1.2)
	p.seek(2.5)
	p.seek(3.2)
	ok(requests.all(func(r): return r[1].has("stop")), "seek only stops")
	p.abort()
	requests.clear()
	var q := _player(_build())
	q.in_editor = true
	_play_to(q, 4.0)
	eq(requests.size(), 0, "editor preview never vibrates")


func test_haptics_autoload_default() -> void:
	var s := GDScript.new()
	s.source_code = "extends Node\nenum Kind { SELECT, LIGHT, MEDIUM, HEAVY }\nvar calls: Array = []\n" \
			+ "func play(k): calls.append(['play', k])\nfunc rumble(w, st, ms): calls.append(['rumble', w, st, ms])\n" \
			+ "func stop(): calls.append(['stop'])\n"
	s.reload()
	var h: Node = s.new()
	h.name = "Haptics"
	tree.root.add_child(h)
	var p := make_player(_build())
	p.output_camera = out_cam
	_play_to(p, 4.0)
	var plays: Array = h.calls.filter(func(c): return c[0] == "play")
	eq(plays.size(), 1, "kind through Haptics.play")
	if plays.size() == 1:
		eq(plays[0][1], 3, "Kind.HEAVY")
	ok(h.calls.any(func(c): return c[0] == "rumble"), "rumble through Haptics.rumble")
	ok(h.calls.any(func(c): return c[0] == "stop"), "stop through Haptics.stop")
	h.free()


func test_impulse() -> void:
	var p := _player(_build(false, false))
	p.play()
	p.advance(DT)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "no shake yet")
	CineImpulse.emit(Vector3(0, 0, 0), "impact_heavy", 1.0, 0.0)
	p.advance(DT)
	p.advance(DT)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "impulse shakes the camera")
	ok(requests.any(func(r): return r[1].has("weak")), "impulse vibrates")
	for i in 30:
		p.advance(DT)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "impulse over")
	# Out of range: no effect.
	CineImpulse.emit(Vector3(100, 0, 0), "impact_heavy", 1.0, 10.0)
	p.advance(DT)
	p.advance(DT)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "outside the radius")
	p.abort()
	var got: Array = []
	var l := func(imp: Dictionary): got.append(imp)
	CineImpulse.add_listener(l)
	CineImpulse.emit(Vector3.ZERO, "impact_light")
	CineImpulse.remove_listener(l)
	eq(got.size(), 1, "listener receives impulses")
	if got.size() == 1:
		ok(CineImpulse.offset_of(got[0], 0.05, Vector3.ZERO).rotation.length() > 0.0, "listener can sample it")


func test_event_impulse() -> void:
	var b := CineBuilder.new(2.0, 30)
	var cam := b.spawn_camera("cam", {"transform": CAM_XF})
	b.cut(0.0, cam)
	b.event(0.5, &"", {"impulse": "explosion", "strength": 1.0})
	var p := _player(b.build())
	_play_to(p, 0.6)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "event impulse fired")
	p.abort()
	var q := _player(b.build())
	q.seek(0.6)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "a seek does not fire it")
	q.abort()


func test_save_load() -> void:
	var seq := _build(true)
	var pat := CineShakePattern.shake_preset("explosion").duplicate(true)
	seq.find_binding(&"cam").find_track("Shake").sections[0].params["pattern"] = pat
	var path := "user://test_camera_fx.tres"
	eq(ResourceSaver.save(seq, path), OK, "saved")
	var loaded: CineSequence = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var sec: CineSection = loaded.find_binding(&"cam").find_track("Shake").sections[0]
	ok(sec.params.get("pattern") is CineShakePattern, "pattern resource kept")
	eq(loaded.find_binding(&"cam").find_track("Noise").sections[0].params.get("preset"), "handheld_normal", "noise preset kept")
	eq(loaded.find_master("Haptic").sections.size(), 2, "haptic sections kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_editor_add_tracks() -> void:
	var ur := UndoRedo.new()
	var cmd = load("res://addons/cine_sequencer/editor/commands.gd").new(ur, _build(false, false))
	var cam: CineBinding = cmd.sequence.find_binding(&"cam")
	var noise: CineTrack = cmd.add_track(cam, "Noise")
	eq(noise.sections.size(), 1, "Noise starts with a full section")
	eq(noise.sections[0].params.get("preset"), "handheld_normal", "with the default preset")
	var shake: CineTrack = cmd.add_track(cam, "Shake")
	eq(shake.sections.size(), 0, "Shake starts empty")
	ok(shake is CineShakeTrack and noise is CineNoiseTrack, "built-in classes")
	ur.free()


func test_editor_shake_toggle() -> void:
	var p := _player(_build(true))
	p.in_editor = true
	p.seek(1.13)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "editor preview shows noise and shake")
	p.editor_shake = false
	p.seek(1.13)
	near_xf(out_cam.global_transform, CAM_XF, 1e-5, "hidden with editor_shake off")
	p.in_editor = false
	p.abort()
	var q := _player(_build(true))
	q.editor_shake = false
	q.seek(1.13)
	ok(not out_cam.global_transform.is_equal_approx(CAM_XF), "the game ignores editor_shake")
	q.abort()
