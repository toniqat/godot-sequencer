extends SceneTree
## Regenerates the demo assets:
##   demo/character/character.tscn   the jointed character made of primitive shapes
##   demo/world/demo_world.tscn       the demo world (floor, item, friend, cameras, HUD)
##   demo/world/door_world.tscn       a room door (no cutscene camera)
##   demo/sequences/door.tres         its sequence
##   demo/sequences/pickup.tres       cutscene A, sequence version (cutscenes/sequences.gd)
##   demo/sequences/duet.tres         cutscene B
##   demo/sequences/camera.tres       cutscene C (camera rigs, three Shot sections)
##   demo/sequences/camera_shot_*.tres  its shots (rail, orbit, two)
## godot --headless --path . -s res://demo/build_demo.gd

const Register := preload("res://demo/demo_register.gd")
const Staging := preload("res://demo/cutscenes/staging.gd")
const Sequences := preload("res://demo/cutscenes/sequences.gd")
const CHARACTER_PATH := "res://demo/character/character.tscn"
const WORLD_PATH := "res://demo/world/demo_world.tscn"
const DOOR_WORLD_PATH := "res://demo/world/door_world.tscn"
const DOOR_PATH := "res://demo/sequences/door.tres"


func _initialize() -> void:
	Register.register()
	var ok := true
	ok = _save(_make_character(), CHARACTER_PATH) and ok
	ok = _save(_make_world(), WORLD_PATH) and ok
	DirAccess.make_dir_recursive_absolute("res://demo/sequences")
	ok = _save_seq(Sequences.build_pickup(), "res://demo/sequences/pickup.tres") and ok
	ok = _save_seq(Sequences.build_duet(), "res://demo/sequences/duet.tres") and ok
	ok = _save_seq(Sequences.build_door(), DOOR_PATH) and ok
	ok = _save(_make_door_world(), DOOR_WORLD_PATH) and ok
	# Cutscene C: the shots in their own files (a shot can get takes), then the root.
	var shots := Sequences.build_camera_shots()
	for i in shots.size():
		var shot_path := "res://demo/sequences/camera_shot_%s.tres" % ["rail", "orbit", "two"][i]
		ok = _save_seq(shots[i], shot_path) and ok
		shots[i].take_over_path(shot_path)
	ok = _save_seq(Sequences.build_camera(shots), "res://demo/sequences/camera.tres") and ok
	# Project callables in the registry's static variables crash at exit otherwise.
	CineRegistry.clear()
	quit(0 if ok else 1)


func _save(root: Node, path: String) -> bool:
	_own(root, root)
	var scene := PackedScene.new()
	var err := scene.pack(root)
	if err == OK:
		err = ResourceSaver.save(scene, path)
	print("%s: %s" % [path, error_string(err)])
	root.free()
	return err == OK


func _save_seq(seq: CineSequence, path: String) -> bool:
	var err := ResourceSaver.save(seq, path)
	print("%s: %s" % [path, error_string(err)])
	return err == OK


func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		# Children of instanced scenes belong to that scene.
		if c.owner == null:
			c.owner = root
		if c.scene_file_path == "":
			_own(c, root)


# --- character ----------------------------------------------------------------------------------

func _make_character() -> Node3D:
	var body := _material(Color(0.25, 0.45, 0.85))
	var skin := _material(Color(0.95, 0.8, 0.65))
	var dark := _material(Color(0.15, 0.15, 0.2))
	var root := Node3D.new()
	root.name = "Character"
	root.set_script(load("res://demo/character/demo_character.gd"))
	var hips := _joint(root, "Hips", Vector3(0, 0.95, 0))
	var torso := _joint(hips, "Torso", Vector3.ZERO)
	_capsule(torso, "TorsoMesh", 0.17, 0.62, Vector3(0, 0.3, 0), body)
	var head := _joint(torso, "Head", Vector3(0, 0.66, 0))
	var head_mesh := MeshInstance3D.new()
	head_mesh.name = "HeadMesh"
	var sm := SphereMesh.new()
	sm.radius = 0.14
	sm.height = 0.28
	head_mesh.mesh = sm
	head_mesh.position = Vector3(0, 0.1, 0)
	head_mesh.material_override = skin
	head.add_child(head_mesh)
	var nose := MeshInstance3D.new()
	nose.name = "Nose"
	var nb := BoxMesh.new()
	nb.size = Vector3(0.05, 0.05, 0.08)
	nose.mesh = nb
	nose.position = Vector3(0, 0.1, -0.15)
	nose.material_override = dark
	head.add_child(nose)
	for side in [["L", -1.0], ["R", 1.0]]:
		var s: String = side[0]
		var x: float = side[1]
		var arm := _joint(torso, s + "Arm", Vector3(0.25 * x, 0.52, 0))
		_capsule(arm, s + "ArmMesh", 0.055, 0.32, Vector3(0, -0.14, 0), body)
		var fore := _joint(arm, s + "Forearm", Vector3(0, -0.29, 0))
		_capsule(fore, s + "ForearmMesh", 0.05, 0.3, Vector3(0, -0.14, 0), skin)
		var leg := _joint(hips, s + "Leg", Vector3(0.1 * x, 0, 0))
		_capsule(leg, s + "LegMesh", 0.075, 0.48, Vector3(0, -0.22, 0), dark)
		var shin := _joint(leg, s + "Shin", Vector3(0, -0.46, 0))
		_capsule(shin, s + "ShinMesh", 0.065, 0.46, Vector3(0, -0.22, 0), dark)
	var gaze := Node.new()
	gaze.name = "Gaze"
	gaze.set_script(load("res://demo/character/gaze.gd"))
	root.add_child(gaze)
	return root


func _joint(parent: Node, joint_name: String, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.name = joint_name
	j.position = pos
	parent.add_child(j)
	return j


func _capsule(parent: Node, mesh_name: String, radius: float, height: float, pos: Vector3,
		mat: Material) -> void:
	var m := MeshInstance3D.new()
	m.name = mesh_name
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = height
	m.mesh = cm
	m.position = pos
	m.material_override = mat
	parent.add_child(m)


func _material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


# --- world --------------------------------------------------------------------------------------

func _make_world() -> Node3D:
	var root := Node3D.new()
	root.name = "DemoWorld"
	root.set_script(load("res://demo/world/demo_world.gd"))

	var env := WorldEnvironment.new()
	env.name = "Environment"
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.65, 0.75)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Floor"
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor_mesh.mesh = pm
	floor_mesh.material_override = _material(Color(0.45, 0.5, 0.4))
	root.add_child(floor_mesh)

	var item := MeshInstance3D.new()
	item.name = "Item"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.24, 0.24, 0.24)
	item.mesh = bm
	item.material_override = _material(Color(0.95, 0.75, 0.2))
	item.position = Staging.ITEM_POS
	root.add_child(item)

	var friend: Node3D = load(CHARACTER_PATH).instantiate()
	friend.name = "Friend"
	friend.position = Staging.FRIEND_POS
	friend.rotation_degrees = Vector3(0, Staging.FRIEND_YAW, 0)
	root.add_child(friend)

	var rail := Staging.make_rail()
	root.add_child(rail)

	var game_cam := Camera3D.new()
	game_cam.name = "GameCamera"
	game_cam.transform = Staging.game_camera_xf(Staging.HERO_START)
	game_cam.fov = Staging.GAME_CAM_FOV
	game_cam.current = true
	root.add_child(game_cam)
	var cut_cam := Camera3D.new()
	cut_cam.name = "CutsceneCamera"
	root.add_child(cut_cam)

	var hud := CanvasLayer.new()
	hud.name = "HUD"
	root.add_child(hud)
	var fade := ColorRect.new()
	fade.name = "Fade"
	fade.color = Color(0, 0, 0, 0)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(fade)
	var label := Label.new()
	label.name = "Dialogue"
	label.visible = false
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -120
	label.offset_bottom = -40
	hud.add_child(label)
	return root


# --- door ---------------------------------------------------------------------------------------

func _make_door_world() -> Node3D:
	var root := Node3D.new()
	root.name = "DoorWorld"
	root.set_script(load("res://demo/world/door_world.gd"))
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-40, 25, 0)
	sun.light_energy = 0.6
	root.add_child(sun)
	var wall := _material(Color(0.5, 0.5, 0.55))
	_box(root, "Floor", Vector3(8, 0.1, 8), Vector3(0, -0.05, 0), _material(Color(0.35, 0.33, 0.3)))
	_box(root, "WallL", Vector3(3, 2.6, 0.2), Vector3(-2, 1.3, 0), wall)
	_box(root, "WallR", Vector3(3, 2.6, 0.2), Vector3(2, 1.3, 0), wall)
	_box(root, "WallTop", Vector3(1, 0.5, 0.2), Vector3(0, 2.35, 0), wall)
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	pivot.position = Vector3(-0.5, 0, 0)
	root.add_child(pivot)
	_box(pivot, "Panel", Vector3(1, 2.1, 0.08), Vector3(0.5, 1.05, 0), _material(Color(0.55, 0.32, 0.18)))
	_box(pivot, "Handle", Vector3(0.18, 0.04, 0.06), Vector3(0.85, 1.0, 0.08), _material(Color(0.9, 0.8, 0.4)))
	var light := OmniLight3D.new()
	light.name = "RoomLight"
	light.position = Vector3(0, 1.8, -1.5)
	light.light_color = Color(1.0, 0.85, 0.6)
	light.light_energy = 0.0
	root.add_child(light)
	var cam := Camera3D.new()
	cam.name = "Camera"
	cam.transform = Staging.look(Vector3(1.2, 1.7, 3.6), Vector3(0, 1.1, 0))
	cam.current = true
	root.add_child(cam)
	var player := CinePlayer.new()
	player.name = "DoorPlayer"
	player.sequence = load(DOOR_PATH)
	root.add_child(player)
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	root.add_child(hud)
	var label := Label.new()
	label.name = "Hint"
	label.position = Vector2(16, 16)
	hud.add_child(label)
	return root


func _box(parent: Node, box_name: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	m.name = box_name
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
