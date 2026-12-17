extends SceneTree
## Regenerates the test assets from tests/fixtures.gd:
##   tests/sequences/standard.tres   the standard sequence (CineBuilder)
##   tests/scenes/demo.tscn          a scene with the bound nodes and a CinePlayer
## godot --headless --path . -s res://tests/build_test_sequences.gd

const Fx := preload("res://tests/fixtures.gd")
const SEQ_PATH := "res://tests/sequences/standard.tres"
const SCENE_PATH := "res://tests/scenes/demo.tscn"


func _initialize() -> void:
	var seq := Fx.build_sequence()
	DirAccess.make_dir_recursive_absolute("res://tests/sequences")
	print("sequence: ", error_string(ResourceSaver.save(seq, SEQ_PATH)))
	seq = load(SEQ_PATH)

	var root := Node3D.new()
	root.name = "Demo"
	root.set_script(load("res://tests/scenes/demo.gd"))
	Fx.make_nodes(root)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "Floor"
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor_mesh.mesh = pm
	floor_mesh.position.y = -0.5
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var player := CinePlayer.new()
	player.name = "CinePlayer"
	player.sequence = seq
	root.add_child(player)
	for n in root.get_children():
		n.owner = root
	var game_cam: Camera3D = root.get_node("GameCamera")
	game_cam.current = true
	var scene := PackedScene.new()
	scene.pack(root)
	DirAccess.make_dir_recursive_absolute("res://tests/scenes")
	print("scene: ", error_string(ResourceSaver.save(scene, SCENE_PATH)))
	root.free()
	quit()
