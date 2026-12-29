# godot-sequencer

A cutscene sequencer for the Godot editor, in the style of the Unreal Engine 5 Level Sequence editor and Unity
Timeline: a timeline panel with bindings, tracks, sections and keys, camera cuts with blends, camera rigs, a curve
editor, subsequences, and a runtime player that evaluates a sequence as a pure function of time.

Status: stages 1 to 8 are implemented and pass the headless tests on Godot 4.7 and 4.5.
Runtime core (stage 1): data model, evaluator, built-in tracks, camera cuts, player, code builder.
Tools (stage 2): take recorder and golden tests. Vertical slice (stage 3): a demo project with its
own tracks and two cutscenes, one ported from await / tween code and checked frame by frame against
it. Timeline editor (stage 4): outliner, timeline with keys, sections and markers, keying from the
inspector and auto key, undo / redo, save. Camera tools (stage 5): viewport pilot and lock, rigs,
noise, guides. Curve editor (stage 6). Subsequences, shots and takes (stage 7). Polish (stage 8):
time editing, folders, motion trail, checks, movie render, live link, rebindable shortcuts, audio
and AnimationPlayer / AnimationTree tracks, copy / paste. What is left is checking the editor by hand on a real
screen (`docs/CHECKLIST.md`); planned work and candidate features are in `docs/TODO.md`.

Requires Godot 4.5 or later (developed on 4.7). MIT license.

## Layout

| Path | Role |
|---|---|
| `CLAUDE.md` | Work guide (Korean): map of folders and files, rules, commands |
| `docs/` | Development plan (Korean). Start at `docs/README.md`, then `docs/CHECKLIST.md` (checks left) and `docs/TODO.md` (planned work) |
| `addons/cine_sequencer/` | The plugin: `runtime/` ships with the game, `editor/` is editor only. Usage: its `README.md` |
| `addons/cine_tools/` | Development only add-on: take recorder and golden tests (the live link is in `cine_sequencer` itself). Usage: its `README.md` |
| `demo/` | A project using the plugin: its own tracks (pose, dialogue, fade), a character adapter, two demo cutscenes. Its `README.md` |
| `tests/` | Headless unit tests, the test sequence and scene, the golden recording |
| `.github/workflows/release.yml` | Pushing a tag `vX.Y.Z` (= `plugin.cfg` version) runs the tests and publishes the add-on zip as a GitHub Release, which the editor updater installs (`addons/cine_sequencer/README.md`, "Updating") |
| `.gitattributes`, `.github/assetlib/` | Godot Asset Library: GitHub's source archive (what the AssetLib installs) holds only `addons/cine_sequencer/`; the asset icon |
| `project.godot` | Development and test project (update check off) |

Run the tests: `godot --headless --path . -s res://tests/run_tests.gd` (details in `tests/README.md`).
Watch the demo: `godot --path . res://demo/world/demo_world.tscn`.
