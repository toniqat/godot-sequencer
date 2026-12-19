@tool
class_name CineRigRailTrack
extends CineRigTrack
## Rail rig (UE Rig Rail, Cinemachine Dolly; DESIGN_CAMERA 4.1). The camera rides a Path3D.
## Section params: path (binding id of a Path3D), units ("ratio": position 0..1 of the length,
## "meters"), orient ("path": look along the path, "keys": keep the camera's own rotation; add a
## Look-at track for a rail that watches someone). Channels: position, offset.x / y / z (in the
## rail's frame: x right, y up, z back), roll (degrees, "path" orientation only).

const OFFSET := [&"offset.x", &"offset.y", &"offset.z"]


func channels() -> Array:
	var out: Array = [{"name": &"position", "type": CineChannel.ValueType.FLOAT, "default": 0.0, "min": 0.0}]
	for i in 3:
		out.append({"name": OFFSET[i], "type": CineChannel.ValueType.FLOAT, "default": 0.0,
				"group": "Offset", "label": ["X", "Y", "Z"][i]})
	out.append({"name": &"roll", "type": CineChannel.ValueType.FLOAT, "default": 0.0})
	return out


func section_label(section: CineSection) -> String:
	return "Rail " + str(section.params.get("path", ""))


func key_properties(_section: CineSection, key: Variant) -> Array:
	if key != null:
		return []
	return [
		binding_prop("path"),
		{"name": "units", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "ratio,meters"},
		{"name": "orient", "type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "path,keys"},
	]


## World transform on the rail at `position` (ratio or meters), its basis looking along the path
## (-Z forward, the path's up vector and tilt), or null when the path is missing.
static func rail_frame(path: Path3D, position: float, ratio: bool) -> Variant:
	if path == null or path.curve == null or path.curve.point_count < 2:
		return null
	var c := path.curve
	var length := c.get_baked_length()
	if length <= 0.0:
		return null
	var d := clampf(position * length if ratio else position, 0.0, length)
	var p := c.sample_baked(d, true)
	var eps := minf(0.01, length * 0.001)
	var a := c.sample_baked(maxf(d - eps, 0.0), true)
	var b := c.sample_baked(minf(d + eps, length), true)
	var fwd := b - a
	var up := Vector3.UP
	if c.up_vector_enabled:
		up = c.sample_baked_up_vector(d, true)
	if fwd.length_squared() < 1e-12:
		fwd = Vector3.FORWARD
	if absf(fwd.normalized().dot(up.normalized())) > 0.9999:
		up = Vector3.BACK
	var local := Transform3D(Basis.looking_at(fwd, up), p)
	var pxf := path.global_transform if path.is_inside_tree() else path.transform
	return pxf * local


func solve(s: CineSection, lt: float, before: CineCameraState, ctx: CineContext) -> CineCameraState:
	var path := ctx.target(s.params.get("path", &"")) as Path3D
	var ratio := str(s.params.get("units", "ratio")) != "meters"
	var frame: Variant = rail_frame(path, ch(s, &"position", lt, 0.0), ratio)
	if frame == null:
		return null
	var f: Transform3D = frame
	var off := Vector3(ch(s, OFFSET[0], lt, 0.0), ch(s, OFFSET[1], lt, 0.0), ch(s, OFFSET[2], lt, 0.0))
	var out := before.copy()
	var basis := f.basis.orthonormalized()
	var pos := f.origin + basis * off
	if str(s.params.get("orient", "path")) == "keys":
		out.transform = Transform3D(before.transform.basis, pos)
	else:
		var roll := ch(s, &"roll", lt, 0.0)
		if roll != 0.0:
			basis = basis * Basis(Vector3.BACK, deg_to_rad(roll))
		out.transform = Transform3D(basis, pos)
	return out


func validate(section: CineSection, ctx: CineContext) -> Array:
	var id_: StringName = section.params.get("path", &"")
	if id_ == &"":
		return [{"level": "error", "text": "Rail section has no path binding"}]
	if ctx != null and ctx.targets.has(ctx.bid(id_)) and not ctx.target(id_) is Path3D:
		return [{"level": "error", "text": "Rail path '%s' is not a Path3D" % id_}]
	return []
