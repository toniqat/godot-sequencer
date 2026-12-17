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
| `unit/test_extension.gd` | Project track handler and adapter, missing track type, from_current, Attach / Visibility / Spawn, Time world scope, Reference track, save / load, builder overwrite guard |
| `support/` | Helpers used by the tests (a test track handler, a fake adapter) |
| `build_test_sequences.gd` | Regenerates `sequences/standard.tres` and `scenes/demo.tscn` from `fixtures.gd` |
| `sequences/standard.tres` | The standard sequence (generated) |
| `scenes/demo.tscn`, `scenes/demo.gd` | Main scene: plays the standard sequence (`--mode=play|skip|seek`, `--dump=<file>`, `--quit`) |

## Commands

From the repository root (`<godot>` = the console executable):

```
<godot> --headless --path . --import                                   # once, after adding class_name scripts
<godot> --headless --path . -s res://tests/run_tests.gd                 # all tests
<godot> --headless --path . -s res://tests/run_tests.gd -- test_player  # filter by file:method substring
<godot> --headless --path . -s res://tests/build_test_sequences.gd      # regenerate the test assets
<godot> --headless --path . --fixed-fps 30 -- --mode=play --quit        # play the demo scene
```

Run the tests on Godot 4.7 and 4.5 (minimum supported version). Exit time messages about leaked
objects are expected with `-s` scripts and can be ignored.
