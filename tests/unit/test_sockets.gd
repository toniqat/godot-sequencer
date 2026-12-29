extends "res://tests/test_base.gd"
## Sockets on bones (RUNTIME 3.5): an Attach track and the camera rigs read a BoneAttachment3D in the
## frame a track moved its bone. The engine alone moves the attachment one frame later, so every
## check here reads the result right after the evaluation, without a frame in between.

const DT := 1.0 / 30.0


## Moves the bone it is given sideways, as an IK modifier would.
class PushModifier extends SkeletonModifier3D:
	func _process_modification() -> void:
		var sk := get_skeleton()
		sk.set_bone_pose_position(0, sk.get_bone_pose_position(0) + Vector3(0, 0, 3))


var hero: Node3D
var skel: Skeleton3D
var hand: BoneAttachment3D
var prop: Node3D


func before_each() -> void:
	hero = add_node(Node3D.new(), "Hero")
	hero.position = Vector3(1, 0, 0)
	skel = _skeleton("hand")
	hero.add_child(skel)
	hand = _attachment("hand")
	skel.add_child(hand)
	var grip := Node3D.new()
	grip.name = "Grip"
	grip.position = Vector3(0, 0.5, 0)
	hand.add_child(grip)
	prop = add_node(Node3D.new(), "Prop")


func _skeleton(bone: String) -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.name = "Skeleton3D"
	sk.add_bone(bone)
	return sk


func _attachment(bone: String) -> BoneAttachment3D:
	var a := BoneAttachment3D.new()
	a.name = "Hand"
	a.bone_name = bone
	return a


## A binding of a skeleton whose bone goes from 0 to 10 along x in two seconds.
func _moving_bone(b: CineBuilder, id: String, path: String, bone: String) -> CineBinding:
	var sb := b.possess(id, {path = path})
	var h := b.track(sb, "Bone")
	(h.track as CineBoneTrack).bones = PackedStringArray([bone])
	h.section(0.0, 2.0).channel_key(StringName(bone + "/loc.x"), 0.0, 0.0) \
			.channel_key(StringName(bone + "/loc.x"), 2.0, 10.0)
	return sb


func _attach_seq(socket: String) -> CineSequence:
	var b := CineBuilder.new(2.0, 30)
	_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
	b.possess("hero", {path = "Hero"})
	var pb := b.possess("prop", {path = "Prop"})
	b.track(pb, "Attach").section(0.0, 2.0, {parent = &"hero", socket = socket})
	return b.build()


func test_attach_follows_the_bone_in_the_same_frame() -> void:
	await tree.process_frame
	var p := make_player(_attach_seq("Skeleton3D/Hand"))
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0, 0), 1e-4, "after one seek")
	p.seek(0.4)
	near_v3(prop.global_position, Vector3(3, 0, 0), 1e-4, "after a seek back")
	p.stop()


func test_socket_below_the_attachment() -> void:
	await tree.process_frame
	var p := make_player(_attach_seq("Skeleton3D/Hand/Grip"))
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0.5, 0), 1e-4, "a node under the attachment")
	p.stop()


func test_attachment_bound_itself() -> void:
	await tree.process_frame
	var b := CineBuilder.new(2.0, 30)
	_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
	b.possess("hand", {path = "Hero/Skeleton3D/Hand"})
	b.track(b.possess("prop", {path = "Prop"}), "Attach").section(0.0, 2.0, {parent = &"hand"})
	var p := make_player(b.build())
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0, 0), 1e-4, "no socket: the parent is the attachment")
	p.stop()


func test_seek_equals_play() -> void:
	await tree.process_frame
	var p := make_player(_attach_seq("Skeleton3D/Hand"))
	p.play()
	for i in 15:
		p.advance(DT)
	var played := prop.global_position
	var t := p.time
	p.stop()
	var q := make_player(_attach_seq("Skeleton3D/Hand"))
	q.seek(t)
	near_v3(prop.global_position, played, 1e-4, "seek == play")
	near(played.x, 1.0 + 5.0 * t, 1e-3, "at the bone of this frame")
	q.stop()


func test_skeleton_modifiers_are_in_the_socket() -> void:
	skel.add_child(PushModifier.new())
	await tree.process_frame
	var p := make_player(_attach_seq("Skeleton3D/Hand"))
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0, 3), 1e-4, "the bone after the modifier")
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0, 3), 1e-4, "not added up by another evaluation")
	near_v3(skel.get_bone_pose_position(0), Vector3(5, 0, 0), 1e-4, "the bone's own pose is left alone")
	p.stop()


func test_external_skeleton() -> void:
	var ext := _attachment("hand")
	add_node(ext, "Ext")
	ext.set_use_external_skeleton(true)
	ext.set_external_skeleton(ext.get_path_to(skel))
	ext.bone_name = "hand"
	await tree.process_frame
	var b := CineBuilder.new(2.0, 30)
	_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
	b.possess("ext", {path = "Ext"})
	b.track(b.possess("prop", {path = "Prop"}), "Attach").section(0.0, 2.0, {parent = &"ext"})
	var p := make_player(b.build())
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(6, 0, 0), 1e-4, "an attachment outside its skeleton")
	p.stop()


func test_skeleton_on_another_skeletons_bone() -> void:
	var glove := _skeleton("finger")
	glove.name = "Glove"
	hand.add_child(glove)
	var tip := _attachment("finger")
	tip.name = "Tip"
	glove.add_child(tip)
	await tree.process_frame
	var b := CineBuilder.new(2.0, 30)
	_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
	_moving_bone(b, "glove", "Hero/Skeleton3D/Hand/Glove", "finger")
	b.possess("glove2", {path = "Hero/Skeleton3D/Hand/Glove"})
	b.track(b.possess("prop", {path = "Prop"}), "Attach").section(0.0, 2.0, {parent = &"glove2", socket = "Tip"})
	var p := make_player(b.build())
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(11, 0, 0), 1e-4, "both bones are of this frame")
	p.stop()


func test_rig_target_on_a_bone() -> void:
	var out_cam: Camera3D = add_node(Camera3D.new(), "OutCam")
	await tree.process_frame
	for socket in ["Skeleton3D/Hand", ""]:
		var b := CineBuilder.new(2.0, 30)
		_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
		var target := b.possess("target", {path = "Hero" if socket != "" else "Hero/Skeleton3D/Hand"})
		var cam := b.spawn_camera("cam", {"transform": Transform3D(Basis.IDENTITY, Vector3(0, 0, 10))})
		b.cut(0.0, cam)
		b.look_at(cam, target, 0.0, 2.0, {socket = socket})
		var p := make_player(b.build())
		p.output_camera = out_cam
		p.seek(1.0)
		var dir := (Vector3(6, 0, 0) - out_cam.global_position).normalized()
		near(dir.dot(-out_cam.global_basis.z), 1.0, 1e-5, "looks at the bone of this frame (socket '%s')" % socket)
		p.stop()


func test_plain_sockets_and_nodes_still_work() -> void:
	var plain := Node3D.new()
	plain.name = "Plain"
	plain.position = Vector3(0, 2, 0)
	hero.add_child(plain)
	var p := make_player(_attach_seq("Plain"))
	p.seek(1.0)
	near_v3(prop.global_position, Vector3(1, 2, 0), 1e-4, "a node that is on no bone")
	p.stop()
	CineAttachTrack.refresh_bones(null)
	CineAttachTrack.refresh_bones(hero)
	ok(true, "nothing to refresh is not an error")


# --- a bone by its name (RUNTIME 3.11) ------------------------------------------------------------

func _attach_params(params: Dictionary) -> CineSequence:
	var b := CineBuilder.new(2.0, 30)
	_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
	b.possess("hero", {path = "Hero"})
	b.track(b.possess("prop", {path = "Prop"}), "Attach").section(0.0, 2.0, params)
	return b.build()


func _sockets(p: CinePlayer) -> Array:
	return p.get_children(true).filter(func(c): return c is BoneAttachment3D and not c.is_queued_for_deletion())


func test_bone_name_is_the_same_as_an_attachment() -> void:
	skel.set_bone_rest(0, Transform3D(Basis(Vector3.UP, 0.5), Vector3.ZERO))
	skel.set_bone_pose_rotation(0, Quaternion(Vector3.UP, 0.7))
	skel.add_child(PushModifier.new())
	await tree.process_frame
	var by_node := make_player(_attach_seq("Skeleton3D/Hand"))
	by_node.seek(1.3)
	var want := prop.global_transform
	by_node.stop()
	for params in [{parent = &"skel", bone = "hand"}, {parent = &"hero", bone = "hand"},
			{parent = &"hero", socket = "Skeleton3D", bone = "hand"}]:
		prop.transform = Transform3D.IDENTITY
		var p := make_player(_attach_params(params))
		p.seek(1.3)
		near_xf(prop.global_transform, want, 1e-4, "place and turn, IK included: %s" % params)
		p.seek(0.4)
		near(prop.global_position.x, 3.0, 1e-4, "of this frame after another seek")
		eq(_sockets(p).size(), 1, "one node for the bone")
		p.stop()
		eq(_sockets(p).size(), 0, "gone after the session")


func test_bone_that_does_not_resolve() -> void:
	await tree.process_frame
	for params in [{parent = &"hero", bone = "tail"}, {parent = &"hero", socket = "Nope", bone = "hand"}]:
		var p := make_player(_attach_params(params))
		p.seek(1.0)
		near_v3(prop.global_position, Vector3.ZERO, 1e-6, "left alone: %s" % params)
		p.stop()
	var ctx := CineContext.new()
	ctx.targets = {&"hero": hero, &"prop": prop}
	var s := CineSection.make(0, 1)
	for c in [["hero", "hand", 0], ["hero", "tail", 1], ["prop", "hand", 1], ["gone", "hand", 0], ["hero", "", 0]]:
		s.params = {"parent": StringName(c[0]), "bone": c[1]}
		eq(CineAttachTrack.new().validate(s, ctx).size(), c[2], "check of %s" % [c])


func test_bone_name_in_a_subsequence() -> void:
	await tree.process_frame
	var b := CineBuilder.new(4.0, 30)
	b.sub(1.0, 3.0, _attach_params({parent = &"hero", bone = "hand"}))
	var p := make_player(b.build())
	p.seek(2.0)
	near_v3(prop.global_position, Vector3(6, 0, 0), 1e-4, "in the child's time")
	p.stop()


func test_rigs_on_a_bone_name() -> void:
	var out_cam: Camera3D = add_node(Camera3D.new(), "OutCam")
	await tree.process_frame
	for kind in ["look", "orbit", "framing"]:
		var b := CineBuilder.new(2.0, 30)
		_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
		var target := b.possess("hero", {path = "Hero"})
		var cam := b.spawn_camera("cam", {"transform": Transform3D(Basis.IDENTITY, Vector3(0, 0, 10))})
		b.cut(0.0, cam)
		match kind:
			"look":
				b.look_at(cam, target, 0.0, 2.0, {bone = "hand"})
			"orbit":
				b.orbit(cam, target, 0.0, 2.0, {bone = "hand"})
			"framing":
				b.framing(cam, [{binding = target, bone = "hand"}], 0.0, 2.0)
		var p := make_player(b.build())
		p.output_camera = out_cam
		p.seek(1.0)
		var dir := (Vector3(6, 0, 0) - out_cam.global_position).normalized()
		near(dir.dot(-out_cam.global_basis.z), 1.0, 1e-5, "%s: at the bone" % kind)
		p.stop()


# --- a camera on a bone ---------------------------------------------------------------------------

func test_camera_on_a_bone() -> void:
	var out_cam: Camera3D = add_node(Camera3D.new(), "OutCam")
	var head_cam := Camera3D.new()
	head_cam.name = "HeadCam"
	head_cam.position = Vector3(0, 0, 2)
	hand.add_child(head_cam)
	var target := add_node(Node3D.new(), "Target") as Node3D
	target.position = Vector3(0, 0, -20)
	await tree.process_frame
	for rig in [false, true]:
		var b := CineBuilder.new(2.0, 30)
		_moving_bone(b, "skel", "Hero/Skeleton3D", "hand")
		var cam := b.possess("cam", {path = "Hero/Skeleton3D/Hand/HeadCam"})
		b.cut(0.0, cam)
		if rig:
			b.look_at(cam, b.possess("target", {path = "Target"}), 0.0, 2.0)
		var p := make_player(b.build())
		p.output_camera = out_cam
		p.seek(1.0)
		near_v3(out_cam.global_position, Vector3(6, 0, 2), 1e-4, "at the bone of this frame (rig %s)" % rig)
		p.seek(0.4)
		near_v3(out_cam.global_position, Vector3(3, 0, 2), 1e-4, "after a seek back (rig %s)" % rig)
		p.stop()
