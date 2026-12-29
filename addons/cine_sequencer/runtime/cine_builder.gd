@tool
class_name CineBuilder
extends RefCounted
## Builds a CineSequence from code (DESIGN_RUNTIME 8). Times are absolute sequence seconds unless
## a method says otherwise; at_ms() / then() give a cursor for porting await chains.
##
##   var b := CineBuilder.new(6.0, 30)
##   var box := b.possess("box", {path = "Box"})
##   var cam := b.spawn_camera("cam_a")
##   b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(3, 0, 0), "in_out")
##   b.cut(0.0, cam).blend_in(0.5, "in_out")
##   b.marker("wait", 3.0, CineMarker.Kind.GATE)
##   b.event(3.0, "pickup", {on_skip = true})
##   b.save("res://demo/cutscenes/intro.tres")

var sequence: CineSequence
## Cursor in seconds, for at_ms() / then().
var cursor := 0.0
var _cuts: Array = []


func _init(length_s := 5.0, fps := 30) -> void:
	sequence = CineSequence.new()
	sequence.length = length_s
	sequence.fps = fps


# --- interpolation names ------------------------------------------------------------------------

## "" or "linear" -> LINEAR, "constant" -> CONSTANT, "cubic" / "auto" -> CUBIC, anything else ->
## EASE with that preset name.
static func interp_of(name: String) -> CineChannel.Interp:
	match name:
		"", "linear":
			return CineChannel.Interp.LINEAR
		"constant", "step":
			return CineChannel.Interp.CONSTANT
		"cubic", "auto":
			return CineChannel.Interp.CUBIC
	return CineChannel.Interp.EASE


static func add_key(c: CineChannel, t: float, v: Variant, ease_name := "") -> int:
	var interp := interp_of(ease_name)
	return c.add_key(t, v, interp, ease_name if interp == CineChannel.Interp.EASE else "")


# --- cursor --------------------------------------------------------------------------------------

## Sets the cursor to ms milliseconds and returns it in seconds.
func at_ms(ms: float) -> float:
	cursor = ms / 1000.0
	return cursor


## Advances the cursor by duration_ms and returns the new cursor in seconds.
func then(duration_ms: float) -> float:
	cursor += duration_ms / 1000.0
	return cursor


## How long `await get_tree().create_timer(seconds).timeout` really waits at a fixed frame rate,
## seen from a sequence, for porting await chains exactly (measured with --fixed-fps):
## - a timer created during _process (or in a signal emitted from it) counts the frame it was
##   created in as a whole frame, so what follows the await starts floor(seconds * fps) frames
##   later (0.35 s at 30 fps: 10 frames, 0.333 s);
## - a timer created inside another timer's timeout callback (in an await chain, every await
##   that follows a timer await) starts counting in the next frame: one frame more.
## Tweens have no such lag: a tween created anywhere before the end of a frame runs that frame.
static func timer_seconds(seconds: float, fps: int, after_timer: bool) -> float:
	var frames := floori(seconds * fps + 1e-6)
	if after_timer:
		frames += 1
	return float(frames) / float(fps)


## Moves the cursor past an `await create_timer(seconds)` (see timer_seconds) and returns it.
func then_timer(seconds: float, after_timer := true) -> float:
	cursor += timer_seconds(seconds, sequence.fps, after_timer)
	return cursor


# --- bindings ------------------------------------------------------------------------------------

## opts: path (NodePath string), unique, group, adapter, preview (PackedScene),
## preview_transform, required, parent (CineBinding, makes it a child binding).
func possess(id: StringName, opts := {}) -> CineBinding:
	var b := CineBinding.make(id, CineBinding.Kind.POSSESS)
	for k in ["path", "unique", "group"]:
		if opts.has(k):
			b.lookup[k] = opts[k]
	b.adapter = opts.get("adapter", &"")
	b.preview_template = opts.get("preview")
	b.preview_transform = opts.get("preview_transform", Transform3D.IDENTITY)
	b.required = opts.get("required", false)
	b.name = opts.get("name", String(id))
	_add_binding(b, opts.get("parent"))
	return b


func spawn(id: StringName, template: PackedScene, opts := {}) -> CineBinding:
	var b := CineBinding.make(id, CineBinding.Kind.SPAWN)
	b.template = template
	b.adapter = opts.get("adapter", &"")
	b.name = opts.get("name", String(id))
	_add_binding(b, opts.get("parent"))
	return b


## A spawnable of a node type the project registered (CineRegistry.register_node), without its
## default tracks. opts: name, adapter, parent.
func spawn_node(id: StringName, type_name: String, opts := {}) -> CineBinding:
	var b := spawn(id, null, opts)
	b.spawn_type = type_name
	return b


## A spawnable CineCamera. opts: fov, transform (keys at 0 for position / rotation), roll,
## focus_distance, aperture (keys at 0; aperture > 0 turns depth of field on).
func spawn_camera(id: StringName, opts := {}) -> CineBinding:
	var b := CineBinding.make(id, CineBinding.Kind.SPAWN)
	b.spawn_class = &"CineCamera"
	b.name = opts.get("name", String(id))
	_add_binding(b, null)
	for p in ["fov", "roll", "focus_distance", "aperture"]:
		if opts.has(p):
			property(b, p).key(0.0, opts[p])
	if opts.has("transform"):
		transform(b).xf_key(0.0, opts.transform)
	return b


func _add_binding(b: CineBinding, parent: CineBinding) -> void:
	if parent != null:
		parent.children.append(b)
	else:
		sequence.bindings.append(b)


# --- tracks --------------------------------------------------------------------------------------

## Any registered track type on a binding (or a master track when binding is null).
func track(binding: CineBinding, type_name: String) -> TrackHandle:
	var t := CineRegistry.create_track(type_name)
	assert(t != null, "CineBuilder: unknown track type " + type_name)
	if binding != null:
		binding.add_track(t)
	else:
		sequence.master_tracks.append(t)
	return TrackHandle.new(self, t)


## The binding's Transform track (created on first use) with one section over the whole sequence.
func transform(binding: CineBinding) -> TransformHandle:
	var t: CineTrack = binding.find_track("Transform")
	if t == null:
		t = CineRegistry.create_track("Transform")
		binding.add_track(t)
	return TransformHandle.new(self, t, _full_section(t))


## A Property track over the whole sequence.
func property(binding: CineBinding, path: String, type: Variant.Type = TYPE_FLOAT) -> PropertyHandle:
	for t in binding.tracks:
		if t is CinePropertyTrack and String(t.property) == path:
			return PropertyHandle.new(self, t, _full_section(t))
	var p: CinePropertyTrack = CineRegistry.create_track("Property")
	p.property = NodePath(path)
	p.value_type = type
	binding.add_track(p)
	return PropertyHandle.new(self, p, _full_section(p))


func visibility(binding: CineBinding) -> PropertyHandle:
	var t: CineTrack = binding.find_track("Visibility")
	if t == null:
		t = CineRegistry.create_track("Visibility")
		binding.add_track(t)
	var sec := _full_section(t)
	sec.ensure_channel(&"visible", CineChannel.ValueType.BOOL, 1.0)
	return PropertyHandle.new(self, t, sec, &"visible")


func _full_section(t: CineTrack) -> CineSection:
	if not t.sections.is_empty():
		return t.sections[0]
	var s := CineSection.make(0.0, sequence.length)
	s.pre = CineSection.Extrap.HOLD
	s.post = CineSection.Extrap.HOLD
	t.add_section(s)
	return s


# --- camera cuts ---------------------------------------------------------------------------------

## A cut to camera at time t. The section ends where the next cut starts (or at the end).
func cut(t: float, camera: CineBinding) -> CutHandle:
	var tr: CineTrack = sequence.find_master("Camera Cut")
	if tr == null:
		tr = CineRegistry.create_track("Camera Cut")
		sequence.master_tracks.append(tr)
	var s := CineSection.make(t, sequence.length)
	s.params["camera"] = camera.id
	tr.add_section(s)
	_cuts.append(s)
	_fix_cuts()
	return CutHandle.new(s)


func _fix_cuts() -> void:
	_cuts.sort_custom(func(a, b): return a.start < b.start)
	for i in _cuts.size():
		_cuts[i].end = _cuts[i + 1].start if i + 1 < _cuts.size() else sequence.length


# --- subsequences ---------------------------------------------------------------------------------

## A Sub section playing child from start to end (DESIGN_RUNTIME 5). opts: clip_in, rate, loop,
## binding_map ({child id: parent id}), offset (Transform3D), post / pre (CineSection.Extrap).
func sub(start: float, end: float, child: CineSequence, opts := {}) -> CineSection:
	return _sub_section("Sub", start, end, child, opts)


## A Shot section (a Sub section whose child's camera cuts drive the output). opts as sub(), plus
## takes (Array of CineSequence; child is then ignored) and take_index.
func shot(start: float, end: float, child: CineSequence, opts := {}) -> CineSection:
	return _sub_section("Shot", start, end, child, opts)


## A Sub section on a binding (RUNTIME 5.1, UE Template Sequence): the child's first binding plays
## on `binding`. opts as sub(), plus scale_loc, scale_rot, scale_scale (float) and prop_scales
## ({property path: float}).
func sub_on(binding: CineBinding, start: float, end: float, child: CineSequence, opts := {}) -> CineSection:
	var tr: CineSubTrack = null
	for t in binding.tracks:
		if t is CineSubTrack and not t is CineShotTrack:
			tr = t
	if tr == null:
		tr = CineSubTrack.new()
		binding.tracks.append(tr)
	return _sub_section("Sub", start, end, child, opts, tr)


## A Path Follow section (RUNTIME 3.7): binding moves along the Path3D bound by path. The position
## goes from `from` to `to` (ratio or meters by opts.units) over the section, linear unless
## opts.ease names a preset. opts: units, orient, face, speed_property, speed_scale.
func path_follow(binding: CineBinding, path: CineBinding, start: float, end: float, from := 0.0, to := 1.0,
		opts := {}) -> CineSection:
	var tr: CinePathTrack = null
	for t in binding.tracks:
		if t is CinePathTrack:
			tr = t
	if tr == null:
		tr = CinePathTrack.new()
		binding.tracks.append(tr)
	var s := CineSection.make(start, end)
	s.params["path"] = path.id
	s.params["units"] = str(opts.get("units", "ratio"))
	s.params["orient"] = str(opts.get("orient", "yaw"))
	s.params["face"] = str(opts.get("face", "-z"))
	s.params["speed_property"] = str(opts.get("speed_property", ""))
	s.params["speed_scale"] = float(opts.get("speed_scale", 1.0))
	var c := s.ensure_channel(&"position")
	var ease_name := str(opts.get("ease", ""))
	c.add_key(0.0, from, CineChannel.Interp.EASE if ease_name != "" else CineChannel.Interp.LINEAR, ease_name)
	c.add_key(end - start, to, CineChannel.Interp.LINEAR)
	tr.add_section(s)
	return s


func _sub_section(type_name: String, start: float, end: float, child: CineSequence, opts: Dictionary,
		on: CineTrack = null) -> CineSection:
	var tr := on if on != null else _master(type_name)
	var s := CineSection.make(start, end)
	s.clip_in = float(opts.get("clip_in", 0.0))
	s.rate = float(opts.get("rate", 1.0))
	s.pre = opts.get("pre", CineSection.Extrap.NONE)
	s.post = opts.get("post", CineSection.Extrap.NONE)
	if child != null:
		s.params["sequence"] = child
	for k in ["loop", "binding_map", "offset", "takes", "take_index", "scale_loc", "scale_rot", "scale_scale", "prop_scales"]:
		if opts.has(k):
			s.params[k] = opts[k]
	tr.add_section(s)
	return s


# --- markers and events --------------------------------------------------------------------------

## Puts a condition (RUNTIME 4.9) on a track or a section: flags "a, !b", all must hold.
static func condition(obj: Resource, flags: String, every_frame := false) -> Resource:
	obj.set("condition", CineCondition.make(flags, every_frame))
	return obj


## Puts a condition on a track row (the sections with that row).
static func row_condition(track: CineTrack, row: int, flags: String, every_frame := false) -> CineTrack:
	track.row_conditions[row] = CineCondition.make(flags, every_frame)
	return track


## pass_when: a gate's pass_condition as flags "a, !b" ("": only open_gate() lets time pass).
func marker(name: StringName, t: float, kind: CineMarker.Kind = CineMarker.Kind.LABEL,
		loop_from := 0.0, pass_when := "") -> CineMarker:
	var m := CineMarker.make(name, t, kind)
	m.loop_from = loop_from
	m.pass_condition = CineCondition.make(pass_when)
	return sequence.add_marker(m)


## A named master event (emitted as CinePlayer.event). opts: args, on_skip, on_scrub, editor,
## reverse.
func event(t: float, name: StringName, opts := {}) -> Dictionary:
	var item := opts.duplicate()
	item["t"] = t
	item["name"] = name
	_event_section(null).add_item(item)
	return item


## A method call on a binding's object at time t.
func call_method(binding: CineBinding, t: float, method: String, args := [], opts := {}) -> Dictionary:
	var item := opts.duplicate()
	item["t"] = t
	item["method"] = method
	item["args"] = args
	_event_section(binding).add_item(item)
	return item


# --- shake, noise and haptics --------------------------------------------------------------------

## A shake on a camera binding from start to end (seen while the camera is cut to). pattern: a preset name
## (CineShakePattern.SHAKE_PRESETS) or a CineShakePattern. opts: strength, seed, haptic (0..1:
## the pad motors follow the shake), and section fields (ease_in...).
##   b.shake(cam, 2.0, 2.6, "impact_heavy", {haptic = 1.0}).channel_key(&"scale", 2.0, 1.5)
func shake(camera: CineBinding, start: float, end: float, pattern: Variant, opts := {}) -> SectionHandle:
	var tr: CineTrack = camera.find_track("Shake")
	if tr == null:
		tr = CineRegistry.create_track("Shake")
		camera.add_track(tr)
	var o := opts.duplicate()
	o["pattern" if pattern is CineShakePattern else "preset"] = pattern if pattern is CineShakePattern else str(pattern)
	return TrackHandle.new(self, tr).section(start, end, o)


## Handheld noise on a camera binding from start to end. profile: a preset name
## (CineNoiseProfile.PRESETS) or a CineNoiseProfile. opts: seed, section fields.
func noise(camera: CineBinding, start: float, end: float, profile: Variant, opts := {}) -> SectionHandle:
	var tr: CineTrack = camera.find_track("Noise")
	if tr == null:
		tr = CineRegistry.create_track("Noise")
		camera.add_track(tr)
	var o := opts.duplicate()
	o["profile" if profile is CineNoiseProfile else "preset"] = profile if profile is CineNoiseProfile else str(profile)
	return TrackHandle.new(self, tr).section(start, end, o)


## A rig section on a camera (DESIGN_CAMERA 4). type_name: "Rig Rail", "Rig Orbit", "Rig Framing",
## "Rig Look-at". params go to the section params; section fields (ease_in...) are taken from
## params too. Key the channels with channel_key(), e.g. rail position:
##   b.rig(cam, "Rig Rail", 0.0, 4.0, {path = &"rail"}).channel_key(&"position", 0.0, 0.0) \
##       .channel_key(&"position", 4.0, 1.0)
func rig(camera: CineBinding, type_name: String, start: float, end: float, params := {}) -> SectionHandle:
	var tr: CineTrack = camera.find_track(type_name)
	if tr == null:
		tr = CineRegistry.create_track(type_name)
		assert(tr is CineRigTrack, "CineBuilder.rig: not a rig track: " + type_name)
		camera.add_track(tr)
	var o: Dictionary = CineRegistry.track_info(type_name).get("section_defaults", {}).duplicate(true)
	o.merge(params, true)
	return TrackHandle.new(self, tr).section(start, end, o)


## Rail rig: the camera rides the Path3D of binding `path` (position keys from 0 to 1 by default).
func rail(camera: CineBinding, path: CineBinding, start: float, end: float, params := {}) -> SectionHandle:
	var o := params.duplicate()
	o["path"] = path.id
	return rig(camera, "Rig Rail", start, end, o)


## Orbit rig around binding `center` (key yaw / pitch / distance / height).
func orbit(camera: CineBinding, center: CineBinding, start: float, end: float, params := {}) -> SectionHandle:
	var o := params.duplicate()
	o["center"] = center.id
	return rig(camera, "Rig Orbit", start, end, o)


## Look-at rig: the camera turns to binding `target`.
func look_at(camera: CineBinding, target: CineBinding, start: float, end: float, params := {}) -> SectionHandle:
	var o := params.duplicate()
	o["target"] = target.id
	return rig(camera, "Rig Look-at", start, end, o)


## Framing rig over targets: CineBinding or {binding: CineBinding or id, socket, bone, weight, radius}.
func framing(camera: CineBinding, targets: Array, start: float, end: float, params := {}) -> SectionHandle:
	var ts: Array = []
	for t in targets:
		if t is CineBinding:
			ts.append({"binding": t.id})
		else:
			var d: Dictionary = t.duplicate()
			if d.get("binding") is CineBinding:
				d["binding"] = d.binding.id
			ts.append(d)
	var o := params.duplicate()
	o["targets"] = ts
	return rig(camera, "Rig Framing", start, end, o)


## A one-shot vibration at t on the master Haptic track. what: a kind name (CineHaptics.KINDS) or
## a Dictionary {weak, strong, ms}.
func haptic_pulse(t: float, what: Variant) -> Dictionary:
	var item: Dictionary = what.duplicate() if what is Dictionary else {"kind": str(what)}
	var tr := _master("Haptic")
	var s: CineSection = null
	for x in tr.sections:
		if x != null and x.channels.is_empty() and x.row == 0:
			s = x
			break
	if s == null:
		s = tr.add_section(CineSection.make(0.0, sequence.length))
	item["t"] = s.local_time(t)
	s.add_item(item)
	return item


## A continuous rumble from start to end on its own Haptic section, row 1 by default (pulses sit
## on row 0). Keys at both ends; add more with channel_key(&"weak" / &"strong", ...).
func haptic_rumble(start: float, end: float, weak: float, strong: float, opts := {}) -> SectionHandle:
	var o := opts.duplicate()
	if not o.has("row"):
		o["row"] = 1
	var h := TrackHandle.new(self, _master("Haptic")).section(start, end, o)
	for t in [start, end]:
		h.channel_key(&"weak", t, weak).channel_key(&"strong", t, strong)
	return h


## A sound clip (stage 8, CineAudioTrack) from start to end: on the master Audio track when binding
## is null, else on the binding's. opts: row (sub track), clip_in (where in the sound it starts),
## volume_db, bus, ease_in / ease_out (fades).
func audio(binding: CineBinding, start: float, end: float, stream: AudioStream, opts := {}) -> SectionHandle:
	var tr: CineTrack
	if binding == null:
		tr = _master("Audio")
	else:
		for t in binding.tracks:
			if t is CineAudioTrack:
				tr = t
		if tr == null:
			tr = track(binding, "Audio").track
	var o := opts.duplicate()
	var vol: Variant = o.get("volume_db")
	o.erase("volume_db")
	o["stream"] = stream
	var h := TrackHandle.new(self, tr).section(start, end, o)
	if vol != null:
		h.channel_key(&"volume_db", start, float(vol))
	return h


## An AnimationPlayer animation from start to end on the binding's Animation Player track (stage 8).
## opts: clip_in, rate, ease_in / ease_out, row. A track made here mixes overlapping sections (blend).
func anim_player(binding: CineBinding, start: float, end: float, animation: StringName, opts := {}) -> SectionHandle:
	var tr: CineTrack
	for t in binding.tracks:
		if t is CineAnimPlayerTrack:
			tr = t
	if tr == null:
		tr = track(binding, "Animation Player").track
		tr.blend = true
	var o := opts.duplicate()
	o["animation"] = animation
	return TrackHandle.new(self, tr).section(start, end, o)


## An AnimationTree run from start to end on the binding's Animation Tree track (RUNTIME 3.9). opts: start_state,
## preroll_max, clip_in, rate, ease_in / ease_out. Commands: travel() and oneshot() on the result.
func anim_tree(binding: CineBinding, start: float, end: float, opts := {}) -> SectionHandle:
	var tr: CineTrack
	for t in binding.tracks:
		if t is CineAnimTreeTrack:
			tr = t
	if tr == null:
		tr = track(binding, "Animation Tree").track
	return TrackHandle.new(self, tr).section(start, end, opts)


func _master(type_name: String) -> CineTrack:
	var tr: CineTrack = sequence.find_master(type_name)
	if tr == null:
		tr = CineRegistry.create_track(type_name)
		sequence.master_tracks.append(tr)
	return tr


func _event_section(binding: CineBinding) -> CineSection:
	var tr: CineTrack
	if binding == null:
		tr = sequence.find_master("Event")
		if tr == null:
			tr = CineRegistry.create_track("Event")
			sequence.master_tracks.append(tr)
	else:
		tr = binding.find_track("Event")
		if tr == null:
			tr = CineRegistry.create_track("Event")
			binding.add_track(tr)
	if tr.sections.is_empty():
		tr.add_section(CineSection.make(0.0, sequence.length))
	return tr.sections[0]


# --- output --------------------------------------------------------------------------------------

## Final sequence (ids assigned, cut sections closed).
func build() -> CineSequence:
	_fix_cuts()
	sequence.ensure_ids()
	return sequence


## Saves to path. Refuses (ERR_ALREADY_EXISTS) when the existing file was edited in the editor
## (authored), unless force is true.
func save(path: String, force := false) -> Error:
	if not force and ResourceLoader.exists(path):
		var old := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if old is CineSequence and old.authored:
			push_error("CineBuilder: %s was edited in the editor (authored); not overwriting" % path)
			return ERR_ALREADY_EXISTS
	build()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return ResourceSaver.save(sequence, path)


# --- handles -------------------------------------------------------------------------------------

class TrackHandle:
	var builder: CineBuilder
	var track: CineTrack

	func _init(b: CineBuilder, t: CineTrack) -> void:
		builder = b
		track = t

	## A section from start to end (absolute seconds).
	func section(start: float, end: float, opts := {}) -> SectionHandle:
		var s := CineSection.make(start, end)
		for k in opts:
			if k in s:
				s.set(k, opts[k])
			else:
				s.params[k] = opts[k]
		track.add_section(s)
		return SectionHandle.new(self, s)


class SectionHandle:
	var owner: TrackHandle
	var section: CineSection

	func _init(o: TrackHandle, s: CineSection) -> void:
		owner = o
		section = s

	## A non numeric key at absolute time t: {t: local, value: value} plus opts.
	func key(t: float, value: Variant, opts := {}) -> SectionHandle:
		var item := opts.duplicate()
		item["t"] = section.local_time(t)
		item["value"] = value
		section.add_item(item)
		return self

	## A numeric key on a channel at absolute time t.
	func channel_key(channel_name: StringName, t: float, value: float, ease_name := "") -> SectionHandle:
		CineBuilder.add_key(section.ensure_channel(channel_name), section.local_time(t), value, ease_name)
		return self

	## Animation Tree track: travel to a state at absolute time t (machine: path of a nested state machine).
	func travel(t: float, state: String, machine := "") -> SectionHandle:
		section.add_item({"t": section.local_time(t), "travel": state, "machine": machine})
		return self

	## Animation Tree track: a request ("fire", "abort", "fade_out") to a OneShot node at absolute time t.
	func oneshot(t: float, node: String, request := "fire") -> SectionHandle:
		section.add_item({"t": section.local_time(t), "oneshot": node, "request": request})
		return self

	func param(name: String, value: Variant) -> SectionHandle:
		section.params[name] = value
		return self

	## Another section on the same track.
	func next_section(start: float, end: float, opts := {}) -> SectionHandle:
		return owner.section(start, end, opts)


class TransformHandle:
	var builder: CineBuilder
	var track: CineTrack
	var section: CineSection

	func _init(b: CineBuilder, t: CineTrack, s: CineSection) -> void:
		builder = b
		track = t
		section = s

	func _key3(names: Array, t: float, v: Vector3, ease_name: String) -> TransformHandle:
		for i in 3:
			CineBuilder.add_key(section.ensure_channel(names[i]), section.local_time(t), v[i], ease_name)
		return self

	func pos_key(t: float, v: Vector3, ease_name := "") -> TransformHandle:
		return _key3(CineTransformTrack.LOC, t, v, ease_name)

	## Euler degrees (YXZ).
	func rot_key(t: float, deg: Vector3, ease_name := "") -> TransformHandle:
		return _key3(CineTransformTrack.ROT, t, deg, ease_name)

	func scale_key(t: float, v: Vector3, ease_name := "") -> TransformHandle:
		for i in 3:
			CineBuilder.add_key(section.ensure_channel(CineTransformTrack.SCL[i], CineChannel.ValueType.FLOAT, 1.0),
					section.local_time(t), v[i], ease_name)
		return self

	## Position and rotation (and scale when not 1) of a transform.
	func xf_key(t: float, xf: Transform3D, ease_name := "") -> TransformHandle:
		pos_key(t, xf.origin, ease_name)
		rot_key(t, CineTransformTrack.euler_deg(xf), ease_name)
		var sc := xf.basis.get_scale()
		if not sc.is_equal_approx(Vector3.ONE):
			scale_key(t, sc, ease_name)
		return self

	## Slerp rotation between keys instead of per-axis euler interpolation.
	func quat_interp(on := true) -> TransformHandle:
		section.params["quat_interp"] = on
		return self


class PropertyHandle:
	var builder: CineBuilder
	var track: CineTrack
	var section: CineSection
	var single: StringName

	func _init(b: CineBuilder, t: CineTrack, s: CineSection, single_channel: StringName = &"") -> void:
		builder = b
		track = t
		section = s
		single = single_channel

	func key(t: float, value: Variant, ease_name := "") -> PropertyHandle:
		var lt := section.local_time(t)
		if single != &"":
			CineBuilder.add_key(section.ensure_channel(single, CineChannel.ValueType.BOOL), lt, value, ease_name)
			return self
		var p: CinePropertyTrack = track
		var names := CinePropertyTrack.channel_names_for(p.value_type)
		var ct := CinePropertyTrack.channel_type_for(p.value_type)
		if names.size() == 1:
			CineBuilder.add_key(section.ensure_channel(names[0], ct), lt, value, ease_name)
		else:
			for i in names.size():
				CineBuilder.add_key(section.ensure_channel(names[i], ct), lt, value[i], ease_name)
		return self


class CutHandle:
	var section: CineSection

	func _init(s: CineSection) -> void:
		section = s

	func blend_in(seconds: float, curve := "linear") -> CutHandle:
		section.params["blend_in"] = seconds
		section.params["blend_curve"] = curve
		return self

	func from_game(seconds: float, curve := "") -> CutHandle:
		section.params["from_game"] = seconds
		if curve != "":
			section.params["blend_curve"] = curve
		return self

	## Blend around a point: a binding (CineBinding or id) or &"auto" (where both cameras look).
	func arc(around: Variant = &"auto") -> CutHandle:
		section.params["arc"] = around.id if around is CineBinding else StringName(around)
		return self

	## Freeze the previous camera at its value at this cut's start while blending.
	func lock_prev(on := true) -> CutHandle:
		section.params["lock_prev"] = on
		return self

	func blend_out(seconds: float, curve := "") -> CutHandle:
		section.params["blend_out"] = seconds
		if curve != "":
			section.params["blend_out_curve"] = curve
		return self
