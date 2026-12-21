# TOOLS: 별도 애드온 `cine_tools` (개발 전용)

Take Recorder, 골든 테스트, 라이브 링크를 담는 별도 애드온입니다 (결정 D4).
코어(`cine_sequencer`)에만 의존하고, 통째로 export 에서 빠집니다. 다른 프로젝트는 코어만 가져갈 수 있습니다.

## 1. 왜 별도인가, 무엇이 코어에 남는가

| 항목 | 위치 | 이유 |
|---|---|---|
| 녹화 / 덤프 / 라이브 링크의 로직과 UI | `addons/cine_tools/` | 게임 빌드에 필요 없고, 쓰지 않는 프로젝트가 많다 |
| 샘플러 등록 API (`CineRegistry.register_sampler`) | 코어 | 프로젝트 트랙이 "내 값은 이렇게 읽는다"를 알려 줘야 하므로 트랙과 같은 곳 |
| 평가 후 훅 (`CinePlayer.evaluated(t, ctx)` 시그널) | 코어 | 도구가 재생 결과를 읽는 유일한 통로. 구독자가 없으면 비용 0 |
| Reference 트랙 (조밀한 샘플을 재생하는 트랙) | 코어 `tracks/reference_track.gd` | 녹화 결과를 시퀀스 안에서 재생 / 고스트로 보려면 런타임 평가가 필요. 단순한 Constant / Linear 채널 묶음 |
| 시퀀스 재로드 진입점 (`CinePlayer.reload(sequence)`) | 코어 | 라이브 링크가 부른다. 현재 시각 유지 |

코어가 `cine_tools`를 참조하는 일은 없다.

## 2. 구조와 게임 쪽 진입

```
addons/cine_tools/
  plugin.cfg, plugin.gd       EditorPlugin: 시퀀서 패널에 Record / Ghost / Diff / Live 버튼을 추가 (4단계 이후)
  README.md
  recorder/
    recorder.gd               게임 안에서 도는 녹화기 (Node)                                   [2단계 구현]
    recording.gd              녹화 데이터 -> 골든 JSON / CineSequence(Reference 트랙)          [2단계 구현]
    ghost.gd                  에디터: Reference 를 반투명 고스트로 겹쳐 보기 (6단계)
  golden/
    dump.gd                   CinePlayer 를 고정 스텝으로 돌려 녹화 (실제 프레임 없이, 시험용)  [2단계 구현]
    diff.gd                   두 녹화 비교 (headless CLI + 라이브러리)                          [2단계 구현]
  live/
    live_editor.gd            EditorDebuggerPlugin: 에디터 -> 게임 메시지 (8단계)
    live_game.gd              게임 쪽 수신기 (EngineDebugger.register_message_capture)
```

- `class_name` 금지 (export 제외 폴더). 내부는 `preload`.
- **게임 쪽 진입**: 게임 코드는 `cine_tools`를 정적으로 참조하지 않는다. 프로젝트의 디버그 플래그 처리부에서
  아래처럼 있을 때만 싣는다. 릴리스에는 파일이 없으므로 아무 일도 일어나지 않는다.

```gdscript
# project side (debug flags), English comments in real code
const _TOOLS := "res://addons/cine_tools/recorder/recorder.gd"
if OS.has_feature("editor") and ResourceLoader.exists(_TOOLS):
    add_child(load(_TOOLS).new())
```

- 라이브 링크의 게임 쪽 수신기도 같은 방식으로 싣는다 (에디터에서 실행한 게임에서만).

## 3. Take Recorder

UE 의 Take Recorder 에 해당. 용도는 둘이다: (a) 게임플레이를 녹화해 컷씬 재료로 쓰기, (b) **코드로 짠 기존 컷씬을
그대로 실행하면서 녹화해, 시퀀스로 옮길 때의 참조 데이터로 쓰기**.

### 3.1 무엇을 녹화하나

- **소스**: 녹화 대상 목록. 각 소스 = `{name, target, sampler}`. `target`은 노드 / 객체 또는 그것을 돌려주는
  Callable (매 프레임 해석. 예: "지금 화면을 그리는 카메라"는 게임 카메라 -> 컷씬 출력 카메라 -> 게임 카메라로
  바뀐다). `sampler`는 등록된 샘플러 이름 또는 `Callable(target) -> Dictionary`.
- **샘플러**: `CineRegistry.register_sampler(name, callable)`. `callable(target) -> Dictionary`(채널 이름 -> float /
  int / bool / String / Vector2 / Vector3 / Quaternion / Color). 코어 기본 샘플러: `transform`(전역 `pos`, `rot`
  쿼터니언, `scale`), `camera`(Camera3D: `pos`, `rot`, `fov`. CineCamera 는 `focus_distance`, `aperture` 추가),
  `property:<path>`(채널 이름 = 경로. `position:x` 같은 인덱스 경로 가능).
- 프로젝트 샘플러: 프로젝트가 자기 객체용으로 등록한다 (예: 캐릭터 래퍼의 루트 transform + 관절 회전, 화면 페이드
  값).
- 녹화 시작 / 끝: 코드에서 `recorder.begin(name, sources, {frames = N})` / `end()`. 프로젝트는 컷씬 진입 / 종료
  지점에 디버그 훅을 둔다. `CinePlayer`면 `recorder.record_player(player, name, sources)`가 지금 시작하고 이벤트와
  게이트 도달(`gate:<이름>`)을 표시하고 재생이 끝나면 끝낸다 (`play()` 직전에 부른다. 그래야 0초 이벤트가 잡힌다).
- 녹화는 켜져 있을 때만 한다: 코드에서 `recorder.enabled = true`, 또는 실행 인자 `--cine-record=<이름들>`(쉼표 구분,
  `*` 는 전부). 훅이 디버그 빌드에 늘 있어도 평소 실행은 파일을 쓰지 않는다. `--cine-out=<폴더>`로 출력 위치 지정.
  "시간 범위"는 `begin`의 `frames` 옵션으로 대신한다.

### 3.2 결정적 녹화

- 고정 스텝으로 돈다: 엔진 `--fixed-fps 30`. 프레임마다 1회 샘플. 실제 시간이 아니라 프레임 번호 기준이라 PC 성능과
  무관하게 같은 결과. 0단계 확인: 시험 씬을 `--fixed-fps 30`으로 두 번 실행해 프레임별 transform 덤프가 바이트 단위로
  같았다 (223 프레임, 게이트 포함).
- **샘플 시점**: 매 프레임 시작(`SceneTree.process_frame`)에 샘플한다. 프레임 k = `begin` 이후 k 프레임이 완전히
  끝난 상태 (노드 `_process` 다음에 도는 트윈 / 타이머까지 반영). `end()`는 호출 순간의 상태를 마지막 프레임으로 더한다.
- **physics jitter fix**: 기본값(0.5)이면 `--fixed-fps 30`에서도 첫 몇 프레임의 스텝이 0.025, 0.033, 0.042 ... 로
  고르지 않다 (결정적이긴 하지만 프레임 k 가 k / 30 초가 아님). 그래서 `begin()`이 `Engine.physics_jitter_fix = 0`으로
  둔다 (2단계 확인). 녹화가 첫 프레임 뒤에 시작하면(데모처럼 `_process`에서 컷씬 시작) 그 전 프레임이 이미 고르지
  않으므로, `--cine-record`로 켜진 녹화기는 만들어질 때 바로 0 으로 둔다 (3단계).
- `--fixed-fps`가 없어서 스텝이 1 / fps 가 아니면 경고를 한 번 낸다.
- 랜덤이 있는 컷씬은 시드를 고정해야 한다 (프로젝트의 디버그 플래그로).
- 프로젝트가 자체 게임 시계를 쓰면 그 누적 값을 같이 기록한다 (슬로우 모션 구간 표시).

### 3.3 결과물

| 형식 | 용도 |
|---|---|
| `<출력 폴더>/_ref/<name>.ref.tres` (`CineSequence`, Reference 트랙만) | 에디터에서 고스트로 겹쳐 보기, 새 시퀀스에 서브시퀀스로 끼워 나란히 재생 |
| `<출력 폴더>/<name>.golden.json` | 골든 테스트 비교 기준 (4장) |

- 출력 폴더 기본값은 `user://cine`. 저장소에 둘 골든(회귀 시험 기준)은 녹화 뒤 저장소 안으로 옮겨 커밋한다. 이
  저장소는 `tests/golden/`에 둔다 (`tests/run_golden.gd -- --update`가 써 준다).
- Reference 시퀀스: 소스마다 Reference 트랙 1개, 프레임마다 linear 키 1개. 현재 씬 아래 노드인 소스는 그 경로의
  possess 바인딩에, 나머지는 마스터 트랙에 둔다. `pos` / `rot` / `scale`은 Transform 채널(`loc.*`, `rot.*` = 이어 붙인
  오일러 각, `scale.*`)로 바꿔 넣어 `apply = true`면 노드를 움직인다. 나머지 채널은 이름에 `.x` / `.y` / `.z` / `.w`
  (색은 `.r` ...)를 붙이고, 문자열은 constant 키.

`_ref/` 폴더는 export 에서 빼거나(필터 추가) 쓸모가 끝나면 지운다. `.gdignore`는 쓰지 않는다 (에디터가 못 읽음).

### 3.4 고스트 겹쳐 보기 (에디터)

- 시퀀서 패널의 Ghost 버튼: 참조 녹화를 골라 켜면, 그 안의 각 소스에 대해 대역 씬의 반투명 복제본을 띄우고 Reference
  트랙으로 움직인다. 헤드와 같은 시각.
- 카메라 소스는 프러스텀 와이어로 그리고, "참조 카메라로 락" 토글로 옛 화면과 새 화면을 번갈아 본다 (A / B 키).
- 사용자가 미세 조정을 시작한 뒤에는 고스트가 "조정 전 원본"의 기준이 된다.
- Implemented (stage 6): `addons/cine_sequencer/editor/ghosts.gd`, toolbar View > Ghost (Open Recording, Remove,
  Lock to Reference Camera). A source is matched to the open sequence's binding with the same id, else the same
  lookup path; its ghost is a copy of the preview node (`duplicate(0)`: no scripts), see-through
  (`GeometryInstance3D.transparency`), no owner (never saved); without a match an axes marker. Camera sources
  (sampler `camera` or a `fov` channel): a Camera3D with a frustum wire. The A / B keys became the menu toggle
  (A is the framing shortcut); the toolbar Lock takes the view back. The ghosts go when the edited scene changes.

### 3.5 녹화를 키로 굽기 (선택 기능)

Reference 트랙의 조밀한 샘플을 일반 Transform / Property 트랙의 키로 변환한다. 커브 에디터의 "키 줄이기"와 같은
알고리즘(오차 한계 내 최소 키)을 쓴다. 게임플레이를 녹화해 컷씬 재료로 쓸 때 필요하다. 코드 컷씬을 옮길 때는 쓰지
않는다 (원래 코드의 키 시각을 빌더로 그대로 옮기는 편이 정확하고 편집하기 쉽다).

- Implemented (stage 6): Reference track row menu "Bake to Keys" (`Commands.bake_reference`, tolerance 0.001):
  loc / rot / scale -> a Transform track with `use_origin` off (recorded values are global: right for a node under
  an untransformed parent), other channels -> Property tracks (the name without its axis / colour suffix is the
  property: `fov`, `modulate:a`), strings copied. The Reference track stays with `apply` off. One undo step.

## 4. 골든 테스트

두 실행의 결과가 같은지를 눈이 아니라 숫자로 확인한다. 쓰임: 코드 컷씬을 시퀀스로 옮긴 뒤 "똑같이 재생되는가",
플러그인이나 트랙 코드를 고친 뒤 "기존 시퀀스의 결과가 바뀌지 않았는가"(회귀 시험).

### 4.1 절차

1. 기준 상태에서: `--fixed-fps 30`과 프로젝트의 녹화 플래그로 실행 -> `<name>.golden.json` 저장. 코드 컷씬을 옮기는
   경우 **원래 코드를 지우기 전에** 만들어 저장소에 커밋해 둔다.
2. 바뀐 상태에서: 같은 방식으로 실행 -> `<name>.new.json`.
3. 비교: `-s res://addons/cine_tools/golden/diff.gd -- <golden> <new> [--tol-pos 0.01 --tol-deg 0.5 --tol-fov 0.1
   --tol-value 0.001 --tol-event 1 --ignore <패턴들> --align markers --exact --quiet]`. headless. 소스 / 채널별 최대
   오차와 그 프레임 / 시각, 허용 오차를 넘은 프레임 구간을 출력. 넘으면 종료 코드 1, 파일을 못 읽으면 2.
   `--exact`는 결정성 확인용 (허용 오차 1e-9, 이벤트 같은 프레임). 0 이 아닌 이유: Godot 의 JSON 읽기가 17자리 수의
   마지막 비트를 항상 되돌려 주지는 않는다.
   Godot 4.5 에서는 플러그인이 켜진 프로젝트의 스크립트 실행이 종료 시 segfault(139)하므로 종료 코드 대신 `result:`
   줄을 본다 (README 진행 기록의 알려진 문제).

### 4.2 덤프 형식

```json
{ "name": "pickup", "fps": 30, "frames": 412,
  "sources": { "hero": { "sampler": "character", "path": "Hero",
      "types": { "root.pos": "vec3", "root.rot": "quat", "rShoulder": "quat" },
      "channels": { "root.pos": [[x, y, z], ...], "root.rot": [[x, y, z, w], ...], "rShoulder": [...] } },
    "camera": { "sampler": "camera", "path": "",
      "types": { "pos": "vec3", "rot": "quat", "fov": "float" },
      "channels": { "pos": [...], "rot": [...], "fov": [...] } } },
  "events": [ { "frame": 301, "name": "pickup" } ] }
```

- `types`: 채널 형 (`float` / `vec2` / `vec3` / `quat` / `color` / `string`). 배열 길이로는 쿼터니언과 색을 구분할
  수 없어서 둔다. `path`: 현재 씬 기준 노드 경로 (Reference 바인딩용, 없으면 "").
- 파일은 샘플 하나를 한 줄에 쓴다 (버전 관리에서 diff 가 읽히게). 숫자는 전체 정밀도.
- 채널별 허용 오차: vec3 는 거리(`scale` 채널은 `tol_value`), quat 는 회전 각, `fov`는 `tol_fov`, 그 밖의 수 / 벡터 /
  색은 성분별 최대 차이(`tol_value`), 문자열은 일치.
- 회전은 쿼터니언으로 저장하고 각도 차이로 비교한다. 각도는 64비트로 `4 atan2(|a - b|, |a + b|)`를 쓴다 (`Quaternion`은
  32비트라 0 근처에서 `acos`가 0.05도쯤의 잡음을 낸다).
- 이벤트(아이템 지급, 플래그 저장 등)의 발생 프레임도 기록 / 비교한다. 프로젝트가 `recorder.mark(name)`을 호출.

### 4.3 허용 오차와 예외

- 기본: 위치 1 cm, 회전 0.5 도, fov 0.1 도, 이벤트 +- 1 프레임.
- 비결정 요소(RUNTIME 4.8)의 채널은 비교에서 빼거나 넓은 오차를 준다 (`--ignore skirt.*`).
- nav 걷기처럼 길이가 달라질 수 있는 구간은 마커 사이를 구간별로 정렬해 비교한다 (`--align markers`). 두 녹화에
  같은 이름(같은 순번)으로 있는 이벤트가 기준점이고, 기준점 사이 프레임을 비율로 대응시켜 새 녹화를 프레임 사이에서
  보간해 비교한다.
- 마지막 기준점 뒤는 1:1 로 대응하고, 새 녹화가 먼저 끝나면 그 마지막 프레임(끝 상태)과 비교한다 (3단계에서 변경.
  전에는 녹화 끝을 기준점으로 삼아 꼬리를 늘였다). 코드 컷씬은 트윈 `finished`가 한 스텝 늦어 한 프레임 더
  녹화되는데, 끝을 기준점으로 삼으면 꼬리 전체가 늘어나 0.5 도 넘게 어긋났다.

### 4.4 seek 일관성 시험 (코어 쪽, 참고)

"임의 시각 seek 결과 == 처음부터 재생 결과"는 `cine_tools`가 아니라 코어의 단위 시험이다 (`tests/unit/test_player.gd`,
ROADMAP 1단계).

### 4.5 이 저장소의 회귀 시험 (2단계)

- 기준: `tests/golden/standard.golden.json` = 시험 씬(`--mode=play`, 게이트는 도달 30 프레임 뒤 열림)을
  `--fixed-fps 30`으로 녹화한 것.
- `tests/run_golden.gd`: 시험 씬을 별도 프로세스로 두 번 실행해 녹화 -> 두 녹화가 `--exact`로 같은지(결정성) ->
  골든과 기본 허용 오차로 비교. `-- --update`는 골든을 다시 쓴다.
- `tests/unit/test_tools.gd`: `golden/dump.gd`로 같은 재생을 실제 프레임 없이(고정 스텝 `advance`) 돌려 골든과 비교.
  실제 프레임 녹화와 1e-9 안에서 같다. 그래서 `run_tests.gd`만 돌려도 재생 결과가 바뀌면 잡힌다.
- `pickup` 사례 (3단계): `demo/golden/pickup.golden.json` = 데모 컷씬 A 의 코드 버전(`demo/cutscenes/pickup_code.gd`)을
  기본 시작 위치에서 녹화한 것. `run_golden.gd`가 시퀀스 버전을 두 번 녹화해 결정성을 보고, 골든과 `--align markers`로
  비교한다. `--update`는 코드 버전을 다시 녹화해 쓴다. `-- --case=<이름>`으로 하나만.
- `camera` 사례 (2026-12-21): `demo/golden/camera.golden.json` = 데모 컷씬 C (샷, 카메라 리그, 오비트 샷 자신의 Time
  트랙)를 기본 시작 위치에서 녹화한 것. 기준은 자기 녹화다 (`--update`가 시퀀스 버전을 다시 녹화해 쓴다).
- 덤프는 평가 후 훅(`evaluated`) 대신 녹화기와 같은 샘플 함수를 쓴다: 한 `advance` 안에서 평가가 여러 번 일어날 수
  있어서(루프 게이트) "스텝당 1회"를 녹화기와 똑같이 맞추려면 스텝 뒤에 샘플하는 편이 맞다.

## 5. 라이브 링크

에디터에서 시퀀스를 고치면 **실행 중인 게임**에 바로 반영한다. 에디터 뷰포트 미리보기는 게임의 조명, 포스트
프로세스, HUD, 실제 캐릭터(대역이 아닌)를 다 보여 주지 못하므로, 최종 확인은 게임에서 한다.

- `live_editor.gd`: `EditorDebuggerPlugin`. 세션이 붙어 있으면 시퀀서 패널에 Live 표시.
- 에디터 -> 게임 메시지:

| 메시지 | 내용 |
|---|---|
| `cine:reload` | 시퀀스 경로 + 직렬화한 리소스 (저장하지 않은 편집도 보냄). 게임은 재생 중인 같은 경로의 `CinePlayer`에 `reload()` |
| `cine:seek` | 시각. 에디터 헤드를 움직이면 게임도 그 시각으로 (게임은 일시정지 상태로 평가만) |
| `cine:play` / `cine:pause` | |
| `cine:start` | 재생 중이 아니면 프로젝트가 등록한 콜백으로 그 컷씬을 시작 (프로젝트 몫: 어떤 맵, 어떤 준비가 필요한지) |

- 게임 -> 에디터: 현재 시각, 게이트 상태, 바인딩 해석 실패 목록.
- 전송 주기 제한: 드래그 중에는 초당 10회로 묶는다.
- seek 는 순수 평가 덕분에 안전하지만, 게임 쪽의 Event 는 seek 에서 발동하지 않는다는 점을 패널에 표시한다.

Implemented (stage 8): game side `runtime/cine_live.gd` (`CineLive`, static): every `CinePlayer` attaches itself in
`_ready` when the editor's debugger is connected (nothing happens otherwise, nor in an exported game) and sends
`cine:state` [path, time, playing, paused, waiting at a gate, unresolved possess ids] ten times a second while it has
a session. Editor side `editor/live_editor.gd` (an `EditorDebuggerPlugin`) and the toolbar's "Live" toggle (enabled
while a game runs; its tooltip shows the game's state). With Live on: an edit (also during a drag, ten times a
second at most) saves a copy of the root sequence to `user://cine_live/<name>.tres` with its subsequences copied in
(so unsaved edits of a shot reach the game too) and sends `cine:reload` [path, file]; the game's players of that path
reload it at their current time. A scrub sends `cine:seek` [path, root time] (pauses the game's player, game events
do not fire), the editor's play / stop sends `cine:play` / `cine:pause`. View > "Live: Start in the Game" sends
`cine:start` [path]: the project's `CineLive.on_start` hook (the demo plays the cutscene of that file). Players are
matched by the sequence file they play (a reloaded copy keeps its original path in meta `cine_live_path`). Not done:
gate state shown in the timeline, a "reload" that keeps game-side edits.

## 6. 만들지 않는 것

- 멀티 테이크 관리 UI, 슬레이트, 타임코드: UE Take Recorder 에 있지만 이 규모에서는 불필요.
- 오디오 녹음.
- 네트워크 너머의 원격 기기 연결.
