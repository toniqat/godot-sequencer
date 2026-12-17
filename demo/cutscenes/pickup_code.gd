extends RefCounted
## Cutscene A, code version: how a game typically writes a cutscene before it has a sequencer, an
## await chain with timers and tweens. Kept as the reference for the sequence version
## (sequences.gd build_pickup): its recording is the golden (demo/golden/pickup.golden.json).
##
## The hero starts wherever the player left it, looks around, walks to the item (the walk length
## depends on the start), picks it up, holds it up, and the camera blends back to the game camera.
##
## `w` is the world (demo_world.gd): hero, cutscene_camera, game_camera, wait(), mark(),
## give_item(), game_camera_state().

const DemoEase := preload("res://demo/demo_ease.gd")
const Staging := preload("res://demo/cutscenes/staging.gd")


func run(w: Node) -> void:
	var hero: Node3D = w.hero
	var cam: Camera3D = w.cutscene_camera
	var cut := {"transform": Staging.look(Staging.PICKUP_CAM_POS, Staging.PICKUP_CAM_LOOK),
			"fov": Staging.PICKUP_CAM_FOV}
	_apply(cam, w.game_camera_state())
	cam.make_current()
	_blend_camera(w, cam, cut, true, 0.6)       # runs alongside

	hero.play_pose("look_left", 0.3)
	await w.wait(0.7)
	hero.play_pose("look_right", 0.4)
	await w.wait(0.8)
	hero.play_pose("idle", 0.3)
	await w.wait(0.4)

	w.mark("walk")
	w.mark("gate:walked")                       # same names as the sequence version records
	await hero.walk_to(Staging.ITEM_SPOT)

	hero.play_pose("crouch", 0.25)
	await w.wait(0.35)
	w.give_item()
	w.mark("pickup")
	hero.play_pose("hold_up", 0.3)
	await w.wait(0.9)
	hero.play_pose("idle", 0.4)
	await _blend_camera(w, cam, cut, false, 0.8)
	w.game_camera.make_current()


## Tweens the cutscene camera between the cut and the (moving) game camera. Returns the tween's
## finished signal.
func _blend_camera(w: Node, cam: Camera3D, cut: Dictionary, from_game: bool, seconds: float) -> Signal:
	var tw: Tween = w.create_tween()
	tw.tween_method(func(u: float) -> void:
		var g: Dictionary = w.game_camera_state()
		var e := DemoEase.smooth(u)
		_apply(cam, _blend(g, cut, e) if from_game else _blend(cut, g, e)), 0.0, 1.0, seconds)
	return tw.finished


static func _blend(a: Dictionary, b: Dictionary, e: float) -> Dictionary:
	var xa: Transform3D = a.transform
	var xb: Transform3D = b.transform
	var q := xa.basis.get_rotation_quaternion().slerp(xb.basis.get_rotation_quaternion(), e)
	return {"transform": Transform3D(Basis(q), xa.origin.lerp(xb.origin, e)),
			"fov": lerpf(a.fov, b.fov, e)}


static func _apply(cam: Camera3D, s: Dictionary) -> void:
	cam.global_transform = (s.transform as Transform3D).orthonormalized()
	cam.fov = s.fov
