# DESIGN_EDITOR: 패널, 타임라인, 커브, 뷰포트 락, 편의 기능

`addons/cine_sequencer/editor/`의 설계입니다. 전부 에디터 전용이고 export 에서 빠집니다.
이 폴더의 스크립트에는 `class_name`을 쓰지 않습니다 (RUNTIME 9).

## 1. 파일

```
editor/
  panel.gd                     하단 패널: 배치, 메뉴, 대화상자, 단축키, 씬에서 키 넣기, 오토키, 저장 / 다시 읽기.
                               아웃라이너와 타임라인의 host (씬 파일 없이 코드로 만든다)
  toolbar.gd                   options (UE order), snap / fps menus, breadcrumb
  transport.gd                 transport footer under the outliner, the current time field
  range_bar.gd                 range bar under the timeline: playback / view fields, range slider
  empty_state.gd               over the timeline while no sequence is open: New Sequence / Open / recent
  palette.gd                   the drawn parts' colours, from the editor theme (Palette.of)
  outliner.gd                  바인딩 > 트랙 > 채널 행 (폴더는 8단계)
  timeline_view.gd             룰러, 재생 헤드, 키 레인, 구간 막대, 마커. _draw 한 장 + 자체 히트 테스트
  rows.gd                      아웃라이너와 타임라인이 같이 쓰는 행 배치
  node_info.gd                 인스펙터가 보여 주는 속성 이름 / 그룹 (Property 트랙 이름, "Property" 메뉴)
  curve_window.gd              커브 에디터 창 (툴바 Curves): 도구, 행 트리, 트랜스포트, 자체 룰러, Sync with Sequencer
  curve_view.gd                커브 그래프 (커브 에디터 창의 타임라인 레인 위)
  ghosts.gd                    녹화 고스트 겹쳐 보기 (TOOLS 3.4, View > Ghost)
  selection.gd                 선택 상태 (키, 구간, 마커, 트랙 / 바인딩)와 클립보드
  commands.gd                  모든 편집 명령 (Undo / Redo 는 여기만 통한다)
  key_ops.gd                   채널 / 아이템 키 조작 (모든 필드를 지키며 이동, 삽입, 삭제)
  inspector_keys.gd            EditorInspectorPlugin: 바인딩된 노드의 키 버튼
  key_inspector.gd             선택한 키 / 구간 / 마커의 속성을 인스펙터에 보여 주는 프록시 객체
  preview.gd                   미리보기 재생기 (CinePlayer 를 에디터에서 돌림), 대역 스폰, 저장 전 복구.
                               값 저장은 CinePlayer 의 capture 가 하므로 preview_state.gd 는 두지 않는다
  viewport_lock.gd             에디터 3D 뷰를 컷 카메라에 고정, Pilot
  viewport_overlay.gd          가이드 (세이프 프레임, 3분할, 레터박스), Motion Trail
  preview_window.gd            SubViewport 미리보기 창 (락의 대체안)
  camera_gizmo.gd              CineCamera 프러스텀 기즈모
  thumbnails.gd                카메라 컷 구간 썸네일
  validate_panel.gd            검증 패널
  render_movie.gd              영상 렌더 실행
```

## 2. 패널과 열기

- 하단 패널 "Sequencer". Godot 4.6 이상은 `EditorDock`(하단 슬롯, 가로 + floating 레이아웃 허용)을 만들어
  `add_dock()`으로 붙인다. 예전 API `add_control_to_bottom_panel`은 가로 레이아웃만 허용하는 dock으로 감싸서
  floating이 안 되기 때문. 4.5에는 `EditorDock`이 없으므로 `add_control_to_bottom_panel`을 쓴다.
- 4.5의 새 창 분리: 툴바 "Float" 버튼(4.5이고 멀티 윈도우일 때만 보임)이 패널을 하단 패널에서 떼어
  `editor/float_window.gd`(Window)로 옮기고, 창을 닫거나 버튼을 끄면 하단 패널로 되돌린다. 창은 에디터의
  WindowWrapper처럼 `PanelForeground` 배경을 쓰고, 패널이 쓰지 않은 키 입력을 에디터 본창으로 넘겨
  Ctrl+Z, Ctrl+S 같은 에디터 단축키가 창에서도 동작한다. 분리 여부와 창 위치 / 크기는 프로젝트 메타데이터
  (`cine_sequencer` / `floating`, `window_rect`)에 저장해 다음 실행 때 복원한다.
- 플러그인은 시작할 때 프로젝트 등록 스크립트(`cine_sequencer/register_script`)를 부르고 끝날 때 레지스트리를 비운다
  (RUNTIME 6). 그래서 미리보기와 트랙 메뉴가 프로젝트 트랙을 안다.
- `_handles()`: `CineSequence` 리소스를 열거나(파일 시스템 더블클릭), 씬에서 `CinePlayer` 노드를 선택하면 열린다.
  파일 쪽의 진입점은 2.1.
- **미리보기 맥락**: 시퀀스는 "지금 편집 중인 씬" 위에서 미리본다. 씬에 `CinePlayer`가 있으면 그 노드의 `origin`과
  바인딩 오버라이드 설정을 쓰고, 없으면 임시 플레이어를 만든다. 시퀀스에 `preview_scene` 힌트(경로)가 있어 다른
  씬이 열려 있으면 "이 시퀀스는 <scene> 에서 미리보도록 만들어졌습니다. 열기" 안내를 띄운다.
- 아웃라이너와 타임라인은 `rows.gd`의 같은 행 배치를 쓰고 세로 스크롤을 공유한다. `commands.gd`, `rows.gd`,
  `selection.gd`, `key_ops.gd`는 에디터 API 를 쓰지 않아서 headless 단위 시험으로 확인한다. `timeline_view.gd`와
  `outliner.gd`는 host(패널)를 덕 타이핑으로 받아서 시험에서는 대역 host(`tests/support/fake_host.gd`)로 돌린다.
- **Empty state** (`editor/empty_state.gd`): while no sequence is open the timeline area shows "No sequence
  open", "New Sequence..." (a save dialog; the new `CineSequence` gets `preview_scene` = the edited scene and
  `authored`, is saved and opened), "Open..." and the project's recent sequences in one row.
- **Look** (UX review D2, D3): the drawn parts (outliner, timeline, range bar) take their colours from the
  editor theme through `palette.gd` (`base_color`, `dark_color_1..3`, `accent_color`, `font_color`,
  `error_color`, `success_color`, box selection colours), read again on `NOTIFICATION_THEME_CHANGED`, so the
  light theme and a custom accent work. Track colours stay fixed hues; section bar text stays light (the bars
  are dark). Sizes (row heights, key radius, hit zones, outliner buttons, the outliner column) are the
  constants times `EditorInterface.get_editor_scale()` (`Rows.scale`, `TimelineView.set_ui_scale`,
  `Outliner.set_ui_scale`; 1 in tests).
- **Feedback** (D10): refusals and problems (locked track, nothing to key, Pilot refused, a missing or wrong
  file, a save error) go through `panel.warn()`: the status line and a toast in the editor's toaster
  (`EditorInterface.get_editor_toaster()`, warning or error).
- 서브시퀀스 구간을 더블클릭하면 그 안으로 들어가고, 상단 브레드크럼으로 돌아온다. 안에 있을 때도 부모의 시간
  변환과 바인딩 오버라이드가 적용된 상태로 미리본다 ("부모 맥락에서 편집").
- Implemented (stage 7): double click a Sub / Shot section (or its menu "Enter Subsequence"). The panel edits the
  child (`sequence`, `cmd.sequence`) while the preview keeps playing the root with `preview.focus` = the sections
  from the root down: the panel's time is the child's (seek / time_changed through `to_root` / `from_root`, the
  playback range becomes the section's), node lookups and captured values use the child's scope (scoped ids,
  `binding_map`). The breadcrumb reads "root > child"; the toolbar Back button (and opening another sequence)
  leaves. Edits mark the child dirty; a child embedded in the root's file is saved with the root. The cut
  thumbnails are off inside a subsequence (they render the root's cuts).
- 자식의 Time 트랙 (RUNTIME 4.7): `preview.to_root` / `from_root`가 자식 워프를 거친다. Sub / Shot 구간 메뉴
  "Fit to the Child"는 끝을 `start + (자식 시계 길이 - clip_in) / rate`로 맞춘다 (실행 취소 한 단계, rate 0 이하나
  잠긴 트랙은 비활성). 구간 막대 위에 자식이 끝나는 곳(루프면 회차마다, 최대 64)의 흰 세로선
  (`CineSubTrack.child_ends`).

## 2.1 시퀀스 파일

일반 리소스와 같은 확장자(`.tres` / `.res`)를 쓰되 에디터에서 시퀀스로 구분한다. 전용 확장자는 두지 않는다 (런타임에도
로더가 필요하고 플러그인 없이는 파일을 열 수 없다). `CineSequence`를 상속한 프로젝트 스크립트도 지원하지 않는다 (D11).

- **아이콘**: `cine_sequence.gd`의 `@icon` (`cine_sequence.svg`).
- **더블클릭** (`panel.edit_sequence`): 저장된 씬이 지금 씬과 다르면 툴바에서 고를 때와 같은 "Open scene" / "Keep scene"
  을 묻는다. 이미 열린 시퀀스이거나 지금 씬의 `CinePlayer`가 쓰는 시퀀스이면 묻지 않는다 (인스펙터에서 `CinePlayer`의
  시퀀스를 펼칠 때도 `_edit`가 불린다).
- **인스펙터 머리** (`sequence_inspector.gd`): 요약, 씬, "Open in Sequencer" (지금 씬에서, 묻지 않음), "Open with Scene".
- **FileSystem 메뉴** (`file_menu.gd`): "Open in Sequencer", Create New > "Cine Sequence...". 메뉴를 띄울 때마다 불리므로
  파일을 로드하지 않고 머리만 읽어 판별한다 (`sequence_files.gd`, 압축된 `.res`만 로드).
- **Open 목록** (`sequence_picker.gd`): 프로젝트의 시퀀스만, 최근 것 먼저, 검색. `EditorInterface.popup_quick_open`을
  쓰지 않는 이유: Godot 4.7 은 UID 가 없는 파일을 목록에서 뺀다 (4.5 는 넣는다). headless 빌더가 저장한 시퀀스에는 UID 가
  없다.
- **형식**: 만들기와 사본 저장은 `.tres`가 기본이고 이름에 `.res`를 쓰면 바이너리로 저장한다.

## 3. 툴바

Layout as UE5 Sequencer (UX review stage U2):

```
[Save][Settings] | [AutoKey] | [Snap][v][30 fps v] | [Pilot][Lock][Simulate][View v] | [Stop at gates][Markers v]   status   scene > sequence *
[+] [Filter rows.......] [  45 ] |  ruler (playhead head + frame, playback range handles)
 outliner rows                   |  lanes
[|<][<k][<][ > ][>][k>][>|][loop] |  [0][0] [=====range slider=====] [246][246] / [246]
```

- Top toolbar (`toolbar.gd`): options only. Snap is a toggle plus a menu: snap to frames, to keys
  and sections (and the sequence bounds), to markers, to the playhead, snap while scrubbing,
  "Playhead Follows the Dragged Key" (UE "snap playhead to dragged key", default on). All default
  on; kept per project in the editor's project metadata (`cine_sequencer` / `snap`), not in the
  sequence. The fps menu ("30 fps") switches frames / seconds (Ctrl + Shift + T) and sets
  `CineSequence.fps` (an undo step; key times are seconds and stay) and, under "At the End",
  `CineSequence.end_mode` (RUNTIME 7.3; the preview always finishes and has its own Loop). Stop at gates stays a toggle
  until Playback Options has a second entry. The Markers list (UX review E12, `markers_popup.gd`) is
  a tree: marker groups, "(Default)" first, with their markers in time order (an eye, the colour as the
  icon, the kind, the comment as the tooltip, the time right aligned and dim); picking one selects it and moves the playhead to it.
- Transport footer under the outliner (`transport.gd`): to start, previous key, previous frame,
  play / pause, next frame, next key, to end, loop. No Stop button (UE has none: Space pauses, Up
  goes to the start). The theme has no previous / next key icons: they are drawn at runtime (a key
  diamond and an arrow, as the outliner's key buttons).
- Current time field: right of the filter in the outliner's top bar (UE: top left), Ctrl + T.
- Range bar under the timeline (`range_bar.gd`), in the footer's row: playback start (green), view
  start, the range slider (thumb = the view: drag the middle to pan, an end to zoom, click outside
  it to centre, double click = whole sequence; it also shows the playback range and the playhead),
  view end, playback end (red), sequence length. Fields take frames (seconds when shown so).
- Height: buttons are flat icon buttons at the editor's own button height (as the 3D viewport bar),
  not stretched; text controls (fps menu, breadcrumb, status) get lower style box margins so the
  bar is no higher than the icon buttons (`toolbar.gd` `_fit_height`). Theme icons (`EditorIcons`),
  the name and key in the tooltip, text where the theme has no icon; re-read on theme change.
- Simulate (stage 5): rig damping plays in the preview (CAMERA 4.5). View menu (stage 5): the
  guides of 9.3, "Show Noise and Shakes", "Preview Window", the 3D view the lock and Pilot use;
  kept in the editor's project metadata (`cine_sequencer` / `view`).
- Planned toolbar entries (later stages): validation panel button, movie render button.

Lock is one toggle (candidate B of 9.2, the mode the outliner's camera button uses). The stage 0 tools (the
"Stage 0" spike menu and the Lock A to D candidate list in place of the toggle) show only with the project setting
`cine_sequencer/debug_tools` (default off, read when the toolbar is built: reload the plugin after changing it).

오른쪽 끝은 브레드크럼 `<씬 아이콘> 씬 > <리소스 아이콘> 시퀀스 *` (`*` = 저장 안 됨). 씬과 시퀀스는 각각 따로
누르는 버튼이다. 씬 버튼: 에디터에 열린 씬과 최근 시퀀스들의 씬, "Browse...". 시퀀스가 열려 있으면 고른 뒤
"Change"(시퀀스의 `preview_scene`을 그 씬으로, Undo 한 단계) / "Open only"(씬만 연다)를 묻는다. 시퀀스 버튼: 이
프로젝트에서 최근 연 시퀀스 목록, "Open..."(2.1), "Browse...". 고른 시퀀스에 저장된 씬(`preview_scene`, 없으면 마지막으로
편집한 씬)이 지금 씬과 다르면 "Open scene" / "Keep scene"을 묻는다. 목록은 에디터의
프로젝트 메타데이터(`cine_sequencer` / `recent_sequences`, `[{path, scene}]`, 최대 12개)에 있어 프로젝트 파일에는
남지 않는다. 상태 메시지는 그 왼쪽에 몇 초 동안 보인다 (시퀀스를 열었다는 메시지는 Output 에만).

## 4. 아웃라이너

- 바인딩 추가: 씬 트리에서 선택한 노드를 Possessable 로 / 파일 시스템의 씬을 Spawnable 로 / Empty Node / 카메라 추가(스포너블 `CineCamera` + 컷 트랙에 구간 자동 추가) / 프로젝트가 등록한 노드 타입 (RUNTIME 6.4, `Commands.add_node`).
  - 추가한 노드와 트랙은 선택된다 (붙여넣기, 복제 포함): `panel.gd` `select_binding` / `select_track` 이 위의 접힌 행을 열고 그 행으로 스크롤한다.
  - Add 메뉴 첫 항목은 씬 선택을 따른다: 선택이 없으면 "Bind the Node Selected in the Scene" (비활성), 있으면 노드
    아이콘과 "Bind <이름>". 바인딩할 수 없는 노드 (루트, 미리보기 노드) 면 비활성, 이미 바인딩된 노드면 그 행을 선택한다.
  - 런타임 바인딩은 바인딩 행 메뉴 "Bind at Runtime" (`CineBinding.runtime_bound`): 게임에서는 lookup 을 쓰지 않고
    `bind()` 만 기다린다. 미리보기는 계속 씬 노드를 쓴다.
- **Empty Node**: `spawn_class` 가 `CineBinding.EMPTY_CLASSES` 인 스폰 바인딩. Transform / Visible 이 있는 폴더 역할이다.
  메뉴는 한 항목 + 하위 메뉴 4종 (Node3D / Node2D / Control / Node), 행 아이콘은 종류와 관계없이 흰 원 (사용자 결정). 4종을
  남기는 이유: 부모의 Transform / Visible 이 자식에 전해지려면 같은 계열이어야 한다. 최상위에서 나누지 않는 이유: 하는 일이 같다.
  스폰 바인딩만 안에 들어가고 (`Commands.can_move_to_empty`), 런타임에서도 그 노드의 자식으로 만든다 (RUNTIME 3.3).
  씬에 원래 있던 노드는 옮기지 않는다 (사용자 결정, NodePath 가 깨지지 않게).
- 마스터 트랙은 Master 묶음 없이 각각 최상위 행이다. Camera Cut 행은 자기가 있는 층 (최상위나 폴더) 의 맨 위.
- 트랙 추가 메뉴는 `CineRegistry` 기반이라 프로젝트 트랙이 자동으로 뜬다. `binding_filter`로 대상에 맞는 것만.
- **폴더** (구현됨): `sequence.folders` 의 `CineFolder` 리소스 (`name`, `color`, `enabled`, `locked`, `items`, `folders`).
  최상위 바인딩, 마스터 트랙, 다른 폴더를 담는다 (중첩). Camera Cut 도 담는다.
  - Scene 독: 미리보기 동안 `_CinePreview` 아래에 폴더마다 `Node` 를 같은 구조로 만들고 (`CineContext.folder_nodes`)
    시퀀스가 만든 노드를 그 안에 둔다. 씬 노드는 제자리에 둔다 (사용자 결정). 게임에서는 만들지 않는다.
  - 순서: 마스터 트랙 다음에 폴더, 폴더 안은 하위 폴더 / 마스터 트랙 / 바인딩 순. 바인딩과 마스터 트랙은 시퀀스 배열에
    그대로 있고 표시 순서도 그 배열을 따른다.
  - 핀, 잠금, enable 은 폴더 자체 상태이고 아래로 상속된다 (`Rows.parent_map` 이 폴더를 포함). 항목의 자기 상태는 바뀌지
    않는다. 끈 폴더는 런타임에서도 평가하지 않는다 (`CineEvaluator.is_on`).
  - 드래그 (`outliner.gd` `drop_target`): 폴더 행에 놓으면 그 안으로, 폴더 안의 행에 놓으면 그 자리로, 최상위 행이나 행 아래
    빈 곳에 놓으면 밖으로. 폴더를 폴더 행의 위쪽 30% 에 놓으면 그 앞으로.
  - 아이콘은 접힘 / 펼침 두 가지이고 폴더 색으로 칠한다. 더블 클릭이나 행 메뉴 Set Color 로 색상 선택기를 연다.
  - 폴더를 지우면 내용은 상위 폴더 (없으면 최상위) 로 간다. 예전 사전 형식은 `CineSequence.migrate()` 가 바꾼다.
- **Colour labels** (implemented, stage 8): "Colour Label" on binding and track rows (a preset list): a strip at the
  row's left edge and a light tint on its timeline lane (`sequence.labels`, id -> Color). Folder rows show their colour
  the same way.
- Copies (implemented, stage 8): track row menu "Duplicate track" (next to it, own sections and keys, label
  copied) and "Copy track"; binding row menu "Duplicate binding" (its tracks and child bindings, new ids `<id>_2`,
  name "<name> copy", same folder and labels; ids other tracks hold, such as an Attach parent, are not remapped),
  "Copy its tracks" and "Paste tracks"; master row "Paste tracks". A paste skips tracks that do not fit (master only
  types on a binding, node tracks on the master). View menu "Save a Copy of the Sequence..." writes the root
  sequence (unsaved edits included) to another file and opens it: embedded subsequences are copied, subsequences
  with their own file stay shared. Commands: `copy_section`, `copy_track`, `copy_binding` (static), `track_fits`,
  `duplicate_track`, `paste_tracks`, `duplicate_binding`.
- 이름 변경, 순서 드래그, 색 라벨. Rename: double click, F2 on the selected row, or the row menu. Right click on the
  empty area under the rows opens the Add menu (the same entries as "+").
- **상단 바**: 씬 독처럼 납작한 "+"(Add) 아이콘 버튼, 그 오른쪽에 검색창.
- **검색**: "+"(Add) 오른쪽 검색창이 행을 이름으로 거른다 (`rows.gd`의 `filter`, 대소문자 무시). 일치한 행, 그 위의
  행들(필터가 있는 동안만 펼침, 사용자의 펼침 상태는 그대로), 일치한 행 아래의 행들을 남긴다. 필터 중에 접은 행은
  검색어가 바뀔 때까지 접힌 채로 둔다. 선택은 행이 아니라 객체에 붙어 있어 필터를 지워도 남는다. Escape 로 지운다.
- **Row filters** (UX review E6): a filter drop-down right of the search box with three check items,
  combined with each other and with the search text (`rows.gd`: `isolate`, `scene_only` +
  `scene_bindings`, `only_keyed`): "Isolate Selected Rows" (taken when switched on: the focused track or
  binding and the tracks of the selected keys / sections; nothing selected is refused), "Only Rows with
  Keys" (keys, item keys or bounded sections: clips, cuts, events; a band without keys does not count; a
  binding when a track below it has), "Only the Scene Selection" (the bindings of the nodes selected in the
  scene, followed while on). A row that fails is left out with what is below it; the rows above a kept
  row stay (opened when they fail themselves). "Show All Rows" switches all off. Session only (not
  saved); isolate is cleared when another sequence opens. The button is lit while one is on.
- **Value field** (D7, UE): a channel row, and the row of a track with a single channel, shows the
  channel's value at the playhead (`panel.channel_value_now`, the evaluated value) right aligned just left
  of the right block. Drag it sideways to change it (0.01 per pixel, rotation 0.5 degrees; Shift 10 times),
  click it to type a number or arithmetic ("1.5 * 2"). Either keys the channel at the playhead through
  `commands.gd` (`key_values_live` during the drag, one undo step "Key value"), whether auto key is on or
  not (decision of 2026-12-19: the field is an explicit sequencer edit). Read only (a warning on click)
  on a locked / disabled track and on a channel that is not a float. Left out when the outliner is too
  narrow (the name first). Inside an ease in from the current value (`from_current`) the shown value is
  the blend, so a key there may not show at once.
- **행 선택**: 채널 그룹 / 채널 / 하위 트랙 행도 클릭하면 그 행이 선택된다 (`selection.gd`의 `sub`).
  하위 트랙 행에서 Delete 는 그 하위 트랙을 지우고, 마지막 하나면 남겨 두고 클립만 비운다 (`remove_lane`).
- Row buttons (binding and track rows), in two blocks set apart by vertical lines:
  left block Pin / Lock / Enable toggles (dim when off, lit when on). Pin keeps the row in a block at the
  top that does not scroll (pinned rows reorder by drag among themselves, `CineSequence.pins`). Pin is
  only on top level rows and master tracks (`Rows.can_pin`): the rows under a binding (its tracks,
  child bindings) have Lock / Enable only, the Pin slot left empty, and no Pin in their row menu.
  Toggle and key buttons are 18 x 18 (`BTN_W`, `BTN_H`), one every 20 px. Row backgrounds by depth
  (`Rows.tier`): top level bright, the rows right below less bright, deeper rows dark (the timeline
  the same, deeper rows striped). Lock
  stops key / section edits (timeline drags, keying, inspector, paste, delete). Enable off (a ban
  sign) skips the track in the game and the preview, hides its sections and keys and freezes it
  (replaces the former mute; Solo was removed). Lock and Enable on a binding reach every track below it.
  Right block: previous key / key at the playhead / next key on every row but folders (a group row:
  its channels, a channel row: that channel only, a sub track: its section row); on a camera binding and the Camera Cut
  row a camera lock button instead (the 3D view looks through that camera, or the cut result; one
  at a time). Visibility (`Outliner.family_rows`, `button_alpha`): normal on the selected row, dim on the
  other rows of its node and the rows above it, hidden elsewhere. A toggle that is on always shows in its
  colour. The row under the mouse shows all of its buttons, the one under the mouse bright.
- Home / End: expand / collapse the selected row and everything under it; Ctrl+Home / Ctrl+End every
  row. Also at the end of the row context menu.
- **Row menu** (right click): a native PopupMenu (looks like the editor's own menus), an editor icon
  on every entry, shortcuts as accelerators, Pin / Lock / Enable as check items that keep the menu
  open. "Add key at the playhead" does what the row's key button does. A channel / group row has no
  Rename / Move / Delete track, only "Delete" (removes its channels with their keys). Removed from
  it: Add section at the playhead, Show channels (the arrow), Refresh thumbnails (right click a
  cut), Restore when finished and Edit track in the inspector (the inspector of the selected track).
  The timeline's context menu uses the same icons / accelerators.
- **Channels "+"**: a track with channels (Transform: Position / Rotation / Scale, a Vector3
  property: x / y / z) and each group row (Position: X / Y / Z) have a "+" that lists them, checked
  when present. Unchecking removes the rows and deletes their keys (one undo step), checking adds
  the channel back without keys; removed channels are not keyed (`CineTrack.removed_channels`,
  editor only). Every "+" (add track / sub track / channels) is a plain "+" without background,
  just left of the right block.
- **씬과 같은 이름**: 바인딩 행은 저장된 `binding.name`이 아니라 실제로 연결된 씬 노드의 이름과 그 클래스
  아이콘을 보여 준다. 미리보기의 임시 노드(스포너블, 런타임 바인딩의 stand-in)는 에디터에서 바인딩 이름으로
  붙는다 (런타임은 `<id>` / `<id>_preview`, `panel.gd`의 `_sync_preview_names`): 행 이름을 바꾸면 바인딩과 임시
  노드가 함께 바뀌고, 씬 독에서 임시 노드 이름을 바꾸면 바인딩 이름이 따라간다 (Undo 한 단계). 노드가 아직
  없을 때(스폰 전, 못 찾음)만 `binding.name`. 씬 독에서 노드 이름을 바꾸거나
  옮기면 바로 반영되고, 바인딩의 lookup 경로도 따라 바뀐다 (`panel.gd`의 `_sync_scene_nodes`, 시퀀스는 변경됨으로
  표시). 행의 이름을 바꾸면 씬 노드의 이름이 바뀐다 (씬의 Undo 한 단계). 이름 변경은 행 위에서 바로 한다
  (더블 클릭 / 행 메뉴 Rename, Enter 또는 바깥 클릭 = 적용, Escape = 취소).
- **인스펙터와 같은 이름**: Property 트랙은 인스펙터에 보이는 이름으로 표시한다 (`light_energy` -> "Light > Energy",
  `node_info.gd`). 사용자가 이름을 바꾼 트랙은 그 이름을 유지한다. 트랙 행에는 값 타입 / 트랙 종류 아이콘.
- **"+" 버튼**: 평소에는 흐리고, 마우스가 올라간 행과 선택한 행에서 밝다 (`outliner.gd` `add_alpha`).
- **클래스 행**: 바인딩 아래 트랙은 인스펙터에서 그 값이 있는 자리에 놓인다: 상속한 클래스마다 한 행,
  그 안에 인스펙터 그룹마다 한 행 (`Hero > Node3D > Transform`). 노드 자신의 클래스는 바인딩 행과 같은 뜻이라 행을 두지
  않고, 그 그룹과 트랙을 바인딩 바로 아래에 상속 클래스보다 먼저 놓는다 (`Humanoid` 노드: `Hero > Gaze > Turn`). 트랙이 있는
  클래스만 보이고, 인스펙터에 자리가 없는 트랙 (Event, Attach 등)은 바인딩 바로 아래 먼저 온다. 프로젝트 트랙은 등록 정보
  `inspector` ("Class/Group")로 자리를 정한다. 보기만 바꾼다: 저장되는 데이터는 `binding.tracks` 그대로다
  (`rows.gd`의 `groups_fn`, `node_info.gd`의 `track_groups`). 노드를 아직 못 찾은 바인딩은 예전처럼 평평하다.
- **Add track menu**: "Property" on top (the node's animatable properties as class > group > property,
  a script class under its `class_name`; each adds a Property track, except a Node3D's Position / Rotation / Scale,
  which add the whole Transform track or add back the removed channels of that group, and Visible, which adds the
  Visibility track; the last entry "Type a path..." is the raw property list / typed path dialog such as
  `position:x`). Then Attach (Transform / Visibility only when the inspector does not offer them), a separator,
  the other track types (Event, Reference, project tracks; no Property), and after a separator "Child node"
  (the node's children in the scene, each adds a child binding).
- **채널 그룹**: 트랙의 `channels()` 항목이 `group` / `label`을 주면 그룹 행 아래에 채널 행을 둔다. Transform 은
  Position / Rotation / Scale 아래에 X / Y / Z (저장되는 채널 이름은 `loc.x` 등 그대로). 그룹 행의 키 하나는 그 그룹
  채널들의 키 묶음이라 드래그하면 같이 움직인다.
- **Color 트랙**: Color 속성 트랙은 r / g / b / a 채널 행을 가진다. `color:a`처럼 색의 한 성분만 가리키는 Property
  트랙은 시퀀스를 열 때 속성 전체의 Color 트랙(그 성분 채널만 키 있음)으로 바꾸고 변경됨으로 표시한다
  (`commands.gd`의 `upgrade`). 키가 없는 성분은 캡처한 값을 쓰므로 결과는 같다.
- **하위 트랙 접기**: 접힌 laned 트랙은 한 줄 높이(`LANE_H`) 한 행이고, 타임라인에는 하위 트랙들 클립의 시간 구간을
  합친 막대만 그린다 (`Rows.merged_spans`, 행의 `merged`). 그 막대는 클릭 / 드래그 대상이 아니다.
- **하위 트랙**: `lanes`로 등록한 트랙 종류(데모의 Animation)는 머리 행 + 구간 줄(row)마다 하위 트랙 행으로
  보인다. 머리 행의 "+"가 하위 트랙을 추가한다 (`track.settings.lanes`). 겹치면 위쪽 하위 트랙이 우선이다 (평가는
  트랙 핸들러 몫).
- **폴더**: 트랙과 바인딩을 폴더로 묶는다 (접기, 색, 폴더 단위 뮤트 / Lock). 데이터는 `CineSequence.folders`.
- **검색 필터**: 이름 부분 일치, `type:pose`, `keyed`(키가 있는 것만), `selected`(씬에서 선택된 노드의 바인딩만).
  The last two exist as row filters (above); the keywords in the search text are still stage 8.
- 바인딩 행을 클릭하면 씬 트리에서 그 노드(또는 대역)가 선택된다. 반대로 씬에서 노드를 고르면 그 바인딩이 강조된다.

## 5. 타임라인

- Ruler (frames / seconds). A left click anywhere picks the frame (white line, a drag on the ruler moves it); only a
  drag of the playhead's head or line scrubs (user decision 2026-12-22, `TimelineView.on_playhead`; keys, edges,
  markers and range handles on the line come first; the grab keeps its distance, a press alone does not move it). Mouse as UE5 Sequencer: the wheel scrolls the rows (the same
  distance over the outliner and the timeline, `TimelineView.WHEEL_PX`), Shift + wheel pans in time, Ctrl + wheel
  zooms (eased, around the playhead when it is in view). A right or middle drag pans both axes. A right click
  without a drag (the mouse stayed inside `DRAG_PX`) opens the context menu on release; a middle click without a
  drag on a lane keys that track at the mouse (it moves the playhead there). Frame the selection: F, frame all: A, Home.
  The ruler has labels and ticks at the bottom with minor ticks between them (10, 5 or 2 per label step, at
  least 6 px apart, whole frames when showing frames; ticks on whole seconds are longer), and the playhead's
  head on top (2026-12-21, UE5 style: a tall pentagon pointing down at the playhead line, the current frame
  right of it in the ruler labels' font and size, white; left of it near the right edge). 재생 헤드가 뷰 밖으로 나가면(Stop, 점프, 재생) 뷰가 따라간다: 재생은 페이지 넘김,
  점프는 가운데로.
- 키 레인: 키 선택(클릭, Shift / Ctrl 추가, 박스 선택), 드래그 이동(스냅), 복사 / 붙여넣기(헤드 위치 기준), 삭제,
  복제(Alt + 드래그).
- Section bars: drag the body = move (up / down changes the row, sections may overlap), drag an end = trim (cutting
  the start moves `clip_in`, the content stays in place), drag a top corner = ease in / out length. A bounded
  section moves at once, selected or not (as UE). **The exception is a section that covers the whole sequence**
  (`TimelineView.spans_sequence`: the usual single section of a Transform or Property track): while it is not
  selected a drag over its body box-selects keys and a click selects it, because there would be no place to start
  a box select otherwise; once selected it moves too. Ctrl + click toggles a section instead of grabbing it.
  **Ctrl + drag an end** (UX review A6, UE) scales the section's time: the edge moves, `rate` changes so the
  local times at both edges stay (`clip_in` too), the content stretches; ease lengths scale with it, one frame
  long at least (`Commands.scale_section_live`, "Scale section", the tooltip shows the factor). **Alt + drag the
  body** (E8, slip) moves the content under edges that stay: `clip_in -= dt * rate`, whole frames when snapping
  to frames (`Commands.slip_section_live`, "Slip section"). Both are refused on locked / disabled tracks.
  겹친 부분의 교차 페이드 그림은 8단계.
- 블렌드 핸들: 구간 위쪽 모서리를 좌우로 끌면 ease in / out 이 생긴다. 클립(하위 트랙의 구간)과 선택된 구간에는
  모서리에 삼각형 핸들을 그리고, 블렌드가 아직 닿지 않은 부분은 어둡게 칠한다. 클립은 선택하지 않아도 몸통 드래그로
  바로 움직인다. 카메라 컷 구간은 우클릭 메뉴 "Blending"을 켠 뒤에만 모서리가 블렌드 핸들이 된다: 왼쪽은 앞 컷에서의
  `blend_in`(첫 컷은 `from_game`), 마지막 컷의 오른쪽은 `blend_out`. 꺼져 있으면 모서리는 길이 조절이고, 끄면 블렌드
  값을 지운다.
- 색 그라데이션 막대: 트랙의 `section_color()`가 색을 주면(Color 속성 트랙) 구간 막대를 시간에 따른 색으로 칠한다
  (투명한 부분은 체크무늬). 키가 없는 성분은 미리보기가 캡처한 값을 쓴다.
- 드래그는 Esc 또는 우클릭으로 취소한다. 놓기 전까지는 매 이동마다 시작 상태로 되돌린 뒤 전체 이동을 다시
  적용하고, 놓을 때 하나의 Undo 액션이 된다.
- 트랙 행의 화살표로 채널 행을 펼친다. 채널 행에는 그 채널의 키만 보이고 값 곡선이 흐리게 그려진다.
- **Key marks** (D5, as UE): the shape tells the interpolation, circle = cubic, triangle = linear, square =
  constant, diamond = ease preset or an item key (event, pose...). One neutral fill (the theme's text colour),
  the accent colour when selected. The key under the mouse is drawn larger and brighter (D12).
- **Whole-sequence sections** (D4, UE infinite sections): a section covering the sequence on a plain track row
  (`TimelineView.is_band`; not a clip, not a camera cut) is a faint band with a line in the track colour at its
  bottom and no label, so keys read well on it. Bounded sections and clips keep the full bar.
- **Hover and drag feedback** (D11): the section edge or ease corner under the mouse lights in the accent colour
  (ease corners show on hover too), as do the playback range handles. While dragging keys, sections, edges,
  ease corners, markers or a range handle a small tooltip near the mouse shows the time and the change
  ("45  (+9)"; for an ease corner the blend length).
- **Locked rows** (D13): a frozen (Lock, not Enable off) row is hatched and its sections have a red border.
- **Summary keys** (D6, UE combined keys): a binding row shows one dim mark per key time of the tracks
  below it (its children's too, enabled ones), expanded or not; a mark stands for every key at that time,
  so clicking selects them all and dragging moves them all (the binding row stays the focused row).
- **Layer bar** (E3, UE layer bars): a thin bar at the bottom of a binding row, under the summary keys,
  from the first to the last thing that can move below the binding (`Commands.layer_of`: the keys of
  band sections, and bounded sections whole; locked / disabled tracks left out; no bar on a locked
  binding or when the span is one time). Drag the middle = move everything, an end = scale around the
  other end (keys of bands are retimed, a bounded section's start is scaled and its length kept, its
  content with it: decision of 2026-12-19). `Commands.retime_live`, one undo step ("Move layer" /
  "Scale layer"); the span stays inside the sequence (or inside what it already covers) and one frame
  long; the layer's tracks are no snap target; Esc cancels. The bar's ends light under the mouse.
- **Key bars** (E4, UE): a thin line between two neighbouring keys of a section that hold the same value
  (every channel the marks stand for; channel, group, track and sub track rows, not items). Dragging it
  selects both keys and moves them like a key drag.
- **Key context menu** (D15, UE order): Properties (the keys in the inspector), Interpolation, Tangents, Cut /
  Copy / Paste at the playhead / Duplicate (one frame after the earliest key), "Set Key Time..." (the earliest
  selected key goes to the typed time, the others keep their distance: `Commands.set_keys_time`), "Snap to
  Frame" (each key to its nearest frame: `Commands.snap_keys_to_frames`), Delete. Each is one undo step.
- **선택한 프레임**: 우클릭하면 그 프레임이 선택된다 (`panel.gd` `picked_time`, 플레이헤드는 그대로). 흰 세로선으로 그리고
  번호는 아웃라이너 위 시간 필드 왼쪽에만 보인다. 메뉴 항목은 모두 그 프레임에 작용하고 이름에 프레임이 들어간다
  ("Add Camera Cut at Frame 255", Split / Trim / Align / Paste / 마커). 왼쪽 클릭도 프레임을 고르고, 키나 구간을 끌면 지워진다. 단축키는 플레이헤드 기준 그대로다.
- **컷의 카메라**: 컷 우클릭 > Camera (행 메뉴는 플레이헤드의 컷): 카메라 바인딩과 씬의 `CineCamera`. 바인딩이 없는 것을
  고르면 바인딩까지 한 번에 만든다 (`Commands.set_cut_camera`, `add_cut`). 썸네일 왼쪽 위에는 카메라 노드 이름.
- 마커: 룰러 우클릭으로 추가(M 도 유지), 깃발은 룰러 맨 위, 이름은 깃발 오른쪽 (다음 마커 앞에서 잘림). 그룹은 `CineMarker.group` 과
  `CineSequence.marker_groups`, 숨김은 에디터 표시만 끈다 (그리기, 히트, 스냅, 이동에서 빠짐. 게이트는 동작, 사용자 결정).
- 마커 줄: 추가(M), 이름 / 색 / 종류(label, gate, loop_gate) / 메모 편집, 드래그. 게이트는 자물쇠 모양.
  UX review E12: `CineMarker.comment` (편집용 메모, 런타임은 안 씀)는 인스펙터에서 쓰고, 마커에 마우스를 올리면
  툴팁(종류, 이름, 시간, loop gate 의 되돌아갈 시간, 메모)으로 보인다. 우클릭 메뉴 "Color"에 색 프리셋
  (`panel.gd` `MARKER_COLORS`), 툴바의 Markers 목록(3).
- Snap targets: frames, other keys, section bounds, markers, the playhead, each switchable in the
  snap menu (3). The dragged keys / markers are no target of themselves (where the drag has them
  now included), and the playhead is none while it follows dragged keys.
- Playback range (UE): a green start and a red end line through the ruler and the lanes, outside
  darkened when a range is set. Their handles sit at the bottom of the ruler (`RANGE_HANDLE_H`) and
  are dragged directly (snapped, one undo step on release, `Commands.set_props_live`). The range is
  kept inside the sequence and at least one frame long; covering the whole sequence stores
  `Vector2(-1, -1)` (no range, `TimelineView.range_value`).
- Selection range (UX review E1, UE): a second range besides the playback range, stored in
  `CineSequence.selection_range` (editor only, `Vector2(-1, -1)` = none, an undo step). I / O set its
  start / end at the playhead (the other end as for `[` / `]`); the ruler menu sets them at the mouse,
  clears it, selects every key inside it ("Select keys in the selection range", `TimelineView.keys_in_time`:
  all rows, scrolled away ones too) and switches "Loop the selection range" (panel state, not saved: the
  preview then plays and loops over it instead of the playback range). Drawn as a blue tint over the
  lanes with edge lines and a bar at the bottom of the ruler above the range handles (brighter while
  looping). Not draggable (set it again with I / O). Stage 8 "delete time" removes it.

- Conditions (2026-12-21, RUNTIME 4.9): section menu "Condition...", track row menu "Condition...", sub
  track row menu "Row Condition..." open one dialog (flags "a, !b", "Check every frame"; empty clears),
  one undo step each (`Commands.set_condition`, `set_row_condition`; deleting a sub track moves the row
  conditions below it up). The outliner shows "? a, !b" after the name of a track / sub track row with a
  condition, a section bar starts its label with its own and its row's. View > Condition Flags lists
  every flag the sequence (and its children) reads as check items for the preview (`preview.flags`,
  read through `flag_fn`, not saved; the scene's player keeps its own `flags`); a toggle opens a new
  session. Sections off under those flags are dimmed (the track's and row's conditions too, not the
  scopes above).

### 5.1 편집 편의 (D6)

| 기능 | 동작 |
|---|---|
| 구간 분할 | 헤드 위치에서 선택 구간을 둘로 (Ctrl + /). 채널 키는 양쪽에 나뉘고 경계에 키 삽입 |
| 트림 | 구간 시작 / 끝을 헤드로 자름 (Ctrl + , / Ctrl + . as UE). `clip_in` 보정으로 내용은 제자리 |
| 리플 | 리플 모드에서 구간 / 키를 옮기거나 지우면 그 뒤의 모든 것이 같이 밀림 / 당겨짐. 범위: 트랙 / 전체 |
| 시간 삽입 / 삭제 | 헤드 위치에 N 프레임 삽입, 선택 범위(I / O, 5) 삭제 (전체 리플, 시퀀스 길이 변경) |
| 키 시간 스케일 | 선택 키 무리의 양 끝 핸들을 끌어 비율로 늘림 / 줄임 (Ctrl + 드래그: 반대쪽 기준). 숫자 입력 대화상자 |
| Lock / Enable | Lock: keys and sections cannot change (still selectable). Enable off: not played, hidden, not editable. See 4 |
| 정렬 | 선택 키를 헤드로 모으기, 선택 구간의 시작 / 끝 맞추기 |

Implemented (stage 8, `commands.gd` time editing):

- Split (`split_section`, Ctrl + / or the section menu): the selected sections under the playhead, else the ones
  of the selected track. Each channel gets a key at the cut on both sides with the value and slope there; the
  automatic tangents of the keys left on each side are frozen (BREAK) so the curve keeps its shape (a cubic
  segment cut in two is then a Hermite pair: close, not exact). Items at the cut go right. A camera cut's right
  part loses blend in / from_game / arc / lock_prev, its left part blend out.
- Trim (`trim_section`, Ctrl + , / Ctrl + .): the content stays in place. With the toolbar's Ripple on, the later
  sections of the track follow (trimming the head moves the section's rest left too).
- Ripple (toolbar toggle, track scope): Delete of sections (`ripple_delete_sections`) and trims. Not done: ripple
  while dragging sections or keys, a "whole sequence" scope.
- Insert / delete time (ruler menu "Insert Time here...", "Delete the Selection Range's Time"): sections, keys,
  items, markers, play range and the length move; a section across the point / range grows / shrinks; what is
  inside the deleted range goes.
- Key time scale: key menu "Scale Key Times..." (percent around the earliest selected key, `scale_keys`). Not
  done: the drag handles on the selection's ends.
- Align: key menu "Move to the Playhead" (the earliest key there, the others keep their distance); section menu
  "Align Start / End to the Playhead" (`align_sections`).

## 6. 키 넣기

- **인스펙터 키 버튼** (`EditorInspectorPlugin`): 바인딩된 노드(또는 대역)를 선택하면 인스펙터 머리에
  "Key transform"(위치 / 회전 / 스케일 묶음)과 "Key property"(애니메이션 가능한 속성 메뉴, 트랙이 없으면 만들고 현재
  시간에 키), 그리고 이미 트랙이 있는 속성의 줄 끝에 엔진의 키 아이콘(`EditorProperty.keying`, 애니메이션 패널과
  같은 것). 속성 아래에 따로 버튼 줄을 달던 방식은 같은 이름의 속성이 둘로 보여서 없앴다 (현재 시간에 키가 있는지는
  아웃라이너 / 타임라인에서 본다). 애니메이션 패널이 이미 키 아이콘을 켰으면 그대로 둔다.
- 키를 넣을 구간: 그 시각에 활성인 구간(가장 낮은 줄), 없으면 가장 가까운 구간을 그 시각까지 늘림(내용은 제자리),
  구간이 없으면 시퀀스 전체 구간을 만든다. 새 수치 키는 cubic auto, bool / int / String 은 constant. 회전 키는
  곡선의 값에 가장 가까운 각도로 넣는다 (360 도 뒤집힘 방지).
- **오토키**: 켜져 있으면, 이미 트랙이 있는 속성의 값이 바뀔 때 현재 시간에 키를 넣거나 고친다. 변경 감지는
  `EditorInspector.property_edited`와 뷰포트 기즈모 변형(선택 노드 transform 을 프레임마다 미리보기 결과와 비교).
- **키 / 구간 인스펙터**: 타임라인에서 키, 구간, 마커를 고르면 프록시 객체가 인스펙터에 올라가 시간, 값, 보간 모드,
  이징 프리셋, 트랙별 속성(`key_properties`)을 편집한다. 프로젝트 트랙(포즈 이름 enum 등)도 별도 UI 없이 편집된다.
  `key_properties(track, section, key)`: key 가 null 이면 구간 필드(`params`에 저장), 아이템이면 그 키의 필드.
  hint_string `$bindings` / `$cameras` / `$eases`는 에디터가 목록으로 채운다. `$bones:<바인딩 param>`, `$animations`, `$states`는
  미리보기의 노드에서 읽는다 (RUNTIME 3.9 ~ 3.11). 두 경우에 같은 목록을 돌려주는 트랙
  (대사 한 줄 = 구간)은 Enter 로 키를 넣으면 구간이 생긴다. 바인딩 / 트랙 / 시퀀스 자체는 리소스를 그대로
  인스펙터에 올린다 (그 편집도 Undo 에 들어가고, 패널은 `property_edited`로 변경 표시와 미리보기 갱신을 한다).
- Enter = 선택 트랙에 현재 값으로 키, 숫자 1 / 2 / 3 / 4 = 선택 키 보간 모드(cubic auto / linear / constant / ease).

## 7. Undo / Redo 와 저장

- **처음부터 전부 `EditorUndoRedoManager`**. 모든 편집은 `commands.gd`의 함수 하나로만 하고, 그 함수가 do / undo 를
  등록한다. 타임라인이 리소스를 직접 고치는 코드는 금지 (나중에 붙이기 매우 어렵다).
- 구현은 스냅샷 방식: 편집 전에 바꿀 리소스를 `touch()`(저장 속성 복사), 직접 고친 뒤 `commit()`이 전후 복사본을
  do / undo 로 등록한다. 배열 / 딕셔너리 / packed 배열은 복사, 안의 리소스는 공유(따로 touch). 바뀐 것이 없으면
  액션을 만들지 않는다.
- 드래그는 누르는 동안 임시 적용, 놓을 때 하나의 액션으로 커밋. 연속 키 넣기(오토키, 인스펙터 값 끌기)만
  `MERGE_ENDS`로 합친다.
- Undo 히스토리는 시퀀스 리소스 객체에 건다 (`create_action(name, merge, sequence)`의 `custom_context`): 씬
  히스토리와 섞이지 않게. 0단계 확인: 외부 `.tres`는 `GLOBAL_HISTORY`(id 0)에, 씬은 씬별 히스토리(id 2 등)에
  들어가 서로 섞이지 않고, 시퀀스 히스토리에서 undo 하면 값이 돌아온다 (headless 에디터 시험). 에디터 단축키
  Ctrl+Z 가 포커스에 따라 어느 히스토리를 고르는지는 사용자 확인 항목.
- 저장: 시퀀스는 외부 `.tres`. `EditorPlugin._save_external_data()`에서 변경된 시퀀스만 `ResourceSaver.save`.
  탭 제목에 변경 표시(*).
- 리소스가 디스크에서 바뀌면(빌더 재실행, git) 바로 다시 읽고, 저장하지 않은 변경이 있을 때만 묻는다 (에디터 포커스 복귀, 파일 시스템 변경 때 수정
  시각 비교). 다시 읽으면 그 시퀀스의 Undo 히스토리를 비운다.
- 저장하지 않은 시퀀스가 있으면 에디터를 닫을 때 묻는다 (`_get_unsaved_status`).

## 8. 미리보기와 상태 복구

스크럽하면 씬 노드의 값이 실제로 바뀐다. 이걸 놓치면 씬 파일이 미리보기 값으로 오염된다.

- `preview_state.gd`: 미리보기가 값을 쓰기 전에 그 (노드, 속성)의 원래 값을 저장한다. 트랙의 `capture()`를 그대로
  쓴다.
- 복구 시점: 씬 저장 직전(`_apply_changes`, `_save_external_data`), 패널 닫기, 다른 시퀀스 열기, 씬 탭 전환, 게임
  실행 직전(`_build`), 플러그인 비활성화. 저장 뒤에는 다시 적용한다.
- 미리보기가 쓴 변경은 씬의 Undo 히스토리에 넣지 않고, 씬을 "수정됨"으로 표시하지 않는다.
- **스포너블과 대역**: 편집 중인 씬 루트 아래에 미리보기 플레이어(`_CinePreview`)를 붙이고, 스포너블과 대역은 그
  아래에 둔다. 0단계 확인 (headless 에디터): 미리보기가 노드 값을 바꾼 상태로 씬을 저장해도 씬 파일에는
  원래 값만 저장되고 `_CinePreview`, 스포너블, 락 카메라는 저장되지 않는다. 저장 뒤 미리보기 값이 다시 적용되고,
  씬 Undo 히스토리에는 아무것도 쌓이지 않는다.
- **미리보기 노드의 owner**: Scene 독은 씬 루트가 owner 인 노드만 트리에 그리고, 3D 뷰의 클릭 선택도 owner 가 있는
  노드만 잡는다. owner 가 없으면 아웃라이너 행 클릭으로 인스펙터에는 뜨지만 씬 노드로는 잡히지 않는다. 그래서
  미리보기 중에는 `_CinePreview`, 스포너블, 대역의 owner 를 씬 루트로 둔다 (`preview.gd`의 `set_scene_owned`).
  owner 가 있는 노드는 씬 파일에 저장되므로, 씬이 pack 되기 전에 부르는 `_apply_changes`에서 owner 를 떼고 저장 뒤
  (deferred)에 다시 준다. `_save_external_data`는 pack 뒤에 불리므로 떼는 시점으로 쓸 수 없다. 트리에서 빠진 노드는
  owner 를 잃으므로 (Spawn 트랙) 다시 준다 (잠시 기다렸다가, 8.1). 미리보기를 닫을 때 플레이어는 그 자리에서 씬에서 뺀다.
  락 카메라(`_CineLockCamera`)는 owner 없이 둔다. Scene 독에서 `_CinePreview`를 선택해도 시퀀스를 다시 열지 않고,
  미리보기 노드는 "씬 선택에서 바인딩 만들기" 대상에서 뺀다. 확인 (4.7 headless 에디터): Scene 독에 `_CinePreview`,
  `cam_a`, `cam_b`가 보이고, 저장한 씬 파일에는 없고, 저장 뒤 owner 가 돌아온다.
- 게임 코드를 부르는 Event 는 에디터에서 발동하지 않는다 (RUNTIME 4.5 `editor` 플래그).
- 편집 뒤에는 같은 세션에서 다시 평가한다. 세션이 시작할 때 해석 / 캡처한 것(바인딩, 트랙 목록, 속성 경로)이
  바뀌면 복구 후 새 세션을 연다 (`preview.gd`의 `signature`). 순서만 바뀌면 세션을 유지한다 (8.1).
- 오토키의 기즈모 감지: 평가 직후의 transform 을 기억하고, 선택한 바인딩 노드(와 Pilot 대상)가 그와 달라지면 사용자가
  움직인 것으로 보고 키를 넣는다. 저장 전 복구 때는 기억을 지워서 복구값을 키로 오인하지 않는다.

### 8.1 노드가 많을 때의 비용 (2026-12-22)

노드 300개 (행 약 2,000개)에서 재서 정한 규칙. 새 기능도 지킨다.

- **순서 변경은 구조 변경이 아니다.** `signature`는 순서를 빼고 비교하고, 순서는 `order_sig`로 따로 본다. 순서만 바뀌면
  `CinePlayer.reorder()`가 평가기를 새 순서로 다시 만들고 스폰된 형제 노드의 순서만 맞춘다. 캡처값과 노드는 그대로다.
  결과는 새 세션과 같아야 한다 (`test_editor_perf.gd`).
- **스냅샷 비교는 값으로** (`Commands._same`): 리소스는 같은 객체인지만 본다. `var_to_str`은 아래 리소스를 모두 글자로
  쓰므로 쓰지 않는다. 바꾼 객체마다 `touch()` 하므로 빠지는 변경은 없다.
- **편집 한 번에 화면 갱신 한 번**: `edited`가 갱신한 프레임의 `history_changed`는 건너뛴다. 인스펙터 목록
  (`get_property_list`) 캐시는 시퀀스 편집으로는 지우지 않는다 (`_refresh_view(false)`).
- **드래그 한 걸음**은 `Rows.layout_sig`가 같으면 행을 다시 만들지 않는다. 인스펙터는 항목 구성이
  같으면 값 칸만 갱신한다 (`KeyInspector.follow` + `EditorProperty.update_property`). 구성이 바뀔 때만 전체를 다시 만든다.
- **그리기**는 보이는 행만 (`Rows.shown_range`), 키 찾기는 정렬된 시간에서 이분 탐색, 선택 확인은 `Selection.KeySet`.
- 씬 노드 이름 감시 (`_sync_scene_nodes`)는 초당 10번.

행 번호와 노드는 다음 순간 무효일 수 있다.

- 행 번호는 `rows.serial`이 같을 때만 유효하다. 드래그는 객체를 기억하고 다시 찾는다 (`Outliner._follow_drag`).
- 컨텍스트의 `spawned` / `targets` / `folder_nodes`는 밖에서 해제될 수 있다. 타입 변수에 담기 전에 `is_instance_valid`로
  본다 (해제된 노드를 타입 변수에 넣으면 그 함수가 거기서 끝난다).
- **미리보기 노드와 Scene 독** (Godot 4.6 / 4.7 엔진 버그 회피, 4.8 에서 첫째는 고쳐짐):
  - 행이 이미 있는 부모의 0번 자리에 행이 들어가면 `Tree`의 자식 캐시가 깨진다 (`local_vector.h` "Index p_pos ... out of
    bounds"). 스폰된 노드의 부모인 `_CinePreview`의 0번은 owner 없는 `_CineFirst`가 차지한다.
  - 행이 짧은 간격으로 지워지고 생기면 에디터가 죽을 수 있다 (`SceneTreeEditor::_update_tree`, 힙 손상, 엔진의 정확한 결함은
    못 찾음). 새 노드는 0.15초, 다섯 프레임 이상 변화가 없을 때 owner 를 받는다 (`Preview.own_delay`, `own_waiting`). owner 만
    바뀌면 독이 모르므로 부모의 `child_order_changed`를 한 번 보낸다.
- 언제 올지 모르는 신호(`frame_post_draw`)는 `await` 하지 않고 연결한 뒤 `_exit_tree`에서 끊는다. 멈춘 코루틴은 잡고 있는
  리소스를 에디터가 끝날 때까지 놓지 않는다 (4.5 에서 종료 때 크래시).
- 드래그 중의 undo 는 열린 편집을 먼저 취소한다 (`_apply_many`). 다른 시퀀스를 열거나 씬을 바꿀 때는 `_stop_drags()`.

### 8.2 인스펙터에 띄운 객체와 .NET 에디터의 종료 (2026-12-28)

**인스펙터에 띄우는 `RefCounted`는 플러그인이 꺼질 때 람다를 쥐고 있으면 안 된다.** .NET 에디터가 닫히면서 죽는다 (종료
코드 139, `godotsharp_internal_refcounted_disposed`). 그래서 `panel.gd`의 `shutdown()`이 `KeyInspector.release()`로 프록시가
쥔 것을 모두 놓는다. 프록시에 변수를 더하면 `release()`에서도 비운다 (`test_editor_perf.gd`가 확인).

엔진이 하는 일 (4.7.2 소스):

1. .NET 에디터의 인스펙터 플러그인(`GodotTools/Inspector/InspectorPlugin.cs`, `_CanHandle`)이 인스펙터에 뜬 객체마다 C# 래퍼를
   만든다. 래퍼는 참조를 하나 쥐고, `inspect_object(null)` 뒤에도 남는다.
2. 종료 때 GDScript 가 먼저 끝나고, 그다음 C# 이 남은 래퍼를 버린다 (`DisposablesTracker.OnGodotShuttingDown`). 프록시는
   이때 해제된다.
3. 람다의 소멸자(`GDScript::UpdatableFuncPtr`)는 자기를 만든 스크립트를 참조 없이 포인터로 읽는다. 프록시의 람다를 만든
   `panel.gd`는 이미 해제되어 있다.

람다가 없는 객체는 래퍼가 남아도 괜찮다 (시퀀스와 바인딩을 인스펙터에 띄운 채 닫아도 종료 코드 0).

## 9. 뷰포트 카메라 (결정 D3)

두 방향이 있고, 난이도가 다르다.

| 기능 | 방향 | 난이도 |
|---|---|---|
| **Pilot** | 에디터 카메라 -> 컷 카메라 (에디터 뷰를 움직이면 그 카메라가 따라옴) | 쉬움. 공개 API |
| **Lock** | 컷 카메라 -> 에디터 뷰 (스크럽하면 뷰가 컷 결과를 보여 줌) | 어려움. 공개 API 없음 |

### 9.1 Pilot (먼저 만든다)

- 켜면: 뷰포트 카메라를 대상 `CineCamera`의 현재 transform / fov 로 옮기고(에디터 카메라를 그 위치로 보내는 것은
  1회성이라 덮어쓰기 경쟁이 없다), 이후 매 프레임 `EditorInterface.get_editor_viewport_3d(i).get_camera_3d()`의
  전역 transform 을 `CineCamera`에 쓴다.
- 오토키가 켜져 있으면 변경이 키가 된다. 꺼져 있으면 Enter 로 키.
- 평소의 뷰포트 내비게이션(WASD 비행, 궤도, 줌)이 그대로 카메라 조작이 된다.
- fov 는 에디터 카메라 fov 를 일시적으로 `CineCamera.fov`로 맞춘다 (끌 때 복구).

### 9.2 Lock (0단계 스파이크에서 방식 결정)

Godot 는 이 기능을 공개 API 로 제공하지 않는다. 아래 후보를 순서대로 시험하고, 채택 방식을
`addons/cine_sequencer/README.md`와 이 절에 기록한다.

- **A**: `EditorInterface.get_editor_viewport_3d(i)`의 viewport RID 에 `RenderingServer.viewport_attach_camera`로
  플러그인 소유 카메라 RID 를 매 프레임 붙인다. 에디터가 자기 카메라로 되돌리는지, 되돌린다면 어느 시점인지 확인
  (`RenderingServer.frame_pre_draw`에서 붙이면 이기는지).
- **B**: 에디터 카메라의 transform / fov 를 매 프레임 덮어쓴다. 에디터 내비게이션이 다음 프레임에 자기 값으로
  되돌리는지 확인 (`_process` 순서, `_forward_3d_gui_input`으로 입력 가로채기).
- **C**: `Camera3D`를 선택했을 때 나오는 뷰포트 "Preview" 체크박스를 에디터 UI 트리에서 찾아 켠다 (취약).
- **D**: 뷰포트 View 메뉴의 "Cinematic Preview"(씬의 current 카메라로 표시)를 메뉴 항목으로 켠다. 플러그인이 씬에
  owner 없는 `Camera3D`를 current 로 두고 값을 쓴다. 메뉴 접근이 UI 트리 탐색이라 C 와 같은 취약점이 있지만,
  동작 자체는 에디터가 보장한다. 실제 동작과 접근 가능 여부를 확인.
- **대체안**: 시퀀서 패널 안 `SubViewport`(같은 `world_3d` 공유) 미리보기. 채택 방식이 실패하면 자동 전환.

공통으로 갖출 것:

- 채택 방식은 `viewport_lock.gd` 한 파일에 가둔다. 엔진 버전이 바뀌면 여기만 고친다.
- 락 중에는 기즈모와 선택 피킹이 에디터 카메라 기준으로 어긋날 수 있다. 락 중 기즈모 숨김 + 클릭 선택 차단을
  기본으로 하고, 락을 풀면 복구.
- 락 토글은 툴바와 카메라 컷 트랙 행의 아이콘. 뷰포트가 여러 개면 대상 뷰포트 선택.
- 락 + Pilot 동시: 락 상태에서 마우스로 뷰를 움직이면 현재 컷 카메라가 움직인다 (UE 와 같은 동작). A / D 방식에서는
  입력을 `_forward_3d_gui_input`으로 받아 카메라에 직접 적용해야 한다.
- 최종 출력에는 블렌드와 노이즈 / 쉐이크가 포함된다. "노이즈 끄고 보기" 토글.

### 9.2.1 Implementation notes (stage 5)

As built. Where this differs from 9.1 / 9.2 above, this section wins.

- **Lock = B** (write the editor camera every frame), adopted on the user's decision (2026-12-20)
  before the stage 0 GUI check; the candidates A, C, D stay in `viewport_lock.gd` behind
  `cine_sequencer/debug_tools` until that check. If the check finds B unusable, switch the
  toggle's mode in `panel.gd` (`_last_lock`) and in `toolbar.gd`.
- **Fallback, automatic**: while locked, when the locked 3D view is not on screen (another main
  screen such as 2D or Script, or no 3D view) the preview window (`preview_window.gd`: a
  `SubViewport` sharing the edited scene's world, looking through the lock camera, guides on top)
  opens, and closes when the 3D view is back. View > Preview Window keeps it open while locked.
- **Lock + Pilot**: with the lock on, Pilot flies the camera the view looks through (the locked
  camera binding, else the camera cut to now), not the selection, and the lock stops writing the
  view while piloting. A camera driven by a rig warns that Pilot moves its keys only.
- **Picking**: while locked and not piloting, a left click in the 3D view is consumed (no pick,
  no gizmo drag). Gizmos are not hidden: Godot has no API for it.
- **Noise off**: View > Show Noise and Shakes (`CinePlayer.editor_shake`, `ctx.show_shake`).
- **Pilot auto key**: the pilot target joins the gizmo auto key check (`_check_gizmo_edits`):
  with Auto Key on, a move keys its Transform track (one undo step per drag, merged).
- **Viewport choice**: View > 3D View 1 to 4 (`ViewportLock.viewport_index`).

### 9.3 가이드와 Motion Trail (D6)

`viewport_overlay.gd`: `EditorPlugin._forward_3d_draw_over_viewport`로 그린다.

- **가이드**: 화면 비율 마스크(프로젝트 설정 비율, 2.39:1, 사용자 지정), 레터박스 마스크(프로젝트의 레터박스 트랙 값
  연동은 프로젝트가 콜백으로), 3분할 격자, 중앙 십자, 액션 / 타이틀 세이프 프레임(90 % / 80 %). 락 상태에서만 표시.
- **Motion Trail**: 선택한 바인딩의 Transform 궤적을 뷰포트에 선으로 그린다. 프레임마다 점, 키는 큰 점. 범위는
  재생 범위 또는 헤드 앞뒤 N 프레임.
  - 계산은 평가기를 시각만 바꿔 여러 번 돌려 얻는다 (순수 평가의 이점). 리그가 움직이는 카메라도 그대로 나온다.
  - 키 점을 뷰포트에서 드래그하면 그 키의 위치 값이 바뀐다 (Transform 키가 있는 트랙만. 리그 결과는 읽기 전용).
  - 비용: 변경이 있을 때만 다시 계산하고 캐시. 프로젝트 트랙이 무거우면 "Transform 만" 모드.
- 카메라 프러스텀 표시: 락이 아닐 때 선택한 `CineCamera`의 프러스텀과 초점 거리 평면.
- Implemented (stage 5): the guides (`viewport_overlay.gd`, drawn on the locked view's overlay
  only, `set_force_draw_over_forwarding_enabled`) with frame ratios Project, 2.39:1, 1.85:1, 16:9,
  4:3, 1:1, 9:16 or none, the area outside masked; thirds; centre cross; safe frames 90 % / 80 %.
  The letterbox track link is left to projects. The frustum is a gizmo on every `CineCamera`
  (`camera_gizmo.gd`), shown when locked too.
- Motion Trail implemented (stage 8, `motion_trail.gd`): View > Motion Trail shows the path of the selected
  binding (or the selected track's binding) over the playback range (the whole sequence without one), one sample
  per frame up to 600, in every 3D view. Samples come from `CineEvaluator.read_binding_at` (only that binding's
  tracks run at the sample time, then the current frame is put back): a rig camera's path is right, but other
  bindings stay at the current frame. Bigger dots are the location keys of its Transform tracks; dragging one
  moves the key in the plane facing the view (through the sequence origin or the parent node, one undo step).
  Recomputed after an edit or a selection change, at most 4 times a second, not while playing. Not done: the
  "N frames around the playhead" range, a "Transform only" mode.

## 10. 커브 에디터

- 선택한 트랙 / 채널을 그래프로. 여러 채널 동시 표시, 채널별 색, 표시 토글, 잠금.
- 키: 추가, 이동(시간 / 값 축 고정 Shift), 박스 선택, 삭제. 탄젠트 핸들 드래그.
- 보간 / 탄젠트 모드: constant, linear, ease(프리셋 선택), cubic auto / user / break, 가중 탄젠트 토글.
- 보기: 프레이밍(F = 선택, A = 전체), 정규화 보기(채널마다 0..1 로 맞춰 겹쳐 봄), 값 축 스냅.
- 도구: "베지어로 변환"(ease -> cubic), 평탄화, 선형화, 키 줄이기(오차 한계 내에서 키 수 감소: Take Recorder 로
  녹화한 조밀한 키를 다듬는 데 필요).
- 타임라인과 선택 / 헤드 / 줌을 공유한다.
- 이징 프리셋으로 충분한 동안은 필요가 낮다. 그래서 로드맵에서 타임라인과 카메라 뒤(6단계)에 둔다.
- Implemented (stage 6): `editor/curve_view.gd`, a Control over the timeline's lanes (the timeline keeps
  the ruler, the marker strip, the playhead and the time zoom; the outliner stays on the left to pick
  rows). The toolbar toggle "Curves" shows it. Curves: the float channels of the focused row (a binding:
  all its tracks but Reference, a track: its channels, a group / channel row: those) and of the selected
  channel keys, one curve per section holding the channel; X / Y / Z (and R / G / B) suffixes take the
  axis colours. Selection is the panel's `sel.keys` with a channel name, so the inspector proxy and the
  key shortcuts (Delete, copy / paste, nudge) work on curve keys too. Ease keys draw their curve without
  handles; the curve menu's "Convert Ease to Bezier" turns them into weighted cubic segments
  (`CineChannel.ease_to_cubic`). Value snap: Ctrl during a key drag (the grid's half step). Reduce keys:
  three tolerances relative to each channel's value range (fine 0.2 %, medium 1 %, coarse 4 %).
  Curve filters (2026-12-21, next to Reduce Keys; RUNTIME 3.6): "Euler Filter" (the selected rotation keys:
  Transform `rot.*` and every `<prefix>rot.*` channel, Property tracks on `rotation_degrees` / `rotation`),
  "Smooth (Gaussian)..." asks a width in frames (default 2), "Smooth (Butterworth)..." a cutoff in Hz
  (default 3). Each works on every channel between its first and last selected key, one undo step
  (`Commands.euler_filter_keys`, `smooth_keys`).
  "Linearize" is the Linear interpolation item. Not done: a value snap toggle in the toolbar, curve
  view state saved per sequence.
- Own window (2026-12-21, as UE5's Curve Editor tab): over the timeline the curves hid which rows they
  belonged to. "Curves" now opens `editor/curve_window.gd`, a separate window laid out like the
  sequencer: curve tools on top (Frame, Frame All, Normalized, Auto / User / Break / Linear / Constant,
  Flatten, Tangents menu, Filters menu; the same actions as the curve menu, `panel.curve_tool`), the
  breadcrumb "sequence > binding > track > channel" of the shown row, then the row tree (the sequencer's
  rows: a row without float channels shows no curve and says so) with a filter box, the time field and
  a transport, and on the right its own ruler / marker strip with the curve view over it and a range bar.
  "Sync with Sequencer" (checkbox, kept per project): off, the window has its own focused row and its
  own time zoom / pan; on, a row picked in either editor is picked in the other and the time axes move
  together. Key selection, rows (expand, filter) and the playhead are always shared. F / A / - / = act
  on the curve window while it has focus.

## 10.1 바인딩 위의 서브시퀀스 (2026-12-21, RUNTIME 5.1)

- 바인딩 행 메뉴 > Add track > Subsequence 로 바인딩에 Sub 트랙을 둔다. 구간의 Set Sequence, 더블클릭으로 들어가기,
  Fit to the Child 는 마스터 Sub 와 같다. 자식의 첫 바인딩이 그 바인딩 위에서 돈다 (따로 고를 것 없음).
- 값 배율은 구간 인스펙터의 `scale_loc`, `scale_rot`, `scale_scale`, `prop_scales` (마스터 Sub 에도 있음).

## 10.2 애니메이션 굽기 (2026-12-21, RUNTIME 3.8)

- 바인딩 행 메뉴 > Bake Animation: 바인딩 노드와 그 아래의 AnimationPlayer 들이 가진 애니메이션 (RESET 빼고) 이 나온다.
  플레이어가 여럿이면 "플레이어: 애니메이션". 하나를 고르면 플레이헤드부터 굽는다.
- 같은 서브메뉴의 "Reduce Keys" 체크 (세션 동안 유지, 기본 켬). 끄면 매 프레임 키.
- 결과는 로그에 (트랙 수, 새 바인딩 수, 건너뛴 수). 건너뛴 이유는 출력 창에 하나씩.

## 11. Takes 와 컷 썸네일 (D6)

- **Takes**: 샷 구간 우클릭 > New Take (현재 테이크 파일 복제 후 전환), Switch Take (목록), Delete Take.
  구간 막대에 `t02` 배지. 데이터는 RUNTIME 5.
- **컷 썸네일** (구현됨, `thumbnails.gd`): Camera Cut 트랙은 맨 위의 단독 한 행(높이 `Rows.THUMB_H` = 64px)이다.
  Master 헤더 밑에 들어가지 않고, 서브 행 / 채널 / 구간 행(`row`)이 없다 (컷을 위아래로 끌어도 행이 바뀌지 않음).
  각 컷 막대는 UE 처럼 구간 시작부터 썸네일을 나란히 채우고, 각 썸네일은 그 칸 가운데 시각(프레임 단위)의 그림이다.
  줌하면 칸 시각이 바뀌어 새로 렌더하고, 그동안 같은 컷의 가장 가까운 프레임 그림을 대신 그린다.
  렌더: `SubViewport`(편집 씬과 같은 `World3D`)에서 미리보기를 그 시각으로 seek, 컷 카메라 값(`CineCameraCutTrack.camera_state`)
  을 카메라에 넣고 한 프레임 렌더(`frame_post_draw`) 후 이미지를 캐시하고 플레이헤드로 다시 seek. 씬도 그 시각 상태라
  캐릭터 포즈까지 맞지만, 렌더하는 동안 3D 뷰가 그 시각을 한 프레임씩 보여 준다 (깜빡임).
  갱신: 편집 / Undo / 씬 편집(히스토리 변경) 뒤 0.4초 조용하면 화면에 보이는 칸만 한 프레임에 하나씩 다시 렌더.
  재생 중, 드래그 중, Pilot 중에는 렌더하지 않는다. 컷 우클릭 "Refresh thumbnails" 로 즉시 갱신. 끄기: View >
  Cut Thumbnails (7단계, 프로젝트 메타데이터 `view`의 `thumbs`).
- Takes implemented (stage 7, `commands.gd`): New Take copies the current take's file to `<name>_tNN.tres` (the
  first free number, counting on from a `_tNN` name), adds it to `params.takes` and switches (one undo step; the
  file stays on undo); Switch Take / Delete Take (the last take stays, the file stays). The section label shows
  `tNN` when the shot has more than one take. A take must have its own file (not embedded).

## 12. 검증 패널과 영상 렌더 (D6)

**검증 패널** (`validate_panel.gd`): 시퀀스를 열 때와 저장 전에 검사하고 목록으로 보여 준다. 항목 클릭 = 해당 트랙 /
키로 이동.

| 검사 | 수준 |
|---|---|
| possess 바인딩이 현재 씬에서 해석되지 않음 (`required`인데 lookup 도 대역도 없음) | 오류 |
| 카메라 컷 구간이 가리키는 바인딩이 없음 / 컷 트랙에 빈 구간 | 오류 |
| 서브시퀀스 순환 참조, 없는 파일 | 오류 |
| 시퀀스 길이 밖의 키 / 구간 | 경고 |
| 알 수 없는 트랙 종류 (스크립트 없음) | 경고 |
| 등록되지 않은 이징 프리셋 이름 | 오류 |
| 게이트가 있는데 그 이름을 여는 주체가 표시되지 않음 (`hold_until_done` 구간도 없음) | 정보 |
| 바인딩된 컴포넌트(RUNTIME 6.5)가 `@tool`이 아님, `_cine_capture` / `_cine_restore`가 없음 | 경고 |
| 바인딩된 노드의 자손에 바인딩되지 않은 컴포넌트가 있음 | 정보 |
| 트랙별 `validate()` 결과 (예: 오래된 nav 베이크, 없는 포즈 이름, 없는 대사 id) | 트랙이 정함 |

headless 실행도 지원한다: `-s res://addons/cine_sequencer/editor/validate_cli.gd -- <dir>` (모든 시퀀스 검사, 오류
있으면 종료 코드 1). 프로젝트의 다른 검사 도구(`nav_check` 등)와 같은 방식.

Implemented (stage 8): the checks are `validator.gd` (pure, shared by both). In the editor a toolbar "Check" button
(not a separate panel) shows an error / warning / ok icon and the counts; it is recomputed when a sequence opens and
a second after an edit, and a click lists the messages (picking one selects its section / marker / track, moves the
playhead and frames the section). Saving warns when a sequence has errors (it still saves). Bindings resolve through
the preview in the editor; the CLI checks a sequence with a `preview_scene` against that scene's nodes (path, unique
name, group, children under their parent), others without the scene check. Checks done: required possess binding
not found (error) / lookup not found (warning), spawnable with nothing to spawn, unregistered track type, section or
marker outside the sequence, unregistered ease names (section ease, cut blend curves, ease keys), Sub / Shot without
a sequence or with a cycle, every track's `validate()` (camera cut camera missing, rigs, noise, shake), a gate no
section holds (info).

**영상 렌더** (`render_movie.gd`): Godot Movie Maker(`--write-movie <file> --fixed-fps <n>`)로 게임을 띄워 시퀀스를
재생하고 파일로 쓴다. 플러그인은 실행 인자만 만든다: 프로젝트 설정 `cine_sequencer/render_args_template`
(예: `--map={map} --cine={seq}`)을 프로젝트가 정의하고, 대화상자에서 해상도 / fps / 범위 / 출력 경로를 고른다.
게임 쪽이 그 인자를 받아 시퀀스를 재생하는 것은 프로젝트 몫.

Implemented (stage 8, `render_movie.gd`): View > Render Movie... (output file .avi or .png, FPS, width / height,
whole sequence or playback range) runs `OS.get_executable_path()` with `--path <project> --write-movie <file>
--fixed-fps <n> [--resolution WxH]` and then the project setting `cine_sequencer/render_args_template`, its
placeholders `{seq}`, `{name}`, `{scene}` (preview scene, else the edited scene), `{start}`, `{end}`, `{fps}`
replaced. The game must play that sequence and quit (Movie Maker writes the file on exit). The demo project sets
`res://demo/world/demo_world.tscn -- --cutscene={name} --auto=45 --quit`. A headless run cannot render (no frames):
the real render is a GUI check.

## 13. Shortcuts (UE5 Sequencer defaults, decision D13)

The table is `editor/shortcuts.gd` (`action_of(event)` -> action name, run by `panel.gd` `handle_key()`).
Ctrl stands for Ctrl or Cmd.

| Key | Action |
|---|---|
| Space | Play / pause |
| Left / Right | One frame back / forward |
| Shift + Left / Right | 10 frames back / forward |
| Ctrl + Left / Right | Nudge the selection one frame (the keys; without keys the sections; without both the markers) |
| Up / Ctrl + Up | To the start / the end (of the playback range). Page Up / Page Down do the same until shots exist (stage 7: previous / next shot) |
| , / . | Previous / next key, section bound or marker |
| Ctrl + / | Split the sections at the playhead (5.1) |
| Ctrl + , / . | Trim the start / end of the sections at the playhead (5.1) |
| Ctrl + Shift + , / . | Previous / next marker |
| [ / ] | Playback range start / end at the playhead |
| I / O | Selection range start / end at the playhead (5) |
| Home | Fit the playback range in the view (the whole sequence without one) |
| F / A | Frame the selection / the whole sequence |
| - / = | Zoom out / in around the playhead |
| V / Shift + V | Expand or collapse the selected row / with everything under it |
| F2 | Rename the selected row |
| Enter | Key the selected track |
| S | Key the transform (location + rotation + scale) |
| Shift + W / E / R | Key location / rotation / scale only |
| M | Add a marker |
| Ctrl + X / C / V | Cut / copy keys / paste at the playhead |
| Ctrl + D | Duplicate the selected keys one frame later |
| Delete | Delete the selection (without one: the selected track / binding) |
| 1 / 2 / 3 | Cubic with auto / user / break tangents (user and break keep the current slopes) |
| 4 / 5 / 6 | Linear / constant / ease preset |
| Ctrl + T / Ctrl + Shift + T | Focus the time field (outliner top bar) / switch frames and seconds |
| Ctrl + F | Focus the row filter |
| Shift + C | Viewport lock on / off |
| Shift + P | Pilot on / off |

Only while the panel has focus (no clash with the editor's global shortcuts). Changed on 2026-12-19 (UX review
stage U1) to follow UE: 1 to 4 were cubic / linear / constant / ease, Home / End expanded / collapsed rows.
Differences from UE kept on purpose: Ctrl + D copies one frame later (a copy on the same frame would not show),
A frames all (not a UE key), End is unused (UE: fit the range to the shots).

Added in stage 8: Ctrl + / splits, Ctrl + , / Ctrl + . trim the start / end to the playhead (5.1).
Rebinding (stage 8): every action is an editor shortcut `cine_sequencer/<action>` (Editor Settings > Shortcuts, its
label from `Shortcuts.ACTIONS`), registered with `EditorSettings.add_shortcut` when the editor has it (checked with
`has_method`: it is in 4.7; on a version without it the table above stays fixed). A rebound action answers to its
new keys only; the rest keep the table (`Shortcuts.action_with`). Still only while the panel has focus.
