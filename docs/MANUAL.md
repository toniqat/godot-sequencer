# 사용 설명서 (한국어 요약)

자세한 설명서는 영어로 된 `addons/cine_sequencer/README.md` 입니다. 이 문서는 그 요약이고, 화면의 메뉴 이름과
코드 이름은 원문 그대로 둡니다.

## 0. 설치

어느 방법이든 `res://addons/cine_sequencer/` 에 들어가고, Project Settings > Plugins 에서 켠다.

- **Asset Library**: 에디터 AssetLib 탭에서 "Cine Sequencer" 를 찾아 설치. 내려받는 것은 `addons/cine_sequencer/` 뿐.
- **Release zip**: GitHub Releases 의 `cine_sequencer-X.Y.Z.zip` 을 프로젝트 폴더에 푼다. 이후 버전은 에디터의
  "Update" 버튼.
- **복사**: 저장소의 `addons/cine_sequencer/`. 개발 도구 `addons/cine_tools/` 는 이 방법으로만 받는다.

## 1. 개념

- 시퀀스 = 리소스 파일(`.tres`, 이름을 `.res`로 쓰면 바이너리): 바인딩(움직일 대상), 트랙, 구간, 키.
- `CinePlayer` 노드가 시퀀스를 **시간의 순수 함수**로 평가한다: 어느 시간으로 seek 해도 거기까지 재생한 것과 같다.
- 바인딩 종류: possess(씬에 있는 노드를 경로로 찾음), spawn(재생 시작 때 만들고 끝에 해제), Empty Node(스폰한 노드를 묶는 빈 노드), 프로젝트가 등록한 노드 타입.
  게임에서 코드로 노드를 넣으려면 행 메뉴 > Bind at Runtime 을 켜고 `player.bind(id, node)`.
- 게이트 마커: 게임 코드가 `open_gate(name)` 할 때까지 시간을 멈춘다. 이벤트: 시간이 지날 때 게임 코드를 이름으로 부른다.
- 끝 동작: 툴바 fps 메뉴 > At the End. Finish(끝내기), Hold(끝 상태로 유지), Loop(반복), Ping Pong(왕복). 게임에만 적용되고
  `CinePlayer.end_mode`로 바꿀 수 있다.
- 트랙 completion RESTORE 는 재생이 끝나면 원래 값으로 되돌린다.

## 2. 새 컷씬 만들기 (처음부터 게임에 넣기까지)

1. 플러그인 켜기 (Project Settings > Plugins > Cine Sequencer), 컷씬이 재생될 씬 열기.
2. 하단 "Sequencer" 패널 > `New Sequence...` 로 파일 만들기 (예: `res://cutscenes/intro.tres`).
3. 대상 추가: Scene 독에서 노드 선택 후 "+" > `Bind <노드>`, 또는 "+" > 씬 파일(spawn), 또는 "+" > Empty Node.
4. 움직임: 노드를 3D 뷰에서 옮기고 S (트랜스폼 키). Auto key 를 켜면 옮기기만 해도 키가 생긴다. 바인딩 행의 "+" 로
   다른 트랙 (인스펙터 속성, Visibility, Attach, Event, Audio, Animation Player, 프로젝트 트랙).
5. 카메라: "+" > `Camera (at the editor view)` (컷 포함). Pilot (Shift+P) 로 비행, Lock (Shift+C) 으로 컷 결과 보기.
   컷 우클릭 > Blending, "+" 로 Noise / Shake / 리그.
6. 게임 연결: 마커(M) 를 게이트로, Event 트랙 키로 게임 코드 호출.
7. 툴바 Check 로 검사, Ctrl+S 로 저장.
8. 게임에서 재생:

```gdscript
var player := CinePlayer.new()
player.sequence = load("res://cutscenes/intro.tres")
add_child(player)
player.event.connect(func(name, args): ...)
await player.play()
player.queue_free()
```

에디터에서 게임을 실행한 동안 툴바 Live 를 켜면 편집이 게임에 바로 반영되고 플레이헤드가 게임을 seek 한다. 게임에서
`CineLive.on_start` 를 정하면 View > `Live: Start in the Game` 으로 컷씬을 경로로 시작할 수 있다.

### 카메라 없는 시퀀스 (문, 장치, 배경 연출)

끝 동작을 Hold 로 두고 `play()`로 열고 `play_reverse()`로 닫는다. 움직이는 중에 불러도 그 자리에서 돌아간다.

```gdscript
player.play()            # 연다. 끝 상태로 유지
player.play_reverse()    # 지금 자리에서 닫는다 (reverse(): 방향만 바꾼다)
player.stop()            # 유지를 끝낸다 (스폰한 노드 해제)
```

- 게이트는 역방향에서도 멈춘다. 이번 회차에 연 게이트와 `pass_condition`(마커 인스펙터, 예: `unlocked, !jammed`)이 맞는 게이트는
  그냥 지나간다. 플래그는 `CinePlayer.flags`.
- Event 키는 `reverse`를 켠 것만 역방향에서 발동한다. 소리는 역방향에서 나지 않는다.
- Loop / Ping Pong 은 회차가 끝날 때 `looped`를 내고, `stop()` / `skip()` / `abort()` 때 `finished`를 낸다.

예: `demo/world/door_world.tscn`.

## 3. 편집 기능 요약 (8단계까지)

| 기능 | 위치 |
|---|---|
| 시퀀스 파일 열기 | FileSystem 더블클릭 또는 우클릭 > `Open in Sequencer`, 인스펙터의 `Open in Sequencer` / `Open with Scene`, 패널의 `Open...` (시퀀스만 나오는 목록) |
| 시퀀스 파일 만들기 | 패널 `New Sequence...`, FileSystem 폴더 우클릭 > Create New > `Cine Sequence...` |
| 구간 분할 / 트림 / 정렬, 시간 삽입 / 삭제, 키 시간 스케일, 리플 | 구간 / 룰러 메뉴, Ctrl+/ , Ctrl+`,` / `.`, 툴바 Ripple |
| 폴더 | Add > Folder, 행 메뉴 > Folder, 행을 끌어 넣기 / 빼기. 아이콘 더블 클릭: 색 |
| Empty Node (함께 움직이고 숨기는 묶음) | Add > Empty Node, 스폰한 노드나 카메라를 끌어 넣기. 안의 Transform 키는 Empty Node 기준 |
| 프로젝트 전용 노드 | Add 메뉴에서 등록된 이름. 등록: `CineNodeType` 상속 + `CineRegistry.register_node` (애드온 README "Node types") |
| 플레이헤드 옮기기 | 플레이헤드의 선이나 위쪽 오각형을 드래그 |
| 카메라 쉐이크 | 카메라 행의 "+" > Camera > Shake. 그 카메라가 컷일 때만 흔들린다 |
| 프레임 선택 | 타임라인 클릭 (흰 선). 우클릭 메뉴가 그 프레임에 작용: `Add <트랙> at Frame N`, 붙여넣기, 분할, 마커 |
| 컷의 카메라 바꾸기 | 컷 우클릭 > Camera (씬의 `CineCamera` 를 고르면 바인딩까지) |
| 마커 그룹, 숨기기 | 툴바 Markers (눈 아이콘, 우클릭 메뉴), 마커 우클릭 > Group |
| 색 라벨 | 바인딩 / 트랙 행 메뉴 |
| 트랙 / 바인딩 복제, 트랙 복사 / 붙여넣기, 시퀀스 사본 저장 | 행 메뉴, View > `Save a Copy of the Sequence...` |
| 서브시퀀스 / 샷 / 테이크 | Sub / Shot 구간 더블클릭, 구간 메뉴 (자식 안 Time 트랙은 자식 속도만 바꿈: 구간의 흰 선이 자식 끝, "Fit to the Child"로 끝을 맞춤) |
| 바인딩 위 서브시퀀스 (짧은 동작 재사용), 값 배율 | 바인딩 행 > Add track > Subsequence (자식의 첫 바인딩이 그 바인딩 위에서 돎, 자식 구간은 additive / relative 로), 구간 인스펙터 `scale_loc` / `scale_rot` / `scale_scale` / `prop_scales` |
| 가져온 애니메이션 (FBX / glTF) 을 키로 굽기, 뼈 포함 | 바인딩 행 메뉴 > Bake Animation (Reduce Keys 체크) |
| 경로 따라가기 (Path3D, 비율 / 미터, 속도를 걷기 애니메이션 파라미터로) | 바인딩 행 > Add track > Path Follow, 구간 인스펙터 `path` / `units` / `orient` / `speed_property` |
| Motion Trail (궤적, 키 점 드래그) | View 메뉴 |
| 컴포넌트 (값에만 키를 찍고 동작은 노드의 스크립트가) | 스크립트에 `_cine_update(time, delta, snap)`, 그 노드를 바인딩하고 Property 트랙 (애드온 README "Components", 예: `demo/character/gaze.gd`) |
| 검사 (에러 / 경고 목록) | 툴바 Check, CLI `validate_cli.gd` (에러면 종료 코드 1) |
| 영상 렌더 (Movie Maker) | View > `Render Movie...`, 프로젝트 설정 `cine_sequencer/render_args_template` |
| 라이브 링크 | 툴바 Live |
| 단축키 다시 지정 | Editor Settings > Shortcuts > `cine_sequencer` |
| 조건 (플래그로 트랙 / 구간 / 줄을 켜고 끔, 미리보기 플래그) | 구간 / 트랙 / 하위 트랙 메뉴 `Condition...`, View > Condition Flags. 게임: `CinePlayer.flags` 또는 `flag_fn` |
| 커브 편집, 고스트, 녹화 굽기 | 툴바 Curves, View > Ghost, Reference 트랙 행 메뉴 `Bake to Keys` |

Audio 트랙: 구간 = 소리 (`stream`, `bus`, `volume_db`, ease 페이드). 재생 중에만 소리가 나고 seek / 스크럽은 조용하다.
Animation Player 트랙: 구간 = 애니메이션 이름, 시간으로 평가하므로 스크럽해도 맞는 포즈가 보인다. 구간을 앞 구간 위로 겹치게 끌면
겹친 만큼 크로스페이드한다 (트랙 속성 `blend`, 이전 파일에서는 꺼져 있음).
Animation Tree 트랙: `AnimationTree`를 시퀀스의 시간으로 돌린다. 파라미터는 Property 트랙으로 키를 주고, 상태 이동(`travel`)과 OneShot
(`oneshot`)은 이 트랙의 키로 넣는다. 역재생과 스크럽도 재생과 같은 자세다. 루트 모션은 적용하지 않는다.
본에 붙이기: Attach 구간과 카메라 리그의 `bone`에서 본 이름을 고른다 (`socket`은 비우거나 `Skeleton3D`의 경로).

## 4. 코드 컷씬을 시퀀스로 옮기는 절차

1. **코드 버전 녹화**: Take Recorder(`addons/cine_tools`)를 씬에 붙이고 샘플할 대상(배우 트랜스폼, 카메라, 페이드
   속성)과 이벤트를 지정, `--fixed-fps 30 -- --cine-record=<이름>` 으로 한 번 실행. `<이름>.golden.json` 과
   Reference 시퀀스가 나온다.
2. **빌더 작성**: `await` 체인을 `CineBuilder` 호출로 옮긴다. 이징은 같은 이름으로 (프로젝트 이징 함수는 같은 이름으로
   등록), 타이머는 `then_timer()` (고정 프레임에서 타이머는 프레임 단위로 늦는다). 또는 Reference 시퀀스에서
   `Bake to Keys` 로 시작.
3. **시퀀스 버전 녹화**: `recorder.record_player(player, 이름, sources)`.
4. **비교**: `golden/diff.gd` (게임에 따라 길이가 다른 부분은 `--align markers`). 허용 오차를 넘는 채널이 없을 때까지 고친다.
5. 비교를 시험으로 남겨 이후 편집이 움직임을 바꾸면 잡히게 한다.

예: `demo/cutscenes/sequences.gd` 는 `demo/cutscenes/pickup_code.gd` 를 이 방법으로 옮겨 0.0001도 이내로 맞는다.

## 5. 배포

export 필터로 에디터 부분만 뺀다 (런타임은 게임에 포함):

```
exclude_filter="addons/cine_tools/*, addons/cine_sequencer/editor/*, addons/cine_sequencer/plugin.gd, addons/cine_sequencer/plugin.cfg, addons/cine_sequencer/icon.svg"
```
