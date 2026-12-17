# TODO_SEQ: 컷씬 시퀀서 플러그인 (UE5 레벨 시퀀스 방식)

UE5 레벨 시퀀스 에디터와 같은 방식으로 컷씬을 만드는 Godot 에디터 플러그인을 만들고, 지금 코드로 짜인 컷씬을 이
플러그인으로 옮기는 작업 계획입니다. 다른 세션의 Claude Code가 이 문서만 보고 이어서 작업할 수 있게 썼습니다.
단계가 끝나면 체크박스를 채우고, 맨 아래 "진행 기록"에 한 줄 남깁니다.

작성일: 2026-12-17

---

## 0. 확정된 방향 (사용자 결정)

1. **범용 플러그인**으로 만든다. 플러그인 자체는 이 프로젝트 코드를 전혀 모른다. 프로젝트 전용 기능(포즈, 레터박스,
   대사 등)은 플러그인의 확장 API로 프로젝트 쪽에서 등록한다.
2. **기존 코드 컷씬을 전부 이 플러그인으로 옮긴다.** 목적은 사용자(UE5 시퀀서 경험이 있는 콘텐츠 기획자)가 에디터에서
   타이밍, 카메라, 커브를 직접 미세 조정할 수 있게 하는 것이다.
3. **카메라 미리보기는 에디터 3D 뷰포트 자체를 컷 카메라에 고정**한다 (UE의 카메라 락 / Pilot 방식). 별도 미리보기
   창은 대체안일 뿐이다.

## 1. 작업 규칙 (다른 세션용)

- 시작 전에 루트 `CLAUDE.md`, `addons/README.md`, 이 문서를 읽는다. 옮길 컷씬은 해당 파일 상단 주석을 먼저 읽는다.
- 코드, 주석, README는 영어 (저장소 규칙). 이 문서와 `docs/CHECKLIST.md`만 한국어.
- 글에 em dash(`—`)를 쓰지 않는다.
- 파일을 추가 / 수정하면 그 폴더의 `README.md`와, 구조가 바뀌면 루트 `CLAUDE.md` 기능 표를 갱신한다.
- 스크립트 문법 검사: `Godot_v4.7-stable_win64_console.exe --headless --path . --check-only -s res://<file>.gd`
  (`class_name` 추가 후에는 `--headless --path . --import` 한 번). 엔진 경로는 메모리 / CLAUDE.md 참고.
- 커밋은 사용자가 요청할 때만.
- 단계마다 "완료 기준"을 실제로 확인하고 체크한다. 확인 못 한 것은 체크하지 않고 이유를 진행 기록에 적는다.

---

## 2. UE5 개념과 Godot 대응

| UE5 | 이 플러그인 | 비고 |
|---|---|---|
| Level Sequence 에셋 | `CineSequence` (Resource, `.tres`) | 길이, 표시 fps, 바인딩, 마스터 트랙(카메라 컷, 서브시퀀스, 이벤트) |
| Level Sequence Actor | `CinePlayer` (Node) | 씬에 두고 시퀀스 지정. `play()`, `pause()`, `stop()`, `seek(t)`, `skip()`, `play_rate`, 시그널 `finished`, `event(name, args)` |
| Possessable | `CineBinding` kind `possess` | 씬에 이미 있는 노드. NodePath, 고유 이름(`%Name`), 그룹, 런타임 오버라이드로 찾는다 |
| Spawnable | `CineBinding` kind `spawn` | 바인딩 안에 PackedScene 템플릿. 재생 중에만 인스턴스, Spawn 트랙으로 켜고 끔, 끝나면 해제 |
| Binding Override | `CinePlayer.bind(id, node)` | 재생 직전에 코드가 실제 노드를 끼운다 (예: 현재 리더, 구출자) |
| Transform Origin | `CinePlayer.origin` (Transform3D 또는 Node3D) | 시퀀스 전체를 이 기준점 기준으로 재생. 전투 안 컷씬처럼 위치가 매번 다를 때 필수 |
| Completion Mode | 트랙별 `keep` / `restore` | restore: 재생 전 값을 저장했다가 끝나면 되돌림 |
| Camera Cut Track | `CineCameraCutTrack` | 구간마다 카메라 바인딩, 블렌드 인 시간 + 이징 |
| Camera Shake | `CineShakeTrack` + `CineShakePattern` (Resource) | 축별 진폭 / 주파수 / 노이즈, 블렌드 인 / 아웃. 컷 결과 위에 더한다 |
| Subsequence / Shot Track | `CineSubTrack` | 다른 `CineSequence` 참조, 오프셋, 재생 속도, 루프. 재귀 평가 |
| Event Track | `CineEventTrack` | Trigger(시점 통과 시 1회), Repeater(구간 동안 매 프레임) |
| Curve Editor | 에디터 커브 패널 | Constant / Linear / Cubic(Auto, User, Break), 가중 탄젠트 |

---

## 3. 아키텍처

### 3.1 폴더 구조

```
addons/cine_sequencer/
  plugin.cfg, plugin.gd          EditorPlugin 진입점 (에디터 전용)
  README.md
  runtime/                       게임에도 들어가는 부분 (export 포함)
    cine_sequence.gd             CineSequence
    cine_binding.gd              CineBinding
    cine_track.gd                CineTrack (기반), 트랙 레지스트리
    cine_section.gd              CineSection (start, end, row, ease in/out)
    cine_channel.gd              CineChannel (키 배열 + 보간)
    tracks/                      기본 트랙들 (property, transform, event, audio, spawn, visibility,
                                 anim_player, camera_cut, shake, sub)
    cine_evaluator.gd            순수 평가기 (시간 -> 상태)
    cine_player.gd               CinePlayer
    cine_camera.gd               CineCamera (Camera3D 기반 컷 카메라: fov, DOF)
    cine_shake_pattern.gd        CineShakePattern
  editor/                        에디터 전용 (export 제외)
    panel.tscn / panel.gd        하단 패널: 툴바, 아웃라이너, 타임라인
    outliner.gd                  바인딩 > 트랙 트리
    timeline_view.gd             룰러, 재생 헤드, 키 레인, 구간 막대
    curve_editor.gd              커브 패널
    inspector_keys.gd            EditorInspectorPlugin: 속성 옆 키 버튼
    preview_state.gd             미리보기 전 값 저장 / 복구
    viewport_lock.gd             에디터 3D 뷰를 컷 카메라에 고정
src/cutscene/                    프로젝트 전용 (README.md 필수)
  tracks/                        pose, gait, look, path, letterbox, fade, talk ...
  register.gd                    프로젝트 트랙을 레지스트리에 등록 (오토로드 또는 main에서 1회)
assets/cutscenes/                시퀀스 에셋 (.tres) + 스포너블 템플릿 씬
```

클래스 이름 접두사는 `Cine` (프로젝트 클래스와 충돌 방지).

### 3.2 export 필터 (중요)

지금 `export_presets.cfg` 두 프리셋 모두 `exclude_filter="tools/*, build/*, addons/*"` 라서 **addons 전체가 빌드에서
빠진다.** 런타임이 addons 안에 있으면 릴리스 빌드에서 컷씬이 안 돈다. 1단계에서
`exclude_filter="tools/*, build/*, addons/scene_start/*, addons/cine_sequencer/editor/*, addons/cine_sequencer/plugin.gd"`
처럼 바꾸고 `build_release.bat`로 실제 확인한다. `addons/README.md`의 "excluded from export" 문구도 고친다.

### 3.3 데이터 모델

- 시간 단위: 초(float). 시퀀스마다 표시 fps(기본 30)가 있고 에디터는 프레임 단위로 스냅한다.
- `CineSequence`: `length`, `fps`, `bindings: Array[CineBinding]`, `master_tracks: Array[CineTrack]`
  (카메라 컷, 서브시퀀스, 마스터 이벤트, 페이드 등), `markers`, `play_range`.
- `CineBinding`: `id` (생성 시 고정되는 고유 문자열, 이름이 바뀌어도 유지), `name`, `kind` (possess / spawn),
  `path` / `lookup`, `template: PackedScene`, `tracks: Array[CineTrack]`, `children` (하위 노드 바인딩, 예:
  캐릭터의 무기).
- `CineTrack`: `sections: Array[CineSection]`, `muted`, `completion` (keep / restore). 트랙 종류마다 서브클래스.
- `CineSection`: `start`, `end`, `row`, `ease_in`, `ease_out` (구간끼리 겹치면 가중 블렌드), 트랙 종류별 데이터.
- `CineChannel`: 키 = (시간, 값, 보간 모드, 입력 / 출력 탄젠트, 가중치). Vector3, Color, Transform은 성분별 채널로
  나눠 커브 에디터에서 따로 다룬다.
- 리소스 저장은 텍스트 `.tres` (diff 가능하게). 키는 Packed 배열로 둔다.

### 3.4 평가 원칙 (가장 중요)

- **평가는 시간의 순수 함수**다. 어느 시점으로 seek해도 처음부터 재생한 것과 같은 화면이 나와야 한다. 스크럽,
  스킵, 서브시퀀스 모두 여기에 기댄다.
- 예외는 Event 트랙뿐이다. 재생 중 이전 시간에서 현재 시간 사이를 지나간 키만 발동한다. seek / 스크럽에서는
  발동하지 않는 것이 기본 (트랙 옵션으로 "스크럽에서도 발동" 가능).
- 프레임 순서: 시간 계산(서브시퀀스 시간 변환 누적) -> Spawn 상태 -> 속성 / Transform -> 프로젝트 트랙 ->
  카메라 컷 + 블렌드 -> 쉐이크 더하기 -> 이벤트.
- 같은 코드가 에디터 미리보기와 게임 런타임에서 돈다. 에디터 전용 분기는 `Engine.is_editor_hint()` 한 곳에서만.
- 재생 시계는 `CinePlayer.time_source`로 바꿀 수 있게 한다 (기본: 프로세스 delta). 이 프로젝트는 `GameClock`
  (슬로우 모션, 일시정지)을 연결한다.

### 3.5 카메라

- 컷 카메라는 `CineCamera` 바인딩(보통 스포너블). 위치, 회전, fov, 초점 거리 / DOF를 키로 가진다.
- 재생 중 화면에 나가는 카메라는 하나: `CinePlayer.output_camera` (기본은 플레이어가 만드는 Camera3D, 이 프로젝트는
  메인 카메라를 넘긴다). 매 프레임 현재 컷 카메라의 값을 여기에 쓴다. 블렌드 구간에서는 이전 컷과 다음 컷을 섞는다
  (위치 lerp, 회전 slerp, fov lerp, 이징 커브).
- **게임플레이로 블렌드 아웃**: 마지막 컷 구간에 `blend_out` 시간을 주면, 끝날 때 게임 카메라(콜백으로 받은
  Transform / fov)로 섞으면서 넘긴다. 반대로 시작할 때 게임 카메라에서 블렌드 인도 가능.
- 쉐이크는 컷 결과에 더하는 오프셋(위치, 회전, fov). 패턴은 리소스로 재사용. 이 프로젝트의 "핸드헬드" 느낌
  (Opening의 `_lens`의 beat 흔들림)도 쉐이크 패턴으로 옮긴다.

### 3.6 에디터 뷰포트 카메라 고정 (결정 3)

Godot는 이 기능을 공개 API로 제공하지 않는다. 0단계 스파이크에서 아래 후보를 순서대로 시험하고, 되는 방법을
`addons/cine_sequencer/README.md`에 기록한다.

- A. `EditorInterface.get_editor_viewport_3d(i)`의 viewport RID에 `RenderingServer.viewport_attach_camera`로 컷
  카메라 RID를 매 프레임 붙인다. 에디터가 자기 카메라로 되돌리는지 확인.
- B. 에디터 카메라(`get_editor_viewport_3d(i).get_camera_3d()`)의 transform / fov를 매 프레임 덮어쓴다. 에디터
  내비게이션이 다음 프레임에 덮어쓰는지 확인 (`_process` 순서, `_forward_3d_gui_input`으로 입력 가로채기 포함).
- C. Camera3D를 선택했을 때 나오는 뷰포트 "Preview" 체크박스를 에디터 UI 트리에서 찾아 켠다 (취약, 최후 수단).
- 실패 시 대체안: 시퀀서 패널 안 SubViewport (같은 `world_3d` 공유) 미리보기.

추가로 갖출 것: 락 토글 버튼(카메라 컷 트랙 옆 아이콘), 락 상태에서 마우스로 뷰를 움직이면 그 카메라가 따라
움직이는 Pilot 모드(오토키와 합쳐 키 생성), 레터박스 비율 가이드 오버레이.

### 3.7 에디터 UI

- `EditorPlugin.add_control_to_bottom_panel`로 하단 패널. `_handles(Resource)`로 `CineSequence` 또는 `CinePlayer`를
  선택하면 열린다.
- 툴바: 재생 / 정지 / 처음 / 끝 / 프레임 이동, 현재 시간, fps, 스냅, 오토키, 뷰포트 락, 재생 범위.
- 아웃라이너: 바인딩 추가(선택한 노드를 Possessable로, 씬 파일을 Spawnable로), 트랙 추가 메뉴(레지스트리 기반이라
  프로젝트 트랙도 자동으로 뜸), 이름 변경, 뮤트, 서브시퀀스 더블클릭으로 들어가기 + 상단 브레드크럼.
- 타임라인: 키 선택 / 박스 선택 / 드래그 / 복사 붙여넣기 / 삭제, 구간 막대 이동과 길이 조절, 줌 / 팬, 마커.
- 인스펙터 키 버튼: 바인딩된 노드를 선택하면 속성 옆에 키 아이콘. 누르면 그 속성 트랙이 없으면 만들고 현재 시간에
  키를 넣는다. 오토키면 값 변경 시 자동.
- Undo / Redo는 처음부터 전부 `EditorUndoRedoManager`로 (나중에 붙이기 매우 어렵다).
- 저장: 시퀀스는 외부 `.tres`라서 `EditorPlugin._save_external_data()`에서 `ResourceSaver.save`.
- **미리보기 상태 복구**: 스크럽하면 씬 노드의 값이 바뀐다. 씬 저장 전(`_apply_changes` / `_save_external_data`)과
  패널을 닫을 때 원래 값으로 되돌리고, 저장 뒤 다시 적용한다. 이게 빠지면 씬 파일이 미리보기 값으로 오염된다.
- 스포너블 미리보기 노드는 `owner`를 두지 않고 별도 미리보기 루트 아래에 둬서 씬에 저장되지 않게 한다.

### 3.8 확장 API (범용성의 핵심)

- `CineRegistry.register_track(script, menu_name, binding_filter)`: 프로젝트가 트랙 종류를 추가한다.
- 트랙 스크립트가 구현할 것: `evaluate(section, local_t, target, ctx)`, `capture(target)` / `restore(target, state)`
  (restore 모드용), 에디터 그리기 힌트(키 레인 색, 구간 라벨), 키 값 편집용 인스펙터 속성.
- 플러그인은 `src/`를 절대 참조하지 않는다. 프로젝트 쪽 `src/cutscene/register.gd`가 등록을 담당한다.

---

## 4. 이 프로젝트 전용 트랙 (src/cutscene/tracks)

지금 캐릭터는 본 애니메이션이 아니라 `Humanoid`가 코드로 포즈를 블렌딩한다 (`src/render/humanoid.gd`:
`set_pose`, `pose_blend`, `pose_now`; 포즈 데이터는 `poses.gd` 등). `set_pose`는 현재 상태에서 시간 동안 섞는
**상태 기반**이라 시퀀서 원칙(시간의 순수 함수)과 맞지 않는다. 그래서 아래 트랙은 키 두 개 사이를 직접 계산해
`pose_now`로 넣는 방식으로 만든다.

| 트랙 | 키 / 구간 | 평가 |
|---|---|---|
| Pose | 키 = 포즈 이름 + 블렌드 커브 | 앞 키 포즈와 뒤 키 포즈를 블렌드 비율로 섞어 `pose_now` (포즈 사전 lerp 헬퍼 필요) |
| Gait | 구간 = 걷기 / 뛰기 종류, 속도 | 이동 거리로 보폭 위상을 계산 (Opening `_runner`, `Gait`의 걷기 사이클을 순수 함수로) |
| Path | 구간 = Path3D 바인딩 + 거리 커브 | 경로 위 위치 / 방향. nav 따라 걷기(`_walk`)는 에디터에서 경로를 베이크해 Path3D로 만든다 |
| Look | 키 = 대상 바인딩 또는 점 | `Humanoid.look_target` |
| Foot IK | 구간 on / off | 바닥 위 발 맞추기 |
| Weapon | 키 = 무기 표시 / 손 | `attach_weapons`, 지팡이 손 같은 것 (Opening `_cane_hand`) |
| Letterbox | 키 = 0..1 | `Letterbox.slide` 대신 값 직접 설정 |
| Fade | 키 = 검정 / 흰색 알파 | 화면 페이드 (오피스 문 빛, 블랙아웃) |
| Talk | 구간 = `talk.csv` 대사 id | `TalkBox`에 표시. 선택지는 시퀀스에서 하지 않는다 (아래 5.2) |
| Focus | 키 = near / far / 양 | DOF (Opening `_focus`) |
| Map Variant | 키 = 부서짐 상태 | `FieldMap.set_broken` |
| VFX | 이벤트 = 이펙트 프리팹 + 위치 | `Effects` 호출 (스플래시, 바닥 부서짐 등) |

이 트랙들이 **에디터에서도 돌아야** 스크럽 미리보기가 된다. `Humanoid`와 캐릭터 씬이 `@tool`로 동작하는지,
오토로드(`GameClock` 등)에 기대는 부분이 있는지 0단계에서 확인한다. 안 되면 에디터 미리보기 전용 경량 경로를 둔다.

---

## 5. 기존 컷씬 이전

### 5.1 대상 목록 (쉬운 순서, 위에서부터 옮긴다)

| 순서 | 컷씬 | 위치 | 특이점 |
|---|---|---|---|
| 1 | CD 플레이어 강제 획득 | `src/field/riverside.gd` `_force_pickup` | 짧음, 걷기 + 카메라 글라이드. 첫 이전 대상으로 적합 |
| 2 | 웨이크 (드론 하강, 차 지붕에서 일어나기) | `src/field/prologue.gd` `_wake` | 끊김 없는 카메라 한 개, 포즈 연속 |
| 3 | 오피스 깨어남 / 카메라 회전 / 문 | `src/field/office.gd` `prologue`, `_orbit`, `_flashback`, `_door_open`, `_door_walk` | 대화 선택지 사이사이 구간. 플래시백 프레임은 런타임 캡처라 이벤트로 남김 |
| 4 | 귀환 이벤트 | `src/field/home_story.gd` `_play` | 인물 4명, 대사 다수 |
| 5 | 강변 대화 | `src/field/riverside.gd` `_talk` | 전투 후, 위치가 전투 결과에 따라 다름 (origin + 바인딩 오버라이드) |
| 6 | 오프닝 | `src/field/opening.gd` | 샷 리스트, 핸드헬드, 달리기 3인 + 무리 8. Gait / Shake 트랙 필요 |
| 7 | 보스 등장 / 스토리 일격 / 추락 | `src/battle/boss_story.gd` `_boss_entrance`, `story_strike`, `_story_fall` | 전투 안. 파티 위치가 매번 다름, 구출자가 트램프 또는 체인쏘 메이드 |

전투 공격 연출(`_ex_shoulder` 등)과 튜토리얼 팁, 강변 전투 합류(`river_story.gd`)는 전투 규칙과 얽혀 있어서 이번
범위에서 뺀다. 필요해지면 나중에 따로 정한다.

### 5.2 이전 방식

- 컷씬 코드는 "준비(바인딩 오버라이드, origin 지정) -> `await player.play(seq)` -> 정리" 만 남기는 얇은 껍데기가 된다.
  기존 Task 흐름에 맞게 `CinePlayer.play()`가 Task(또는 시그널)를 돌려주게 한다.
- 대화 선택지처럼 분기가 있는 곳은 코드가 분기하고, 각 갈래를 별도 시퀀스(또는 하나의 시퀀스 안 마커 구간)로
  재생한다.
- 위치가 매번 다른 컷씬은 `origin`(예: 전투 기준점, 리더 위치)과 바인딩 오버라이드로 해결한다. 시퀀스는 기준점
  기준 상대 좌표로 저작한다.
- 런타임에서만 알 수 있는 값(플래시백 캡처 프레임, 저장 플래그, 세이브)은 Event 트랙에서 코드 함수를 부른다.
- 스킵: `player.skip()` = 끝 시점으로 seek(이벤트는 "스킵 시 필수" 표시된 것만 발동) + 블렌드 아웃 생략.
  Opening의 Space 1초 홀드 스킵을 이걸로 바꾼다.
- 기존 코드의 숫자(시간 ms, 위치, 이징)를 그대로 키로 옮겨서 **처음엔 똑같이** 재생되게 만든 뒤, 미세 조정은
  사용자가 한다. 옮길 때 조정하지 않는다.

### 5.3 컷씬 한 개 이전의 완료 기준

- [ ] 옮기기 전후 `--shots`로 같은 시각들의 스크린샷을 찍어 비교 (예: `--map=tutorial --story=wake --shots=... --shot-times=...`).
      카메라 위치와 포즈가 눈으로 같아 보일 것.
- [ ] 스킵, 세이브 / 로드(그 단계 다시 시작), 스토리 플래그가 그대로 동작.
- [ ] 에디터에서 시퀀스를 열어 스크럽하면 같은 장면이 뷰포트(카메라 락)에 보임.
- [ ] 쓰지 않게 된 옛 코드 삭제, 해당 폴더 README 갱신, `docs/CHECKLIST.md`에 사용자가 직접 볼 항목 추가.

---

## 6. 단계별 로드맵

각 단계는 앞 단계 완료 후 진행. 0단계 결과에 따라 뒤 단계 설계를 고칠 수 있다 (고친 내용은 이 문서에 반영).

### 0단계: 스파이크 (막히는 API 확인)
- [ ] 하단 패널 플러그인 뼈대, `CineSequence` 선택 시 열림
- [ ] 뷰포트 카메라 락 후보 A / B / C 시험, 채택 방식 기록 (3.6)
- [ ] `@tool` 미리보기에서 씬 노드 값을 바꾸고, 씬 저장 전에 복구 / 저장 후 재적용 되는지
- [ ] 스포너블을 에디터에 띄웠을 때 씬에 저장되지 않는지
- [ ] `Humanoid` + 캐릭터 씬이 에디터(`@tool`)에서 포즈를 바꿀 수 있는지, 안 되면 원인과 대안
- [ ] export 필터 수정 후 릴리스 빌드에 런타임이 들어가는지
- 완료 기준: 위 항목마다 "됨 / 안 됨 + 대안"이 진행 기록에 있음

### 1단계: 런타임 코어 (UI 없음)
- [ ] 데이터 모델 (3.3), 레지스트리 (3.8)
- [ ] 평가기: Property, Transform, Event, Spawn, Visibility, Audio, AnimationPlayer 트랙
- [ ] `CinePlayer`: play / pause / stop / seek / skip / play_rate / origin / bind / time_source, Task 반환
- [ ] keep / restore 완료 모드
- [ ] 단위 시험 스크립트 (`tools/` 아래 headless): 임의 시각 seek 결과 == 처음부터 재생 결과
- 완료 기준: 인스펙터로 직접 만든 `.tres` 시퀀스가 게임에서 재생되고, 릴리스 빌드에서도 재생됨

### 2단계: 타임라인 UI
- [ ] 아웃라이너, 룰러, 재생 헤드, 키 레인, 구간 막대
- [ ] 스크럽 미리보기 + 상태 복구
- [ ] 키 추가(인스펙터 키 버튼, 오토키), 선택 / 이동 / 삭제 / 복사, 스냅
- [ ] Undo / Redo 전부, `_save_external_data` 저장
- 완료 기준: 인스펙터를 열지 않고 키 편집이 끝남, Ctrl+Z가 모든 편집에 동작

### 3단계: 카메라
- [ ] `CineCamera`, Camera Cut 트랙, 컷 간 블렌드, 게임플레이 블렌드 인 / 아웃
- [ ] 뷰포트 카메라 락, Pilot 모드, 레터박스 가이드
- [ ] Shake 트랙 + 패턴 리소스
- 완료 기준: 카메라 락 상태로 스크럽하며 컷 전환 / 블렌드 / 쉐이크를 맞출 수 있음

### 4단계: 커브 에디터
- [ ] 채널 표시, 다중 채널 동시 보기, 탄젠트 핸들, Auto / User / Break / 가중 탄젠트, Constant / Linear 키
- [ ] 정규화 보기, 프레이밍(F)
- 완료 기준: 속도 변화(가감속)를 그래프로 조절해 결과가 미리보기에 바로 반영

### 5단계: 서브시퀀스
- [ ] Sub 트랙: 오프셋, 재생 속도, 루프, 시간 변환 재귀
- [ ] 하위 시퀀스 바인딩 오버라이드, 브레드크럼으로 들어가 편집
- [ ] Shot 트랙 (서브시퀀스 + 카메라 컷 묶음)
- 완료 기준: 시퀀스 안의 시퀀스를 부모 타임라인에서 스크럽해도 정확히 재생

### 6단계: 프로젝트 트랙 + 컷씬 이전
- [ ] `src/cutscene/` 생성, README, 레지스트리 등록
- [ ] 4장의 트랙들 (Pose, Gait, Path, Look, Letterbox, Fade, Talk, Focus, Map Variant, VFX, Weapon, Foot IK)
- [ ] `GameClock` 연결, 메인 카메라를 output_camera로
- [ ] 5.1 순서대로 이전, 각각 5.3 완료 기준
- 완료 기준: 5.1 표 전부 이전, 옛 컷씬 코드 제거

### 7단계: 다듬기
- [ ] 구간 이징(겹친 구간 가중 블렌드), 마커, 루프 범위, 단축키(UE와 비슷하게: 스페이스 재생, 화살표 프레임 이동, Enter 키 추가 등)
- [ ] 트랙 / 바인딩 복사, 시퀀스 복제
- [ ] 사용 설명서 (`addons/cine_sequencer/README.md`에 영어, 사용자용 한국어 요약은 이 문서 끝에)

---

## 7. 위험 요소

- **뷰포트 카메라 락**: 공개 API가 없어 엔진 버전이 바뀌면 깨질 수 있다. 채택한 방식을 한 파일(`viewport_lock.gd`)에
  가두고, 실패하면 SubViewport 대체안으로 자동 전환.
- **상태 기반 코드**: 지금 컷씬은 `Task`와 `set_pose`처럼 "현재 상태에서 시간 동안" 바뀌는 코드가 많다. 이걸
  시간의 순수 함수로 바꾸는 것이 이전 작업의 대부분이다. 특히 Opening의 달리기와 nav 걷기.
- **에디터에서 게임 코드 실행**: `@tool`이 아닌 스크립트는 에디터에서 안 돈다. 캐릭터 / Humanoid를 `@tool`로 만들면
  게임 쪽 코드가 에디터에서 실행되며 오류가 날 수 있다. 에디터 분기를 최소한으로.
- **작업량**: 에디터 UI가 전체의 60~70%. 1단계 런타임이 실제 컷씬 하나를 버티기 전에는 UI를 크게 만들지 않는다.
- **성능**: 평가 비용은 작지만 매 프레임 바인딩 찾기는 피한다 (재생 시작 시 1회 해석, 캐시).

## 8. 열린 질문 (진행 중 사용자에게 확인)

- 시퀀스 에셋 위치를 `assets/cutscenes/`로 할지.
- 단축키를 UE와 얼마나 맞출지.
- 오디오(배경음 / 효과음 버스가 아직 자리만 있음)를 시퀀서에서 어디까지 다룰지.

---

## 진행 기록

(날짜, 단계, 한 일, 확인 결과 / 막힌 것. 최신이 아래.)

- 2026-12-17: 계획 문서 작성. 결정 3가지 확정 (범용 플러그인, 기존 컷씬 전부 이전, 에디터 뷰포트 카메라 락).
