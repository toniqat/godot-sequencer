@tool
extends RefCounted
## Movie render (DESIGN_EDITOR 12, stage 8): the command line that runs the game with Godot's Movie
## Maker (`--write-movie <file> --fixed-fps <n>`) so it plays a sequence and writes it to a file.
## The plugin only builds the arguments: the project setting TEMPLATE_SETTING holds what the game
## needs to play one sequence and quit when done (its scene, its own user arguments), with
## placeholders:
##   {seq}    the sequence's resource path        {name}  its file name without extension
##   {scene}  its preview scene (else the edited scene)
##   {start}  {end}  the range in seconds          {fps}   the frame rate
## Example (the demo): `res://demo/world/demo_world.tscn -- --cutscene={name} --auto=45 --quit`.
## The game must quit when the sequence ends (Movie Maker writes the file on exit).
## Pure string code, unit tested. Editor only, no class_name.

const TEMPLATE_SETTING := "cine_sequencer/render_args_template"


## Splits a command line on spaces; "double quoted" parts keep their spaces (the quotes go).
static func split_args(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	var quoted := false
	var has := false
	for ch in text:
		if ch == "\"":
			quoted = not quoted
			has = true
		elif ch == " " and not quoted:
			if has:
				out.append(cur)
			cur = ""
			has = false
		else:
			cur += ch
			has = true
	if has:
		out.append(cur)
	return out


## The template with its {placeholders} replaced (unknown ones are left as they are).
static func fill(template: String, values: Dictionary) -> String:
	var s := template
	for k in values:
		s = s.replace("{%s}" % k, str(values[k]))
	return s


## The values of the placeholders for a sequence.
static func values_for(seq: CineSequence, scene: String, start: float, end: float) -> Dictionary:
	return {
		"seq": seq.resource_path,
		"name": seq.resource_path.get_file().get_basename(),
		"scene": seq.preview_scene if seq.preview_scene != "" else scene,
		"start": "%.4f" % start,
		"end": "%.4f" % end,
		"fps": str(seq.fps),
	}


## The arguments for OS.create_process(OS.get_executable_path(), ...): the project, Movie Maker,
## the resolution (size.x <= 0: the project's), then the template.
static func build_args(template: String, values: Dictionary, out_path: String, fps: int, size: Vector2i,
		project_path: String) -> PackedStringArray:
	var args := PackedStringArray(["--path", project_path, "--write-movie", out_path, "--fixed-fps", str(maxi(fps, 1))])
	if size.x > 0 and size.y > 0:
		args.append_array(["--resolution", "%dx%d" % [size.x, size.y]])
	args.append_array(split_args(fill(template, values)))
	return args


## The default output file: user://movies/<name>.avi as an absolute path.
static func default_output(seq: CineSequence) -> String:
	var n := seq.resource_path.get_file().get_basename() if seq.resource_path != "" else "sequence"
	return ProjectSettings.globalize_path("user://movies/%s.avi" % n)
