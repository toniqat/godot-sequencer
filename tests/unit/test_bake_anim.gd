extends "res://tests/test_base.gd"
## Imported animation bake (RUNTIME 3.8, Commands.bake_animation) and the Bone track: node transform
## tracks to a Transform track (Euler filtered), bone tracks to a Bone track, value tracks (camera
## fov, a bool) to Property tracks, child bindings made under the binding, skipped tracks (method,
## outside the node), the baked keys play the animation back, reduced keys, undo; the Bone track's
## pose, capture / restore, value scales and validation.

const Commands := preload("res://addons/cine_sequencer/editor/commands.gd")

var imported: Node3D
var body: Node3D
var skel: Skeleton3D
var cam: Camera3D
var ap: AnimationPlayer
var anim: Animation
var ur: UndoRedo


func before_each() -> void:
	ur = UndoRedo.new()
	imported = add_node(Node3D.new(), "Imported")
	body = Node3D.new()
	body.name = "Body"
	imported.add_child(body)
	skel = Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("hip")
	skel.add_bone("leg")
	skel.set_bone_parent(1, 0)
	imported.add_child(skel)
	cam = Camera3D.new()
	cam.name = "Cam"
	imported.add_child(cam)
	add_node(Node3D.new(), "Outside")
	ap = AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	imported.add_child(ap)
	anim = Animation.new()
	anim.resource_name = "take"
	anim.length = 1.0
	var i := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(i, "Body")
	anim.position_track_insert_key(i, 0.0, Vector3.ZERO)
	anim.position_track_insert_key(i, 1.0, Vector3(2, 0, 0))
	i = anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(i, "Body")
	# 170 to 190 degrees about Y: euler reads -170 at the end, the filter keeps it at 190.
	anim.rotation_track_insert_key(i, 0.0, Quaternion(Vector3.UP, deg_to_rad(170.0)))
	anim.rotation_track_insert_key(i, 1.0, Quaternion(Vector3.UP, deg_to_rad(190.0)))
	i = anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(i, "Skeleton3D:hip")
	anim.position_track_insert_key(i, 0.0, Vector3(0, 1, 0))
	anim.position_track_insert_key(i, 1.0, Vector3(0, 2, 0))
	i = anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(i, "Skeleton3D:leg")
	anim.rotation_track_insert_key(i, 0.0, Quaternion.IDENTITY)
	anim.rotation_track_insert_key(i, 1.0, Quaternion(Vector3.RIGHT, deg_to_rad(60.0)))
	i = anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(i, "Cam:fov")
	anim.track_insert_key(i, 0.0, 40.0)
	anim.track_insert_key(i, 1.0, 60.0)
	i = anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(i, "Body:visible")
	anim.value_track_set_update_mode(i, Animation.UPDATE_DISCRETE)
	anim.track_insert_key(i, 0.0, true)
	anim.track_insert_key(i, 0.5, false)
	i = anim.add_track(Animation.TYPE_METHOD)
	anim.track_set_path(i, "Body")
	anim.track_insert_key(i, 0.5, {"method": "queue_free", "args": []})
	i = anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(i, "../Outside")
	anim.position_track_insert_key(i, 0.0, Vector3.ZERO)
	var lib := AnimationLibrary.new()
	lib.add_animation(&"take", anim)
	ap.add_animation_library(&"", lib)


func after_each() -> void:
	ur.free()
	super.after_each()


func _seq() -> CineSequence:
	var b := CineBuilder.new(3.0, 30)
	b.possess("imp", {path = "Imported"})
	return b.build()


func test_bake_tracks_and_bindings() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var bnd: CineBinding = seq.bindings[0]
	var r := cmd.bake_animation(bnd, imported, ap.get_node(ap.root_node), anim, 0.5, 0.0)
	eq(r.bindings.size(), 3, "child bindings for Body, Skeleton3D, Cam")
	eq(r.tracks.size(), 4, "transform, bones, fov, visible")
	eq(r.skipped.size(), 2, "the method track and the node outside")
	ok(Array(r.skipped).any(func(s): return "outside" in s), "outside reported")
	var names := bnd.children.map(func(c): return str(c.lookup.path))
	ok(names.has("Body") and names.has("Skeleton3D") and names.has("Cam"), "lookup paths from the bound node")
	var bt: CineBoneTrack = null
	for c in bnd.children:
		for t in c.tracks:
			if t is CineBoneTrack:
				bt = t
	eq(bt.bones, PackedStringArray(["hip", "leg"]), "bones listed")
	eq(bt.sections[0].start, 0.5, "section from the playhead")
	eq(bt.sections[0].channels[&"hip/loc.y"].key_count(), 31, "a key every frame")
	ur.undo()
	eq(bnd.children.size(), 0, "undo removes the bindings")
	ur.redo()
	eq(bnd.children.size(), 3, "redo")


func test_baked_keys_play_the_animation() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	cmd.bake_animation(seq.bindings[0], imported, imported, anim, 0.5, 0.0)
	var p := make_player(seq)
	for t in [0.0, 0.25, 0.5, 0.8, 1.0]:
		p.seek(0.5 + t)
		near_v3(body.position, anim.position_track_interpolate(0, t), 1e-4, "body position at %.2f" % t)
		var q := anim.rotation_track_interpolate(1, t)
		ok(body.quaternion.is_equal_approx(q) or body.quaternion.is_equal_approx(-q), "body rotation at %.2f" % t)
		near(cam.fov, lerpf(40.0, 60.0, t), 1e-3, "fov at %.2f" % t)
		near_v3(skel.get_bone_pose_position(0), Vector3(0, 1 + t, 0), 1e-4, "hip at %.2f" % t)
		var lq := anim.rotation_track_interpolate(3, t)
		ok(skel.get_bone_pose_rotation(1).is_equal_approx(lq) or skel.get_bone_pose_rotation(1).is_equal_approx(-lq),
				"leg at %.2f" % t)
		eq(body.visible, t < 0.5, "visible at %.2f" % t)
	p.stop()
	var rot_y: CineChannel = null
	for c in seq.bindings[0].children:
		for t in c.tracks:
			if t is CineTransformTrack:
				rot_y = t.sections[0].channels[&"rot.y"]
	near(rot_y.values[rot_y.key_count() - 1], 190.0, 1e-3, "rotation unwrapped past 180")


func test_reduced_bake() -> void:
	var seq := _seq()
	var cmd := Commands.new(ur, seq)
	var r := cmd.bake_animation(seq.bindings[0], imported, imported, anim, 0.0, 0.001)
	var bt: CineBoneTrack = null
	for t in r.tracks:
		if t is CineBoneTrack:
			bt = t
	ok(bt.sections[0].channels[&"hip/loc.y"].key_count() <= 3, "a straight line needs few keys")
	var p := make_player(seq)
	p.seek(0.5)
	near(skel.get_bone_pose_position(0).y, 1.5, 1e-3, "still plays the same")
	p.stop()


func test_bone_track_pose_restore_and_scale() -> void:
	skel.set_bone_pose_position(0, Vector3(0, 9, 0))
	var b := CineBuilder.new(1.0, 30)
	var sb := b.possess("skel", {path = "Imported/Skeleton3D"})
	var seq := b.build()
	var bt := CineBoneTrack.new()
	bt.bones = PackedStringArray(["hip", "nope"])
	bt.completion = CineTrack.Completion.RESTORE
	var s := CineSection.make(0.0, 1.0)
	s.ensure_channel(&"hip/loc.x").add_key(0.0, 3.0)
	s.ensure_channel(&"hip/rot.y").add_key(0.0, 90.0)
	bt.add_section(s)
	sb.tracks.append(bt)
	seq.ensure_ids()
	var p := make_player(seq)
	p.seek(0.5)
	near_v3(skel.get_bone_pose_position(0), Vector3(3, 9, 0), 1e-5, "keyed x, captured y")
	ok(skel.get_bone_pose_rotation(0).is_equal_approx(Quaternion(Vector3.UP, PI / 2)), "rotation")
	eq(bt.channels().size(), 18, "nine channels per listed bone")
	eq(str(bt.channels()[0].group), "hip", "grouped by bone")
	var ctx := CineContext.new()
	ctx.targets[&"skel"] = skel
	ctx.current_binding = &"skel"
	var msgs := bt.validate(s, ctx)
	ok(msgs.size() == 1 and "nope" in str(msgs[0].text), "a bone missing from the skeleton is reported")
	p.stop()
	near_v3(skel.get_bone_pose_position(0), Vector3(0, 9, 0), 1e-5, "restored")
	eq(Commands.angle_period(bt, &"hip/rot.y"), 360.0, "the Euler filter sees bone rotations")
	# Value scale from a template Sub.
	var pb := CineBuilder.new(1.0, 30)
	var host := pb.possess("host", {path = "Imported/Skeleton3D"})
	pb.sub_on(host, 0.0, 1.0, seq, {scale_loc = 0.5})
	sb.lookup = {}
	var q := make_player(pb.build())
	q.seek(0.5)
	near(skel.get_bone_pose_position(0).x, 1.5, 1e-5, "location scale on a bone")
	q.stop()
