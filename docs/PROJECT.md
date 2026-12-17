# PROJECT: PressTurn 전용 트랙과 어댑터

첫 적용 대상 프로젝트(PressTurn, `C:\Project\PressTurn-godot`)의 `src/cutscene/` 설계입니다.
플러그인은 이 폴더를 모릅니다 (결정 D1). 이 문서는 플러그인 저장소에 있지만 내용은 PressTurn 저장소에서 구현합니다.

## 1. 구조

```
src/cutscene/                 (README.md 필수, 영어)
  register.gd                 @tool. CineRegistry 에 트랙 / 어댑터 / 이징 / 샘플러 등록
  cine_host.gd                게임 쪽 재생 래퍼: CinePlayer 생성, GameClock / 메인 카메라 / Task 연결
  adapters/
    humanoid_adapter.gd       Node3D 루트 -> Humanoid
  tracks/
    pose_track.gd, gait_track.gd, path_track.gd, look_track.gd, foot_ik_track.gd, weapon_track.gd,
    letterbox_track.gd, fade_track.gd, talk_track.gd, focus_track.gd, map_variant_track.gd, vfx_track.gd
  samplers.gd                 Take Recorder 용 샘플러 (humanoid, letterbox, fade)
assets/cutscenes/             시퀀스 (.tres), 스포너블 템플릿, 노이즈 / 쉐이크 프리셋
tools/cutscene/               컷씬별 빌더 (build_<name>.gd), 골든 덤프 (golden/)
```

`cine_host.gd`가 하는 일 (컷씬 코드가 얇은 껍데기가 되게):

```gdscript
# await CineHost.play(field, "cd_pickup", { hero = leader_view, origin = spot }).join()
static func play(owner: Node, seq_id: String, binds: Dictionary, opts := {}) -> Task
```

- `CinePlayer`를 만들어 `owner` 아래에 붙이고, `time_source` = `GameClock` delta, `output_camera` = 메인 카메라,
  `game_camera` = 팔로우 카메라(또는 전투 카메라) 콜백, `time_scale_sink` = `GameClock.slowmo`,
  `shake_scale` = `GameSettings` 화면 흔들림.
- `finished`를 `Task`로 감싼다. `Task.abandon_all` 때 `CinePlayer.abort()`.
- 스킵 입력(Space 1초 홀드, 스킵 안내 UI)을 여기서 공통 처리해 `skip()`을 부른다. 지금 `Opening`에만 있는 스킵을
  모든 컷씬이 같은 방식으로 얻는다 (스킵 허용 여부는 `opts.skippable`).
- `event` 시그널을 `opts.on_event: Callable`로 넘긴다.

## 2. 에디터에서 돌리기: `@tool` 범위 (0단계에서 측정)

트랙이 에디터에서 돌아야 스크럽 미리보기가 된다. 지금 상태:

- `Humanoid`(`src/render/humanoid.gd`)는 `RefCounted`이고 `@tool`이 아니다. 생성자가 `GameTweener`를 받는다.
- `character_rig.gd`, `skirt_mesh.gd`는 이미 `@tool`. 맵 노드 스크립트(`MapProp` 등)도 `@tool`.
- 프로젝트에 오토로드가 없다 (`project.godot`에 `[autoload]` 없음): 전역 싱글턴 의존은 없다.

`@tool`이 아닌 스크립트는 에디터에서 인스턴스를 만들거나 메서드를 부를 수 없으므로, `Humanoid`와 그것이 쓰는
스크립트 사슬이 대상이 된다. 0단계에서 실제 범위를 잰다: `Humanoid`, `Poses`와 포즈 세트들, `Gait`, `Easing`,
`GameTweener`, `Task`, `MeshUtil`, `RopeMesh`, `WetLook`, `ShaderKeep`, `PartyData` / `CsvData`(씬 경로 조회) 등.

방안 두 가지 (0단계 결과로 선택, 열린 질문):

| 방안 | 내용 | 장단 |
|---|---|---|
| A. 사슬 전체 `@tool` | 필요한 스크립트에 `@tool`을 붙이고, 게임 전용 동작은 `Engine.is_editor_hint()`로 막는다 | 에디터와 게임이 같은 코드. 범위가 크면 에디터에서 게임 코드가 도는 위험 |
| B. 경량 포저 | 에디터 전용 `PosePreview`(`@tool`): 캐릭터 씬의 관절을 찾아 포즈 사전을 직접 적용. 포즈 데이터(`Poses`)만 `@tool` | 범위가 작다. Foot IK, 무기 IK, 스커트 같은 후처리가 미리보기에서 빠져 게임과 모습이 다르다 |

기준: A 의 대상이 10개 파일 안쪽이고 에디터 로드 시 오류가 없으면 A. 아니면 B 로 시작하고 필요한 후처리만 옮긴다.
어느 쪽이든 차이는 `humanoid_adapter.gd`의 factory 안에 가둔다 (트랙은 어댑터 인터페이스만 본다).

어댑터 인터페이스 (트랙이 쓰는 것만):

```gdscript
func pose_now(p: Dictionary)            # normalized pose dictionary
func place(pos: Vector3, yaw: float)
func set_look(point_or_null)            # look_target
func socket(name: StringName) -> Transform3D   # head, chest, hand_l, hand_r, feet, tip
func set_foot_ik(on: bool, floor_fn: Callable)
func show_weapons(on: bool) / set_weapon_pose(keys: Dictionary)
func eyes(open: float)
func cine_release()
```

## 3. 트랙

`Humanoid.set_pose`는 "현재 상태에서 ms 동안 섞는" 상태 기반이라 순수 평가 원칙과 맞지 않는다. 그래서 트랙은 키
사이를 직접 계산해 `pose_now`로 넣는다. 포즈 사전 보간은 `Humanoid.normalize_pose` / `lerp_euler`를 쓰는 정적 헬퍼
`PoseMath.mix(a, b, k)`로 뽑는다 (`set_pose` 내부 보간과 같은 식이어야 골든이 맞는다).

| 트랙 | 대상 | 키 / 구간 | 평가 |
|---|---|---|---|
| Pose | humanoid | 키 = 포즈 이름(`pose_set` 포함) + `blend_ms` + 이징 프리셋 + 선택적 관절 마스크 | 아래 3.1 |
| Gait | humanoid | 구간 = 종류(walk / run / 언데드 shamble 등), 보폭, 위상 오프셋, 팔 / 다리 배율 | 이동 거리(Path / Transform 트랙의 누적 거리)로 위상 계산 -> 하체(또는 전신) 포즈. `Gait`의 사이클을 순수 함수로 호출. Pose 와 마스크로 합성 (상체 Pose + 하체 Gait: Opening 의 `UPPER`) |
| Path | humanoid / Node3D | 구간 = 경로(Path3D 바인딩 또는 구운 점 배열) + 채널 `distance` | 경로 위 위치와 진행 방향 yaw. `bake()`: 에디터에서 nav 경로를 구워 점 배열로 저장. 런타임에 경로가 정해지는 경우는 `bind()`로 Path3D 를 끼움 |
| Look | humanoid | 키 = 대상(바인딩 + 소켓) 또는 점, 가중치 채널 | `set_look`. 대상 전환은 가중치로 섞음 |
| Foot IK | humanoid | 구간 on / off | `set_foot_ik`. 순수 후처리로 취급 (RUNTIME 4.8) |
| Weapon | humanoid | 키 = 표시 on / off, 무기 포즈 키(grip, swap, twoHand 등) | `show_weapons`, `attach_weapons`(Event 성격: 스폰은 재생 시작 때 준비), 지팡이 손(`Cane` 을 오른손 Holder 로) |
| Eyes | humanoid | 채널 `open` 0..1 | `eyes()` (웨이크의 눈 뜨기) |
| Letterbox | 마스터 | 채널 `k` 0..1 | `Letterbox._set_k` 직접 설정 (`slide` 트윈 대신). 에디터에서는 뷰포트 가이드에 값 전달 |
| Fade | 마스터 | 채널 검정 / 흰색 알파 | 화면 페이드 레이어 (오피스 문 빛, 블랙아웃) |
| Talk | 마스터 | 구간 = `talk.csv` 대사 id, `hold_until_done` | `TalkBox`에 표시. 구간 로컬 시간으로 타이핑 진행. 구간 끝에서 플레이어가 넘길 때까지 시간 정지 (RUNTIME 4.6). 선택지는 시퀀스에서 하지 않는다 (코드가 분기) |
| Focus | 카메라 | 채널 near / far / 양 | DOF (Opening `_focus`의 값 그대로) |
| Map Variant | 마스터 | bool 채널: 부서짐 | `FieldMap.set_broken` / `MapVariant` |
| VFX | 마스터 / 바인딩 | Event 성격 키 = `Effects` 호출 이름 + 위치(바인딩 소켓 또는 점) + 인자 | 스플래시, 바닥 부서짐. 비결정 요소. 에디터에서는 `on_scrub` 미지원으로 시작 |

Framing 카메라는 코어에 있다 (결정 D5, CAMERA 4.3). 프로젝트가 할 일은 `ray_fn`에 `FieldMap.ray_t`를 연결하고
어댑터의 `socket()`을 제공하는 것뿐이다.

### 3.1 Pose 트랙의 평가 규칙

옛 코드 `await v.set_pose("B", 230, IN_OUT).join()`은 "시작 순간의 포즈 -> B, 230 ms". 이를 키로 옮기면:

- 키 K_i = (시각 t_i, 포즈 P_i, `blend_ms` d_i, 이징 e_i). 뜻: t_i 에서 P_i 를 향해 섞기 시작해 t_i + d_i 에 도달.
- 시각 t 의 포즈 = 마지막으로 시작된 키 K_i 에 대해 `mix(prev, P_i, e_i(clamp((t - t_i) / d_i)))`.
- `prev` = K_i 가 시작될 때의 포즈 = 같은 규칙을 t_i 에 대해 재귀 평가 (앞 키가 아직 섞이는 중에 다음 키가 오면 그
  중간 포즈에서 출발: `set_pose`의 `_supersede`와 같은 결과). 재귀 깊이는 겹친 키 수만큼이고 보통 1.
- 첫 키의 `prev` = 구간의 `from_current` 캡처 포즈, 없으면 구간에 지정한 시작 포즈.
- 관절 마스크가 있으면 그 관절만 덮어쓴다 (Opening 의 상체 포즈).

이 규칙이면 옛 코드의 (포즈, ms, 이징) 삼중쌍을 숫자 변경 없이 옮길 수 있고, 임의 시각 seek 이 결정적이다.

## 4. 등록 (`register.gd`)

- 트랙 12종 + Eyes.
- 어댑터 `humanoid`.
- 이징: `Easing`의 모든 곡선을 같은 이름으로 `register_ease` (코어 기본 세트와 이름이 겹치면 프로젝트 것이 덮어써
  수식을 프로젝트 것과 정확히 일치시킨다).
- 샘플러 (`samplers.gd`): `humanoid`(루트 pos / rot, `ROT_JOINTS` 회전, `WEAPON_VECS` / `WEAPON_FLOATS`, look 대상,
  눈), `letterbox`(k), `fade`(알파). `cine_tools`가 없어도 등록 자체는 무해하다.

## 5. 디버그 플래그 (`src/main.gd`)

| 플래그 | 동작 |
|---|---|
| `--cine=<seq id>` | 그 시퀀스를 재생 (맵과 준비는 컷씬별 스타터 표에 등록). 영상 렌더와 라이브 링크 `cine:start`가 사용 |
| `--cine-t=<s>` | 그 시각으로 seek 후 정지 (스크린샷용, `--shots`와 조합) |
| `--cine-record=<name>` | `cine_tools` 녹화기를 싣고 다음 컷씬을 녹화 (TOOLS 3). `--fixed-fps 30`과 함께 |
| `--cine-old` | 이전 기간 동안만: 옛 코드 경로로 재생 (골든 덤프용). 옛 코드를 지우면 같이 지운다 |

## 6. 문서 갱신 대상 (PressTurn 저장소)

- `src/cutscene/README.md` 신설.
- 루트 `CLAUDE.md`: 기능 표에 `src/cutscene/`, `assets/cutscenes/`, `tools/cutscene/` 추가, `addons/` 행 수정(export
  포함 범위), Run 절에 새 디버그 플래그.
- `addons/README.md`: `cine_sequencer`, `cine_tools` 행과 export 문구.
- `docs/CHECKLIST.md`: 컷씬마다 사용자가 직접 볼 항목.
