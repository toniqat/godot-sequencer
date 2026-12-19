# UX_REVIEW: sequencer editor against UE5 Sequencer and other timeline tools

Date: 2026-12-19. Status: proposal. Items the user adopts move to `ROADMAP.md` (what) and
`DESIGN_EDITOR.md` (how), then leave this file. Stages: section 7 (U2 to U5).

Done and removed from this file: stage U1 (UE mouse and keys: A1 to A4, A9, A10, B1 to B7, B9 to B13,
B16, B17, C6, the transport tooltips), 2026-12-19. See the progress log in `README.md`, `DESIGN_EDITOR.md`
4, 5, 13 and `editor/shortcuts.gd`.

Scope decided with the user: keep the Godot editor look (theme, fonts, icons), match UE5 Sequencer
in **layout and interaction** (mouse, shortcuts, terms).

How this was checked:

- Code: `addons/cine_sequencer/editor/` (`panel.gd`, `toolbar.gd`, `outliner.gd`, `timeline_view.gd`, `rows.gd`).
- Screen: Godot 4.7 editor, `demo/world/demo_world.tscn` + `demo/sequences/duet.tres`, captured by a
  temporary probe plugin on a copy of the project (display scale 133 %).
- UE5: Epic's current Sequencer docs (hotkeys, toolbar, track list, keyframing, workflow tips).
  Items marked (GK) are general knowledge that the docs read did not confirm.
- Other tools: Unity Timeline 1.8 docs; After Effects, Premiere Pro, Final Cut Pro, Blender, Resolve
  mostly from general knowledge (their help pages refused automated reads).

IDs: `A` = interaction, `B` = shortcuts, `C` = layout, `D` = visual / UX design, `E` = features from
other tools. Size: S (under half a day), M (about a day), L (several days).

## 1. Summary

The outliner (Pin / Lock / Enable left, key navigation right, "+" and filter on top), the Camera Cut
row with thumbnails, section ease corners, Alt + drag copy and the `,` `.` Enter S M keys already
match UE5. The gaps that a UE5 user hits in the first minute:

1. **Transport sits in the top toolbar**; UE5 has it bottom left under the outliner, and has a range
   slider under the tracks (C1, C2).
2. **The playback range** has no handles in the ruler and no green / red lines (A5).
3. **The toolbar is about 80 px high** and rows are tall, so a default bottom panel shows about 8
   rows (D1).

(The mouse and shortcut gaps of the first review, the wheel, right drag, 1 to 5, Home / End, `[` `]`,
are closed by stage U1.)

## 2. A: mouse interaction

| ID | Now | UE5 | Proposal | Size |
|---|---|---|---|---|
| A5 | Playback range: ruler right click menu only; shown as a faint darkening | Green start / red end lines with handles in the ruler, dragged directly; outside is darkened | Draw the two lines and ruler handles, drag to set (one undo step on release), snap like markers | M |
| A6 | Section edge: drag = trim | Ctrl + drag edge = time scale the section (stretch its keys) | Ctrl + drag edge scales `rate` and the length together (content stretches). Belongs with stage 8 "key time scale" | M |
| A7 | Scrub snaps to keys / sections / markers when Snap is on | Same, as separate options ("Snap to keys while scrubbing"...) | See C4 (snap menu) | - |
| A8 | Dragging keys leaves the playhead where it is | The playhead jumps to the pressed / dragged key by default (so the viewport shows that key's pose) | Add as a snap menu option "Playhead follows the dragged key", default on like UE | S |

## 3. B: shortcuts

Current table: `DESIGN_EDITOR.md` 13 (decision D13, UE based; brought in line with UE5's defaults by
stage U1). What is left:

| ID | Key | Now | UE5 | Proposal | Size |
|---|---|---|---|---|---|
| B8 | J / K / L, Down | - | Shuttle back / pause / forward (repeat = faster), Down = play | Add; needs reverse preview playback, check `preview.gd` first. Without reverse: K and L only | M |
| B14 | Ctrl + D | Copy to one frame later | Duplicate (in place, then drag) | Keep: a copy on the same frame is not visible in this editor | - |
| B15 | A | Frame all | Not a UE key (Home does it) | Keep as an alias of Home | - |

Still planned for stage 8 and unchanged: registering the shortcuts in `EditorSettings`.

## 4. C: layout

UE5 Sequencer, for reference. Top toolbar, left to right: Save, Find, Create Camera, Render,
Actions, View Options, Playback Options, Keyframe Options, Auto Key, Edit Options, Snapping (toggle +
drop-down), FPS, Curve Editor, breadcrumbs, Lock at the far right. Above the outliner: "+ Add",
search, filters, and the current time field (GK: top left corner). Under the outliner, bottom left:
the transport (set start, to start, previous key, previous frame, play reverse, play, next frame,
next key, to end, set end, loop). Under the tracks: the range slider.

| ID | Now | Proposal | Size |
|---|---|---|---|
| C1 | Transport (to start, frame back, play, frame forward, to end, stop, loop) at the left of the top toolbar | A footer under the outliner, UE order: to start, previous key, previous frame, play, next frame, next key, to end, loop. Stop goes away as a button (UE has none; Space pauses, Up goes to the start). The top toolbar keeps options only and gets short | M |
| C2 | No horizontal scroll bar or range indicator; the only way to see where the view is in the sequence is the ruler numbers | A range bar under the timeline (same row as the transport footer): drag the middle to pan, the ends to zoom, double click = frame all; at its two ends the numeric fields view start / view end, playback start / end (green / red, pairs with A5) | M |
| C3 | Time field and " / 246 f" in the toolbar | Move the current time field to the outliner header row, left of "+" or right of the filter (UE: top left, Ctrl + T focuses it). The length stays as a field in the range bar (C2) | S |
| C4 | Snap is one toggle for everything | A toggle + drop-down like UE: snap to frames, to keys and sections, to markers, to the playhead, snap while scrubbing, playhead follows the dragged key (A8) | S |
| C5 | Frames / seconds is a toggle; fps only in the inspector | One "30 fps" drop-down like UE: display frames / seconds (later timecode), and the fps values. Frees one button | S |
| C7 | Auto key and "Stop at gates" toggles, Pilot, Lock, Save, Sequence settings as separate buttons, in no group order | Order as UE: Save, Sequence settings, then `|` Auto key, key scope (E13), `|` Snap, fps, `|` Pilot, Lock, `|` Stop at gates (a Playback Options drop-down once it has more than one entry), status, breadcrumb | S |
| C8 | Breadcrumb at the right end | Same place as UE: keep | - |
| C9 | Left block Pin / Lock / Enable, right block key navigation | Matches the UE 5.4+ outliner columns (Pin, Lock, Deactivate left; key nav right): keep. Solo was removed on purpose; UE has Mute / Solo as editor-only state. Reconsider only if users ask | - |
| C10 | No colour strip on rows | UE shows the track colour as a thin bar at the row's left edge. Comes with "color labels" (stage 8) | S |

Resulting layout:

```
[Save][Settings] | [AutoKey][Key scope v] | [Snap v][30 fps v] | [Pilot][Lock] | [Playback v]   status   scene > sequence *
[+] [Filter rows.......] [  45 ] |  ruler (playhead badge, range handles)
 outliner rows                   |  lanes
 ...                             |  ...
[|<][<k][<][ > ][>][k>][>|][loop] |  [0][0] [=====range bar=====] [246][246]
```

## 5. D: visual and UX design review

| ID | Finding | Proposal | Size |
|---|---|---|---|
| D1 | **Density.** At 133 % scale the toolbar is about 80 px high: `_fit_height()` makes every icon button a square as high as the tallest control, so 16 px icons float in 75 px squares and the bar is twice the height of the editor's own viewport bar. Rows are 36 / 34 / 29 px (UE and the Godot Scene dock: about 24). A bottom panel of the default height shows the Camera Cut row and about 7 more rows | Toolbar: do not stretch buttons to the tallest control; use the editor's own button height (as the 3D viewport bar). Rows: binding 28, track 26, channel 22 (times the editor scale, D2). With C1 the top bar also loses 7 buttons | S |
| D2 | **Editor scale is ignored by the drawn parts.** Row heights, key radius, button sizes, hit zones (`EDGE_PX`, `EASE_PX`) are raw pixels; only fonts and icons follow the editor scale. On a 4K display at 200 % keys and handles are half the intended size, on 100 % text is tight | Multiply the layout constants by `EditorInterface.get_editor_scale()` once (a `scale` on `Rows`, used by the outliner and the timeline; 1.0 in tests) | M |
| D3 | **Hard-coded dark blue palette** (`C_BG`, `C_LANE`... in `outliner.gd`, `timeline_view.gd`). With the light theme, or any custom base colour, the panel stays dark blue and its selection yellow / accent orange ignore the user's accent colour. This is the main break with "keep the Godot look" | Derive from the theme: `base_color` / `dark_color_1..3` for rows, `accent_color` for selection and lit toggles, `font_color` for text, `get_theme_color("error_color")`-like for the playhead. Re-read on `NOTIFICATION_THEME_CHANGED`. Track colours stay fixed hues | M |
| D4 | **Whole-sequence sections are loud.** A Transform or Property track with its usual single section spanning the sequence is a saturated full-width bar (the Event and Transform rows in the capture); keys sit on it with low contrast, and bounded clips do not stand out from it | Like UE's infinite sections: a section that covers the whole sequence is drawn as a thin low-alpha band (or only a bottom line in the track colour); bounded sections and clips keep the full bar | S |
| D5 | **Key type is colour only** (all diamonds; green / blue / grey / orange). Hard to read for colour-blind users and against coloured bars | Shape by interpolation as UE does (GK): circle = cubic, triangle = linear, square = constant, diamond = ease preset / item key. Keep one neutral fill (theme font colour), selection in accent | S |
| D6 | **Binding rows are empty in the timeline.** A collapsed binding shows nothing, so the user cannot see where its keys are without expanding | UE "combined keyframes" + "layer bars": a collapsed binding row shows the union of its tracks' keys (dim), and a thin bar from first to last key; dragging the bar moves all keys under it (E3) | M |
| D7 | **Channel rows show no value.** UE shows each channel's current value in the outliner as an editable field (the fastest way to nudge one number) | Show the value at the playhead right-aligned before the key buttons (read only first: `channel_value_now` exists); editing by drag / typing as a second step, keyed through `commands.gd` | S, then M |
| D8 | **Ruler**: one label step, no minor ticks, frames without context; the playhead badge covers labels | Minor ticks between labels (5 or 10 per step, no labels), seconds boundaries slightly stronger when showing frames | S |
| D9 | **Empty state.** With no sequence open the panel is a dimmed toolbar and a blank area; the panel offers no way to create a sequence (the user must know to make a `CineSequence` resource in the FileSystem dock) | Centred hint in the timeline area: "No sequence open", buttons "New sequence..." (save dialog, opens it, sets `preview_scene`) and "Open...", plus the recent list | S |
| D10 | **Feedback.** Status messages sit at the far right of the toolbar in dim text for 6 s; refusals (locked track, no node bound, "Other nodes are refused" for Pilot) are easy to miss | Keep the status line, and use `EditorToaster` (`EditorInterface.get_editor_toaster()`) for warnings and errors | S |
| D11 | **Discoverability of drags.** Ease corners appear only on selected sections; trim / ease / move share one bar with 5 to 6 px zones and only the cursor shape tells them apart | On hover, light the zone under the mouse (edge line or corner triangle); show a small time tooltip while dragging a key, edge or marker (frame number, delta), as UE does | S |
| D12 | **Hover on rows and keys.** The outliner lights row buttons on hover, the timeline has no hover state for keys or sections | Hovered key slightly larger / brighter | S |
| D13 | **Locked / disabled look.** A locked track is only known by its padlock in the outliner; a disabled one is darkened | UE draws a red border on locked sections: a hatched overlay or a border on locked lanes, so a refused drag is explained on the spot | S |
| D14 | **Master header row** takes a line and has only "+" | Keep (it is the drop target for master tracks), but with D1 heights it costs less | - |
| D15 | **Context menus** are complete for rows, sparse for keys (interpolation, copy, delete) | Key menu as UE: Properties (focus the inspector), Interpolation, Cut / Copy / Paste / Duplicate, Set key time..., Snap to frame, Delete | S |

## 6. E: features from other tools

Already planned (stage 8, `DESIGN_EDITOR.md` 5.1) and confirmed as the right set by this survey: split
at the playhead, trim to the playhead, ripple mode, insert / delete time, key time scale, align,
folders, colour labels, filter keywords (`keyed`, `selected`, `type:`), shortcut registration.
Candidates that are **not** in the roadmap yet:

| ID | Feature | Seen in | Why here | Size |
|---|---|---|---|---|
| E1 | Selection range (I / O) with "select keys in range", loop over it | UE (I / O), AE work area (B / N), Unity play range | A second range besides the playback range: loop one beat while the playback range stays; the target of "delete time" / "insert time" | M |
| E2 | Select everything before / after the playhead (Ctrl + [ / ]), then drag | UE, Blender "extend" (E), Premiere track select forward | A cheap "make room here" that works before a full ripple mode exists | S |
| E3 | Layer bars: a summary bar on parent rows; drag the middle to move, an end to scale all keys below | UE Layer Bars, Blender summary row, AE layer bar | Retime a whole character or the whole cutscene in one drag; covers most of "key time scale" | M |
| E4 | Key bars: drag the span between two keys to move both | UE Key Bars | Moves a hold without box selecting | S |
| E5 | Transform selection dialog: move by N frames, scale by factor around the playhead | UE Ctrl + M, AE keyframe assistant, Blender S | Exact retiming by number | S |
| E6 | Isolate / hide rows (show only selected, only keyed, only what the scene selection binds) | UE 5.5 filter bar + Isolate / Hide, AE U / UU and shy, Blender "only show selected" | Large sequences: the filter box exists, add the three toggles as a filter drop-down next to it | M |
| E7 | Edit modes Mix / Ripple / Replace, held temporarily with 1 / 2 / 3 while dragging | Unity Timeline | The planned ripple mode, generalised: overlap = blend (already so on rows), ripple = push later sections, replace = cut what is covered. Take ripple first, replace when clips are common | M to L |
| E8 | Slip: drag a section's content under fixed edges (changes `clip_in`) | Premiere slip, Unity clip-in | Animation clips on sub tracks: fix the phase without moving the cut. Alt + drag on a clip body | S |
| E9 | Hidden-content marks on clips and "Match content" | Unity | Shows that a clip is trimmed inside its source and resets it; needs the source length from the handler | S |
| E10 | Extrapolation shown in the gaps (hold / loop lines before and after a section) | Unity pre / post extrapolate, Blender NLA | `CineSection` has extrapolation already; drawing it answers "what happens outside the bar" | S |
| E11 | JKL shuttle with speed steps | Premiere, Resolve, UE | Review at 2x / reverse (B8) | M |
| E12 | Marker upgrades: colour, comment, jump previous / next (B17), list in a drop-down | AE, Premiere, UE marked frames | Markers are also gates here, so they are navigation points worth a list | S |
| E13 | Key scope for auto key and S: key all / key group / key changed | UE Keyframe Options | Now auto key writes only what changed; "key all" on S is the UE default users expect | S |
| E14 | Auto scroll toggle (follow the playhead while playing) | UE Shift + S, every NLE | `follow_time` always pages; make it a toggle | S |
| E15 | Easy ease on selected keys, time reverse keys | AE F9, keyframe assistant | Ease presets exist (key 6); "reverse keys" is a small command | S |
| E16 | Hover skimming (preview under the mouse without moving the playhead) | Final Cut Pro | Pure evaluation makes it possible; cost: thumbnails / viewport churn. Low priority | L |
| E17 | Nested sequences, takes, conditions, time warp | UE, Premiere nests, FCP compound clips | Already stage 7 or in the candidate table of `ROADMAP.md` | - |

Not adopted: track targeting, linked selection, roles, auditions, multicam, magnetic primary
storyline (footage concepts; sections here are tied to bindings, not to a single storyline).

## 7. Proposed stages

Stages named U1 to U5 so they do not collide with the roadmap's stage numbers (U1 is done). Each is
independent of the later ones and can be adopted alone; U2 and U3 need no data model change. Check
a box when the item is implemented, and remove the stage from this file once it is recorded in
`ROADMAP.md` / the progress log.

Rules for every stage:

- Edits go through `commands.gd` only (`DESIGN_EDITOR.md` 7), no Godot 4.6+ API (D10).
- Update `DESIGN_EDITOR.md` (4, 5, 13), the plugin `README.md` ("Editing in the editor", shortcut
  list) and `editor/` rows of its file table.
- Headless: `tests/unit/test_editor.gd` for logic in `commands.gd` / `rows.gd` / `selection.gd`
  and for hit testing through `tests/support/fake_host.gd`; syntax check on every changed script.
- Screen: capture the panel again with the probe plugin (on a copy of the project) and compare with
  the capture this review started from.

| Stage | Goal | Items | Size | Depends on |
|---|---|---|---|---|
| U2 | UE layout: transport footer, range bar, short toolbar | 9 | 2 to 3 days | - |
| U3 | Readability and feedback | 11 | 2 to 3 days | - |
| U4 | Outliner depth: summary keys, bars, values, isolate | 5 | 3 to 4 days | U3 (D2 scale) preferred |
| U5 | Editing features, together with roadmap stage 8 | 15 | with stage 8 | stage 8 commands |

### U2: UE layout

Goal: the screen is laid out as in section 4 ("Resulting layout"), and the default bottom panel
shows about twice as many rows.
Files: `panel.gd` (`_ready` layout), `toolbar.gd`, a new `editor/range_bar.gd` (range slider and
its fields), `timeline_view.gd` (range handles in the ruler), `rows.gd` (heights).

- [ ] C1 transport footer under the outliner (to start, previous key, previous frame, play, next frame, next key, to end, loop); Stop button removed
- [ ] C2 range bar under the timeline: pan / zoom handles, view and playback range fields
- [ ] C3 current time field in the outliner header row
- [ ] C4 Snap toggle + drop-down (frames, keys and sections, markers, playhead, while scrubbing)
- [ ] A8 "playhead follows the dragged key" in the snap menu, default on
- [ ] C5 fps drop-down (display frames / seconds, fps values) replaces the Frames toggle
- [ ] C7 toolbar order: Save, Settings | Auto key | Snap, fps | Pilot, Lock | Stop at gates, status, breadcrumb
- [ ] A5 playback range: green / red lines and ruler handles, dragged directly
- [ ] D1 density: toolbar at the editor's button height, rows 28 / 26 / 22

Done when: the top toolbar is one editor-button row high; the range bar and the ruler handles
change the same `play_range` (one undo step per drag); the snap options are kept per project
(editor metadata, not in the sequence); the 4.5 floating window still lays out.

### U3: readability and feedback

Goal: the panel reads well on any editor theme and scale, and tells the user what a drag will do.
Files: `timeline_view.gd` and `outliner.gd` (drawing), `rows.gd` (scale), `panel.gd` (empty state,
menus, toasts). D2 and D3 touch every draw call: do them last, in one pass each.

- [ ] D4 whole-sequence sections drawn as a thin low-alpha band
- [ ] D5 key shape by interpolation (circle cubic, triangle linear, square constant, diamond ease / item)
- [ ] D8 ruler minor ticks
- [ ] D9 empty state: "No sequence open", New sequence / Open, recent list
- [ ] D10 warnings and refusals through the editor toaster
- [ ] D11 hover lights the edge / ease zone; time tooltip while dragging
- [ ] D12 hover state on keys
- [ ] D13 locked lanes hatched or bordered
- [ ] D15 key context menu as UE (Properties, Cut / Paste / Duplicate, Set key time, Snap to frame)
- [ ] D2 layout constants times the editor scale
- [ ] D3 colours from the editor theme, re-read on theme change

Done when: captures at 100 % and 200 % scale and with the light theme look proportionate and
legible; a key's interpolation is readable without colour; a new sequence can be created from
the empty panel.

### U4: outliner depth

Goal: a collapsed sequence is still readable and retimable, and one channel value can be changed
without the inspector.
Files: `rows.gd` (summary keys, row filters), `timeline_view.gd` (bars), `outliner.gd` (value
column), `commands.gd` (move / scale many keys), `panel.gd` (filter drop-down).

- [ ] D6 collapsed binding rows show the union of their keys
- [ ] E3 layer bars on parent rows: drag = move, end = scale every key below
- [ ] E4 key bars: drag the span between two keys
- [ ] D7 channel rows show the value at the playhead (read only, then editable)
- [ ] E6 isolate / hide: only selected, only keyed, only what the scene selection binds

Done when: dragging a binding's layer bar moves all its keys in one undo step; editing a channel
value keys it like the inspector does (auto key rules apply); the filter toggles combine with
the text filter.

### U5: editing features (with roadmap stage 8)

Goal: the stage 8 edit set (`DESIGN_EDITOR.md` 5.1) plus what this survey adds to it. Scheduled
by the roadmap, not before it; listed here so the additions are not lost.

- [ ] E1 selection range (I / O), select keys in range, loop over it
- [ ] E2 select everything before / after the playhead (Ctrl + [ / ])
- [ ] E5 transform selection dialog (move by frames, scale by factor)
- [ ] E7 edit modes: ripple first, replace later
- [ ] A6 Ctrl + drag a section edge scales its time
- [ ] E8 slip (Alt + drag a clip body changes `clip_in`)
- [ ] E9 hidden-content marks on clips, "Match content"
- [ ] E10 extrapolation drawn in the gaps
- [ ] E13 key scope: key all / key group / key changed
- [ ] E14 auto scroll toggle (Shift + S)
- [ ] E15 easy ease, reverse keys
- [ ] B8 / E11 J / K / L shuttle (needs reverse preview playback)
- [ ] E12 marker colour, comment, list
- [ ] C10 track colour strip (with the stage 8 colour labels)
- [ ] `EditorSettings` registration of the shortcut table as changed by U1 (already stage 8)

### Not staged

| Item | Why |
|---|---|
| A7 | Covered by C4 |
| B14, B15, C8, C9, D14 | Reviewed, kept as they are |
| E16 hover skimming | Cost over value; reconsider after thumbnails get an off switch |
| E17 nested sequences, takes, conditions, time warp | Roadmap stage 7 or its candidate table |

## 8. Skills

Searched for Claude Code skills on UI / UX review. The public ones target web front ends
(`frontend-design`, browser driven `design-review`) or generic heuristic checklists
(`nielsen-heuristics-audit`, `design-ux`); none covers an editor UI drawn with custom `_draw`. None was
installed: the review above uses UE5 conventions and the screen capture as the reference.
