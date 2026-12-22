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
- **트랙 데이터와 동작을 분리한다 (결정 D11).** 0단계 시험 결과, `.tres`가 참조하는 스크립트 파일이 없으면 Godot
  로더는 시퀀스 전체를 로드하지 못한다 (`[ext_resource] referenced non-existent resource`). 그래서 시퀀스 파일은
  플러그인 스크립트만 참조한다. 기본 트랙은 플러그인 안의 서브클래스, 프로젝트 트랙은 `CineTrack` 데이터
  (`type` = 등록 이름, `settings`, 구간)로 저장하고 동작은 등록된 `CineTrackHandler`가 맡는다 (6장). 핸들러가 등록되지
  않은 트랙은 "missing": 로드 / 재저장 시 데이터가 그대로 남고 평가에서 빠진다. 에디터는 회색 레인으로 그린다
  (시험: `tests/unit/test_extension.gd` `test_missing_track_type_survives`).
- 같은 스크립트의 새 버전이 모르는 필드는 `CineTrack._extra`에 보존된다 (`_set` 훅).

### 3.2 CineSequence

| 필드 | 형 | 설명 |
|---|---|---|
| `format_version` | int | 3.1 |
| `length` | float | 초 |
| `fps` | int | 표시 / 스냅용. 기본 30 |
| `bindings` | Array[CineBinding] | |
| `master_tracks` | Array[CineTrack] | 카메라 컷, 서브시퀀스, 샷, 마스터 이벤트, 시간, 페이드 |
| `markers` | Array[CineMarker] | 4.6 |
| `marker_groups` | Array | 에디터 마커 그룹 `{name, visible}`. 런타임은 읽지 않는다 |
| `play_range` | Vector2 | 에디터 재생 범위 (저장은 하지만 런타임은 무시) |
| `folders` | Array | 아웃라이너 폴더 (`CineFolder`, 중첩 가능). 런타임은 `enabled` 만 읽는다 (끄면 안의 트랙 전부 꺼짐) |

### 3.3 CineBinding

| 필드 | 형 | 설명 |
|---|---|---|
| `id` | StringName | 생성 시 고정되는 고유 문자열. 이름이 바뀌어도 유지. `bind(id, node)`의 키 |
| `name` | String | 표시 이름 |
| `kind` | possess / spawn | |
| `lookup` | 사전 | possess: `path`(NodePath, 씬 루트 기준), `unique`(`%Name`), `group` 중 하나. 없으면 런타임 오버라이드 전용 |
| `runtime_bound` | bool | possess: 게임에서는 `lookup` 을 쓰지 않고 `bind()` 만 기다린다. 에디터 미리보기는 `lookup` 을 쓴다 |
| `template` | PackedScene | spawn: 재생 중 인스턴스할 씬 |
| `spawn_class` | StringName | spawn: 씬 대신 만들 내장 클래스. `EMPTY_CLASSES` 면 Empty Node |
| `spawn_type` | String | spawn: 프로젝트가 등록한 노드 타입 이름 (6.4). 미등록이면 데이터만 유지하고 스폰하지 않는다 |
| `preview_template` | PackedScene | possess 인데 에디터에는 없는 노드(런타임에 만드는 캐릭터)의 **미리보기 대역**. 에디터에서만 스폰 |
| `preview_transform` | Transform3D | 대역의 초기 위치 (origin 상대) |
| `required` | bool | true 인데 재생 시 해석 실패면 `play()`가 오류를 내고 재생하지 않음 |
| `tracks` | Array[CineTrack] | |
| `children` | Array[CineBinding] | 하위 노드 바인딩 (캐릭터의 무기 등). `lookup.path`는 부모 기준 |
| `adapter` | StringName | 6.2의 어댑터 이름 ("" = 노드 그대로) |

**미리보기 대역이 필요한 이유**: 캐릭터를 맵 씬에 두지 않고 게임 코드가 런타임에 만드는 프로젝트가 많다 (플레이어,
파티원, 스폰되는 적). 이런 대상은 UE의 Possessable처럼 "씬에 있는 노드"로 잡을 수 없으므로, 에디터에서는
`preview_template`을 띄워 그 자리에 세운다. 런타임에서는 `bind()`로 실제 노드를 끼운다.

**Empty**: 자식 중 스폰 바인딩은 Empty 의 노드 아래에 만든다. 그 노드의 Transform 트랙은 `use_origin` 과 관계없이 부모
기준이다 (`CineContext.nested`). KEEP 으로 남는 자식은 Empty 가 없어지기 전에 밖으로 옮긴다.

### 3.4 CineTrack / CineSection

`CineTrack`:

| 필드 | 설명 |
|---|---|
| `type` | 프로젝트 트랙의 등록 이름. 기본 트랙은 "" (스크립트가 종류를 정함) |
| `id` | 고유 문자열 (Undo, 폴더, 라이브 링크가 참조) |
| `sections` | Array[CineSection] |
| `enabled`, `locked` | enabled false: skipped in the game and the editor (the former `muted` loads as `enabled = not muted`, `solo` is dropped). locked: editor only, saved. `CineBinding` has both too, for every track below it |
| `completion` | keep / restore |
| `eval_in_editor` | false 면 에디터 미리보기에서 건너뜀 (게임 전용 효과) |
| `settings` | 프로젝트 트랙의 트랙 단위 설정 (핸들러가 키를 정함) |
| `condition`, `row_conditions` | 트랙 조건, 줄(`CineSection.row`)마다의 조건 (4.9) |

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
| `hold_until_done`, `hold_gate` | 구간 끝에서 `hold_gate`가 열릴 때까지 시간을 멈춤 (4.6) |
| `channels` | 사전 이름 -> CineChannel (트랙 종류가 정의) |
| `items` | 수치가 아닌 키 배열. 각 항목은 `t`(구간 로컬 초)를 가진 사전 (이벤트 키, 포즈 키 등) |
| `params` | 트랙별 구간 설정 (컷의 카메라 바인딩, Attach 부모 등) |
| `condition` | 구간 조건 (4.9) |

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
| Camera Cut (마스터), Noise, Shake, Rig | 마스터 / 카메라 | DESIGN_CAMERA | |
| Sub, Shot | 마스터 | 5장 | |
| Audio | 바인딩(3D) 또는 마스터 | 구간 = AudioStream, 볼륨 채널 | 8단계. seek 시 재생 위치 맞춤 |
| AnimationPlayer | AnimationPlayer | 구간 = 애니메이션 이름 | 8단계. `seek(local_t, true)` 로 평가 |
| Path Follow | Node3D | 구간 = Path3D 바인딩, `position` 채널 | 3.7 (2026-12-21) |
| Bone | Skeleton3D | `bones` 목록, 뼈마다 위치 / 회전 / 스케일 9 채널 | 3.8 (2026-12-21). 애니메이션 굽기가 만든다 |

Implemented (stage 8):

- Audio (`tracks/audio_track.gd`, `CineAudioTrack`, master or binding, clips on sub tracks): params `stream`, `bus`;
  channel `volume_db`; the ease weight fades it; local time = position in the sound, rate = speed (pitch follows).
  A master track plays through an `AudioStreamPlayer` it makes under the CinePlayer; a binding through the bound node
  when it is an `AudioStreamPlayer` / 2D / 3D (first sub track), else a player made under the node. Only playback
  sounds: a seek stops it, the next played frame starts it at the matching place (re-synced past 0.15 s of drift),
  pause pauses it, the end stops it and frees the players it made. Not done: waveform drawing, dropping a sound file
  on the timeline.
- Animation Player (`tracks/anim_player_track.gd`, `CineAnimPlayerTrack`): param `animation`; the bound
  `AnimationPlayer` (or the bound node's first one) is switched to manual processing during the session and evaluated
  with `seek(position, true)` (seek equals play); a looping animation wraps, another holds its end; overlapping
  sections: the larger ease weight wins. At the end its processing mode comes back; KEEP leaves it paused on the last
  pose, RESTORE puts back the animation and position it had.
- New track hooks for them: `CineTrack.paused(target, ctx, on)` and `ended(target, ctx)` (CinePlayer pause / resume
  and the end of a session, through `CineEvaluator.notify_paused` / `notify_ended`); `CineContext.track_state` for
  per session objects. Builder: `audio(binding_or_null, start, end, stream, opts)`, `anim_player(binding, start, end,
  animation, opts)`.

### 3.6 CineChannel 과 키 보간

키 = (시간, 값, 보간 모드, 입력 / 출력 탄젠트, 입력 / 출력 가중치, 플래그).

| 보간 모드 | 의미 |
|---|---|
| `constant` | 다음 키까지 값 유지 |
| `linear` | 선형 |
| `ease` | **이징 프리셋**: 이 키에서 다음 키까지 `preset(u)` 로 보간. 프리셋 이름은 키에 저장 |
| `cubic` | 베지어. 탄젠트 모드 auto / user / break, 가중 탄젠트 옵션 |

**이징 프리셋이 꼭 필요한 이유**: 코드로 짠 컷씬과 트윈은 대부분 이름 있는 이징(in_out 등)으로 움직인다. 이를
시퀀스로 옮길 때 베지어로 근사하면 원래 움직임과 달라진다. 프리셋은 `CineRegistry.register_ease(name, callable)`로
등록하고, 코어가 기본 세트(linear, in / out / in_out 의 quad, cubic, quart, expo, back, sine)를 넣는다. 프로젝트는
자기 이징 함수들을 같은 이름으로 등록해 수식이 정확히 같게 할 수 있다.

커브 에디터에서 `ease` 키는 곡선으로 그려지지만 핸들이 없다. "베지어로 변환" 명령으로 `cubic`으로 바꿀 수 있다
(근사, 되돌리기 가능).

- Implemented (stage 6): `CineChannel.ease_to_cubic(i)` searches a grid of handle lengths (weighted tangents) and
  fits the two control heights by least squares on samples of the preset; the result is within 1 % of the
  value span for the in_out cubic / sine and quad presets (`tests/unit/test_curves.gd`). The sides of the two
  keys that face other segments keep their slopes. `CineChannel.fit(times, values, tolerance)` builds few keys
  from dense samples (greedy: add the worst sample until all are within the tolerance; each key cubic with a
  user tangent from the samples' slope), `reduce_range(a, b, tolerance)` runs it on the keys between a and b
  (the outer sides of the range ends keep their slopes). Recording bake (TOOLS 3.5) uses `fit`.
- 커브 필터 (2026-12-21, `CineCurveFilter`, 키 줄이기 옆, EDITOR 10). 모두 채널의 local time [a, b] 안의 키 값만 바꾼다.
  - `unwrap(c, a, b, period)`: 각 키를 앞 키에 가장 가깝게 한 바퀴(360 또는 TAU) 단위로 옮김. 범위 첫 키는 범위 앞
    키를 따른다. 기울기는 그대로.
  - `euler_filter(cx, cy, cz, a, b)`: Node3D 의 YXZ 순서(x 가 가운데 축)에서 (x, y, z) 와 같은 회전
    (180 - x, y + 180, z + 180) 중 앞 키에 가까운 쪽을 고르고 축마다 unwrap. 세 채널의 키 시간이 같아야 하고
    다르면 축마다 unwrap 만. 뒤집힌 키는 x 의 user 기울기 부호를 바꾼다.
  - `smooth(c, a, b, kind, strength)`: GAUSSIAN 은 시간 가중 평균 (sigma 초, 3 sigma 안의 키), BUTTERWORTH 는
    2차 저역 통과를 앞뒤로 한 번씩 (지연 없음, 키를 평균 간격의 표본으로 보고 끝은 홀수 반사로 채움, cutoff 는
    표본 주파수의 0.45 배까지). 키가 범위 밖으로 이어지면 범위 양 끝 키는 고정. user / break 기울기 키는 새 이웃의
    기울기(user)로. 키 3개 미만이면 아무것도 안 함.

Vector3, Color, Transform 은 성분별 채널로 나눈다. 회전은 오일러 채널로 저장하되, 구간 옵션 `quat_interp`가 켜져
있으면 평가 때 인접 키를 쿼터니언 slerp 한다 (짐벌 문제 회피. 기존 코드의 `slerp` 카메라 회전과 맞추는 용도).

### 3.7 Path Follow 트랙 (2026-12-21)

`CinePathTrack` (등록 이름 `Path`, 메뉴 "Path Follow"). 바인딩 노드를 Path3D 를 따라 움직이는 범용 트랙이다
(캐릭터의 경로 걷기, 수레, 새). 걷기 사이클은 넣지 않는다: 경로를 따라가는 속도를 속성 하나에 써서 프로젝트의 걷기
애니메이션(AnimationTree 파라미터 등)이 따라가게 한다.

- 구간 params: `path` (Path3D 바인딩 id), `units` (`ratio` 0..1 또는 `meters`, 구간마다 고름), `orient` (`path`:
  경로 방향 + 경로의 up / tilt, `yaw`: 월드 위축으로만 돌아 똑바로 섬 (캐릭터, 에디터 기본), `keep`: 노드 회전 유지),
  `face` (`-z` Godot 앞, `+z` 앞이 +Z 인 모델), `speed_property` (속도를 받을 속성 경로: 노드 자신의 `"speed"`,
  `"position:y"` 또는 아래 노드의 `"AnimationTree:parameters/walk/blend_position"`), `speed_scale` (곱, 기본 1).
- 채널: `position`, `offset.x / y / z` (경로 프레임: x 오른쪽, y 위, z 뒤), `turn` (방향을 정한 뒤 위축으로 더
  도는 각, 도).
- 프레임은 Rail 리그와 같은 함수 (`CineRigRailTrack.rail_frame`). 경로 노드의 씬 위치를 그대로 쓰고
  `CinePlayer.origin` 은 적용하지 않는다. 노드의 스케일은 유지.
- 속도: `position` 채널의 기울기(앞뒤 1/240 초 차분) x 구간 rate (x 경로 길이, ratio 일 때), 절댓값, m/s (시퀀스 시간
  기준). 시간의 순수 함수. 구간 가중치를 곱하고 겹친 구간은 더한다.
- 가중치 블렌드의 기준: 같은 바인딩의 Transform 트랙이 지금 활성이면 그것이 쓴 값, 아니면 재생 시작 때 캡처한 값
  (지난 프레임에 이 트랙이 쓴 값이 아님: seek == 재생). restore 는 transform 과 속도 속성을 돌린다.
- 순서 -100: Transform(-200) 뒤, 프로젝트 트랙(0, 속도를 읽는 걷기 애니메이션)과 Attach(200) 앞.
- 빌더: `CineBuilder.path_follow(binding, path_binding, start, end, from, to, opts)`.

### 3.8 가져온 애니메이션 굽기와 Bone 트랙 (2026-12-21)

FBX / glTF 를 가져오면 Godot 임포터가 AnimationPlayer 와 Animation 을 만든다. 에디터의 "Bake Animation" 은 그
Animation 을 시퀀스의 키로 바꾼다 (카메라만이 아니라 가져온 씬의 노드 전반). 굽고 나면 시퀀서 키라서 다른 키처럼
고치고 섞는다.

- 입력: 바인딩과 그 노드, Animation 과 그 경로의 기준 노드 (AnimationPlayer 의 `root_node`). 바인딩 노드 바깥을 가리키는
  트랙은 건너뛴다. 아래 노드는 자식 바인딩으로 (없으면 만든다, lookup 경로는 바인딩 노드에서).
- 한 구간, 시작은 플레이헤드, 길이는 애니메이션 길이. 시퀀스 fps 로 샘플.
- 노드의 위치 / 회전 / 스케일 트랙 -> Transform 트랙 (`use_origin` 끔: 노드의 로컬 값). 회전은 YXZ 오일러(도), 굽는 중
  오일러 필터 (3.6 의 커브 필터) 로 한 바퀴 튀지 않게.
- 뼈 트랙 (`"Skeleton3D:뼈"`) -> 스켈레톤 바인딩의 Bone 트랙 (`CineBoneTrack`).
- 값 / 베지어 트랙 (숫자, 벡터, 색, bool, int; 카메라 fov 가 이것) -> Property 트랙. bool / int 는 상수 키. 블렌드 셰이프
  -> `blend_shapes/이름` Property 트랙.
- 메서드, 오디오, 애니메이션 트랙은 굽지 않는다 (보고에 이유와 함께).
- 키 줄이기 (사용자 선택): 켜면 `CineChannel.fit` 으로 허용 오차 0.001 (값 단위, 회전은 도) 안에서 적은 키, 끄면 매
  프레임 선형 키. 에디터 메뉴의 "Reduce Keys" 체크 (기본 켬).
- undo 한 번. 구운 뒤 원래 AnimationPlayer 의 자동 재생은 사람이 끈다 (게임에서 같이 돌면 키 위에 덮어쓴다; 로그로 알림).

Bone 트랙 (`CineBoneTrack`, 등록 이름 `Bone`, 순서 -190: Transform 바로 뒤):

- `bones` 에 뼈 이름 목록. 뼈마다 채널 `"뼈/loc.x / y / z"`, `"뼈/rot.x / y / z"` (YXZ 오일러, 도), `"뼈/scale.x / y / z"`.
  값은 뼈의 pose 공간 (`Skeleton3D.set_bone_pose_*` 가 받는 값).
- 구간에 없는 채널은 캡처한 포즈를 유지, 채널이 하나도 없는 뼈는 건드리지 않는다. restore 는 캡처한 포즈로.
- 서브시퀀스의 값 배율 (5.1) 을 Transform 트랙처럼 받는다. 에디터의 오일러 필터가 뼈 회전도 다룬다.
- 검증: 스켈레톤에 없는 뼈 이름은 경고.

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

많은 컷씬이 "지금 서 있는 곳, 지금 포즈"에서 시작한다 (예: 플레이어가 발동 영역 안 임의 위치에 있을 때 시작되는
이벤트).
구간에 `from_current`를 켜면:

- `play()` 순간(또는 그 구간의 바인딩이 처음 해석된 순간) `capture()`로 값을 잡아 `ctx.pre[track.id]`에 둔다.
- `ease_in` 동안 가중치 `w`로 `lerp(pre, section_value, w)`.
- seek 으로 그 구간 한가운데에 떨어져도 `pre`는 재생 시작 때 잡은 값이므로 결과는 "그 재생 안에서" 결정적이다.
- 에디터 미리보기에서는 `pre` = 대역의 `preview_transform` / 기본 포즈.

Transform 의 "현재 위치에서 시작해 상대 이동"은 `from_current` 대신 구간 `blend = relative` 또는
`CinePlayer.origin`을 그 캐릭터 위치로 주는 방식으로 푼다. 셋 중 무엇을 쓸지는 컷씬마다 고른다.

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

`CineMarker`: `time`, `name`, `color`, `kind`. `group` / `hidden` 은 에디터 표시용.

| kind | 의미 |
|---|---|
| `label` | 이름표. `play_range("a", "b")`, `seek_marker("a")`의 대상, 에디터 스냅 대상 |
| `gate` | 조건이 풀릴 때까지 시간이 이 지점을 넘지 못한다 |
| `loop_gate` | 조건이 풀릴 때까지 `[loop_from, time]` 구간을 반복한다 (대기 중 숨쉬기 같은 루프) |

Gate 가 필요한 이유: 대사는 플레이어 입력을 기다리고, 상호작용(`await f._use(t)`)이나 nav 걷기는 길이가 고정이
아니다. 시퀀스 시간은 결정적이어야 하므로 "가변 길이"를 시간 흐름이 아니라 **정지**로 표현한다.

- 게이트는 이름을 가진다. `CinePlayer.open_gate(name)`으로 푼다. 게이트에 도달하면 `gate_reached(name)` 시그널.
- 트랙이 게이트를 대신 쥘 수도 있다: 구간 옵션 `hold_until_done`. 프로젝트의 대사 트랙이 이걸 쓰면, 대사 구간 끝에
  도달했는데 플레이어가 아직 넘기지 않았으면 시간을 멈춘다.
- 게이트에서 멈춘 동안에도 평가는 매 프레임 돈다 (Repeater, 노이즈, additive 구간은 계속 살아 있음). 이를 위해
  플레이어는 `time`(멈춤)과 `wall`(재생 시작 후 실제 흐른 시간, 멈추지 않음) 두 시계를 `ctx`에 준다. 노이즈는 `wall`
  기준.
- `skip()`은 모든 게이트를 연다. 에디터 미리보기에서 게이트는 무시된다 (툴바 토글로 "게이트에서 멈춤" 가능).
- **게이트 시각에 시작하는 구간** (3단계에서 추가): 시간이 t 에 멈춰 있는 동안(게이트, `hold_until_done` 끝)에는
  정확히 t 에 시작하는 구간(`pre` 외삽 없음)을 아직 시작 전으로 본다 (`ctx.holding`, `CineEvaluator.not_started_at_hold`).
  게이트가 열리면 시작한다. 이유: 대기 중에 게임 코드가 같은 대상을 움직이는데(데모의 걷기 사이클), 게이트 시각에
  걸친 구간이 매 프레임 기준 포즈를 덮어써서 싸웠다. 구간을 게이트 뒤로 조금 미루는 우회는 프레임 스냅 편집에서
  표현할 수 없다. seek(t)는 멈춤이 아니므로 그 구간을 평가한다 (시험: `test_player.gd`
  `test_section_at_gate_starts_when_opened`).
- **가변 길이 구간은 Gate 로 표현한다** (결정 D12, 3단계 확정). 길이가 게임에 달린 일(목표까지 걷기, 상호작용)은
  이벤트로 시작하고 같은 시각의 게이트에서 기다린다. 게임이 끝나면 `open_gate`. 속도 채널 적분 방식은 쓰지 않는다.
  골든 비교는 `--align markers` (TOOLS 4.3). 데모 컷씬 A 의 `walk` / `walked`가 예.

### 4.7 Time 트랙

마스터 트랙. 채널 `scale` (기본 1).

- `scope = sequence`: 이 시퀀스의 진행 속도만 바꾼다 (UE Play Rate track).
- `scope = world`: `CinePlayer.time_scale_sink` 콜백으로 값을 내보낸다 (UE Time Dilation). 프로젝트가 자기 게임
  시계의 슬로우 모션에 연결한다. 에디터에서는 무시.
- 순수 함수를 지키기 위해 시퀀스 시간 `t`는 "재생 시계 시간의 적분"으로 얻는다: `t = integral(scale)`. seek 은 `t`를
  직접 지정하므로 영향 없음.
- 키는 시퀀스 자신의 시간으로 읽는다 (`dt / dc = scale(t)`, c = 시계). 그래서 scale 0 은 시간을 영원히 멈춘다:
  `scope = sequence`의 scale 은 `CineTimeWarp.MIN_SCALE` (0.01) 아래로 내려가지 않는다 (음수도 0.01). 여러 Time
  트랙은 곱한다. `world`는 자르지 않는다 (게임 일시정지 0 도 프로젝트의 몫).
- **자식 시퀀스의 Time 트랙** (2026-12-21): 자식의 Time 트랙은 자식 내용만 느리게 / 빠르게 한다 (UE 서브시퀀스의
  Play Rate 와 같음, 부모 시계와 부모의 다른 트랙은 그대로). 섹션의 로컬 시간(`clip_in + (t - start) * rate`)이
  자식의 **시계**이고, 자식의 `CineTimeWarp`가 시계를 자식 시간으로 바꾼다. `clip_in`은 시계 초 (구간 왼쪽 끝
  다듬기의 `clip_in += d * rate`가 그대로 맞다). 루프 주기는 시계 길이, 루프 안 끝 고정도 시계 길이에서.
  - 표: 짝수 간격(프레임당 2개, 16 ~ 8192) + scale 이 바뀔 수 있는 곳(구간 / ease 경계, 키 시간)을 절점으로, 칸마다
    중점에서 `1 / scale`을 적분한다. 일정한 scale 은 정확하다. 사이는 선형, 양방향 이분 탐색. 범위 밖은 끝의 scale 로
    늘린다.
  - 캐시: `CineSequence.time_warp()`가 Time 트랙의 지문(키, 구간 값, enabled)이 바뀌면 다시 만든다. 평가기는 평가,
    `gate_markers`, `hold_sections` 때 자식 워프가 바뀌었는지 보고 게이트 / hold 끝의 루트 시간을 다시 계산한다
    (에디터에서 키를 고치면 세션을 새로 열지 않아도 따라간다).
  - 소리: `ctx.speed` = `play_rate` x 루트 scale x (섹션 rate x 자식 scale)의 곱. 오디오 트랙의 pitch 가 이것을 따른다
    (루트 Time 트랙으로 느리게 해도 소리가 제 속도로 나가던 것도 함께 고침). AnimationPlayer 트랙은 매 프레임 위치로
    seek 하므로 따로 할 일이 없다.
  - 부모 구간 길이는 바꾸지 않는다. 에디터의 "Fit to the Child"가 끝을 자식 시계 끝에 맞추고, 타임라인은 자식이
    끝나는 곳(루프면 회차마다)에 세로선을 그린다 (EDITOR 2).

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

### 4.9 조건 (2026-12-21, UE 5.5 Conditions)

트랙, 구간, 트랙 줄(`row`)에 조건을 붙인다. 시간은 분기하지 않는다: 조건은 켜고 끌 뿐이고, 경우마다 다른 내용은
같은 시간대에 구간을 겹쳐 두고 조건을 반대로 준다 ("rich" / "!rich").

- 형태 (`CineCondition`, 저장은 Dictionary): `{all: [{flag, invert}, ...], every_frame}`. 플래그가 모두 참이면 성립
  (invert 면 거짓이어야). 빈 조건은 항상 성립. 편집용 글자 형태는 `"a, !b"`.
- 플래그는 플레이어가 준다: `CinePlayer.flag_fn` (`(name) -> bool`, 있으면 이것) 또는 `CinePlayer.flags`
  (Dictionary, 없는 이름은 false). `every_frame` 이 꺼져 있으면 그 재생에서 처음 물을 때 한 번 읽고 끝까지 쓴다
  (`ctx.condition_cache`, `CinePlayer.refresh_conditions()` 로 다시 읽음). 켜져 있으면 매 프레임 읽는다.
- 적용: 트랙 조건이 거짓이면 그 트랙은 enabled 가 꺼진 것처럼 평가에서 빠진다 (`CineEvaluator.conditions_pass`).
  구간 / 줄 조건이 거짓인 구간은 활성 목록에서 빠진다 (`live_active`). 구간을 직접 읽는 트랙(Camera Cut, Event)은
  `CineTrack.live_sections(ctx)` 를 쓴다. Sub / Shot 구간(또는 그 트랙)의 조건이 거짓이면 자식 전체가 빠지고, 자식의
  게이트도 멈추지 않는다 (`gate_live`). hold_until_done 구간은 조건이 성립할 때만 멈춘다 (`hold_live`). skip 의
  on_skip 이벤트도 같은 규칙.
- 순수성: 한 재생 안에서 한 번 읽는 조건은 seek == 재생을 지킨다. `every_frame` 조건은 게이트처럼 게임 상태에 달린
  외부 입력이다 (4.1 의 예외가 아니라 입력으로 본다).
- 꺼진 구간이 쓰던 값은 그대로 남는다 (구간 사이의 빈틈과 같음). 에디터는 플래그를 바꾸면 세션을 새로 열어 캡처값으로
  돌린다.
- 알려진 한계: relative 구간의 기준값(`mix`의 `active_at(s.start)`)은 조건을 보지 않는다. 바인딩 자체에는 조건이 없다
  (트랙에 준다).
- 빌더: `CineBuilder.condition(obj, "a, !b", every_frame)`, `CineBuilder.row_condition(track, row, ...)`.

## 5. 서브시퀀스, 샷, 테이크

- `CineSubTrack` 구간 = 다른 `CineSequence` 참조 + `clip_in` + `rate` + 루프. 자식의 시간 = 구간 로컬 시간.
- 평가는 재귀. 자식의 바인딩은 (a) 자식 것 그대로, (b) 부모가 `binding_map`(자식 id -> 부모 id)으로 오버라이드.
- 자식의 `origin`은 부모 origin * 구간의 `offset` Transform.
- 자식의 Event 는 부모 시계 기준으로 "지나감"을 판정한다 (구간 경계에서 누락 / 중복 없게 `prev` / `now`를 자식 시간으로
  변환해 넘김). 자식의 Gate 는 부모 시간을 멈춘다.
- `CineShotTrack` = 서브시퀀스 구간 + 그 구간 동안 자식의 카메라 컷을 부모 출력으로 올림. 샷 리스트로 짜인
  컷씬이 이 형태에 맞다.
- **Takes**: 샷 구간은 `takes: Array[CineSequence]`와 `take_index`를 가진다. 에디터에서 "새 테이크"는 현재 테이크를
  파일로 복제(`<name>_t02.tres`)하고 목록에 추가한다. 런타임은 `take_index`의 것만 로드한다.
- 순환 참조는 로드 시 검사해 거부한다.
- Implemented (stage 7): `CineSubTrack` ("Sub") and `CineShotTrack` ("Shot"), master tracks. Section params:
  `sequence`, `takes` / `take_index`, `loop`, `binding_map`, `offset`; time = the section's local time
  (`clip_in`, `rate`), held at the child's end unless `loop`. The evaluator flattens a child's tracks into the
  parent's entries under a `Scope` (sorted by order, then depth, so a child runs after the parent's tracks of the
  same order). While a child track evaluates, the context holds the child time (and prev time: events fire by the
  parent's clock, both sides of a loop wrap), `origin * offset`, the id map (`ctx.bid`: child ids ->
  `"<track id>@<section index>/<child id>"`, or the parent's id through `binding_map`) and the scope's own `pre`
  (child track ids can equal the parent's). The player resolves unmapped child bindings under the scoped ids
  (`CinePlayer.bind` takes them too). Child gates and hold sections stop the parent at their root time (first
  pass only when looping); skip fires the child's on_skip events. A Shot's child Camera Cut runs where it has a
  cut and wins over the parent's; a plain Sub's child cuts are ignored. A sequence that reaches itself is skipped
  with an error (`has_cycle`, `would_cycle` for the editor). A child's own Time tracks warp its time (4.7,
  `CineTimeWarp`: the section's local time is the child's clock). Not done: the editor rendering scopes as nested
  rows.

### 5.1 바인딩 위의 서브시퀀스와 값 배율 (2026-12-21, UE Template Sequence 대신)

UE 의 Template Sequence(바인딩 하나짜리 재사용 시퀀스)는 새 에셋 종류를 만들지 않고 지금의 Sub 위에 얹는다.

- Sub 트랙을 바인딩에도 둘 수 있다 (레지스트리 `master_ok`). 바인딩 위 Sub 구간의 자식은 **첫 바인딩**
  (`CineSubTrack.template_binding`, `bindings[0]`)이 그 바인딩 위에서 돈다: 평가기가 `binding_map` 에 그 항목을 쓴 것처럼
  매핑한다 (`_add_scope` 의 `owner_binding`). 저장되는 `binding_map` 은 그대로이고, 거기 명시한 항목이 있으면 그것이
  이긴다. 다른 자식 바인딩은 보통 Sub 처럼 자기 범위 id 로 해석된다 (검사 패널이 info 로 알림, 자식에 바인딩이 없으면
  경고). 매핑된 자식 바인딩의 하위 바인딩(`children`)은 그 노드 아래에서 찾는다. Shot 은 마스터 전용 그대로.
- 자식의 Transform 키는 보통 그 시퀀스의 origin 기준 절대값이므로, 어디서나 쓰는 템플릿은 구간 `blend` 를 additive /
  relative 로 둔다 (지금 위치 위에 "2 m 위로").
- **값 배율** (구간 params, 상수. 키 애니메이션은 하지 않음): `scale_loc`, `scale_rot`, `scale_scale` (기본 1) 과
  `prop_scales` (`{속성 경로: 배율}`). 위치 / 회전은 0 기준으로 곱하고 스케일은 1 기준 (`1 + (v - 1) * k`), 속성은
  0 기준 (float 성분만). 채널 표본에 곱한 뒤 섞는다 (`CineTrack.mix` 의 `k`, `around`). quat_interp 회전은 각도에
  곱한다. 중첩된 서브시퀀스의 배율은 곱해진다 (`Scope.scales`, `CineSubTrack.combined_scales`). 평가 중
  `ctx.value_scale` 에 들어가고 (`scale_of`, `prop_scale`), 마스터 Sub 에서도 같게 동작한다.
- 순환 검사, 미리보기 세션 지문, 라이브 사본, 조건 플래그 목록은 바인딩의 Sub 트랙도 본다 (`CineSubTrack.sub_tracks_of`).
- 빌더: `CineBuilder.sub_on(binding, start, end, child, opts)`.
- 함께 고침: Transform 트랙이 기저를 `Basis(q).scaled(scl)` (부모 축으로 스케일)로 만들어, 돌아간 노드의 불균일
  스케일이 틀렸다. `Basis(q) * Basis.from_scale(scl)` (Node3D 와 같은 순서)로 바꿈.

## 6. 확장 API (범용성의 핵심, D1)

플러그인은 게임 코드를 절대 참조하지 않는다. 프로젝트 쪽 등록 스크립트가 시작 시 1회 등록한다
(`@tool`, `static func register()`. 에디터에서는 플러그인이 시작할 때 프로젝트 설정
`cine_sequencer/register_script` 경로의 스크립트를 `CineRegistry.load_project_registration()`으로 부른다. 게임은
같은 함수를 부르거나 자기 스크립트를 직접 부른다). 예: `demo/demo_register.gd`.

- 레지스트리는 정적 변수에 등록 내용을 담는다. 프로젝트의 Callable / 핸들러가 남은 채 엔진이 종료되면 종료 시점에
  segfault 가 난다 (3단계 발견, 4.7 에서도 재현). 그래서 플러그인은 `_exit_tree`에서 `CineRegistry.clear()`를
  부르고, `-s`로 도는 스크립트(빌더, 시험 실행기)도 `quit()` 전에 부른다. 게임은
  등록한 노드의 `_exit_tree`에서 부른다 (`demo_world.gd`: `--quit`, 창 닫기, 씬 전환을 모두 덮는다). 이것과 별개로 4.5 에서만 나던 종료
  segfault 는 2026-12-21 에 다시 돌려 보니 나지 않았다 (원인은 확인하지 않음, README 진행 기록).

### 6.1 CineRegistry

```gdscript
CineRegistry.register_track(handler: CineTrackHandler or Script, info: Dictionary)
#   info: { name: "Pose", menu: "Character/Pose", binding_filter: Callable(node) -> bool,
#           master: false, order: 10, color: Color, icon: Texture2D }
#   name 은 시퀀스 파일에 저장된다 (CineTrack.type). 바꾸면 기존 시퀀스의 트랙이 missing 이 된다.
CineRegistry.register_node(type: CineNodeType or Script)                # 6.4
CineRegistry.register_adapter(name: StringName, factory: Callable)      # 6.2
CineRegistry.register_ease(name: StringName, fn: Callable)              # 3.6
CineRegistry.register_sampler(name: StringName, sampler: Callable)      # TOOLS 3.1: 녹화용
#   기본 샘플러: transform, camera, property:<path>. CineRegistry.sampler(name)으로 꺼낸다
CineRegistry.register_time_source(name: StringName, source: Callable)   # 7장
```

### 6.2 어댑터

바인딩이 가리키는 것은 노드지만, 프로젝트 트랙이 다루고 싶은 것은 노드를 감싼 프로젝트 객체일 수 있다
(예: `Node3D` 루트를 감싸 포즈를 다루는 캐릭터 래퍼 클래스).

- `CineBinding.adapter`에 이름을 적으면, 바인딩 해석 때 `factory.call(node, ctx)`의 반환값이 캐시된다.
- 트랙은 `ctx.adapter(binding_id)`로 꺼낸다. 런타임에서는 이미 있는 객체를 찾아 돌려주고(게임이 이미 만든 래퍼),
  에디터에서는 대역 노드로 새로 만든다. 이 차이는 프로젝트의 factory 안에 가둔다.
- 재생이 끝나면 `ctx`가 어댑터의 `cine_release()`(있으면)를 부른다.
- 어댑터를 받는 것은 프로젝트 트랙과 Event 트랙(메서드 호출)뿐이다. 기본 노드 트랙(Transform, Property,
  Visibility, Attach, Spawn, Reference)은 어댑터가 있는 바인딩에서도 노드를 받는다 (`CineTrack.wants_adapter()`,
  `ctx.track_target()`). 4단계에서 발견: 전에는 모든 트랙이 어댑터를 받아서, 캐릭터 어댑터를 쓰는 바인딩의
  Transform 트랙(duet 의 주인공 회전)이 아무것도 하지 않았다. seek == 재생 시험은 둘 다 아무것도 안 해서 통과했었다.
- **`@tool`이 아닌 프로젝트 스크립트** (0단계 시험): 에디터에서 `@tool` 코드가 `load(path).new()`로 만든
  `RefCounted` 객체는 메서드가 정상 동작한다. 반면 편집 중인 씬의 노드에 붙은 `@tool`이 아닌 스크립트는
  placeholder 라서 메서드 호출이 실패한다 (`Attempt to call a method on a placeholder instance`). 그래서 factory 는
  에디터(`ctx.in_editor`)에서 노드 스크립트의 메서드를 부르지 말고, 래퍼 객체를 새로 만들어 노드 트리를 직접
  다루게 한다. 이 패턴은 `demo/demo_register.gd`의 `character` 어댑터가 보여 준다: 게임에서는 캐릭터 스크립트가
  만든 래퍼를 돌려주고, 에디터에서는 노드 트리 위에 래퍼를 새로 만든다. 3단계에서 headless 에디터(임시 프로브
  플러그인)로 확인: `demo_world.tscn`의 Friend 노드 스크립트는 placeholder(`_ready` 안 돎)인데, 미리보기 seek 로
  포즈가 바뀌고 복구도 된다.

### 6.3 트랙 핸들러가 구현할 것

프로젝트 트랙은 `CineTrackHandler`를 상속한 핸들러로 만든다. 모든 메서드는 첫 인자로 트랙(`CineTrack`: 구간,
`settings`, `mix()` 같은 헬퍼)을 받는다. 핸들러 하나가 그 종류의 모든 트랙을 맡으므로 재생별 상태는 `ctx`에 둔다.
기본 트랙은 같은 메서드를 `CineTrack` 서브클래스에서 트랙 인자 없이 오버라이드한다.

| 항목 | 필수 | 설명 |
|---|---|---|
| `evaluate(track, t, active, target, ctx)` | 예 | 4.3 |
| `capture` / `restore` | restore 또는 from_current 를 지원하려면 | |
| `seeked(track, target, ctx)` | 아니오 | 4.8 |
| `channels(track)` | 수치 키가 있으면 | 채널 이름, 형, 기본값, 범위. 커브 에디터와 키 버튼이 읽는다 |
| `section_label(track, section)` | 아니오 | 타임라인 막대에 쓸 글자 |
| `key_properties(track, section, key)` | 아니오 | 인스펙터에 보일 편집 속성 (enum 목록 포함). key == null 이면 구간 필드(`params`), 아이템이면 키 필드. EDITOR 6 |
| `validate(track, section, ctx)` | 아니오 | 검증 패널용 경고 목록 반환 (EDITOR 10) |
| `bake(track, section, ctx)` | 아니오 | 에디터 명령 "Bake": 런타임 의존 데이터를 미리 계산 (nav 경로 등) |
| `wants_target()`, `always_evaluate()` | 아니오 | 대상 없이도 평가 / 활성 구간이 없어도 평가 |

### 6.4 노드 타입 (프로젝트의 시퀀스 전용 노드)

화면 가림막, 소품, 이펙트처럼 컷씬에서만 쓰는 노드를 Add 메뉴에 Empty Node / Camera 와 나란히 올린다. 프로젝트는
`CineNodeType` 을 상속한 정의 클래스를 `register_node` 로 등록한다 (사용자 결정 2026-12-22. 노드가 기반 클래스를 상속하는
방식은 CanvasLayer / Control / Node3D 를 함께 받을 수 없어 쓰지 않는다. 노드는 아무 클래스나 된다).

| 메서드 | 필수 | 설명 |
|---|---|---|
| `type_name()` | 예 | 시퀀스에 저장되는 이름 (`CineBinding.spawn_type`). 바꾸면 `aliases()` 에 옛 이름 |
| `source()` 또는 `create()` | 예 | 씬 / 스크립트 / 클래스 이름, 또는 코드로 만든 노드 |
| `menu_path()`, `icon()` | 아니오 | 메뉴 경로 ("Screen/Veil"), 에디터 아이콘 이름이나 텍스처. 기본: 이름, 노드 클래스 아이콘 |
| `default_tracks()` | 아니오 | 새 바인딩의 트랙과 첫 키. 추가와 함께 undo 한 단계 |

파일에는 이름만 저장한다 (D11). 스폰, 해제, Empty Node 에 넣기는 다른 스폰 바인딩과 같다. 예: `demo/nodes/`.

## 7. CinePlayer

```gdscript
var sequence: CineSequence
var origin                      # Transform3D or Node3D (followed every frame when a node)
var output_camera: Camera3D     # DESIGN_CAMERA
var play_rate := 1.0
var time_source: Callable       # () -> delta seconds. default: process delta
var time_scale_sink: Callable   # (scale) for Time track scope world
var game_camera: Callable       # () -> { transform, fov } for gameplay blend in / out
var flags: Dictionary           # condition flags (4.9); flag_fn: Callable (name) -> bool wins when set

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

- 프로젝트가 자체 비동기 객체(promise 류)를 쓰면 프로젝트 쪽 얇은 래퍼가 `finished`를 감싼다. 플러그인은 시그널만
  제공한다.
- `time_source`: 슬로우 모션이나 일시정지가 있는 게임 시계를 프로젝트가 연결한다.
- 재생 시작: 바인딩 해석 -> `required` 검사 -> restore / from_current 트랙 `capture` -> 스포너블 준비 -> 첫 평가.

### 7.1 skip

1. 모든 게이트를 연다.
2. 현재 시각부터 끝까지의 Event 중 `on_skip` 플래그가 있는 것만 시간 순서로 발동.
3. 끝 시각으로 seek 해 평가 1회 (끝 상태가 정확히 나온다. 순수 평가 덕분).
4. 게임플레이 블렌드 아웃은 생략하거나 짧게 (`skip_blend`, 기본 0).
5. `finished`.

### 7.2 abort

재생 도중 게임을 끝내거나 씬을 전환할 때 부른다. 이벤트 없이 즉시 중단, restore 트랙 복구, 스포너블 해제,
`output_camera` 손 뗌. `CinePlayer`가 트리에서 나갈 때(`_exit_tree`)도 자동으로 수행한다.

## 8. CineBuilder (코드로 시퀀스 만들기)

수직 슬라이스(D7)의 주력 도구이고, 코드로 짠 컷씬을 시퀀스로 옮길 때도 쓴다. 숫자(ms, 위치, 이징 이름)를 그대로
받아 `.tres`를 만든다.

```gdscript
var b := CineBuilder.new(length_s, fps)
var hero := b.possess("hero", {adapter = "character", preview = preload("res://demo/hero.tscn")})
var cam := b.spawn_camera("cam_a")
b.track(hero, "Pose").section(0.0, 4.2).key(0.35, "look_around", {ease = "in_out", blend_ms = 230})
b.transform(cam).pos_key(0.0, Vector3(...)).pos_key(1.2, Vector3(...), "in_out")
b.cut(0.0, cam).blend_in(0.6, "in_out")
b.marker("take", 3.1, "gate")
b.event(3.1, "pickup", {on_skip = true})
b.save("res://demo/sequences/pickup.tres")
```

- ms 단위 입력 헬퍼(`at_ms`)와 "앞 키에서 이어서"(`then(duration_ms)`) 커서를 준다. `await` 사슬로 짠
  코드를 누적 시간으로 옮기기 쉽게.
- 빌더 스크립트는 headless 로 실행한다 (`-s res://.../build_<name>.gd`). 사용자가 에디터에서 그 시퀀스를
  손대기 시작하면 그 빌더는 다시 돌리지 않는다 (덮어씀 방지: 빌더는 대상 파일에 `authored = true` 메타가 있으면
  거부하고, 에디터는 첫 편집 저장 때 그 메타를 켠다).

### 8.1 코드 컷씬을 프레임 단위로 똑같이 옮기기 (3단계 확인)

`--fixed-fps`에서 측정한 Godot 의 동작 (4.5, 4.7). 이걸 모르고 명목 시간을 옮기면 await 하나마다 한 프레임씩 어긋난다.

| 코드 | 실제 | 시퀀스로 옮길 때 |
|---|---|---|
| `_process`(또는 거기서 방출된 시그널)에서 만든 타이머 `await create_timer(d)` | 만든 프레임을 한 프레임으로 센다. 뒤 코드는 `floor(d * fps)` 프레임 뒤 (0.35 초 = 10 프레임) | `CineBuilder.timer_seconds(d, fps, false)` |
| 다른 타이머의 timeout 안에서 만든 타이머 (await 사슬의 두 번째부터) | 다음 프레임부터 센다. 한 프레임 더 (0.8 초 = 25 프레임) | `timer_seconds(d, fps, true)`, 커서는 `then_timer(d)` |
| 트윈 | 만든 프레임에 바로 한 스텝 진행. 지연 없음 | 시각 그대로 키 |
| 타이머 콜백에서 `_process`로 도는 게임 동작 시작 (걷기) | 콜백은 그 프레임의 모든 노드 `_process` 뒤에 돈다 | 이벤트를 한 프레임 뒤에 둔다 (시퀀스 이벤트는 `CinePlayer._process` 안에서 발동해 한 프레임 이르다) |
| 트윈 `finished` | 끝 값에 닿은 다음 스텝에 방출 (1/30 이 double 에서 조금 작다) | 녹화가 한 프레임 길다. diff 의 마커 정렬이 꼬리를 1:1 로 맞춘다 (TOOLS 4.3) |

이 규칙으로 데모 컷씬 A 를 옮기면 코드 버전과 0.0001 도 안에서 같다 (`demo/cutscenes/sequences.gd`,
`tests/run_golden.gd -- --case=pickup`).

## 9. export 필터

런타임이 `addons/` 안에 있으므로, 게임 프로젝트가 `addons/*`를 통째로 export 에서 빼고 있으면 릴리스 빌드에서
컷씬이 재생되지 않는다. 에디터 전용 부분만 빼도록 프리셋의 제외 필터를 이렇게 둔다 (플러그인 README 에 안내).

```
exclude_filter="addons/cine_tools/*, addons/cine_sequencer/editor/*, addons/cine_sequencer/plugin.gd, addons/cine_sequencer/plugin.cfg, addons/cine_sequencer/icon.svg"
```

- 0단계 확인 (2026-12-17, Godot 4.7, Windows 릴리스 템플릿): 위 필터로 export 한 빌드에서 시험 시퀀스가 재생 /
  skip 되고, pck 에 `runtime/`이 있고 `editor/`, `cine_tools/`는 없다. 프로젝트 설정의 `editor_plugins` 목록은
  문자열로만 남고 문제를 일으키지 않는다.
- export 에서 빠지는 폴더의 스크립트에는 `class_name`을 쓰지 않는다. 전역 클래스 캐시에는 남는데 pck 에는 없는
  상태가 되어 로드 오류의 원인이 된다. 그 폴더 안에서는 `preload` 상수로 서로 참조한다.
- 게임 코드가 `cine_tools`를 직접 참조하지 않는다. 디버그 진입은 `ResourceLoader.exists` 확인 후 `load()` (TOOLS 2).
- `runtime/`의 스크립트 중 에디터 미리보기에서도 도는 것은 `@tool`이어야 한다 (전부 해당).

## 10. 성능

- 평가 비용은 작다. 주의할 것은 바인딩 해석(재생 시작 시 1회)과 채널 키 탐색(직전 인덱스 캐시 후 이웃부터 탐색).
- 비활성 트랙(활성 구간 없음, 외삽 none)은 건너뛴다.
- 스포너블 템플릿은 `play()` 전에 `prepare()`로 미리 로드 / 인스턴스할 수 있게 한다 (첫 프레임 끊김 방지. 셰이더
  컴파일 끊김은 프로젝트 몫).
