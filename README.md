# godot-sequencer

A cutscene sequencer for the Godot editor, in the style of the Unreal Engine 5 Level Sequence editor and Unity
Timeline: a timeline panel with bindings, tracks, sections and keys, camera cuts with blends, camera rigs, a curve
editor, subsequences, and a runtime player that evaluates a sequence as a pure function of time.

Status: runtime core done (stage 1): data model, evaluator, built-in tracks, camera cuts, player,
code builder, headless tests. Tools stage 1 done (stage 2): take recorder and golden tests.
Vertical slice done (stage 3): a demo project with its own tracks and two cutscenes, one ported
from await / tween code and checked frame by frame against it. Timeline editor done (stage 4):
outliner, timeline with keys, sections and markers, keying from the inspector and auto key,
undo / redo, save. Camera tools (viewport lock, rigs, noise) are next. See `docs/ROADMAP.md`.

Requires Godot 4.5 or later (developed on 4.7). MIT license.

## Layout

| Path | Role |
|---|---|
| `docs/` | Development plan (Korean). Start at `docs/README.md`, then `docs/ROADMAP.md` |
| `addons/cine_sequencer/` | The plugin: `runtime/` ships with the game, `editor/` is editor only. Usage: its `README.md` |
| `addons/cine_tools/` | Development only add-on: take recorder and golden tests (live link planned). Usage: its `README.md` |
| `demo/` | A project using the plugin: its own tracks (pose, dialogue, fade), a character adapter, two demo cutscenes. Its `README.md` |
| `tests/` | Headless unit tests, the test sequence and scene, the golden recording |
| `.github/workflows/release.yml` | Pushing a tag `vX.Y.Z` (= `plugin.cfg` version) runs the tests and publishes the add-on zip as a GitHub Release, which the editor updater installs (`addons/cine_sequencer/README.md`, "Updating") |
| `project.godot` | Development and test project (update check off) |

Run the tests: `godot --headless --path . -s res://tests/run_tests.gd` (details in `tests/README.md`).
Watch the demo: `godot --path . res://demo/world/demo_world.tscn`.
