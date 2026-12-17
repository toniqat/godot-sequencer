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
  plugin.cfg, plugin.gd       EditorPlugin: 시퀀서 패널에 Record / Ghost / Diff / Live 버튼을 추가
  README.md
  recorder/
    recorder.gd               게임 안에서 도는 녹화기 (Node)
    recording.gd              녹화 결과 -> CineSequence(Reference 트랙) / JSON 덤프
    ghost.gd                  에디터: Reference 를 반투명 고스트로 겹쳐 보기
  golden/
    dump.gd                   고정 스텝 샘플 덤프
    diff.gd                   두 덤프 비교 (headless CLI + 에디터 표)
  live/
    live_editor.gd            EditorDebuggerPlugin: 에디터 -> 게임 메시지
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

- **소스**: 녹화 대상 목록. 각 소스 = (이름, 노드 또는 객체, 샘플러 이름).
- **샘플러**: `CineRegistry.register_sampler(name, callable)`. `callable(target) -> Dictionary`(채널 이름 -> float /
  Vector3 / Quaternion / String). 코어 기본 샘플러: `transform`(전역 위치 / 회전 / 스케일), `camera`(transform, fov,
  DOF), `property:<path>`.
- 프로젝트 샘플러: 프로젝트가 자기 객체용으로 등록한다 (예: 캐릭터 래퍼의 루트 transform + 관절 회전, 화면 페이드
  값).
- 녹화 시작 / 끝: 코드에서 `recorder.begin(name, sources)` / `end()`. 프로젝트는 컷씬 진입 / 종료 지점에 디버그 훅을
  둔다. 또는 `--cine-record=<name>` 플래그 + 시간 범위.

### 3.2 결정적 녹화

- 고정 스텝으로 돈다: 엔진 `--fixed-fps 30`. 프레임마다 1회 샘플. 실제 시간이 아니라 프레임 번호 기준이라 PC 성능과
  무관하게 같은 결과. 0단계 확인: 시험 씬을 `--fixed-fps 30`으로 두 번 실행해 프레임별 transform 덤프가 바이트 단위로
  같았다 (223 프레임, 게이트 포함).
- 랜덤이 있는 컷씬은 시드를 고정해야 한다 (프로젝트의 디버그 플래그로).
- 프로젝트가 자체 게임 시계를 쓰면 그 누적 값을 같이 기록한다 (슬로우 모션 구간 표시).

### 3.3 결과물

| 형식 | 용도 |
|---|---|
| `<출력 폴더>/_ref/<name>.ref.tres` (`CineSequence`, Reference 트랙만) | 에디터에서 고스트로 겹쳐 보기, 새 시퀀스에 서브시퀀스로 끼워 나란히 재생 |
| `user://cine/<name>.golden.json` | 골든 테스트 비교 기준 (4장) |

`_ref/` 폴더는 export 에서 빼거나(필터 추가) 쓸모가 끝나면 지운다. `.gdignore`는 쓰지 않는다 (에디터가 못 읽음).

### 3.4 고스트 겹쳐 보기 (에디터)

- 시퀀서 패널의 Ghost 버튼: 참조 녹화를 골라 켜면, 그 안의 각 소스에 대해 대역 씬의 반투명 복제본을 띄우고 Reference
  트랙으로 움직인다. 헤드와 같은 시각.
- 카메라 소스는 프러스텀 와이어로 그리고, "참조 카메라로 락" 토글로 옛 화면과 새 화면을 번갈아 본다 (A / B 키).
- 사용자가 미세 조정을 시작한 뒤에는 고스트가 "조정 전 원본"의 기준이 된다.

### 3.5 녹화를 키로 굽기 (선택 기능)

Reference 트랙의 조밀한 샘플을 일반 Transform / Property 트랙의 키로 변환한다. 커브 에디터의 "키 줄이기"와 같은
알고리즘(오차 한계 내 최소 키)을 쓴다. 게임플레이를 녹화해 컷씬 재료로 쓸 때 필요하다. 코드 컷씬을 옮길 때는 쓰지
않는다 (원래 코드의 키 시각을 빌더로 그대로 옮기는 편이 정확하고 편집하기 쉽다).

## 4. 골든 테스트

두 실행의 결과가 같은지를 눈이 아니라 숫자로 확인한다. 쓰임: 코드 컷씬을 시퀀스로 옮긴 뒤 "똑같이 재생되는가",
플러그인이나 트랙 코드를 고친 뒤 "기존 시퀀스의 결과가 바뀌지 않았는가"(회귀 시험).

### 4.1 절차

1. 기준 상태에서: `--fixed-fps 30`과 프로젝트의 녹화 플래그로 실행 -> `<name>.golden.json` 저장. 코드 컷씬을 옮기는
   경우 **원래 코드를 지우기 전에** 만들어 저장소에 커밋해 둔다.
2. 바뀐 상태에서: 같은 방식으로 실행 -> `<name>.new.json`.
3. 비교: `-s res://addons/cine_tools/golden/diff.gd -- <golden> <new> [--tol-pos 0.01 --tol-deg 0.5 --tol-fov 0.1]`.
   headless. 소스 / 채널별 최대 오차와 그 시각, 허용 오차를 넘은 프레임 구간을 출력. 넘으면 종료 코드 1.

### 4.2 덤프 형식

```json
{ "name": "pickup", "fps": 30, "frames": 412,
  "sources": { "hero": { "sampler": "character",
      "channels": { "root.pos": [[x, y, z], ...], "root.rot": [[x, y, z, w], ...], "rShoulder": [...] } },
    "camera": { "sampler": "camera", "channels": { "pos": [...], "rot": [...], "fov": [...] } } },
  "events": [ { "frame": 301, "name": "pickup" } ] }
```

- 회전은 쿼터니언으로 저장하고 각도 차이로 비교한다.
- 이벤트(아이템 지급, 플래그 저장 등)의 발생 프레임도 기록 / 비교한다. 프로젝트가 `recorder.mark(name)`을 호출.

### 4.3 허용 오차와 예외

- 기본: 위치 1 cm, 회전 0.5 도, fov 0.1 도, 이벤트 +- 1 프레임.
- 비결정 요소(RUNTIME 4.8)의 채널은 비교에서 빼거나 넓은 오차를 준다 (`--ignore skirt.*`).
- nav 걷기처럼 길이가 달라질 수 있는 구간은 마커 사이를 구간별로 정렬해 비교한다 (`--align markers`).

### 4.4 seek 일관성 시험 (코어 쪽, 참고)

"임의 시각 seek 결과 == 처음부터 재생 결과"는 `cine_tools`가 아니라 코어의 단위 시험이다 (`tools/` 아래 headless
스크립트, ROADMAP 1단계). 같은 덤프 / 비교 코드를 재사용하기 위해 덤프 함수는 코어 평가 후 훅만 쓰도록 만든다.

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

## 6. 만들지 않는 것

- 멀티 테이크 관리 UI, 슬레이트, 타임코드: UE Take Recorder 에 있지만 이 규모에서는 불필요.
- 오디오 녹음.
- 네트워크 너머의 원격 기기 연결.
