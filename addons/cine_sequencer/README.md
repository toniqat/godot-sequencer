# Cine Sequencer

A cutscene sequencer for Godot 4.5+ in the style of the Unreal Engine Level Sequence editor and
Unity Timeline. A sequence is a resource (`.tres`) with bindings, tracks, sections and keys. A
`CinePlayer` node evaluates it as a pure function of time, so seeking anywhere gives the same result
as playing up to that point.

Status: stages 1 to 8 of the plan are done: runtime core, demo project, timeline editor,
camera tools (noise, shake, impulse, haptics, rigs), curve editor, subsequences / shots / takes, and
the polish stage (time editing, folders, Motion Trail, checks, movie render, live link, rebindable
shortcuts, Audio and AnimationPlayer tracks, copies). Some editor features are checked only
headless so far: see "Editor checks" at the end. Plan and design notes: `docs/` (Korean; a Korean
summary of this manual is `docs/MANUAL.md`).

## Installing

Any of these puts the add-on in `res://addons/cine_sequencer/`. Then enable it (Project Settings >
Plugins).

- **Asset Library**: search "Cine Sequencer" in the editor's AssetLib tab and install. The download
  holds only `addons/cine_sequencer/` (the repository's `.gitattributes` leaves the rest out).
- **Release zip**: `cine_sequencer-X.Y.Z.zip` from the GitHub Releases of `toniqat/godot-sequencer`,
  unzipped into the project folder. Later versions come through the editor's "Update" button
  ("Updating").
- **Copy**: `addons/cine_sequencer/` from a clone of the repository. The development add-on
  `addons/cine_tools/` (take recorder, golden tests) is only available this way.

## Quick start: a new cutscene

1. Enable the plugin (Project Settings > Plugins > Cine Sequencer). Open the scene the cutscene plays
   in.
2. Open the "Sequencer" bottom panel and click "New Sequence..." (with no sequence open the timeline
   offers it): pick a file such as `res://cutscenes/intro.tres`. The sequence is previewed on the
   edited scene from now on.
3. Add what moves: select nodes in the Scene dock, then "+" > the selection (possessed bindings,
   found again by their path at play time); or "+" > a scene file (a spawnable, made at play start
   and freed at the end); or an Empty Node (a bare node that groups spawned nodes). A node only the game
   has: bind a scene node, then its row menu > "Bind at Runtime" (`player.bind(id, node)`).
4. Animate: select a binding's node, move it in the 3D view and press S (key the transform) at
   different playhead times, or turn Auto key on and just move it. "+" on the binding row adds
   other tracks (any inspector property, Visibility, Attach, Event, Audio, Animation Player,
   project tracks). Right click keys to change their interpolation (1 to 6) or open the curve view.
5. Cameras: "+" > "Camera (at the editor view)" adds a `CineCamera` and a cut at the playhead. Pilot
   (Shift+P) flies the selected camera with the editor view; Lock (Shift+C) looks through the cut
   result. Blend cuts from the cut's right click menu; add Noise / Shake / rigs from "+".
6. Game hooks: markers (M) as gates where the sequence waits for game code (`open_gate`), events
   (Event track keys) that call game code by name.
7. Check (the toolbar's Check button, or the CLI below) and save (Ctrl+S).
8. Play it in the game:

```gdscript
var player := CinePlayer.new()
player.sequence = load("res://cutscenes/intro.tres")
add_child(player)
player.event.connect(func(name, args): ...)     # the sequence's events
await player.play()
player.queue_free()
```

   While the game runs from the editor, the toolbar's Live button links the panel to it: edits
   reload in the game and the playhead seeks it (set `CineLive.on_start` in the game so "Live:
   Start in the Game" can start a cutscene by its path).

## Folders

| Path | Role |
|---|---|
| `plugin.cfg`, `plugin.gd` | EditorPlugin entry. Editor only, excluded from export. Godot 4.6+: the panel is an `EditorDock` in the bottom slot that can float; 4.5: legacy bottom panel, and the toolbar "Float" button moves it to its own window (state kept in project metadata). Registers the `CineCamera` gizmo; forwards 3D view input and overlay drawing whatever is selected (the lock's guides and click blocking) |
| `LICENSE` | MIT, a copy of the repository's, so every way of installing carries it |
| `icon.svg` | Add-on icon (the Asset Library's is a PNG rendered from it: `.github/assetlib/icon.png`). Not used by the editor; excluded from export ("Export") |
| `cine_sequence.svg` | Icon of `CineSequence` files in the FileSystem dock, the inspector and the panel. Editor only |
| `runtime/` | Ships with the game. Every script is `@tool` (the editor preview runs the same code) |
| `runtime/tracks/` | Built-in tracks |
| `runtime/camera/` | `CineCamera`, camera state and blending, Camera Cut track, noise / shake / impulse |
| `runtime/camera/rigs/` | Camera rig tracks (Rail, Orbit, Framing, Look-at) |
| `editor/` | Editor only, excluded from export, no `class_name` (use `preload`) |

### runtime/

| File | Class | What it is |
|---|---|---|
| `cine_live.gd` | `CineLive` | Live link, game side (stage 8, TOOLS 5): players attach when the editor's debugger is connected; handles `cine:reload` / `seek` / `play` / `pause` / `start` (`on_start`: the project's hook) and sends `cine:state`. Inert in an exported game |
| `cine_sequence.gd` | `CineSequence` | The asset: length, fps, `end_mode` (finish, hold, loop, ping pong), bindings, master tracks, markers, `format_version`, editor `pins` (outliner rows pinned to the top), `folders` (outliner folders, `CineFolder`; `all_folders`, `folder_of`, `folder_chains`; `migrate()` converts the former dictionaries), `marker_groups` (`marker_group_names`, `shown_markers`) and editor `labels` (colour labels), editor `play_range` / `selection_range`; `time_warp()` (its clock as a subsequence, cached) |
| `cine_time_warp.gd` | `CineTimeWarp` | A sequence's clock against its time from its Time tracks (scope sequence): `clock_of`, `time_of`, `clock_length`, `scale_of` (at least `MIN_SCALE`), `fingerprint_of` |
| `cine_folder.gd` | `CineFolder` | An outliner folder: name, colour, `items` (top level bindings, master tracks), `folders` (nested), `enabled` (read by playback: everything in it is off), `locked` (editor) |
| `cine_binding.gd` | `CineBinding` | Possess (existing node: path / unique / group) or spawn (scene, built-in class or a node type of the project (`spawn_type`); an Empty Node: `is_empty_node`, `EMPTY_CLASSES`), `runtime_bound` (the lookup is for the preview only), adapter, stand-in, enabled / locked for every track below it |
| `cine_track.gd` | `CineTrack` | Track base: sections, enabled / locked, `removed_channels` (editor: channels the user removed) (the former `muted` loads as `enabled = not muted`), completion (keep / restore), mixer helper `mix()`; hooks `seeked`, `paused`, `ended` (stage 8) |
| `cine_track_handler.gd` | `CineTrackHandler` | Behaviour of a project track type (extension API) |
| `cine_node_type.gd` | `CineNodeType` | A node type of the project for sequences: name, menu path, icon, how the node is made, default tracks (extension API) |
| `cine_section.gd` | `CineSection` | Time span: ease in / out, blend type, extrapolation, `clip_in` / `rate`, channels, items, params, `condition` |
| `cine_condition.gd` | `CineCondition` | Conditions of tracks, sections and rows: `make` / `parse` / `to_text` ("a, !b"), `passes` (through the context's flags), `section_passes`, `row_condition`, `holds` (any flag reader), `gate_passes` (a gate's `pass_condition`), `flags_of` |
| `cine_channel.gd` | `CineChannel` | Keys in packed arrays; constant, linear, ease preset and cubic (auto / user / break, weighted). Curve tools: `ease_to_cubic` (an ease segment as the closest weighted cubic), `fit` (few keys within a tolerance of dense samples), `reduce_range` |
| `cine_curve_filter.gd` | `CineCurveFilter` | Curve filters on the keys between two local times: `unwrap` (whole turns), `euler_filter` (YXZ rotation: turns and the equivalent flipped triple), `smooth` (Gaussian width in seconds, Butterworth cutoff in Hz, zero phase; range ends pinned when keys go on) |
| `cine_marker.gd` | `CineMarker` | Label, gate, loop gate, a gate's `pass_condition`; colour, an editor comment, editor `group` / `hidden` |
| `cine_ease.gd` | `CineEase` | Default easing presets |
| `cine_registry.gd` | `CineRegistry` | Track types, node types, adapters, eases, samplers, time sources; runs the project's register script |
| `cine_context.gd` | `CineContext` | Per playback state handed to tracks; `bid()` maps a subsequence's binding ids to their scoped / mapped ids (`target`, `adapter` go through it); `nested` / `nest_of` (spawned under an Empty), `folder_nodes` (editor preview); `speed` (the evaluated sequence's time against the wall clock, negative in reverse, audio pitch follows it); `direction` |
| `cine_evaluator.gd` | `CineEvaluator` | Evaluates every track at a time, in order (order, depth, index); `read_binding_at` reads one binding at another time. Subsequences: Sub / Shot children flattened under `Scope`s (child time through the child's warp, origin * offset, scoped ids, own captured state), `gate_markers` / `hold_sections` / `skip_events` in root time (recomputed when a child's Time tracks change), `to_root`, cycle refusal. Event and Haptic keys of a child, and its `on_skip` keys, fire by the pieces of its time a step passed (`_scope_steps`); `places` (every binding) and `components` for `CineComponents` |
| `cine_components.gd` | `CineComponents` | The components of one playback: bound nodes with `_cine_update`, updated at their order after the tracks wrote their values; capture, restore, their own processing off meanwhile (see "Components") |
| `cine_anim_pose.gd` | `CineAnimPose` | The values a set of animations writes (bones, nodes, blend shapes, properties): read, write, mix; makes the `AnimationTree` nodes the animation tracks work with |
| `cine_player.gd` | `CinePlayer` | The player node: sessions, the clock (`advance()` plays a step in legs up to the next gate or end), direction, end modes, gates |
| `cine_builder.gd` | `CineBuilder` | Build sequences from code; `timer_seconds()` for porting await chains; `sub()` / `shot()` sections, `sub_on(binding, ...)` (a Sub track on a binding); `path_follow()`; `condition()`, `row_condition()`; `audio()`, `anim_player()` (stage 8) |
| `tracks/property_track.gd` | `CinePropertyTrack` | Any property / sub property; float, int, bool, String, Vector2/3/4, Color |
| `tracks/transform_track.gd` | `CineTransformTrack` | Location, rotation (euler, optional quaternion slerp), scale, relative to the player origin |
| `tracks/visibility_track.gd` | `CineVisibilityTrack` | `visible` |
| `tracks/spawn_track.gd` | `CineSpawnTrack` | When a spawnable is in the tree |
| `tracks/attach_track.gd` | `CineAttachTrack` | Follow another binding's node / socket / bone (by name) with an offset; `anchor_of()`: the node of a socket; `refresh_bones(node)`: brings a socket on a bone (`BoneAttachment3D`) to this frame's pose before it is read (the camera rigs use it too) |
| `tracks/bone_track.gd` | `CineBoneTrack` | "Bone (Skeleton)": `bones` of a Skeleton3D, nine channels each (`<bone>/loc.x`, `<bone>/rot.y` YXZ degrees, `<bone>/scale.z`, pose space), made by Bake Animation |
| `tracks/path_track.gd` | `CinePathTrack` | "Path Follow": move a Node3D along a Path3D binding (`units` ratio / meters, `orient` path / yaw / keep, `face` -z / +z; channels position, offset, turn), the speed along the path written to `speed_property` (times `speed_scale`) for a walk animation |
| `tracks/event_track.gd` | `CineEventTrack` | Trigger keys (`fire_keys`) and repeater sections (`fire_repeaters`); flags on_scrub, on_skip, editor, reverse |
| `tracks/time_track.gd` | `CineTimeTrack` | Sequence play rate or world time scale (slow motion); in a subsequence it changes only the child's speed |
| `tracks/reference_track.gd` | `CineReferenceTrack` | Dense recorded samples (Take Recorder output) |
| `tracks/sub_track.gd` | `CineSubTrack` | Master or binding track: sections play another sequence (`sequence` or `takes` / `take_index`, `loop`, `binding_map`, `offset`, value scales `scale_loc` / `scale_rot` / `scale_scale` / `prop_scales`, clip_in / rate); on a binding the child's first binding plays on it (`template_binding`); `combined_scales`, `sub_tracks_of`; `sequence_of`, `child_time`, `child_clock`, `child_ends` (where the child ends, for the timeline), `has_cycle`, `would_cycle` |
| `tracks/shot_track.gd` | `CineShotTrack` | A Sub track whose child Camera Cut tracks drive the output (shots, takes) |
| `camera/cine_camera.gd` | `CineCamera` | Cut camera (values only, renders nothing): fov, near, far, roll, focus distance, aperture |
| `camera/cine_camera_state.gd` | `CineCameraState` | Camera value and blend (lerp / slerp), arc blend around a pivot, `view_crossing`, `apply_dof` (depth of field on CameraAttributesPractical) |
| `camera/camera_cut_track.gd` | `CineCameraCutTrack` | Cuts, cut blends (`arc`, `lock_prev`), gameplay camera blend in / out; reads each camera's rig result and adds its noise before blending |
| `camera/cine_shake_layer.gd` | `CineShakeLayer` | One perlin / sine wave on one camera axis; `noise1(seed, x)` deterministic gradient noise |
| `camera/cine_shake_offset.gd` | `CineShakeOffset` | Position / rotation / FOV offset in camera space, applied to a camera state |
| `camera/cine_noise_profile.gd` | `CineNoiseProfile` | Layers of waves (handheld noise); built-in presets `preset(name)` |
| `camera/cine_shake_pattern.gd` | `CineShakePattern` | A profile with an envelope (duration, blend in / out, decay) and haptic motor levels; presets `shake_preset(name)` |
| `camera/cine_impulse.gd` | `CineImpulse` | `emit(pos, pattern, strength, radius)`: one-off shocks to every playing player and to listeners |
| `camera/noise_track.gd` | `CineNoiseTrack` | Handheld noise of a camera binding (channels amplitude, frequency) |
| `camera/shake_track.gd` | `CineShakeTrack` | Camera binding: authored shakes of that camera (channel scale), optional haptic link; both blend with the cut |
| `camera/rigs/cine_rig_track.gd` | `CineRigTrack` | Rig base: makes the camera value from its keys, blends by section weight, writes `ctx.camera_rig`; helpers for targets / sockets, level aiming, damping |
| `camera/rigs/rig_rail_track.gd` | `CineRigRailTrack` | Rig Rail: ride a Path3D (position, offset, roll) |
| `camera/rigs/rig_orbit_track.gd` | `CineRigOrbitTrack` | Rig Orbit: yaw / pitch / distance / height around a centre |
| `camera/rigs/rig_framing_track.gd` | `CineRigFramingTrack` | Rig Framing: a target group at a screen position and size; damping, dead / soft zones, collide |
| `camera/rigs/rig_look_at_track.gd` | `CineRigLookAtTrack` | Rig Look-at: turn to a target at a screen position, damping |
| `tracks/haptic_track.gd` | `CineHapticTrack` | Master: continuous rumble (channels weak, strong; `rumble`) and one-shot pulse keys (`fire_keys`) |
| `tracks/audio_track.gd` | `CineAudioTrack` | Stage 8: sound clips (master or binding, sub tracks): `stream`, `bus`, channel `volume_db`, fades by ease; plays through a made `AudioStreamPlayer` or the bound audio player; only while playing (seek stops, pause pauses, end frees) |
| `tracks/anim_player_track.gd` | `CineAnimPlayerTrack` | Stage 8: an `AnimationPlayer`'s animation per section (`animation`), evaluated by position under manual processing; loop wraps, else holds; overlapping sections mix with `blend` (on in new tracks) |
| `tracks/anim_tree_track.gd` | `CineAnimTreeTrack` | An `AnimationTree` on the sequence's time: run in fixed steps on a tree of its own, the pose of every step kept (seek == play == reverse); section `start_state`, `preroll_max`, keys `travel` / `machine`, `oneshot` / `request`; parameters come from Property tracks |
| `cine_haptics.gd` | `CineHaptics` | Haptic output: `haptic_sink`, else the `Haptics` autoload (godot-haptics), else `Input`; throttles continuous rumble |

### editor/

| File | What it is |
|---|---|
| `panel.gd` | Bottom panel "Sequencer": layout (toolbar on top; left the outliner with "+", the filter and the time field above it and the transport under it; right the timeline with the range bar under it), menus, dialogs, shortcuts, snap options (kept in the editor's project metadata, `cine_sequencer` / `snap`), keying from the scene, auto key, save, reload from disk. Host of the outliner and the timeline. Keeps scene nodes and bindings in step (`_sync_scene_nodes`: lookups follow Scene dock renames / moves; `_sync_preview_names`: preview spawnables / stand-ins carry their binding's name, both ways). No sequence open: the toolbar, the transport, the range bar, "+" and the filter box are dimmed and the empty state shows (`_update_enabled`). `warn()`: status line + editor toast for refusals and errors. Subsequences (stage 7): double click a Sub / Shot section (or its menu "Enter Subsequence") to edit the child in the parent's context (`enter_sub` / `exit_sub`, `root_sequence`; the breadcrumb shows "root > child", the toolbar Back button returns); section menu "Set Sequence..." (cycles refused), "Fit to the Child" (the end where the child's clock ends), Shot takes (New Take, Switch Take, Delete Take); an embedded child is saved with the root. `cut_thumbs()`: the cut thumbnails unless View > Cut Thumbnails is off or a subsequence is edited. Key context menu (Properties, Interpolation, Tangents, Cut / Copy / Paste / Duplicate, Set Key Time... dialog, Snap to Frame, Delete). Sizes times the editor scale (`_editor_scale`: rows, timeline, outliner, outliner column) |
| `toolbar.gd` | Options only, in UE order: save, sequence settings, auto key, snap toggle + snap menu (frames, keys and sections, markers, playhead, while scrubbing, playhead follows the dragged key), fps menu (show frames / seconds, the sequence's frame rate and end mode), Pilot, Lock (one toggle), Simulate (rig damping in the preview), Curves (the curve editor), the View menu (guides, noise and shakes, preview window, the 3D view to lock, Ghost: open / remove a recording, Lock to Reference Camera, Cut Thumbnails), Live (live link with the running game), Check (sequence checks: icon and counts, click for the list), Ripple (deleting / trimming sections moves the later ones of the track), Back (inside a subsequence), stop at gates, the Markers button (`markers_popup.gd`); with the project setting `cine_sequencer/debug_tools` the stage 0 tools (spike menu, Lock A to D list), "Float" (4.5 only), "Update" (hidden until the updater finds a newer release), status messages (cleared after a few seconds), breadcrumb at the right end: a scene button and a sequence button ("scene > sequence *"; the panel's `show_scene_menu` / `show_recent` list recent scenes / sequences and Browse, then confirm; `push_recent`). Flat icon buttons at the editor's button height (editor theme icons, the name is in the tooltip), text where the theme has no icon; the text controls get lower style box margins so the bar is no higher than the icon buttons (`_fit_height`). Static helpers `make_button`, `make_toggle`, `apply_icons` (shared with `transport.gd`). `set_sequence_enabled`: disables / dims all but the breadcrumb, Float, Update and the status line |
| `markers_popup.gd` | The list under the toolbar's Markers button: marker groups as a tree, an eye per group and marker (editor only, gates keep working), times at the right, rename / group / delete by right click, "New Group" |
| `transport.gd` | The footer under the outliner (UE order): to start, previous key, previous frame, play / pause, next frame, next key, to end, loop (no Stop button). Owns the current time field and the picked frame (`picked_label`) the panel puts in the outliner's header row. Previous / next key icons are drawn at runtime (`key_nav_icon`, the theme has none). `format_time` / `parse_time` for every time field |
| `empty_state.gd` | What the timeline area shows while no sequence is open: "No sequence open", "New Sequence..." (the panel's `create_sequence`: a new `CineSequence` previewed on the edited scene, saved and opened), "Open...", the recent sequences in one row |
| `palette.gd` | The colours of the drawn parts (`DEFAULTS`; `of(control)` maps the editor theme's `Editor` colours onto them: rows, text, accent, playhead, range, keys, shade). The outliner, the timeline and the range bar read it on `NOTIFICATION_THEME_CHANGED` |
| `range_bar.gd` | The bar under the timeline: playback start / view start fields, the range slider (thumb = the view: drag the middle to pan, an end to zoom, click outside to centre, double click = whole sequence; shows the playback range and the playhead), view end / playback end / sequence length fields. Refreshed when the timeline draws `timeline`: the timeline it follows (the curve window's own), default the panel's. |
| `outliner.gd` | (Colours from `palette.gd`, sizes times `set_ui_scale`.) Rows of bindings, tracks, channel groups and channels (Transform > Position > X), sub tracks of laned tracks: expand, backgrounds by depth (top level bright, the rows right below less bright, deeper dark: `Rows.tier`), left block pin / lock / enable toggles (pin only on top level rows and master tracks: `Rows.can_pin`), right block previous key / key / next key on every row but folders (a group row: its channels, a channel row: one channel, a sub track: its section row; camera lock on camera rows); the buttons show for the selected node's rows and the row under the mouse only, a toggle that is on always (`family_rows`, `button_alpha`), pinned block at the top, "+" (no background, left of the right block) add track / sub track, add / remove channels (a track with channels, a group row), drag to reorder, into folders and Empties (`drop_target`), in-place rename (line edit over the name; sub tracks too). A binding row shows the name of the node it resolved to (scene node, or a preview spawnable / stand-in) and the icon of its class, a Property track its inspector name. Value field (`value_rect`, `value_channel`, `edit_value`: the channel's value at the playhead, dragged or typed, keyed through `key_values_live` / `key_values`) A second outliner (the curve window) sets `tl`, `focus`, `click_fn`. |
| `node_info.gd` | What the inspector shows for an object's properties (class, groups, label; a script category under its `class_name`, not its file name): Property track names, the "Property" menu and the class rows of the outliner (`track_groups`) |
| `timeline_view.gd` | Ruler (labels at the bottom, minor ticks (`_minor_count`), playhead (a tall pentagon at the top pointing down at its line, the current frame in white beside it, `_draw_playhead`), negative times too, the playback range's green / red handles at the bottom, dragged directly: one undo step; marker flags at the top with the names right of them (`marker_name_rect`); the frame a click picked, a white line; only a drag of the playhead scrubs, `on_playhead`), playback range lines over the lanes, marker strip, key lanes and section bars in one `_draw`; hit testing, drags, box select, snapping (by the snap menu options: `snap_option`, `SNAP_DEFAULTS`; the playhead follows dragged keys), `set_view` / `view_end` / `play_bounds` / `range_value`, UE style mouse (wheel scrolls rows, Shift pans, Ctrl zooms eased; right / middle drag pans, right click menu on release, middle click keys), jump targets (`nav_times`, `next_time`), the view following the playhead (`follow_time`). Look: colours from `palette.gd`, sizes times `set_ui_scale`; key shape by interpolation (`_draw_key`), whole-sequence sections as bands (`is_band`), hover on keys / edges / ease corners / range handles (`_hover`), drag tooltip (`_tip`), hatched locked rows. Binding rows: summary keys (`row_keys`, `_summary_keys`) and the layer bar (`layer_bar`, drag: move / scale through `Commands.retime_live`); key bars between equal keys (`key_bars`). Section drags: Ctrl + edge scales the time, Alt + body slips (`clip_in`). The selection range (`selection_bounds`, `keys_in_time`), marker tooltips (`_get_tooltip`) `ruler_only` / `on_scroll` for the curve window's timeline. |
| `rows.gd` | Row layout shared by the outliner and the timeline: pinned rows first (they do not scroll), then master tracks (a top level row each, Camera Cut first), folders (stage 8) with what is in them, bindings, then track, channel group, channel and sub track rows; off / frozen flags inherited from bindings; expand / collapse of a row (`row_open` / `toggle_row`), of a subtree or of everything; a collapsed laned track is one row of one lane height (`merged`) that draws `merged_spans` (its clips' time spans joined), nothing to click or drag on it; `tier` (background shade by depth) and `can_pin`; the search filter (`filter`: matches, the rows above them opened for the time of the filter, the rows below them); channels removed by the user left out, `channel_menu` (what the channels "+" lists); key times of a track or of one channel; the row filters (`isolate`, `scene_only` / `scene_bindings`, `only_keyed`, `has_content`), combined with the search text. The Camera Cut track is one row at the top of its level (`THUMB_H`, no sub rows). `lane_name`: a sub track's name. `shown_range`: the rows a view has to draw; `layout_sig`: whether a drag step needs a new `build()`; `serial`: row indices are valid for one build only |
| `validator.gd` | Sequence checks (stage 8, DESIGN_EDITOR 12): `check(seq, resolve, nodes, also_bound)` -> messages {level, text, binding, track, section, marker, t}, `scene_resolver`, `scene_nodes`, `count`, `format`. Pure, unit tested |
| `validate_cli.gd` | Headless check: `godot --headless --path . -s res://addons/cine_sequencer/editor/validate_cli.gd -- [dir or file ...]` (default res://), one line per message, exit code 1 on errors |
| `live_editor.gd` | Live link, editor side (stage 8, TOOLS 5): an `EditorDebuggerPlugin` sending `cine:reload` / `seek` / `play` / `pause` / `start` to the game and receiving `cine:state`; `live_copy` / `save_live_copy` (subsequences copied in) |
| `render_movie.gd` | Movie render (stage 8): the Movie Maker command line from the project setting `cine_sequencer/render_args_template` (`split_args`, `fill`, `values_for`, `build_args`, `default_output`); View > Render Movie... runs it. Pure, unit tested |
| `motion_trail.gd` | Motion Trail (stage 8): the selected binding's path from `read_binding_at` samples, drawn over the 3D views, its location key dots dragged in the view plane (`compute`, `key_entries`, `draw`, `key_at`, `drag_point`, `local_delta`). Pure, unit tested |
| `shortcuts.gd` | The shortcut table: a key event -> the action name `panel.gd` runs (`action_of`); `ACTIONS` (labels, default keys) registered as editor shortcuts `cine_sequencer/<action>` (stage 8), rebound ones read back (`custom_from`, `action_with`). Pure data, unit tested |
| `selection.gd` | Selected keys, sections, markers, the focused row (a binding, a track or one of its sub rows: `sub`, `row_selected`), key clipboard. `KeySet`: keys as a set (`same_key` as its equality) |
| `commands.gd` | Every edit (curve view: `move_curve_keys_live` (time and value), `set_tangent_live`, `add_curve_key`, `flatten_keys`, `set_weighted`, `convert_to_bezier`, `reduce_keys`, `euler_filter_keys`, `smooth_keys` (static `angle_period`); `bake_reference`: a Reference track to Transform / Property keys; folders and labels (stage 8): `add_folder`, `move_to_folder`, `can_move_to_folder`, `folder_of`, `remove_folder`, `sibling_step`, `unique_folder_name`, `set_label`; `all_tracks`, time editing (stage 8): `split_section`, `trim_section` (ripple), `ripple_delete_sections`, `insert_time`, `delete_time`, `scale_keys`, `align_sections`; `set_key_values_live` (trail drag); `set_sub_sequence` (refuses cycles), `take_path`, `new_take` / `switch_take` / `delete_take`; `set_keys_time`, `snap_keys_to_frames` for the key menu; `layer_of` / `retime_live` for layer bars; `key_values_live` for the outliner's value field; `scale_section_live` / `slip_section_live` for Ctrl + edge and Alt + body drags; `set_channels_removed`: remove channels with their keys, add them back; `remove_lane`: the last sub track stays, its clips cleared), with undo / redo (snapshot based; EditorUndoRedoManager in the editor, UndoRedo in tests); stage 8 copies: `duplicate_track`, `paste_tracks`, `duplicate_binding` (static `copy_track`, `copy_binding`) |
| `curve_view.gd` | The curve view of the curve editor window, over its timeline's lanes: the float channels of the focused row / selected channel keys as graphs (`curves_for(sel, seq, keys)`), `empty_text` when there are none, axis colours, legend (click hides a curve, right click locks it), keys (select, box, drag in time and value, Shift one axis, Ctrl value snap), tangent handles (Alt breaks, weighted sides change length), Ctrl + click / double click adds a key, value zoom / pan, F / A framing, N normalized view, the curve menu (panel `open_curve_menu`: interpolation and tangent modes, flatten, weighted, convert ease to Bezier, reduce keys, Euler filter, smooth Gaussian / Butterworth with a strength dialog `ask_smooth`) |
| `curve_window.gd` | The curve editor window (toolbar "Curves", UE5 Curve Editor tab): curve tools on top (Frame, Frame All, Normalized, Auto / User / Break / Linear / Constant, Flatten, the Tangents and Filters menus: panel `curve_tool` / `curve_tool_ok`), the breadcrumb (sequence > binding > track > channel of the shown row), "Sync with Sequencer" (panel `set_curve_sync`, kept in the project metadata); left the row tree (its own `outliner.gd` over the panel's rows) with the filter box and the time field above it and a transport under it, right its own `timeline_view.gd` (`ruler_only`) with `curve_view.gd` over the lanes and a range bar. Not synced: its own focused row (`focus`) and time zoom / pan; synced: the row selection and the time axis follow the sequencer both ways. Keys, rows, the playhead are always shared. Editor key shortcuts are passed on (`float_window.gd` ShortcutRelay) |
| `ghosts.gd` | Ghost overlay of a recording (View > Ghost): see-through copies of the matched preview nodes and camera frustums moved by a `_ref/<name>.ref.tres` at the playhead; Lock to Reference Camera (panel `set_ghost_lock`). Not owned, never saved; closed when the edited scene changes |
| `key_ops.gd` | Channel and item key helpers (move, insert with every field, remove, interpolation) |
| `key_inspector.gd` | Inspector proxy for the selected keys / section / marker (track `key_properties` included). `release()` empties it when the plugin exits: the .NET editor keeps every inspected object until after GDScript has shut down, and a lambda left in it crashed the editor on closing |
| `inspector_keys.gd` | EditorInspectorPlugin for bound nodes: the "Key transform" / "Key property" header, the engine's key icon on tracked properties |
| `sequence_files.gd` | Sequence files: `is_sequence_file` (reads the header of a `.tres` / `.res`, does not load it), the file dialog filter, the inspector header's summary, the icon |
| `sequence_picker.gd` | The "Open Sequence" list: every sequence file of the project, recent ones first, with a filter. Not the editor's quick open, which leaves out files without a UID on Godot 4.7 |
| `sequence_inspector.gd` | EditorInspectorPlugin for `CineSequence`: summary, scene, "Open in Sequencer", "Open with Scene" |
| `file_menu.gd` | FileSystem dock context menu: "Open in Sequencer" on a sequence file, Create New > "Cine Sequence..." |
| `camera_gizmo.gd` | 3D view gizmo of `CineCamera`: frustum, up triangle, focus plane; the pick shape |
| `thumbnails.gd` | Camera Cut thumbnails: renders what a cut's camera sees at a frame (scene at that time) in an offscreen `SubViewport` sharing the edited scene's world, one per editor frame once edits settle, and caches them |
| `preview.gd` | Editor preview: the player on the edited scene, scrub / play / loop / range, restore before save, new session when the structure changes (`signature`, a child sequence's structure included); a new order alone keeps the session (`order_sig`, `CinePlayer.reorder()`). Focus: while a subsequence is edited the root plays and times / binding ids / captured values go through the focused scope (`set_focus`, `to_root`, `from_root`, `focus_scope`, `pre_of`). Preview nodes (temporary player, spawnables, stand-ins) are owned by the scene root between saves, so the Scene dock lists them |
| `float_window.gd` | Godot 4.5: the separate window the panel floats in. Editor style background, passes unused key presses to the main editor window so editor shortcuts keep working |
| `updater.gd` | Update check and install from GitHub Releases (see "Updating"). `check` (silent, 5 s after editor start, throttled: `is_due`, `round_open`, `parse_release`), `install` (download, replace the add-on folder, restart the editor), static `compare_versions`, `current_version`, `extract` |
| `viewport_lock.gd` | Viewport Pilot (cameras only, relative follow of the editor view) and Lock: B (write the editor camera every frame) is the one in use; candidates A, C, D stay behind `cine_sequencer/debug_tools` until the GUI check. Lock + Pilot: the lock does not write the view while piloting. The outliner camera lock uses B with any camera node (a CineCamera too) |
| `viewport_overlay.gd` | Guides drawn over the locked view and the preview window: frame ratio mask, thirds, centre cross, safe frames (`frame_rect`, `inset`, `draw`) |
| `preview_window.gd` | The lock's fallback: a window with a `SubViewport` sharing the edited scene's world, looking through the lock camera, guides on top. Opens while locked when the 3D view is not on screen, or with View > Preview Window |

## Concepts

- **Time** is in seconds. `fps` is for display and snapping only.
- **Bindings** resolve once when playback starts. `CinePlayer.bind(id, node)` overrides any binding
  from code (characters created at runtime).
- **Sections** carry the keys. Key times are section local: `local = clip_in + (t - start) * rate`.
  Numeric keys live in `channels`, other keys (events, named poses) in `items` (`{t, ...}`), section
  settings in `params`.
- **Mixing**: a track receives every active section with its weight. absolute sections are a
  weighted average (missing weight filled with the value captured at play start), additive sections
  add on top, relative sections offset from the result at their start.
- **Purity**: evaluation depends only on time and the values captured at play start. The exceptions
  are events (fire when time passes them), blend from current, and documented non deterministic
  effects.
- **Gates**: a gate marker stops time until `open_gate(name)`. A loop gate loops a range until opened.
  A section with `hold_until_done` holds at its end until `hold_gate` is opened. Evaluation keeps
  running while held (`ctx.wall` keeps counting). While time holds at a time t, sections that start
  exactly at t (without pre extrapolation) have not started yet: they begin when the gate opens,
  so they do not overwrite what game code does during the wait. A seek to t evaluates them.
  Gates hold in reverse too (a loop gate at `loop_from`, a hold section at its start). A gate opened in
  this pass, or whose `pass_condition` (flags as "a, !b", in the marker's inspector) holds, lets time
  pass either way; a playback turned around at a closed gate goes back the way it came.
- **End modes**: at its end a sequence finishes, holds (the session stays open, nothing is evaluated),
  loops or goes back and forth (`CineSequence.end_mode`, overridden by `CinePlayer.end_mode`). Only
  the game reads it: the editor preview finishes and has its own Loop button.
- **Completion**: tracks with completion RESTORE put back the captured value when playback ends.
  Spawnables are freed at the end unless their Spawn track is set to KEEP.

## Playing a sequence

```gdscript
var player := CinePlayer.new()
player.sequence = preload("res://cutscenes/intro.tres")
add_child(player)
player.bind(&"hero", hero_node)              # runtime override
player.origin = spot.global_transform        # play relative to a spot
player.event.connect(_on_cine_event)         # named events
player.gate_reached.connect(func(g): ...)    # call player.open_gate(g) when ready
await player.play()                          # finished: end, skip, stop or abort
```

| Member | Notes |
|---|---|
| `play(from)`, `play_range(a, b)` | Return the `finished` signal |
| `play_reverse(from)`, `reverse()` | Play towards the start from the current position (without a session from the end); turn around. In an open session the captured state, spawned nodes and opened gates stay. Only Event keys with `reverse` fire, sounds are silent |
| `end_mode`, `is_holding_end()`, `is_reversed()` | `USE_SEQUENCE` or a `CineSequence.EndMode`. `HOLD`: `finished` comes when the end is reached and the session stays until `stop()`. `LOOP`, `PINGPONG`: `finished` only on stop, skip or abort |
| `play_rate` | Speed, 0 or more (the direction is not its sign) |
| `pause()`, `resume()`, `stop()`, `abort()` | stop / abort restore and free spawnables; `finished` is still emitted once |
| `seek(t)`, `seek_marker(name)` | Only `on_scrub` events fire. Starts a paused session when none is active |
| `skip()` | Opens every gate, fires the `on_skip` events ahead in order (a looping subsequence's once a pass), evaluates the end, finishes |
| `advance(dt)` | Fixed step playback for tests and recording |
| `output_camera` | Camera that renders; one is created when the sequence has cuts and none is set |
| `game_camera` | `() -> {transform, fov}` for blending in / out of gameplay. Default: the camera current at play start |
| `time_source`, `time_scale_sink` | Custom clock; receiver for world time scale |
| `shake_scale` | 0..1 "screen shake" setting: Shake and impulses (Noise only with `follows_shake_scale`) |
| `haptics_enabled`, `haptic_scale`, `haptic_sink` | Vibration setting, separate from shake; `haptic_sink(request)` replaces the default output |
| `reload(sequence)` | Swap the sequence and keep the time (live link, editor) |
| `flags`, `flag_fn`, `refresh_conditions()` | Condition flags (name -> bool, or a `(name) -> bool` callable that wins). Conditions read a flag once per playback unless they check every frame; `refresh_conditions()` reads them again |

Conditions turn tracks, sections and sub track rows on and off by flags (all of the listed flags must
hold, `!` inverts). Time does not branch: put the sections of each case at the same time with opposite
conditions (`rich` / `!rich`). In the editor: the section / track row / sub track menus, "Condition...";
View > Condition Flags toggles the flags for the preview. From code: `CineBuilder.condition(section,
"rich, !hurt")`, `CineBuilder.row_condition(track, 1, "hard")`.
| signals | `started`, `finished`, `looped` (a pass is over, `LOOP` / `PINGPONG`), `event`, `gate_reached`, `cut`, `evaluated(t, ctx)` |

### A thing in the world (no camera)

A door with end mode Hold (`demo/world/door_world.tscn`):

```gdscript
player.flags = {&"unlocked": true}   # the lock is a gate with the pass condition "unlocked"
player.play()                        # opens it and holds
player.play_reverse()                # closes it from wherever it is
```

## Editing in the editor

Enable the plugin, open the scene the sequence plays in, then double click a `CineSequence` (`.tres` or `.res`)
in the FileSystem dock or select a `CinePlayer` in the scene. The "Sequencer" bottom panel opens and
previews the sequence on the edited scene. Preview values never reach the scene file: they are put
back before every save and before running the game, and re-applied after. Spawned cameras and
stand-ins appear in the Scene dock under `_CinePreview` while the preview runs (select them there,
in the 3D view or from an outliner row); they are not saved with the scene either.

Sequence files have their own icon, and can be opened from:

- **FileSystem dock**: double click, or right click > "Open in Sequencer". When the scene saved with
  the sequence is not the edited one, it asks "Open scene" or "Keep scene". Right click a folder >
  Create New > "Cine Sequence..." makes a new one there.
- **Inspector**: a selected sequence shows its length, fps, bindings, tracks and scene, with "Open in
  Sequencer" (on the scene open now) and "Open with Scene".
- **Panel**: "Open..." lists the sequences of the project only, recent ones first, with a filter.

New sequences are text files (`.tres`, readable diffs) unless the name typed ends in `.res` (binary).

- **Toolbar** (options, as UE: Save, Sequence settings | Auto key | Snap, the snap options menu,
  the fps menu | Pilot, Lock | Stop at gates, Markers): icon buttons (hover for the name). The snap menu
  picks what snaps (frames, keys and sections, markers, the playhead), whether scrubbing snaps,
  and whether the playhead follows a dragged key (on by default, as UE: the viewport shows the
  pose at that key); the choices are kept per project in the editor's metadata. The fps menu
  switches between frames and seconds (Ctrl+Shift+T) and sets the sequence's frame rate (an
  undo step; key times are in seconds and stay). The Markers button lists the markers by group
  (colour, kind, time; the comment on hover): pick one to select it and move the playhead there. The
  eye hides a group or a marker in the editor (its gates still work), right click renames, groups and
  deletes, "New Group" is at the bottom. At the right
  end the breadcrumb is two buttons, the edited scene and the open sequence (`demo > intro *`,
  `*` = unsaved). The scene button lists the scenes open in the editor and those of the recent
  sequences, then "Browse...": with a sequence open, picking one asks "Change" (the sequence is
  previewed in that scene from now on: its `preview_scene`, an undo step) or "Open only". The
  sequence button lists the sequences opened recently in this project (kept in the editor's
  project metadata, not in the project files), then "Open..." (every sequence of the project) and
  "Browse..." (a file dialog): when the scene saved with the
  one picked (its `preview_scene`, else the scene it was last edited in) is not the edited one, it
  asks "Open scene" or "Keep scene".
- **Transport** (under the outliner, as UE): to start, previous key, previous frame, play /
  pause, next frame, next key, to end, loop. The current time field is at the right of the
  outliner's top bar (Ctrl+T; type a frame, or seconds when times show as seconds).
- **Range bar** (under the timeline): at the left the playback range start (green) and the view
  start, at the right the view end, the playback range end (red) and the sequence length; type a
  value and press Enter. Between them the range slider: its thumb is the part of the sequence in
  view; drag the middle to pan, an end to zoom, click outside it to centre the view there,
  double click to see the whole sequence.
- **Outliner** (left): the top bar is like the Scene dock's: a flat "+" (Add) button, then the
  filter box, which filters the rows by name (the rows above a
  match stay, opened while the filter is on; a matching binding keeps its tracks; the selection
  stays when the filter is cleared, Escape clears it). The filter button next to it shows only
  some rows: "Isolate Selected Rows" (the selected track or binding, the tracks of the selected
  keys and sections), "Only Rows with Keys", "Only the Scene Selection" (the bindings of the nodes
  selected in the scene); they combine with the text, "Show All Rows" switches them off, the
  button is lit while one is on (for the session, not saved). "+" (Add) binds the nodes selected in the Scene dock ("Bind <node>":
  disabled for a node that cannot be bound, it selects the binding of one that has it), and makes
  spawnables from a scene file, Empties, a camera at the editor view (with its cut), master tracks
  and folders. "+" on a binding row adds a track: on top
  "Property" (the node's animatable properties as the inspector lists them: class >
  group > property, a script class under its `class_name`; each adds a Property track, except a
  Node3D's Position / Rotation / Scale, which add the Transform track (or add back the channels of
  that group the user removed), and Visible of a Node3D / CanvasItem, which adds the Visibility
  track; its last entry "Type a path..." opens a dialog of the raw property names that also takes
  a typed path such as `position:x`), then Attach (and Transform / Visibility when the node does not
  offer them in the inspector, or is not resolved), a separator, the other registered track types
  (Event, Reference, project tracks filtered by their `binding_filter`; Property is not among
  them), and after another separator "Child node" (the node's children in the scene, each adds a
  child binding). The same menu is under right click > "Add track".
  Every binding and track row has two button blocks, set apart by vertical lines. Left: Pin (a
  push pin, pushed in when on), Lock (a padlock, closed when on) and Enable (a check mark, a ban
  sign when the row is off). Pinned rows stay
  at the top while the rest scrolls (drag them to reorder the pinned block). Lock keeps keys and
  sections as they are. Enable off skips the track in the game and the preview and hides its keys.
  Lock and Enable on a binding reach every track below it. Right: previous key, key at the
  playhead, next key on every row but folders (on a binding: every track under it; a group row:
  its channels, a channel row: that channel only, a sub track: its section row); on a camera binding and on the Camera
  Cut row a camera button instead: the 3D view looks through that camera (the Camera Cut row: the
  cut result), one at a time, click again to stop. The buttons show on the selected row and, dim, on the other
  rows of its node and the rows above it; other rows show only the toggles that are on, and all of
  their buttons under the mouse. V expands / collapses the selected row, Shift+V
  with everything under it ("Expand all" / "Collapse all" are in the row menu). A tall row (Camera Cut, a track with several
  section rows) centers its name. Double click (or F2, or Rename in the row menu) edits the name in place: Enter or a click elsewhere applies, Escape cancels. Drag reorders, the arrow shows a track's channels.
  A channel row (and a track with one channel) shows the channel's value at the playhead, just
  left of the key buttons: drag it sideways to change it (Shift: faster) or click it to type a
  number; either keys the channel at the playhead (one undo step), with or without auto key.
  Read only on a locked or disabled track.
  Right click opens the row menu, a PopupMenu like the editor's own (an icon on every entry,
  shortcuts as accelerators): add track, add key at the playhead (as the row's key button), add /
  delete sub track, Pin / Lock / Enable as check items (a click toggles, the menu stays open),
  rename / move / delete track (a channel or group row: only "Delete", which removes its channels
  with their keys), expand / collapse. Right click on the empty area under the rows opens the
  Add menu. The timeline's right click menu has icons and accelerators too. With no sequence open the toolbar, "+" and the filter box are dimmed and the shortcuts do
  nothing.
- **Names and icons**: a binding row shows the name of the node it resolved to, with the icon of
  the node's class. The preview's temporary nodes (a spawnable, the stand-in of a runtime binding)
  are named after the binding in the editor (the runtime names them `<id>` / `<id>_preview`), so
  the row, the Scene dock and the binding name agree: renaming the row renames the binding and its
  temporary node, renaming the temporary node in the Scene dock renames the binding (an undo step).
  The stored binding name shows only while no node is there (not spawned yet, not found). Renaming a node in the Scene dock shows at once, and the
  binding's lookup path follows the rename or a move (the sequence is then marked changed).
  Renaming the row renames the scene node (one undo step of the scene; other NodePaths that point
  to the node are not rewritten, unlike a rename in the Scene dock). A Property track reads as in
  the inspector ("Light > Energy" for `light_energy`) with the icon of its value type; a track
  renamed by the user keeps that name.
- **Timeline** (right): a click picks the frame under the mouse (a white
  line, see "Selected frame"). To scrub, drag the playhead: its head at the top or its line (in the
  curve editor too). Keys: click, Shift / Ctrl to add / toggle,
  drag to move, Alt + drag to copy, drag in empty space (or over an unselected section that covers
  the whole sequence) to box select. Sections: click to select, drag to move (up / down changes
  the row; a section that covers the whole sequence moves only once selected), drag an end to trim (content stays in place), Ctrl + drag an end to scale the
  section's time (the content stretches: `rate` changes), Alt + drag the body to slip the content
  under fixed edges (`clip_in` changes), drag a top corner left / right for ease in /
  out (the blend of the section: the handles show on selected sections and on clips).
  Markers: right click the ruler (or double click the marker strip) to add, drag the flag at the top
  of the ruler or the name right of it to move, right click for the kind (label, gate, loop gate), a colour and
  a group; a marker's comment (inspector) shows when hovering it. The
  selection range (I / O at the playhead, or the ruler's right click menu) is a blue band besides
  the playback range: the ruler menu selects the keys inside it or loops playback over it. Esc or right click cancels a drag. Mouse as UE5 Sequencer: the wheel scrolls
  the rows (as over the outliner), Shift + wheel pans in time, Ctrl + wheel zooms (eased over a few
  frames, around the playhead when it is in view); a right or middle drag pans both ways; a right
  click opens the menu; a middle click on a lane keys that track at the mouse. The playback range
  is drawn as a green start line and a red end line (outside it is darkened when a range is set);
  drag their handles at the bottom of the ruler (one undo step), type it in the range bar, right
  click the ruler, or press `[` / `]` at the playhead. A range covering the whole sequence is the
  same as none. The ruler shows a tick and a small label at the bottom for each labelled time
  with minor ticks between them (longer ticks on whole seconds when showing frames), and on top
  the playhead's head (a tall pentagon pointing down at its line) with the current frame beside it, in
  the ruler's font and size but white (seconds when the panel shows seconds). Times before 0 are negative seconds / frames, zero is always
  "0". When the playhead leaves the view (a jump, playback past the edge) the view follows:
  playback pages forward, a jump centres it.
  Key shapes tell the interpolation (as UE): circle = cubic, triangle = linear, square =
  constant, diamond = ease preset or an item key (event, pose); selected keys are in the
  editor's accent colour, the key under the mouse is drawn larger. A section that covers the
  whole sequence on a plain track is a faint band with a line at its bottom; bounded sections and
  clips are full bars. The section edge or ease corner under the mouse lights up, and while
  dragging, a tooltip shows the time and the change. Locked rows are hatched, their sections
  have a red border. Right click a key for Properties, Interpolation, Tangents, Cut / Copy /
  Paste / Duplicate, Set Key Time... (moves the earliest selected key to a typed time, the others
  follow), Snap to Frame (each key to its nearest frame) and Delete.
  A binding row shows the keys of every track below it as dim marks (drag one to move all the
  keys at that time) and a thin layer bar under them, from the first to the last of them: drag
  its middle to move everything under the binding, an end to scale it around the other end
  (keys are retimed, a section with its own start and end moves with its content and keeps its
  length); one undo step. A thin line between two keys holding the same value is a key bar: drag
  it to move both keys.
- **No sequence open**: the timeline area offers "New Sequence..." (saves a new sequence,
  previewed on the scene open now, and opens it), "Open..." (every sequence of the project) and the recent sequences.
- **Look**: colours follow the editor theme (light theme and accent colour included) and sizes
  follow the editor scale. Refusals (a locked track, nothing to key, a wrong file, a save error)
  show in the status line and as an editor toast.
- **Class rows**: under a binding the tracks sit where the inspector shows what they key: a row per
  inspector group of the node's own class, right under the binding (a `Humanoid` node: `Hero > Gaze >
  Turn`, no `Humanoid` row), then a row per class it inherits (`Hero > Node3D > Transform`) with its
  groups. Transform and Visibility are right under Node3D. Only classes with a
  track have a row; tracks with no place in the inspector (Event, Attach, Audio, rigs...) come first,
  right under the binding; a project track names its place with `inspector`. A class row shows the
  keys of its tracks as a binding row does, has key buttons, and folds. It is only a view: nothing of
  it is saved, a binding that resolved to no node yet shows its tracks flat, and dragging a track
  reorders it among the tracks of its group.
- **Channel rows**: the arrow of a track shows its channels. Transform shows Position, Rotation
  and Scale, each with X, Y, Z (the stored channel names stay `loc.x`...); a key on a group row
  stands for its three channels. A Color property shows r, g, b, a, and its bar is drawn as the
  colour over time (a gradient over a checkerboard where it is transparent). A track on one
  component of a colour (`color:a`) becomes a Color track on the whole property when the
  sequence is opened (the sequence is then marked changed): the components without keys keep
  the node's own value, so it plays the same.
  "+" adds or removes channels: on a track with channels (Transform: Position / Rotation /
  Scale, a Vector3 property: x / y / z) and on a group row (Position: X / Y / Z), just left of
  the key buttons. Checked entries
  are there; unchecking one removes its rows and deletes its keys (one undo step), checking it
  adds it back without keys. Removed channels are not keyed (`CineTrack.removed_channels`). The
  row menu of a channel / group row has "Delete" (Delete key) too.
- **Clips and sub tracks**: a track type registered with `lanes` (the demo's Animation track)
  shows a header row with sub tracks under it. "+" on the header (or "Add sub track") adds one.
  Each clip is a bar: drag it to move it or to another sub track, drag its top left / top right
  corner for the blend in / out. Where clips overlap the top sub track wins. A sub track is renamed
  as any row (F2, double click, Rename).
- **Camera Cut row**: the Camera Cut track is a single row at the top of the outliner, or of
  the folder it is in (no sub rows: dragging a cut up or down keeps it on the row). The other master
  tracks are top level rows below it. Right click > "Camera" picks what a cut shows: the cameras of
  the sequence, or a `CineCamera` of the scene, which is bound with it; on the outliner row, for the
  cut at the playhead. "Add Camera Cut at Frame N" cuts there: the cut before it ends, the new one
  takes the rest. Each cut has its camera's name and shows thumbnails
  of what its camera sees, side by side from its start, each at the frame under its middle (UE
  style). They are rendered with the scene at that time: the preview moves to each thumbnail's
  time for one frame, so the 3D view flickers while they render. They render again 0.4 s after an
  edit, an undo or a zoom (only those in view, not while playing, dragging or piloting); right
  click a cut > "Refresh thumbnails" after changing the scene some other way.
- **Selected frame**: a click in the timeline (left or right) picks the frame under the mouse: a white line,
  its number left of the time field over the outliner. The playhead stays; dragging on the
  ruler moves the line. The right click menu acts on that frame, shortcuts act at the playhead: "Add <track> at Frame N" (a key, a cut or a section with the node's value there), paste,
  split, trim, align, markers. Dragging a key or a section clears it.
- **Camera cut blending**: right click a cut > "Blending". With it on, the top corners of the cut
  set its blend: the left one blends in from the cut before it (from the game camera on the
  first cut), the right one of the last cut blends out to the game camera. Off (the default),
  the corners resize the cut like its edges; switching it off removes the blends.
- **Keying**: select a bound node; the inspector shows "Key transform" and "Key property", and
  the engine's key icon on the line of every animated property. Enter keys the selected track with the node's current
  value, S keys the transform. With Auto key on, changing an animated property in the inspector or
  moving the node with the gizmo keys it at the playhead (Pilot moves too).
- **Pilot** (Shift+P): select a camera (CineCamera or Camera3D) and fly the editor view (right mouse
  + WASD). The view looks through the camera once, then the camera moves by as much as the view
  moves (relative follow), so it never jumps to where the editor view was. Other nodes are refused.
- **Inspector**: selecting keys, a section or a marker shows their fields in the inspector (time,
  values, interpolation, ease; section timing, blend, extrapolation, hold; the track's
  `key_properties`).
- **Undo**: every edit is one undo step in the editor's history (the global one for a `.tres`).
- **Save**: Ctrl+S (or the Save button) writes changed sequences and marks them `authored`, so
  `CineBuilder.save()` will not overwrite them. A sequence changed on disk (a builder run, git) is
  reloaded by itself, and asks first only when it has unsaved changes.

Shortcuts (while the panel has focus; the UE5 Sequencer defaults, table in `editor/shortcuts.gd`; rebind them in Editor Settings > Shortcuts under `cine_sequencer`):

| Key | Action |
|---|---|
| Space | Play / pause |
| Left / Right | One frame back / forward (Shift: 10 frames) |
| Ctrl+Left / Ctrl+Right | Nudge the selected keys (or sections, or markers) one frame |
| Up / Ctrl+Up | To the start / the end of the playback range (also Page Up / Page Down) |
| `,` / `.` | Previous / next key, section bound or marker (Ctrl+Shift: markers only) |
| Ctrl+/ , Ctrl+`,` / Ctrl+`.` | Split the sections at the playhead; trim their start / end to it (Ripple: the later sections follow) |
| `[` / `]` | Playback range start / end at the playhead |
| I / O | Selection range start / end at the playhead |
| Home, A, F | Fit the playback range, the whole sequence, the selection in the view |
| `-` / `=` | Zoom out / in |
| V / Shift+V | Expand or collapse the selected row / with everything under it |
| F2 | Rename the selected row |
| Enter | Key the selected track |
| S, Shift+W / E / R | Key the transform; location / rotation / scale only |
| M | Add a marker |
| Ctrl+X / C / V, Ctrl+D | Cut / copy / paste keys at the playhead, duplicate one frame later |
| Delete | Delete the selection |
| 1 / 2 / 3 | Cubic: auto / user / break tangents |
| 4 / 5 / 6 | Linear / constant / ease preset |
| Ctrl+T, Ctrl+Shift+T, Ctrl+F | Focus the time field (outliner top bar), switch frames / seconds, focus the row filter |
| Shift+C, Shift+P | Viewport lock, Pilot |

## Stage 8 tools

- **Time editing** (section and ruler menus, shortcuts above): split the sections under the
  playhead, trim their start / end to it, align sections to the playhead, scale the selected keys'
  times around the playhead ("Scale Key Times..."), insert time at a ruler point or delete the
  selection range's time (everything later moves). The toolbar's Ripple toggle makes trims and
  section deletes move the later sections of the same track.
- **Folders and colour labels**: Add > Folder, or a row menu > Folder > New Folder, groups top level
  bindings, master tracks and other folders. Drag rows into a folder (onto its row or among the rows
  in it), and out of it onto a top level row or the empty area under the rows. The icon is open or
  closed as the row is and has the folder's colour: double click it, or row menu > Set Color. Pin,
  Lock and Enable on a folder reach everything in it, each row keeps its own state; a disabled folder
  does not play in the game either. Removing a folder keeps its contents. While
  the preview runs the Scene dock has a node per folder under `_CinePreview`, nested the same way, with
  the nodes the sequence makes in it; nodes of the scene stay where they are. Colour Label tints binding and track rows.
- **Adding selects**: a new node, camera or track (pasted and duplicated ones too) is selected, the rows
  above it opened.
- **Empty Nodes**: Add > Empty Node makes a bare Node3D / Node2D / Control / Node. Drag spawned nodes (cameras,
  scenes, other Empties) into it: they become its children in the game too, so its Transform moves
  them and its Visible hides them. Their own Transform keys are relative to it, so a node jumps when
  the Empty is not at the origin. Nodes of the scene cannot go in: use an Attach track.
- **Copies**: track row menu > Duplicate track / Copy track, binding row menu > Duplicate binding
  (with its children and tracks, new ids) / Copy its tracks / Paste tracks, master row > Paste
  tracks. View menu > "Save a Copy of the Sequence..." saves another file and opens it.
- **Subsequences, shots and takes**: a Sub / Shot section plays another sequence; double click it to
  edit that sequence in place (the back button returns), its menu sets the sequence and makes /
  switches / deletes takes. A Time track inside the child changes only the child's speed (slow
  motion in one shot): a white line on the section shows where the child ends, and the section menu's
  "Fit to the Child" moves the section's end there.
  A Sub track can also sit on a binding (binding row > Add track > Subsequence): the child's first
  binding plays on that binding, so one short sequence (a jump, a nod) is reused on any actor. Make
  the child's sections additive or relative so it plays from where the actor is. The section's
  `scale_loc`, `scale_rot`, `scale_scale` and `prop_scales` ({property path: factor}) scale what
  the child plays (also on master Sub sections).
- **Bake Animation** (binding row menu): the animations of the AnimationPlayers at and under the
  bound node (an imported FBX / glTF scene's) become keys from the playhead: node transforms to
  Transform tracks, bones to a Bone track, value tracks (a camera's fov) to Property tracks, with
  child bindings made for the nodes under it. "Reduce Keys" (on by default) fits few keys; off, a
  key every frame. Method and audio tracks are skipped. Turn off the player's autoplay afterwards.
- **Path Follow** (binding row > Add track > Path Follow): the node moves along a Path3D binding
  (section inspector: `path`, `units` ratio or meters, `orient`, `face`). Key `position` from 0 to 1
  (or metres). `speed_property` (for example `AnimationTree:parameters/walk/blend_position`) gets
  the speed along the path in m/s, so the project's walk animation follows; no walk cycle is built in.
- **Motion Trail** (View menu): the selected binding's path in the 3D view, with its keys as dots
  you can drag.
- **Check**: the toolbar's Check button counts errors / warnings (missing nodes, unknown eases,
  cuts without a camera, sound clips without a sound, subsequence cycles...) and lists them; picking one selects it. It runs by itself a
  moment after edits, saving with errors warns. Headless, for CI (exit code 1 on errors):

```
<godot> --headless --path . -s res://addons/cine_sequencer/editor/validate_cli.gd -- res://cutscenes
```

- **Render Movie** (View menu): runs the game with Godot's Movie Maker from the project setting
  `cine_sequencer/render_args_template` (`{seq}`, `{name}`, `{scene}`, `{start}`, `{end}`, `{fps}` are
  filled in; the game must start that cutscene and quit at its end) and writes `user://movies/<name>.avi`
  unless the dialog names another file.
- **Live link**: see the Quick start.
- **Shortcuts** can be rebound in Editor Settings > Shortcuts > `cine_sequencer`.
- **Audio track** (master, or on a binding): a section plays a sound (`stream`, `bus`, channel
  `volume_db`, ease in / out fade, `clip_in` = where in the sound it starts). On a binding it plays
  through the node when it is an AudioStreamPlayer (2D / 3D), else through a player added under it.
  Sounds play only during playback (a seek or a scrub is silent).
- **Animation Player track** (on a binding to an AnimationPlayer or its parent): a section plays an
  animation by name, evaluated by time, so scrubbing and seeking show the right pose. Drag a clip over the
  one before it on the same sub track and it cross-fades for as long as they overlap (its ease in). On more
  sub tracks the top one covers the others by its ease. What only one of the clips animates blends with the
  `RESET` animation, else with the value from before playback (bones: the rest pose). Tracks of files from
  before this mix only when you turn on the track's `blend`; otherwise the clip with the larger weight shows alone.
- **Animation Tree track** (on a binding to an AnimationTree or its parent): runs the tree on the sequence's
  time, so a scrub, a seek and reverse show what playing shows. Key its parameters with Property tracks
  (`parameters/...`); the keys of this track are the commands: `travel` to a state (`machine`: the path of a
  nested state machine), `oneshot` a OneShot node with `request` fire / abort / fade_out. Section:
  `start_state`, `preroll_max` (after a jump over more than that many seconds only the last part is run: close,
  not exact). The scene's own tree waits meanwhile and goes on in the last state shown. Method and audio
  tracks of the animations do not fire, and root motion is not applied: use Event / Audio and Transform / Path tracks.
  From code: `CineBuilder.anim_tree(binding, start, end, {start_state = "idle"}).travel(1.0, "run")`.
- **Sockets on bones**: an Attach section, and the Look-at, Orbit and Framing rigs, take a `bone` name (the
  inspector lists them). `socket` is then the path of the Skeleton3D, empty for the first one under the node. No
  `BoneAttachment3D` is needed in the scene; IK modifiers are included.

## Camera shake and haptics

- **Noise** (track on a camera binding, "+ > Camera > Noise"): handheld movement of that camera,
  added before cut blends, so it shows only while the camera is cut to. Section `preset`
  (`handheld_normal`...) or `profile` (a `CineNoiseProfile`), `seed`; keyable `amplitude` /
  `frequency` multipliers. Not scaled by `shake_scale` unless the track's `follows_shake_scale`.
- **Shake** (track on a camera binding, "+ > Camera > Shake"): each section plays a pattern from its
  start on that camera, added before cut blends, so it shows (and vibrates) only while the camera is cut to. `preset` (`impact_light`, `impact_heavy`, `explosion`, `rumble`, `earthquake`) or
  `pattern` (a `CineShakePattern`), `strength`, `seed`, keyable `scale`. Enter adds a section at the
  playhead. Seek and play give the same picture. A Shake track on the master (older sequences)
  no longer plays, Check reports it: Copy track, then Paste tracks on the camera.
- **Impulse**: `CineImpulse.emit(world_pos, "explosion", strength, radius)` from game code, or an
  Event key with `impulse` / `strength` / `radius`. Not replayed by a seek.
- **Haptics** are a separate output that can follow a shake: set a Shake section's `haptic` (0..1)
  and the pad motors follow its envelope (`pattern.haptic_weak` / `haptic_strong`); impulses
  vibrate too. The **Haptic** master track vibrates without a shake: `weak` / `strong` channels for
  a rumble, item keys for pulses (`kind` = `light`, `heavy`, `success`...; or `weak`, `strong`,
  `ms`). Output: `haptic_sink` when set, else the autoload named `Haptics` (the godot-haptics
  plugin, used when present), else `Input` joypad vibration / `vibrate_handheld`. Only forward
  playback vibrates (never a seek, a skip, a pause or the editor preview).

```gdscript
player.shake_scale = settings.screen_shake      # 0..1
player.haptic_scale = settings.vibration        # 0..1, independent
b.shake(cam, 2.0, 2.6, "impact_heavy", {haptic = 1.0})
b.noise(cam, 0.0, 6.0, "handheld_mild")
b.haptic_pulse(3.0, "heavy")
b.haptic_rumble(4.0, 5.0, 0.4, 0.2)
b.event(2.0, &"", {impulse = "explosion", radius = 30.0})
```

## Building sequences from code

```gdscript
var b := CineBuilder.new(6.0, 30)
var box := b.possess("box", {path = "Box", required = true})
var cam := b.spawn_camera("cam_a", {fov = 50.0})
b.transform(box).pos_key(0.0, Vector3.ZERO).pos_key(2.0, Vector3(3, 0, 0), "in_out")
b.property(box, "scale", TYPE_VECTOR3).key(0.0, Vector3.ONE).key(1.0, Vector3(2, 2, 2), "out_back")
b.transform(cam).xf_key(0.0, cam_xf)
b.cut(0.0, cam).from_game(0.5, "in_out")
b.marker(&"wait", 3.0, CineMarker.Kind.GATE)
b.event(3.0, &"pickup", {on_skip = true})
b.save("res://cutscenes/intro.tres")         # refuses files marked authored by the editor
```

Interpolation names: `""` / `"linear"`, `"constant"`, `"cubic"`, or any registered ease preset
(`in_out`, `out_back`, `in_out_sine`...). `at_ms()` / `then(ms)` give a cursor for porting `await`
chains.

### Porting a code cutscene exactly

The procedure (`addons/cine_tools/README.md` has the commands):

1. **Record the code version.** Add the Take Recorder to the scene (only when the tools folder
   exists), list what to sample (actors' transforms, the camera, faded properties) and mark the
   events, then run once with `--fixed-fps 30 -- --cine-record=<name>`. You get
   `<name>.golden.json` and a Reference sequence (`_ref/<name>.ref.tres`).
2. **Write the builder.** Port the `await` chain to `CineBuilder` calls with the same eases
   (register the project's own ease functions under the same names), using `then_timer()` for
   timers (below). Or start from the Reference sequence in the editor ("Bake to Keys").
3. **Record the sequence version** the same way (`recorder.record_player(player, name, sources)`).
4. **Compare** with the golden diff (`golden/diff.gd`, `--align markers` when parts depend on
   the game): fix the port until the report shows no channel over its tolerance.
5. Keep the comparison as a test, so later edits that change the motion are caught.

Record the code version first (`addons/cine_tools`), then port and compare with the golden diff.
At a fixed frame rate Godot's timers do not wait exactly their nominal time:

- `CineBuilder.timer_seconds(seconds, fps, after_timer)` / `then_timer(seconds)`: an
  `await create_timer(seconds).timeout` lasts `floor(seconds * fps)` frames when the timer is created
  in `_process` (the creation frame counts whole), one frame more when it is created in another
  timer's timeout (every await of a chain after the first). Tweens have no such lag.
- A timer callback runs after every node's `_process` of its frame; a sequence event fires inside
  `CinePlayer._process`. An event that starts game code running in `_process` (a walk) goes one
  frame after the time the code reached, or that code starts one frame early.
- Something whose length depends on the game (a walk to a target): an event plus a gate at the
  same time; the game opens the gate when it is done. Compare with `--align markers`.

`demo/cutscenes/sequences.gd` ports `demo/cutscenes/pickup_code.gd` this way and matches it within
0.0001 degrees.

## Extension API

The plugin never references project code. A project registers its own types once at startup,
from a script with a `static func register()`. Name it in the project setting
`cine_sequencer/register_script`: the editor plugin runs it when it starts (so previews, menus and
validation know the project types), and a game can run the same with
`CineRegistry.load_project_registration()` or call its script itself:

```gdscript
CineRegistry.register_track(PoseHandler, {name = "Pose", menu = "Character/Pose", order = 10})
# more info keys: aliases = ["OldName"] (former names, see below), lanes = true (clips on sub
# tracks), section_defaults = {ease_in = 0.2} (fields / params of a section the editor adds),
# icon = "Animation" (name of an editor theme icon for the outliner row), inspector =
# "Humanoid/Anim" (class / inspector group the outliner shows the track under)
CineRegistry.register_node(VeilType)                     # a node for sequences, see "Node types"
CineRegistry.register_adapter(&"character", func(node, ctx): return CharacterWrapper.new(node))
CineRegistry.register_ease(&"in_out", MyEasing.in_out)   # override a default preset
CineRegistry.register_sampler(&"character", func(target): return {...})
```

A project track is a `CineTrackHandler`. Sequences store the track as plain `CineTrack` data with
`type = "Pose"`, so a sequence still loads (and keeps its data) where the handler is not registered;
such tracks are skipped. Do not rename a registered track type.

```gdscript
@tool
extends CineTrackHandler

func evaluate(track: CineTrack, t: float, active: Array, target: Object, ctx: CineContext) -> void:
	# active: [{section, local_t, weight}], target: the adapter (or the node)
	var amount := track.mix(active, &"amount", 0.0)
	target.set_amount(amount)

func capture(track, target, ctx): return target.get_amount()        # restore / blend base
func restore(track, target, state, ctx): target.set_amount(state)
```

Samplers tell the recorder in `addons/cine_tools` how to read a value: `Callable(target) ->
Dictionary` of channel name -> float, int, bool, String, Vector2, Vector3, Quaternion or Color.
Built-in samplers: `transform` (global `pos`, `rot` as a quaternion, `scale` of a Node3D), `camera`
(`pos`, `rot`, `fov` of a Camera3D; plus `focus_distance`, `aperture` of a CineCamera) and
`property:<path>` (one channel named after the property path, indexed paths like `position:x` too).
`CineRegistry.sampler(name)` returns the callable.

To rename a type, register the new name with `aliases = ["OldName"]`: sequences saved with the
old name still play, and the editor rewrites them when they are opened.

A channel entry of `channels()` may carry `group` and `label` for the outliner (`{name =
&"loc.x", group = "Position", label = "X"}`). `section_color(track, section, local_t, base)`
returning a Color makes the editor draw the section as a gradient. `to_clips(track, section)`
backs the editor command "Convert keys to clips".

Optional: `seeked`, `channels`, `section_label`, `key_properties`, `validate`, `bake`,
`wants_target`, `always_evaluate`. Keep per playback state in `ctx`, not in the handler.

`key_properties(track, section, key)` lists the fields the editor inspector shows: `key == null`
for a selected section (stored in `section.params`), the item Dictionary for a selected item key
(stored in the item). Entries are `{name, type, hint, hint_string}`; the hint strings `$bones:<param>` (bones of the binding in that param), `$bindings`,
`$cameras` and `$eases` are filled in by the editor. Return the same list for both when the track
has no item keys (a dialogue line is its section): the editor then keys such a track by adding a
section.

### Components

A sequence can key the **values** of a script and leave what they do to it: a gaze, a breathing, a
procedural lean. Give the script `_cine_update`, bind its node and key its exported values with Property
tracks. After the tracks wrote the values the sequencer calls it, so scrubbing, seeking and playing agree.
No base class and nothing to register; the script also runs in a project without the plugin.

```gdscript
@tool                                   # needed for the editor preview
extends Node

@export_range(0.0, 1.0) var weight := 0.0

func _process(delta: float) -> void:    # the game's own update, off while a sequence drives it
	if not Engine.is_editor_hint():
		_cine_update(0.0, delta, false)

func _cine_update(time: float, delta: float, snap: bool) -> void:
	pass                                # make the pose from the values; snap: at once, no smoothing

func _cine_capture() -> Variant:        # what it writes, as it is now
	return null

func _cine_restore(state: Variant) -> void:
	pass
```

- `snap` is true after a jump (the first update, a seek, a skip, a loop of the sequence) and in the preview unless
  Simulate is on. The result must then depend on `time` and the values only.
- Calling it twice must give the same result: compute from a base, do not add to what is there.
- Optional: `_cine_begin()`, `_cine_end()`, `_cine_order() -> int` (default 150: after values and animation,
  before Attach at 200 and the camera rigs from 250).
- Only bound nodes are updated. Check lists components that are not `@tool`, that cannot be captured, and those
  under a bound node without a binding.

Example: `demo/character/gaze.gd`, keyed by the duet.

### Node types

Nodes a project makes only for its cutscenes (a screen veil, a prop, an effect) can be offered in the
sequencer's Add menu next to Empty Node and Camera. Describe the node with a `CineNodeType` and
register it; the node itself can be of any class and knows nothing of the sequencer:

```gdscript
@tool
extends CineNodeType

func type_name(): return "Veil"            # stored in the sequence, do not rename it (or see aliases())
func menu_path(): return "Screen/Veil"     # "/" makes a submenu. Default: type_name()
func icon(): return "ColorRect"            # an editor icon name or a Texture2D. Default: the node's class
func source(): return preload("res://cine/veil.tscn")   # a scene, a script or a class name
func default_tracks(): return [{type = "Property", property = "color", value = Color.BLACK}]
```

Override `create()` instead of `source()` to build the node in code. The sequence spawns the node at
its start and frees it at the end, as any spawnable; it can go in an Empty Node. The sequence stores
only the name (`CineBinding.spawn_type`): where the type is not registered it still loads, keeps the
tracks and spawns nothing (Check reports it). The node's script needs `@tool` to show in the preview.
`CineBuilder.spawn_node(id, "Veil")` makes one from code (without the default tracks). Example:
`demo/nodes/`.

Project tracks receive the binding's adapter object. The built-in node tracks (Transform, Property,
Visibility, Attach, Spawn, Reference) always receive the node itself, so they work on bindings that
have an adapter (`CineTrack.wants_adapter()`).

In the editor, scripts attached to scene nodes run only if they are `@tool` (others are placeholders:
their `_ready` never ran and calling them fails). An adapter factory can still create a non `@tool`
`RefCounted` wrapper with `new()` and use it: return the game's own wrapper in the game and build
one on the node tree when `ctx.in_editor` (see `demo/demo_register.gd`).

The registry keeps what a project registers in static variables. Scripts run with `-s` should call
`CineRegistry.clear()` before `quit()`: project callables left there crash the engine at exit (the
editor plugin does this when it exits). A game calls it where it ends, for example in `_exit_tree` of the
node that registered (see `demo/world/demo_world.gd`).

## Updating

The editor checks GitHub Releases of `toniqat/godot-sequencer` once, 5 seconds after it starts,
without any message (network errors only print with `--verbose`). When the latest release is newer
than `plugin.cfg`'s version, the toolbar shows an "Update" button: click it, confirm, and the
release zip replaces `res://addons/cine_sequencer/` (files no longer in the release are deleted;
local changes in the folder are lost) and the editor restarts, saving open scenes first.

Turn the check off with the project setting `cine_sequencer/update_check` (the development
project does).

The request is throttled together with the other toniqat plugins (godot-haptics' auto update),
through one file in the editor data folder, `toniqat_update_check.cfg`, shared by every project:
a plugin asks GitHub when its own last answer is older than 6 hours (`CHECK_INTERVAL`), or when
another plugin found its check due in the same editor start (`[round] opened` is later than the
start of the editor process), so the requests go out together. The editor starts in between read the
cached answer (`[toniqat/godot-sequencer] tag / url / notes`): the "Update" button still shows.
Both updaters must keep the same file name, keys and rules.

Publishing a release (development repository): raise `version` in `plugin.cfg`, commit, then push
a matching tag (PowerShell):

```
git tag v0.2.0; git push origin main v0.2.0
```

`.github/workflows/release.yml` checks the tag matches `plugin.cfg`, runs the headless tests and
publishes `cine_sequencer-0.2.0.zip` (`addons/cine_sequencer/`, which holds its own `LICENSE`, a
copy of the repository's).

Asset Library (development repository): the asset installs from GitHub's source archive of a
commit, which `.gitattributes` trims to `addons/cine_sequencer/`. After a release, edit the asset on
godotengine.org/asset-library with the new version string (`plugin.cfg`) and the release commit
hash. Asset fields: category Tools, Godot version 4.5, license MIT, repository and issues URLs of
`toniqat/godot-sequencer`, icon URL
`https://raw.githubusercontent.com/toniqat/godot-sequencer/main/.github/assetlib/icon.png` (256 px,
rendered from `icon.svg`). A moderator reviews each new version before it shows.

## Export

Exclude the editor parts only, so the runtime ships with the game:

```
exclude_filter="addons/cine_tools/*, addons/cine_sequencer/editor/*, addons/cine_sequencer/plugin.gd, addons/cine_sequencer/plugin.cfg, addons/cine_sequencer/icon.svg"
```

## Editor checks (need a person at the editor)

The full list of checks left, every stage, with steps and a result line for each: `docs/CHECKLIST.md`
(Korean). The two stages below are the original English notes.

### Stage 0

Open the project in Godot 4.7 with the plugin enabled, open `res://tests/scenes/demo.tscn`, then
double click `res://tests/sequences/standard.tres` in the FileSystem dock. (The demo world
`res://demo/world/demo_world.tscn` with `res://demo/sequences/duet.tres` shows project tracks: the
friend's poses move and a stand-in hero appears.) The "Sequencer" bottom
panel opens. Messages go to the toolbar status and the Output dock. First switch on the project
setting `cine_sequencer/debug_tools` (Project Settings, advanced) and reload the plugin: the spike
tools are then in the toolbar menu "Stage 0" (the bug icon at the end) and Lock becomes a drop down
with the candidates A to D (without the setting it is one toggle, candidate B). Pilot (the camera
icon) is next to it. Hover a toolbar icon for its name.

1. **Panel**: the panel opens on the sequence and the breadcrumb shows `demo > standard`. Drag the slider:
   the boxes move and the light changes. Selecting the `CinePlayer` node in the scene also opens it.
2. **Save safety**: scrub to 4 s, press Ctrl+S. `git diff tests/scenes/demo.tscn` shows no change, and
   the boxes stay where the preview put them.
3. **Pilot**: select `_CinePreview/cam_a` ("Stage 0 > Select stand-in" selects a spawned node), toggle
   Pilot, fly the editor camera (right mouse + WASD). The camera node should follow. Toggle off.
4. **Lock**: pick each Lock mode A to D in turn while scrubbing. For each, note: does the viewport show
   the cut camera result? Does it stay there while you scrub and move the mouse? Are gizmos and click
   picking usable? Does "Off" give back the normal editor view?
5. **Stand-in**: "Stage 0 > Select stand-in" selects a spawned camera. Is a move gizmo shown, can it
   be dragged?
6. **Undo**: "Stage 0 > Undo history check" adds 1 s to the length. Press Ctrl+Z with the 3D view
   focused, then again with the panel focused. Which one undoes it? Is the scene marked modified?

Report the results; the adopted Lock mode is recorded in `docs/DESIGN_EDITOR.md` 9.2.

### Stage 4

Checked headless (a temporary probe plugin drove the panel in the editor): opening, scrub, stand-in,
marker + editor undo / redo in the global history, keying, auto key, Enter on a project track, the
inspector proxy, save (no preview values or nodes in the scene file, `authored`), reload from disk,
restore on close. What needs eyes and a mouse, on `res://demo/world/demo_world.tscn` with
`res://demo/sequences/duet.tres` (work on a copy, or `git checkout` it afterwards):

1. The outliner rows line up with the timeline lanes while scrolling; the playhead, markers and
   key diamonds draw where expected; zoom (wheel) and pan feel right.
2. Drag keys, box select, Alt + drag copy, drag a selected section, trim its ends, set its ease
   from the top corners, drag a marker. Each is one Ctrl+Z step, and Ctrl+Z works with the panel
   focused.
3. Select the Friend node: the inspector header shows "Key transform" / "Key property". Key a
   property, change the value, Enter on its track. With Auto key on, move the Friend with the gizmo
   at another time: a key appears.
4. Select keys / a section / a marker: the inspector shows their fields and editing them updates the
   timeline and the preview.
5. Ctrl+S, then `git diff demo/world/demo_world.tscn`: only edits you made to the scene itself.
6. Play the edited duet (`godot --path . res://demo/world/demo_world.tscn -- --cutscene=duet`, or
   F6 on the demo world scene): the change shows.
