# cine_tools

Development only add-on for `cine_sequencer`: Take Recorder and golden tests (the live link is in
`cine_sequencer` itself: `runtime/cine_live.gd`, `editor/live_editor.gd`). It depends on `cine_sequencer` only and is
excluded from export as a whole (`addons/cine_tools/*` in the export filter). Scripts here have no
`class_name`: `preload` them.

| File | Role |
|---|---|
| `recorder/recorder.gd` | Take Recorder node. Samples named sources once per frame, writes a golden JSON and a Reference sequence |
| `recorder/recording.gd` | Recording data: per frame channel values and event frames. JSON save / load, conversion to a `CineSequence` of Reference tracks |
| `golden/dump.gd` | Fixed step dump of a `CinePlayer` playback without real frames (tests) |
| `golden/diff.gd` | Compares two recordings with tolerances. Library (`compare`, `format_report`) and headless CLI |

## Recording a cutscene

Load the recorder only when it exists, so release builds (where the folder is not exported) are
not affected:

```gdscript
const _TOOLS := "res://addons/cine_tools/recorder/recorder.gd"
if OS.has_feature("editor") and ResourceLoader.exists(_TOOLS):
	recorder = load(_TOOLS).new()
	add_child(recorder)
```

Then, at the start of the cutscene:

```gdscript
var sources := [
	{name = "hero", target = $Hero, sampler = "transform"},
	{name = "fade", target = $Fade, sampler = "property:modulate:a"},
	{name = "camera", sampler = "camera", target = func(): return get_viewport().get_camera_3d()},
]
recorder.begin("pickup", sources)      # code cutscene; call recorder.mark("pickup") on events
# ... later
recorder.end()

# or, for a CinePlayer: begins now, marks events and gates, ends when the player finishes
recorder.record_player(player, "pickup", sources)
player.play()
```

- `target` is a node / object, or a callable returning one every frame.
- `sampler` is a name registered with `CineRegistry.register_sampler` (built-in: `transform`,
  `camera`, `property:<path>`) or a callable `(target) -> Dictionary`.
- The recorder only records when enabled: `recorder.enabled = true`, or run with
  `--cine-record=<names>` (comma separated, `*` for all). `--cine-out=<dir>` sets the output folder
  (default `user://cine`).
- Run with `--fixed-fps 30`. Frame k is the state after k full frames (sampled at the start of the
  next frame, tweens included); `end()` adds the state at the moment it is called. The recorder
  sets `Engine.physics_jitter_fix` to 0 when it is created with `--cine-record` (and in `begin()`)
  so every frame step is exactly 1 / fps, also when the recording starts after the first frame.
- Output: `<out>/<name>.golden.json` and `<out>/_ref/<name>.ref.tres` (a sequence with one
  Reference track per source; sources under the current scene become possessable bindings).

```
<godot> --headless --path . --fixed-fps 30 -- --cine-record=pickup
```

## Comparing two recordings

```
<godot> --headless --path . -s res://addons/cine_tools/golden/diff.gd -- <golden> <new>
        [--tol-pos 0.01] [--tol-deg 0.5] [--tol-fov 0.1] [--tol-value 0.001] [--tol-event 1]
        [--ignore "hero.skirt*,camera.fov"] [--align markers] [--exact] [--quiet]
```

Prints the largest error of every channel with its frame, and the frame ranges over tolerance.
Exit code 0 = pass, 1 = fail, 2 = unreadable file. `--exact` checks determinism (tolerance 1e-9,
events on the same frame). `--align markers` maps the frames between events found in both
recordings onto each other, for segments whose length may change; after the last shared event the
frames map 1:1 again, and frames past the end of the new recording compare with its last frame
(a tween reports `finished` one step after it reached its end value, so a code cutscene often
records one more frame than its sequence version).

On Godot 4.5 the process crashes at exit (code 139) when the plugin is enabled; read the
`result:` line there.

## Tests

`tests/unit/test_tools.gd` (unit tests and the in-process golden check) and
`tests/run_golden.gd` (golden checks through real frames: the standard sequence, and the demo
cutscene A against the recording of its code version). See `tests/README.md`.
