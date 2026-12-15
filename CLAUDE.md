# 프로젝트: 와르르 블록 대전

같은 핫스팟/와이파이에 연결한 안드로이드 폰끼리 하는 낙하 블록 대전 게임. (고양이 마을과는 별도 앱)

## 기본 정보
- 엔진: Godot 4.7, 언어: GDScript
- 개발자: Python 경험만 있는 초보 개발자 → 코드에 **한국어 주석을 충분히** 단다. Python과 다른 GDScript 문법이 처음 나오면 짧게 설명한다.
- 플랫폼: Android 폰, 세로 화면, 터치 조작. APK를 폰에 직접 설치한다.
- 이름과 모습은 이 게임만의 것으로 만든다. (다른 유명 게임의 이름·그림·색 구성을 베끼지 않는다)

## 구조
- `scripts/config.gd` (`Config`): 모든 설정값(판 크기, 속도, 방해 줄 표, 아이템, 포트). 숫자는 여기서만 바꾼다.
- `scripts/board.gd` (`Board`): 판 규칙만. 칸 값 = 색(아래 4비트) + 아이템 번호×16. 7개씩 섞은 주머니로 블록을 뽑는다.
- `scripts/board_view.gd` (`BoardView`): 칸 값 배열을 그린다. 내 판·상대 판 공통. 안개·탈락·목표·방패 표시.
- `scripts/game.gd`: 게임 화면. 중력·굳히기·조작(여러 손가락 터치를 `_input`에서 직접 처리)·공격·아이템·승패. 화면 요소는 720x1280 `stage` 안에 놓고 가운데 정렬.
  - 버튼 4개 ◀ ▶ ↻ ▼. ▼는 ◀ ▶ 와 같은 규칙: 한 번 = 한 칸, 꾹 = 쭉(`SOFT_DROP_DELAY` 뒤부터).
    바닥까지 쾅(되돌릴 수 없음)은 ▼ 톡톡 두 번(`DOUBLE_TAP_TIME`) 또는 판을 아래로 휙(`SWIPE_*`)으로만.
    첫 번째 톡 뒤에는 ▼ 그림이 금색 ⤓로 바뀌어 "한 번 더 = 쾅"을 알려 준다. 쾅 직후 `DROP_COOLDOWN` 동안 ▼ 무시,
    ▼를 누른 채 새 블록이 나오면 손을 뗐다 다시 눌러야 내려간다.
  - 떨어질 자리 미리 보기는 꺼 둠(`GHOST_ENABLED`). 줄 레벨 + `SECONDS_PER_LEVEL`초마다 레벨이 올라 빨라진다.
- `scripts/fx.gd` (`Fx`): 손맛 연출 층(조각 튀기, 번쩍임, 떠오르는 글자, 날아가는 공). 흔들림은 game.gd가 내 판 위치를 흔든다. 진동은 폰에서만.
- `scripts/sfx.gd` (autoload `Sfx`): 효과음을 처음 켤 때 코드로 합성한다. `assets/sounds/<이름>.wav|.ogg`가 있으면 그 파일을 쓴다. 이름: move, rotate, drop, clear1~4, item_get, item_use, send, hit, block, level, win, lose, danger.
- `scripts/lobby.gd`: 이름, 방 만들기, 방 찾기(자동 + 번호 입력), 혼자 하기 카드(머리 쓰는 놀이: 전술·영토·왕국·상자·포탄·네 알·OXO·벽 쌓기 / 손이 빠른 놀이: 폭탄 미로·색칠·블록·순발력·숨은그림·⚙ 순발력 설정). 방장 화면도 같은 카드: 전술·영토·왕국·OXO·네 알은 딱 두 명일 때만, 상자 따먹기·색칠 대전·포탄 언덕·폭탄 미로·벽 쌓기는 2~4명일 때만 보인다.
  - 꾸밈: `scripts/lobby_backdrop.gd`(`LobbyBackdrop`)가 그러데이션 바탕·천천히 떨어지는 옅은 블록·"와르르" 블록 로고(첫 화면만)를 그린다. 놀이 버튼은 `_game_card`(동그란 아이콘·이름·인원 설명, 아래 테두리가 두꺼운 입체 카드). 놀이 목록은 `GAMES_THINK`(머리 쓰는 놀이)·`GAMES_QUICK`(손이 빠른 놀이) 한 곳에서 첫 화면과 방장 화면이 같이 쓴다. 새 놀이 후보 조사는 [docs/new_games_research.md](docs/new_games_research.md).
- `scripts/net.gd` (autoload `Net`): ENet 연결(방장 = 서버, 아이디 1). 방 찾기는 손님이 UDP `FIND`를 브로드캐스트하고 방장이 `ROOM`으로 답장. 게임 중에는 각자 자기 판을 계산하고 판 모양(`_state`, 0.1초 간격 + 1초마다), 공격(`_attack`), 탈락(`_out`)만 주고받는다.

## 숨은그림 찾기 (성인 난이도)
- 잡지 숨은그림·월리를 찾아라 방식: 한 장의 빽빽한 색칠 일러스트 장면 안에 물건을 장면과 같은 선으로 숨긴다.
- 색칠: 소품은 `col(색)`으로 칠하고(`HiddenProps`의 BRIGHT·PASTEL·WOOD·SKIN·HAIR 색 모음), `HiddenPuzzle.fills`에 뒤→앞 순서로 모인다. `HiddenWorld`가 색칠을 먼저 칠하고 그 위에 선을 그린다. 그림자(`shadow`)는 ghost 색칠이라 뒤의 선을 가리지 않는다.
- `scripts/hidden_props.gd` (`HiddenProps`): 장면 소품 선 그림(아이들, 동물, 책장, 책상, 의자, 화분, 상자, 책, 벽 장식…). 소품마다 "채우기(종이색, 뒤를 가림) + 선". 숨길 물건과 같은 모양의 소품은 넣지 않는다.
- `scripts/hidden_shapes.gd` (`HiddenShapes`): 숨길 물건 33개의 선 그림(-0.5~0.5 좌표)과 한글 이름.
- `scripts/hidden_puzzle.gd` (`HiddenPuzzle`): seed + 단계로 장면을 만든다(같은 seed면 같은 그림 → 대결에서 모두 같은 그림). 벽 → 바닥 납작한 것 → 서 있는 것 순서로 그리고, 3px 칸 가림 계산으로 앞 그림 뒤의 선을 지운다(`_flatten`). 물건은 후보 48개 중 윤곽선이 장면 선과 맞닿는 비율(`_alignment`)이 단계의 `camo`에 맞는 자리에 숨긴다. `clear` 확률로 물건 안쪽 장면 선을 지운다.
- `scripts/hidden_world.gd` (`HiddenWorld`): 그림을 그린다. 장면 선과 물건 선은 같은 색(`HIDDEN_INK`)·굵기. 확대·이동은 노드 scale/position으로 해서 다시 그리지 않는다. `scripts/shape_icon.gd`는 찾을 목록 칸의 물건 그림.
- `scripts/hidden_game.gd`: 한 손가락 끌기 = 이동, 두 손가락 = 확대(PC는 휠), 톡 = 찾기. 엉뚱한 곳을 누르면 잠깐 못 누름(+혼자 하기는 시간 벌칙). 💡 힌트는 근처 동그라미만 보여 줌. 시작 전 3·2·1.
- 혼자 하기(오락실 방식): 50단계. 난이도는 `Config.HIDDEN_STAGE_FIRST` → `HIDDEN_STAGE_LAST` 사이를 단계만큼 섞는다(`HiddenPuzzle.stage_settings`). 제한 시간(시간 막대), 하트 3개(실수하면 하나 줄어듦), 점수(찾기 + 연속 + 남은 시간·하트 보너스). 단계(`[hidden] level`)와 최고 총점(`best_score`)을 `user://settings.cfg`에 저장, 이어서 하는 총점은 `Net.hidden_run_score`.
- 장면 6종: 흑백 낙서 3종 — 우주(`_space`), 바닷속(`_sea`), 꽃밭(`_garden`). 바닷속·꽃밭은 `_scatter(things, blocked)`로 흩뿌린다(새 낙서 장면은 소품 함수를 만들고 things 목록만 채우면 됨). 흑백 선 그림. 낙서를 겹치지 않게 흩뿌리고 물건은 작게, 빈 곳에 고르게 놓음 — `s["free"]`), 교실(`_room`), 공원(`_park`), 넣어 둔 그림 파일(`_image_scene`). `assets/scenes/`에 png·jpg를 넣으면 그림의 어두운 선·색 경계를 선 자리로 읽어 그 위에 물건을 숨긴다(방법은 `assets/scenes/README.txt`).
- 대결: `Net.start_match("hidden")`. 찾을 때마다 `Net.send_score`, 방장이 처음 다 찾은 사람을 `declare_winner`로 정함. 🏠로 나가면 점수 -1(그만둠).
- `Net.match_mode`("blocks"/"hidden")로 어느 화면을 열지 정한다.

## 순발력 대결 (미니게임 모음)
- `scripts/party_game.gd`, `scenes/party.tscn`. 미니게임 20가지(`Config.PARTY_GAMES`, 모두 폰 화면만 보고 하는 것): 🟢 초록불 누르기, 👆 연타, 🔢 숫자 차례로, 🔍 같은 그림 찾기, 🎨 글자 색 맞히기, ⏱ 딱 5초 멈추기, 🐹 두더지 잡기(16칸·🌟3점·💣−3), 🐟 몇 마리일까, 🧠 반짝 순서 기억, 🎯 가운데 멈추기, 🧺 과일 받기, 🎈 색 풍선 터뜨리기(비슷한 색·중간에 색 바뀜), 💣 심지 폭탄(보이는 심지, 닿기 직전에 누르기), 🧭 화살표 따라(빨강은 반대쪽), ⚖️ 더 큰 쪽, 👀 다른 색 찾기, 🧱 탑 쌓기, 🤸 줄넘기, 🏹 움직이는 과녁, ➕ 빠른 계산. 한 대결은 기본 7판, 판마다 겹치지 않게 무작위. ⚙ 순발력 설정(`Net.party_settings`, `[party_settings]`에 저장, `_begin`의 options로 `Net.match_options`에 전달): 판 수 3·5·7·10(`PARTY_ROUND_CHOICES`, 기본 7), 미니게임 켜고 끄기(최소 3개), 팀전(4명 이상 짝수, `teams` 🔴0·🔵1), 🎁 꼴찌 도움(`_pick_helped`, `_helped_value`: 시간 15%↓·개수 20%↑). 기획(고르는 기준, 실력 종류, 점수)은 [docs/party_plan.md](docs/party_plan.md).
- 진행: 진행 담당(방장, 혼자 할 때는 나)이 `Net.send_party("round")` → 각자 게임 후 `"result"`(기록) → 진행 담당이 순위·점수(`PARTY_POINTS`)를 `"round_end"`로 → 마지막에 `"final"`. 기록을 `PARTY_WAIT_EXTRA`초 넘게 못 받으면 실패로 처리.
- 판 번호마다 같은 난수 씨앗(`match_seed + 판×7919`)이라 숫자 배치·초록불 시각·두더지 순서가 모두에게 같다.
- 혼자 연습: 게임마다 최고 기록을 `user://settings.cfg`의 `[party] best_<게임>`에 저장.
- 새 미니게임 추가: `PARTY_GAMES`에 한 줄, `party_game.gd`에 `_<id>_start`(필요하면 `_update`)를 만들고 `_start_game`·`_update_game`·`_format`에 연결, 끝나면 `_finish(기록)`.
- 시험: `C:/Claude_code_tests/block_battle/test_party.gd` (`-- solo` / 창 여럿: `-- host <인원> [team]`, `-- guest <인원> [team] <이름표>`), 설정 화면: `test_party_settings.gd`.

## 📦 점 잇기 상자 따먹기 (차례대로, 2~4명)
- 기획은 [docs/easy_games_plan.md](docs/easy_games_plan.md) (🎨 색칠 대전과 함께). 두 점 사이에 선 하나씩, 네 번째 변을 그으면 상자를 따고 한 번 더. 판 크기 작게 4×4·보통 5×6·크게 6×8.
- `scripts/dots_rules.gd` (`DotsRules`): 선 번호(가로선 먼저 `r*w+c`, 그다음 세로선), `play(선)`, `is_risky`(세 번째 변), `completes`, 사건(line, turn, end). 차례 20초(`TURN_TIME`).
- `scripts/dots_ai.gd` (`DotsAI`): 쉬움(가끔 땀)·보통(따기 → 안전한 선 → 가장 적게 내주기)·어려움(+ 마지막 두 칸 넘기기 `_double_deal`, 남은 곳이 모두 3칸 이상 연쇄일 때만).
- `scripts/dots_view.gd` (`DotsView`): 종이·점·선(쭉 그어짐)·딴 상자(톡 커짐)·방금 그은 선 반짝·미리 보기(위험하면 빨강 + "⚠ 상자를 내줘요", 켜고 끄기 저장 `[dots] hints`).
- `scripts/dots_game.gd`, `scenes/dots.tscn`: 누르고 있으면 가장 가까운 선 미리 보기, 떼면 긋기. 시간 초과는 보통 AI가 대신 둠. 나간 사람 자리도 방장이 AI로 둠.
- 연결(`Net.send_game` / `game_msg`): 손님 "hello" → 방장이 판 크기 골라 ▶ 시작 "go"{size, first} → 손님 "pick"{n, e} → 방장 확인 후 "move"{n, e} → 모두 같은 순서로 긋기. "again". 자리 순서는 `Net.seat_ids(4)`.
- `scripts/game_ui.gd` (`GameUI`): 큰 버튼, 글자, 사람 칩 줄(`draw_chips`), 진동 — 상자 따먹기·색칠 대전 공용.
- 시험: `test_dots_rules.gd`(규칙·AI 세기), `test_dots_ui.gd`(미리 보기·긋기·위험 표시·끝), `test_dots_net.gd`(창 두 개, 두 폰 판 해시 비교).

## 📱 안드로이드 뒤로 가기
- `project.godot`의 `application/config/quit_on_go_back=false`. `Net._notification`이 `NOTIFICATION_WM_GO_BACK_REQUEST`를 받아 `Net.go_back()` → 지금 화면의 `on_back()`(없으면 로비로).
- 놀이 화면: 혼자 하기·준비·끝 화면이면 로비로, 대결 중이면 "그만할까요?"(다시 누르면 닫힘). 블록 대전은 대전 중이면 `send_out` 후 나감. 로비: 방·방 찾기·설정 → 첫 화면, 첫 화면은 2초 안에 두 번 눌러야 앱 종료.
- **새 놀이 화면을 만들면 `on_back()`을 꼭 넣는다.** 시험: `test_back.gd`.

## 🛡️ 전술 대전 (1:1 턴제 전술, 운 없음)
- 기획(전략 게임 종류 조사, 고른 까닭, 병사 표, 규칙)은 [docs/tactics_plan.md](docs/tactics_plan.md). 전략이 세 겹: 10점으로 **부대 짜기**(몰래) → 내 쪽 두 줄에 **배치** → **전투**(차례마다 서로 다른 병사 2명이 이동→공격).
- 병사(`UNITS`, 7종 + 대장): 👑대장(공짜, 쓰러지면 패배) 🗡검사 🔱창병(반격 2, 기병에게 3, 돌격 막음) 🛡방패병(옆 아군 피해 −1) 🏹궁수(2~3칸, 반격 없음) 🐎기병(이동 4, 3칸 넘게 달려와 치면 +1) 🔮마법사(1~2칸, 맞은 적 옆의 적도) 🌿치유사(1~2칸 아군 +2, 공격 못 함). 근접으로 맞고 살면 반격 1.
- **장군**(`GENERALS`, `GENERAL_ORDER`): 부대 짜기 맨 위에서 하나 고르고(`[tactics] general` 저장), 👑 대장 자리에 선다(쓰러지면 패배). 🦁 용맹(체력 6·공격 2, 호령: 장군 2칸 안에서 치면 +1, `RALLY_RANGE`) · 🏰 성벽(체력 8, 방패병과 장군 옆 아군 피해 −2) · 🌪 질풍(체력 5, 기병 말고 모두 이동 +1) · 🦉 책사(체력 4, 부대 점수 12점 `OWL_BUDGET`). 장군 능력이 반영된 능력치는 `rules.info(uid)`/`max_hp(uid)`(setup 때 `make_info`로 만듦)이고, 화면·AI는 `UNITS` 대신 이것을 쓴다. 균형: 어려움 AI 48판 리그에서 42~54%(`balance_generals.gd`).
- 보너스(운 없음, 피해 최소 1): 협공 +1(치는 적 옆에 내 병사가 또 있음) · 언덕 +1(멀리 쏘는 병사는 사거리 +1) · 돌격 +1 · 숲 −1 · 방패 −1.
- 지형(`TERRAIN_INFO`): 평지·🌲숲·바위(못 지나감)·⛰언덕·🌊강(못 지나감, 화살·마법은 넘어감)·🌉다리·💧샘(내 차례 끝에 +1). 지도(`MAPS`, `MAP_ORDER`): 초원·강 건너기·언덕 요새·숲 속·샘 다툼·무작위. 지도 줄은 2~4행만 적고 5~6행은 점대칭으로 채운다.
- 승리: 대장 쓰러뜨리기 / 🏳깃발(3,4)을 내 차례 끝에 4번 연속(옆에 적이 붙어 있으면 다툼 중이라 안 셈) / 40차례 뒤 체력 합.
- 균형 시험에서 고친 것: 첫 차례 1명 규칙은 나중 사람이 너무 유리해서 없앰. 깃발이 너무 빨라서 3→4번 + 다툼 규칙. 어려움 vs 쉬움 9/12, 어려움끼리 먼저 둔 쪽 5/10.
- `scripts/tactics_rules.gd` (`TacticsRules`): `setup(seed, armies, first, map, generals)`, `reach`, `path_to`, `targets_from`, `forecast`(피해·반격·보너스 이름·치료 여부, 예상 창에 씀), `act(side, uid, to, target)`, `end_turn`, `stats`(준 피해·쓰러뜨림·치료), `PRESETS`(균형·돌격·원거리·수비), `default_layout`, `valid_army`.
- `scripts/tactics_ai.gd` (`TacticsAI`): 모든 (병사 × 칸 × 칠 적)을 해 보고 점수(체력 값어치·전진·깃발), 상위 후보에 위협(상대가 다음 차례 줄 피해)·공격 기회를 반영. 쉬움(위협 안 봄)·보통·어려움.
- `scripts/tactics_view.gd` (`TacticsView`): 나무 틀 판, 지형 그림(나무·언덕·바위·물결·다리·샘), 휘날리는 깃발, 병사 메달(팀 고리·체력 고리·체력 숫자, 대장 금테), 이동 칸·경로 화살표·위협 빗금·조준 표시, 걷기·화살·번개·베기·치료 반짝임·조각 효과.
- `scripts/tactics_game.gd`, `scenes/tactics.tscn`: 위쪽 두 사람 판(남은 병사, 깃발 진행 점, 차례 수), 🏳 그만·❔ 규칙 도움말. 부대 짜기(병사 카드 2열 + / −, 점수 동전, 바로 고르기 4개) → 지도·배치(아래 카드에서 ◀ ▶ 지도, 끌어서 놓기·톡 톡) → 전투(내 병사 톡 → 파랑 이동+경로, 빨강 공격·초록 치료 조준 → 대상 톡 = 아래에 **전투 예상** 창(피해·반격·보너스·쓰러뜨림) → ⚔ 공격! 또는 한 번 더 톡, ✓ 대기, 적 톡 → 위협 범위+정보 카드) → 끝 화면(리본 제목, 지도·차례, 나 vs 상대 기록 막대). 차례가 바뀌면 띠가 지나간다. 내 편은 항상 파랑·아래.
- 연결: 손님 "hello" → 방장 "map"{name, seed}(지도를 바꿀 때마다) → 손님 "army"{army, gen} → 방장 "start"{seed, map, a0, a1, first, g0, g1} → 행동 "act"{n, uid, x, y, target}·"end" → 방장이 순서 번호(n) 붙여 "act"·"endturn"을 보냄. "again"(부대 다시 짜기), "leave". 지도는 방장만 고른다.
- **🧩 문제 풀기**(혼자 하기, 부대 짜기의 🧩 단추): `scripts/tactics_puzzles.gd`(`TacticsPuzzles.LIST`, 30개)의 판을 `rules.setup_puzzle(p)`로 놓고 이번 차례 안에 상대 장군 잡기. 1~6번 한 번, 7~30번은 두 번이 꼭 필요. 문제는 `C:/Claude_code_tests/block_battle/make_tactics_puzzles.gd`가 `rules.winning_lines`로 확인하며 만든다(다시 만들면 이 파일이 바뀜). 💡 힌트는 지금 판에서 `winning_lines`로 다시 찾아 병사 → 칸 순서로 보여 줌. 진행은 `[tactics] puzzle_done`. 시험: `test_tactics_puzzle.gd`.
- 시험: `test_tactics_rules.gd`(규칙·균형·AI), `test_tactics_ui.gd`, `test_tactics_net.gd`(창 두 개, 상태 해시 비교).

## ⭕ OXO · 🔴 네 알 잇기 (1:1, 차례대로)
- 한 화면 `scripts/line_game.gd`를 `scenes/ttt.tscn`·`scenes/four.tscn`이 같이 쓰고, `Net.match_mode`("ttt"/"four")로 놀이를 고른다.
- `scripts/line_rules.gd` (`LineRules`): `VARIANTS`(OXO 3×3·3개, 네 알 7×6·4개·떨어뜨리기). 수 번호는 OXO 칸 번호, 네 알 세로줄 번호. `play`, `legal_moves`, `target_cell`, AI용 `push`/`pop`, 사건(place, end), `win_cells`.
- `scripts/line_ai.gd` (`LineAI`): 미니맥스 + 알파-베타. OXO 보통·어려움은 끝까지 읽음(어려움은 절대 안 짐). 네 알은 쉬움 2·보통 3·어려움 5수 앞 + 4칸 창 점수(창 목록은 한 번만 만들어 둠). 바로 이기는 수는 늘 두고, 보통은 실수해도 바로 지는 자리는 막는다. 화면은 AI를 `Thread`로 돌려 멈추지 않는다.
- `scripts/line_view.gd` (`LineView`): OXO는 종이 위 손그림 격자에 ⭕✕가 그려지고, 네 알은 파란 판에 알이 떨어져 통 튄다. 이긴 줄 긋기, 네 알 미리 보기 알(누르고 있으면 그 줄 위에).
- 끝 화면에 이긴 판 수 누적, 먼저 두는 사람은 판마다 번갈아. 상대 세기는 `[line] level_ttt`/`level_four`.
- 연결: 손님 "hello" → 방장 ▶ "go"{first} → 손님 "pick"{n, m} → 방장 "move"{n, m} → "again"{first}, "leave". 방에 딱 두 명일 때만.
- 시험: `test_line_rules.gd`(규칙·AI 세기·시간), `test_line_ui.gd`(톡으로 끝까지·한 번 더·뒤로), `test_line_net.gd`(`-- host`/`-- guest`, 판 해시 비교).

## 🧱 벽 쌓아 길 막기 (차례대로, 2~4명)
- 9×9 판, 맞은편 끝 줄(그 사람 색으로 물든 줄)에 먼저 닿으면 승리. 내 차례에는 말 한 칸 이동 또는 벽 하나(두 칸 길이). 벽으로 길을 완전히 막으면 안 됨. 옆 말은 뛰어넘고, 뒤가 막히면 옆으로 비껴 뜀. 벽 수 2명 10·3명 7·4명 5개.
- `scripts/wall_rules.gd` (`WallRules`): 수 번호 = 칸(y*9+x) 또는 `WALL_BASE`+방향×64+y×8+x(교차점 0~7). `pawn_moves`, `wall_fits`(겹침·십자), `can_wall`(모두 길이 남는지 BFS), `distance`/`shortest_path`, `play`, `clone`, `snapshot_hash`.
- `scripts/wall_ai.gd` (`WallAI`): 점수 = 가장 앞선 상대의 남은 걸음 − 내 남은 걸음. 말 이동 후보 + 상대 지름길 앞쪽을 막는 벽 후보(쉬움 2·보통 4·어려움 8 이음새), 벽은 아껴 쓰는 값(`wall_cost`)을 빼고, 상대가 2걸음 안이면 아끼지 않음.
- `scripts/wall_view.gd` (`WallView`): 나무 판·칸·목표 줄 색·벽(놓은 사람 색 줄)·동물 말·갈 수 있는 칸 점. 내 말이 항상 아래에서 시작하도록 판을 돌린다(`turns`, 자리 0·1·2·3 → 0·2·3·1). 칸은 `_rot(c, k, 8)`, 벽 교차점은 꼭짓점(+1)으로 `_rot(c, k, 9)`, 홀수 번 돌리면 가로·세로가 바뀜.
- `scripts/wall_game.gd`, `scenes/walls.tscn`: 🚶 움직이기(빛나는 칸 톡) / 🧱 벽(판을 누르면 가장 가까운 자리에 미리 보기, 초록 = 놓을 수 있음·빨강 = 안 됨) → ↔↕ 돌리기 → ✔ 놓기. 혼자 하기 상대 1~3명·세기(`[walls] ai_count/level`).
- 연결: 상자 따먹기와 같음 ("hello" → "go"{first} → "pick"/"move"{n, m} → "again"). 나간 사람 자리는 방장이 AI로.
- 시험: `test_wall_rules.gd`(벽·뛰어넘기·가두기 금지·AI 세기·4명), `test_wall_ui.gd`(톡 이동·벽 놓기·끝까지·4명 판), `test_wall_net.gd`(창 두 개, 손님 판은 180° 돌아감, 해시 비교).

## 💣 폭탄 미로 (실시간, 2~4명)
- 13×15칸 미로(홀수 칸 기둥, 상자 62%, 시작 자리 둘레는 빈칸). 방향 패드를 누르고 있는 동안 한 칸씩 움직이고, 💣로 발밑에 폭탄(2.2초 뒤 +자 폭발, 기둥에서 멈추고 첫 상자를 부숨, 옆 폭탄은 연쇄). 불길에 닿으면 탈락. 상자에서 아이템(🔥 불길+1, 💣 폭탄+1, 👟 빨라짐). 마지막 한 명 승리, 120초가 지나면 남은 사람 중 많이 잡은 사람.
- `scripts/bomb_rules.gd` (`BombRules`): `update`, `set_want`, `place_bomb`, `_explode`, `blast_cells`, `encode`/`decode`. 숫자는 맨 위 상수.
- `scripts/bomb_ai.gd` (`BombAI`): 위험 지도(폭탄 불길 자리) → 위험하면 안전한 칸으로 도망, 도망갈 길이 있을 때만 폭탄(연쇄로 일찍 터지는 것까지 계산), 곧 터질 칸은 지나가지 않음, 한 칸마다 다시 생각. 아이템 → 상자 옆 → 상대 쪽.
- `scripts/bomb_view.gd` (`BombView`), `scripts/bomb_game.gd`, `scenes/bomb.tscn`: 왼쪽 둥근 방향 패드(미끄러져도 방향 바뀜) + 오른쪽 💣 버튼. 두 손가락을 함께 쓰도록 버튼 노드가 아니라 `_input`에서 손가락 번호마다 처리(Godot 버튼은 첫 손가락만 받음).
- 연결: "hello" → "go"{seed} → 방장이 0.05초마다 `send_game_state`([encode..., 사건들]) → 손님 "want"{d}·"bomb" → "end". 시험: `test_bomb_rules.gd`, `test_bomb_ui.gd`, `test_bomb_net.gd`.

## 💥 포탄 언덕 (차례대로, 2~4명)
- 기획(조사·고른 까닭·규칙·연결)은 [docs/cannon_plan.md](docs/cannon_plan.md). 언덕 위 대포를 화면을 뒤로 당겼다 놓아 쏜다. 바람이 차례마다 바뀌고, 폭발하면 땅이 파이고 둘레에 피해. 체력 100, 마지막 한 명 승리(30차례 넘으면 체력 많은 사람).
- **캐릭터 6명**(`CHARACTERS`, 준비 화면에서 고름, `[cannon] char` 저장): 기본 포탄(무한)·특별 포탄(개수 제한)·특징이 모두 다르다.
  🐱 냥포병 🧶실뭉치 / 💥큰 폭탄×2 / 바람 절반 · 🐶 멍멍 저격수 🦴뼈다귀(빠름) / 🎯저격탄×3(바람 무시) / 조준선 2배 ·
  🐸 개굴 땅파기 💧물방울(한 번 튕김) / ⛏굴착탄×2 / 떨어져도 안 다침 · 🐥 삐약 폭죽 🍬사탕 세 알 / 🎇다섯 갈래×2 / 이동 100 ·
  🐻 곰 탱커 🪨바위(무거움) / 🍯꿀단지×2(맞은 대포 다음 차례 못 움직임) / 체력 130·피해 15%↓·느림 · 🐰 깡총 토끼 🥕당근 / 🌀순간 이동×2 / 이동 160.
- `scripts/cannon_rules.gd` (`CannonRules`): 땅 높이 배열(`heights`), 포탄 물리(`step`: 중력×무게, 바람×`wind_factor`, 튕김), `_explode`(땅 파기·거리 비례 피해×armor, 순간 이동, 꿀 `stuck`), `_settle`(떨어짐 피해(no_fall 제외)·탈락·다음 차례·새 바람), `weapon_slots`(기본·특별 2칸), `fuel`(꿀이면 0), `trace`(AI·조준선용, 바람·무게 배수), `snapshot`/`apply_snapshot`.
- `scripts/cannon_ai.gd` (`CannonAI`): 각도 16 × 힘 15가지를 `trace`로 쏴 보고 목표에 가장 가까운 값(포탄마다 속도·무게·바람 반영). 어려움은 약한 상대를 노리고 특별 포탄을 상황에 맞게 씀. AI 캐릭터는 무작위.
- `scripts/cannon_view.gd` (`CannonView`): 하늘·해·바람 따라 흐르는 구름, 언덕 다각형, 대포(동물·포신·체력 막대), 포탄 꼬리, 폭발·흙 조각, 피해 숫자, 조준선(처음 0.45초만 점으로).
- `scripts/cannon_game.gd`, `scenes/cannon.tscn`: 화면 어디서든 당기기 → 반대쪽으로 쏨(25px 미만이면 취소), 무기 버튼 3개, ◀ ▶ 누르고 있으면 이동. 시간 초과는 넘김.
- 연결: "hello" → 각자 캐릭터를 골라 "char"(손님→방장)·"chars"(방장→모두) → "go"{seed, chars} → 차례인 손님 "aim"{tc, w, a, p, x} → 방장 확인 후 "fire" → 모두 굴림 → 방장 "sync"{tc, snap}(손님은 자기 포탄 연출이 끝난 뒤 맞춤, 맞춘 차례에서만 조작). "again"은 "go"로.
- 시험: `test_cannon_rules.gd`, `test_cannon_ui.gd`, `test_cannon_net.gd`(창 두 개, 체력·지형 해시 비교).

## 🎨 땅따먹기 색칠 대전 (실시간, 2~4명, 60초)
- 각자 동물(🐱🐶🐸🐥)이 0.14초마다 한 칸씩 달리며 지나간 칸을 칠한다. 내 색으로 **빙 둘러싼 곳**(벽에 닿지 않고 다른 사람이 안에 없는 덩어리)은 한꺼번에 내 색. 아이템 💣(5×5 칠하기)·⚡(3초 두 배 속도)·❄️(다른 사람 1.5초 멈춤). 60초 뒤 가장 많이 칠한 사람 승리.
- `scripts/paint_rules.gd` (`PaintRules`): 판 16×20, `update(delta)`, `set_dir`, `_enclose`(덩어리 나누기), 아이템, `encode`/`decode`(방장 → 손님 판 모습). 숫자는 맨 위 상수.
- `scripts/paint_ai.gd` (`PaintAI`): 앞 몇 칸 보기 + (보통·어려움) 판 전체 길 찾기로 상대 칸·아이템 찾아가기(`_seek`, 정수 배열이라 빠름).
- `scripts/paint_view.gd` (`PaintView`): 칠한 칸 톡 번지기(이전 판과 비교), 채우기는 가까운 칸부터 물결, 동물 이어 움직이기·방향 화살표·내 동물 "나", 아이템 통통.
- `scripts/paint_game.gd`, `scenes/paint.tscn`: 판을 쓱 밀기(손을 떼지 않아도 바로 바뀜) 또는 화살표 4개(`button_down`). 위쪽 색 비율 막대·남은 시간·내 %. 3·2·1, 10초 알림, 마지막 5초 똑딱.
- 연결: 손님 "hello" → 방장 ▶ 시작 "go"{seed} → 방장이 움직일 때마다 `Net.send_game_state`([encode..., 사건들]) → 손님 "dir"{d} → 끝 "end"{winner}. 나간 사람은 멈춤(`remove_player`).
- 시험: `test_paint_rules.gd`(이동·벽·둘러싸기·아이템·AI 세기·주고받기), `test_paint_ui.gd`(밀기·화살표·60초·끝), `test_paint_net.gd`(창 두 개, 두 폰 판 해시 비교).

## 🗺️ 영토 작전 (1:1 동시 명령 전략)
- 기획(왜 이 게임인지, 땅 종류, 전투 계산, 안개, AI, 연결)은 [docs/land_plan.md](docs/land_plan.md). 두 사람이 30초 동안 **동시에 몰래** 작전을 짜고, 둘 다 완료하면 한꺼번에 공개·실행한다. 운 없이 계산만으로 싸운다.
- `scripts/land_rules.gd` (`LandRules`): 지도 19곳(점대칭, 땅 종류는 씨앗으로 섞음, 가운데 💎), 수입, 안개(`visible`), 명령 확인(`sanitize`), 동시 실행(`resolve`: 증원 → 출발 → 같은 길에서 마주치면 충돌 → 도착한 곳에서 싸움), 승패(수도 점령 / 12라운드 뒤 땅 수 → 병사 수). 전투: 힘 = 병사 × 배수(공격 100, 기습 150, 방어는 땅 배수, 철벽 ×2), 살아남음 = 병사 × (1등 힘 − 2등 힘) ÷ 1등 힘 올림. **정수만** 써서 두 폰 결과가 같다.
- `scripts/land_ai.gd` (`LandAI`): 안개를 지키는 AI(안 보이면 마지막에 본 수). 위협 재기 → 이웃 여러 땅에서 모아 치기(모자라면 증원) → 남은 증원으로 수비 → 카드. 쉬움·보통·어려움(`LEVELS`).
- `scripts/land_view.gd` (`LandView`): 지도·길·땅·내 명령 화살표 그리기, 내 수도가 아래(편 1이면 180°). 실행 연출 시간표 `T_*`(증원 → 행진 → 충돌 → 싸움·점령), `anim_beat`로 소리, `anim_finished`로 다음 라운드.
- `scripts/land_game.gd`, `scenes/land.tscn`: 내 땅 톡 = 증원, 끌기 = 이동(− / + / 🗑), 카드(🛡 철벽·⚔️ 기습은 땅 고르기, 🔭 정찰), ↺ 되돌리기, ✔ 완료(시간 끝나면 자동). 끝 화면에 라운드별 땅 수 그래프. AI 세기는 `[land] level`에 저장.
- 연결(`Net.send_land` / `land_msg`): 손님 "hello" → 방장 "go"{seed} → 라운드마다 손님 "orders", 방장 "done" → 방장이 둘 다 모이면 "reveal"{o0, o1} → 두 폰이 각자 `resolve`. "again"{seed}, "leave". 방에 딱 두 명일 때만.
- 시험: `test_land_rules.gd`(규칙·충돌·철벽·수도·AI 20판·어려움 vs 쉬움·두 폰 결과 같음), `test_land_ui.gd`(창 모드, 톡·끌기·카드·되돌리기·실행·끝), `test_land_net.gd`(`-- host` / `-- guest`, 라운드마다 상태 해시 비교).

## ⚔️ 왕국 대전 (1:1 실시간 카드 진지전)
- 기획(왜 이 게임인지, 카드 상성, 승패, UI/UX, AI, 연결 방식)은 [docs/kingdom_plan.md](docs/kingdom_plan.md).
- 판 18×28칸, 가운데 강·다리 2개, 편마다 작은 성 2 + 큰 성 1(처음엔 잠듦, 맞거나 작은 성이 부서지면 깨어남). 3분 + 동점이면 연장 1분, 남은 1분부터 마나 2배.
- `scripts/kingdom_cards.gd` (`KingdomCards`): 카드 13장 표, 판·성·마나·시간 설정, AI 단계(`AI_LEVELS`)와 AI 덱. 숫자는 여기서만 바꾼다. `for_side(자리, 편)`는 편 1 자리를 180° 뒤집는다.
- `scripts/kingdom_sim.gd` (`KingdomSim`): 규칙만(화면 없음). `setup(씨앗, 덱0, 덱1)`, `step()`(0.05초), `play(편, 손 칸, 자리)`. 목표 고르기(시야 → 성), 다리로만 건너기(`_waypoint`), 무게로 밀어내기(`_separate`), 화살·마법구 날리기, 마법(불덩이·화살비는 날아가서 떨어짐, 얼음은 바로). 사건은 `events`에 쌓인다(play, cast, spell, hit, boom, die, tower_down, end).
- `scripts/kingdom_ai.gd` (`KingdomAI`): 혼자 하기 상대. 막기(상성 표 `COUNTERS`) → 뭉친 적에 마법 → 탱커 뒤 지원 → 공격. AI 자리 계산은 "AI가 아래쪽"인 로컬 좌표로.
- `scripts/kingdom_view.gd` (`KingdomView`): 받은 모습(state)만 그린다. 두 모습 사이를 보간, 내 편이 항상 아래(편 1이면 180° 돌림). 편 색 발판(내 편 파랑·상대 빨강), 찌르기·번쩍·연기·고리·불덩이·화살비 연출.
- `scripts/kingdom_hand.gd` (`KingdomHand`): 카드 4장·다음 카드·마나 막대 그리기.
- `scripts/kingdom_game.gd`, `scenes/kingdom.tscn`: 준비 화면(덱 8장 고르기, AI 쉬움·보통·어려움, `[kingdom] deck/level` 저장) → 3·2·1 → 경기 → 끝 화면. 조작: 카드를 판으로 끌어 놓기(놓을 수 없는 곳은 붉게, 밖이면 가장 가까운 곳으로 붙음) 또는 카드 톡 → 판 톡. 감정 표현 😀, 🏳 그만하기(대결이면 확인).
- 연결: 방장(편 0)이 시뮬레이션을 돌리고 0.1초마다 `Net.send_kingdom_state`(PackedFloat32Array 묶음 + 사건)로 보낸다. 손님(편 1)은 `Net.send_kingdom("play", {slot, card, x, y})`만 보내고 방장이 마나·손 카드를 확인해 놓는다. 그 밖의 소식: ready, start, emote, end, again, leave. 방에 딱 두 명일 때만 시작(`start_match("kingdom")`).
- 시험: `C:/Claude_code_tests/block_battle/test_kingdom_sim.gd`(규칙·AI끼리 12판·다리 막힘·좌우 공평), `test_kingdom_ui.gd`(혼자 하기 화면·끌어 놓기·톡 놓기·끝 화면, 창 모드), `test_kingdom_net.gd`(`-- host` / `-- guest` 창 두 개). `run.ps1 <스크립트> <초> [-Window]`로 시간 제한을 두고 돌린다.

## 대전 규칙
- 한 번에 지운 줄 → 방해 줄: `Config.GARBAGE_FOR_LINES` (2줄→1, 3줄→2, 4줄→4). 받을 방해 줄이 있으면 먼저 상쇄하고, 줄을 못 지우고 굳으면 아래에서 올라온다.
- 아이템은 블록 칸에 붙어 나오고(`ITEM_CHANCE`, 종류별 `weight`), 그 줄을 지우면 얻는다(최대 3개).
  - 상대에게: 🧱 방해 줄 3개, ⚡ 빨라져라, 🌫 안개, 🦝 훔치기(상대 첫 아이템을 가져옴, 답장은 `gift` 공격), 💥 모두 공격(모든 상대에게 2줄)
  - 나에게: 🧹 아래 2줄 청소, 🛡 방패, 🧲 끌어내리기(모든 칸이 떨어져 구멍을 메우고 꽉 찬 줄은 지워져 공격도 됨), 🎁 막대 선물(다음 블록 3개가 막대)
  - 혼자 연습에서는 나에게 쓰는 아이템만 나온다.
- 공격 목표는 자동(살아 있는 상대 중 무작위). 상대 판을 누르면 그 상대로 고정, 다시 누르면 자동.
- 마지막까지 남은 사람이 승리. 방장은 "한 판 더"로 바로 다시 시작한다.

## 테스트 방법
Godot: `%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe`
- 스크립트 오류 확인: `--headless --path . --import`
- 규칙 테스트: `--headless --path . --script <테스트.gd>` (테스트 스크립트는 프로젝트 밖에 둔다)
- 대전 테스트: 같은 PC에서 창 두 개를 띄운다(`--script <테스트.gd> -- host`, `-- guest`). 방장이 방 찾기 포트를 열고, 손님이 127.0.0.1과 망 브로드캐스트로 찾는다.
- 화면 확인: `--path . --resolution 720x1280 --script <캡처.gd>`

## APK 만들기
- `--headless --path . --export-debug "Android" build/block_battle.apk` (`build/`는 git에서 무시)
- 패키지 이름 `com.parks.blockbattle`, 디버그 키 `%APPDATA%\Godot\keystores\debug.keystore`
- 권한: 인터넷, 네트워크 상태, 와이파이 상태, 멀티캐스트(방 찾기), 진동
