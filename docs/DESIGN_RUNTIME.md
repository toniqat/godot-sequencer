# DESIGN_RUNTIME: 데이터 모델, 평가, 바인딩, 플레이어, 확장 API

`addons/cine_sequencer/runtime/`의 설계입니다. 게임 빌드에 들어가는 부분이고, 에디터 미리보기도 같은 코드를 씁니다.

## 1. UE5 / Unity 개념과의 대응

| UE5 | Unity Timeline | 이 플러그인 | 비고 |
|---|---|---|---|
| Level Sequence 에셋 | Timeline Asset | `CineSequence` (Resource, `.tres`) | 길이, 표시 fps, 바인딩, 마스터 트랙, 마커 |
| Level Sequence Actor | Playable Director | `CinePlayer` (Node) | `play` / `pause` / `stop` / `seek` / `skip`, 시그널 |
| Possessable | Track binding | `CineBinding` kind `possess` | 씬 / 런타임에 이미 있는 노드 |
| Spawnable | Control track (prefab) | `CineBinding` kind `spawn` | 재생 중에만 인스턴스 |
| Binding Override | `SetGenericBinding` | `CinePlayer.bind(id, node)` | 재생 직전에 코드가 실제 노드를 끼움 |
| Transform Origin | (없음) | `CinePlayer.origin` | 시퀀스 전체를 기준점 상대로 재생 |
| When Finished | (없음, 수동) | 트랙별 `completion` keep / restore | restore: 재생 전 값 복구 |
| Section blend type | Clip blend + mixer | 구간 `blend` absolute / additive / relative | 4.3 |
| Section ease in / out | Clip ease in / out | 구간 `ease_in` / `ease_out` | 겹친 구간 가중 블렌드 |
| Pre / Post roll, extrapolation | Clip extrapolation | 구간 `pre` / `post`: none / hold / loop / pingpong | |
| Section offset, play rate | Clip-in, speed multiplier | 구간 `clip_in`, `rate` | |
| Camera Cut Track | Cinemachine Track | `CineCameraCutTrack` | DESIGN_CAMERA |
| Subsequence / Shot / Takes | Control track (sub-timeline) | `CineSubTrack`, `CineShotTrack` | 5장 |
| Event Track (Trigger / Repeater) | Signal emitter / receiver | `CineEventTrack` | 4.5 |
| Marked Frame | Marker | `CineMarker` (라벨, Gate) | 4.6 |
| Time Dilation / Play Rate Track | (없음) | `CineTimeTrack` | 4.7 |
| Attach Track | Parent constraint | `CineAttachTrack` | 3.5 |
| Curve Editor | Curves view | 에디터 커브 패널 | DESIGN_EDITOR |

## 2. 폴더 구조

```
addons/cine_sequencer/
  plugin.cfg, plugin.gd          EditorPlugin 진입점 (에디터 전용, export 제외)
  README.md                      영어. 사용법과 확장 API 의 정본
  runtime/                       게임에도 들어가는 부분
    cine_sequence.gd             CineSequence
    cine_binding.gd              CineBinding
    cine_track.gd                CineTrack (기반)
    cine_section.gd              CineSection
    cine_channel.gd              CineChannel (키 배열 + 보간)
    cine_marker.gd               CineMarker
    cine_registry.gd             CineRegistry (트랙 / 어댑터 / 샘플러 / 이징 등록)
    cine_context.gd              CineContext (평가 중 전달되는 상태: 바인딩 해석 결과, origin, 플래그)
    cine_evaluator.gd            순수 평가기 (시간 -> 상태)
    cine_player.gd               CinePlayer
    cine_builder.gd              CineBuilder (코드로 시퀀스를 만드는 API, 7장)
    camera/                      DESIGN_CAMERA 참고
    tracks/                      기본 트랙 (property, transform, event, spawn, visibility, attach, time,
                                 camera_cut, shake, sub, shot, audio, anim_player)
  editor/                        에디터 전용 (export 제외, class_name 금지)
```

런타임 클래스 이름 접두사는 `Cine`.

## 3. 데이터 모델

### 3.1 공통

- 시간 단위는 초(float). 시퀀스마다 표시 fps(기본 30)가 있고 에디터는 프레임에 스냅한다. 저장 값은 초.
- 리소스는 텍스트 `.tres`. 키는 Packed 배열로 둔다 (diff 가능, 로드 빠름).
- `CineSequence.format_version` (int)을 두고, 로드 시 낮으면 `CineSequence._migrate(from)`가 올린다. 필드를 바꿀 때
  마이그레이션을 같이 쓴다.
- 트랙 스크립트가 없어진 경우(프로젝트 트랙을 다른 프로젝트에서 열 때)에도 데이터를 잃지 않게, 알 수 없는 트랙은
  `CineTrack` 기반으로 로드되고 원래 필드는 `_extra` 사전에 보존된다. 에디터는 회색 "missing" 레인으로 그린다.

### 3.2 CineSequence

| 필드 | 형 | 설명 |
|---|---|---|
| `format_version` | int | 3.1 |
| `length` | float | 초 |
| `fps` | int | 표시 / 스냅용. 기본 30 |
| `bindings` | Array[CineBinding] | |
| `master_tracks` | Array[CineTrack] | 카메라 컷, 서브시퀀스, 샷, 마스터 이벤트, 시간, 페이드 |
| `markers` | Array[CineMarker] | 4.6 |
| `play_range` | Vector2 | 에디터 재생 범위 (저장은 하지만 런타임은 무시) |
| `folders` | Array | 에디터 트랙 폴더 (이름, 색, 포함 항목 id). 런타임 무시 |

### 3.3 CineBinding

| 필드 | 형 | 설명 |
|---|---|---|
| `id` | StringName | 생성 시 고정되는 고유 문자열. 이름이 바뀌어도 유지. `bind(id, node)`의 키 |
| `name` | String | 표시 이름 |
| `kind` | possess / spawn | |
| `lookup` | 사전 | possess: `path`(NodePath, 씬 루트 기준), `unique`(`%Name`), `group` 중 하나. 없으면 런타임 오버라이드 전용 |
| `template` | PackedScene | spawn: 재생 중 인스턴스할 씬 |
| `preview_template` | PackedScene | possess 인데 에디터에는 없는 노드(런타임에 만드는 캐릭터)의 **미리보기 대역**. 에디터에서만 스폰 |
| `preview_transform` | Transform3D | 대역의 초기 위치 (origin 상대) |
| `required` | bool | true 인데 재생 시 해석 실패면 `play()`가 오류를 내고 재생하지 않음 |
| `tracks` | Array[CineTrack] | |
| `children` | Array[CineBinding] | 하위 노드 바인딩 (캐릭터의 무기 등). `lookup.path`는 부모 기준 |
| `adapter` | StringName | 6.2의 어댑터 이름 ("" = 노드 그대로) |

**미리보기 대역이 필요한 이유**: 이 프로젝트의 캐릭터는 맵 씬에 없고 `main`이 런타임에 만든다 (`Humanoid`는
Node가 아니라 `RefCounted` 래퍼). UE의 Possessable처럼 "씬에 있는 노드"로 잡을 수 없으므로, 에디터에서는
`preview_template`을 띄워 그 자리에 세운다. 런타임에서는 `bind()`로 실제 노드를 끼운다.

### 3.4 CineTrack / CineSection

`CineTrack`:

| 필드 | 설명 |
|---|---|
| `id` | 고유 문자열 (Undo, 폴더, 라이브 링크가 참조) |
| `sections` | Array[CineSection] |
| `muted`, `solo`, `locked` | solo / locked 는 에디터 전용 의미지만 저장한다 |
| `completion` | keep / restore |
| `eval_in_editor` | false 면 에디터 미리보기에서 건너뜀 (게임 전용 효과) |

`CineSection`:

| 필드 | 설명 |
|---|---|
| `start`, `end` | 초 |
| `row` | 겹친 구간의 줄 |
| `ease_in`, `ease_out` | 초. 구간 가중치가 0 -> 1 / 1 -> 0 으로 변하는 길이 |
| `ease_in_curve`, `ease_out_curve` | 이징 프리셋 이름 (3.6) |
| `blend` | absolute / additive / relative (4.3) |
| `from_current` | true 면 ease_in 동안 "재생 직전 캡처값"에서 섞어 들어온다 (4.4) |
| `clip_in`, `rate` | 구간 안 로컬 시간 = `clip_in + (t - start) * rate` |
| `pre`, `post` | 구간 밖 외삽: none / hold / loop / pingpong |
| `channels` | 사전 이름 -> CineChannel (트랙 종류가 정의) |
| 트랙별 데이터 | 서브클래스 필드 |

구간이 없는 "무한 트랙"은 두지 않는다. Property / Transform 트랙도 구간 하나가 시퀀스 전체를 덮는 형태로 만든다
(UE의 infinite section과 같은 효과를 `pre` / `post` hold 로 낸다).

### 3.5 기본 트랙

| 트랙 | 대상 | 구간 / 키 | 비고 |
|---|---|---|---|
| Property | 바인딩 노드의 속성 경로 | 형에 따라 성분별 채널 (float, Vector2 / 3, Color, bool, int, String) | bool / int / String 은 Constant 보간만 |
| Transform | Node3D | 위치 3 + 회전 3(오일러, 보간은 쿼터니언 옵션) + 스케일 3 채널 | origin 적용 대상 |
| Visibility | Node3D / CanvasItem | bool 채널 | |
| Spawn | spawn 바인딩 | bool 채널: 존재 여부 | 4.2 순서 1 |
| Attach | Node3D | 구간 = 부모 바인딩 id + 소켓 경로 + 오프셋 | 구간 동안 그 노드의 전역 transform 을 따라감. 구간 경계에서 전역 위치 유지 옵션 |
| Event | 바인딩 또는 마스터 | Trigger 키, Repeater 구간 | 4.5 |
| Time | 마스터 | 채널 `scale` | 4.7 |
| Camera Cut, Shake, Rig | 마스터 / 카메라 | DESIGN_CAMERA | |
| Sub, Shot | 마스터 | 5장 | |
| Audio | 바인딩(3D) 또는 마스터 | 구간 = AudioStream, 볼륨 채널 | 9단계. seek 시 재생 위치 맞춤 |
| AnimationPlayer | AnimationPlayer | 구간 = 애니메이션 이름 | 9단계. `seek(local_t, true)` 로 평가 |

### 3.6 CineChannel 과 키 보간

키 = (시간, 값, 보간 모드, 입력 / 출력 탄젠트, 입력 / 출력 가중치, 플래그).

| 보간 모드 | 의미 |
|---|---|
| `constant` | 다음 키까지 값 유지 |
| `linear` | 선형 |
| `ease` | **이징 프리셋**: 이 키에서 다음 키까지 `preset(u)` 로 보간. 프리셋 이름은 키에 저장 |
| `cubic` | 베지어. 탄젠트 모드 auto / user / break, 가중 탄젠트 옵션 |

**이징 프리셋이 꼭 필요한 이유**: 기존 컷씬은 전부 이름 있는 이징(`Easing.IN_OUT` 등)으로 움직인다. 베지어로
근사하면 "처음엔 옛 코드와 똑같이"(D2의 이전 원칙)가 깨진다. 프리셋은 `CineRegistry.register_ease(name, callable)`로
등록하고, 코어가 기본 세트(linear, in / out / in_out 의 quad, cubic, quart, expo, back, sine)를 넣는다. 프로젝트는
`Easing`의 함수들을 같은 이름으로 등록해 수식이 정확히 같게 한다.

커브 에디터에서 `ease` 키는 곡선으로 그려지지만 핸들이 없다. "베지어로 변환" 명령으로 `cubic`으로 바꿀 수 있다
(근사, 되돌리기 가능).

Vector3, Color, Transform 은 성분별 채널로 나눈다. 회전은 오일러 채널로 저장하되, 구간 옵션 `quat_interp`가 켜져
있으면 평가 때 인접 키를 쿼터니언 slerp 한다 (짐벌 문제 회피. 기존 코드의 `slerp` 카메라 회전과 맞추는 용도).

## 4. 평가

### 4.1 원칙

- **평가는 시간의 순수 함수**다. 어느 시점으로 seek 해도 처음부터 재생한 것과 같은 결과가 나와야 한다. 스크럽,
  스킵, 서브시퀀스, 라이브 링크가 모두 여기에 기댄다.
- 허용하는 예외는 아래 셋뿐이고, 전부 이 문서에 적힌 것만 인정한다.
  1. **Event 트랙** (4.5): 지나간 키만 발동.
  2. **Blend from current** (4.4): 재생 시작 순간의 캡처값에 의존.
  3. **비결정 요소** (4.8): 물리적 2차 효과.
- 같은 코드가 에디터 미리보기와 게임에서 돈다. 에디터 전용 분기는 `CineContext.in_editor` 한 곳으로 모은다.
- 매 프레임 바인딩을 찾지 않는다. 재생 시작 시 1회 해석해 `CineContext`에 캐시한다.

### 4.2 한 프레임의 순서

1. 시간 계산: 플레이어 시계 -> Time 트랙 적용 -> Gate 검사 (4.6) -> 서브시퀀스 시간 변환 누적.
2. Spawn 상태 (없던 것을 만들고, 있던 것을 숨김 / 해제).
3. Attach 이외의 Transform, Property, Visibility.
4. 프로젝트 트랙 (등록 순서. 트랙 종류가 `order`를 선언할 수 있음: 기본 0, Pose 다음 Look 같은 의존에 사용).
5. Attach (부모의 이번 프레임 결과를 봐야 하므로 뒤).
6. 카메라: 리그 평가 -> 컷 선택 + 블렌드 -> 노이즈 / 쉐이크 / 임펄스 더하기 -> `output_camera`에 쓰기.
7. 이벤트 발동.
8. 녹화 훅 (`CineRegistry` 샘플러, `cine_tools`용. 등록이 없으면 비용 0).

### 4.3 트랙 평가는 믹서형

트랙은 구간 하나가 아니라 **이번 시각에 활성인 구간 전부와 각자의 가중치**를 한 번에 받는다 (Unity Playables의
mixer와 같은 구조). 구간끼리 겹친 곳을 섞으려면 이 형태가 필요하다.

```gdscript
# CineTrack (base). Subclasses override.
func evaluate(t: float, active: Array, target: Object, ctx: CineContext) -> void
#   active: [{ section: CineSection, local_t: float, weight: float }, ...] sorted by row
func capture(target: Object, ctx: CineContext) -> Variant          # pre-animated state (restore / from_current)
func restore(target: Object, state: Variant, ctx: CineContext) -> void
```

기반 클래스가 수치 채널용 헬퍼 `mix(active, channel_name, base_value)`를 준다. 구간 `blend`에 따른 규칙:

| blend | 결과 |
|---|---|
| absolute | 가중 평균. 가중치 합이 1 미만이면 나머지는 base(캡처값 또는 `from_current` 값)로 채움 |
| additive | absolute 결과 위에 `value * weight` 를 더함 (숨쉬기, 미세 흔들림 덧입힘) |
| relative | 구간 시작 시점의 결과값을 기준으로 `value * weight` 를 더함 (어디서 시작하든 "여기서 2 m 앞으로") |

### 4.4 Blend from current

많은 컷씬이 "지금 서 있는 곳, 지금 포즈"에서 시작한다 (CD 플레이어 강제 획득: 리더가 발동 영역 안 임의 위치).
구간에 `from_current`를 켜면:

- `play()` 순간(또는 그 구간의 바인딩이 처음 해석된 순간) `capture()`로 값을 잡아 `ctx.pre[track.id]`에 둔다.
- `ease_in` 동안 가중치 `w`로 `lerp(pre, section_value, w)`.
- seek 으로 그 구간 한가운데에 떨어져도 `pre`는 재생 시작 때 잡은 값이므로 결과는 "그 재생 안에서" 결정적이다.
- 에디터 미리보기에서는 `pre` = 대역의 `preview_transform` / 기본 포즈.

Transform 의 "현재 위치에서 시작해 상대 이동"은 `from_current` 대신 구간 `blend = relative` 또는
`CinePlayer.origin`을 리더 위치로 주는 방식으로 푼다. 셋 중 무엇을 쓸지는 컷씬별로 `MIGRATION.md`에 적는다.

### 4.5 Event 트랙

- **Trigger**: 재생 중 직전 시각과 현재 시각 사이를 지나간 키만 1회 발동한다 (`prev < key.t <= now`).
- **Repeater**: 구간 안에 있는 동안 매 프레임 발동, `local_t`와 `dt`를 넘긴다.
- seek / 스크럽에서는 발동하지 않는 것이 기본. 키 플래그:

| 플래그 | 의미 |
|---|---|
| `on_scrub` | 에디터 스크럽 / seek 에서도 발동 |
| `on_skip` | `skip()`으로 건너뛸 때 반드시 발동 (스토리 플래그 저장, 세이브, 아이템 지급 같은 "결과") |
| `editor` | 에디터 미리보기에서도 발동 (기본 false: 게임 코드를 부르는 이벤트는 에디터에서 조용히 무시) |
| `reverse` | 역방향 재생에서도 발동 |

- 호출 방식은 둘: (a) 바인딩 대상의 메서드 이름 + 인자 배열, (b) 이름만 있는 이벤트를 `CinePlayer.event(name, args)`
  시그널로 방출 (코드 껍데기가 받는다). 런타임에서만 아는 값(플래시백 프레임 캡처, 세이브)은 (b)를 쓴다.

### 4.6 마커와 Gate

`CineMarker`: `time`, `name`, `color`, `kind`.

| kind | 의미 |
|---|---|
| `label` | 이름표. `play_range("a", "b")`, `seek_marker("a")`의 대상, 에디터 스냅 대상 |
| `gate` | 조건이 풀릴 때까지 시간이 이 지점을 넘지 못한다 |
| `loop_gate` | 조건이 풀릴 때까지 `[loop_from, time]` 구간을 반복한다 (대기 중 숨쉬기 같은 루프) |

Gate 가 필요한 이유: 대사는 플레이어 입력을 기다리고, 상호작용(`await f._use(t)`)이나 nav 걷기는 길이가 고정이
아니다. 시퀀스 시간은 결정적이어야 하므로 "가변 길이"를 시간 흐름이 아니라 **정지**로 표현한다.

- 게이트는 이름을 가진다. `CinePlayer.open_gate(name)`으로 푼다. 게이트에 도달하면 `gate_reached(name)` 시그널.
- 트랙이 게이트를 대신 쥘 수도 있다: 구간 옵션 `hold_until_done`. Talk 트랙(PROJECT)이 이걸 써서, 대사 구간 끝에
  도달했는데 플레이어가 아직 넘기지 않았으면 시간을 멈춘다.
- 게이트에서 멈춘 동안에도 평가는 매 프레임 돈다 (Repeater, 노이즈, additive 구간은 계속 살아 있음). 이를 위해
  플레이어는 `time`(멈춤)과 `wall`(재생 시작 후 실제 흐른 시간, 멈추지 않음) 두 시계를 `ctx`에 준다. 노이즈는 `wall`
  기준.
- `skip()`은 모든 게이트를 연다. 에디터 미리보기에서 게이트는 무시된다 (툴바 토글로 "게이트에서 멈춤" 가능).

### 4.7 Time 트랙

마스터 트랙. 채널 `scale` (기본 1).

- `scope = sequence`: 이 시퀀스의 진행 속도만 바꾼다 (UE Play Rate track).
- `scope = world`: `CinePlayer.time_scale_sink` 콜백으로 값을 내보낸다 (UE Time Dilation). 이 프로젝트는 `GameClock`
  슬로우 모션에 연결. 에디터에서는 무시.
- 순수 함수를 지키기 위해 시퀀스 시간 `t`는 "재생 시계 시간의 적분"으로 얻는다: `t = integral(scale)`. seek 은 `t`를
  직접 지정하므로 영향 없음.

### 4.8 비결정 요소 정책

시간의 순수 함수로 만들 수 없거나 그럴 가치가 없는 것들. 스크럽 결과와 재생 결과가 조금 다를 수 있다고 인정한다.

| 요소 | 정책 |
|---|---|
| 랜덤 값 (노이즈, 흩뿌림) | 시드 고정. 노이즈는 시간의 함수 (`noise(seed, t)`), 호출 횟수에 의존 금지 |
| 파티클 / 이펙트 프리팹 | Event 로 시작. seek 로 지나치면 안 보임. 에디터용 `on_scrub` + `restart(local_t)` 선택 구현 |
| 관성 기반 2차 모션 (스커트, 로프, 지팡이 흔들림) | 평가하지 않고 원래 코드에 맡김. seek 직후 한 번 `settle()` 호출 훅 |
| Foot IK, 제자리 발 디딤 | 포즈 결과 위에 매 프레임 다시 계산되는 순수 후처리로 취급. 상태를 가지는 부분(디딘 발)은 seek 시 리셋 |
| 물리 (떨어지는 파편) | 시퀀스 밖. Event 로 시작만 |

트랙은 `seeked(target, ctx)` 콜백을 구현해 "불연속 이동이 일어났다"를 통지받는다 (리셋 / settle 용).

## 5. 서브시퀀스, 샷, 테이크

- `CineSubTrack` 구간 = 다른 `CineSequence` 참조 + `clip_in` + `rate` + 루프. 자식의 시간 = 구간 로컬 시간.
- 평가는 재귀. 자식의 바인딩은 (a) 자식 것 그대로, (b) 부모가 `binding_map`(자식 id -> 부모 id)으로 오버라이드.
- 자식의 `origin`은 부모 origin * 구간의 `offset` Transform.
- 자식의 Event 는 부모 시계 기준으로 "지나감"을 판정한다 (구간 경계에서 누락 / 중복 없게 `prev` / `now`를 자식 시간으로
  변환해 넘김). 자식의 Gate 는 부모 시간을 멈춘다.
- `CineShotTrack` = 서브시퀀스 구간 + 그 구간 동안 자식의 카메라 컷을 부모 출력으로 올림. 샷 리스트(Opening)가
  이 형태에 맞다.
- **Takes**: 샷 구간은 `takes: Array[CineSequence]`와 `take_index`를 가진다. 에디터에서 "새 테이크"는 현재 테이크를
  파일로 복제(`<name>_t02.tres`)하고 목록에 추가한다. 런타임은 `take_index`의 것만 로드한다.
- 순환 참조는 로드 시 검사해 거부한다.

## 6. 확장 API (범용성의 핵심, D1)

플러그인은 `src/`를 절대 참조하지 않는다. 프로젝트의 `src/cutscene/register.gd`가 시작 시 1회 등록한다
(`@tool`. 에디터에서는 플러그인이 프로젝트 설정 `cine_sequencer/register_script` 경로를 읽어 호출한다).

### 6.1 CineRegistry

```gdscript
CineRegistry.register_track(script: Script, info: Dictionary)
#   info: { name: "Pose", menu: "Character/Pose", binding_filter: Callable(node) -> bool,
#           master: false, order: 10, color: Color, icon: Texture2D }
CineRegistry.register_adapter(name: StringName, factory: Callable)      # 6.2
CineRegistry.register_ease(name: StringName, fn: Callable)              # 3.6
CineRegistry.register_sampler(name: StringName, sampler: Callable)      # TOOLS: 녹화용
CineRegistry.register_time_source(name: StringName, source: Callable)   # 7장
```

### 6.2 어댑터

바인딩이 가리키는 것은 노드지만, 프로젝트 트랙이 다루고 싶은 것은 노드를 감싼 프로젝트 객체일 수 있다
(이 프로젝트: `Node3D` 루트 -> `Humanoid`).

- `CineBinding.adapter`에 이름을 적으면, 바인딩 해석 때 `factory.call(node, ctx)`의 반환값이 캐시된다.
- 트랙은 `ctx.adapter(binding_id)`로 꺼낸다. 런타임에서는 이미 있는 객체를 찾아 돌려주고(예: `main.views`),
  에디터에서는 대역 노드로 새로 만든다. 이 차이는 프로젝트의 factory 안에 가둔다.
- 재생이 끝나면 `ctx`가 어댑터의 `cine_release()`(있으면)를 부른다.

### 6.3 트랙 스크립트가 구현할 것

| 항목 | 필수 | 설명 |
|---|---|---|
| `evaluate(t, active, target, ctx)` | 예 | 4.3 |
| `capture` / `restore` | restore 또는 from_current 를 지원하려면 | |
| `seeked(target, ctx)` | 아니오 | 4.8 |
| `channels()` | 수치 키가 있으면 | 채널 이름, 형, 기본값, 범위. 커브 에디터와 키 버튼이 읽는다 |
| `section_label(section)` | 아니오 | 타임라인 막대에 쓸 글자 |
| `key_properties(section, key)` | 아니오 | 키 / 구간 선택 시 인스펙터에 보일 편집 속성 (enum 목록 포함) |
| `validate(section, ctx)` | 아니오 | 검증 패널용 경고 목록 반환 (EDITOR 10) |
| `bake(section, ctx)` | 아니오 | 에디터 명령 "Bake": 런타임 의존 데이터를 미리 계산 (nav 경로 등) |

## 7. CinePlayer

```gdscript
var sequence: CineSequence
var origin                      # Transform3D or Node3D (followed every frame when a node)
var output_camera: Camera3D     # DESIGN_CAMERA
var play_rate := 1.0
var time_source: Callable       # () -> delta seconds. default: process delta
var time_scale_sink: Callable   # (scale) for Time track scope world
var game_camera: Callable       # () -> { transform, fov } for gameplay blend in / out

func bind(id: StringName, node: Node) -> void
func play(from := 0.0) -> Signal            # awaitable: emits `finished`
func play_range(from_marker, to_marker) -> Signal
func pause() / resume() / stop()            # stop: restore tracks apply, spawnables freed
func seek(t: float) / seek_marker(name)
func skip() -> void                         # 7.1
func open_gate(name: StringName) -> void
func abort() -> void                        # 7.2

signal finished
signal event(name: StringName, args: Array)
signal gate_reached(name: StringName)
signal cut(camera_binding_id: StringName)   # camera cut changed (HUD, audio listener, occlusion)
```

- 프로젝트의 `Task` 흐름에 맞추는 것은 프로젝트 쪽 얇은 래퍼(`src/cutscene/`)가 `finished`를 `Task`로 감싼다.
  플러그인은 `Task`를 모른다.
- `time_source`: 이 프로젝트는 `GameClock`(슬로우 모션, 일시정지)을 연결한다.
- 재생 시작: 바인딩 해석 -> `required` 검사 -> restore / from_current 트랙 `capture` -> 스포너블 준비 -> 첫 평가.

### 7.1 skip

1. 모든 게이트를 연다.
2. 현재 시각부터 끝까지의 Event 중 `on_skip` 플래그가 있는 것만 시간 순서로 발동.
3. 끝 시각으로 seek 해 평가 1회 (끝 상태가 정확히 나온다. 순수 평가 덕분).
4. 게임플레이 블렌드 아웃은 생략하거나 짧게 (`skip_blend`, 기본 0).
5. `finished`.

### 7.2 abort

전투 중 종료(`Task.abandon_all`)나 씬 전환 때 부른다. 이벤트 없이 즉시 중단, restore 트랙 복구, 스포너블 해제,
`output_camera` 손 뗌. `CinePlayer`가 트리에서 나갈 때(`_exit_tree`)도 자동으로 수행한다.

## 8. CineBuilder (코드로 시퀀스 만들기)

수직 슬라이스(D7)와 컷씬 이전의 주력 도구. 옛 코드의 숫자(ms, 위치, 이징 이름)를 그대로 받아 `.tres`를 만든다.

```gdscript
var b := CineBuilder.new(length_s, fps)
var hero := b.possess("hero", {adapter = "humanoid", preview = preload(".../dohyun_daily.tscn")})
var cam := b.spawn_camera("cam_a")
b.track(hero, "Pose").section(0.0, 4.2).key(0.35, "searchPocket", {ease = "in_out", blend_ms = 230})
b.transform(cam).pos_key(0.0, Vector3(...)).pos_key(1.2, Vector3(...), "in_out")
b.cut(0.0, cam).blend_in(0.6, "in_out")
b.marker("take", 3.1, "gate")
b.event(3.1, "pickup", {on_skip = true})
b.save("res://assets/cutscenes/cd_pickup.tres")
```

- ms 단위 입력 헬퍼(`at_ms`)와 "앞 키에서 이어서"(`then(duration_ms)`) 커서를 준다. 옛 코드가 `await` 사슬이라
  누적 시간으로 옮기기 쉽게.
- 빌더 스크립트는 `tools/cutscene/build_<name>.gd`에 두고 headless 로 실행한다. 사용자가 에디터에서 그 시퀀스를
  손대기 시작하면 그 빌더는 다시 돌리지 않는다 (덮어씀 방지: 빌더는 대상 파일에 `authored = true` 메타가 있으면
  거부하고, 에디터는 첫 편집 저장 때 그 메타를 켠다).

## 9. export 필터

지금 `export_presets.cfg` 두 프리셋 모두 `exclude_filter="tools/*, build/*, addons/*"`라서 addons 전체가 빌드에서
빠진다. 런타임이 addons 안에 있으므로 다음으로 바꾼다.

```
exclude_filter="tools/*, build/*, addons/scene_start/*, addons/cine_tools/*, addons/cine_sequencer/editor/*, addons/cine_sequencer/plugin.gd, addons/cine_sequencer/plugin.cfg"
```

- `build_release.bat`로 실제 빌드해 릴리스에서 시퀀스가 재생되는지 확인한다 (0단계).
- `addons/README.md`의 "excluded from export" 문구를 고친다.
- export 에서 빠지는 폴더의 스크립트에는 `class_name`을 쓰지 않는다. 전역 클래스 캐시에는 남는데 pck 에는 없는
  상태가 되어 로드 오류의 원인이 된다. 그 폴더 안에서는 `preload` 상수로 서로 참조한다.
- 게임 코드가 `cine_tools`를 직접 참조하지 않는다. 디버그 진입은 `ResourceLoader.exists` 확인 후 `load()` (TOOLS 2).
- `runtime/`의 스크립트 중 에디터 미리보기에서도 도는 것은 `@tool`이어야 한다 (전부 해당).

## 10. 성능

- 평가 비용은 작다. 주의할 것은 바인딩 해석(재생 시작 시 1회)과 채널 키 탐색(직전 인덱스 캐시 후 이웃부터 탐색).
- 비활성 트랙(활성 구간 없음, 외삽 none)은 건너뛴다.
- 스포너블 템플릿은 `play()` 전에 `prepare()`로 미리 로드 / 인스턴스할 수 있게 한다 (첫 프레임 끊김 방지, 셰이더
  컴파일은 프로젝트의 `ShaderKeep`가 담당).
