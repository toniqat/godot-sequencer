# 개발 계획: Godot 컷씬 시퀀서

UE5 레벨 시퀀스 에디터 / Unity Timeline 방식으로 컷씬을 만드는 Godot 에디터 플러그인을 만들고, 첫 적용 대상인
PressTurn(`C:\Project\PressTurn-godot`)의 코드 컷씬을 그 플러그인으로 옮기는 계획입니다. 다른 세션의 Claude Code가
이 폴더만 보고 이어서 작업할 수 있게 썼습니다.

작성일: 2026-12-17 (PressTurn 저장소의 `docs/TODO_SEQ.md`에서 시작해 이 저장소로 옮김. 원본은
`archive/TODO_SEQ_original.md`)

## 문서 지도

| 파일 | 내용 | 읽는 시점 |
|---|---|---|
| `README.md` (이 파일) | 확정된 결정, 저장소 구성, 작업 규칙, 열린 질문, 진행 기록 | 항상 먼저 |
| `ROADMAP.md` | 단계별 할 일과 완료 기준 (체크박스) | 항상. 지금 단계만 자세히 |
| `DESIGN_RUNTIME.md` | 데이터 모델, 평가 원칙, 바인딩, `CinePlayer`, 확장 API, 빌더, export | 런타임 / 트랙 작업 전 |
| `DESIGN_CAMERA.md` | 컷, 블렌드, 리그(레일 / 오빗 / 프레이밍 / 룩앳), 노이즈, 쉐이크, 임펄스 | 카메라 작업 전 |
| `DESIGN_EDITOR.md` | 패널, 타임라인, 커브, 뷰포트 락 / Pilot, 미리보기 상태 복구, 편의 기능 | 에디터 UI 작업 전 |
| `TOOLS.md` | 별도 애드온 `cine_tools`: Take Recorder, 골든 테스트, 라이브 링크 | 도구 작업, 컷씬 이전 전 |
| `PROJECT.md` | PressTurn 전용 트랙과 어댑터 (`src/cutscene/`), `@tool` 범위 | 프로젝트 트랙 작업 전 |
| `MIGRATION.md` | 옮길 컷씬 목록, 이전 절차, 컷씬별 메모와 완료 기준 | 컷씬 이전 때 |

같은 내용을 두 문서에 쓰지 않습니다. `ROADMAP.md`는 "무엇을"만 쓰고 "어떻게"는 설계 문서의 절을 가리킵니다
(예: `(RUNTIME 4.2)`).

## 확정된 결정 (사용자)

| # | 결정 | 날짜 |
|---|---|---|
| D1 | **범용 플러그인.** 플러그인은 게임 코드(`src/`)를 전혀 모른다. 프로젝트 전용 기능은 확장 API로 프로젝트가 등록한다 | 2026-12-17 |
| D2 | **기존 코드 컷씬을 전부 옮긴다.** 목적은 사용자(UE5 시퀀서 경험이 있는 콘텐츠 기획자)가 에디터에서 타이밍, 카메라, 커브를 직접 미세 조정하는 것 | 2026-12-17 |
| D3 | **카메라 미리보기는 에디터 3D 뷰포트를 컷 카메라에 고정**한다 (UE 카메라 락 / Pilot). 별도 미리보기 창은 대체안 | 2026-12-17 |
| D4 | **개발 전용 도구는 별도 애드온 `addons/cine_tools`.** Take Recorder, 골든 테스트, 라이브 링크. 코어(`cine_sequencer`)에만 의존하고 통째로 export에서 빠진다. 코어는 녹화용 훅을 공개 API로 연다 | 2026-12-17 |
| D5 | **카메라 확장은 전부 코어.** 프레이밍 카메라(화면 지정 위치 유지), 레일 / 오빗 리그, 노이즈 프리셋, 임펄스 쉐이크를 플러그인 안에 범용으로 구현한다. 프레이밍 솔버는 새로 짠다 (PressTurn 전투 카메라 `camera_rig.gd`는 그대로 두고 참고만 한다) | 2026-12-17 |
| D6 | **편의 기능 4묶음을 로드맵에 넣는다.** 편집 편의(분할 / 트림 / 리플, 키 시간 스케일, 폴더, Solo / Lock, 검색), Motion Trail + 가이드, Takes + 컷 썸네일, 검증 패널 + 영상 렌더 | 2026-12-17 |
| D7 | **수직 슬라이스 먼저.** 런타임 코어 직후 UI 없이 CD 플레이어, 웨이크 컷씬을 코드 빌더로 옮겨 데이터 모델을 검증한 뒤 타임라인 UI를 만든다 | 2026-12-17 |
| D8 | **플러그인은 별도 공개 저장소** `godot-sequencer` (`C:\Project\godot-sequencer`, GitHub public)에서 개발한다. 계획 문서도 이 저장소에 둔다 | 2026-12-17 |

## 저장소 구성

```
godot-sequencer/                 (이 저장소, 공개)
  README.md                      영어. 저장소 소개
  docs/                          계획 문서 (한국어)
  project.godot                  플러그인 개발 / 시험용 Godot 프로젝트 (0단계에서 추가)
  addons/
    cine_sequencer/              코어. runtime/ 는 게임에 들어간다, editor/ 는 에디터 전용
    cine_tools/                  개발 전용 (D4). cine_sequencer 에만 의존. export 에서 통째로 제외
  tests/                         headless 단위 시험, 시험용 씬과 시퀀스

PressTurn-godot/                 (게임 저장소)
  addons/cine_sequencer/, addons/cine_tools/   이 저장소의 애드온 (가져오는 방법은 열린 질문)
  src/cutscene/                  PressTurn 전용 트랙, 어댑터, 등록 (PROJECT.md)
  assets/cutscenes/              시퀀스 에셋 (.tres), 스포너블 템플릿, 노이즈 / 쉐이크 프리셋
  tools/cutscene/                컷씬별 빌더 스크립트, 골든 덤프
```

의존 방향: `src/cutscene` -> `cine_sequencer` <- `cine_tools`. 반대 방향 참조는 금지입니다.
`cine_sequencer`는 `cine_tools`도 게임 코드도 모릅니다.

공개 저장소이므로 플러그인 코드와 `addons/` 아래 문서에는 PressTurn 고유 내용을 넣지 않습니다. PressTurn 관련
내용은 `docs/PROJECT.md`, `docs/MIGRATION.md`에만 둡니다.

## 작업 규칙 (다른 세션용)

- 시작 전에 이 파일과 `ROADMAP.md`를 읽는다. 그다음 지금 단계가 가리키는 설계 문서를 읽는다.
- 게임 저장소에서 작업할 때는 그쪽 루트 `CLAUDE.md`와 `addons/README.md`도 읽는다. 옮길 컷씬은 해당 소스 파일 상단
  주석과 `MIGRATION.md`의 그 컷씬 절을 먼저 읽는다.
- 코드, 주석, 폴더 `README.md`, 저장소 루트 `README.md`는 영어. 이 `docs/` 폴더만 한국어.
- 글에 em dash를 쓰지 않는다.
- 파일을 추가 / 수정하면 그 폴더의 `README.md`를 갱신한다. 게임 저장소는 구조가 바뀌면 루트 `CLAUDE.md` 기능 표도.
- 스크립트 문법 검사: `<godot console exe> --headless --path . --check-only -s res://<file>.gd` (`class_name` 추가
  후에는 `--headless --path . --import` 한 번).
- `addons/cine_sequencer/editor/`와 `addons/cine_tools/`의 스크립트에는 `class_name`을 쓰지 않는다 (RUNTIME 9).
- 커밋과 push 는 사용자가 요청할 때만.
- 단계마다 "완료 기준"을 실제로 확인하고 체크한다. 확인 못 한 것은 체크하지 않고 이유를 진행 기록에 적는다.
- 설계를 바꾸면 해당 설계 문서를 고치고, 진행 기록에 "무엇을 왜 바꿨는지" 한 줄 남긴다. 사용자 결정(D1 ~ D8)을
  뒤집어야 하면 먼저 사용자에게 묻는다.
- 컷씬을 옮길 때 숫자를 조정하지 않는다. 처음엔 옛 코드와 똑같이 재생되게 만들고, 미세 조정은 사용자가 한다.

## 열린 질문 (진행 중 사용자에게 확인)

- **게임 저장소가 애드온을 가져오는 방법.** 후보: (a) 디렉터리 정션 / 심볼릭 링크(`PressTurn-godot/addons/cine_*` ->
  이 저장소. 개발 중 편집이 바로 반영되지만 PC마다 설정 필요, 게임 저장소에는 커밋되지 않음), (b) git submodule
  (저장소 전체가 들어오므로 `addons/`만 쓰려면 경로 조정 필요), (c) 복사 스크립트(릴리스 태그를 복사해 게임 저장소에
  커밋. 가장 단순하고 빌드가 재현되지만 수동 동기화). 권장: 개발 중 (a), 안정되면 (c). 0단계에서 확정.
- 라이선스. 공개 저장소지만 아직 라이선스 파일이 없다 (없으면 타인은 사용 권한이 없다).
- 시퀀스 에셋 위치를 게임 저장소의 `assets/cutscenes/`로 할지.
- 단축키를 UE와 얼마나 맞출지 (EDITOR 13의 표가 초안).
- 오디오를 시퀀서에서 어디까지 다룰지. 지금 계획은 Audio 트랙을 9단계로 미룸.
- 0단계 결과 `Humanoid` 의존 사슬을 `@tool`로 만드는 범위가 크면, 에디터 미리보기 전용 경량 경로로 갈지 (PROJECT 2).
- 지원할 Godot 최소 버전 (개발은 4.7.2 기준).

## 진행 기록

(날짜, 단계, 한 일, 확인 결과 / 막힌 것. 최신이 아래.)

- 2026-12-17: 계획 문서 작성 (PressTurn `docs/TODO_SEQ.md`). 결정 D1 ~ D3 확정.
- 2026-12-17: 계획 검토 후 문서 분리. 보충: 액터 어댑터와 미리보기 대역, Blend from current, Gate 마커, 이징 프리셋
  키, 믹서형 트랙 API, 비결정 요소 정책, 골든 테스트, Pilot 우선. 결정 D4 ~ D7 확정. 로드맵을 수직 슬라이스 순서로
  재배치.
- 2026-12-17: 저장소 `godot-sequencer` 생성 (D8), 계획 문서를 이 저장소 `docs/`로 이동.
