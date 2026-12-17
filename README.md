# godot-sequencer

A cutscene sequencer for the Godot editor, in the style of the Unreal Engine 5 Level Sequence editor and Unity
Timeline: a timeline panel with bindings, tracks, sections and keys, camera cuts with blends, camera rigs, a curve
editor, subsequences, and a runtime player that evaluates a sequence as a pure function of time.

Status: runtime core done (stage 1): data model, evaluator, built-in tracks, camera cuts, player,
code builder, headless tests. Tools stage 1 done (stage 2): take recorder and golden tests. A
vertical slice with demo cutscenes is next, then the editor timeline UI. See `docs/ROADMAP.md`.

Requires Godot 4.5 or later (developed on 4.7). MIT license.

## Layout

| Path | Role |
|---|---|
| `docs/` | Development plan (Korean). Start at `docs/README.md`, then `docs/ROADMAP.md` |
| `addons/cine_sequencer/` | The plugin: `runtime/` ships with the game, `editor/` is editor only. Usage: its `README.md` |
| `addons/cine_tools/` | Development only add-on: take recorder and golden tests (live link planned). Usage: its `README.md` |
| `demo/` | Example project side code using the extension API (planned, stage 3) |
| `tests/` | Headless unit tests, the test sequence and scene, the golden recording |
| `project.godot` | Development and test project |

Run the tests: `godot --headless --path . -s res://tests/run_tests.gd` (details in `tests/README.md`).
