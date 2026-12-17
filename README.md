# godot-sequencer

A cutscene sequencer for the Godot editor, in the style of the Unreal Engine 5 Level Sequence editor and Unity
Timeline: a timeline panel with bindings, tracks, sections and keys, camera cuts with blends, camera rigs, a curve
editor, subsequences, and a runtime player that evaluates a sequence as a pure function of time.

Status: planning. No code yet.

## Layout

| Path | Role |
|---|---|
| `docs/` | Development plan (Korean). Start at `docs/README.md`, then `docs/ROADMAP.md` |
| `addons/cine_sequencer/` | The plugin (planned): `runtime/` ships with the game, `editor/` is editor only |
| `addons/cine_tools/` | Development only add-on (planned): take recorder, golden tests, live link |

Target engine: Godot 4.7 (GDScript).
