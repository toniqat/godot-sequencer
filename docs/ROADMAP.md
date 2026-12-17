# ROADMAP: 단계별 할 일

수직 슬라이스 순서입니다 (결정 D7): 런타임 코어 -> 도구 -> UI 없이 컷씬 2개 이전 -> 타임라인 UI -> 카메라 ->
나머지 이전 -> 커브 -> 서브시퀀스 -> 다듬기.

- 각 단계는 앞 단계의 완료 기준을 채운 뒤 진행한다.
- 괄호 안은 설계 문서의 절 (RUNTIME = `DESIGN_RUNTIME.md`, CAMERA, EDITOR, TOOLS, PROJECT, MIGRATION).
- 단계가 끝나면 체크하고 `README.md` 진행 기록에 한 줄. 확인 못 한 항목은 체크하지 않고 이유를 적는다.
- 표시: [P] = 플러그인 저장소(`godot-sequencer`), [G] = 게임 저장소(PressTurn).

## 0단계: 스파이크 (막히는 API 확인)

만들기 전에 불확실한 것을 작게 시험한다. 결과에 따라 뒤 단계 설계를 고친다.

- [ ] [P] 저장소 뼈대: `addons/cine_sequencer/`, `addons/cine_tools/`, 시험용 Godot 프로젝트(`project.godot`),
      게임 저장소에서 애드온을 쓰는 방법 결정 (`README.md` 열린 질문)
- [ ] [P] 하단 패널 플러그인 뼈대, `CineSequence` 리소스 선택 시 열림 (EDITOR 2)
- [ ] [P] 뷰포트 Pilot: 에디터 카메라 transform 을 노드에 매 프레임 쓰기 (EDITOR 9.1)
- [ ] [P] 뷰포트 Lock 후보 A / B / C / D 시험, 채택 방식 기록 (EDITOR 9.2). 락 중 기즈모 / 피킹 동작 확인
- [ ] [P] 미리보기 상태 복구: `@tool` 미리보기에서 씬 노드 값을 바꾸고, 씬 저장 전에 복구 / 저장 후 재적용 (EDITOR 8)
- [ ] [P] 스포너블 / 대역을 에디터에 띄웠을 때 씬에 저장되지 않고, 아웃라이너에서 선택해 기즈모로 움직일 수 있는지
      (EDITOR 8)
- [ ] [P] `EditorUndoRedoManager`로 외부 리소스(`.tres`) 편집의 Undo 가 씬 히스토리와 분리되는지 (EDITOR 7)
- [ ] [P] 알 수 없는 스크립트의 서브리소스가 든 `.tres`를 열었을 때 데이터 보존 가능 여부 (RUNTIME 3.1)
- [ ] [G] `Humanoid` 의존 사슬의 `@tool` 범위 측정, 방안 A / B 선택 (PROJECT 2)
- [ ] [G] export 필터 수정 후 `build_release.bat` 빌드에 `runtime/`이 들어가고 `editor/`, `cine_tools/`가 빠지는지
      (RUNTIME 9)
- [ ] [G] `--fixed-fps 30`에서 옛 컷씬(CD 플레이어)이 실행마다 같은 결과를 내는지: 같은 실행 두 번의 카메라 transform
      을 덤프해 비교 (TOOLS 3.2). 다르면 원인(실시간 의존, 랜덤)을 찾는다

완료 기준: 위 항목마다 "됨 / 안 됨 + 대안"이 진행 기록에 있고, 설계 문서의 해당 절이 결과로 갱신됨.

## 1단계: 런타임 코어 (UI 없음) [P]

- [ ] 데이터 모델: `CineSequence`, `CineBinding`, `CineTrack`, `CineSection`, `CineChannel`, `CineMarker`,
      `format_version` (RUNTIME 3)
- [ ] 키 보간 4종: constant, linear, ease(프리셋), cubic. 이징 등록 API 와 기본 세트 (RUNTIME 3.6)
- [ ] `CineRegistry`: 트랙, 어댑터, 이징, 샘플러 (RUNTIME 6)
- [ ] 평가기: 프레임 순서, 믹서형 `evaluate`, 블렌드 타입 absolute / additive / relative, 구간 ease, 외삽,
      `clip_in` / `rate` (RUNTIME 4.2, 4.3)
- [ ] 기본 트랙: Property, Transform, Visibility, Spawn, Attach, Event(Trigger / Repeater, 플래그), Time
      (RUNTIME 3.5, 4.5, 4.7)
- [ ] 카메라 런타임 최소: `CineCamera`, Camera Cut 트랙, 컷 간 블렌드, 게임플레이 블렌드 인 / 아웃, `output_camera`
      (CAMERA 2, 3)
- [ ] `CinePlayer`: play / pause / stop / seek / skip / abort / play_range / origin / bind / time_source, 시그널
      (RUNTIME 7)
- [ ] keep / restore 완료 모드, Blend from current (RUNTIME 4.4)
- [ ] 마커, Gate / loop_gate, `hold_until_done`, `time` / `wall` 두 시계 (RUNTIME 4.6)
- [ ] `seeked` 통지 (RUNTIME 4.8)
- [ ] Reference 트랙, 평가 후 훅 `evaluated` (TOOLS 1)
- [ ] `CineBuilder` (RUNTIME 8)
- [ ] 단위 시험 (headless, 시험 프로젝트의 `tests/`): 임의 시각 seek == 처음부터 재생, 보간 식, 블렌드 가중, 이벤트
      발동 규칙(누락 / 중복 없음, 플래그), Gate, skip 끝 상태, restore
- [ ] `addons/cine_sequencer/README.md` (영어): 개념, 빌더 사용법, 확장 API

완료 기준: 빌더로 만든 `.tres` 시퀀스(상자 2개 + 카메라 2대 + 이벤트 + 게이트)가 시험 프로젝트에서 재생 / seek /
skip 되고 단위 시험이 전부 통과. 게임 저장소의 릴리스 빌드에서도 재생됨.

## 2단계: 도구 1차 (녹화와 골든) [P]

- [ ] `addons/cine_tools/` 뼈대, 게임 쪽 조건부 로드 방식 (TOOLS 2)
- [ ] Recorder: 소스 / 샘플러, 고정 스텝 샘플, begin / end / mark (TOOLS 3.1, 3.2)
- [ ] 결과물: 골든 JSON, Reference 시퀀스 (TOOLS 3.3)
- [ ] Diff CLI: 허용 오차, 제외 채널, 마커 정렬, 종료 코드 (TOOLS 4)
- [ ] [G] 프로젝트 샘플러(`humanoid`, `letterbox`, `fade`)와 `--cine-record` 플래그 (PROJECT 4, 5)

완료 기준: 옛 코드의 CD 플레이어 컷씬을 두 번 녹화해 diff 가 0 (결정적). 골든 파일이 저장소에 있음.

## 3단계: 수직 슬라이스 (UI 없이 컷씬 2개) [G]

- [ ] `src/cutscene/` 생성: README, `register.gd`, `cine_host.gd`, 어댑터 `humanoid` (PROJECT 1, 2)
- [ ] 트랙 1차: Pose(겹침 규칙), Path, Look, Eyes, Letterbox, Fade (PROJECT 3)
- [ ] `PoseMath.mix`를 `set_pose` 내부 식과 일치시키고 단위 시험
- [ ] `GameClock` 연결, 메인 카메라를 `output_camera`로, 팔로우 카메라 `game_camera` 콜백, 공통 스킵 (PROJECT 1)
- [ ] 컷씬 1: CD 플레이어 강제 획득 (MIGRATION 6.1). 가변 길이 걷기의 설계(Gate / 속도 적분)를 여기서 확정
- [ ] 컷씬 2: 웨이크 (MIGRATION 6.2)
- [ ] 두 컷씬 각각 MIGRATION 4의 완료 기준 (에디터 항목 제외)
- [ ] 슬라이스에서 드러난 데이터 모델 / API 결함을 설계 문서에 반영하고 1단계 코드를 고침

완료 기준: 두 컷씬이 시퀀스로 재생되고 골든 통과, 스킵 / 세이브 / 플래그 정상, 옛 코드 삭제. "UI 를 만들기 전에
고칠 설계 변경 목록"이 진행 기록에 있고 전부 반영됨.

## 4단계: 타임라인 UI [P]

- [ ] 패널, 툴바, 아웃라이너(바인딩 / 트랙 추가, 이름, 순서, 뮤트), 룰러, 재생 헤드, 줌 / 팬 (EDITOR 2 ~ 5)
- [ ] 키 레인과 구간 막대: 선택, 이동, 길이 / ease 조절, 복사 / 붙여넣기, 삭제, 스냅 (EDITOR 5)
- [ ] 마커 줄 (label, gate) (EDITOR 5)
- [ ] 스크럽 미리보기 + 상태 복구, 대역 스폰 (EDITOR 8)
- [ ] 키 넣기: 인스펙터 키 버튼, 오토키, 키 / 구간 인스펙터 프록시 (EDITOR 6)
- [ ] Undo / Redo 전부 (`commands.gd`), `_save_external_data` 저장, 디스크 변경 감지 (EDITOR 7)
- [ ] 프로젝트 트랙이 메뉴와 레인에 자동으로 뜸 (`channels`, `section_label`, `key_properties`) (RUNTIME 6.3)
- [ ] 빌더 덮어쓰기 방지 (`authored` 메타) (RUNTIME 8)
- [ ] [G] 3단계의 두 시퀀스를 에디터에서 열어 스크럽, 키 시각을 바꿔 게임에 반영되는지

완료 기준: 인스펙터 독을 직접 뒤지지 않고 타임라인에서 키 편집이 끝남. Ctrl+Z 가 모든 편집에 동작. 씬을 저장해도
미리보기 값이 씬 파일에 남지 않음 (`git diff`로 확인). 사용자가 CD 플레이어 컷씬의 타이밍을 직접 바꿔 봄.

## 5단계: 카메라 [P]

- [ ] 뷰포트 Pilot (오토키 연동) (EDITOR 9.1)
- [ ] 뷰포트 Lock (0단계 채택 방식), 실패 시 SubViewport 대체안 자동 전환, 락 + Pilot (EDITOR 9.2)
- [ ] 리그 트랙과 리그 4종: Rail, Orbit, Look-at, Framing (CAMERA 4). Framing 의 damping / seek 리셋, `ray_fn`
- [ ] 컷 블렌드 `arc` 옵션, `lock_prev` (CAMERA 3)
- [ ] 노이즈 프로파일(perlin / sine 레이어)과 프리셋, Shake 트랙 + 패턴, Impulse (CAMERA 5)
- [ ] `CineCamera` DOF 채널, 프러스텀 기즈모 (CAMERA 2)
- [ ] 가이드 오버레이: 비율 마스크, 3분할, 세이프 프레임 (EDITOR 9.3)
- [ ] 카메라 단위 시험 (CAMERA 6)
- [ ] [G] `FieldMap.ray_t` 연결, 어댑터 `socket()`, Focus 트랙 (PROJECT 3)

완료 기준: 카메라 락 상태로 스크럽하며 컷 전환 / 블렌드 / 리그 / 노이즈를 맞출 수 있음. Pilot 으로 카메라를 잡아 키를
넣을 수 있음. Framing 시험 통과.

## 6단계: 나머지 컷씬 이전 [G]

- [ ] 트랙 2차: Gait, Foot IK, Weapon, Talk, Map Variant, VFX (PROJECT 3)
- [ ] `--cine`, `--cine-t` 플래그와 컷씬 스타터 표 (PROJECT 5)
- [ ] 컷씬 3: 오피스 (MIGRATION 6.3)
- [ ] 컷씬 4: 귀환 이벤트 (MIGRATION 6.4)
- [ ] 컷씬 5: 강변 대화 (MIGRATION 6.5)
- [ ] 컷씬 6: 오프닝 (MIGRATION 6.6)
- [ ] 컷씬 7: 보스 등장 / 스토리 일격 / 추락 (MIGRATION 6.7)
- [ ] [P] 고스트 겹쳐 보기 (TOOLS 3.4): 이전 중 참조 녹화와 비교

완료 기준: MIGRATION 5의 표가 전부 "완료", 옛 컷씬 코드와 `--cine-old` 제거, 각 컷씬이 MIGRATION 4의 기준을 모두 채움.

## 7단계: 커브 에디터 [P]

- [ ] 채널 표시, 다중 채널, 키 편집, 탄젠트 핸들, auto / user / break, 가중 탄젠트 (EDITOR 10)
- [ ] ease 키 표시와 "베지어로 변환" (EDITOR 10, RUNTIME 3.6)
- [ ] 정규화 보기, 프레이밍, 평탄화 / 선형화
- [ ] 키 줄이기 (EDITOR 10), 녹화를 키로 굽기 (TOOLS 3.5)

완료 기준: 속도 변화(가감속)를 그래프로 조절하면 미리보기에 바로 반영. ease 키를 베지어로 바꾼 뒤 모양을 손으로
고칠 수 있음.

## 8단계: 서브시퀀스, 샷, 테이크 [P]

- [ ] Sub 트랙: 오프셋, 재생 속도, 루프, 시간 변환 재귀, 이벤트 / 게이트 전달, 순환 검사 (RUNTIME 5)
- [ ] 바인딩 맵, 브레드크럼으로 들어가 부모 맥락에서 편집 (EDITOR 2)
- [ ] Shot 트랙 (RUNTIME 5)
- [ ] Takes: 데이터와 에디터 명령 (RUNTIME 5, EDITOR 11)
- [ ] 카메라 컷 썸네일 (EDITOR 11)
- [ ] [G] 오프닝을 Shot 트랙 구조로 정리 (6단계에서 한 시퀀스로 옮겼다면)

완료 기준: 시퀀스 안의 시퀀스를 부모 타임라인에서 스크럽해도 정확히 재생 (seek 일관성 시험에 서브시퀀스 추가).
샷의 테이크를 만들고 전환할 수 있음.

## 9단계: 다듬기 [P]

- [ ] 편집 편의: 구간 분할 / 트림 / 리플, 시간 삽입 / 삭제, 키 시간 스케일, 정렬 (EDITOR 5.1)
- [ ] 트랙 폴더, Solo / Lock, 색 라벨, 검색 필터 (EDITOR 4)
- [ ] Motion Trail: 궤적 표시, 키 점 드래그 (EDITOR 9.3)
- [ ] 검증 패널 + headless CLI (EDITOR 12)
- [ ] 영상 렌더 (EDITOR 12)
- [ ] 라이브 링크 (TOOLS 5)
- [ ] 단축키와 `EditorSettings` 등록 (EDITOR 13)
- [ ] Audio 트랙, AnimationPlayer 트랙 (RUNTIME 3.5) (열린 질문: 오디오 범위)
- [ ] 트랙 / 바인딩 복사, 시퀀스 복제
- [ ] 사용 설명서: `addons/cine_sequencer/README.md`(영어), 사용자용 한국어 요약 `docs/MANUAL.md`

완료 기준: 사용자가 설명서만 보고 새 컷씬 하나를 처음부터 만들어 게임에 넣을 수 있음.

## 후보 기능 (로드맵 밖)

채택하면 위 단계로 옮기고 여기서 지운다.

| 기능 | 출처 | 메모 |
|---|---|---|
| 카메라 우선순위 기반 자동 전환 (게임플레이 중 가상 카메라) | Cinemachine Brain | 컷씬 밖 게임 카메라까지 맡기는 것. 범위가 크다 |
| 조건부 구간 / 트랙 (플래그에 따라 평가) | UE 5.5 Conditions | 지금은 코드가 분기하고 시퀀스를 나눈다 |
| Template Sequence (바인딩 하나짜리 재사용 시퀀스) | UE | 서브시퀀스 + 바인딩 맵으로 대체 가능 |
| 시퀀스 디렉터 (이벤트를 그래프로) | UE Sequence Director | 이벤트는 이름으로 코드에 넘긴다 |
| 온이온 스킨 (앞뒤 프레임 고스트) | 애니메이션 툴 | Motion Trail 로 일부 대체 |
| 자막 / 로컬라이즈 트랙 | Unity / UE | 프로젝트 Talk 트랙이 담당. 범용화는 수요가 생기면 |
| FBX / glTF 카메라 가져오기 | UE | 외부 DCC 를 쓰지 않는다 |
| 커브 필터 (스무딩, 오일러 필터) | UE Curve Editor | 키 줄이기만 넣는다 |
