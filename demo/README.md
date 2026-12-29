# demo

Plays the role of a game project that uses the plugin (ROADMAP stage 3, the vertical slice): it
registers its own tracks, a node type, an adapter, eases and a recorder sampler through the extension API, and
plays three cutscenes. The plugin never references this folder.

| Path | Role |
|---|---|
| `demo_register.gd` | The project's registration (`static func register()`): tracks Animation (former name Pose, kept as an alias), Dialogue, Fade; node type Veil; adapter `character`; eases `smooth`, `snap`; sampler `character`. Named by the project setting `cine_sequencer/register_script`, so the editor runs it too |
| `demo_ease.gd` | The project's own easing functions. The code cutscene calls them, the registry gets the same functions, so sequence keys follow the same curves |
| `character/character.tscn` | A jointed character made of primitive shapes (generated) |
| `character/demo_character.gd` | Game side character script: `play_pose()` with tweens, `walk_to()` (length depends on the distance), `finish_walk()`, `stop_walk()`. Not `@tool` on purpose |
| `character/character_rig.gd` | Wrapper on the node tree: named poses, `get_pose()` / `set_pose()`, slerp blend, the sampler, camera rig sockets (`socket_position`: head, chest, hips, feet, or a joint). Not `@tool`; created with `new()` it works in the editor too |
| `character/gaze.gd` | A component (`_cine_update`): turns the head by `weight`, `yaw`, `pitch` on top of the pose, `lag` smooths it. The duet keys the friend's; the character scene has one at weight 0 |
| `tracks/animation_track.gd` | Animation (formerly Pose): pose clips on sub tracks. A clip is a section with the param `pose`; its ease in / out is the blend (drag the top corners in the editor). Lower sub tracks are applied first, so the top one wins where clips overlap; on one sub track the later clip is on top and blends in over the one before (`make_clips` builds such a chain). Sections of pose keys (the former format: blend time and ease per key) still play; "Convert keys to clips" in the editor replaces them (`to_clips`). After a seek the captured pose is put back first, so a gap shows it |
| `tracks/dialogue_track.gd` | Dialogue: one line per section on a Label, types on with section time; with `hold_until_done` the line waits for its gate |
| `tracks/fade_track.gd` | Fade: channel `alpha` written to `color:a` (or another property) of a ColorRect |
| `nodes/veil.gd`, `nodes/veil_type.gd` | A node of the project for sequences: a screen veil (one colour over the screen) and its `CineNodeType`, "Screen/Veil" in the Add menu with a colour track |
| `cutscenes/staging.gd` | Positions and camera framings shared by the world and both versions of cutscene A; the camera rail of cutscene C (`make_rail`) |
| `cutscenes/pickup_code.gd` | Cutscene A as games write it without a sequencer: an await chain of timers and tweens. The reference for the golden |
| `cutscenes/sequences.gd` | The sequences built with `CineBuilder`: `build_pickup()` (A, ported from the code, the walk as a gate) `build_duet()` (B: one dolly camera, poses on two characters, two dialogue lines with gates, fade in / out) and `build_camera()` (C: the camera rigs as three Shot sections, `build_camera_shots()`: a rail shot watching the hero's head with handheld noise, a cut to an orbit (its own Time track: a slow beat, then double speed to catch up), an arc blend from the orbit shot into a framed two shot, an impulse; the shots map their actor bindings onto the root's) |
| `sequences/pickup.tres`, `sequences/duet.tres`, `sequences/camera.tres` | The saved sequences (generated) |
| `sequences/camera_shot_rail.tres`, `_orbit`, `_two` | Cutscene C's shots, each its own file (generated; the root's Shot sections reference them, a shot can get takes) |
| `world/demo_world.tscn`, `world/demo_world.gd` | The demo "game": spawns the hero at runtime and binds it, the live link hook (`CineLive.on_start` plays the cutscene of a file), game camera that follows it, item, friend, camera rail, HUD; plays the cutscenes; command line options below |
| `world/door_world.tscn`, `world/door_world.gd`, `sequences/door.tres` | A sequence without a cutscene camera (generated, `build_door()`): a door with end mode Hold, opened with `play()` and closed with `play_reverse()`, its lock a gate with the pass condition `unlocked`. Enter: open / close, L: lock; `-- --quit` runs through it once |
| `golden/pickup.golden.json` | Recording of the code version of A (default start, 30 fps). `tests/run_golden.gd` compares the sequence version with it |
| `golden/camera.golden.json` | Recording of cutscene C (default start, 30 fps), the `camera` case of `tests/run_golden.gd` (a child's Time track among others) |
| `build_demo.gd` | Regenerates the character, the world scene and the sequences |

## Run

```
<godot> --headless --path . -s res://demo/build_demo.gd          # after changing the builders
<godot> --path . res://demo/world/demo_world.tscn                 # watch A, B, C (Enter closes a line)
<godot> --headless --path . --fixed-fps 30 res://demo/world/demo_world.tscn -- --quit
<godot> --path . res://demo/world/door_world.tscn                 # the door
```

World options (after `--`): `--cutscene=pickup_code|pickup|duet|camera` (comma separated, default
`pickup,duet,camera`), `--start=<x>,<z>`, `--mode=play|skip|abort|change_scene` with `--at=<frame>`,
`--auto=<frames>` (dialogue lines close by themselves, default 45, 0 waits for `ui_accept`),
`--quit`, and the recorder's `--cine-record=<names>` / `--cine-out=<dir>`.

## What the slice shows

- **Camera rigs** (cutscene C): rigs follow the actors wherever the game put them (the hero is
  where cutscene A left it); sockets come from the project's adapter (`socket_position`).
- **Shots** (cutscene C): the root keeps the actors, poses and the impulse; each shot is a sequence
  with its camera, rigs and cut, its actor bindings mapped onto the root's (`binding_map`). In the
  editor, double click a shot to edit it in the root's context.

- **Runtime characters**: the hero is created by game code, so the sequences bind it with
  `CinePlayer.bind(&"hero", node)`; in the editor a stand-in (`preview_template`) takes its place.
- **Non `@tool` scripts in the editor**: the `character` adapter returns the rig the character
  script made in the game, and builds a new rig on the node tree in the editor, where the script
  is a placeholder (`ctx.in_editor`).
- **Variable length segments as gates**: the walk is game code. The sequence emits `walk` and holds
  at the gate `walked`; the world opens the gate when the hero arrives. A section starting at the
  gate time stays inactive while time holds, so the walk cycle is not overwritten.
- **Exact port of an await chain**: `CineBuilder.timer_seconds()` gives what a timer really waits
  (one more frame when it is created in another timer's callback), and the event that starts game
  side `_process` work goes one frame after the time the code reached (see `sequences.gd`). With
  that, the sequence matches the code version within 0.0001 degrees (`--align markers`), from any
  start position.
- **Game code started by a cutscene stops with it**: on abort the world stops the walk, on skip it
  finishes it (`on_skip` events give the item).
