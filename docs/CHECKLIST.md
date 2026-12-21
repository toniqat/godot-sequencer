# CHECKLIST: 사람이 에디터에서 확인할 항목

0, 4 ~ 8단계와 UX 검토 U1 ~ U5 에서 사람이 확인할 항목의 절차입니다. 코드는 다 들어가 있고 headless 에디터와 단위
시험으로 볼 수 있는 것은 이미 확인했습니다 (`README.md` 진행 기록). 여기 남은 것은 실제 화면, 마우스, 소리, 실행
중인 게임이 있어야 볼 수 있는 것입니다.

## 쓰는 법

- 항목마다 "결과" 줄에 `됨` 또는 `안 됨: (무엇이 어떻게)`를 적는다. 안 되면 짐작되는 대안도 적어 둔다.
- 다 적었거나 일부만 적었어도 Claude 에게 넘기면: 됨 항목은 이 문서에서 지우고 진행 기록에 남기며, 안 됨
  항목은 고치거나 설계 문서를 고친다.
- 완료 기준: 항목마다 "됨 / 안 됨 + 대안"이 진행 기록에 있고, 설계 문서의 해당 절이 결과로 갱신됨. 그 뒤 이
  문서가 비면 지운다.
- 순서는 위에서 아래가 편하다 (앞 절의 준비를 뒤에서 다시 쓴다).

## 공통 준비

1. Godot 4.7 로 이 저장소 루트(`project.godot`)를 연다. Project Settings > Plugins 에서 Cine Sequencer 가 켜져
   있는지 본다.
2. 주로 쓰는 데모 씬과 시퀀스:
   - `res://demo/world/demo_world.tscn` + `res://demo/sequences/duet.tres` (프로젝트 트랙, 키 편집)
   - `res://demo/world/demo_world.tscn` + `res://demo/sequences/camera.tres` (카메라, 샷, 테이크)
   - `res://tests/scenes/demo.tscn` + `res://tests/sequences/standard.tres` (0단계)
3. 시퀀스는 FileSystem 독에서 `.tres`를 더블 클릭하면 하단 "Sequencer" 패널에 열린다.
4. 편집한 파일은 확인이 끝나면 되돌린다: `git status`로 보고 `git checkout -- <파일>`. 새로 생긴 파일(테이크,
   사본)은 지운다.
5. 툴바 아이콘은 마우스를 올리면 이름이 나온다. 단축키는 패널에 포커스가 있을 때 동작한다 (표:
   `addons/cine_sequencer/README.md` "Shortcuts").

## 0단계: 기본 동작 (결과에 따라 설계 EDITOR 9 를 고친다)

준비: `res://tests/scenes/demo.tscn`을 열고 `res://tests/sequences/standard.tres`를 더블 클릭. Project Settings
(Advanced Settings 켜기) > `cine_sequencer/debug_tools` 를 켜고 플러그인을 껐다 켠다. 툴바 끝의 벌레 아이콘
"Stage 0" 메뉴와, Lock 드롭다운(A ~ D)이 생긴다.

### 0-1. 하단 패널 열림 (EDITOR 2)

1. `.tres` 더블 클릭으로 패널이 열리고 브레드크럼이 `demo > standard`인지 본다.
2. 패널을 닫고 씬 트리에서 `CinePlayer` 노드를 선택한다.
3. 기대: 두 경우 모두 패널이 열린다. 타임라인 슬라이더를 끌면 상자가 움직이고 조명이 바뀐다.

결과:

### 0-2. 뷰포트 Pilot (EDITOR 9.1)

1. "Stage 0 > Select stand-in" 으로 `_CinePreview/cam_a` 를 선택한다.
2. 툴바 Pilot (카메라 아이콘, Shift+P) 을 켜고 3D 뷰에서 오른쪽 마우스 + WASD 로 날아다닌다.
3. 기대: 카메라 노드가 에디터 뷰를 매 프레임 따라온다. 켜는 순간 뷰가 튀지 않는다. 끄면 멈춘다.

결과:

### 0-3. 뷰포트 Lock 후보 A / B / C / D (EDITOR 9.2)

5단계에서 B 를 채택했다 (사용자 결정). 여기서는 B 가 실제로 쓸 만한지, 다른 후보가 더 나은지 본다.

1. Lock 드롭다운에서 A 를 고르고 타임라인을 스크럽한다. B, C, D 도 같은 방법으로.
2. 후보마다 적는다: 뷰가 컷 카메라 결과를 보여 주는가 / 스크럽과 마우스 이동 중에도 유지되는가 / 기즈모와 클릭
   선택이 되는가 / "Off" 가 원래 에디터 뷰로 돌려 주는가.

결과: A: / B: / C: / D:

### 0-4. 대역 선택과 Undo 히스토리 (EDITOR 7, 8)

1. "Stage 0 > Select stand-in" 으로 스폰된 카메라를 선택한다. 이동 기즈모가 보이고 끌리는지 본다.
2. "Stage 0 > Undo history check" (시퀀스 길이 +1 s). 3D 뷰에 포커스를 두고 Ctrl+Z, 다시 해 보고 이번엔 패널에
   포커스를 두고 Ctrl+Z.
3. 기대: 어느 포커스에서 되돌려지는지, 씬이 수정됨(`*`)으로 표시되는지 적는다.
4. 0-1 ~ 0-4 끝나면 `debug_tools` 를 다시 끈다.

결과:

## 4단계: 타임라인 편집

준비: `res://demo/world/demo_world.tscn` + `res://demo/sequences/duet.tres`. 끝나면 두 파일을 `git checkout`.

### 4-1. 행 정렬, 그리기, 줌 / 팬 (EDITOR 4, 5)

1. 행을 펼치고(V, 화살표) 스크롤한다.
2. 기대: 왼쪽 아웃라이너 행과 오른쪽 타임라인 레인이 어긋나지 않는다. 플레이헤드, 마커, 키 모양이 제자리에
   그려진다. Ctrl + 휠 줌, Shift + 휠 팬이 자연스럽다.

결과:

### 4-2. 마우스 편집과 Ctrl+Z (EDITOR 5, 7)

각 동작 뒤에 패널에 포커스를 두고 Ctrl+Z 를 한 번 눌러 정확히 그 동작 하나만 되돌려지는지 본다.

1. 키 드래그 이동
2. 빈 곳 드래그로 박스 선택
3. Alt + 드래그로 키 복사
4. 선택한 구간 드래그 이동, 양 끝 드래그로 자르기
5. 구간 윗모서리 드래그로 ease in / out
6. 마커 드래그

결과:

### 4-3. 인스펙터 키 버튼, Enter, 오토키 (EDITOR 6)

1. Friend 노드를 선택. 인스펙터 위에 "Key transform" / "Key property" 가 보이는지.
2. 속성 하나를 키 버튼으로 키, 값을 바꾸고 그 트랙을 선택해 Enter.
3. 툴바 Auto key 를 켜고 플레이헤드를 다른 시간으로 옮긴 뒤 기즈모로 Friend 를 움직인다.
4. 기대: 2 에서 키가 생기고, 3 에서 그 시간에 키가 생긴다.

결과:

### 4-4. 인스펙터 편집 반영 (EDITOR 6)

1. 키 하나, 구간 하나, 마커 하나를 차례로 선택한다.
2. 인스펙터에서 시간, 값, ease 등을 바꾼다.
3. 기대: 타임라인 그림과 3D 미리보기가 바로 바뀐다.

결과:

### 4-5. 저장과 실행 (EDITOR 8)

1. 플레이헤드를 중간에 두고 Ctrl+S.
2. 터미널에서 `git diff demo/world/demo_world.tscn`.
3. 기대: 미리보기 값(움직인 위치 등)이 씬 파일에 없다. 씬을 직접 고친 것만 나온다.
4. F6 으로 데모 월드 실행 (또는 `godot --path . res://demo/world/demo_world.tscn -- --cutscene=duet`).
5. 기대: 편집한 duet 내용이 실행에 보인다.

결과:

## U1: UE 식 마우스와 키

준비: 4단계와 같다.

### U1-1. 휠 (EDITOR 5)

1. 아웃라이너 위와 타임라인 위에서 휠을 굴린다. 둘 다 같은 양으로 행이 스크롤되는지.
2. Ctrl + 휠 (줌, 플레이헤드가 보이면 그 둘레로), Shift + 휠 (시간 팬).

결과:

### U1-2. 오른쪽 / 가운데 버튼 (EDITOR 5)

1. 오른쪽 버튼으로 끌면 팬만 되고 메뉴가 안 뜨는지.
2. 오른쪽 클릭(제자리에서 눌렀다 떼기)은 메뉴를 여는지.
3. 레인 위에서 가운데 클릭하면 그 트랙에 마우스 위치 시간으로 키가 생기는지.

결과:

### U1-3. 구간 드래그 규칙 (EDITOR 5)

1. 시작과 끝이 있는 구간: 선택 안 한 상태에서 바로 끌어도 움직인다.
2. 시퀀스 전체를 덮는 구간(옅은 띠): 선택 전에는 그 위를 끌면 박스 선택, 선택한 뒤에는 이동.

결과:

### U1-4. 단축키 표 (EDITOR 13)

1. 타임라인에 포커스를 두고 `addons/cine_sequencer/README.md` "Shortcuts" 표의 키를 하나씩 눌러 본다.
2. 아웃라이너(행 목록)에 포커스를 두고 같은 키를 다시.
3. 가능하면 US 가 아닌 키보드 배열(한글 2벌식 등)로 `[` `]` `-` `=` `,` `.` 을 다시.
4. 기대: 표대로 동작하고, 에디터 자체 단축키와 겹쳐 엉뚱한 일이 일어나지 않는다.

결과:

## U2: 레이아웃

### U2-1. 트랜스포트, 시간 칸, 범위 막대 (EDITOR 3)

1. 기본 패널 높이에서: 아웃라이너 아래 트랜스포트 버튼, 아웃라이너 위 오른쪽 시간 칸, 타임라인 아래 범위 막대가
   잘리거나 겹치지 않는지.
2. 패널을 떼어(float) 창으로 띄운 뒤 같은 것을 본다.

결과:

### U2-2. 범위 슬라이더 (EDITOR 3)

1. 썸 가운데를 끌어 팬, 양 끝을 끌어 줌.
2. 썸 바깥 클릭: 그 지점이 가운데로.
3. 더블 클릭: 시퀀스 전체가 보인다.
4. 양옆 칸(재생 범위 시작 / 끝, 보기 시작 / 끝, 길이)에 값을 치고 Enter.

결과:

### U2-3. 룰러의 재생 범위 핸들 (EDITOR 5)

1. 룰러 아래쪽 초록(시작) / 빨강(끝) 핸들을 끈다.
2. 기대: 끌기 감각이 괜찮고 스냅이 걸리며, 한 번 끈 것이 Ctrl+Z 한 번에 되돌려진다.

결과:

### U2-4. 스냅 메뉴, fps 메뉴 (EDITOR 3)

1. 스냅 메뉴에서 몇 가지를 바꾼다. fps 메뉴에서 프레임 / 초 표시를 바꾼다 (Ctrl+Shift+T).
2. 에디터를 껐다 켠다.
3. 기대: 스냅 선택이 그대로 남아 있다.

결과:

### U2-5. Godot 4.5 플로팅 창 (D10)

1. Godot 4.5 (`C:\Godot_v4.5-stable_win64.exe\Godot_v4.5-stable_win64.exe`) 로 프로젝트를 연다.
2. 툴바 "Float" 버튼으로 패널을 창으로 뗀다.
3. 기대: 아래 트랜스포트와 범위 막대까지 제대로 배치된다. 창에서 에디터 단축키(Ctrl+S 등)가 먹는다.
4. 끝나면 `git status`: 4.5 가 다시 저장한 `.tscn` / `.tres` 가 있으면 `git checkout` 으로 되돌린다.

결과:

## U3: 가독성과 피드백

### U3-1. 밝은 테마, 200 % 배율 (EDITOR 2)

1. Editor Settings > Interface > Theme > Preset 을 Light 로. 패널 글자, 키, 트랜스포트 아이콘이 잘 보이는지.
2. Editor Settings > Interface > Editor > Display Scale 을 200 % 로 (재시작 필요). 같은 것을 본다.
3. 끝나면 원래 설정으로 되돌린다.

결과:

### U3-2. 호버와 드래그 툴팁 (EDITOR 5)

1. 구간 끝, ease 모서리, 키 위에 마우스를 올린다: 밝아지거나 커지는지.
2. 끌기 중 시간 / 변화량 툴팁이 나오고, 뷰 가장자리에서도 화면 안에 머무는지.

결과:

### U3-3. 거절 토스트 (EDITOR 2)

1. 트랙을 Lock 한 뒤 그 트랙 키를 끌거나 키를 넣어 본다 (거절됨).
2. 기대: 상태줄과 에디터 토스트(오른쪽 아래)에 이유가 나온다. 여러 번 반복해도 토스트가 쌓여 화면을 덮지 않는다.
3. 4.5 와 4.7 둘 다.

결과: 4.7: / 4.5:

### U3-4. 키 메뉴 (EDITOR 5)

1. 키를 몇 개 선택하고 오른쪽 클릭 > Set Key Time... : 대화상자에서 Enter 로 적용, 프레임 / 초 표시 둘 다.
2. Snap to Frame: 프레임 사이에 있던 키가 가장 가까운 프레임으로.
3. Duplicate: 그룹 행 키(Position 등)와 아이템 키(이벤트, 포즈) 위에서.

결과:

## U4: 아웃라이너

### U4-1. 레이어 막대 (EDITOR 5)

1. 바인딩 행의 키 표시 아래 가는 막대: 가운데를 끌면 그 바인딩 전체가 이동, 양 끝을 끌면 반대쪽 끝 기준 크기 조절.
2. 양 끝은 요약 키 아래에 있어서 잡기 어려울 수 있다. 실제로 잡히는지.
3. 스냅이 걸리고 한 번 끈 것이 Ctrl+Z 한 번.

결과:

### U4-2. 키 막대 (EDITOR 5)

1. 같은 값의 두 키 사이 가는 선이 눈에 띄는지, 끌면 두 키가 같이 움직이는지.
2. 박스 선택할 때 방해가 되지 않는지.

결과:

### U4-3. 값 칸 (EDITOR 4)

1. 채널 행 오른쪽의 값: 옆으로 끌어 바꾸기 (Shift: 빠르게). 위치, 회전, 스케일, 색 등 종류별로 속도가 알맞은지.
2. 클릭해서 숫자를 치기.
3. 기본 아웃라이너 폭과 200 % 배율에서 칸 폭이 충분한지.

결과:

### U4-4. 행 필터 (EDITOR 4)

1. 필터 박스 옆 필터 버튼의 드롭다운: Isolate Selected Rows, Only Rows with Keys, Only the Scene Selection,
   Show All Rows.
2. "Only the Scene Selection" 을 켠 채 씬 독에서 다른 노드를 선택하면 행이 따라 바뀌는지.

결과:

## U5: 편집 추가 기능

### U5-1. 선택 범위 (EDITOR 5)

1. 플레이헤드를 옮기며 I, O 를 누른다: 파란 띠와 룰러 위 막대가 재생 범위 핸들 옆에서 잘 보이는지.
2. 룰러 오른쪽 클릭 > "Select keys in the selection range": 그 안의 키만 선택.
3. "Loop the selection range" 를 켜고 재생(Space): 그 구간만 반복.

결과:

### U5-2. 구간 크기 조절과 슬립 (EDITOR 5)

준비: 데모의 Animation 트랙 클립(애니메이션 클립)에서.

1. Ctrl + 구간 끝 드래그: 동작이 늘어나거나 줄어든다 (rate).
2. Alt + 구간 몸통 드래그: 가장자리는 그대로, 안의 동작만 밀린다 (clip_in).
3. 각각 Ctrl+Z 한 번에 되돌려지는지.

결과:

### U5-3. 마커 (EDITOR 3, 5)

1. 마커 인스펙터에 comment 를 적고 마커 위에 마우스를 올린다: 툴팁에 comment.
2. 마커 오른쪽 클릭 > Color 하위 메뉴로 색 바꾸기.
3. 툴바 Markers 메뉴에서 마커를 고르면 선택되고 플레이헤드가 그리로 간다.

결과:

## 5단계: 카메라

준비: `res://demo/world/demo_world.tscn` + `res://demo/sequences/camera.tres`. 3D 뷰가 보이는 상태.

### 5-1. Lock 중 스크럽 (EDITOR 9.2)

1. Lock (Shift+C) 을 켜고 스크럽.
2. 기대: 컷이 바뀔 때 화면이 바뀐다. 블렌드(arc, lock_prev), 리그, 노이즈가 3D 뷰에 보인다.
3. View > Show Noise and Shakes 를 끄고 켜서 노이즈가 사라지고 돌아오는지.
4. 락된 뷰를 클릭해도 아무것도 선택되지 않는지.

결과:

### 5-2. Lock + Pilot (EDITOR 9.1)

1. Lock 상태에서 Pilot (Shift+P) 을 켜고 날아다닌다: 지금 시간의 컷 카메라가 움직이는지.
2. Auto Key 를 켜고 한 번 움직인다: 키가 생기고 Ctrl+Z 한 번에 되돌려진다.

결과:

### 5-3. 미리보기 창 (EDITOR 9.2)

1. Lock 상태에서 에디터 위쪽 2D 또는 Script 화면으로 바꾼다: 미리보기 창이 열린다. 3D 로 돌아오면 닫힌다.
2. View > Preview Window 로 직접 열고 닫기.
3. 창에 씬의 조명이 제대로 보이는지.

결과:

### 5-4. 가이드 (EDITOR 9.3)

1. View 메뉴의 가이드: 화면비 마스크, 3분할, 가운데, 세이프 프레임을 하나씩 켠다.
2. 100 % 와 200 % 배율에서 선 굵기와 위치가 맞는지.

결과:

### 5-5. CineCamera 기즈모 (CAMERA 2)

1. 씬에서 CineCamera 가 보이게 한다 (Lock 끄기).
2. 기대: 절두체 선, 위쪽 삼각형, 초점면이 그려진다. 선을 클릭하면 그 카메라가 선택된다.

결과:

### 5-6. Simulate (CAMERA 4.5)

1. 툴바 Simulate 를 켜고 재생 중에 투샷(`camera_shot_two`)에서 배우를 기즈모로 옮긴다.
2. 기대: 카메라가 바로 붙지 않고 약간 늦게(댐핑) 따라온다.

결과:

### 5-7. 리그 트랙 (CAMERA 4.5)

1. 카메라 바인딩 행의 "+" 메뉴에는 리그 트랙(Framing 등)이 있고, 카메라가 아닌 바인딩의 "+" 메뉴에는 없다.
2. 리그 구간을 선택하면 인스펙터에 필드가 나오고, Framing 의 targets 가 딕셔너리 배열로 편집된다.

결과:

## 6단계: 커브 에디터

준비: `duet.tres` 또는 `camera.tres`. 툴바 Curves 를 켠다 (커브 에디터가 별도 창으로 열린다).

### 6-0. 커브 에디터 창 (2026-12-21)

1. Curves 를 켜면 별도 창이 열린다: 위에 커브 도구, 왼쪽에 시퀀서와 같은 행 트리와 아래 트랜스포트, 오른쪽에 룰러와
   커브, 아래 범위 막대. Curves 를 끄거나 창을 닫으면 둘 다 꺼진다.
2. 창의 트리에서 Transform 행을 고르면 그 커브가 나오고, 위 오른쪽에 "시퀀스 > 바인딩 > 트랙"이 나온다. Event 같은
   커브 없는 행은 "This row has no curves" 문구.
3. Sync 끔: 창에서 행을 골라도 시퀀서 선택은 그대로, 시퀀서에서 골라도 창은 그대로. 창의 줌 / 팬이 시퀀서와 따로.
4. Sync 켬: 한쪽에서 행을 고르면 다른 쪽도 같은 행. 한쪽에서 줌 / 팬하면 다른 쪽도 같이 움직인다. 에디터를 다시 켜도
   체크 상태가 남는다.
5. 창에 포커스가 있을 때 Space (재생), Ctrl+Z (되돌리기), F / A (커브 맞추기)가 먹는다.
6. 재생 헤드: 룰러 위에 아래로 뾰족한 세로로 긴 오각형, 옆에 흰색 현재 프레임 (룰러 숫자와 같은 글꼴 / 크기). 오른쪽
   끝에서는 숫자가 오각형 왼쪽으로 간다. 시퀀서와 커브 창 둘 다.

결과:

### 6-1. 커브 편집 (EDITOR 10)

1. Transform 트랙 행이나 채널 행을 선택하면 그 커브가 나온다.
2. 키를 시간과 값으로 끌기. 탄젠트 핸들 끌기 (Alt: 양쪽 따로).
3. 박스 선택, Ctrl + 클릭으로 키 추가.
4. 기대: 끄는 동안 미리보기가 따라오고, 한 번 끈 것이 Ctrl+Z 한 번.

결과:

### 6-2. Ease 키 (RUNTIME 3.6)

1. ease 프리셋 키(다이아몬드)는 핸들 없이 곡선만 그려진다.
2. 커브 메뉴 > "Convert Ease to Bezier": 모양이 그대로이고 핸들이 생긴다.

결과:

### 6-3. 보기 조작

1. F (선택에 맞추기), A (전체), N (정규화 보기).
2. 범례 클릭으로 커브 숨기기, 오른쪽 클릭으로 잠그기.
3. 휠 / Ctrl + 휠 / Shift + 휠, 오른쪽 / 가운데 드래그 팬.

결과:

### 6-4. 녹화에서 키 줄이기 (TOOLS 3.5)

준비 (녹화 만들기):

```
C:\Godot_v4.7-stable_win64.exe\Godot_v4.7-stable_win64_console.exe --headless --path . --fixed-fps 30 -- --cine-record=pickup --cine-out=res://_rec
```

`res://_rec/_ref/pickup.ref.tres` 가 생긴다. 확인이 끝나면 `_rec` 폴더를 지운다.

1. `pickup.ref.tres` 를 열고 Reference 트랙 행 메뉴 > "Bake to Keys".
2. 커브 에디터에서 구운 키를 선택하고 Reduce Keys (Fine / Medium / Coarse 를 차례로).
3. 기대: 키 수가 크게 줄고 모양은 거의 같다.

결과:

### 6-5. Ghost (TOOLS 3.4)

1. 데모 월드 + `pickup.tres` 를 열고 View > Ghost 로 6-4 의 `res://_rec/_ref/pickup.ref.tres` 를 연다.
2. 기대: 반투명 사본들이 플레이헤드를 따라 움직이고 카메라 절두체가 보인다.
3. View > Lock to Reference Camera 를 켰다 끈다.

결과:

## 7단계: 서브시퀀스, 샷, 테이크

준비: 데모 월드 + `camera.tres`. 끝나면 `git status` 로 새 테이크 파일을 지우고 수정 파일을 되돌린다.

### 7-1. 샷 안으로 들어가 편집 (EDITOR 2)

1. 샷 구간(예: `camera_shot_orbit`)을 더블 클릭.
2. 브레드크럼이 "camera > camera_shot_orbit" 이 된다.
3. 안의 리그 키를 하나 고친다: 3D 뷰가 루트 시퀀스 기준 시간의 모습을 보여 준다.
4. Back 버튼으로 돌아온다.

결과:

### 7-2. 테이크 (EDITOR 11)

1. 샷 구간 오른쪽 클릭 > New Take: `..._t02.tres` 파일이 생기고 막대에 `t02` 가 보인다.
2. Switch Take 로 원래 테이크로, Delete Take 로 지우기.

결과:

### 7-3. 서브시퀀스 추가

1. "+" > Subsequence (또는 Shot) 를 추가하고 구간 메뉴 > Set Sequence... 로 시퀀스를 고른다.
2. 자기 자신이나 자기를 포함하는 시퀀스를 고르면 거절되고 토스트가 나온다.

결과:

### 7-4. 컷 썸네일

1. View > Cut Thumbnails 를 끄고 켠다. Camera Cut 행의 썸네일이 사라졌다 다시 그려진다.

결과:

### 7-5. 자식 시퀀스의 Time 트랙 (RUNTIME 4.7, EDITOR 2)

1. 오비트 샷(`camera_shot_orbit`)을 재생한다: 0.4 ~ 1.2 초(샷 기준)에 회전이 느려졌다가 뒤에서 빨라져 따라잡고,
   다음 샷으로 넘어가는 블렌드는 전과 같은 자리에서 시작한다.
2. 오비트 샷 안으로 들어가 Time 트랙의 키 값(0.5)을 0.25 로 고친다. Back 으로 돌아오면 샷 막대 안에 자식이 끝나는
   곳의 흰 세로선이 막대 끝보다 뒤라 보이지 않는다 (자식이 구간 안에서 끝나지 않음). 값을 1 보다 크게 하면 선이
   막대 안에 보인다.
3. 샷 구간 오른쪽 클릭 > Fit to the Child: 막대 끝이 세로선 자리로 간다. Ctrl+Z 로 돌아온다.
4. 자식 안에서 플레이헤드를 움직일 때 3D 뷰가 그 자식 시간의 모습을 보여 주는지(루트 시간 변환이 워프를 거치는지)
   본다.

결과:

## 8단계: 다듬기

준비: 데모 월드 + `duet.tres`.

### 8-1. 시간 편집 (EDITOR 5.1)

각각 Ctrl+Z 한 번에 되돌려지는지 본다.

1. 플레이헤드에서 분할 (Ctrl+/), 앞 자르기 (Ctrl+,), 뒤 자르기 (Ctrl+.).
2. 툴바 Ripple 을 켜고 자르기 / 구간 삭제: 같은 트랙의 뒤 구간이 따라온다.
3. 룰러 오른쪽 클릭 > Insert Time, 선택 범위를 잡고 Delete the Selection Range's Time.
4. 키 선택 > Scale Key Times..., 구간 메뉴 > Align Start / End to the Playhead.

결과:

### 8-2. 폴더와 색 라벨 (EDITOR 4)

1. 최상위 바인딩 행 메뉴 > Folder 로 폴더 만들기, 접기 / 펴기.
2. Colour Label 로 바인딩 / 트랙 / 폴더 행 색 지정: 왼쪽 띠와 레인 색.
3. 밝은 테마와 어두운 테마 둘 다에서 보기 좋은지.

결과:

### 8-3. Motion Trail (EDITOR 9.3)

1. View > Motion Trail 을 켜고 바인딩(Friend)을 선택: 3D 뷰에 경로와 키 점이 보인다.
2. 점을 끌면 그 키가 움직이고, Ctrl+Z 한 번에 되돌려진다.

결과:

### 8-4. Check (EDITOR 12)

1. 툴바 Check 버튼에 오류 / 경고 수가 나온다. 클릭하면 목록, 항목을 고르면 그것이 선택된다.
2. 일부러 오류를 만든다 (예: 컷의 카메라를 빈 바인딩으로) 그리고 Ctrl+S: 경고가 나온다.

결과:

### 8-5. Render Movie (EDITOR 12)

1. View > Render Movie 로 `duet` 을 렌더 (프로젝트 설정 `cine_sequencer/render_args_template` 가 데모 월드를
   `--cutscene=duet --auto=45 --quit` 로 실행한다).
2. 끝나면 `user://movies/duet.avi` (Windows: `%APPDATA%\Godot\app_userdata\<프로젝트 이름>\movies\`) 를 연다.
3. 기대: 컷씬 처음부터 끝까지 재생된다.

결과:

### 8-6. 라이브 링크 (TOOLS 5)

1. 데모 월드를 에디터에서 실행 (F6).
2. 툴바 Live 를 켠다. 툴팁에 연결 상태가 보인다.
3. "Live: Start in the Game" 으로 duet 를 게임에서 시작.
4. 에디터에서 키를 고치면 게임이 다시 읽는다. 스크럽하면 게임이 그 시간으로 간다. 재생 / 일시정지가 따라간다.

결과:

### 8-7. 단축키 다시 지정 (EDITOR 13)

1. Editor Settings > Shortcuts 에서 `cine_sequencer` 를 찾아 하나(예: Add a marker)의 키를 바꾼다.
2. 패널에서 새 키로 동작하고 옛 키로는 안 된다.
3. 4.5 에는 이 기능이 없다 (`EditorSettings.add_shortcut` 없음, 기본 키로만 동작). 4.7 에서만 본다.
4. 끝나면 원래 키로 되돌린다.

결과:

### 8-8. Audio 트랙, Animation Player 트랙 (RUNTIME 3.5)

1. 마스터에 Audio 트랙을 넣고 구간에 소리(`stream`)를 지정. 재생하면 들리고, 스크럽하면 조용하고, ease in / out
   으로 페이드된다.
2. AnimationPlayer 가 있는 바인딩에 Animation Player 트랙: 스크럽하면 그 시간의 포즈가 보인다.

결과:

### 8-9. 복사 (EDITOR 4)

1. 트랙 행 메뉴 > Duplicate track / Copy track, 바인딩 행 메뉴 > Duplicate binding / Copy its tracks / Paste tracks,
   마스터 행 > Paste tracks.
2. View > "Save a Copy of the Sequence...": 다른 파일로 저장되고 그 파일이 열린다. 확인 후 사본을 지운다.

결과:

### 8-10. 설명서만 보고 새 컷씬 (8단계 완료 기준)

1. `addons/cine_sequencer/README.md` 의 "Quick start" 만 보고 새 씬(또는 데모 월드 사본)에 새 컷씬을 만든다:
   바인딩, 키, 카메라와 컷, 마커 / 이벤트, Check, 저장.
2. 게임 코드에서 재생 (Quick start 8 의 코드).
3. 막힌 곳, 설명서에 없던 것, 헷갈린 것을 적는다.

결과:

## 채택 기능 (2026-12-21)

후보 인터뷰에서 채택해 구현한 기능. 준비는 "공통 준비".

### F-1. 커브 필터 (EDITOR 10, RUNTIME 3.6)

1. `duet.tres` 에서 Transform 트랙의 회전 키 몇 개를 값 칸에 170, -175 처럼 넣어 180 을 넘게 만든다.
2. Curves 를 켜고 그 키들을 고른 뒤 커브 메뉴 > "Euler Filter". 기대: 커브가 튀지 않게 이어지고 뷰포트의 회전은
   같다. Ctrl + Z 로 되돌아간다.
3. 6-4 의 구운 키(또는 손으로 넣은 들쭉날쭉한 키)를 고르고 "Smooth (Gaussian)..." (2 프레임), "Smooth
   (Butterworth)..." (3 Hz). 기대: 커브가 매끄러워지고, 고른 범위 밖의 키는 그대로.

결과:

### F-2. 조건 (RUNTIME 4.9, EDITOR 5)

1. `duet.tres` 의 한 바인딩 Transform 트랙에 "Add section here (new row)" 로 같은 시간대에 구간을 하나 더 만들고
   다른 위치 키를 넣는다.
2. 두 구간의 메뉴 > "Condition..." 에 `rich`, `!rich`. 구간 글자가 "? rich", "? !rich" 로 시작하고, 하나가 어둡다.
3. View > Condition Flags > rich 를 켜고 끄면 미리보기 위치가 바뀌고, 어두운 구간이 바뀐다.
4. 트랙 행 메뉴 > "Condition..." 에 `!rich`: 아웃라이너 이름 뒤에 "? !rich". rich 를 켜면 트랙 전체가 멈춘다.
5. Ctrl + Z 로 조건이 차례로 사라진다.

결과:

### F-3. 바인딩 위 서브시퀀스와 값 배율 (RUNTIME 5.1, EDITOR 10.1)

1. 새 시퀀스(`res://_tmp_jump.tres`)를 만들어 바인딩 하나(아무 노드)에 Transform 트랙, 구간 blend 를 additive 로 두고
   0 초 위치 0, 1 초 위치 (0, 1, 0) 키.
2. `duet.tres` 의 캐릭터 바인딩 행 > Add track > Subsequence, 구간을 만들고 Set Sequence... 로 1 의 파일.
3. 기대: 스크럽하면 캐릭터가 제자리에서 1 m 오른다. 구간 인스펙터 `scale_loc` 을 0.5 로 하면 0.5 m.
4. 구간을 더블클릭해 들어갔다가 Back 으로 나온다. 끝나면 `_tmp_jump.tres` 를 지운다.

결과:

### F-4. 경로 따라가기 (RUNTIME 3.7)

1. 데모 월드에 Path3D 를 하나 그리고 (점 3 개 이상), 시퀀스에 그 노드의 바인딩을 만든다.
2. 캐릭터 바인딩 > Add track > Path Follow. 구간 인스펙터 `path` 에 1 의 바인딩, `position` 키 0 초 0, 끝 1.
3. 기대: 스크럽하면 캐릭터가 경로를 따라가며 경로 방향을 본다 (`orient` yaw: 똑바로 섬). `units` meters 로 바꾸면 키가
   미터. Motion Trail 에 경로가 보인다.
4. `speed_property` 에 캐릭터 아래 노드의 속성(예: AnimationTree 파라미터)을 넣고 재생: 그 값이 속도(m/s)로 바뀐다.
5. 끝나면 씬과 시퀀스를 되돌린다.

결과:

### F-5. 애니메이션 굽기와 Bone 트랙 (RUNTIME 3.8)

1. 애니메이션이 든 FBX 또는 glTF (뼈 있는 캐릭터와, 가능하면 카메라 애니메이션) 를 프로젝트에 넣고 데모 월드에 인스턴스한다.
2. 그 인스턴스의 바인딩을 만들고, 바인딩 행 메뉴 > Bake Animation 에서 애니메이션 하나를 고른다.
3. 기대: 자식 바인딩 (스켈레톤, 카메라 등) 과 트랙이 생기고, 스크럽하면 원래 애니메이션과 같이 움직인다. 뼈가 튀지
   않는다. 카메라는 위치 / 회전과 fov 가 따라온다.
4. Reduce Keys 를 끄고 다시 구우면 매 프레임 키가 생긴다. Ctrl+Z 로 한 번에 사라진다.
5. 끝나면 씬과 시퀀스를 되돌린다.

결과:
