# UX_REVIEW: sequencer editor against UE5 Sequencer and other timeline tools

Date: 2026-12-19. Status: proposal. Items the user adopts move to `ROADMAP.md` (what) and
`DESIGN_EDITOR.md` (how), then leave this file. Stages: section 7 (U4, U5).

Done and removed from this file: stage U1 (UE mouse and keys: A1 to A4, A9, A10, B1 to B7, B9 to B13,
B16, B17, C6, the transport tooltips), 2026-12-19. See the progress log in `README.md`, `DESIGN_EDITOR.md`
4, 5, 13 and `editor/shortcuts.gd`. Stage U2 (UE layout: A5, A8, C1 to C5, C7, D1), 2026-12-19: see the
progress log, `DESIGN_EDITOR.md` 3 and 5, `editor/transport.gd`, `editor/range_bar.gd`, `editor/toolbar.gd`.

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

(The mouse and shortcut gaps of the first review are closed by stage U1; the layout gaps, transport
in the top toolbar, no range slider, no playback range handles, an 80 px toolbar, by stage U2; the readability and feedback items D2 to D5, D8 to D13 and D15 by stage U3.)
What is left is editing depth (sections 5, 6).

## 2. A: mouse interaction

| ID | Now | UE5 | Proposal | Size |
|---|---|---|---|---|
| A6 | Section edge: drag = trim | Ctrl + drag edge = time scale the section (stretch its keys) | Ctrl + drag edge scales `rate` and the length together (content stretches). Belongs with stage 8 "key time scale" | M |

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
| C8 | Breadcrumb at the right end | Same place as UE: keep | - |
| C9 | Left block Pin / Lock / Enable, right block key navigation | Matches the UE 5.4+ outliner columns (Pin, Lock, Deactivate left; key nav right): keep. Solo was removed on purpose; UE has Mute / Solo as editor-only state. Reconsider only if users ask | - |
| C10 | No colour strip on rows | UE shows the track colour as a thin bar at the row's left edge. Comes with "color labels" (stage 8) | S |

## 5. D: visual and UX design review

| ID | Finding | Proposal | Size |
|---|---|---|---|
| D6 | **Binding rows are empty in the timeline.** A collapsed binding shows nothing, so the user cannot see where its keys are without expanding | UE "combined keyframes" + "layer bars": a collapsed binding row shows the union of its tracks' keys (dim), and a thin bar from first to last key; dragging the bar moves all keys under it (E3) | M |
| D7 | **Channel rows show no value.** UE shows each channel's current value in the outliner as an editable field (the fastest way to nudge one number) | Show the value at the playhead right-aligned before the key buttons (read only first: `channel_value_now` exists); editing by drag / typing as a second step, keyed through `commands.gd` | S, then M |
| D14 | **Master header row** takes a line and has only "+" | Keep (it is the drop target for master tracks); with the U2 row heights it costs less | - |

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

Stages named U1 to U5 so they do not collide with the roadmap's stage numbers (U1 to U3 are done). Each is
independent of the later ones and can be adopted alone. Check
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
| U4 | Outliner depth: summary keys, bars, values, isolate | 5 | 3 to 4 days | - |
| U5 | Editing features, together with roadmap stage 8 | 15 | with stage 8 | stage 8 commands |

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
| A7 | Covered by the snap menu (U2) |
| B14, B15, C8, C9, D14 | Reviewed, kept as they are |
| E16 hover skimming | Cost over value; reconsider after thumbnails get an off switch |
| E17 nested sequences, takes, conditions, time warp | Roadmap stage 7 or its candidate table |

## 8. Skills

Searched for Claude Code skills on UI / UX review. The public ones target web front ends
(`frontend-design`, browser driven `design-review`) or generic heuristic checklists
(`nielsen-heuristics-audit`, `design-ux`); none covers an editor UI drawn with custom `_draw`. None was
installed: the review above uses UE5 conventions and the screen capture as the reference.
