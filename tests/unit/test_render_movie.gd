extends "res://tests/test_base.gd"
## Stage 8 movie render (DESIGN_EDITOR 12): the Movie Maker command line from the project template.

const RenderMovie := preload("res://addons/cine_sequencer/editor/render_movie.gd")


func test_split_and_fill() -> void:
	eq(Array(RenderMovie.split_args('a  b "c d" e')), ["a", "b", "c d", "e"], "split, quotes keep spaces")
	eq(Array(RenderMovie.split_args("")), [], "empty")
	eq(RenderMovie.fill("--cine={seq} --x={nope}", {"seq": "res://a.tres"}), "--cine=res://a.tres --x={nope}", "fill")


func test_build_args() -> void:
	var seq := CineSequence.new()
	seq.fps = 24
	seq.take_over_path("res://movies_test/shot_a.tres")
	var v := RenderMovie.values_for(seq, "res://world.tscn", 1.0, 3.5)
	eq(v.name, "shot_a", "name")
	eq(v.scene, "res://world.tscn", "the edited scene without a preview scene")
	seq.preview_scene = "res://stage.tscn"
	v = RenderMovie.values_for(seq, "res://world.tscn", 1.0, 3.5)
	eq(v.scene, "res://stage.tscn", "the preview scene first")
	var args := RenderMovie.build_args("{scene} -- --cutscene={name} --from={start} --quit", v, "C:/out/a.avi", 24,
			Vector2i(1280, 720), "C:/proj")
	eq(Array(args), ["--path", "C:/proj", "--write-movie", "C:/out/a.avi", "--fixed-fps", "24",
			"--resolution", "1280x720", "res://stage.tscn", "--", "--cutscene=shot_a", "--from=1.0000", "--quit"],
			"engine options first, then the template")
	args = RenderMovie.build_args("x", v, "o.png", 30, Vector2i.ZERO, "p")
	ok(not Array(args).has("--resolution"), "the project's resolution")
	ok(RenderMovie.default_output(seq).ends_with("movies/shot_a.avi"), "default output")


func test_demo_template_is_set() -> void:
	var t := str(ProjectSettings.get_setting(RenderMovie.TEMPLATE_SETTING, ""))
	ok(t.contains("{name}") and t.contains("--quit"), "the demo project renders a cutscene by name and quits")
