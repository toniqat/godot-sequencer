# tests

Headless tests and test assets for the plugin. Not part of the add-on.

| Path | Role |
|---|---|
| `run_tests.gd` | Test runner (SceneTree script). Runs every `test_*` method of `unit/test_*.gd`, awaiting it (a test may `await` frames; its checks are read after it ends). A test file that does not load (parse error) counts as a failed test. Checks the errors logged during each test (see "Errors in tests"). Exit code 1 on failure |
| `test_base.gd` | Base for test files: `ok`, `eq`, `near`, `near_v3`, `near_xf`, `expect_error`, `make_player`, cleanup after each test |
| `fixtures.gd` | The standard test sequence (two boxes, two cameras, events, a gate, light property, Time and Attach sections) and the nodes it binds to |
| `unit/test_channel.gd` | Key interpolation |
| `unit/test_section.gd` | Section time, extrapolation, ease weights, mixer blend types |
| `unit/test_subsequence.gd` | Sub / Shot sections: time mapping (clip_in, rate, held end, loop), seek == play inside the section, child events once per pass by the parent clock, a child gate holding the parent, `binding_map` and `offset`, scoped child bindings with their own captured state (same track ids as the parent), cycle refusal, shot cuts drive the output (a plain Sub does not), takes; the editor side: `set_sub_sequence` cycle guard, take files (`take_path`, `new_take`, switch / delete, undo), the preview focus time mapping and session signature |
| `unit/test_time_warp.gd` | A child's own Time tracks: `CineTimeWarp` (identity, constant and partial slow parts exact at their edges, round trips, rebuilt on a key edit, disabled track), `MIN_SCALE` (0 and negative, the root's clock keeps running), a Sub section through the warp (clip_in in clock seconds), seek == play, loop by the clock length, gates and hold ends in root time (moved by an edited key), skip events, audio pitch (play_rate x rate x child scale), `child_ends`, the preview focus mapping and "Fit to the Child" (undo) |
| `unit/test_time_edit.gd` | Stage 8 time editing: split keeps the curve and splits items (undo), trim with and without ripple, ripple delete, insert time and delete time (sections across / inside / after, keys, items, markers, ranges, length; undo), key time scale, section align; folders (rows, collapse, filter, rename, remove, undo) and colour labels; Motion Trail samples, key dots, screen / drag / local delta math, `set_key_values_live` |
| `unit/test_validate.gd` | Stage 8 sequence checks: a clean sequence has none; missing camera, section past the end, unknown eases, Sub without a sequence / with a cycle, unknown track type, lookup miss, required binding missing (scene resolver), gate info, messages point at their section |
| `unit/test_render_movie.gd` | Stage 8 movie render: argument split / fill, the Movie Maker command line (engine options first, then the template), the demo template |
| `unit/test_live.gd` | Stage 8 live link: the game side's reload (same time, edited data, path kept), seek (pauses), play, other paths left alone, state; the live copy takes subsequences in |
| `unit/test_folders.gd` | Outliner folders: nested rows, master tracks in them, lock / enable / pin reach what is inside, enable in the evaluator and for Time tracks, drag and drop, rename, selection, former dictionary format, saving; Camera Cut in a folder, Empties (drag, nested transform and visibility, KEEP), folder nodes of the preview, `runtime_bound`, sub track names, row buttons of the selected node |
| `unit/test_node_types.gd` | Node types of a project (`CineNodeType`): registry and aliases, `Commands.add_node` with default tracks (one undo step), spawned and played, inside an Empty Node, saved without the project script, kept when not registered |
| `unit/test_markers.gd` | Marker groups (commands, hiding, saving), the Markers list, flags and names in the ruler, the frame picked by a click, only the playhead scrubs, camera cuts (`add_cut`, `set_cut_camera`, camera names) |
| `unit/test_copy.gd` | Stage 8 copies: duplicate a track (own curve, label, one undo step), copy / paste tracks (fit rules, unique ids), duplicate a binding (children, new ids, labels, folder, undo), a sequence saved to another file is independent |
| `unit/test_audio_anim.gd` | Stage 8 Audio track (made player, clip_in position, volume and fade, pause, seek stops, replay in place, end frees; a bound audio player) and Animation Player track (position, hold, rate, play equals seek, processing mode back, KEEP pose, loop) |
| `unit/test_player.gd` | Seek == playback, events, gates, skip, restore, camera blends, origin, bind, play_range |
| `unit/test_extension.gd` | Project track handler and adapter, built-in node tracks on an adapter binding (they get the node), missing track type, from_current, Attach / Visibility / Spawn, Time world scope, Reference track, save / load, builder overwrite guard, built-in samplers |
| `unit/test_demo.gd` | The demo project (`demo/`): Animation track (pose keys of the former format and their overlap, clips layered on sub tracks, keys converted to clips play the same, a seek into a gap, the former type name Pose), validation, the character adapter in game and editor, the register script setting, `CineBuilder.timer_seconds`, saved sequences free of project scripts, and the demo cutscenes: seek == play, dialogue holds and restore, the walk gate and skip, abort and scene change; a clip moved with the editor commands, saved and played (the run changes), and the duet's hero turn; cutscene C (camera rigs): each shot frames what it should, seek == play |
| `unit/test_curves.gd` | Curve editor (stage 6): ease segments converted to cubic (close to the ease, the next segment unchanged), `fit` within the tolerance with few keys, `reduce_range` (keys outside kept), curve commands with undo (keys moved in time and value, tangent drags: user, broken with Alt, weights; flatten, weighted on, convert to Bezier, reduce keys, add a key on the curve), `curves_for` (a track, a channel row, selected keys), recording bake (`bake_reference`: Transform / Property tracks, few keys within the tolerance, undo), ghost helpers (`ghosts.gd`: recorded transform / fov at t, camera detection, a see-through unowned copy matched by path) |
| `unit/test_curve_filters.gd` | Curve filters: unwrap (degrees, radians, a range following the key before), the Euler filter (turns and the YXZ flip give the same rotation, the flipped x slope, axes with other key times only unwrap), Gaussian and Butterworth smoothing (less noise, no lag, a constant stays, range ends pinned, user tangents follow, two keys do nothing), the curve commands with undo and `angle_period` |
| `unit/test_end_modes.gd` | End modes (finish, hold, loop, ping pong: `finished` / `looped` counts, long steps, length 0, `play_range`, reload, the recorder), reverse playback (equals a seek, event order, child events at loop and section edges whatever the step, both ways, nested, ping pong extrapolation, scrubbing, repeaters, `skip()` fires what playing would, haptic pulses; speed), gates both ways (opened, closed, turned around, `pass_condition`, loop gates, hold sections, the nearest first, closed again each pass), handlers that stop or turn the playback, the marker inspector |
| `unit/test_conditions.gd` | Conditions: text form and `holds`, section branches (dictionary and `flag_fn`), track and row conditions, read once (and `refresh_conditions`) or every frame, seek == play, Event keys and skip, Camera Cut sections, a Sub section with its child's gate, hold sections, the editor commands with undo (row conditions follow a deleted row, copies), save / load |
| `unit/test_template.gd` | A Sub track on a binding: the child's first binding plays on it (no own target), an explicit `binding_map` wins, other child bindings on their own, value scales (location, rotation, scale around 1, property paths), nested scales multiply, seek == play, cycles through binding tracks, the track fits a binding, the validator's message for a child without a binding; a non-uniform scale on a turned node (the Transform track's basis order) |
| `unit/test_bake_anim.gd` | Imported animation bake (`Commands.bake_animation`): node transform, bone, value (fov, a discrete bool) tracks to Transform / Bone / Property tracks, child bindings by lookup path, skipped tracks (method, outside the node), playback equals the Animation, rotation unwrapped past 180, reduced keys, undo / redo; the Bone track's pose, capture / restore, nine channels per bone grouped by bone, the angle period for the Euler filter, a missing bone warning and a template value scale |
| `unit/test_sockets.gd` | Sockets on bones: an Attach track and a rig target on a `BoneAttachment3D` are at the bone of the same frame (a node under it, the attachment bound itself, an external skeleton, a skeleton on another one's bone, IK modifiers included), seek == play; a bone by its name (the same as an attachment, unresolved, in a subsequence, the rigs); a camera on a bone |
| `unit/test_anim_blend.gd` | Animation Player track with `blend`: crossfade by position (back, twice), seek == play, sub track order, three clips, loop and hold, bones, discrete values, what one clip leaves out (RESET, else the value before), no method calls, RESTORE puts the pose back, files without `blend` |
| `unit/test_anim_tree.gd` | Animation Tree track: play, seek, reverse and uneven frames agree, travel, OneShot, a nested machine, keyed parameters and a Path speed on every step (the scene's tree keeps the value of now), start state, clip_in, weights, preroll_max, KEEP / RESTORE, an edit in the preview, in a subsequence, the checks |
| `unit/test_anim_editor.gd` | Their editor side: new tracks, a clip dragged or resized over another fades it, the inspector's lists (bones, animations, states), the checks with the scene's nodes |
| `unit/test_components.gd` | Components: seek == play, when `snap` is true, `delta` (slow motion, gates, rates), the order (Property, Attach, `_cine_order`, parents first, `reorder`), capture / restore with KEEP, RESTORE and abort, processing off and back, spawned ones, off bindings and subsequences, a node bound twice, two players, a stop from an update, not `@tool` in the preview, the checks |
| `unit/test_path.gd` | Path Follow track: ratio and meter units, a bent path, orientation (yaw, path on a slope, keep, face +z, turn), offset in the path frame, the speed property (under the node and on it), the ease weight blending from the captured value (the same on a repeated seek), restore, seek == play, validation and registration |
| `unit/test_editor.gd` | Editor data code without the editor: commands with undo / redo (bindings, tracks, cameras and cuts, keying properties and transforms, key / item moves, interpolation, deletes, section trims / ease / moves, markers, copy / paste, nudge, cut, tangent modes), the shortcut table (`shortcuts.gd`), row layout, selection pruning, the builder's authored guard; and the timeline / outliner widgets driven with synthetic mouse and key events through a stand-in host; channel groups (Transform > Position > X) and group keys, `color:a` tracks upgraded to Color tracks, sub tracks of a laned track, camera cut blending from the corners, the Camera Cut track as one row (on top, cuts stay on it); pin / lock / enable (the former mute and solo, disabled tracks and bindings not played, locked ones keep their keys, the pinned block, expand / collapse, key times); inspector names of properties (`node_info.gd`, a script category under its `class_name`), the outliner showing scene node names and its in-place rename; key buttons and selection of channel rows, the outliner search filter (`rows.gd`), the recent sequences list, channels added / removed (channels "+": keys deleted, not keyed while removed, undo); summary keys and layer bars of binding rows (move / scale, one undo step, clamping, cancel, locked tracks), key bars, the outliner's value field (drag, typed value, locked), row filters (only keyed, isolate, scene selection, with the text); marker comment and hover tooltip, section time scale (Ctrl + edge) and slip (Alt + body), the selection range (bounds, keys inside it, saved); stage 8: the shortcut actions agree with the table, rebound shortcuts (`action_with`, `custom_from`); Pilot off logged only when Pilot was on |
| `unit/test_editor_perf.gd` | What keeps the editor fast with many nodes: a new order keeps the preview session and gives what a new one gives, structure changes still restart it, the inspector follows a drag without making its fields anew, preview nodes listed in the Scene dock only after a pause; sorted / hashed key lookups agree with a plain search, only shown rows drawn; and states it used to trip over: nodes freed from outside, an undo in the middle of a drag, rows built again during a row drag, a closed sequence in the inspector; the inspector proxy holds nothing once released (a crash of the .NET editor on closing) |
| `unit/test_camera_fx.gd` | Noise function and presets, shake envelope, Shake track (on a camera: only inside its section and while its camera is cut to, fades with the blend, a master one does nothing, seek == play with noise, `shake_scale`), Noise only on its camera and not scaled, haptics while playing (pulse, shake link, rumble section, stop, throttling), `haptic_scale` / `haptics_enabled`, none on seek or in the editor, `editor_shake` (the preview's noise / shake toggle), the `Haptics` autoload as default output, impulses (falloff, listeners), Event key impulses (not on seek), save / load, editor default sections |
| `unit/test_camera_cuts.gd` | Cut blends: the lerp / slerp midpoint, arc blends around a binding and `auto` (distance and framing kept), `lock_prev` (frozen previous camera, the camera node itself at its value, seek == play), `view_crossing`, roll and depth of field (own attributes only while used, put back, `dof_sink`), guide geometry (`viewport_overlay.gd`) |
| `unit/test_camera_rigs.gd` | Camera rigs: Orbit against the spherical formula (world and target space), rig sections blending with the keys by ease (the camera node keeps its keys), Rail position / orientation / metres / keys, Rail + Look-at, Look-at screen position, Framing screen position, bounds and size in every yaw space (line keeps the order), fit fov, damping lag and seek reset, dead zone, damping off in the editor unless simulated, collide through `camera_ray`, seek == play through a blend of rigged cameras, save / load and validation |
| `unit/test_tools.gd` | `cine_tools`: recording JSON and Reference sequence, recorder, diff (tolerances, events, ignore, marker alignment), and the golden check of the standard sequence (in-process fixed step dump vs `golden/standard.golden.json`) |
| `unit/test_updater.gd` | `editor/updater.gd` without the network: version comparison, `plugin.cfg` version, installing a release zip into a scratch folder (overwrite, stale files deleted, a zip without `plugin.cfg` refused) |
| `unit/test_sequence_files.gd` | Sequence files: told from other resources by the header (`.tres`, `.res`, compressed, big endian, cut short), the folder a new one goes to, the inspector header, the Open list (order, filter, keys) |
| `support/` | Helpers used by the tests (a test track handler, two components (`fake_component*.gd`), a test node type, a fake adapter, `fake_host.gd`: a stand-in for the sequencer panel) |
| `build_test_sequences.gd` | Regenerates `sequences/standard.tres` and `scenes/demo.tscn` from `fixtures.gd` |
| `sequences/standard.tres` | The standard sequence (generated) |
| `scenes/demo.tscn`, `scenes/demo.gd` | Main scene: plays the standard sequence (`--mode=play|skip|seek`, `--dump=<file>`, `--quit`). Loads the `cine_tools` recorder when present (`--cine-record=standard`, `--cine-out=<dir>`) |
| `golden/standard.golden.json` | Golden recording of the standard sequence (`--mode=play`, 30 fps, gate opened 30 frames after it is reached) |
| `run_golden.gd` | Golden checks through real frames, per case: runs the scene twice with `--fixed-fps 30` and the recorder, checks the two runs are identical and match the golden. Cases: `standard` (the test scene, `golden/standard.golden.json`), `pickup` (demo cutscene A, sequence version, against `demo/golden/pickup.golden.json`, the code version's recording, aligned by markers) and `camera` (demo cutscene C with the orbit shot's own Time track, against `demo/golden/camera.golden.json`, its own recording). `-- --case=<name>` runs one, `-- --update` rewrites the goldens (pickup: from the code version) |

## Errors in tests

The runner listens to the engine log (`OS.add_logger`, Godot 4.5+) from `before_each` to one frame after
the test, and fails the test on:

- any script error (a call on null, an index out of range...): the test function stops there, so
  without this it would pass with fewer checks;
- any `push_error` (or engine error) the test did not declare;
- a declared error that did not come, or came a different number of times.

A test that makes an error on purpose declares it first, with a part of its text:

```gdscript
expect_error("required binding 'box1' did not resolve")      # exactly once
expect_error("no usable sources", 2)                          # exactly twice
```

Each declaration counts as one check. Warnings (`push_warning`) are ignored.

## Commands

From the repository root (`<godot>` = the console executable):

```
<godot> --headless --path . --import                                   # once, after adding class_name scripts
<godot> --headless --path . -s res://tests/run_tests.gd                 # all tests
<godot> --headless --path . -s res://tests/run_tests.gd -- test_player  # filter by file:method substring
<godot> --headless --path . -s res://tests/build_test_sequences.gd      # regenerate the test assets
<godot> --headless --path . --fixed-fps 30 -- --mode=play --quit        # play the demo scene
<godot> --headless --path . -s res://demo/build_demo.gd                # regenerate the demo assets
<godot> --headless --path . -s res://tests/run_golden.gd                # golden checks (real frames)
<godot> --headless --path . -s res://tests/run_golden.gd -- --case=pickup
<godot> --headless --path . -s res://tests/run_golden.gd -- --update    # rewrite the goldens
```

Rewrite a golden only after a deliberate change of the playback result, and say why in the
commit. `test_tools.gd` checks the standard golden without real frames, so a change of the result
fails `run_tests.gd` as well. The pickup golden is the code version of the cutscene: rewrite it
only when `demo/cutscenes/pickup_code.gd` changes.

`test_demo.gd` and `run_golden.gd -- --case=pickup` use the saved demo sequences: run
`demo/build_demo.gd` after changing `demo/cutscenes/sequences.gd`.

Run the tests on Godot 4.7 and 4.5 (minimum supported version). Exit time messages about leaked
objects are expected with `-s` scripts and can be ignored.
