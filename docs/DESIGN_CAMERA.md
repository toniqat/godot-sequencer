# DESIGN_CAMERA: 컷, 블렌드, 리그, 노이즈, 임펄스

카메라 기능은 전부 코어 플러그인에 둡니다 (결정 D5). 위치는 `addons/cine_sequencer/runtime/camera/`.
Unity의 Cinemachine과 UE의 Cine Camera / Rig Rail / Look-at Tracking / Camera Shake 에 해당하는 부분입니다.

## 1. 구조

```
runtime/camera/
  cine_camera.gd            CineCamera (Node3D): 컷 카메라. 실제 렌더는 하지 않고 값만 가진다
  cine_camera_state.gd      CineCameraState: transform, fov, near, far, focus_distance, aperture
  rigs/cine_rig_track.gd    CineRigTrack (기반): 리그가 카메라 상태를 만든다 (4.5)
  rigs/rig_rail_track.gd    CineRigRailTrack
  rigs/rig_orbit_track.gd   CineRigOrbitTrack
  rigs/rig_framing_track.gd CineRigFramingTrack
  rigs/rig_look_at_track.gd CineRigLookAtTrack
  cine_noise_profile.gd     CineNoiseProfile (Resource)
  cine_shake_pattern.gd     CineShakePattern (Resource)
  cine_impulse.gd           CineImpulse (런타임 API + 소스)
  tracks/camera_cut_track.gd, shake_track.gd, rig_track.gd
```

- **화면에 나가는 카메라는 하나**다: `CinePlayer.output_camera`. 기본은 플레이어가 만드는 `Camera3D`이고, 게임은
  보통 자기 메인 카메라를 넘긴다. 컷 카메라(`CineCamera`)는 값의 출처일 뿐이고 `Camera3D`가 아니다 (에디터에서는 기즈모용으로
  프러스텀을 그린다).
- 매 프레임 흐름: 각 `CineCamera`의 키 값 -> 그 카메라의 리그가 덮어씀 -> 컷 트랙이 현재 카메라(와 블렌드 상대)를
  고르고 각각의 노이즈 / 쉐이크를 더함 -> 블렌드 -> 임펄스를 더함 -> `output_camera`에 쓴다.

## 2. CineCamera

키로 가질 수 있는 채널: 위치, 회전, `fov`, `focus_distance`, `aperture`(DOF 양), `near`, `far`, `roll`.

- DOF 는 `CameraAttributesPractical`의 near / far blur 로 옮긴다 (`focus_distance`, `aperture` -> blur 거리 / 양 변환식은
  플러그인이 갖고, 프로젝트가 `dof_sink` 콜백으로 대체할 수 있다).
- 보통 스포너블 바인딩으로 만든다 (시퀀스가 카메라를 소유). 맵 씬에 놓은 `CineCamera`를 possess 할 수도 있다.

### 2.1 Implementation notes (stage 5, done)

- `CineCamera` properties `fov`, `near`, `far`, `roll` (degrees around the view axis, on top of
  the rotation keys), `focus_distance`, `aperture` (0 = no depth of field). Key them with Property
  tracks (`CineBuilder.spawn_camera` opts take them).
- DOF output: `CineCameraState.apply_dof(CameraAttributesPractical)`. Aperture 0 turns both blurs
  off; the sharp band around the focus distance is `0.5 * focus * (1 - aperture) + 0.02 * focus`
  each side, transitions half the distance, blur amount = aperture. The player puts its own
  attributes on the output camera from the first frame with an aperture (a copy of the camera's
  practical attributes when it has some) and puts the camera's own back when it lets go.
  `CinePlayer.dof_sink(camera, state)` replaces all of this.
- Frustum gizmo (`editor/camera_gizmo.gd`): frustum to 1.5 m with the project window's aspect and
  roll, an "up" triangle, and the focus plane when the aperture is open. The lines are the pick
  shape, so a CineCamera can be clicked in the 3D view.

## 3. Camera Cut 트랙

마스터 트랙. 구간 = 카메라 바인딩 id.

| 구간 필드 | 설명 |
|---|---|
| `camera` | 바인딩 id |
| `blend_in` | 초. 0 = 컷. 앞 구간의 카메라에서 이 카메라로 섞는다 |
| `blend_curve` | 이징 프리셋 |
| `blend_out` | 마지막 구간만: 게임 카메라로 섞어 나가는 시간 |
| `from_game` | 첫 구간만: 게임 카메라에서 섞어 들어오는 시간 |
| `lock_prev` | 블렌드 중 앞 카메라를 블렌드 시작 순간 값으로 얼릴지 (앞 카메라가 구간 밖에서 계속 움직이는 경우) |

- 블렌드: 위치 lerp, 회전 slerp, fov / DOF lerp. 옵션 `arc`: 두 카메라가 같은 대상을 볼 때 직선 대신 대상 주위 호를
  따라 섞는다 (Cinemachine의 spherical / cylindrical blend hint. 인물 주위를 크게 도는 회전에서 대상을 관통하지
  않게).
- **게임플레이 블렌드**: `CinePlayer.game_camera` 콜백이 매 프레임 게임 카메라의 transform / fov 를 준다. 블렌드
  아웃이 끝나면 플레이어는 `output_camera`에서 손을 떼고 `finished`. 컷씬 끝에 3인칭 팔로우 카메라로 섞여
  들어가는 연출이 여기에 해당한다.
- 컷이 바뀌는 프레임에 `CinePlayer.cut` 시그널. 프로젝트는 이걸로 가림 처리(occlusion fade)나 TAA 히스토리 리셋을
  한다.

### 3.1 Implementation notes: arc, lock_prev (stage 5, done)

- `arc` (section param): a binding id (the pivot is that node) or `auto` (the middle of the
  closest points of the two view rays; none when they are parallel or meet behind a camera, then
  the straight blend). The position moves on the sphere around the pivot (direction slerp,
  distance lerp); the pivot's screen position moves straight from camera A's to camera B's with a
  level horizon, roll lerped (`CineCameraState.blend_arc`).
- `lock_prev` (on the incoming section): the previous camera's value at this section's start is
  read once by evaluating only that camera binding's tracks at that time
  (`CineEvaluator.read_binding_at`, which then evaluates them again at the current time and puts
  back this frame's rig / noise results) and kept in `ctx.cut_freeze` until a seek. Seek == play.
- Shots (stage 7): the evaluator clears the cut result at the start of each frame; a Shot section's child
  Camera Cut runs after the parent's cuts, and its first cut blends in (`blend_in`, `arc`) from the output
  made before it this frame (the parent's cut, or the previous shot when the shots overlap by the blend
  time). `lock_prev` does not apply to that blend (the previous camera is in another scope);
  `from_game` applies only when nothing came before. Demo cutscene C uses it (`camera.tres`).

## 4. 리그

리그는 `CineCamera`에 붙는 구간 트랙(`CineRigTrack`)이다. 구간 동안 그 리그가 카메라 상태를 만들고, 구간 밖에서는
카메라 자체의 Transform 키가 쓰인다. 리그 구간끼리, 리그와 키 사이는 구간 ease 로 섞인다.
리그의 수치 파라미터는 전부 채널이라 키를 줄 수 있다.

### 4.1 Rail (UE Rig Rail, Cinemachine Dolly)

- 대상: `Path3D` 바인딩. 채널 `position`(0..1 또는 미터), `offset`(Vector3), `roll`.
- 방향: `path`(진행 방향) / `look_at`(4.4와 조합) / `keys`(카메라 회전 키 유지).
- 에디터: 뷰포트에서 Path3D 를 평소처럼 편집. 드론 하강, 인물을 따라가는 달리 샷이 대상.

### 4.2 Orbit

- 채널: `center`(바인딩 + 소켓 + 오프셋), `yaw`, `pitch`, `distance`, `height`, `look_offset`.
- 구면 좌표로 위치를 만들고 중심을 본다. "인물의 머리 주위를 천천히 돈다" 같은 샷이 대상. yaw 를 키 두 개와
  `in_out` 이징으로 주면 된다.

### 4.3 Framing (Cinemachine Composer / Framing Transposer)

대상들을 화면의 지정 위치에 두도록 카메라를 푼다. 배우의 위치가 재생마다 다른 컷씬(전투 중 연출, 임의 지점의
대화)의 핵심. 플러그인 안에 범용으로 구현한다 (D5).

| 파라미터 | 설명 |
|---|---|
| `targets` | [{binding, socket, weight, radius}] 여러 대상 (Target Group). 소켓은 어댑터가 제공하는 이름 (head, chest, feet) |
| `screen` | 대상 무리의 중심이 놓일 화면 위치 (-1..1) |
| `size` | 무리가 화면 높이에서 차지할 비율. 거리 또는 fov 로 맞춤 (`fit = distance / fov`) |
| `yaw`, `pitch` | 대상 무리 기준 카메라 방향. `yaw_space = world / target_forward / line(a, b)` |
| `dead_zone`, `soft_zone` | 이 영역 안에서는 카메라가 안 움직임 / 천천히 따라감 |
| `damping` | 따라가는 지연 (초) |

- 풀이: 대상 점들의 가중 중심과 경계 구를 구함 -> 방향(yaw, pitch)과 fov 로 거리 계산 -> `screen` 오프셋만큼 카메라를
  횡이동(대상이 화면 그 위치에 오도록 역투영).
- **damping 과 순수 함수**: 지연은 상태를 가진다. 재생 중에는 프레임 누적으로 계산하고, seek 직후에는 "수렴한 값"
  (damping 0)으로 리셋한다. 에디터 스크럽은 항상 수렴값을 보여 주고, 툴바의 "시뮬레이션 미리보기"를 켜면 재생 시
  지연이 보인다. `damping = 0`이면 완전한 순수 함수.
- 옵션 `collide`: 카메라와 대상 사이에 장애물이 있으면 당김. 범용 구현은 물리 레이캐스트를 쓰고, 프로젝트가
  `ray_fn` 콜백으로 대체한다 (물리 엔진 대신 자체 충돌 구조를 쓰는 게임용).

### 4.4 Look-at (UE Look at Tracking)

- 위치는 키 / 다른 리그가 정하고, 회전만 대상을 향하게 한다. 채널 `target`, `screen`(화면에서 대상이 놓일 위치),
  `damping`, `roll`.
- Rail + Look-at 조합이 가장 흔하다 (레일 위를 가면서 인물을 본다).

### 4.5 Implementation notes (stage 5, done)

As built. Where this differs from 4.1 to 4.4 above, this section wins.

- One track type per rig, all on a camera binding (the "+" menu offers them only there):
  `Rig Rail` (order 250), `Rig Orbit` (250), `Rig Framing` (260), `Rig Look-at` (270). Files
  `runtime/camera/rigs/`: `cine_rig_track.gd` (`CineRigTrack`, base), `rig_rail_track.gd`,
  `rig_orbit_track.gd`, `rig_framing_track.gd`, `rig_look_at_track.gd`. Look-at runs last, so
  Rail + Look-at is two tracks on one camera.
- A rig does not move the camera node. It starts from the camera's value (its keys, or the rig
  tracks before it), blends its result by section weight (section ease) and writes
  `ctx.camera_rig[binding]`; the Camera Cut track reads that before the node. Evaluation stays a
  pure function of time and the node keeps its keyed transform. The outliner's camera lock on a
  rigged camera looks through `_CineRigView` (an owner-less camera the preview updates with the
  rig result).
- Sockets: the binding's adapter `socket_position(name) -> Vector3` (world) when it has one, else a
  node path under the bound node, or with `bone` a bone name (RUNTIME 3.11; `socket` is then the skeleton).
- Rail: params `path` (binding of a Path3D), `units` ratio / meters, `orient` path / keys (no
  `look_at` mode: add a Look-at track). Channels `position`, `offset.x/y/z` (rail frame), `roll`.
- Orbit: params `center`, `socket`, `bone`, `center_offset`, `space` world / target (yaw 0 in front of the
  target). Channels `yaw`, `pitch`, `distance`, `height`, `look_offset.x/y/z`, `roll`.
- Look-at: params `target`, `socket`, `bone`, `offset`. Channels `screen.x/y`, `roll`, `damping`. The
  aim is solved with a level horizon (a few yaw / pitch steps), vertical fov, aspect
  `ctx.aspect` (the output viewport; the editor uses the project window size).
- Framing: params `targets` [{binding, socket, bone, weight, radius}], `yaw_space` world /
  target_forward / line, `fit` distance / fov, `dead_zone`, `soft_zone` (Vector2, screen units),
  `collide`, `collide_margin`. Channels `screen.x/y`, `size`, `yaw`, `pitch`, `distance` (fit
  fov), `damping`. Size is measured at the view depth of the group centre.
- Damping: only while playing forward (`ctx.damping_active()`: mode PLAY with a step; in the
  editor only with the toolbar's "Simulate", `CinePlayer.simulate_damping`). A seek clears the
  state (`ctx.rig_memory`), so a scrub shows the converged value. The dead / soft zones act only
  while damping.
- Collide: `CinePlayer.camera_ray` (`(from, to) -> Vector3 or null`), else a physics ray in the
  player's world that excludes targets that are collision objects.
- Builder: `rig()`, `rail()`, `orbit()`, `look_at()`, `framing()`.

## 5. 노이즈와 쉐이크

셋 다 **더하는 오프셋**(위치, 회전, fov)이다. Noise 와 Shake 는 블렌드 전에 그 카메라의 값에, Impulse 는 컷 결과에
더한다. 출처가 다르다.

| 종류 | 출처 | 쓰임 |
|---|---|---|
| Noise | 카메라별 구간 트랙, 지속적 | 핸드헬드 |
| Shake | 카메라별 구간 트랙, 구간 동안 (그 카메라가 컷일 때만) | 연출된 흔들림 (보스 착지) |
| Impulse | 런타임 API 호출, 일회성 | 게임 이벤트 / VFX 가 터뜨리는 충격 |

### 5.1 CineNoiseProfile (Cinemachine Noise Profile)

Resource. 위치 3축 + 회전 3축 각각에 (주파수, 진폭) 레이어 여러 개. 값 = 레이어들의 1D 노이즈 합.

- 평가는 `noise(seed, axis, layer, wall_time * freq)`: 시간의 순수 함수, 시드 고정 (RUNTIME 4.8).
- 구간 채널 `amplitude`, `frequency` 배수에 키를 줄 수 있다 (뛰는 장면에서 걸음에 맞춰 세게).
- 코어가 프리셋을 리소스로 제공한다: `handheld_mild`, `handheld_normal`, `handheld_run`, `breathing`, `vehicle`.
- 걸음 박자에 맞춘 상하 튐 같은 흔들림은 노이즈가 아니라 주기 함수이므로, `CineNoiseProfile`에 레이어 종류
  `sine`(주파수, 위상, 진폭)을 둔다.

### 5.2 CineShakePattern

Resource. 축별 진폭 / 주파수 / 파형(perlin, sine) + 길이 + 블렌드 인 / 아웃 + 감쇠 커브. Shake 트랙 구간이 참조.
구간 채널 `scale`.

### 5.3 CineImpulse

- `CineImpulse.emit(world_pos, pattern, strength)`: 정적 API. 재생 중인 모든 `CinePlayer`(와 옵션으로 프로젝트의
  게임 카메라 리스너)가 거리 감쇠를 적용해 받는다.
- 시퀀스 안에서는 Event 트랙의 내장 액션 "Impulse"로 건다 (바인딩 위치에서 발생).
- 일회성이고 호출 시점에 의존하므로 seek 로 지나치면 발생하지 않는다 (비결정 요소로 분류).
- 게임의 "화면 흔들림" 설정은 `CinePlayer.shake_scale`(0..1)로 연결한다. Noise 는 연출이므로
  기본적으로 이 값의 영향을 받지 않고(`noise_follows_shake_scale` 옵션), Shake 와 Impulse 는 받는다.

### 5.4 Implementation notes (stage 5, done)

As built. Where this differs from 5.1 to 5.3 above, this section wins.

- Files: `runtime/camera/cine_shake_layer.gd` (`CineShakeLayer`: one perlin / sine wave on one
  axis, `noise1(seed, x)` integer hashed gradient noise), `cine_shake_offset.gd`
  (`CineShakeOffset`: position / rotation / fov offset in camera space, `apply(state)`),
  `cine_noise_profile.gd`, `cine_shake_pattern.gd` (extends the profile: duration, blend in / out,
  decay, `haptic_weak` / `haptic_strong`), `cine_impulse.gd`, `noise_track.gd`, `shake_track.gd`;
  `runtime/tracks/haptic_track.gd`; `runtime/cine_haptics.gd`.
- Presets are built in code, not `.tres`: `CineNoiseProfile.preset(name)` (`handheld_mild`,
  `handheld_normal`, `handheld_run`, `breathing`, `vehicle`) and
  `CineShakePattern.shake_preset(name)` (`impact_light`, `impact_heavy`, `explosion`, `rumble`,
  `earthquake`). A section names a preset (`preset`) or holds a resource (`profile` / `pattern`).
- Order: Noise (camera binding, order 300) writes `ctx.camera_noise[binding]`, Shake (camera binding,
  310) `ctx.camera_shake[binding]` (offset and motor levels); Camera Cut (400) adds both to that
  camera's value before blending (thumbnails skip them); the player adds impulses after evaluation.
  Changed 2026-12-22 (user decision): Shake was a master track (450) on the cut result. A master one
  in an older sequence does not play, there is no conversion, Check reports it. The editor's
  Camera Cut lock shows Noise and Shake.
- Noise time is section local time + `ctx.held_time` (seconds held at gates, reset by a seek), so
  a handheld camera keeps moving during a wait. Shake is a pure function of section local time.
- Impulse: `CineImpulse.emit(pos, pattern, strength, radius)`. Falloff `(1 - d / radius)^2`,
  radius 0 = everywhere. Every player with a session receives it; `add_listener()` for game
  cameras (`offset_of(imp, elapsed, pos)`). Event keys fire one with `impulse` / `strength` /
  `radius` fields (at the bound node, master: the camera).

### 5.5 Haptics

Separate output, optional link to shakes (decision 2026-12-19):

- **Haptic track** (master, order 460): `weak` / `strong` channels for a continuous rumble,
  item keys for one-shot pulses (`{kind}` such as `heavy`, or `{weak, strong, ms}`). For
  vibration without a shake (heartbeat, footsteps). In a subsequence the pulses fire by the same
  pieces of time as Event keys (RUNTIME 5), once a pass.
- **Shake link**: a Shake section's `haptic` (0..1, default 0) drives the motors with
  `pattern.haptic_weak / haptic_strong * envelope * haptic`. The level is part of the camera state
  (`CineCameraState.haptic`), so it fades with cut blends and is zero while another camera shows. Impulses always do (falloff applied).
- Settings are separate: `CinePlayer.shake_scale` scales the picture, `haptic_scale` /
  `haptics_enabled` the vibration.
- Output (`CineHaptics`): `CinePlayer.haptic_sink(request)` when set, else the autoload named
  `Haptics` (the godot-haptics plugin: `rumble`, `play(Kind)`, `stop`, found at runtime by name,
  no dependency), else `Input.start_joy_vibration` / `vibrate_handheld`. The continuous level is
  re-sent every 0.08 s (140 ms requests) or at once on a change over 0.08, and stopped below 0.02.
- Only forward playback vibrates: a seek, a skip, a pause or the editor preview sends a stop
  and nothing else.

## 6. 완료 기준에 쓸 시험

- 컷 블렌드: 두 카메라 사이 블렌드의 중간 시각 값이 lerp / slerp 식과 일치 (headless 단위 시험).
- Orbit: 샘플 시각의 transform 이 구면 좌표 식과 일치, 항상 중심을 향함.
- Framing: 대상 2개를 임의 위치에 두었을 때 화면 투영 위치가 `screen` +- 허용 오차 안, 대상 경계가 화면 밖으로
  나가지 않음 (headless: 투영 행렬로 계산).
- Noise: 같은 시드와 시각에서 값이 같음, seek 후 값 == 재생으로 도달한 값.
