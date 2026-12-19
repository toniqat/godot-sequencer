# ROADMAP: 단계별 할 일

수직 슬라이스 순서입니다 (결정 D7): 런타임 코어 -> 도구 -> UI 없이 데모 컷씬 -> 타임라인 UI -> 카메라 -> 커브 ->
서브시퀀스 -> 다듬기.

- 각 단계는 앞 단계의 완료 기준을 채운 뒤 진행한다.
- 괄호 안은 설계 문서의 절 (RUNTIME = `DESIGN_RUNTIME.md`, CAMERA, EDITOR, TOOLS).
- 단계가 끝나면 `README.md` 진행 기록에 남기고 이 문서에서 그 단계를 지운다 (끝난 항목은 두지 않는다). 확인 못 한
  항목은 지우지 않고 이유를 진행 기록에 적는다.
- "시험 프로젝트"는 이 저장소 루트의 Godot 프로젝트(`project.godot`), "데모"는 그 안의 `demo/` 폴더다. 데모는
  플러그인을 쓰는 게임 프로젝트의 역할을 한다: 플러그인은 `demo/`를 참조하지 않고, `demo/`가 확장 API 로 등록한다.

## 0, 4 ~ 8단계 남은 항목: 사용자 GUI 확인

0 ~ 8단계는 끝났고 완료 항목은 이 문서에서 지웠다 (무엇을 했고 무엇을 확인했는지는 `README.md` 진행 기록).
아래는 사람이 에디터 화면에서 마우스로 봐야 하는 항목이다. 코드는 준비되어 있고 headless 에디터에서 확인할 수 있는
것은 확인했다. 절차는 `addons/cine_sequencer/README.md`의 "Editor checks" (Stage 0, Stage 4).

0단계 (결과에 따라 5단계 설계 EDITOR 9 를 고친다):

- [ ] 하단 패널 열림: `CineSequence` 리소스 / `CinePlayer` 노드 선택 시 (EDITOR 2)
- [ ] 뷰포트 Pilot: 에디터 카메라 transform 을 노드에 매 프레임 쓰기 (EDITOR 9.1)
- [ ] 뷰포트 Lock 후보 A / B / C / D 시험, 채택 방식 기록 (EDITOR 9.2). 락 중 기즈모 / 피킹 동작 확인
- [ ] 스포너블 / 대역을 선택해 기즈모로 움직일 수 있는지 (EDITOR 8). Ctrl+Z 가 고르는 히스토리 (EDITOR 7)

4단계:

- [ ] 아웃라이너 / 타임라인 행 정렬, 그리기, 줌 / 팬 감각 (EDITOR 4, 5)
- [ ] 마우스 편집: 키 드래그, 박스 선택, Alt 복사, 구간 이동 / 자르기 / ease, 마커 드래그. 각각 Ctrl+Z 한 번,
      패널 포커스에서 Ctrl+Z (EDITOR 5, 7)
- [ ] 인스펙터 키 버튼, Enter, 오토키(기즈모 이동) (EDITOR 6)
- [ ] 키 / 구간 / 마커 인스펙터 편집이 타임라인과 미리보기에 바로 반영 (EDITOR 6)
- [ ] Ctrl+S 후 `git diff`에 미리보기 값 없음, 편집한 duet 가 실행에 반영 (EDITOR 8)

U1 (UX review, UE mouse and keys; implemented 2026-12-19, see the progress log):

- [ ] Wheel scrolls rows the same over both halves, Ctrl + wheel zoom and Shift + wheel pan feel right (EDITOR 5)
- [ ] Right drag pans and opens no menu; a right click opens the menu; middle click keys the lane (EDITOR 5)
- [ ] A bounded section moves at once, a whole-sequence section box-selects until selected (EDITOR 5)
- [ ] The shortcut table with the timeline focused and with the outliner focused, also on a non US keyboard
      layout (`[` `]` `-` `=` `,` `.`) (EDITOR 13)
- [ ] Unit tests on Godot 4.5 (D10): not run for U1, no 4.5 build on the development PC

U2 (UX review, UE layout; implemented 2026-12-19, see the progress log):

- [ ] Transport footer, time field in the outliner top bar, range bar: layout at the default panel height and
      when the dock floats (EDITOR 3)
- [ ] Range slider: pan, zoom by its ends, click outside the thumb, double click; the fields (EDITOR 3)
- [ ] Ruler playback range handles: drag feel, snapping, one Ctrl+Z per drag (EDITOR 5)
- [ ] Snap menu and fps menu; the snap choices survive an editor restart (EDITOR 3)
- [ ] Godot 4.5: the floating window (`float_window.gd`) still lays out with the new footer; unit tests (D10)

U3 (UX review, readability and feedback; implemented 2026-12-19, see the progress log):

- [ ] The real light theme and a real 200 % editor scale (the probe faked both: a light `Editor` colour theme on
      the panel, `set_ui_scale(2)` on a 125 % editor): legibility, the transport's key icons (EDITOR 2)
- [ ] Hover lights and the drag tooltip on a real screen; the tooltip stays inside the view (EDITOR 5)
- [ ] Editor toasts for refusals on 4.5 and 4.7 (`get_editor_toaster`), not too many on repeated refusals (EDITOR 2)
- [ ] Key menu: Set Key Time... dialog (Enter, frames / seconds), Snap to Frame, Duplicate on group and item
      keys (EDITOR 5)

U4 (UX review, outliner depth; implemented 2026-12-19, see the progress log):

- [ ] Layer bar: grab the middle and both ends on a real screen (the ends sit under the summary keys), the
      move / scale feel, snapping, one Ctrl+Z per drag (EDITOR 5)
- [ ] Key bars: visible enough, not in the way of box selection (EDITOR 5)
- [ ] Value field: drag speed per channel kind, typing, the field width at the default outliner width and at
      200 % (EDITOR 4)
- [ ] Row filters: the drop-down, "Only the Scene Selection" following the scene selection (EDITOR 4)

U5 (UX review, editing additions; implemented 2026-12-19, see the progress log):

- [ ] Selection range: I / O, the band and its ruler bar visible next to the playback range handles, "Select
      keys in the selection range", "Loop the selection range" while playing (EDITOR 5)
- [ ] Ctrl + drag a section edge (scale) and Alt + drag its body (slip) on a real screen: on an animation clip
      the motion stretches / shifts, one Ctrl+Z per drag (EDITOR 5)
- [ ] Markers: the hover tooltip with a comment, the Color submenu, the toolbar Markers menu (EDITOR 3, 5)

5단계 (camera; implemented 2026-12-20, see the progress log. Lock uses B on the user's decision):

- [ ] Lock (B) while scrubbing: cut changes, blends (arc, lock_prev), rigs and noise show in the 3D view;
      View > Show Noise and Shakes; a click in the locked view selects nothing (EDITOR 9.2)
- [ ] Lock + Pilot flies the camera cut to now; with Auto Key the move keys it, one Ctrl+Z per drag (EDITOR 9.1)
- [ ] The preview window opens on the 2D / Script screen while locked and closes on 3D; View > Preview Window;
      it shows the scene's lighting (EDITOR 9.2)
- [ ] Guides on the locked view: frame ratios, thirds, centre, safe frames, at 100 % and 200 % (EDITOR 9.3)
- [ ] CineCamera gizmo: frustum, up triangle, focus plane; clicking the lines selects the camera (CAMERA 2)
- [ ] Simulate: the two shot of demo `camera.tres` lags when an actor is moved while playing (CAMERA 4.5)
- [ ] Rig tracks in the "+" menu of a camera binding only; their section fields in the inspector (Framing
      targets as an array of dictionaries) (CAMERA 4.5)
- [ ] Godot 4.5: unit tests (D10)

6단계 (curve editor; implemented 2026-12-20, see the progress log):

- [ ] Toolbar Curves: pick a Transform track / channel row, drag a key in time and value, a tangent handle
      (Alt breaks), box select, Ctrl + click adds a key; the preview follows the drag, one Ctrl+Z per drag
      (EDITOR 10)
- [ ] Ease keys draw their curve without handles; curve menu "Convert Ease to Bezier" keeps the shape and gives
      handles (RUNTIME 3.6)
- [ ] F / A framing, N normalized view, legend hide / lock, wheel / Ctrl / Shift wheel, right / middle pan
- [ ] Reduce Keys on a recording baked with "Bake to Keys" (Reference track row menu) (TOOLS 3.5)
- [ ] View > Ghost: open a `_ref/<name>.ref.tres`, see-through copies follow the playhead, the camera frustum,
      Lock to Reference Camera and back (TOOLS 3.4)

7단계 (subsequences, shots, takes; implemented 2026-12-20, see the progress log):

- [ ] Demo `camera.tres`: double click a shot, edit a rig key inside, the 3D view shows it at the root's time;
      the breadcrumb "camera > camera_shot_orbit", Back returns (EDITOR 2)
- [ ] Shot section menu: New Take (a `_t02.tres` file appears), Switch Take, Delete Take; the bar shows `t02`
      (EDITOR 11)
- [ ] "+" > Subsequence / Shot, then Set Sequence... (a cycle is refused with a toast)
- [ ] View > Cut Thumbnails off / on

8단계 (polish; implemented 2026-12-20, see the progress log):

- [ ] Split / trim at the playhead (Ctrl+/ , Ctrl+`,` / `.`), Ripple toggle, Insert Time / Delete the Selection
      Range's Time from the ruler menu, Scale Key Times..., Align: on a real screen, one Ctrl+Z each (EDITOR 5.1)
- [ ] Folders and colour labels: the folder row, collapse, the strip and lane tint in light and dark themes
      (EDITOR 4)
- [ ] Motion Trail: the path and key dots over the 3D view, dragging a dot moves the key, one Ctrl+Z (EDITOR 9.3)
- [ ] Check button count, its list, picking an entry selects it; the warning on save with errors (EDITOR 12)
- [ ] Render Movie on a real (non headless) run: the AVI plays the cutscene from start to end (EDITOR 12)
- [ ] Live link with the demo running from the editor: edits reload, scrubbing seeks, play / pause follow, the
      tooltip state, "Live: Start in the Game" (TOOLS 5)
- [ ] Editor Settings > Shortcuts > `cine_sequencer`: rebind one action, the panel follows (EDITOR 13)
- [ ] Audio track: a clip sounds while playing, silent on scrub, fades; Animation Player track scrubs the pose
      (RUNTIME 3.5)
- [ ] Duplicate / copy / paste tracks and bindings, Save a Copy of the Sequence (EDITOR 4)
- [ ] Godot 4.5: `EditorSettings.add_shortcut` and the stage 8 tests (D10)
- [ ] Manual: make a new cutscene from scratch following only `addons/cine_sequencer/README.md` "Quick start"
      and put it in the game (the stage 8 completion criterion)

완료 기준: 항목마다 "됨 / 안 됨 + 대안"이 진행 기록에 있고, 설계 문서의 해당 절이 결과로 갱신됨.

## 후보 기능 (로드맵 밖)

채택하면 위 단계로 옮기고 여기서 지운다.

| 기능 | 출처 | 메모 |
|---|---|---|
| 카메라 우선순위 기반 자동 전환 (게임플레이 중 가상 카메라) | Cinemachine Brain | 컷씬 밖 게임 카메라까지 맡기는 것. 범위가 크다 |
| 조건부 구간 / 트랙 (플래그에 따라 평가) | UE 5.5 Conditions | 지금은 코드가 분기하고 시퀀스를 나눈다 |
| Template Sequence (바인딩 하나짜리 재사용 시퀀스) | UE | 서브시퀀스 + 바인딩 맵으로 대체 가능 |
| 시퀀스 디렉터 (이벤트를 그래프로) | UE Sequence Director | 이벤트는 이름으로 코드에 넘긴다 |
| 온이온 스킨 (앞뒤 프레임 고스트) | 애니메이션 툴 | Motion Trail 로 일부 대체 |
| 자막 / 로컬라이즈 트랙 | Unity / UE | 대사는 프로젝트 트랙의 몫. 범용화는 수요가 생기면 |
| 걷기 사이클 / 경로 따라 걷기 트랙 | 게임별 구현 | 캐릭터 구조에 의존. 데모에 예제로만 |
| FBX / glTF 카메라 가져오기 | UE | |
| 커브 필터 (스무딩, 오일러 필터) | UE Curve Editor | 키 줄이기만 넣는다 |
