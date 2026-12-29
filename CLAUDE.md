# CLAUDE.md: godot-sequencer 작업 안내

UE5 레벨 시퀀서 / Unity Timeline 방식의 Godot 컷씬 시퀀서 플러그인. Godot 4.5 이상, 개발은 4.7, GDScript, MIT, 공개
저장소. 이 문서는 어디를 읽고 어디를 고칠지 찾는 지도다. 상세 내용은 각 폴더의 문서에 있고 여기에 옮겨 적지 않는다.

## 작업 순서

1. 아래 "어디를 고치나"에서 폴더와 파일을 찾는다.
2. 그 폴더의 `README.md`에서 파일별 역할을 읽는다.
3. 설계가 걸린 작업이면 해당 `docs/DESIGN_*.md` 절을 읽는다. 사용자 결정(D1 ~)과 작업 규칙은 `docs/README.md`.
4. 고치고, 시험을 추가하고, 4.7 과 4.5 에서 돌린다.
5. 문서를 갱신한다 (아래 "끝내기 전에").

## 폴더

| 경로 | 역할 | 문서 |
|---|---|---|
| `addons/cine_sequencer/runtime/` | 게임에 들어가는 코어: 데이터 모델, 평가기, 플레이어, 빌더, 레지스트리 | `addons/cine_sequencer/README.md` |
| `addons/cine_sequencer/runtime/tracks/` | 기본 트랙 (Transform, Property, Event, Audio, Sub, Path, Bone 등) | 위와 같음 |
| `addons/cine_sequencer/runtime/camera/` | `CineCamera`, 카메라 컷, 노이즈 / 쉐이크, `rigs/` 리그 트랙 | 위와 같음, `docs/DESIGN_CAMERA.md` |
| `addons/cine_sequencer/editor/` | 에디터 전용 (export 제외): 패널, 타임라인, 아웃라이너, 커브, 미리보기 | 위와 같음, `docs/DESIGN_EDITOR.md` |
| `addons/cine_tools/` | 개발 전용: Take Recorder, 골든 비교 | `addons/cine_tools/README.md`, `docs/TOOLS.md` |
| `demo/` | 플러그인을 쓰는 프로젝트의 예: 프로젝트 트랙과 노드 타입, 캐릭터 어댑터, 데모 컷씬 | `demo/README.md` |
| `tests/` | headless 단위 시험, 골든 회귀, 시험용 씬과 대역 | `tests/README.md` |
| `docs/` | 계획, 설계, 진행 기록 (한국어) | `docs/README.md` (문서 지도) |
| `.github/`, `.gitattributes` | 태그 `vX.Y.Z` 릴리스, Asset Library 에 넣을 범위 | `addons/cine_sequencer/README.md` "Updating" |

의존 방향: `demo` -> `cine_sequencer` <- `cine_tools`. 반대로 참조하지 않는다. `runtime/`은 `editor/`를 참조하지 않는다.

## 구조 한눈에

```
CineSequence (.tres)
  bindings      CineBinding -> tracks, children    노드 하나에 대응
  master_tracks CineTrack                          노드 없이 시퀀스 전체에 작용
  folders       CineFolder                         아웃라이너 정리, enabled 는 재생에도 적용
  markers       CineMarker                         라벨, 게이트
CineTrack -> CineSection -> CineChannel (숫자 키) / items (그 밖의 키)
```

- 재생: `CinePlayer` -> `CineEvaluator` -> 각 트랙의 평가. 상태는 `CineContext`. 결과는 시간의 순수 함수여야 한다
  (seek 한 결과 == 재생한 결과).
- 편집: `panel.gd` (배치, 메뉴, 연결) -> `commands.gd` (모든 편집, undo 한 단계) -> `edited` 신호 -> `rows.gd` 다시 만들기
  -> `outliner.gd` / `timeline_view.gd` 그리기, `preview.gd` 미리보기 갱신.

## 어디를 고치나

파일은 따로 적지 않으면 `addons/cine_sequencer/` 기준.

| 하려는 일 | 파일 |
|---|---|
| 저장되는 데이터 추가 / 변경 | `runtime/cine_*.gd`, 이전 형식 변환은 `cine_sequence.gd` `migrate()` |
| 재생 제어: 방향, 끝 동작, 게이트에서 멈춤 | `runtime/cine_player.gd` (`advance`, `_next_stop`), 설계는 RUNTIME 7.3 |
| 평가 순서, 켜기 / 끄기, 서브시퀀스 | `runtime/cine_evaluator.gd`, `runtime/cine_time_warp.gd` |
| 컴포넌트 규약 (`_cine_update`) | `runtime/cine_components.gd`, 설계는 RUNTIME 6.5, 예: `demo/character/gaze.gd` |
| 애니메이션 트랙: 클립 블렌드, AnimationTree, 자세 저장 / 복구 | `runtime/tracks/anim_player_track.gd`, `runtime/tracks/anim_tree_track.gd`, `runtime/cine_anim_pose.gd`, 설계는 RUNTIME 3.9, 3.10 |
| 소켓과 본 | `runtime/tracks/attach_track.gd` (`anchor_of`, `refresh_bones`), `runtime/cine_context.gd` (`bone_socket`) |
| 기본 트랙 추가 | `runtime/tracks/` + `runtime/cine_registry.gd` 등록, 아이콘과 색은 `editor/panel.gd` / `editor/timeline_view.gd` |
| 프로젝트 트랙 (확장 API) | `runtime/cine_track_handler.gd`, 예: `demo/tracks/`, `demo/demo_register.gd` |
| 프로젝트 전용 노드 (Add 메뉴, 확장 API) | `runtime/cine_node_type.gd`, 예: `demo/nodes/`, `demo/demo_register.gd` |
| 편집 명령 (undo 되는 모든 것) | `editor/commands.gd` |
| 아웃라이너 행의 구성, 순서, 필터, 폴더, 핀 | `editor/rows.gd` |
| 아웃라이너 그리기, 버튼, 드래그 앤 드롭, 이름 편집 | `editor/outliner.gd` |
| 클래스 / 인스펙터 그룹 행, 속성 이름 | `editor/node_info.gd`, `editor/rows.gd` |
| 타임라인 그리기와 마우스 | `editor/timeline_view.gd` |
| 커브 에디터 | `editor/curve_window.gd`, `editor/curve_view.gd` |
| 메뉴, 대화 상자, 행 클릭 | `editor/panel.gd` |
| 시퀀스 파일: 판별, 인스펙터 머리, Open 목록, FileSystem 메뉴 | `editor/sequence_files.gd`, `editor/sequence_inspector.gd`, `editor/sequence_picker.gd`, `editor/file_menu.gd` |
| 마커 목록과 그룹 | `editor/markers_popup.gd`, `runtime/cine_marker.gd` |
| 선택 상태 / 단축키 / 색 | `editor/selection.gd` / `editor/shortcuts.gd` / `editor/palette.gd` |
| 에디터 미리보기, 상태 복구 | `editor/preview.gd` (세션을 새로 시작할 조건은 `signature()`) |
| 인스펙터 키 버튼, 선택한 키의 속성 | `editor/inspector_keys.gd`, `editor/key_inspector.gd` |

## 지킬 것

- 모든 편집은 `commands.gd`를 거친다: `begin()`, 바꿀 객체마다 바꾸기 전에 `touch()`, `commit()`. 빠뜨리면 undo 에서 빠진다.
- `editor/`와 `addons/cine_tools/` 스크립트에는 `class_name`을 쓰지 않는다 (`preload`). `runtime/` 스크립트는 모두 `@tool`.
- 자기 클래스의 typed array 를 `@export` 멤버로 두지 않는다 (참조 순환, 이유는 `cine_binding.gd` `children`).
- `format_version`은 기본값이면 파일에 저장되지 않는다. 이전 데이터인지는 데이터 모양으로 판단한다.
- 4.6 / 4.7 에서 생긴 API 는 그대로 쓰지 않는다 (최소 4.5).
- 크기에는 `ui_scale`을 곱하고 색은 `palette.gd`에서 가져온다.
- 공개 저장소다. 특정 게임의 이름, 스토리, 경로를 코드와 문서에 넣지 않는다.
- 코드, 주석, 폴더 `README.md`, 루트 `README.md`는 영어. `docs/`와 이 파일은 한국어. em dash 는 쓰지 않는다.
- 커밋과 push 는 사용자가 요청할 때만. 사용자 결정(`docs/README.md` D1 ~)을 뒤집어야 하면 먼저 묻는다.

## 실행

이 PC 의 엔진 (Git Bash):

```bash
G7="/c/Godot_v4.7-stable_win64.exe/Godot_v4.7-stable_win64_console.exe"
G5="/c/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"

"$G7" --headless --path . --import                                       # class_name 스크립트를 추가한 뒤 한 번
"$G7" --headless --path . -s res://tests/run_tests.gd                    # 전체 단위 시험 (10초 안팎)
"$G7" --headless --path . -s res://tests/run_tests.gd -- test_folders    # 파일:메서드 이름 필터
"$G7" --headless --path . -s res://tests/run_golden.gd                   # 골든 회귀 (평가, 트랙, 카메라를 고쳤을 때)
"$G7" --path . res://demo/world/demo_world.tscn                          # 데모 보기
```

- 4.5 시험은 저장소 사본에서 돌린다. 같은 폴더에서 열면 `.godot/`를 공유하고 `.tscn` / `.tres`가 4.5 형식으로 다시
  저장될 수 있다.
- `panel.gd`는 단위 시험이 다루지 않는다. 사본에 임시 프로브 플러그인을 넣어 `--headless --editor`로 확인한다
  (`docs/README.md` "작업 규칙").
- 골든은 재생 결과를 일부러 바꿨을 때만 다시 쓴다 (`--update`).
- 시험이 일부러 낸 오류와 종료 때의 leaked / resources in use 메시지는 정상이다. 마지막 줄의 `0 failed`를 본다.

## 끝내기 전에

- [ ] 단위 시험 추가, 4.7 과 4.5 통과. 재생에 닿는 변경이면 골든도.
- [ ] 바꾼 폴더의 `README.md`, 설계가 바뀌었으면 `docs/DESIGN_*.md`.
- [ ] 사용법이 바뀌었으면 `addons/cine_sequencer/README.md`와 `docs/MANUAL.md`.
- [ ] 화면에서 볼 것이 있으면 `docs/CHECKLIST.md`에 확인 항목.
- [ ] `docs/README.md` 진행 기록 (날짜, 한 일, 정한 것, 확인 / 미확인). 끝낸 일은 `docs/TODO.md`에서 지운다.
- [ ] 폴더나 파일 구성이 바뀌었으면 이 파일.
