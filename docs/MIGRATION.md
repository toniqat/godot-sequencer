# MIGRATION: PressTurn 코드 컷씬 이전

PressTurn(`C:\Project\PressTurn-godot`)의 코드 컷씬을 시퀀스로 옮기는 절차와 컷씬별 메모입니다 (결정 D2).
컷씬을 하나 옮길 때마다 그 절의 표와 메모를 갱신합니다.

## 1. 원칙

- **숫자를 조정하지 않는다.** 옛 코드의 시간(ms), 위치, 포즈 이름, 이징 이름을 그대로 키로 옮겨 처음엔 똑같이
  재생되게 만든다. 미세 조정은 사용자가 에디터에서 한다.
- **옛 코드를 지우기 전에 골든을 뜬다** (TOOLS 4). 골든 파일과 참조 녹화가 없으면 그 컷씬은 옮기지 않는다.
- 컷씬 코드는 "준비(바인딩, origin) -> `await CineHost.play(...)` -> 정리(플래그, 세이브)"만 남는 얇은 껍데기가 된다.
- 분기(대화 선택지)는 코드가 하고, 각 갈래를 별도 시퀀스 또는 한 시퀀스의 마커 구간(`play_range`)으로 재생한다.
- 런타임에서만 아는 값(플래시백 캡처 프레임, 스토리 플래그, 세이브, 아이템 지급)은 Event 로 코드 함수를 부른다.
  결과를 남기는 이벤트에는 `on_skip`을 켠다.
- 한 컷씬 이전 = 한 작업 단위. 중간 상태로 두지 않는다 (옛 코드와 새 시퀀스가 섞인 컷씬 금지. 단, 이전 기간 동안
  `--cine-old`로 옛 경로를 살려 두는 것은 허용).

## 2. 위치가 매번 다른 컷씬의 처리

| 상황 | 방법 |
|---|---|
| 컷씬 전체가 어떤 기준점 주위에서 벌어짐 (전투 기준점, 책상, 차 지붕) | `origin` = 그 기준점. 시퀀스는 상대 좌표로 저작 |
| 배우가 "지금 서 있는 곳 / 포즈"에서 시작 | 첫 구간 `from_current` (RUNTIME 4.4) |
| 배우가 지금 위치에서 상대 이동 | 구간 `blend = relative` |
| 누가 나올지 런타임에 정해짐 (구출자가 트램프 또는 체인쏘 메이드) | 같은 바인딩 id 에 `bind()`로 다른 노드. 포즈가 사람마다 다르면 갈래별 시퀀스 또는 서브시퀀스 |
| 경로가 런타임에 정해짐 (nav 로 걸어감) | Path 트랙에 런타임 Path3D 를 `bind()`. 길이가 달라지므로 도착은 Gate 로 기다림 |
| 카메라가 배우를 따라가야 함 | Framing / Look-at 리그 (CAMERA 4.3, 4.4) |

## 3. 컷씬 한 개의 이전 절차

1. 소스 파일 상단 주석과 해당 함수를 읽고, 이 문서의 그 컷씬 절에 "타임라인 표"(시각 ms, 대상, 동작, 값, 이징)를
   적는다. `await` 사슬의 누적 시간을 계산해 절대 시각으로 바꾼다.
2. 골든 덤프: 옛 코드로 `--fixed-fps 30 --cine-record=<name>` 실행. `tools/cutscene/golden/<name>.golden.json`과
   참조 녹화 `assets/cutscenes/_ref/<name>.ref.tres` 저장.
3. 빌더 `tools/cutscene/build_<name>.gd` 작성 (`CineBuilder`, RUNTIME 8). 실행해 `assets/cutscenes/<name>.tres` 생성.
4. 껍데기 코드 작성: 바인딩 / origin 준비, `CineHost.play`, 이벤트 처리. 옛 경로는 `--cine-old`로 남긴다.
5. 골든 비교 (`diff.gd`). 허용 오차를 넘는 채널을 고친다 (대부분 이징 프리셋 불일치, 누적 시간 계산 실수, 포즈
   겹침 규칙).
6. 스킵, 세이브 / 로드, 스토리 플래그 확인 (아래 4장).
7. (타임라인 UI 가 생긴 뒤) 에디터에서 열어 스크럽, 고스트와 겹쳐 보기.
8. 옛 코드 삭제, `--cine-old` 분기 삭제, 폴더 README 갱신, `docs/CHECKLIST.md`에 사용자가 직접 볼 항목 추가.
9. 이 문서의 상태 표와 진행 기록 갱신.

## 4. 완료 기준 (컷씬마다)

- [ ] 골든 비교 통과 (허용 오차와 제외 채널은 그 컷씬 절에 기록).
- [ ] `--shots`로 옮기기 전후 같은 시각의 스크린샷을 찍어 눈으로 확인 (보조).
- [ ] 스킵: 끝 상태가 정상 재생의 끝 상태와 같음, `on_skip` 이벤트가 전부 발동.
- [ ] 세이브 / 로드(그 단계 다시 시작), 스토리 플래그가 그대로 동작.
- [ ] 재생 중 종료(타이틀로, 창 닫기)에서 누수 / 오류 없음 (`abort`).
- [ ] (4단계 이후) 에디터에서 시퀀스를 열어 스크럽하면 같은 장면이 뷰포트에 보임.
- [ ] 옛 코드 삭제, README 갱신, `docs/CHECKLIST.md` 항목 추가.

## 5. 대상과 상태

쉬운 순서. 위에서부터 옮긴다. 상태: 대기 / 골든 / 빌더 / 검증 / 완료.

| # | 컷씬 | 소스 | 단계 | 상태 |
|---|---|---|---|---|
| 1 | CD 플레이어 강제 획득 | `src/field/riverside.gd` `_force_pickup` | 3단계 | 대기 |
| 2 | 웨이크 (드론 하강, 차 지붕에서 일어나기) | `src/field/prologue.gd` `_wake` | 3단계 | 대기 |
| 3 | 오피스 (깨어남, 카메라 회전, 대화 사이 구간, 플래시백, 문) | `src/field/office.gd` `prologue`, `_orbit`, `_turn_to_talk`, `_flashback`, `_stand_up`, `_door_open`, `_door_walk` | 6단계 | 대기 |
| 4 | 귀환 이벤트 | `src/field/home_story.gd` `_play` | 6단계 | 대기 |
| 5 | 강변 대화 | `src/field/riverside.gd` `_talk` | 6단계 | 대기 |
| 6 | 오프닝 | `src/field/opening.gd` | 6단계 | 대기 |
| 7 | 보스 등장 / 스토리 일격 / 추락 | `src/battle/boss_story.gd` `_boss_entrance`, `story_strike`, `_story_fall` | 6단계 | 대기 |

범위 밖: 전투 공격 연출(`_ex_shoulder` 등), 튜토리얼 팁, 강변 전투 합류(`river_story.gd`), 전화부스 연출
(`PhoneCall`), 세탁소 상호작용 카메라. 전투 규칙이나 게임 상태와 얽혀 있다. 필요해지면 나중에 따로 정한다.

## 6. 컷씬별 메모

각 절에 이전하면서 타임라인 표, 바인딩, 사용 트랙, 골든 허용 오차, 특이 사항을 채운다. 지금은 계획 단계의 분석만.

### 6.1 CD 플레이어 강제 획득 (`_force_pickup`)

- 흐름: 레터박스 인 -> 주머니 / 가슴 더듬기(`searchPocket`, `searchChest`) -> 좌우 둘러보기 -> 빛기둥 쪽으로 돌아섬
  (`face_to`) -> nav 경로를 따라 걸어감(렌즈가 쫓음) -> 줍기(`f._use`) -> NEW 카드 -> 팔로우 카메라로 블렌드, 레터박스
  아웃.
- 바인딩: `hero`(possess, 어댑터 humanoid, 대역 = 도현 일상), `cam`(spawn), `path`(런타임 `bind`: nav 경로로 만든
  Path3D).
- 시작: 리더가 `FORCE_BOXES` 안 임의 위치 -> Pose / Transform 첫 구간 `from_current`.
- 걷기: 길이가 가변. 구성안: 걷기 구간을 `loop_gate`로 두고 Path 의 `distance`는 Gate 가 아니라 **경로 길이에 맞춰
  런타임에 구간 길이를 정하는 방식**이 필요할 수 있다. 0 / 1단계에서 정할 것: (a) `CineHost`가 재생 전에 경로 길이로
  그 구간의 `rate`를 계산해 넣는다 (시퀀스 복제본 수정), (b) Path 트랙의 `distance`를 "속도" 채널의 적분으로 정의하고
  도착 시 게이트를 연다. (b)가 범용적이다. **이 컷씬이 Gate 와 가변 길이 설계를 검증하는 첫 사례**.
- 줍기(`f._use`): Event(`on_skip`) + Gate (상호작용 애니메이션이 끝날 때까지).
- 카메라: 걷는 동안 Look-at 또는 Framing 리그 (옛 코드는 `_glide`로 렌즈가 쫓음: 식을 확인해 같은 결과를 내는 리그
  설정을 찾고, 안 맞으면 프로젝트 쪽 Repeater 이벤트로 옛 식을 그대로 호출하는 것을 임시 허용).
- 골든 예외: 걷기 구간은 마커 정렬 비교.

### 6.2 웨이크 (`_wake`)

- 흐름: 검정에서 드론 뷰가 천천히 내려옴 -> 눈 뜸 -> 팔꿈치로 상체 세움, 좌우 둘러봄 -> 지붕 가장자리로 옆으로 돎 ->
  오른 다리를 내림 -> 미끄러져 내려와 섬 -> 진행 방향으로 돎 -> 팔로우 카메라로 천천히 블렌드, 레터박스 아웃.
- 끊김 없는 카메라 한 개: 컷 구간 하나 + Transform 키(또는 Rail) + 마지막 `blend_out`.
- origin: 차 지붕의 시작 지점 (`_wake_setup`이 정하는 위치). 전부 고정 길이라 Gate 없음.
- 사용 트랙: Pose(연속), Transform(`_root_go`), Eyes, Fade(검정에서), Letterbox.
- 포즈 연속성이 길어 Pose 트랙의 겹침 규칙(PROJECT 3.1) 검증에 적합.
- 끝난 뒤 세이브("걷기는 웨이크 뒤에 저장") -> Event `on_skip`.

### 6.3 오피스

- 구간이 많고 대화 선택지가 사이에 낀다. 시퀀스를 나눈다: `office_wake`(검정에서 얼굴 샷, 머리 주위 오빗, 신문 접기,
  레터박스 아웃) / `office_who`(으쓱, 손가락질, 책상에 기댐, 카메라가 얼굴로) / `office_flash`(고개 숙임, 플래시백,
  검정, 고개 듦, 뒤로) / `office_leave`(일어섬, 팔로우 블렌드) / `office_door`(문 열림, 빛, 걸어 들어감, 흰 화면 ->
  검정).
- `_orbit`: Orbit 리그 (CAMERA 4.2). yaw 키 2개 + `in_out`.
- 신문 남자의 제스처(`gesture`, `_act`, `rustle`)는 `Office._pose`가 상태 기반으로 섞는다 -> 남자용 포즈 트랙 또는
  Event 로 `gesture` 호출(비결정으로 남김). 0단계 뒤 결정.
- 플래시백(`_flashback`): 프레임은 런타임 캡처(`Flashback`)라 Event 로 표시를 시작하고, 표시 시간 / 흰 플래시 /
  밀어 넣기는 Fade 트랙과 프로젝트 트랙(또는 Repeater 이벤트)으로.
- 문(`_door_use` 이후): 리더가 문 앞 임의 위치에서 시작 -> `from_current`, "문 가운데로 걸어감"은 relative 또는 Path.
- 선풍기, 빛은 맵 쪽 상시 애니메이션이라 건드리지 않는다.

### 6.4 귀환 이벤트 (`home_story.gd` `_play`)

- 인물 4명(도현, 서윤, 준서, 타냐), 대사 다수, 샷 헬퍼 `_ots`(어깨 너머), `_wide`(여러 명), `_glide`.
- `_ots` / `_wide`는 대상 위치로부터 카메라를 계산한다 -> Framing 리그가 정확히 이 용도. 옛 식과 결과가 다를 수
  있으므로, 1차는 옛 식으로 계산한 고정 transform 을 키로 굽고(세탁소 창고는 위치가 고정), Framing 전환은 사용자
  조정 단계에서.
- 걷기(`_walk`): 창고 안 고정 경로 -> 에디터에서 구운 Path.
- 대사: Talk 구간 + `hold_until_done`. 대사 사이의 포즈 / 카메라는 고정 길이.
- 타냐는 소파 좌석(`MapSpot`)에서 시작: 좌석이 랜덤이 아니라 이 이벤트에서는 정해져 있는지 확인. 끝난 뒤의 파티
  해산 / 랜덤 자리 배치 / 자동 저장은 코드에 남긴다 (Event `on_skip`).

### 6.5 강변 대화 (`riverside.gd` `_talk`)

- 전투 직후. 위치가 전투 결과에 따라 다르다 -> origin = 도현 위치와 방향, 준서 / 서윤은 `bind`.
- 둘이 일상 모습으로 돌아와 걸어옴(런타임 경로), 클로즈업(CD 플레이어 들어 보임: Attach 트랙으로 손에 붙임),
  손짓 포즈들, 돌계단을 가리킴(Look + Pose, 대상 = 맵의 `stair` 스팟을 possess).
- 지형이 굽은 강변이라 origin 상대 좌표가 지면과 어긋날 수 있다: Transform 의 y 는 `Foot IK` / 바닥 스냅 옵션으로
  보정 (Path 트랙에 `snap_floor` 옵션 필요 여부를 이 컷씬에서 판단).

### 6.6 오프닝 (`opening.gd`)

- 이미 "샷 리스트 + 샷마다 t 를 받는 프레임 함수" 구조라 순수 평가로 옮기기 쉽다. 샷 7개(legs, horde, pov, stop,
  drone, faces, turn) = Shot 트랙의 서브시퀀스 7개 또는 한 시퀀스의 컷 구간 7개. Takes 를 쓰려면 전자.
- 달리기 3인 + 무리 8: Transform(직선 이동) + Gait(보폭 `STRIDE`, 위상 `ph`, 팔 / 다리 배율) + 상체 Pose 마스크.
  무리 8은 `EnemyNode` "Horde1".."Horde8"을 possess (대역 = grunt 씬).
- 핸드헬드(`_lens`의 beat 흔들림): 노이즈 프로파일의 `sine` 레이어 (CAMERA 5.1).
- 초점(`_focus`): Focus 트랙. faces 샷의 초점 스냅 = Constant 키.
- 지팡이 손(`_cane_hand`): Weapon 트랙.
- 제동(`_braker`, `BRAKE_AT`, `LOOK_LEAD`): Pose 키 + Look 키. 상수 값을 그대로 시각으로.
- 스킵: Space 1초 홀드 -> `CineHost` 공통 스킵으로 대체. 스킵 시 `_finish`가 하던 배치(전투 시작 자리, 스탠스)는
  시퀀스 끝 상태 + `on_skip` 이벤트로.
- 끝: 레터박스 아웃(`BARS_OUT_MS`) + 전투 카메라로 이어짐(`start_battle` `smooth_in`) -> 컷 `blend_out` +
  `game_camera` = 전투 카메라.

### 6.7 보스 등장 / 스토리 일격 / 추락 (`boss_story.gd`)

- 전투 안. 시계는 전투의 `GameClock`(슬로우 모션 포함) -> `time_source`. COUNTER 슬로우 모션 직후 진입하는 경로 확인.
- origin = 전투 기준점. 파티 위치는 매번 다르지만 스토리 일격은 "모두 난간의 정해진 자리에" 컷인 한다
  (`_stage`) -> 시퀀스 시작 시 Transform 키로 배치 (from_current 아님).
- 구출자가 트램프 또는 체인쏘 메이드: 밀치는 포즈가 다르다 (어깨로 / 톱을 버리고 두 손으로) -> 갈래별 시퀀스 2개,
  공통 부분은 서브시퀀스.
- 난간 부수기(`_break_rail`), 바닥 붕괴, 파편, `Effects`: VFX / Event. `MapVariant` 부서짐 상태: Map Variant 트랙.
- 플래시백용 프레임 캡처(`_snap`): Event (`editor` 꺼짐).
- 블랙아웃 뒤 오피스 로드는 코드에 남긴다.
- `Task.abandon_all`(전투 중 종료)에서 `abort` 확인 필수.
- 골든 예외: 파편 / 이펙트는 비교 제외.

## 7. 진행 기록

(날짜, 컷씬, 한 일, 골든 결과. 최신이 아래.)
