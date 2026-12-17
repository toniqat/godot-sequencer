# tests

Headless tests and test assets for the plugin. Not part of the add-on.

| Path | Role |
|---|---|
| `run_tests.gd` | Test runner (SceneTree script). Runs every `test_*` method of `unit/test_*.gd`. Exit code 1 on failure |
| `test_base.gd` | Base for test files: `ok`, `eq`, `near`, `near_v3`, `near_xf`, `make_player`, cleanup after each test |
| `fixtures.gd` | The standard test sequence (two boxes, two cameras, events, a gate, light property, Time and Attach sections) and the nodes it binds to |
| `unit/test_channel.gd` | Key interpolation |
| `unit/test_section.gd` | Section time, extrapolation, ease weights, mixer blend types |
| `unit/test_player.gd` | Seek == playback, events, gates, skip, restore, camera blends, origin, bind, play_range |
| `unit/test_extension.gd` | Project track handler and adapter, missing track type, from_current, Attach / Visibility / Spawn, Time world scope, Reference track, save / load, builder overwrite guard, built-in samplers |
| `unit/test_tools.gd` | `cine_tools`: recording JSON and Reference sequence, recorder, diff (tolerances, events, ignore, marker alignment), and the golden check of the standard sequence (in-process fixed step dump vs `golden/standard.golden.json`) |
| `support/` | Helpers used by the tests (a test track handler, a fake adapter) |
| `build_test_sequences.gd` | Regenerates `sequences/standard.tres` and `scenes/demo.tscn` from `fixtures.gd` |
| `sequences/standard.tres` | The standard sequence (generated) |
| `scenes/demo.tscn`, `scenes/demo.gd` | Main scene: plays the standard sequence (`--mode=play|skip|seek`, `--dump=<file>`, `--quit`). Loads the `cine_tools` recorder when present (`--cine-record=standard`, `--cine-out=<dir>`) |
| `golden/standard.golden.json` | Golden recording of the standard sequence (`--mode=play`, 30 fps, gate opened 30 frames after it is reached) |
| `run_golden.gd` | Golden check through real frames: runs the scene twice with `--fixed-fps 30` and the recorder, checks the two runs are identical and match the golden. `-- --update` rewrites the golden |

## Commands

From the repository root (`<godot>` = the console executable):

```
<godot> --headless --path . --import                                   # once, after adding class_name scripts
<godot> --headless --path . -s res://tests/run_tests.gd                 # all tests
<godot> --headless --path . -s res://tests/run_tests.gd -- test_player  # filter by file:method substring
<godot> --headless --path . -s res://tests/build_test_sequences.gd      # regenerate the test assets
<godot> --headless --path . --fixed-fps 30 -- --mode=play --quit        # play the demo scene
<godot> --headless --path . -s res://tests/run_golden.gd                # golden check (real frames)
<godot> --headless --path . -s res://tests/run_golden.gd -- --update    # rewrite the golden
```

Rewrite the golden only after a deliberate change of the playback result, and say why in the
commit. `test_tools.gd` checks the same golden without real frames, so a change of the result
fails `run_tests.gd` as well.

Run the tests on Godot 4.7 and 4.5 (minimum supported version). Exit time messages about leaked
objects are expected with `-s` scripts and can be ignored.
