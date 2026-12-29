# 개발 계획: Godot 컷씬 시퀀서

UE5 레벨 시퀀스 에디터 / Unity Timeline 방식으로 컷씬을 만드는 범용 Godot 에디터 플러그인의 개발 계획입니다.
다른 세션의 Claude Code가 이 폴더만 보고 이어서 작업할 수 있게 썼습니다.

작성일: 2026-12-17

## 문서 지도

| 파일 | 내용 | 읽는 시점 |
|---|---|---|
| `README.md` (이 파일) | 확정된 결정, 저장소 구성, 작업 규칙, 진행 기록 | 항상 먼저 |
| `CHECKLIST.md` | 사람이 에디터에서 확인할 항목의 절차와 결과 칸 | 항상 |
| `TODO.md` | 앞으로 할 것: 열린 질문, 남은 구현, 채택 전 후보 기능 | 항상. 새 작업을 고를 때 |
| `DESIGN_RUNTIME.md` | 데이터 모델, 평가 원칙, 바인딩, `CinePlayer`, 확장 API, 빌더, export | 런타임 / 트랙 작업 전 |
| `DESIGN_CAMERA.md` | 컷, 블렌드, 리그(레일 / 오빗 / 프레이밍 / 룩앳), 노이즈, 쉐이크, 임펄스 | 카메라 작업 전 |
| `DESIGN_EDITOR.md` | 패널, 타임라인, 커브, 뷰포트 락 / Pilot, 미리보기 상태 복구, 편의 기능 | 에디터 UI 작업 전 |
| `TOOLS.md` | 별도 애드온 `cine_tools`: Take Recorder, 골든 테스트, 라이브 링크 | 도구 작업 전 |
| `MANUAL.md` | 사용 설명서 한국어 요약 (원문: `addons/cine_sequencer/README.md`) | 플러그인을 쓸 때 |

같은 내용을 두 문서에 쓰지 않습니다. `CHECKLIST.md`는 확인 절차만 쓰고 동작의 근거는 설계 문서의 절을 가리킵니다
(예: `(RUNTIME 4.2)`). 1 ~ 8단계 구현은 끝나서 `ROADMAP.md`는 지웠습니다 (단계 순서와 한 일은 진행 기록).

## 확정된 결정 (사용자)

| # | 결정 | 날짜 |
|---|---|---|
| D1 | **범용 플러그인.** 플러그인은 게임 코드를 전혀 모른다. 프로젝트 전용 기능(포즈, 대사, 페이드 등)은 확장 API로 프로젝트가 등록한다 | 2026-12-17 |
| D2 | **목적은 에디터에서의 직접 조정.** UE5 시퀀서 경험이 있는 사용자가 타이밍, 카메라, 커브를 에디터에서 미세 조정할 수 있어야 한다. 코드로 짠 컷씬을 시퀀스로 옮기는 경로(빌더, 녹화, 골든 비교)를 지원한다 | 2026-12-17 |
| D3 | **카메라 미리보기는 에디터 3D 뷰포트를 컷 카메라에 고정**한다 (UE 카메라 락 / Pilot). 별도 미리보기 창은 대체안 | 2026-12-17 |
| D4 | **개발 전용 도구는 별도 애드온 `addons/cine_tools`.** Take Recorder, 골든 테스트, 라이브 링크. 코어(`cine_sequencer`)에만 의존하고 통째로 export에서 빠진다. 코어는 녹화용 훅을 공개 API로 연다 | 2026-12-17 |
| D5 | **카메라 확장은 전부 코어.** 프레이밍 카메라(화면 지정 위치 유지), 레일 / 오빗 리그, 노이즈 프리셋, 임펄스 쉐이크를 플러그인 안에 범용으로 구현한다 | 2026-12-17 |
| D6 | **편의 기능 4묶음을 로드맵에 넣는다.** 편집 편의(분할 / 트림 / 리플, 키 시간 스케일, 폴더, Solo / Lock, 검색), Motion Trail + 가이드, Takes + 컷 썸네일, 검증 패널 + 영상 렌더 | 2026-12-17 |
| D7 | **수직 슬라이스 먼저.** 런타임 코어 직후 UI 없이 데모 컷씬을 코드 빌더로 만들어 데이터 모델과 확장 API를 검증한 뒤 타임라인 UI를 만든다 | 2026-12-17 |
| D8 | **독립된 공개 저장소** `godot-sequencer` (GitHub public)에서 개발한다. 특정 게임 프로젝트와 무관하다. "게임 프로젝트가 플러그인을 쓰는 모습"은 저장소 안의 `demo/`가 맡는다 | 2026-12-17 |
| D9 | **라이선스 MIT** (`LICENSE`) | 2026-12-17 |
| D10 | **지원 최소 버전 Godot 4.5.** 개발은 4.7 기준, 단위 시험과 문법 검사는 4.5 에서도 돌린다. 4.6 / 4.7 에서 생긴 API 는 쓰지 않는다 | 2026-12-17 |
| D11 | **트랙 데이터와 동작 분리.** 시퀀스 파일은 플러그인 스크립트만 참조한다. 프로젝트 트랙은 `CineTrack` 데이터(`type` 이름)로 저장하고 동작은 등록한 `CineTrackHandler`가 맡는다. 핸들러가 없어도 시퀀스가 열리고 데이터가 보존된다 (RUNTIME 3.1, 6) | 2026-12-17 |
| D12 | **가변 길이 구간은 Gate 정지로 표현.** 길이가 게임에 달린 일(걷기, 상호작용)은 이벤트 + 같은 시각의 게이트로 두고, 게임이 끝나면 게이트를 연다. 골든 비교는 `--align markers` (RUNTIME 4.6) | 2026-12-17 |
| D13 | **단축키는 EDITOR 13 의 UE 기준 표 그대로**, 패널에 포커스가 있을 때만. `EditorSettings` 등록(재지정)은 8단계. Revised 2026-12-19: the table follows the UE5 Sequencer defaults also where it first differed (1 to 6 interpolation, Home, V / Shift + V), and the mouse follows UE (wheel, right drag, section drag) | 2026-12-18 |
| D14 | **타임라인은 커스텀 `_draw` 한 장**(룰러, 레인, 키, 구간을 한 Control 이 그리고 히트 테스트). 키마다 노드를 두지 않는다 | 2026-12-18 |
| D15 | **배포는 세 경로.** 저장소 `addons/` 복사, GitHub Release zip (에디터 업데이터), Godot Asset Library. Release zip 과 Asset Library 는 `cine_sequencer` 만 담는다 (Asset Library 는 `.gitattributes` export-ignore). `cine_tools` 는 저장소 복사로만 | 2026-12-21 |
| D16 | **끝 동작은 종료 / 유지 / 반복 / 왕복 네 가지.** 기본값은 시퀀스 파일에 저장하고 `CinePlayer`에서 바꿀 수 있다 (RUNTIME 7.3) | 2026-12-28 |
| D17 | **게이트는 역재생에서도 동작한다.** 이미 열렸거나 통과 조건을 만족한 게이트는 어느 방향이든 바로 지나간다 (RUNTIME 7.3) | 2026-12-28 |
| D18 | **컴포넌트 규약의 대상은 바인딩된 노드만.** 바인딩되지 않은 자손은 시퀀서가 갱신하지 않는다 (RUNTIME 6.5) | 2026-12-28 |
| D19 | **이전 프레임에 의존하는 컴포넌트는 seek 때 목표값으로 즉시 수렴**한다. 앞 구간을 다시 계산하지 않는다 (RUNTIME 6.5) | 2026-12-28 |
| D20 | **컴포넌트의 미리보기에는 `@tool`이 필요하다.** 없으면 건너뛰고 Check 가 경고한다. 대리 객체는 두지 않는다 (RUNTIME 6.5) | 2026-12-28 |
| D21 | **AnimationTree 트랙은 1/30초마다의 자세를 저장해 다시 쓴다.** 역재생과 스크럽이 가볍고 재생과 같은 자세를 보인다. 대가는 메모리 (RUNTIME 3.9) | 2026-12-28 |
| D22 | **AnimationTree 트랙은 루트 모션을 적용하지 않는다.** 위치는 Transform / Path 트랙이 맡는다 (RUNTIME 3.9) | 2026-12-28 |

## 저장소 구성

```
godot-sequencer/
  README.md                      영어. 저장소 소개
  CLAUDE.md                      작업 안내: 폴더와 파일 지도, 지킬 것, 실행 명령
  docs/                          계획 문서 (한국어)
  LICENSE                        MIT
  project.godot                  플러그인 개발 / 시험용 Godot 프로젝트
  addons/
    cine_sequencer/              코어. runtime/ 는 게임에 들어간다, editor/ 는 에디터 전용
    cine_tools/                  개발 전용 (D4). cine_sequencer 에만 의존. export 에서 통째로 제외
  demo/                          플러그인을 쓰는 프로젝트의 예: 등록 스크립트, 캐릭터, 프로젝트 트랙, 데모 컷씬
  tests/                         headless 단위 시험, 시험용 씬과 시퀀스
```

의존 방향: `demo` -> `cine_sequencer` <- `cine_tools`. 반대 방향 참조는 금지입니다.
`cine_sequencer`는 `cine_tools`도 `demo`도 모릅니다.

## 작업 규칙 (다른 세션용)

- 시작 전에 이 파일, `CHECKLIST.md`, `TODO.md`를 읽는다. 그다음 작업이 가리키는 설계 문서를 읽는다.
- 코드, 주석, 폴더 `README.md`, 저장소 루트 `README.md`는 영어. 이 `docs/` 폴더와 루트 `CLAUDE.md`만 한국어.
- 글에 em dash를 쓰지 않는다.
- 파일을 추가 / 수정하면 그 폴더의 `README.md`를 갱신한다.
- 스크립트 문법 검사: `<godot console exe> --headless --path . --check-only -s res://<file>.gd` (`class_name` 추가
  후에는 `--headless --path . --import` 한 번).
- 단위 시험: `<godot console exe> --headless --path . -s res://tests/run_tests.gd [-- <이름 필터>]`. 4.7 과 4.5
  (D10) 둘 다 통과해야 한다. 시험 시퀀스 / 씬 재생성: `-s res://tests/build_test_sequences.gd`. 자세한 것은
  `tests/README.md`.
- 이 PC 의 엔진: `C:\Godot_v4.7-stable_win64.exe\Godot_v4.7-stable_win64_console.exe`,
  `C:\Godot_v4.5-stable_win64.exe\Godot_v4.5-stable_win64_console.exe`.
- `addons/cine_sequencer/editor/`와 `addons/cine_tools/`의 스크립트에는 `class_name`을 쓰지 않는다 (RUNTIME 9).
- 공개 저장소다. 특정 게임의 고유 내용(이름, 스토리, 소스 경로)을 코드나 문서에 넣지 않는다.
- 커밋과 push 는 사용자가 요청할 때만.
- 에디터 동작 확인: 임시 프로브 플러그인(`addons/<임시>/plugin.cfg` + 스크립트, `project.godot`의
  `editor_plugins/enabled`에 잠시 추가)으로 `--headless --editor`에서 패널을 직접 돌리고 `PROBE` 줄을 출력한 뒤
  삭제한다. 프로브가 저장하는 씬 / 시퀀스는 복사본으로 한다. 4.5 에디터로 연 뒤에는 4.7 이 쓴 `.tscn` / `.tres`가
  4.5 형식으로 다시 저장될 수 있으니 `git status`를 보고 되돌린다.
- 확인이 끝난 `CHECKLIST.md` 항목은 거기서 지우고 결과를 진행 기록에 남긴다. 안 된 항목은 고치거나 설계 문서를
  고친 뒤 남겨 두고 이유를 진행 기록에 적는다. 새 기능을 채택하거나 할 일을 끝내면 `TODO.md`에서 지우고 진행 기록에 적는다.
- 데모 자산 재생성: `-s res://demo/build_demo.gd` (`demo/cutscenes/sequences.gd`를 고친 뒤). 골든 회귀(실제 프레임):
  `-s res://tests/run_golden.gd [-- --case=standard|pickup] [--update]`.
- `-s`로 도는 스크립트에서 프로젝트 등록(`register()`)을 했으면 `quit()` 전에 `CineRegistry.clear()` (RUNTIME 6).
- 설계를 바꾸면 해당 설계 문서를 고치고, 진행 기록에 "무엇을 왜 바꿨는지" 한 줄 남긴다. 사용자 결정(D1 ~ D14)을
  뒤집어야 하면 먼저 사용자에게 묻는다.

## 진행 기록

(날짜, 단계, 한 일, 확인 결과 / 막힌 것. 최신이 아래.)

- 2026-12-17: 계획 문서 작성. 결정 D1 ~ D8 확정. 설계 요점: 시간의 순수 함수 평가, 어댑터와 미리보기 대역, Blend
  from current, Gate 마커, 이징 프리셋 키, 믹서형 트랙 API, 비결정 요소 정책, 골든 테스트, Pilot 우선.
- 2026-12-17: 저장소를 특정 게임과 무관한 범용 플러그인 계획으로 정리. 게임 전용 문서 삭제, 로드맵의 컷씬 이전
  단계를 `demo/` 기반 수직 슬라이스로 교체.
- 2026-12-17: 결정 D9 (MIT), D10 (Godot 4.5 이상), D11 (트랙 데이터 / 동작 분리) 확정.
- 2026-12-17, 0단계: 저장소 뼈대 (`addons/cine_sequencer/`, `addons/cine_tools/`, `project.godot`, `tests/`, `demo/`,
  `LICENSE`). 결과:
  - 됨: export. 필터(RUNTIME 9)로 Windows 릴리스 export, 빌드에서 재생 / skip, pck 에 `editor/`, `cine_tools/` 없음.
  - 됨: `--fixed-fps 30` 결정성. 두 번 실행한 프레임 덤프가 동일 (TOOLS 3.2).
  - 됨 (headless 에디터 시험, 임시 프로브 플러그인으로 확인 후 삭제): 미리보기 상태 복구. 미리보기가 바꾼 값은 씬
    저장 때 복구되어 파일에 안 남고 저장 뒤 재적용. owner 없는 `_CinePreview`, 스포너블, 락 카메라는 저장되지 않음.
    씬 Undo 히스토리에 안 쌓임 (EDITOR 8).
  - 됨: Undo 분리. 외부 `.tres` 편집은 GLOBAL 히스토리(id 0), 씬은 씬 히스토리로 분리 (EDITOR 7).
  - 안 됨 -> 설계 변경: 알 수 없는 스크립트의 서브리소스가 든 `.tres`는 로드 자체가 실패한다. `_extra` 보존안은
    불가. 대안으로 트랙 데이터 / 동작 분리(D11)를 채택하고 구현, 시험으로 확인 (RUNTIME 3.1).
  - 됨: `@tool` 아닌 스크립트. `RefCounted` 래퍼를 `new()`로 만들면 에디터에서 동작, 씬 노드에 붙은 비 tool
    스크립트는 placeholder 라 메서드 호출 실패. 어댑터 factory 패턴을 RUNTIME 6.2 에 기록. 데모 시연은 3단계.
  - 사용자 확인 대기 (GUI 필요, 코드는 준비됨: `editor/panel.gd`, `editor/viewport_lock.gd`): 하단 패널 열림,
    Pilot, Lock A / B / C / D, 락 중 기즈모 / 피킹, 대역 선택 후 기즈모 이동, Ctrl+Z 가 고르는 히스토리. 확인 절차는
    `addons/cine_sequencer/README.md`의 "Stage 0 editor checks".
  - 알려진 문제: Godot 4.5 에서 `--import`(에디터 시작)가 종료 시점에 segfault (exit 139). 가져오기와 클래스 등록은
    끝난 뒤이고, 같은 프로젝트에서 시험 / 실행은 4.5 에서도 정상. 플러그인을 켜거나 main_scene 이 있으면 재현,
    런타임 스크립트만 있을 때는 없음. 4.7 에서는 없음. 원인 미확인.
- 2026-12-17, 1단계: 런타임 코어 구현 (`addons/cine_sequencer/runtime/`). 데이터 모델, 키 보간 4종 + 이징 기본 세트,
  `CineRegistry`(트랙 핸들러 / 어댑터 / 이징 / 샘플러 / 시간 소스), 믹서형 평가기, 기본 트랙(Property, Transform,
  Visibility, Spawn, Attach, Event, Time, Reference), `CineCamera` + Camera Cut(컷 블렌드, 게임 카메라 블렌드 인 /
  아웃), `CinePlayer`, `CineBuilder`. 단위 시험 40개 / 1344 검사가 4.7, 4.5 모두 통과 (seek == 재생 일관성 포함).
  빌더로 만든 시험 시퀀스(상자 2 + 카메라 2 + 이벤트 + 게이트)가 시험 씬과 export 빌드에서 재생 / seek / skip.
  구현하며 정한 것: 키 시간은 구간 로컬 시간, 수치 아닌 키는 `CineSection.items`, 구간별 설정은 `params`,
  `finished`는 끝 / skip / stop / abort 모두에서 한 번 방출 (`was_skipped`, `was_aborted`로 구분), seek 로 연 세션은
  `play()`가 이어서 쓴다, 시간은 시퀀스 끝을 넘지 않게 자른다, 스포너블은 기본으로 끝날 때 해제 (Spawn 트랙
  completion KEEP 이면 유지).
- 2026-12-17, 2단계: 도구 1차 (`addons/cine_tools/`: `recorder/recorder.gd`, `recorder/recording.gd`,
  `golden/dump.gd`, `golden/diff.gd`). 코어에 기본 샘플러(`transform`, `camera`, `property:<path>`) 추가. 사용자 결정:
  회귀용 골든은 `tests/golden/`에 커밋, 회귀는 단위 시험(실제 프레임 없는 덤프)과 실제 프레임 실행(`tests/run_golden.gd`)
  둘 다, `cine_tools`의 EditorPlugin / 패널 버튼은 이번 단계에서 뺌. 결과:
  - 됨: 같은 시퀀스를 두 번 녹화하면 `--exact` diff 통과 (225 프레임, 이벤트 4개). 단위 시험의 덤프도 실제 프레임
    녹화와 1e-9 안에서 같다.
  - 됨: 평가기를 일부러 바꾸면(`active_at(t + 0.01)`, 10 ms 어긋남) `run_golden.gd`가 종료 코드 1 로, 단위 시험도
    실패로 잡음. 확인 후 원복.
  - 됨: 단위 시험 48개 / 1394 검사, 4.7 과 4.5 모두 통과. `run_golden.gd`도 4.5 에서 통과 (종료 코드는 알려진 139).
  - 됨: export 빌드는 `cine_tools` 없이 재생하고 `--cine-record`를 줘도 아무것도 쓰지 않음.
  - 발견 -> 반영: `--fixed-fps 30`에서도 physics jitter fix 때문에 첫 몇 프레임 스텝이 고르지 않다 (0.025, 0.033,
    0.042 ...). 녹화기가 `begin()`에서 `Engine.physics_jitter_fix = 0`으로 둔다 (TOOLS 3.2).
  - 발견 -> 반영: `Quaternion`이 32비트라 `angle_to` / `acos` 가 0 근처에서 0.05도쯤 잡음. diff 는 64비트 식을 쓴다
    (TOOLS 4.2). Godot 의 JSON 읽기가 17자리 수를 비트 단위로 돌려주지 않아 `--exact`는 1e-9 허용 (TOOLS 4.1).
  - 설계 변경: 샘플은 `evaluated` 훅이 아니라 프레임 시작(`process_frame`)에 한다 (트윈까지 반영, 코드 컷씬과 같은
    기준). 덤프도 같은 샘플 함수를 쓴다 (TOOLS 3.2, 4.5). JSON 에 채널 형(`types`)과 노드 경로(`path`)를 더함 (TOOLS
    4.2). `--align markers`는 프레임 사이를 보간 (TOOLS 4.3).
- 2026-12-17, 3단계: 수직 슬라이스 (`demo/`). 사용자 결정: 가변 길이는 Gate (D12), 완료된 항목은 ROADMAP 에서 지움.
  프로젝트 쪽: 등록 스크립트(`demo_register.gd`, 프로젝트 설정 `cine_sequencer/register_script`), 기본 도형 관절
  캐릭터 + `@tool` 아닌 캐릭터 스크립트와 래퍼(`character_rig.gd`), `character` 어댑터, 프로젝트 이징 `smooth` / `snap`,
  프로젝트 트랙 Animation(예전 이름 Pose. 포즈 클립을 하위 트랙에 놓고 위쪽 모서리로 블렌드, 예전 키 방식도 재생) / Dialogue(`hold_until_done` 줄,
  타이핑) / Fade, 샘플러 `character`. 컷씬 A: 코드 버전(`pickup_code.gd`, 타이머 await 사슬 + 트윈, 걷기 길이는 시작
  위치에 달림)을 녹화해 `demo/golden/pickup.golden.json`으로 두고, 빌더로 옮긴 시퀀스(`build_pickup`, 걷기는 이벤트 +
  게이트)를 비교. 컷씬 B(`build_duet`): 카메라 한 대 달리, 두 캐릭터 포즈, 대사 2줄(게이트), 페이드 인 / 아웃, 주인공
  회전은 `from_current`. 결과:
  - 됨: A 가 골든 통과. 최대 오차 0.000015 도 (`--align markers`). 시작 위치를 바꿔 걷기가 48 프레임 길어져도 통과.
    pose 키를 한 프레임 옮기면 실패로 잡힘 (머리 12 도). `run_golden.gd`의 `pickup` 사례로 연결.
  - 됨: 두 컷씬이 시퀀스로 재생. skip(A: `on_skip`으로 아이템 지급, 걷기는 셸이 끝냄), abort, 재생 중 씬 전환
    (`change_scene_to_packed`: `_exit_tree`의 abort 로 finished 1 회, RESTORE 트랙 복구, 스포너블 해제)이 두 컷씬에서
    정상. 실행(`demo_world.tscn --mode=...`)과 단위 시험(`test_demo.gd`) 둘 다.
  - 됨: 0단계 남은 항목 중 "`@tool` 아닌 스크립트": headless 에디터(임시 프로브 플러그인, 확인 후 삭제)에서
    `demo_world.tscn`을 열고 duet 미리보기. Friend 스크립트는 placeholder(`_ready` 안 돎)인데 어댑터가 래퍼를 만들어
    포즈가 바뀌고, 대역 주인공이 `preview_transform`에 뜨고, 복구도 됨 (RUNTIME 6.2).
  - 됨: 단위 시험 62개 / 1500 검사, 4.7 과 4.5 통과. 골든 두 사례 4.7 / 4.5 통과.
  - UI 전에 고칠 설계 변경 목록 (전부 반영):
    1. 등록 스크립트 설정이 설계에만 있고 구현이 없었다 -> `CineRegistry.load_project_registration()`, 플러그인 시작 시
       호출, `project.godot`에 데모 등록 (RUNTIME 6, EDITOR 2).
    2. 레지스트리 정적 변수에 프로젝트 Callable 이 남으면 종료 시 segfault (4.7 에서도) -> `CineRegistry.clear()`,
       플러그인 `_exit_tree`와 `-s` 스크립트 끝에서 호출 (RUNTIME 6). 4.7 의 `--import` 종료 코드가 0 으로 돌아옴.
    3. 게이트 시각에 시작하는 구간이 대기 중에도 평가되어 게임 코드(걷기 사이클)와 싸움 -> 멈춘 동안에는 그 시각에
       시작하는 구간을 시작 전으로 봄 (`ctx.holding`, RUNTIME 4.6). 0.1 ms 미루는 우회를 없앰.
    4. await 사슬의 실제 프레임 수가 명목과 다름 (타이머 생성 위치, 콜백 단계) -> `CineBuilder.timer_seconds()` /
       `then_timer()`, 옮기기 규칙표 (RUNTIME 8.1).
    5. diff 마커 정렬이 녹화 끝을 기준점으로 삼아 꼬리를 늘림 -> 마지막 기준점 뒤는 1:1 (TOOLS 4.3).
    6. 녹화가 첫 프레임 뒤에 시작하면 jitter fix 때문에 앞 프레임이 고르지 않음 -> `--cine-record`면 녹화기 생성 시
       jitter fix 0 (TOOLS 3.2).
  - 발견 -> 반영: 셸 책임. 컷씬이 시작한 게임 코드(걷기)는 abort 때 셸이 멈추고 skip 때 끝낸다 (`demo_world.gd`).
  - 알려진 문제 그대로: Godot 4.5 의 종료 시 segfault (139). 위 2 로 4.7 은 해결됐지만 4.5 는 남음. 결과 줄로 판정.
- 2026-12-18, 4단계: 타임라인 UI (`addons/cine_sequencer/editor/`). 사용자 결정: 4단계 전부 진행(0단계 GUI 확인은
  남겨 둠), 타임라인은 커스텀 `_draw`(D14), 단축키는 EDITOR 13 표 그대로(D13). 파일: `panel.gd`(재작성), `toolbar.gd`,
  `outliner.gd`, `timeline_view.gd`, `rows.gd`, `selection.gd`, `commands.gd`, `key_ops.gd`, `key_inspector.gd`,
  `inspector_keys.gd`, `preview.gd`. 결과:
  - 됨 (단위 시험, 에디터 없이): 모든 편집 명령의 do / undo / redo (스냅샷 방식, 바뀐 것 없으면 액션 없음), 키 / 아이템
    이동(같은 채널의 키가 서로 지나가도 보존), Alt 복사, 보간 / 이징, 삭제, 구간 자르기(`clip_in` 보정) / ease / 줄
    이동, 마커, 복사 / 붙여넣기(원래 트랙이 없으면 같은 종류의 선택 트랙), 속성 / transform 키(회전 연속), 카메라 +
    컷 추가, 행 배치, 선택 정리. 타임라인 / 아웃라이너 위젯을 대역 host 와 합성 입력으로: 키 드래그 + 스냅 + Undo,
    박스 선택, Esc 취소, 룰러 스크럽, 구간 끝 / ease / 이동, 마커 추가 / 이동, 우클릭 메뉴, 키 전달, 뮤트 토글, 채널
    펼치기, 드래그 재정렬. 데모: 명령으로 duet 의 포즈 키를 1 초 옮겨 저장하면 실행 결과(그 시각의 포즈)가 바뀜.
    단위 시험 78개 / 1641 검사, 4.7 과 4.5 통과. 골든 두 사례 4.7 / 4.5 통과.
  - 됨 (headless 에디터, 임시 프로브 플러그인, 확인 후 삭제, 4.7 / 4.5): `_edit`로 열기, 스크럽(포즈 변화), 대역
    스폰(owner 없음), M 마커 + 에디터 Undo / Redo (시퀀스 액션은 GLOBAL 히스토리, 씬 히스토리는 비어 있음),
    `binding_for_node`, 노드 transform 키(트랙 생성), 오토키(선택 노드 이동 감지), 프로젝트 트랙 행 / 구간 글자, Pose
    트랙에 Enter(기본값 키), 인스펙터 프록시(`key_properties` 표시, 값 편집, 시간 이동), 씬 저장(미리보기 노드 없음,
    트랙 생기기 전의 씬 편집은 저장되고 오토키 값은 저장 안 됨, 저장 뒤 재적용), 시퀀스 저장(`authored`, 프로젝트
    스크립트 참조 없음, 빌더 거부), 디스크 변경 감지와 다시 읽기, 미리보기 닫으면 복구.
  - 발견 -> 고침 (런타임): 어댑터가 있는 바인딩의 기본 노드 트랙(Transform 등)이 어댑터를 받아 아무것도 하지 않았다.
    duet 의 주인공 회전이 실제로는 안 돌았고 seek == 재생 시험은 둘 다 무동작이라 통과. 기본 노드 트랙은 노드를
    받게 함(`CineTrack.wants_adapter()`, `CineContext.track_target()`, RUNTIME 6.2). 회귀 시험 추가 (고치기 전 실패
    확인). 골든은 그대로 통과 (pickup 에는 주인공 Transform 트랙이 없음).
  - 설계 변경: `key_properties(track, section, key)`의 key == null 은 구간 필드(`params`), 아이템이면 키 필드로 정함.
    Event / Camera Cut 트랙에 `key_properties` 추가, Pose 핸들러는 구간 필드 없음. hint `$bindings` / `$cameras` /
    `$eases` (EDITOR 6, RUNTIME 6.3). `preview_state.gd`는 두지 않음(CinePlayer capture 로 충분). 선택되지 않은 구간
    몸통 드래그 = 박스 선택 (EDITOR 5). 인스펙터 키 버튼 줄은 트랙이 있는 속성에만, 나머지는 "Key property" 메뉴로.
  - 알려진 것: headless 에디터에서 씬을 저장하면 그 씬이 참조하는 headless 생성 `.tres`(예: `tests/sequences/
    standard.tres`, 다른 씬 탭에서 열림)에 에디터가 uid 를 붙여 다시 저장한다 (플러그인과 무관: 패널이 열지 않았고
    리소스 변경도 없음). 생성 스크립트로 다시 만들거나 되돌리면 된다. headless 씬 저장 때 dummy 렌더러의 썸네일
    오류(`texture_2d_get`)는 무시해도 된다.
  - 사용자 확인 대기 (마우스와 화면 필요): ROADMAP "0, 4단계 남은 항목".
- 2026-12-19, UX review stage U1 (`UX_REVIEW.md`, UE muscle memory): user decisions: U1 only, replace the D13 keys
  with the UE defaults, adopt A2 (right drag pans) and A4 (bounded sections move at once), commit per stage.
  - Mouse: the wheel scrolls rows / Shift pans / Ctrl zooms, right or middle drag pans, right click opens the menu on
    release, middle click keys the lane, a bounded section moves without selecting first (a whole-sequence one keeps
    "select first"), right click on the empty outliner area opens the Add menu.
  - Keys: new table in `editor/shortcuts.gd` (EDITOR 13). 1 / 2 / 3 = cubic auto / user / break
    (`CineChannel.set_tangent_mode()` keeps the curve when leaving auto), 4 / 5 / 6 = linear / constant / ease, Home,
    V / Shift + V, `[` `]`, F2, Up / Ctrl + Up, Shift / Ctrl + Left / Right (`Commands.nudge()`), `-` `=`,
    Shift + W / E / R, Ctrl + X, Ctrl + T, Ctrl + Shift + T, Ctrl + F, `,` `.` also stop at section bounds,
    Ctrl + Shift + `,` `.` markers.
  - Cleanup: transport tooltips name the real keys; the "Stage 0" menu and the Lock A to D list are behind the
    project setting `cine_sequencer/debug_tools`, users get one Lock toggle (mode B).
  - Design change: the stage 8 plan "Ctrl + [ / ] = trim" was not UE. Trim is Ctrl + `,` / `.`; Ctrl + [ / ] is
    reserved for "select before / after the playhead" (EDITOR 5.1, 13).
  - Checked: unit tests 123 / 2124 checks on 4.7 (6 new: wheel, right / middle button, section press rule,
    shortcut table, tangent modes, nudge / cut / jump times). Headless editor probe on a copy of the project (4.7,
    removed after): every new key through the real `panel.handle_key()` on `duet.tres` (jumps, range, Home view,
    V, F2, 1 to 6, nudge, cut + undo, Add menu, middle click key, Lock toggle).
  - Not checked: Godot 4.5 (no 4.5 build on this PC; no 4.6+ API was added). Mouse feel on a real screen: ROADMAP
    "U1" under the GUI checks.
- 2026-12-19, UX review stage U2 (`UX_REVIEW.md`, UE layout): user decisions: U2 and U3 in this session, one
  commit per stage, the fps menu changes `CineSequence.fps` (an undo step).
  - Layout (EDITOR 3): the toolbar keeps options only, in UE order (Save, Settings | Auto key | Snap + snap menu,
    fps menu | Pilot, Lock | Stop at gates); the transport is a footer under the outliner (`editor/transport.gd`,
    no Stop button, previous / next key added); the time field moved to the outliner's top bar; a range bar
    under the timeline (`editor/range_bar.gd`: playback / view / length fields, range slider).
  - Snap menu: frames, keys and sections, markers, playhead, while scrubbing, "playhead follows the dragged key"
    (A8, default on), kept in the editor's project metadata. fps menu: frames / seconds and the frame rate.
  - Playback range (A5, EDITOR 5): green / red lines, handles at the bottom of the ruler dragged directly (one
    undo step), a range covering the whole sequence stores "no range".
  - Density (D1): the toolbar is the editor's button height (30 px at 125 %, was about 80 at 133 %), rows 28 /
    26 / 22 (were 36 / 34 / 29), the Master header 26.
  - Found and fixed: a dragged key or marker was a snap target of itself (where the drag had it), so mouse
    steps under 8 px did not move it. The dragged keys / markers are now excluded.
  - Checked: unit tests 129 / 2185 checks on 4.7 (4 new: range handles, snap options + follow key + marker
    steps, range bar, time fields). Windowed editor probe on a copy of the project (4.7, 125 %, removed after):
    capture of the panel on `duet.tres`, fps change + undo, frames / seconds, snap metadata, playback range +
    undo, length + undo, key jump, Ctrl + Shift + T.
  - Not checked: Godot 4.5 (no build here; the 4.5 floating window with the new footer), the feel of the new
    drags on a real screen: ROADMAP "U2".
- 2026-12-19, UX review stage U3 (`UX_REVIEW.md`, readability and feedback), the second stage of the session.
  - Look (D2, D3): new `editor/palette.gd` maps the editor theme's colours onto the drawn parts (outliner,
    timeline, range bar), read on theme change; sizes are the constants times the editor scale (`Rows.scale`,
    `set_ui_scale` on the timeline and the outliner, the outliner column too).
  - Timeline (D4, D5, D8, D11 to D13): key shape by interpolation (circle cubic, triangle linear, square constant,
    diamond ease / item, one neutral fill, accent when selected), whole-sequence sections of plain tracks as a
    faint band with a bottom line and no label, ruler minor ticks (whole frames, 6 px apart at least, longer
    ticks on whole seconds), hover on keys / section edges / ease corners / range handles, a time tooltip while
    dragging, locked rows hatched with red section borders.
  - Panel (D9, D10, D15): empty state (`editor/empty_state.gd`: New Sequence... creates a sequence previewed on
    the edited scene and opens it, Open..., recent sequences); `warn()` puts refusals and save errors in the
    status line and an editor toast; key menu as UE (Properties, Interpolation, Tangents, Cut / Copy / Paste /
    Duplicate, Set Key Time..., Snap to Frame, Delete) with the new commands `set_keys_time` and
    `snap_keys_to_frames` (one undo step each).
  - Checked: unit tests 131 / 2210 checks on 4.7 (2 new: set key time + snap to frames with items, key shapes /
    hover / tooltip / bands / minor ticks / scaled sizes). Windowed editor probe on a copy of the project (4.7,
    125 %, removed after): the empty state and creating a sequence from it, captures of `duet.tres` in the dark
    theme, with a light `Editor` colour theme on the panel, and at ui scale 1 and 2.
  - Not checked: a real light theme and a real 200 % editor (faked by the probe), Godot 4.5, the feel of hover
    and tooltips on a real screen: ROADMAP "U3".
- 2026-12-19, UX review stage U4 (`UX_REVIEW.md`, outliner depth). User decisions: the layer bar moves keys and
  bounded sections (a bounded section keeps its length when scaling), the value field always keys (auto key or
  not), key bars only between equal values, the row filters last for the session.
  - Timeline (D6, E3, E4, EDITOR 5): summary keys on binding rows (dim, one mark per key time of the tracks
    below; dragging one moves every key at that time), a layer bar at the bottom of binding rows (middle: move,
    ends: scale around the other end; new `Commands.layer_of` / `retime_live`, one undo step, kept inside the
    sequence, Esc cancels), key bars between neighbouring keys holding the same value (drag: both keys). A
    dragged layer's tracks are no snap target (`snap_time` takes tracks in `exclude`).
  - Outliner (D7, EDITOR 4): value field on channel rows and single-channel track rows (`channel_value_now`),
    drag or type (numbers and arithmetic), keyed at the playhead (`Commands.key_values_live` while dragging,
    the preview follows); read only on locked / disabled tracks and non-float channels.
  - Panel (E6, EDITOR 4): filter drop-down next to the search box: Isolate Selected Rows, Only Rows with Keys,
    Only the Scene Selection (follows `EditorSelection.selection_changed`), Show All Rows; `rows.gd` keeps
    the rows that pass, the rows above them and opens those that only stay as parents.
  - Found and fixed in the editor probe: a value drag did not refresh the preview until release (the panel
    skips `edited` while a transaction is open; the outliner now calls `edited_live()`). Not a bug: on `duet`
    the hero's Transform section eases in from the current pose, so a key at 0 s shows no change.
  - Checked: unit tests 135 / 2277 checks on 4.7 (4 new: summary keys + layer bar, key bars, value field, row
    filters). Windowed editor probe on a copy of the project (4.7, removed after) on `duet.tres`: captures of
    collapsed bindings, a layer drag with its tooltip and an undo through the editor history, channel value
    fields, a value drag at 2 s (preview during the drag, key, undo), only keyed / isolate / scene selection.
  - Not checked: Godot 4.5, the feel of the new drags and the value field on a real screen: ROADMAP "U4".
- 2026-12-19, UX review stage U5 (the last of `UX_REVIEW.md`, deleted with this entry). Interview with the user:
  adopted E1 (selection range, in full), A6 (Ctrl + drag a section edge scales its time), E8 (slip on Alt + drag
  of a section body), E12 (marker colour, comment, list). Not adopted: J / K / L shuttle (no reverse or speed
  playback), select before / after the playhead (Ctrl + [ / ] stays free), the transform dialog, edit modes
  (Mix / Ripple / Replace; the stage 8 ripple of EDITOR 5.1 stays), hidden content marks, extrapolation
  drawing, key scope, auto scroll toggle, easy ease / reverse keys, the track colour strip, hover skimming.
  Kept as they are after review: Ctrl + D one frame later, A = frame all, the breadcrumb place, the outliner
  columns, the master header row.
  - Runtime data: `CineSequence.selection_range` (editor only, like `play_range`), `CineMarker.comment`.
  - Timeline (EDITOR 5): the selection range (I / O, ruler menu: set, select keys inside, loop over it, clear;
    `TimelineView.selection_bounds` / `keys_in_time`), Ctrl + edge = `Commands.scale_section_live`, Alt + body
    = `Commands.slip_section_live`, marker hover tooltip (`_get_tooltip`), marker Color submenu.
  - Toolbar (EDITOR 3): Markers menu after Stop at gates. Stage 8 "delete time" now targets the selection range
    (EDITOR 5.1).
  - Checked: unit tests 138 / 2316 checks on 4.7 (3 new: marker comment + tooltip, section scale + slip,
    selection range; I / O in the shortcut table). No editor probe capture this time.
  - Not checked: Godot 4.5, everything on a real screen: ROADMAP "U5".
- 2026-12-20, 5단계 (카메라). 사용자 결정: 5 ~ 8단계를 이어서 진행, 0단계 GUI 확인 전이지만 Lock 은 B 방식 채택,
  항목 묶음마다 커밋.
  - 리그 (CAMERA 4.5): 리그 종류마다 트랙 하나(`Rig Rail` / `Rig Orbit` / `Rig Framing` / `Rig Look-at`), 결과는
    `ctx.camera_rig` 로 Camera Cut 에 넘기고 카메라 노드는 키 값 유지 (설계 4 의 "CineRigTrack 하나 + 리그 종류"를 바꿈:
    채널이 트랙 단위라서). Framing damping / dead / soft zone 은 재생 중에만, seek 로 리셋, 에디터는 Simulate.
  - 컷 블렌드 (CAMERA 3.1): `arc` (바인딩 또는 auto), `lock_prev` (`CineEvaluator.read_binding_at` 로 앞 카메라만 블렌드
    시작 시각에 평가해 보관).
  - `CineCamera.roll`, DOF 출력 (`apply_dof`, `dof_sink`), 프러스텀 기즈모 (CAMERA 2.1).
  - 뷰포트 (EDITOR 9.2.1, 9.3): Lock = B, 3D 뷰가 화면에 없으면 SubViewport 미리보기 창 자동 전환, 락 + Pilot, 락 중
    클릭 선택 차단 (기즈모 숨김 API 는 없음), 툴바 View 메뉴 (가이드, 노이즈 / 쉐이크 표시, 미리보기 창, 대상 3D 뷰),
    Simulate 토글.
  - 데모 컷씬 C (`demo/sequences/camera.tres`): 레일 + 룩앳 + 핸드헬드, 오빗, 2인 프레이밍, arc + lock_prev 블렌드,
    임펄스. 캐릭터 어댑터에 `socket_position`.
  - Checked: unit tests 163 / 2458 checks on 4.7 (새 파일 `test_camera_rigs.gd`, `test_camera_cuts.gd`, 데모 C 시험);
    골든 PASS; 데모 월드에서 A, B, C 끝까지 재생; headless 에디터 프로브 (락, 2D 화면에서 미리보기 창, View 옵션,
    클릭 차단, 락 + Pilot 대상) 확인 후 삭제.
  - Not checked: Godot 4.5 (이 PC 에 4.5 빌드 없음), 실제 화면의 동작: ROADMAP "5단계" GUI 항목.
- 2026-12-20, 6단계 (커브 에디터).
  - 커브 뷰 (EDITOR 10): `editor/curve_view.gd`, 타임라인 레인 위에 겹침 (툴바 Curves). 룰러 / 헤드 / 시간 줌 / 선택은
    타임라인, 패널과 공유. 키 이동(시간 + 값, Shift 한 축, Ctrl 값 스냅), 탄젠트 핸들 (Alt 분리, 가중이면 길이도),
    박스 선택, 키 추가, F / A / N, 범례 숨김 / 잠금, 커브 메뉴 (보간, 탄젠트 모드, 평탄화, 가중, 베지어로 변환,
    키 줄이기 3단계).
  - 런타임 (RUNTIME 3.6): `CineChannel.ease_to_cubic` (가중 베지어로 근사, in_out cubic / sine, quad 에서 값 폭의 1 %
    이내), `fit` (조밀한 샘플 -> 적은 키, 오차 한계), `reduce_range`.
  - 녹화 굽기 (TOOLS 3.5): Reference 트랙 행 메뉴 "Bake to Keys" (`Commands.bake_reference`): loc / rot / scale 은
    Transform 트랙(use_origin off, 녹화 값이 전역이라), 나머지는 Property 트랙. Reference 는 apply 를 끄고 남긴다.
  - 고스트 (TOOLS 3.4): `editor/ghosts.gd`, View > Ghost. 매칭 노드의 반투명 복제(스크립트 없음, owner 없음), 카메라
    소스는 프러스텀 와이어 + Lock to Reference Camera (설계의 A / B 키 대신 메뉴 토글: A 는 프레이밍 단축키).
  - Checked: unit tests 172 / 2553 checks on 4.7 (새 파일 `test_curves.gd` 9개); headless 에디터 프로브 (커브 뷰 클릭 /
    드래그 / 프레임 스냅 / 메뉴, 고스트 열기 / 카메라 락 / 닫기) 확인 후 삭제.
  - Not checked: Godot 4.5, 실제 화면의 동작: ROADMAP "6단계" GUI 항목.
- 2026-12-20, 7단계 (서브시퀀스, 샷, 테이크).
  - 런타임 (RUNTIME 5): `CineSubTrack` / `CineShotTrack` 마스터 트랙. 평가기가 자식 트랙을 Scope 로 펼친다 (설계의
    "재귀 평가" 대신: 정렬 (order, depth, index) 한 번, 자식 시간 / origin * offset / 범위 id / 범위별 pre 를 평가 때
    컨텍스트에 바꿔 넣음). 자식 바인딩은 `"<트랙 id>@<구간 번호>/<id>"` 로 해석되고 `binding_map` 은 부모 바인딩을
    쓴다. 다른 바인딩을 id 로 찾는 트랙(컷, 리그, attach)은 `ctx.bid()` 를 거친다. 자식 이벤트 / 게이트 / hold /
    skip 은 부모 시계로, 순환 참조는 거부.
  - 샷: 자식 컷이 출력을 쓰고, 샷의 첫 컷은 이번 프레임에 앞서 만들어진 출력(부모 컷 또는 겹친 앞 샷)에서
    블렌드한다 (CAMERA 3.1). lock_prev 는 그 블렌드에 쓰지 않는다.
  - 에디터 (EDITOR 2, 11): 구간 더블클릭으로 들어가 부모 맥락에서 편집 (미리보기는 루트 재생, focus 로 시간 / id
    변환), 브레드크럼 "root > child" 와 Back 버튼, Set Sequence (순환 거부), New / Switch / Delete Take, View > Cut
    Thumbnails.
  - 데모 C: 루트(배우, 포즈, 임펄스) + Shot 3개 (`camera_shot_rail / orbit / two.tres`). 오빗 샷은 다음 샷의 블렌드
    동안 0.9초 겹친다. 원래의 `lock_prev` 대신 오빗이 마지막 yaw 를 유지한다.
  - Checked: unit tests 182 / 2633 checks on 4.7 (새 파일 `test_subsequence.gd` 10개, 데모 C 시험 갱신); 골든 PASS;
    데모 월드 A, B, C 끝까지 재생 (DONE frames=818, 전과 같음); headless 에디터 프로브 (서브시퀀스 들어가기 / 나오기,
    시간 / id 변환, 편집 반영, 데모 샷) 확인 후 삭제.
  - Not checked: Godot 4.5, 실제 화면: ROADMAP "7단계" GUI 항목. 자식 시퀀스의 Time 트랙(재생 속도)은 적용하지
    않는다 (루트의 것만).
- 2026-12-20, 8단계 (다듬기). 묶음마다 커밋.
  - 편집 편의 (EDITOR 5.1): 구간 분할 / 트림 (리플), 리플 삭제, 시간 삽입 / 삭제, 키 시간 스케일, 정렬. 분할은 채널을
    자체 키 배열로 복사한다 (`Resource.duplicate()` 는 packed 배열을 공유해 사본 편집이 원본을 바꿨다).
  - 아웃라이너 폴더 / 색 라벨 (`sequence.folders`, `sequence.labels`), Motion Trail (`editor/motion_trail.gd`,
    `read_binding_at` 으로 궤적, 키 점 드래그).
  - 검사 (`editor/validator.gd`, 툴바 Check, 편집 뒤 자동, `validate_cli.gd` 는 에러면 종료 코드 1). 프로젝트 전체
    시퀀스 7개: 에러 0, 경고 0.
  - 영상 렌더 (`editor/render_movie.gd`, 프로젝트 설정 템플릿으로 Movie Maker 실행). headless 실행은 프레임을 못 잡아
    (빈 파일) 실제 렌더는 GUI 확인으로 남김.
  - 라이브 링크 (`runtime/cine_live.gd`, `editor/live_editor.gd`): 디버거 메시지로 reload / seek / play / pause /
    start, 게임은 상태를 초당 10번 보냄. 데모는 `CineLive.on_start` 를 정한다.
  - 단축키 50개를 `cine_sequencer/<action>` 에디터 단축키로 등록 (`add_shortcut` 은 `has_method` 로 확인), 다시
    지정한 키는 그 키로만 동작.
  - Audio / Animation Player 트랙 (RUNTIME 3.5), 트랙 훅 `paused` / `ended`, `CineContext.track_state`. 해제된 노드를
    대상으로 찾던 문제(세션 끝의 정리 중)를 `CineContext.target` / `adapter` 에서 막음.
  - 복사: 트랙 / 바인딩 복제, 트랙 복사 / 붙여넣기, 시퀀스 사본 저장 (다른 파일, 자식 파일은 공유).
  - 설명서: `addons/cine_sequencer/README.md` 에 Quick start, Stage 8 tools, 코드 컷씬 옮기는 절차. 한국어 요약
    `docs/MANUAL.md`.
  - Checked: unit tests 208 / 3004 checks on 4.7 (새 파일 `test_time_edit.gd`, `test_validate.gd`,
    `test_render_movie.gd`, `test_live.gd`, `test_audio_anim.gd`, `test_copy.gd`); 골든 PASS; 데모 월드 끝까지 재생
    (DONE frames=818); headless 에디터 시작에 스크립트 오류 없음; 프로브(분할 단축키, 리플, 폴더, Motion Trail 드래그,
    Check 목록, 단축키 등록 / 다시 지정, 복제 메뉴, 사본 저장) 확인 후 삭제.
  - 시험 러너의 약점 (발견, 고치지 않음): 실행 중 GDScript 오류가 난 시험도 `ok` 로 (검사 수만 적게) 보고되고, 파싱
    오류가 난 시험 파일은 건너뛰고도 "0 failed" 라고 한다.
  - Not checked: Godot 4.5, 실제 화면 / 소리 / 실행 중 게임과의 연결: ROADMAP "8단계" GUI 항목. 완료 기준(설명서만
    보고 새 컷씬 만들기)은 사람이 해 봐야 한다.
- 2026-12-21: Godot 4.5 단위 시험 (D10, U1 / U2 / 5단계 / 8단계 항목).
  - 4.5 에서 208 시험 모두 통과했지만 종료 시 "13 resources still in use" 와 segfault. 원인은 시험 러너: 시험을
    `t.call()` 로 부르고 기다리지 않아, 프레임을 두 번 `await` 하는 시험 3개(`test_editor.gd` 의 sections_and_markers,
    color_component_tracks, sub_tracks)가 끝나기 전에 `after_each` / 검사 수 집계 / 해제가 일어났다. 4.5 는 멈춘
    코루틴의 객체를 해제하면 새고, 4.7 은 조용했다. await 뒤의 검사는 결과에 들어가지 않고 있었다.
  - 고침: `run_tests.gd` 가 `await t.call(mname)`. 로드 안 되는 시험 파일(파싱 오류)은 실패 1건으로 센다 (12-20 에
    적은 러너 약점 중 하나). 실행 중 GDScript 오류를 실패로 잡는 것은 아직 안 함.
  - Checked: 4.7 / 4.5 모두 208 시험, 3009 검사 (전에는 3004: await 뒤 5개가 새로 집계), 0 실패, 4.5 종료 깨끗함;
    일부러 깨뜨린 시험 파일이 FAIL 로 보고됨; 4.5 headless 에디터 시작에 스크립트 오류 없음, 4.5 가 다시 저장한 파일 없음.
  - 4.5 에는 `EditorSettings.add_shortcut` 이 없다 (`ClassDB` 로 확인, 4.7 에는 있음). 패널은 `has_method` 로 보고
    건너뛰므로 4.5 에서는 기본 키로 동작하고 Editor Settings 에서 다시 지정할 수 없다 (설계대로, EDITOR 13).
- 2026-12-21: `docs/CHECKLIST.md` 추가. ROADMAP 의 사람 확인 항목(0, 4 ~ 8단계, U1 ~ U5)마다 준비, 순서, 기대 결과,
  결과 칸. 루트 `README.md` 의 낡은 상태 문장("Camera tools are next", "live link planned")을 1 ~ 8단계 구현 완료로
  고침.
- 2026-12-21: `ROADMAP.md` 삭제. 1 ~ 8단계 구현이 끝나 남은 것은 사람 확인 항목뿐이었고, 그것은 `CHECKLIST.md`에
  옮겼다. "후보 기능" 표는 이 파일로, ROADMAP 의 완료 기준("됨 / 안 됨 + 대안", 설계 문서 갱신)은 `CHECKLIST.md`로.
- 2026-12-21: 시험 러너가 시험 중 오류를 검사 (사용자 결정: 안 B, 예상 오류는 선언).
  - 알게 된 것: 시험 중 스크립트 오류는 그 함수만 멈추고 부른 쪽은 계속 가서, 그 시험은 검사 수만 적게 `ok` 였다.
    `Logger` 의 `error_type` 으로 `push_error`(0), 경고(1), 스크립트 오류(2)를 구별할 수 있다 (4.5, 4.7 같음).
  - `run_tests.gd`: `ErrorLog extends Logger` (Mutex), 시험마다 `before_each` 부터 시험 뒤 한 프레임까지의 오류를 모아
    `_check_errors`. 스크립트 오류는 항상 실패, `push_error` 는 선언한 것만 허용, 선언한 것이 안 나오거나 횟수가 다르면
    실패. `test_base.gd`: `expect_error(part, count := 1)` (선언 하나가 검사 하나).
  - 일부러 내던 오류 6건에 선언 추가: `test_editor` / `test_extension` (authored 덮어쓰기 거절), `test_player` (필수
    바인딩), `test_subsequence` (순환), `test_tools` (잘못된 sampler 2건). 숨어 있던 스크립트 오류는 없었다.
  - Checked: 4.7 / 4.5 모두 208 시험, 3015 검사, 0 실패. 임시 시험 파일로 다섯 경우(스크립트 오류, 선언 안 한 오류,
    안 나온 선언, await 뒤 오류, 선언대로 나온 오류) 확인 후 삭제.
- 2026-12-21: 열린 질문에서 오디오 범위 항목을 지움 (8단계에서 Audio 트랙이 들어가 답이 나왔다).
- 2026-12-21: `docs/TODO.md` 추가. 이 파일의 "열린 질문"과 "후보 기능"을 옮기고, 진행 기록에 남아 있던 할 일(자식
  시퀀스 Time 트랙, 4.5 종료 segfault 재확인, 락 중 기즈모 숨기기)과 U5 에서 채택하지 않은 목록을 모음.
- 2026-12-21: 자식 시퀀스의 Time 트랙 (TODO 에서 옮김). 사용자 결정: 자식 내용만 느려진다 (UE 서브시퀀스 Play
  Rate), 부모 구간 길이는 고정하고 "Fit to the Child" 명령과 자식 끝 표시를 둔다, 시간 표를 캐시한다, scale 은
  루트와 자식 모두 `MIN_SCALE` 0.01 이상 (키를 자기 시간으로 읽으므로 0 은 영원히 멈춤이라 처음 고른 "0 허용"을
  바꿈), 오디오 pitch 도 맞춘다.
  - 런타임: `CineTimeWarp` (새 파일, 시계 <-> 시간 표, 구간 / ease 경계와 키 시간을 절점으로 중점 적분),
    `CineSequence.time_warp()` (지문으로 다시 만듦). 섹션 로컬 시간 = 자식 시계, `clip_in`은 시계 초 (다듬기 코드
    그대로). 평가기 `_scope_state` / `to_root` / `linear_local`이 워프를 거치고, 게이트 / hold 끝은 워프가 바뀌면 다시
    계산한다 (`_sync_warps`; 플레이어는 hold 목록을 시작 때 복사하지 않고 평가기에서 읽는다). `time_scale_at`은
    `CineTimeWarp.scale_of`. `ctx.speed` (play_rate x 루트 scale x 섹션 rate x 자식 scale), 오디오 pitch 가 따른다
    (루트 Time 트랙에서도 소리 속도가 맞게 됨).
  - 에디터: `preview.to_root`가 워프를 거침, 구간 메뉴 "Fit to the Child" (`cmd.fit_sub_to_child`), 타임라인의 자식
    끝 세로선 (`CineSubTrack.child_ends`).
  - 데모: 컷씬 C 오비트 샷에 Time 트랙 (0.4 ~ 1.2 초 0.5 배, 1.2 ~ 2.8 초 2 배: 시계 길이 3.7 초 그대로, 블렌드 시점
    같음). 골든 사례 `camera` 추가 (`demo/golden/camera.golden.json`). 데모 재생성 때 `character.tscn`,
    `demo_world.tscn`은 `unique_id`만 바뀌어 되돌림.
  - 시험: `tests/unit/test_time_warp.gd` (10 시험).
  - Checked: 4.7 / 4.5 모두 218 시험, 3077 검사, 0 실패. 골든 standard / pickup / camera PASS (두 버전). 4.5 의
    `--import`, 단위 시험, 골든 종료 코드 모두 0. Not checked: 실제 화면 (`CHECKLIST.md` 7-5).
- 2026-12-21: TODO 정리 (사용자 인터뷰). 사용자 결정: 배포는 Asset Library 까지 (D15, `cine_sequencer` 만), 4.5 종료
  segfault 는 다시 돌려 보고 깨끗하면 문서 정리, 락 중 기즈모 숨기기는 API 가 생길 때까지 그대로 (선택을 비우는
  우회는 사용자의 선택을 건드려 채택하지 않음).
  - 4.5 종료 segfault: `--import`, 단위 시험, `run_golden.gd`, `build_test_sequences.gd`, `build_demo.gd`,
    `validate_cli.gd`, `diff.gd` 모두 종료 코드 0 (4.5). 0단계부터 남아 있던 알려진 문제가 지금은 나지 않는다 (어느
    수정이 없앴는지는 확인하지 않음). 그래서
    RUNTIME 6, TOOLS 4.1, `cine_tools/README.md` 의 "4.5 는 결과 줄로 판정" 문장을 지움. 빌더가 4.5 형식으로 다시
    저장한 씬 / 시퀀스(`load_steps`, 빈 `removed_channels`)는 되돌림.
  - Asset Library 준비: `.gitattributes` (export-ignore 로 GitHub 소스 zip 을 `addons/cine_sequencer/` 만 남김.
    `git archive --worktree-attributes` 로 확인), `addons/cine_sequencer/icon.svg` 와 그것을 Godot 로 그린 256 px
    `.github/assetlib/icon.png` (Asset Library 아이콘 URL 용), `addons/cine_sequencer/LICENSE` (루트 사본: 업데이터는
    `addons/cine_sequencer/` 만 풀어서 루트 LICENSE 가 프로젝트에 들어가지 않았고, Asset Library 설치가 사용자의
    `res://LICENSE` 와 부딪히지 않게). release zip 은 루트 LICENSE 를 더 넣지 않는다. export 제외 필터에
    `icon.svg` 추가. 플러그인 README 에 "Installing" 과 Asset Library 갱신 절차, MANUAL 0 "설치".
  - Not done: Asset Library 등록 신청 자체 (사용자가 godotengine.org 에서. 필드는 플러그인 README "Updating").
- 2026-12-21: 후보 기능 인터뷰 (사용자 결정). `TODO.md` "후보 기능" 9개를 정리.
  - 채택 (TODO "남은 일"로): 조건부 트랙 / 구간 / 행 (UE 5.5 Conditions 와 같은 범위: 시간 분기가 아니라 켜고 끄기),
    Template Sequence 대신 지금의 Sub 위에 "바인딩 위에 얹기(`binding_map` 자동) + 값 배율", 경로 따라가기 트랙
    (걷기 사이클은 넣지 않음), 가져온 애니메이션 굽기 (카메라만이 아니라 노드 전반), 커브 필터 (오일러 + 스무딩).
  - 기각 (TODO "기각한 것"으로): 카메라 자동 전환, 시퀀스 디렉터, 어니언 스킨, 자막 트랙.
- 2026-12-21: 커브 필터 (TODO 채택 기능 1/5). 사용자 결정 (이번 세션 전체): 채택 5개를 모두 구현, 기능마다 커밋, 조건은
  플래그 여러 개의 AND, 경로 트랙 단위는 구간 옵션(비율 / 거리), 애니메이션 굽기에 Bone 트랙 추가.
  - 런타임: `CineCurveFilter` (새 파일): `unwrap`, `euler_filter` (YXZ 의 같은 회전 (180 - x, y + 180, z + 180) 중
    가까운 쪽), `smooth` (Gaussian / Butterworth 앞뒤 한 번, 범위 끝 고정) (RUNTIME 3.6).
  - 에디터: 커브 메뉴 "Euler Filter", "Smooth (Gaussian)..." (폭, 프레임), "Smooth (Butterworth)..." (cutoff, Hz),
    `Commands.euler_filter_keys` / `smooth_keys` / `angle_period` (EDITOR 10).
  - Checked: 4.7 / 4.5 모두 227 시험, 3129 검사, 0 실패 (새 파일 `test_curve_filters.gd` 9개). Not checked: 실제
    화면 (`CHECKLIST.md` F-1).
- 2026-12-21: 조건 (TODO 채택 기능 2/5, RUNTIME 4.9).
  - 런타임: `CineCondition` (새 파일, `{all: [{flag, invert}], every_frame}`, 글자 "a, !b"), `CineTrack.condition` /
    `row_conditions`, `CineSection.condition`, `CinePlayer.flags` / `flag_fn` / `refresh_conditions()`,
    `CineContext.flag()` (한 번 읽기는 `condition_cache`). 평가기: 트랙과 위 Sub / Shot 조건(`conditions_pass`), 활성
    구간 거르기(`live_active`), 자식 게이트(`gate_live`), hold 구간(`hold_live`), skip 이벤트. Camera Cut / Event 는
    `live_sections(ctx)`. 빌더 `CineBuilder.condition` / `row_condition`.
  - 에디터: 구간 / 트랙 / 하위 트랙 메뉴 "Condition..." / "Row Condition..." (대화상자 하나, `Commands.set_condition`
    / `set_row_condition`, 하위 트랙 삭제 때 아래 줄 조건이 따라 올라감, 트랙 복사에 조건 포함), 아웃라이너 이름 뒤
    "? a, !b", 구간 글자 앞 조건, View > Condition Flags (미리보기 플래그, 켜고 끄면 새 세션), 플래그로 꺼진 구간은
    어둡게.
  - 정한 것: 바인딩에는 조건을 두지 않는다 (트랙에). relative 구간의 기준값은 조건을 보지 않는다 (알려진 한계).
  - Checked: 4.7 / 4.5 모두 238 시험, 3175 검사, 0 실패 (새 파일 `test_conditions.gd` 11개). headless 에디터 프로브
    (조건 넣기, View 메뉴 플래그 항목과 토글, 대화상자, 행 메뉴, Undo) 확인 후 삭제. Not checked: 실제 화면
    (`CHECKLIST.md` F-2).
- 2026-12-21: 바인딩 위 서브시퀀스와 값 배율 (TODO 채택 기능 3/5, RUNTIME 5.1).
  - 런타임: Sub 트랙이 바인딩에도 (`master_ok`). 자식의 첫 바인딩이 그 바인딩 위에서 돈다 (평가기가 `binding_map`
    항목처럼 매핑, 명시 항목이 이김). Sub 구간 params `scale_loc` / `scale_rot` / `scale_scale` / `prop_scales`
    (중첩이면 곱, `ctx.value_scale`, `CineTrack.mix` 의 `k` / `around`). `CineSubTrack.template_binding` /
    `combined_scales` / `sub_tracks_of` (순환 검사, 미리보기 지문, 라이브 사본이 바인딩 Sub 도 봄). 빌더 `sub_on`.
  - 에디터: 바인딩 Add track 메뉴에 Subsequence, 검사 패널이 자식 바인딩 없음(경고) / 여러 개(info)를 알림.
  - 발견 -> 고침: Transform 트랙 기저가 `Basis(q).scaled(scl)` (부모 축 스케일)라 돌아간 노드의 불균일 스케일이 틀렸다
    (값 배율 시험이 앞 시험의 135도 회전을 이어받아 드러남). `Basis(q) * Basis.from_scale(scl)`. 회귀 시험 추가.
    골든 3 사례 PASS (균일 스케일뿐이라 영향 없음).
  - 정한 것: 값 배율은 상수 (키 애니메이션 안 함). 위치 / 회전 0 기준, 스케일 1 기준.
  - Checked: 4.7 / 4.5 모두 245 시험, 3198 검사, 0 실패 (새 파일 `test_template.gd` 7개); 골든 PASS; headless 에디터
    프로브 (바인딩 Add 메뉴의 Subsequence, 트랙 / 구간 / 시퀀스 지정, 미리보기에서 1 m 이동, 들어가기 / 나오기) 확인
    후 삭제. Not checked: 실제 화면 (`CHECKLIST.md` F-3).
- 2026-12-21: 경로 따라가기 트랙 (TODO 채택 기능 4/5, RUNTIME 3.7).
  - 런타임: `CinePathTrack` (새 파일 `tracks/path_track.gd`, 등록 이름 `Path`, 메뉴 "Path Follow", 순서 -100). 구간
    `units` 는 사용자 결정대로 구간 옵션 (ratio / meters), `orient` path / yaw / keep, `face` -z / +z, 채널 position /
    offset / turn. `speed_property` 에 경로 속도(m/s, position 채널 기울기 x 길이, 순수 함수) x `speed_scale`. 블렌드
    기준은 같은 바인딩 Transform 트랙이 활성이면 그 값, 아니면 캡처값. 빌더 `path_follow`.
  - 정한 것: 걷기 사이클은 넣지 않는다 (속도 속성으로 프로젝트 애니메이션에 넘김). 경로 노드의 씬 위치를 쓰고 origin 은
    적용하지 않는다. 에디터 기본 orient 는 yaw (캐릭터).
  - Checked: 4.7 / 4.5 모두 전체 252 시험 3219 검사 0 실패, 그 뒤 더한 `test_path.gd` 의 편집기 기본값 시험까지 8개 통과 (새 파일 `test_path.gd`). Not checked: 실제 화면 (`CHECKLIST.md` F-4).
- 2026-12-21: 가져온 애니메이션 굽기와 Bone 트랙 (TODO 채택 기능 5/5, RUNTIME 3.8, EDITOR 10.2). 채택 기능 5개 끝.
  - 에디터: `Commands.bake_animation` (노드 transform -> Transform 트랙, 뼈 -> Bone 트랙, 값 / 베지어 / 블렌드 셰이프 ->
    Property 트랙, 아래 노드는 자식 바인딩, undo 한 번), 바인딩 행 메뉴 "Bake Animation" (+ "Reduce Keys").
  - 런타임: `CineBoneTrack` (새 파일 `tracks/bone_track.gd`, 등록 이름 `Bone`). 사용자 결정대로 뼈도 굽는다.
  - 정한 것: 시작은 플레이헤드, 시퀀스 fps 로 샘플, 회전은 굽는 중 오일러 필터, 키 줄이기 허용 오차 0.001. 메서드 /
    오디오 / 애니메이션 트랙과 바인딩 노드 바깥은 건너뛰고 보고. 원래 AnimationPlayer 는 건드리지 않는다.
  - Checked: 4.7 / 4.5 모두 257 시험 3273 검사 0 실패 (새 파일 `test_bake_anim.gd` 4개), 골든 통과. 헤드리스 에디터
    프로브 (두 버전): 메뉴 항목, 굽기, 자식 바인딩, 키 줄이기, undo. Not checked: 실제 FBX / glTF 화면 (`CHECKLIST.md` F-5).
- 2026-12-22: 아웃라이너 폴더 확장 (EDITOR 4).
  - `folders` 의 사전을 `CineFolder` 리소스로 (새 파일 `runtime/cine_folder.gd`): 핀 / 잠금 / 이름 / undo 를 바인딩과 같은
    경로로 처리하려고. 예전 형식은 `migrate()` 가 변환한다. 이전 버전 플러그인은 폴더가 든 새 파일을 못 연다.
  - 사용자 결정: 중첩 지원, 마스터 트랙도 담음 (Camera Cut 제외), 잠금 / enable 은 폴더 자체 상태로 상속. enable 은 런타임에도
    적용. 드래그 앤 드롭, 열림 / 닫힘 아이콘, 색상 선택기.
  - Checked: 4.7 / 4.5 모두 266 시험 3351 검사 0 실패, 골든 PASS, headless 에디터 프로브 (메뉴, 색상 선택기, undo).
    Not checked: 실제 화면 (`CHECKLIST.md` 8-2).
- 2026-12-22: 노드 자신의 클래스 행을 없애고 그 그룹을 바인딩 바로 아래로, "+" 버튼은 평소 흐리게 (EDITOR 4, 사용자 요청).
  루트 `CLAUDE.md` 추가. Checked: 4.7 / 4.5 모두 268 시험 3363 검사 0 실패, 골든 PASS. Not checked: 실제 화면
  (`CHECKLIST.md` F-6).
- 2026-12-22: 아웃라이너 / 마커 / 컷 메뉴 개선 (사용자 요청, EDITOR 3 ~ 5, RUNTIME 3.3).
  - 아웃라이너: 버튼은 선택한 노드 계열에만, Master 묶음 행 제거 (Camera Cut 포함 마스터 트랙도 폴더에. 앞 결정 "Camera Cut
    제외" 를 뒤집음), 하위 트랙 이름 (`settings.lane_names`), Add 메뉴 "Bind <노드>".
  - 런타임: Empty (스폰한 자식을 그 노드 아래에), `CineBinding.runtime_bound`, 미리보기 폴더 노드.
  - 마커: 룰러 맨 위 깃발, 그룹과 숨김 (새 파일 `editor/markers_popup.gd`), 룰러 우클릭 추가. Add 메뉴의 마커 항목 제거.
  - 타임라인: 우클릭이 프레임을 선택 (흰 선), "Key here" 는 "Add <트랙> at Frame N" 으로. 컷 추가는 앞 컷을 잘라 잇는다. 컷의
    카메라를 메뉴에서 고름 (씬의 `CineCamera` 는 바인딩까지).
  - 사용자 결정: 폴더 노드와 Empty 에는 시퀀스가 만든 노드만 넣는다. 마커 그룹 숨김은 에디터 표시만 (게이트는 동작).
  - 정한 것: UI 문구는 다른 메뉴와 같이 영어. 이전 버전 플러그인은 `runtime_bound` 를 몰라 lookup 으로 찾는다.
  - 발견 -> 고침: Spawn 트랙이 부모가 트리 밖일 때 자식을 다시 붙이려 했다. Empty 를 움직이면 안의 노드가 auto key 되던 것을 막음.
  - Checked: 4.7 / 4.5 모두 282 시험 3444 검사 0 실패 (새 파일 `test_markers.gd`), 골든 PASS, headless 에디터 프로브 (메뉴, 바인딩, 폴더 노드,
    컷과 카메라, 마커 그룹, undo), 화면 캡처.
    Not checked: 실제 마우스 조작 (`CHECKLIST.md` F-7, F-8).
- 2026-12-22: 추가하면 선택, 프레임 클릭, 카메라 Shake, 노드 타입 (사용자 요청, EDITOR 4 / 5, CAMERA 5.4, RUNTIME 6.4).
  - 노드나 트랙을 추가 / 붙여넣기 / 복제하면 그 행이 선택된다. Empty 는 이름을 Empty Node 로, 아이콘은 늘 흰 원.
  - 타임라인 왼쪽 클릭은 프레임 선택 (흰 선), 스크럽은 플레이헤드의 오각형이나 선을 끌 때만 (커브 창도). 마커 이름은 깃발 오른쪽.
  - Shake 는 카메라 바인딩의 트랙이다. 진동도 컷 블렌드를 따라간다. `CineBuilder.shake()` 의 첫 인자가 카메라가 되었다.
  - 새 확장 API `CineNodeType` (새 파일 `runtime/cine_node_type.gd`), `CineRegistry.register_node`, 예 `demo/nodes/`.
  - 사용자 결정: 노드 타입은 정의 클래스 상속. 마스터 Shake 지원 제거 (변환 없음, 검사가 경고). Empty Node 는 한 항목 + 하위 메뉴
    4종. 고른 프레임은 우클릭 메뉴에만 쓰고 단축키는 플레이헤드 기준.
  - Checked: 4.7 / 4.5 모두 290 시험 3497 검사 0 실패 (새 파일 `test_node_types.gd`), 골든 PASS, headless 에디터 프로브 두 버전
    (메뉴, 아이콘, 추가 후 선택), 타임라인 화면 캡처 (4.7). Not checked: 실제 마우스 조작 (`CHECKLIST.md` F-9).
  - 발견 (고치지 않음, 이번 변경과 무관): 4.5 에서 `demo_world.tscn -- --quit` 가 종료 때 segfault. 변경 전 / 후 각각 50번 중 50번.
    2026-12-21 의 "나지 않았다" 와 다르다. 재생과 기록은 끝난 뒤라 골든 판정에는 영향이 없다 (`TODO.md`).
  - 골든을 4.7 과 4.5 로 동시에 돌리면 같은 `user://golden_run` 을 써서 실패할 수 있다. 차례로 돌린다.
- 2026-12-22: 에디터 성능과 예외 처리 (사용자 요청, EDITOR 8.1).
  - 행 순서 변경의 끊김: 원인은 편집마다 시퀀스 전체를 글자로 바꿔 비교하던 `Commands._same`, 순서만 바뀌어도 새로 시작하던
    미리보기 세션, 편집마다 두 번 하던 화면 갱신. 노드 100개에서 약 1,600 -> 25 ms, 300개에서 약 4,450 -> 45 ms (편집 호출).
  - 그리기, 키 찾기, 선택, 스냅: 보이는 행만 보고 이분 탐색 / 해시로. 키 6,000개가 보일 때 타임라인 그리기 약 120 -> 25 ms.
  - `CinePlayer.reorder()` (새 함수): 세션을 유지한 채 순서만 받아들인다.
  - 무작위 조작 시험에서 나온 오류를 고침: 밖에서 해제된 노드, 드래그 중 undo / 닫기, 다른 종류의 행 위에 놓기, 시퀀스를
    닫은 뒤의 인스펙터, 지난 행 번호.
  - 에디터 종료 때의 크래시 (4.5): 컷 썸네일이 화면 그리기를 `await` 한 채 끝나면 씬의 World3D 와 시퀀스가 남았다. 신호 연결로
    바꾸고 나갈 때 끊는다.
  - 남은 것: 엔진이 가끔 출력하는 `local_vector.h` "Index p_pos ... out of bounds" (아래 항목에서 해결). 키가 아주 많은 화면의 그리기는 아직 한 프레임을 넘는다.
  - Checked: 4.7 / 4.5 모두 300 시험 4503 검사 0 실패 (새 파일 `test_editor_perf.gd`), 골든 PASS, headless 에디터에서 무작위
    조작 40초씩 (4.7 시드 여러 개, 4.5 하나). Not checked: 실제 화면과 마우스 (`CHECKLIST.md` F-10).
- 2026-12-22: 에디터를 닫을 때마다 나오던 "Pilot off" 로그 수정 (사용자 요청).
  - 원인: 종료 때 `viewport_lock.gd` `shutdown()` 이 Pilot 상태와 관계없이 `set_pilot(false)` 를 불렀고 그때마다 출력했다.
    headless `--import` / `--export-*` 에서도 나왔다. 이제 켜져 있던 Pilot 을 끌 때만 출력한다.
  - Checked: 4.7 / 4.5 모두 301 시험 4507 검사 0 실패, headless `--import` (4.5) 에서 로그 없음. 골든은 돌리지 않음 (재생과 무관).
    Not checked: 실제 에디터에서 Pilot 켜고 끄기.
- 2026-12-22: Scene 독 크래시, 인스펙터 지연, 데모 종료 크래시 (사용자 요청, EDITOR 8.1).
  - 앞 항목의 "Index p_pos" 는 Godot 4.6 / 4.7 의 `Tree.create_item` 버그다 (행이 있는 부모의 0번에 행을 넣으면 캐시가 깨짐, 4.5 에는
    없고 4.8 에서 고쳐짐). `_CinePreview`의 0번을 숨은 노드가 차지하게 해서 피한다. 세션 재시작 반복 시험에서 182, 232 -> 0건.
  - 발견 -> 고침: 미리보기 노드를 Scene 독에서 지우고 바로 다시 올릴 때 에디터가 죽었다 (4.7, 힙 손상). 세션 재시작을 몰아서 하는
    시험에서 15번 중 5번, 고친 뒤 54번 중 0번. 변화가 멎고 0.15초 (다섯 프레임 이상) 뒤에 올린다 (Scene 독 표시는 유지).
  - 인스펙터: 드래그 중 값 칸만 매 프레임 갱신한다 (전체를 다시 만들지 않음). 키를 끄는 동안 옛 시간의 키를 찾아 값이 나오지
    않던 것도 고쳤다.
  - 데모: `demo_world.gd`의 `_exit_tree`에서 `CineRegistry.clear()`. 4.5 의 종료 segfault 가 없어졌다 (`--quit`, 엔진 종료, 씬 전환
    각 3번, 전에는 모두 segfault).
  - Checked: 4.7 / 4.5 모두 303 시험 4521 검사 0 실패, 골든 PASS, headless 에디터에서 무작위 조작 (4.7 시드 넷, 4.5 하나, 오류 0),
    저장한 씬 파일에 미리보기 노드 없음.
    Not checked: 실제 화면과 마우스 (`CHECKLIST.md` F-10).
- 2026-12-28: C# 프로젝트에서 구간 / 키 / 마커를 선택한 뒤 에디터를 닫으면 죽던 문제 (종료 코드 139) 수정 (EDITOR 8.2).
  - 원인: .NET 에디터는 인스펙터에 뜬 객체를 C# 래퍼로 쥐고 GDScript 가 끝난 뒤에 놓는다. 그때 해제되는 인스펙터 프록시의
    람다(`on_keys_moved`)가 이미 해제된 `panel.gd`를 읽었다. 플러그인 없이 람다 하나를 쥔 `RefCounted`를 인스펙터에 띄우기만
    해도 같게 죽으므로 결함 자체는 엔진에 있다. 일반(.NET 이 아닌) 에디터에서는 나지 않는다.
  - 수정: `KeyInspector.release()` (새 함수), `panel.gd` `shutdown()`에서 호출.
  - Checked: 4.7.2 .NET 의 headless 에디터 프로브에서 구간, 프로젝트 트랙의 구간, 키, 마커, 선택한 뒤 플러그인만 끄고 종료를
    5번씩, 25번 모두 종료 코드 0. 고치기 전에는 같은 프로브가 모두 139. 4.7 / 4.5 / 4.7.2 .NET 모두 304 시험 4560 검사 0 실패.
    골든은 돌리지 않음 (재생과 무관). Not checked: 창을 띄운 실제 에디터 (`CHECKLIST.md` F-10).
- 2026-12-28: 시퀀스 파일 전용 처리 (사용자 요청, EDITOR 2.1).
  - 전용 아이콘, 인스펙터 머리 (요약, 열기 버튼), FileSystem 우클릭 메뉴, 시퀀스만 나오는 Open 목록. 더블클릭할 때 저장된 씬이
    다르면 묻는다. 만들기와 사본 저장에서 `.res` 도 쓸 수 있다. 새 파일: `editor/sequence_files.gd`, `sequence_inspector.gd`,
    `sequence_picker.gd`, `file_menu.gd`, `cine_sequence.svg`.
  - 사용자 결정: `CineSequence` 상속은 지원하지 않는다 (D11 유지). 기본 형식은 `.tres`, 전용 확장자는 두지 않는다.
  - 발견: Godot 4.7 의 Quick Open 은 UID 가 없는 파일을 뺀다. 그래서 Open 목록은 엔진 창 대신 직접 만들었다.
  - Checked: 4.7 / 4.5 모두 308 시험 4599 검사 0 실패 (새 파일 `test_sequence_files.gd`), 골든 PASS (4.7), headless 에디터 프로브 두
    버전 (더블클릭, 질문의 두 답, 인스펙터 버튼, `.res` 만들기와 저장, 목록, 메뉴 콜백).
    Not checked: 실제 화면과 마우스 (`CHECKLIST.md` F-11).
- 2026-12-28: 끝 동작, 역재생, 양방향 게이트 설계 (RUNTIME 7.3, 사용자 요청: 설계만). 코드는 바꾸지 않았다.
  - 계기: UE / Unity 의 카메라 없는 시퀀스(문, 장치, 배경 연출) 검토. 컷이 없는 재생은 이미 되고, 부족한 것은 재생 제어였다.
  - 사용자 결정: D16, D17. "역방향이면 게이트 무시" 안은 채택하지 않음.
  - Not checked: 구현과 시험 없음 (`TODO.md`).
- 2026-12-28: 컴포넌트 규약 설계 (RUNTIME 6.5, 사용자 요청: 설계만). 코드는 바꾸지 않았다.
  - 계기: UE 처럼 시퀀스는 값만 편집하고 실제 동작은 컴포넌트가 맡는 구조를 여러 프로젝트에서 쓰기 위해.
  - 사용자 결정: D18, D19, D20.
  - 발견: 본을 쓴 프레임에는 `BoneAttachment3D`가 이전 위치를 준다. 지금의 Attach 소켓에도 해당한다 (다음 항목에서 고침).
  - Checked: 4.7 / 4.5 headless 프로브 (트리에 들어갈 때 `_process`가 다시 켜짐). Not checked: 구현과 시험 없음.
- 2026-12-28: 끝 동작, 역재생, 양방향 게이트 구현 (RUNTIME 7.3, D16, D17, 사용자 요청).
  - 새 API: `CineSequence.end_mode`, `CineMarker.pass_condition`, `CinePlayer`의 `end_mode`, `play_reverse()`, `reverse()`,
    `is_reversed()`, `is_holding_end()`, `looped`. `CineBuilder.marker()`에 `pass_when`. 데모 `demo/world/door_world.tscn` (문).
  - `CinePlayer.advance()`를 다시 썼다: 한 프레임을 게이트와 끝에서 나눠 평가한다. 정방향에서 달라진 것: 한 프레임에 게이트가
    여럿이면 목록 순서가 아니라 가까운 것에서 멈춘다. 시퀀스의 끝에 있는 루프 게이트도 반복한다. `loop_from`이 자기 시각
    이후인 루프 게이트는 일반 게이트처럼 멈춘다. `play()`는 멈춘 세션에서 먼저 연 게이트를 다시 닫는다.
  - 정한 것 (설계에 없던 것, 7.3 에 적음): `looped`의 시점, 길이 0, 한 프레임의 반복 한도, 역방향 `skip()`의 키, 루프 게이트
    안에서 방향을 바꿀 때, 부르자마자 끝나는 재생의 `finished`는 프레임 끝에.
  - 발견 (고치지 않음): 정방향에서 자식 구간 끝의 Event 키가 빠진다 (`TODO.md`).
  - Checked: 4.7 / 4.5 모두 339 시험 5729 검사 0 실패 (새 파일 `test_end_modes.gd`), 골든 PASS (4.7), headless 에디터 프로브 두 버전
    (fps 메뉴로 끝 동작 바꾸기, 게이트 플래그, Hold 시퀀스의 미리보기), 문 데모 실행과 화면 캡처 (4.7).
    Not checked: 실제 마우스 / 키 조작과 소리 (`CHECKLIST.md` F-12).
- 2026-12-28: 본 위의 소켓이 한 프레임 늦던 문제 수정 (RUNTIME 3.5 "본 위의 소켓", 사용자 요청).
  - Attach 와 카메라 리그의 대상 (Look-at, Orbit, Framing, 컷의 arc). 본에 직접 붙은 카메라는 그대로 (`TODO.md`).
  - 발견: 처음 생각한 `force_update_all_bone_transforms()`는 부착 노드를 움직이지 않는다. 스켈레톤에 갱신 알림을 보내야 한다.
  - Checked: 새 시험 `test_sockets.gd` (고치기 전 9개 중 8개 실패), 4.7 / 4.5 모두 348 시험 5744 검사 0 실패 (작업 중이던 RUNTIME 7.3 의
    코드 포함), 골든 PASS (4.7). Not checked: 실제 캐릭터의 화면.
- 2026-12-28: AnimationTree 트랙, 클립 블렌드, 본 이름 소켓 설계 (RUNTIME 3.9 ~ 3.11, 사용자 요청: 추후 설계로). 구현하지 않았다.
  - Checked: 4.7 / 4.5 headless 프로브 (블렌드 트리의 seek 와 섞기, 상태 머신을 처음부터 다시 돌린 결과).
- 2026-12-28: `TODO.md` "남은 일"에 순번. 자식 시퀀스의 Event 키 경계 수정 (사용자 요청, RUNTIME 5, 7.3).
  - 정방향에서 자식 구간 끝의 키가 빠지던 것. 프로브에서 나온 셋도 고쳤다 (사용자 결정: 4개 모두): 반복 구간에 들어갈 때 자식
    끝의 키가 잘못 나옴, 반복하는 자식 안의 자식에서 양 끝의 키가 빠지고 `reverse` 키가 두 번 나옴, 역방향에서 구간을 벗어난
    프레임에 Repeater 가 한 번 더 나옴.
  - `_scope_state`의 `leaving` / `wrapped`를 없애고 지나간 시간의 조각 목록(`_scope_steps`)으로 바꿨다. 기존 시퀀스에서도 빠지던
    키가 나오고 잘못 나오던 키가 안 나온다.
  - 정한 것: 반복 횟수가 구간에 딱 맞으면 끝에서 다음 회차의 0 은 나오지 않는다. 역방향 시험 하나의 기대값(3회 반복에 0 의 키가
    4번)을 3번으로 고쳤다. seek 의 `on_scrub` 키도 같은 규칙을 따른다.
  - 발견 (고치지 않음): `skip()`과 Haptic 키의 같은 종류의 문제 (`TODO.md` 10, 11).
- 2026-12-28: 컴포넌트 규약 구현 (RUNTIME 6.5, D18 ~ D20, 사용자 요청).
  - 새 파일 `runtime/cine_components.gd`. Check 의 컴포넌트 항목 (CLI 포함), 데모 `demo/character/gaze.gd` (duet 의 친구가 두리번거림).
  - 정한 것 (설계에 없던 것, 6.5 에 적음): 트리 밖이거나 준비되지 않은 노드는 부르지 않음, 자식의 `loop` 경계는 `snap`이 아님,
    갱신된 적 없는 컴포넌트는 끝날 때도 건드리지 않음, 닫는 중의 `stop()`은 무시.
  - Checked (위 항목 포함): 4.7 / 4.5 모두 364 시험 5886 검사 0 실패 (새 파일 `test_components.gd`), 골든 PASS (4.7, 세 경우), 데모 duet
    실행 (4.7), headless 에디터 프로브 (4.7: 미리보기에서 고개가 돌고, 저장한 씬에 출력이 없고, 닫으면 돌아옴).
    Not checked: 실제 화면 (`CHECKLIST.md` F-14), 4.5 에디터, C# 컴포넌트.
- 2026-12-28: 자식 시퀀스의 `skip()`과 Haptic 키 (`TODO.md` 10, 11, 사용자 요청, RUNTIME 5, 7.1).
  - `skip()`은 구간이 재생하지 않는 자식 부분(`clip_in` 앞, 구간 끝 뒤)의 `on_skip` 키를 내지 않는다. 반복 구간은 회차마다 낸다
    (전에는 한 번): 재생한 것과 개수와 순서가 같다. 자식 키의 순서는 그 회차의 루트 시간으로 정한다 (`_step_to_root`).
  - Haptic 키도 Event 와 같은 조각으로 낸다. 구간 끝과 반복 경계의 키가 빠지지 않는다.
  - 발견 -> 고침: Haptic 키가 구간과 하위 트랙의 조건(4.9)을 보지 않았다.
  - Checked: 4.7 / 4.5 모두 366 시험 5937 검사 0 실패, 골든 PASS (4.7, 세 경우). Not checked: 실제 패드의 진동.
- 2026-12-28: AnimationTree 트랙, 클립 블렌드, 본 이름 소켓, 본 위의 카메라 (`TODO.md` 5 ~ 8, 사용자 요청, RUNTIME 3.5, 3.9 ~ 3.11).
  - 사용자 결정: D21, D22.
  - 새 파일 `runtime/cine_anim_pose.gd`, `runtime/tracks/anim_tree_track.gd`. 새 API: `CineBuilder.anim_tree()`, `SectionHandle.travel()` /
    `oneshot()`, 소켓의 `bone`, `CineAnimPlayerTrack.blend`.
  - 설계와 달라진 것: 씬의 AnimationTree 를 되감지 않고 같은 `tree_root`로 따로 만든 트리를 돌린다. 블렌드 트리는 seek 때도 메서드
    트랙을 부르므로 만든 트리에서는 끈다. `RESET`이 없는 값은 0 이 아니라 재생 전의 값과 섞는다.
  - 8번 확인 결과: 본에 붙은 카메라는 실제로 이전 자리를 읽고 있었다 (고치기 전 코드에서 새 시험이 실패). 고쳤다.
  - 같이 고친 것: Animation Player 트랙의 RESTORE 와 미리보기 닫기가 자세를 되돌리지 않던 것. Attach 구간의 필드가 인스펙터에 없던
    것. Check 가 트랙의 검증에 씬의 노드를 넘기지 않아 Bone 트랙의 없는 본 경고 등이 나오지 않던 것.
  - 발견 (고치지 않음): 트리 리소스를 고친 것은 시퀀스를 다시 열어야 보인다 (`TODO.md` 12).
  - Checked: 4.7 / 4.5 모두 404 시험 6401 검사 0 실패 (새 파일 `test_anim_blend.gd`, `test_anim_tree.gd`, `test_anim_editor.gd`), 골든 PASS
    (4.7), headless 에디터 프로브 두 버전 (스크럽, 인스펙터 목록, 저장한 씬에 남는 값 없음, 닫으면 복구).
    Not checked: 실제 캐릭터의 화면과 마우스 조작 (`CHECKLIST.md` F-15 ~ F-17).
