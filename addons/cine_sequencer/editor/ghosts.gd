@tool
extends RefCounted
## Ghost overlay (TOOLS 3.4): a recording's Reference sequence (`_ref/<name>.ref.tres`, Take
## Recorder) shown over the preview at the playhead. Each source with loc / rot channels gets a
## see-through copy of the node its binding resolves to in the preview (same binding id, else the
## same lookup path; without a match, a small axes marker); a camera source (sampler "camera", or
## a fov channel) gets a frustum wire and a Camera3D the view can lock to ("Lock to Reference
## Camera": switch between the old and the new shot). Ghost nodes are children of the edited scene
## root without an owner, so they are never saved. Editor only, no class_name.

const ALPHA := 0.6
const DEPTH := 0.6
const WIRE := Color(0.4, 0.85, 1.0)

var ref: CineSequence
var path := ""
## binding id -> {track: CineReferenceTrack, node: Node3D, camera: Camera3D or null}
var ghosts: Dictionary = {}
var _root: Node


func is_open() -> bool:
	return ref != null


## Loads a Reference sequence and builds the ghosts on root. node_of(id) -> Node (the preview's
## node of a binding of the open sequence), bindings: the open sequence's bindings. Returns the
## number of ghosts.
func open(ref_path: String, root: Node, node_of: Callable, bindings: Array) -> int:
	close()
	var seq := load(ref_path) as CineSequence
	if seq == null or root == null:
		return 0
	ref = seq
	path = ref_path
	_root = root
	for b in ref.all_bindings():
		var tr: CineReferenceTrack = null
		for t in b.tracks:
			if t is CineReferenceTrack:
				tr = t
				break
		if tr == null:
			continue
		var g := {"track": tr, "node": null, "camera": null}
		if is_camera(tr):
			var cam := Camera3D.new()
			cam.name = "_CineGhostCam_%s" % b.id
			var wire := MeshInstance3D.new()
			wire.mesh = ImmediateMesh.new()
			wire.material_override = _wire_material()
			cam.add_child(wire)
			root.add_child(cam)
			g.camera = cam
			g.node = cam
		else:
			var src: Node = _match(b, node_of, bindings)
			var copy: Node3D = null
			if src is Node3D:
				copy = src.duplicate(0) as Node3D   # no scripts, signals or groups
			if copy == null:
				copy = _axes()
			copy.name = "_CineGhost_%s" % b.id
			copy.process_mode = Node.PROCESS_MODE_DISABLED
			_see_through(copy)
			root.add_child(copy)
			g.node = copy
		ghosts[b.id] = g
	return ghosts.size()


func close() -> void:
	for id in ghosts:
		var n: Node = ghosts[id].node
		if n != null and is_instance_valid(n):
			n.queue_free()
	ghosts.clear()
	ref = null
	path = ""


## Moves the ghosts to sequence time t (the recording's time: frame k at k / fps).
func update(t: float) -> void:
	for id in ghosts:
		var g: Dictionary = ghosts[id]
		var n: Node3D = g.node
		if n == null or not is_instance_valid(n):
			continue
		var xf: Variant = ghost_transform(g.track, t)
		if xf is Transform3D:
			n.global_transform = xf
		if g.camera != null:
			var cam: Camera3D = g.camera
			cam.fov = ghost_fov(g.track, t, cam.fov)
			_draw_frustum(cam)


## False once the edited scene changed (the ghosts belong to the scene they were made on).
func root_valid(edited_root: Node) -> bool:
	return _root != null and is_instance_valid(_root) and _root == edited_root


## The frustum wires: hidden while the view looks through the ghost camera.
func set_wire_visible(on: bool) -> void:
	for id in ghosts:
		var cam: Camera3D = ghosts[id].camera
		if cam != null and is_instance_valid(cam) and cam.get_child_count() > 0:
			(cam.get_child(0) as Node3D).visible = on


## The first ghost camera, null when the recording has none.
func camera() -> Camera3D:
	for id in ghosts:
		if ghosts[id].camera != null:
			return ghosts[id].camera
	return null


## A camera source: recorded with the camera sampler, or holding a fov channel.
static func is_camera(tr: CineReferenceTrack) -> bool:
	if tr.sampler == &"camera":
		return true
	for s in tr.sections:
		if s != null and s.channels.has(&"fov"):
			return true
	return false


## The recorded transform at t (recorded values are global), null without loc / rot channels.
static func ghost_transform(tr: CineReferenceTrack, t: float) -> Variant:
	var active := tr.active_at(t)
	if active.is_empty():
		return null
	var has := false
	for a in active:
		for n in (a.section as CineSection).channels:
			if String(n).begins_with("loc.") or String(n).begins_with("rot."):
				has = true
	if not has:
		return null
	return tr.compose(active, Transform3D())


static func ghost_fov(tr: CineReferenceTrack, t: float, fallback: float) -> float:
	return float(tr.sample_all(t).get(&"fov", fallback))


static func _match(b: CineBinding, node_of: Callable, bindings: Array) -> Node:
	var path_of := func(x: CineBinding) -> String: return str(x.lookup.get("path", "")) if x.lookup is Dictionary else ""
	for x in bindings:
		if x.id == b.id:
			var n: Node = node_of.call(x.id)
			if n != null:
				return n
	var p: String = path_of.call(b)
	if p != "":
		for x in bindings:
			if path_of.call(x) == p:
				return node_of.call(x.id)
	return null


static func _see_through(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).transparency = ALPHA
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_see_through(c)


static func _wire_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = WIRE
	m.no_depth_test = true
	return m


static func _axes() -> Node3D:
	var mi := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for v in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		im.surface_add_vertex(-v * 0.25)
		im.surface_add_vertex(v * 0.25)
	im.surface_end()
	mi.mesh = im
	mi.material_override = _wire_material()
	return mi


## Frustum lines of a camera at fov (vertical, degrees) and aspect, DEPTH metres deep.
static func frustum(fov: float, aspect: float) -> PackedVector3Array:
	var h := tan(deg_to_rad(fov) * 0.5) * DEPTH
	var w := h * aspect
	var c := [Vector3(-w, h, -DEPTH), Vector3(w, h, -DEPTH), Vector3(w, -h, -DEPTH), Vector3(-w, -h, -DEPTH)]
	var out := PackedVector3Array()
	for i in 4:
		out.append(Vector3.ZERO)
		out.append(c[i])
		out.append(c[i])
		out.append(c[(i + 1) % 4])
	return out


func _draw_frustum(cam: Camera3D) -> void:
	if cam.get_child_count() == 0:
		return
	var mi := cam.get_child(0) as MeshInstance3D
	var im := mi.mesh as ImmediateMesh
	var size: Vector2 = Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 16),
			ProjectSettings.get_setting("display/window/size/viewport_height", 9))
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for v in frustum(cam.fov, size.x / maxf(size.y, 1.0)):
		im.surface_add_vertex(v)
	im.surface_end()
