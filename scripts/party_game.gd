# 순발력 대결: 짧은 미니게임 여러 개를 이어서 하고, 판마다 순위 점수를 더해 최종 우승자를 정한다.
# 혼자 하기(연습)도 같은 화면을 쓰고, 게임마다 내 최고 기록을 저장한다.
#
# 진행 (방장 = "진행 담당"이 정한다. 혼자 할 때는 내가 진행 담당)
#   1) 진행 담당이 "round"(몇 번째 판) 소식을 보냄 → 모두 게임 이름·규칙을 보여 주고 3, 2, 1
#   2) 각자 미니게임을 하고 끝나면 "result"(내 기록)를 보냄
#   3) 진행 담당이 모두의 기록을 모으면(또는 시간이 지나면) 순위와 점수를 "round_end"로 보냄
#   4) 판을 다 하면 "final"(최종 점수)을 보냄
# 같은 판 번호면 모두 같은 난수 씨앗을 써서 숫자 배치·두더지 순서 등이 똑같다 (공평하게).
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const ARENA_RECT := Rect2(0, 220, 720, 1050)   # 미니게임을 하는 자리
const SETTINGS_PATH := "user://settings.cfg"
const MOLE := "🐹"
const BOMB := "💣"
const GOLD := "🌟"           # 두더지 잡기의 황금 두더지 (3점)
const FRUITS := ["🍎", "🍊", "🍌", "🍇", "🍓", "🍑"]   # 과일 받기
# 색 풍선 터뜨리기: 색 이름 → 색
const BALLOON_COLORS := {"빨간": Color("#e63946"), "주황": Color("#f4845f"), "파란": Color("#3a86ff"), "하늘": Color("#7cc6fe"), "노란": Color("#ffbe0b"), "초록": Color("#2a9d55"), "연두": Color("#8ac926")}
const BALLOON_TARGETS := ["빨간", "파란", "노란", "초록"]   # 터뜨릴 색은 이 중에서
# 터뜨릴 색마다 헷갈리게 섞는 비슷한 색
const BALLOON_LOOKALIKE := {"빨간": "주황", "파란": "하늘", "노란": "주황", "초록": "연두"}
# 글자 색 맞히기에 쓰는 색 이름과 색
const STROOP := {"빨강": Color("#e63946"), "파랑": Color("#3a86ff"), "노랑": Color("#ffbe0b"), "초록": Color("#2a9d55")}
# 같은 그림 찾기에 쓰는 그림 묶음 (비슷한 것끼리 섞여서 헷갈리게)
const FIND_SETS := [
	["🍎", "🍅", "🍒", "🍓", "🍑", "🌶", "🍉", "🥕"],
	["🐶", "🐱", "🐭", "🐹", "🐰", "🦊", "🐻", "🐼"],
	["⚽", "🏀", "🏈", "⚾", "🎾", "🏐", "🎱", "🥎"],
	["🚗", "🚕", "🚙", "🚌", "🚓", "🚑", "🚒", "🚚"],
]

var stage: Control
var arena: Control           # 미니게임 그림이 들어가는 곳 (판마다 비움)
var fx: Fx
var title_label: Label
var board_label: Label       # 위쪽 점수판
var big_label: Label         # 가운데 큰 글자 (3, 2, 1, 결과 등)
var overlay: Control = null

var practice := true
var my_id := 1
var players := {}            # 이 대결에 있는 사람들 {아이디: 이름}
var order: Array = []        # 판마다 할 미니게임 이름표
var rounds := Config.PARTY_ROUNDS   # 판 수 (방장 설정)
var help_on := false         # 🎁 꼴찌 도움을 쓰는지 (방장 설정, 대결에서만)
var helped: Array = []       # 이번 판에 도움을 받는 사람들 (진행 담당이 정해서 알려 줌)
var teams := {}              # 팀전일 때 아이디 → 0(🔴) 또는 1(🔵). 개인전이면 비어 있음
const TEAM_ICONS := ["🔴", "🔵"]
const TEAM_NAMES := ["🔴 빨강 팀", "🔵 파랑 팀"]
var totals := {}             # 아이디 → 총점
var round_i := -1            # 지금 몇 번째 판 (0부터)
var game_id := ""            # 지금 미니게임 이름표
var phase := ""              # "intro", "count", "play", "wait", "result", "final"
var phase_time := 0.0        # 이 단계에 들어와서 흐른 시간(초)
var rng := RandomNumberGenerator.new()   # 판마다 모두 같은 씨앗을 쓰는 난수

# 진행 담당만 쓰는 값
var _results := {}           # 아이디 → 기록 (이번 판)
var _round_clock := 0.0      # 이번 판을 시작하고 흐른 시간(초)
var _next_at := -1.0         # 이 시간이 되면 다음 판을 시작

# 미니게임마다 쓰는 값
var g := {}                  # 지금 미니게임의 상태 (게임마다 넣는 값이 다름)
var _sent := false           # 이번 판 기록을 이미 보냈는지


func _ready() -> void:
	my_id = Net.my_id()
	practice = Net.is_practice()
	players = Net.match_players.duplicate()
	for id in players:
		totals[id] = 0
	# 방장이 정한 설정 (없으면 기본값)
	var opt: Dictionary = Net.match_options
	rounds = int(opt.get("rounds", Config.PARTY_ROUNDS))
	help_on = bool(opt.get("help", true)) and not practice
	_setup_teams(bool(opt.get("team", false)))
	# 판 순서: 켜 둔 미니게임만, 모두 같은 씨앗으로 섞어서 같은 순서를 얻는다
	var r := RandomNumberGenerator.new()
	r.seed = Net.match_seed
	var off: Array = opt.get("off", [])
	var ids: Array = Config.PARTY_GAMES.keys().filter(func(k): return not off.has(k))
	if ids.size() < 3:
		ids = Config.PARTY_GAMES.keys()   # 너무 적게 켜져 있으면 모두 쓴다
	while order.size() < rounds:
		var pool := ids.duplicate()
		for k in range(pool.size() - 1, 0, -1):
			var j := r.randi_range(0, k)
			var t = pool[k]
			pool[k] = pool[j]
			pool[j] = t
		order.append_array(pool)
	order = order.slice(0, rounds)

	_build_ui()
	Net.party_msg.connect(_on_party_msg)
	Net.player_left.connect(_on_player_left)
	_refresh_board()
	big_label.text = "준비!"
	if _is_leader():
		_next_at = 0.8   # 잠깐 뒤 첫 판 시작 (모두 화면을 여는 시간)


# 안드로이드 뒤로 가기 = 🏠
func on_back() -> void:
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)


func _is_leader() -> bool:
	return practice or Net.is_host


# 팀 나누기: 4명 이상 짝수일 때만. 아이디 순서대로 번갈아 🔴(0)·🔵(1) 팀 (모두 같은 결과)
func _setup_teams(want: bool) -> void:
	teams = {}
	if not want or practice or players.size() < 4 or players.size() % 2 != 0:
		return
	var ids: Array = players.keys()
	ids.sort()
	for k in range(ids.size()):
		teams[ids[k]] = k % 2


func _team_on() -> bool:
	return not teams.is_empty()


# 팀 총점 [🔴, 🔵]
func _team_totals() -> Array:
	var sums := [0, 0]
	for id in teams:
		sums[teams[id]] += int(totals.get(id, 0))
	return sums


func _team_mark(id: int) -> String:
	if not _team_on() or not teams.has(id):
		return ""
	return TEAM_ICONS[teams[id]] + " "


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var theme_res := Theme.new()
	theme_res.default_font_size = 32
	theme = theme_res
	var bg := ColorRect.new()
	bg.color = Config.SCREEN_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)

	var home := Button.new()
	home.text = "🏠"
	home.position = Vector2(8, 6)
	home.custom_minimum_size = Vector2(100, 100)
	home.add_theme_font_size_override("font_size", 44)
	home.focus_mode = Control.FOCUS_NONE
	home.pressed.connect(func(): get_tree().change_scene_to_file(Net.LOBBY_SCENE))
	stage.add_child(home)
	title_label = _label("", 38, Vector2(120, 10), Vector2(590, 90))
	board_label = _label("", 26, Vector2(10, 116), Vector2(700, 96))
	board_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	board_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	arena = Control.new()
	arena.position = ARENA_RECT.position
	arena.size = ARENA_RECT.size
	arena.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(arena)

	big_label = _label("", 120, ARENA_RECT.position, ARENA_RECT.size)
	big_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	big_label.add_theme_color_override("font_outline_color", Color.BLACK)
	big_label.add_theme_constant_override("outline_size", 14)

	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _label(text: String, font_size: int, pos: Vector2, label_size: Vector2) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = label_size
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(l)
	return l


# 위쪽 점수판: 판 번호와 모두의 총점
func _refresh_board() -> void:
	var round_text := "%d / %d판" % [round_i + 1, order.size()] if round_i >= 0 else ""
	if game_id != "":
		var info: Dictionary = Config.PARTY_GAMES[game_id]
		title_label.text = "%s  %s %s" % [round_text, info["icon"], info["name"]]
	else:
		title_label.text = "⚡ 순발력 대결" if not practice else "⚡ 순발력 연습"
	if practice:
		board_label.text = "혼자 연습: 게임마다 내 최고 기록에 도전!"
		return
	var parts := []
	if _team_on():
		# 팀전: 팀 총점을 먼저, 그 아래 팀원 점수
		var sums := _team_totals()
		var head := "%s %d  :  %s %d" % [TEAM_NAMES[0], sums[0], TEAM_NAMES[1], sums[1]]
		for id in _sorted_ids():
			parts.append("%s%s %d" % [_team_mark(id), Net.name_of(id), totals.get(id, 0)])
		board_label.text = head + "\n" + "  ".join(parts)
		return
	for id in _sorted_ids():
		var gift := "🎁" if helped.has(id) and phase in ["intro", "count", "play", "wait"] else ""
		parts.append("%s%s %d" % [gift, Net.name_of(id), totals.get(id, 0)])
	board_label.text = "  ·  ".join(parts)


func _sorted_ids() -> Array:
	var ids: Array = totals.keys()
	ids.sort_custom(func(a, b): return totals[a] > totals[b])
	return ids


# 미니게임 자리를 비운다
func _clear_arena() -> void:
	for c in arena.get_children():
		c.queue_free()


# 미니게임용 큰 버튼 (누르는 순간 반응하도록 button_down 신호를 쓴다)
func _arena_button(text: String, rect: Rect2, color: Color, font_size: int, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color.lightened(0.2) if state == "pressed" else color
		if state == "disabled":
			s.bg_color = color.darkened(0.5)
		s.set_corner_radius_all(26)
		b.add_theme_stylebox_override(state, s)
	# button_down: 손가락이 닿는 순간 (pressed는 뗄 때라 늦다)
	b.button_down.connect(callback)
	arena.add_child(b)
	return b


func _arena_label(text: String, rect: Rect2, font_size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.position = rect.position
	l.size = rect.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(l)
	return l


# 무대 좌표 (연출용)
func _arena_pos(p: Vector2) -> Vector2:
	return ARENA_RECT.position + p


# ═══════════════ 진행 ═══════════════

func _on_party_msg(id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"round":
			_begin_round(int(data["i"]), data.get("help", []))
		"result":
			if _is_leader() and int(data["i"]) == round_i:
				_results[id] = float(data["v"])
				_try_close_round()
		"round_end":
			_show_round_end(data)
		"final":
			_show_final(data)


func _on_player_left(id: int) -> void:
	players.erase(id)
	totals.erase(id)
	_refresh_board()
	if _is_leader():
		_try_close_round()


# 진행 담당: 다음 판 시작을 알린다 (판을 다 했으면 최종 결과)
func _leader_next() -> void:
	_next_at = -1.0
	if round_i + 1 >= order.size():
		Net.send_party("final", {"totals": totals})
	else:
		Net.send_party("round", {"i": round_i + 1, "help": _pick_helped()})


# 🎁 꼴찌 도움을 받을 사람: 첫 판 뒤부터, 총점이 가장 낮은 사람(들). 모두 같으면 없음.
# 팀전이면 지고 있는 팀 전원.
func _pick_helped() -> Array:
	if not help_on or round_i < 0 or players.size() < 2:
		return []
	if _team_on():
		var sums := _team_totals()
		if sums[0] == sums[1]:
			return []
		var low_team := 0 if sums[0] < sums[1] else 1
		return teams.keys().filter(func(id): return teams[id] == low_team)
	var low := INF
	var high := -INF
	for id in players:
		low = minf(low, totals.get(id, 0))
		high = maxf(high, totals.get(id, 0))
	if low == high:
		return []
	return players.keys().filter(func(id): return float(totals.get(id, 0)) == low)


# 도움을 받은 기록: 시간 게임은 15% 짧게, 세는 게임은 20% 많게 (실패는 그대로)
func _helped_value(v: float) -> float:
	if v >= Config.PARTY_FAIL:
		return v
	if Config.PARTY_GAMES[game_id]["low"]:
		return v * (1.0 - Config.PARTY_HELP_TIME)
	return v * (1.0 + Config.PARTY_HELP_COUNT) if v > 0.0 else v


func _begin_round(i: int, help_ids: Array = []) -> void:
	if overlay != null:
		overlay.queue_free()
		overlay = null
	round_i = i
	helped = help_ids
	game_id = order[i]
	_results = {}
	_round_clock = 0.0
	_sent = false
	g = {}
	rng.seed = Net.match_seed + (i + 1) * 7919   # 모두 같은 씨앗 → 같은 배치
	_clear_arena()
	_refresh_board()
	var info: Dictionary = Config.PARTY_GAMES[game_id]
	big_label.add_theme_font_size_override("font_size", 52)
	big_label.text = "%s\n%s\n\n%s" % [info["icon"], info["name"], info["rule"]]
	if helped.has(my_id):
		big_label.text += "\n\n🎁 꼴찌 도움! 이번 판은 기록이 조금 좋아져요"
	_set_phase("intro")
	_refresh_board()
	Sfx.play("level")


func _set_phase(p: String) -> void:
	phase = p
	phase_time = 0.0


func _process(delta: float) -> void:
	phase_time += delta
	_round_clock += delta
	# 진행 담당: 다음 판 시작 시간
	if _is_leader() and _next_at >= 0.0:
		_next_at -= delta
		if _next_at <= 0.0:
			_leader_next()
	# 진행 담당: 기록을 너무 오래 기다리면 마감
	if _is_leader() and phase in ["play", "wait", "count"] and game_id != "":
		var allowed: float = Config.PARTY_INTRO_TIME + Config.PARTY_COUNTDOWN + Config.PARTY_GAMES[game_id]["limit"] + Config.PARTY_WAIT_EXTRA
		if _round_clock > allowed:
			_close_round()
	match phase:
		"intro":
			if phase_time >= Config.PARTY_INTRO_TIME:
				_set_phase("count")
		"count":
			var left := Config.PARTY_COUNTDOWN - phase_time
			big_label.add_theme_font_size_override("font_size", 160)
			var shown := str(ceili(left)) if left > 0.0 else ""
			if big_label.text != shown:
				big_label.text = shown
				if shown != "":
					Sfx.play("move", 1.0, -2.0)
			if left <= 0.0:
				big_label.text = ""
				_set_phase("play")
				_start_game()
		"play":
			_update_game(delta)
			if phase == "play" and phase_time >= float(Config.PARTY_GAMES[game_id]["limit"]):
				_time_up()


# 내 기록을 보낸다 (한 판에 한 번만)
func _finish(value: float) -> void:
	if _sent:
		return
	_sent = true
	_set_phase("wait")
	_clear_arena()
	big_label.add_theme_font_size_override("font_size", 56)
	var shown := _format(game_id, value)
	big_label.text = "%s\n\n다른 사람을 기다려요…" % shown if not practice else shown
	Net.send_party("result", {"i": round_i, "v": value})


# 진행 담당: 모두 기록을 보냈으면 판을 마감한다
func _try_close_round() -> void:
	if not _is_leader() or phase == "result" or phase == "final" or game_id == "":
		return
	for id in players:
		if not _results.has(id):
			return
	_close_round()


# 진행 담당: 순위를 정하고 점수를 더해 모두에게 알린다
func _close_round() -> void:
	if phase == "result" or phase == "final" or _next_at >= 0.0:
		return
	var low: bool = Config.PARTY_GAMES[game_id]["low"]
	var entries := []
	for id in players:
		var raw: float = _results.get(id, Config.PARTY_FAIL)
		# 🎁 도움을 받는 사람은 순위를 정할 때만 기록을 조금 좋게 친다 (보여 주는 기록은 그대로)
		var v := _helped_value(raw) if helped.has(id) else raw
		entries.append([id, v, raw])
	# 실패는 맨 뒤, 나머지는 기록 순서 (작을수록 좋은 게임 / 클수록 좋은 게임)
	entries.sort_custom(func(a, b):
		var fa: bool = a[1] >= Config.PARTY_FAIL
		var fb: bool = b[1] >= Config.PARTY_FAIL
		if fa != fb:
			return fb
		return a[1] < b[1] if low else a[1] > b[1])
	var ranks := []
	var place := 0
	for k in range(entries.size()):
		var id: int = entries[k][0]
		var v: float = entries[k][1]
		# 기록이 같으면 같은 등수
		if k > 0 and not is_equal_approx(v, entries[k - 1][1]):
			place = k
		elif k == 0:
			place = 0
		var pts: int = 0
		if v < Config.PARTY_FAIL and place < Config.PARTY_POINTS.size() and (low or v > 0.0):
			pts = Config.PARTY_POINTS[place]
		totals[id] = totals.get(id, 0) + pts
		ranks.append([id, entries[k][2], pts, place, helped.has(id)])
	_next_at = Config.PARTY_RESULT_TIME   # 순위를 보여 준 뒤 다음 판
	Net.send_party("round_end", {"i": round_i, "ranks": ranks, "totals": totals})


func _show_round_end(data: Dictionary) -> void:
	_set_phase("result")
	_clear_arena()
	totals = data["totals"]
	_refresh_board()
	big_label.text = ""
	var medals := ["🥇", "🥈", "🥉"]
	var lines := []
	var my_value := Config.PARTY_FAIL
	for r in data["ranks"]:
		var id: int = r[0]
		var v: float = r[1]
		var place: int = r[3]
		if id == my_id:
			my_value = v
		var medal: String = medals[place] if place < medals.size() and v < Config.PARTY_FAIL else "  "
		var gift := " 🎁" if r.size() > 4 and r[4] else ""
		lines.append("%s %s%s   %s%s   +%d" % [medal, _team_mark(id), Net.name_of(id), _format(game_id, v), gift, r[2]])
	var text := "\n".join(lines)
	if practice:
		text = _practice_record(my_value)
	elif _team_on():
		# 팀전: 팀 총점도 함께
		var sums := _team_totals()
		text += "\n\n%s %d  :  %s %d" % [TEAM_NAMES[0], sums[0], TEAM_NAMES[1], sums[1]]
	_arena_label(text, Rect2(20, 140, 680, 700), 40)
	# 내가 1등이면 축하
	var ranks: Array = data["ranks"]
	if ranks.size() > 0 and ranks[0][0] == my_id and ranks[0][1] < Config.PARTY_FAIL:
		Sfx.play("clear3")
		for k in range(3):
			fx.burst(Vector2(randf_range(150, 570), randf_range(400, 700)), Color.from_hsv(randf(), 0.7, 1.0), 14, 380.0)
	else:
		Sfx.play("item_get")


# 혼자 하기: 게임마다 최고 기록을 저장하고 보여 준다
func _practice_record(v: float) -> String:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var key := "best_" + game_id
	var low: bool = Config.PARTY_GAMES[game_id]["low"]
	var has_best := cfg.has_section_key("party", key)
	var best: float = cfg.get_value("party", key, 0.0)
	var text := "내 기록  %s" % _format(game_id, v)
	if v < Config.PARTY_FAIL and (not has_best or (v < best if low else v > best)):
		cfg.set_value("party", key, v)
		cfg.save(SETTINGS_PATH)
		text += "\n\n🌟 최고 기록!"
	elif has_best:
		text += "\n\n최고 기록  %s" % _format(game_id, best)
	return text


func _show_final(data: Dictionary) -> void:
	_set_phase("final")
	_clear_arena()
	big_label.text = ""
	totals = data["totals"]
	game_id = ""
	_refresh_board()
	var ids := _sorted_ids()
	var text := ""
	if practice:
		text = "🎉 연습 끝!\n총 %d판을 했어요" % order.size()
		Sfx.play("win")
	elif _team_on():
		# 팀전: 팀 총점이 높은 팀이 우승 (같으면 무승부)
		var sums := _team_totals()
		var i_won := false
		if sums[0] == sums[1]:
			text = "🤝 무승부!\n\n"
		else:
			var win_team := 0 if sums[0] > sums[1] else 1
			i_won = teams.get(my_id, -1) == win_team
			text = "🏆 %s 우승!\n\n" % TEAM_NAMES[win_team]
		text += "%s %d점  :  %s %d점\n\n" % [TEAM_NAMES[0], sums[0], TEAM_NAMES[1], sums[1]]
		for id in ids:
			text += "%s%s  %d점\n" % [_team_mark(id), Net.name_of(id), totals[id]]
		Sfx.play("win" if i_won else "lose")
		if i_won:
			for k in range(6):
				fx.burst(Vector2(randf_range(120, 600), randf_range(300, 800)), Color.from_hsv(randf(), 0.7, 1.0), 16, 420.0)
	else:
		var best: int = totals[ids[0]] if ids.size() > 0 else 0
		var winners := []
		for id in ids:
			if totals[id] == best:
				winners.append(Net.name_of(id))
		var i_won: bool = totals.get(my_id, -1) == best
		text = ("🏆 이겼어요!" if i_won and winners.size() == 1 else "🏆 %s 우승!" % ", ".join(winners)) + "\n\n"
		var medals := ["🥇", "🥈", "🥉"]
		for k in range(ids.size()):
			var medal: String = medals[k] if k < medals.size() else "  "
			text += "%s %s  %d점\n" % [medal, Net.name_of(ids[k]), totals[ids[k]]]
		Sfx.play("win" if i_won else "lose")
		if i_won:
			for k in range(6):
				fx.burst(Vector2(randf_range(120, 600), randf_range(300, 800)), Color.from_hsv(randf(), 0.7, 1.0), 16, 420.0)
	_show_overlay(text)


func _show_overlay(text: String) -> void:
	overlay = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 24)
	center.add_child(box)
	var title := Label.new()
	title.text = text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	box.add_child(title)
	if practice:
		box.add_child(_overlay_button("한 번 더", func(): Net.start_practice("party")))
	elif Net.is_host:
		box.add_child(_overlay_button("한 판 더", func(): Net.start_match("party")))
	else:
		var wait := Label.new()
		wait.text = "방장이 한 판 더 시작할 수 있어요"
		wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(wait)
	box.add_child(_overlay_button("처음으로" if practice else "방으로", func(): get_tree().change_scene_to_file(Net.LOBBY_SCENE)))


func _overlay_button(text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(560, 140)
	b.add_theme_font_size_override("font_size", 44)
	for state in ["normal", "hover", "pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#3d6a4f") if state != "pressed" else Color("#5a8f6e")
		s.set_corner_radius_all(28)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	return b


# 기록을 보기 좋게
func _format(id: String, v: float) -> String:
	if v >= Config.PARTY_FAIL:
		return "실패"
	match id:
		"mash": return "%d번" % int(v)
		"mole": return "%d점" % int(v)
		"five": return "±%.2f초" % v
		"slider": return "오차 %d" % int(round(v))
		"catch", "balloon": return "%d개" % int(v)
		"chicken": return "남은 심지 %d" % int(round(v))
		"stack": return "%d층" % int(v)
		"jump": return "%d번" % int(v)
		_: return "%.3f초" % v if v < 1.0 else "%.2f초" % v


# ═══════════════ 미니게임 ═══════════════

func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


func _start_game() -> void:
	g = {"start": _now(), "penalty": 0.0}
	match game_id:
		"green": _green_start()
		"mash": _mash_start()
		"order": _order_start()
		"find": _find_start()
		"stroop": _stroop_start()
		"five": _five_start()
		"mole": _mole_start()
		"count": _count_start()
		"memory": _memory_start()
		"slider": _slider_start()
		"catch": _catch_start()
		"balloon": _balloon_start()
		"chicken": _chicken_start()
		"arrow": _arrow_start()
		"bigger": _bigger_start()
		"shade": _shade_start()
		"stack": _stack_start()
		"jump": _jump_start()
		"target": _target_start()
		"calc": _calc_start()


func _update_game(delta: float) -> void:
	match game_id:
		"green": _green_update()
		"mash": _mash_update()
		"five": _five_update()
		"mole": _mole_update(delta)
		"count": _count_update()
		"memory": _memory_update()
		"slider": _slider_update()
		"catch": _catch_update(delta)
		"balloon": _balloon_update(delta)
		"chicken": _chicken_update()
		"stack": _stack_update(delta)
		"jump": _jump_update(delta)
		"target": _target_update(delta)


# 제한 시간이 다 됐을 때: 세는 게임은 센 만큼, 나머지는 실패
func _time_up() -> void:
	match game_id:
		"mash", "stack", "jump": _finish(float(g.get("count", 0)))
		"mole": _finish(float(maxi(g.get("hits", 0), 0)))
		"catch", "balloon": _finish(float(maxi(g.get("score", 0), 0)))
		_: _finish(Config.PARTY_FAIL)


func _elapsed() -> float:
	return _now() - float(g["start"]) + float(g["penalty"])


# 틀리게 눌렀을 때: 시간 벌칙과 흔들림
func _wrong(at: Vector2) -> void:
	g["penalty"] = float(g["penalty"]) + Config.PARTY_PENALTY
	fx.float_text("+%d초" % int(Config.PARTY_PENALTY), _arena_pos(at), Color("#ff8a8a"), 44, 0.7)
	Sfx.play("block", 0.7, -4.0)


# ─── 🟢 초록불 누르기 ───
func _green_start() -> void:
	g["go_at"] = rng.randf_range(1.6, 4.2)   # 모두 같은 때에 초록불
	g["green"] = false
	g["button"] = _arena_button("기다려…", Rect2(40, 60, 640, 900), Color("#c0392b"), 64, _green_tap)


func _green_update() -> void:
	if not g["green"] and phase_time >= float(g["go_at"]):
		g["green"] = true
		g["green_time"] = _now()
		var b: Button = g["button"]
		b.text = "지금!"
		for state in ["normal", "hover", "pressed"]:
			var s: StyleBoxFlat = b.get_theme_stylebox(state)
			s.bg_color = Color("#27ae60")
		Sfx.play("item_get")


func _green_tap() -> void:
	if phase != "play":
		return
	if not g["green"]:
		fx.float_text("너무 빨라요!", _arena_pos(Vector2(360, 400)), Color("#ff8a8a"), 60)
		Sfx.play("lose")
		_finish(Config.PARTY_FAIL)   # 부정 출발
		return
	_finish(_now() - float(g["green_time"]))


# ─── 👆 연타 대결 ───
func _mash_start() -> void:
	g["count"] = 0
	g["count_label"] = _arena_label("0", Rect2(0, 0, 720, 160), 110)
	g["bar"] = ColorRect.new()
	g["bar"].color = Color("#ffbe0b")
	g["bar"].position = Vector2(40, 170)
	g["bar"].size = Vector2(640, 18)
	g["bar"].mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(g["bar"])
	# 연타는 여러 손가락도 세도록 _input에서 직접 센다. 버튼은 그림만
	var b := _arena_button("👆\n눌러!", Rect2(110, 260, 500, 500), Color("#8e44ad"), 72, func(): pass)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g["pad"] = b


func _mash_update() -> void:
	var left := float(Config.PARTY_GAMES["mash"]["limit"]) - phase_time
	g["bar"].size.x = 640.0 * clampf(left / float(Config.PARTY_GAMES["mash"]["limit"]), 0.0, 1.0)


# _input: 모든 입력이 먼저 오는 곳. 연타는 손가락이 닿을 때마다 센다 (여러 손가락 가능)
func _input(event: InputEvent) -> void:
	if phase != "play":
		return
	if game_id == "catch":
		_catch_input(event)
		return
	if game_id != "mash":
		return
	if event is InputEventScreenTouch and event.pressed:
		var pad: Button = g["pad"]
		if pad.get_global_rect().grow(40).has_point(event.position):
			g["count"] = int(g["count"]) + 1
			g["count_label"].text = str(g["count"])
			if int(g["count"]) % 5 == 0:
				Sfx.play("move", 1.0 + int(g["count"]) * 0.01, -6.0)
			var tw := create_tween()
			pad.pivot_offset = pad.size / 2.0
			pad.scale = Vector2(0.93, 0.93)
			tw.tween_property(pad, "scale", Vector2.ONE, 0.08)


# ─── 🔢 숫자 차례로 ───
func _order_start() -> void:
	g["next"] = 1
	var nums := range(1, 13)
	for k in range(nums.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = nums[k]
		nums[k] = nums[j]
		nums[j] = t
	g["hint"] = _arena_label("1부터!", Rect2(0, 0, 720, 100), 48, Color("#ffd84a"))
	for i in range(12):
		var col := i % 3
		var row := i / 3
		var rect := Rect2(30 + col * 225, 120 + row * 215, 210, 200)
		var n: int = nums[i]
		var b := _arena_button(str(n), rect, Color("#34495e"), 80, func(): _order_tap(n, rect))
		g["b%d" % n] = b


func _order_tap(n: int, rect: Rect2) -> void:
	if phase != "play":
		return
	if n != int(g["next"]):
		_wrong(rect.get_center())
		return
	var b: Button = g["b%d" % n]
	b.disabled = true
	fx.burst(_arena_pos(rect.get_center()), Color("#2ecc71"), 6, 200.0)
	Sfx.play("move", 1.0 + n * 0.05, -4.0)
	g["next"] = n + 1
	g["hint"].text = "%d!" % (n + 1)
	if n == 12:
		_finish(_elapsed())


# ─── 🔍 같은 그림 찾기 ───
func _find_start() -> void:
	g["left"] = 3
	_find_new()


func _find_new() -> void:
	_clear_arena()
	var set_: Array = FIND_SETS[rng.randi_range(0, FIND_SETS.size() - 1)]
	var target: String = set_[rng.randi_range(0, set_.size() - 1)]
	var others := set_.filter(func(e): return e != target)
	var answer := rng.randi_range(0, 15)
	_arena_label("찾아요: " + target, Rect2(0, 0, 720, 140), 80)
	_arena_label("남은 수 %d" % g["left"], Rect2(0, 130, 720, 60), 32, Color("#ffd84a"))
	for i in range(16):
		var e: String = target if i == answer else others[rng.randi_range(0, others.size() - 1)]
		var rect := Rect2(28 + (i % 4) * 168, 210 + (i / 4) * 168, 158, 158)
		var ok := i == answer
		_arena_button(e, rect, Color("#2f3a56"), 84, func(): _find_tap(ok, rect))


func _find_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play":
		return
	if not ok:
		_wrong(rect.get_center())
		return
	fx.burst(_arena_pos(rect.get_center()), Color("#2ecc71"), 10, 260.0)
	Sfx.play("item_get")
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(_elapsed())
	else:
		_find_new()


# ─── 🎨 글자 색 맞히기 ───
func _stroop_start() -> void:
	g["left"] = 5
	_stroop_new()


func _stroop_new() -> void:
	_clear_arena()
	var names: Array = STROOP.keys()
	var word: String = names[rng.randi_range(0, names.size() - 1)]
	# 글자 색은 글자 뜻과 다르게 (헷갈리게)
	var ink_options := names.filter(func(n): return n != word)
	var ink: String = ink_options[rng.randi_range(0, ink_options.size() - 1)]
	_arena_label("글자의 색은?  (남은 %d)" % g["left"], Rect2(0, 0, 720, 80), 34, Color("#cccccc"))
	_arena_label(word, Rect2(0, 90, 720, 300), 170, STROOP[ink])
	for i in range(names.size()):
		var n: String = names[i]
		var rect := Rect2(40 + (i % 2) * 330, 450 + (i / 2) * 230, 310, 210)
		# 버튼 글자는 검은색 바탕에 흰 글씨 (색으로 힌트를 주지 않음)
		_arena_button(n, rect, Color("#2f3a56"), 64, func(): _stroop_tap(n == ink, rect))


func _stroop_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play":
		return
	if not ok:
		_wrong(rect.get_center())
		return
	Sfx.play("item_get")
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(_elapsed())
	else:
		_stroop_new()


# ─── ⏱ 딱 5초 멈추기 ───
func _five_start() -> void:
	g["clock"] = _arena_label("0.0", Rect2(0, 40, 720, 200), 130, Color("#ffd84a"))
	_arena_label("처음 2초만 보여요. 5.00초가 됐다 싶을 때 눌러요!", Rect2(20, 250, 680, 120), 34)
	_arena_button("멈춰!", Rect2(110, 420, 500, 480), Color("#d35400"), 90, _five_tap)


func _five_update() -> void:
	var t := _now() - float(g["start"])
	var l: Label = g["clock"]
	if t < 2.0:
		l.text = "%.1f" % t
	elif l.text != "?.??":
		l.text = "?.??"   # 2초 뒤에는 시계를 가린다


func _five_tap() -> void:
	if phase != "play":
		return
	var t := _now() - float(g["start"])
	fx.float_text("%.2f초" % t, _arena_pos(Vector2(360, 300)), Color.WHITE, 70, 1.2)
	_finish(absf(t - 5.0))


# ─── 🐹 두더지 잡기 (어려운 판) ───
# 16칸, 10초. 🐹 1점, 🌟 3점(드물고 금방 숨음), 💣 누르면 -3점.
# 갈수록 더 자주, 더 짧게 나오고, 가끔 두 마리가 함께 나온다.
func _mole_start() -> void:
	g["hits"] = 0
	g["score_label"] = _arena_label("0점", Rect2(0, 0, 720, 120), 70)
	g["holes"] = []
	for i in range(16):
		var rect := Rect2(28 + (i % 4) * 172, 140 + (i / 4) * 205, 162, 190)
		var idx := i
		var b := _arena_button("", rect, Color("#6d4c41"), 96, func(): _mole_tap(idx, rect))
		g["holes"].append({"button": b, "kind": "", "until": 0.0})
	# 언제 어디서 무엇이 튀어나올지 미리 정한다 (모두 같은 순서)
	var events := []
	var t := 0.25
	var limit: float = Config.PARTY_GAMES["mole"]["limit"]
	while t < limit - 0.3:
		var p := t / limit                      # 0(처음) → 1(끝)
		var stay := lerpf(0.8, 0.4, p)          # 갈수록 빨리 숨는다
		var count := 2 if rng.randf() < 0.3 else 1
		for k in range(count):
			var r := rng.randf()
			var kind := GOLD if r < 0.08 else (BOMB if r < 0.3 else MOLE)
			var s := stay * (0.6 if kind == GOLD else 1.0)   # 황금 두더지는 더 짧게
			events.append({"at": t, "hole": rng.randi_range(0, 15), "kind": kind, "stay": s})
		t += lerpf(0.4, 0.2, p) * rng.randf_range(0.8, 1.2)   # 갈수록 더 자주
	g["events"] = events


func _mole_update(_delta: float) -> void:
	var t := phase_time
	var holes: Array = g["holes"]
	var events: Array = g["events"]
	while not events.is_empty() and events[0]["at"] <= t:
		var e: Dictionary = events.pop_front()
		var h: Dictionary = holes[e["hole"]]
		if h["kind"] == "":
			h["kind"] = e["kind"]
			h["until"] = t + float(e["stay"])
			h["button"].text = e["kind"]
	for h in holes:
		if h["kind"] != "" and t >= float(h["until"]):
			h["kind"] = ""
			h["button"].text = ""


func _mole_tap(idx: int, rect: Rect2) -> void:
	if phase != "play":
		return
	var h: Dictionary = g["holes"][idx]
	var at := _arena_pos(rect.get_center())
	match h["kind"]:
		MOLE:
			g["hits"] = int(g["hits"]) + 1
			fx.burst(at, Color("#f4a261"), 10, 260.0)
			Sfx.play("drop", 1.4, -4.0)
		GOLD:
			g["hits"] = int(g["hits"]) + 3
			fx.burst(at, Color("#ffd84a"), 18, 340.0)
			fx.float_text("+3", at, Color("#ffd84a"), 60)
			Sfx.play("item_get")
		BOMB:
			g["hits"] = int(g["hits"]) - 3
			fx.float_text("-3", at, Color("#ff6b6b"), 60)
			Sfx.play("hit")
		_:
			return
	h["kind"] = ""
	h["button"].text = ""
	g["score_label"].text = "%d점" % maxi(int(g["hits"]), 0)


# ─── 🐟 몇 마리일까? ───
# 물고기를 잠깐(2초) 보여 주고 숨긴 뒤 4개 보기에서 수를 고른다. 2문제. 틀리면 실패.
# 기록 = 보기가 나온 뒤 고르기까지 걸린 시간의 합.
const COUNT_AREA := Rect2(40, 130, 640, 650)   # 물고기를 놓는 자리 (보기 버튼은 이 아래 640~에 나오지만 그땐 물고기가 숨음)
const COUNT_COLS := 6                          # 칸 수: 6×6 = 36칸에 9~19마리
const COUNT_ROWS := 6
const COUNT_JITTER := 12.0                     # 칸 안에서 흔드는 정도 (줄 맞춰 보이지 않게, 겹치지는 않게)
const COUNT_REVEAL_TIME := 1.8                 # 틀렸을 때 번호 붙은 물고기를 보여 주는 시간

func _count_start() -> void:
	g["left"] = 2
	g["think"] = 0.0
	_count_new()


func _count_new() -> void:
	_clear_arena()
	var n := rng.randi_range(9, 19)
	g["answer"] = n
	g["shown_at"] = phase_time
	g["asking"] = false
	_arena_label("몇 마리일까?  (남은 %d)" % g["left"], Rect2(0, 0, 720, 80), 36, Color("#cccccc"))
	# 물고기를 6×6 칸 중 n칸에 한 마리씩 놓고 칸 안에서만 살짝 흔든다.
	# (전에는 무작위 자리라 아주 드물게 두 마리가 겹쳐 한 마리처럼 보일 수 있었다)
	# 물고기는 모두 같은 🐟 한 종류로 한다. 두 종류가 섞이면 "🐟만 세는 건가?" 헷갈린다.
	var cells := []
	for i in range(COUNT_COLS * COUNT_ROWS):
		cells.append(i)
	for k in range(cells.size() - 1, 0, -1):   # 칸 순서 섞기 (같은 씨앗이라 모든 폰이 같음)
		var j := rng.randi_range(0, k)
		var tmp = cells[k]
		cells[k] = cells[j]
		cells[j] = tmp
	var placed := []
	for i in range(n):
		var cell: int = cells[i]
		var center := COUNT_AREA.position + Vector2((cell % COUNT_COLS + 0.5) * COUNT_AREA.size.x / COUNT_COLS,
				(cell / COUNT_COLS + 0.5) * COUNT_AREA.size.y / COUNT_ROWS)
		var pos := center + Vector2(rng.randf_range(-COUNT_JITTER, COUNT_JITTER), rng.randf_range(-COUNT_JITTER, COUNT_JITTER))
		placed.append(pos)
		var fish := _arena_label("🐟", Rect2(pos - Vector2(50, 50), Vector2(100, 100)), 64)
		fish.name = "fish_%d" % i
	g["fish_pos"] = placed   # 틀렸을 때 다시 보여 주려고 자리를 기억해 둔다
	g["fish_count"] = n


func _count_update() -> void:
	if g.get("reveal_at", -1.0) >= 0.0:
		# 틀렸을 때: 번호 붙은 물고기를 잠깐 보여 준 뒤 실패로 마감
		if phase_time - float(g["reveal_at"]) >= COUNT_REVEAL_TIME:
			g["reveal_at"] = -1.0
			_finish(Config.PARTY_FAIL)
		return
	# 2초가 지나면 물고기를 숨기고 보기를 보여 준다
	if not g["asking"] and phase_time - float(g["shown_at"]) >= 2.0:
		g["asking"] = true
		g["ask_at"] = _now()
		for c in arena.get_children():
			if c.name.begins_with("fish_"):
				c.queue_free()
		_arena_label("?", Rect2(0, 200, 720, 400), 200, Color("#555a6e"))
		var n: int = g["answer"]
		# 정답 근처의 헷갈리는 보기 3개
		var opts := [n]
		var near := [n - 2, n - 1, n + 1, n + 2, n + 3]
		while opts.size() < 4:
			var o: int = near[rng.randi_range(0, near.size() - 1)]
			if not opts.has(o):
				opts.append(o)
		for k in range(opts.size() - 1, 0, -1):
			var j := rng.randi_range(0, k)
			var tmp = opts[k]
			opts[k] = opts[j]
			opts[j] = tmp
		for i in range(4):
			var v: int = opts[i]
			var rect := Rect2(40 + (i % 2) * 330, 640 + (i / 2) * 200, 310, 180)
			_arena_button(str(v), rect, Color("#2f3a56"), 80, func(): _count_tap(v == n, rect))


func _count_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play" or not g["asking"]:
		return
	if not ok:
		# 정답을 말로만 알려 주면 확인할 수 없으니, 물고기를 다시 꺼내 번호를 붙여 보여 준다
		g["asking"] = false
		_clear_arena()
		var placed: Array = g["fish_pos"]
		for i in range(placed.size()):
			var pos: Vector2 = placed[i]
			_arena_label("🐟", Rect2(pos - Vector2(50, 50), Vector2(100, 100)), 64)
			_arena_label(str(i + 1), Rect2(pos + Vector2(-30, 18), Vector2(60, 40)), 28, Color("#ffd84d"))
		_arena_label("%d마리였어요" % g["answer"], Rect2(0, 0, 720, 80), 48, Color("#ff8a8a"))
		Sfx.play("lose")
		g["reveal_at"] = phase_time   # COUNT_REVEAL_TIME 뒤 실패로 마감 (_count_update)
		return
	g["think"] = float(g["think"]) + _now() - float(g["ask_at"])
	Sfx.play("item_get")
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(float(g["think"]))
	else:
		_count_new()


# ─── 🧠 반짝 순서 기억 ───
# 9칸 중 5칸이 차례로 반짝인 뒤, 같은 순서로 누른다. 틀리면 실패. 기록 = 따라 누르는 데 걸린 시간.
const MEMORY_LEN := 5
const MEMORY_FLASH := 0.5   # 한 칸이 반짝이는 간격(초)

func _memory_start() -> void:
	var seq := []
	while seq.size() < MEMORY_LEN:
		var k := rng.randi_range(0, 8)
		if seq.is_empty() or seq[seq.size() - 1] != k:   # 같은 칸이 바로 이어지지 않게
			seq.append(k)
	g["seq"] = seq
	g["pos"] = 0
	g["shown"] = -1
	g["ready"] = false
	g["hint"] = _arena_label("잘 보세요!", Rect2(0, 0, 720, 100), 48, Color("#ffd84a"))
	g["tiles"] = []
	for i in range(9):
		var rect := Rect2(60 + (i % 3) * 205, 150 + (i / 3) * 205, 190, 190)
		var idx := i
		g["tiles"].append(_arena_button("", rect, Color("#34495e"), 60, func(): _memory_tap(idx, rect)))


func _memory_set_lit(idx: int, lit: bool) -> void:
	var b: Button = g["tiles"][idx]
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s: StyleBoxFlat = b.get_theme_stylebox(state)
		s.bg_color = Color("#ffd84a") if lit else Color("#34495e")


func _memory_update() -> void:
	if g["ready"]:
		return
	var seq: Array = g["seq"]
	var step := int(phase_time / MEMORY_FLASH)   # 지금 몇 번째 칸을 보여 줄 차례인지
	var in_step := fmod(phase_time, MEMORY_FLASH)
	if step != int(g["shown"]):
		if int(g["shown"]) >= 0 and int(g["shown"]) < seq.size():
			_memory_set_lit(seq[int(g["shown"])], false)
		g["shown"] = step
		if step < seq.size():
			_memory_set_lit(seq[step], true)
			Sfx.play("move", 1.0 + step * 0.12, -4.0)
	elif step < seq.size() and in_step > MEMORY_FLASH * 0.75:
		_memory_set_lit(seq[step], false)   # 다음 칸과 구별되게 잠깐 끈다
	if step >= seq.size():
		g["ready"] = true
		g["ready_at"] = _now()
		g["hint"].text = "이제 같은 순서로!"


func _memory_tap(idx: int, rect: Rect2) -> void:
	if phase != "play" or not g["ready"]:
		return
	var seq: Array = g["seq"]
	if seq[int(g["pos"])] != idx:
		fx.float_text("앗!", _arena_pos(rect.get_center()), Color("#ff8a8a"), 60)
		Sfx.play("lose")
		_finish(Config.PARTY_FAIL)
		return
	fx.burst(_arena_pos(rect.get_center()), Color("#2ecc71"), 8, 220.0)
	Sfx.play("move", 1.0 + int(g["pos"]) * 0.12, -2.0)
	g["pos"] = int(g["pos"]) + 1
	if int(g["pos"]) >= seq.size():
		_finish(_now() - float(g["ready_at"]))


# ─── 🎯 가운데 멈추기 ───
# 좌우로 오가는 막대를 가운데 선에서 멈춘다. 3번, 갈수록 빨라짐. 기록 = 가운데에서 벗어난 거리(px)의 평균.
const SLIDER_WIDTH := 600.0

func _slider_start() -> void:
	g["try"] = 0
	g["errors"] = []
	g["speeds"] = [rng.randf_range(520, 620), rng.randf_range(720, 820), rng.randf_range(920, 1040)]
	g["phase0"] = rng.randf_range(0.0, 1.0)
	g["pause"] = 0.0
	g["hint"] = _arena_label("가운데에서 멈춰요! (1/3)", Rect2(0, 0, 720, 100), 42, Color("#ffd84a"))
	var track := ColorRect.new()
	track.color = Color("#2f3a56")
	track.position = Vector2(60, 220)
	track.size = Vector2(SLIDER_WIDTH, 90)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(track)
	var center := ColorRect.new()
	center.color = Color("#2ecc71")
	center.position = Vector2(60 + SLIDER_WIDTH / 2 - 4, 200)
	center.size = Vector2(8, 130)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(center)
	var cursor := ColorRect.new()
	cursor.color = Color("#ffd84a")
	cursor.size = Vector2(16, 150)
	cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(cursor)
	g["cursor"] = cursor
	g["result"] = _arena_label("", Rect2(0, 360, 720, 120), 48)
	g["clock"] = 0.0
	_arena_button("멈춰!", Rect2(110, 520, 500, 420), Color("#d35400"), 90, _slider_tap)


# 막대 위치 (0 ~ SLIDER_WIDTH). 끝에서 튕겨 오가는 움직임
func _slider_x() -> float:
	var speed: float = g["speeds"][mini(int(g["try"]), 2)]
	var d := float(g["clock"]) * speed + float(g["phase0"]) * SLIDER_WIDTH
	var period := SLIDER_WIDTH * 2.0
	var m := fmod(d, period)
	return m if m < SLIDER_WIDTH else period - m


func _slider_update() -> void:
	var dt := get_process_delta_time()
	if float(g["pause"]) > 0.0:
		g["pause"] = float(g["pause"]) - dt   # 멈춘 자리를 잠깐 보여 준다
		return
	g["clock"] = float(g["clock"]) + dt
	var c: ColorRect = g["cursor"]
	c.position = Vector2(60 + _slider_x() - 8, 190)


func _slider_tap() -> void:
	if phase != "play" or float(g["pause"]) > 0.0:
		return
	var err := absf(_slider_x() - SLIDER_WIDTH / 2.0)
	g["errors"].append(err)
	var word := "완벽!" if err < 8 else ("좋아요" if err < 30 else "아깝다")
	g["result"].text = "%s  오차 %d" % [word, int(err)]
	Sfx.play("item_get" if err < 30 else "block")
	if err < 8:
		fx.burst(_arena_pos(Vector2(360, 260)), Color("#2ecc71"), 16, 320.0)
	g["try"] = int(g["try"]) + 1
	if int(g["try"]) >= 3:
		var total := 0.0
		for e in g["errors"]:
			total += e
		_finish(total / 3.0)
		return
	g["pause"] = 0.7
	g["clock"] = 0.0
	g["phase0"] = rng.randf_range(0.0, 1.0)
	g["hint"].text = "가운데에서 멈춰요! (%d/3)" % (int(g["try"]) + 1)


# ─── 🧺 과일 받기 ───
# 손가락으로 바구니를 좌우로 움직여 떨어지는 과일을 받는다. 💣는 피한다(-2). 기록 = 받은 수.
const CATCH_BASKET_Y := 900.0
const CATCH_BASKET_W := 150.0

func _catch_start() -> void:
	g["score"] = 0
	g["basket_x"] = 360.0
	g["score_label"] = _arena_label("0개", Rect2(0, 0, 720, 100), 60)
	_arena_label("손가락으로 바구니를 움직여요", Rect2(0, 990, 720, 50), 26, Color("#999999"))
	var basket := _arena_label("🧺", Rect2(Vector2(360 - 80, CATCH_BASKET_Y - 70), Vector2(160, 140)), 110)
	g["basket"] = basket
	# 떨어질 것들의 순서를 미리 정한다 (모두 같은 순서)
	var drops := []
	var t := 0.2
	var limit: float = Config.PARTY_GAMES["catch"]["limit"]
	while t < limit - 1.0:
		var p := t / limit
		drops.append({"at": t, "x": rng.randf_range(70, 650), "speed": lerpf(420, 760, p) * rng.randf_range(0.9, 1.15),
				"kind": BOMB if rng.randf() < 0.25 else FRUITS[rng.randi_range(0, FRUITS.size() - 1)]})
		t += lerpf(0.55, 0.3, p) * rng.randf_range(0.8, 1.2)
	g["drops"] = drops
	g["falling"] = []


func _catch_input(event: InputEvent) -> void:
	var pos := Vector2(-1, -1)
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventScreenDrag:
		pos = event.position
	if pos.x < 0:
		return
	# 손가락이 있는 가로 위치로 바구니를 옮긴다
	var local_x: float = pos.x - stage.position.x - ARENA_RECT.position.x
	g["basket_x"] = clampf(local_x, CATCH_BASKET_W / 2.0, 720 - CATCH_BASKET_W / 2.0)


func _catch_update(delta: float) -> void:
	var basket: Label = g["basket"]
	basket.position.x = float(g["basket_x"]) - 80
	var drops: Array = g["drops"]
	while not drops.is_empty() and drops[0]["at"] <= phase_time:
		var d: Dictionary = drops.pop_front()
		var l := _arena_label(d["kind"], Rect2(Vector2(d["x"] - 45, 40), Vector2(90, 90)), 64)
		g["falling"].append({"label": l, "x": d["x"], "y": 85.0, "speed": d["speed"], "kind": d["kind"]})
	var keep := []
	for f in g["falling"]:
		f["y"] = float(f["y"]) + float(f["speed"]) * delta
		var l: Label = f["label"]
		l.position.y = float(f["y"]) - 45
		# 바구니 높이에 닿았을 때 바구니 안이면 받은 것
		if float(f["y"]) >= CATCH_BASKET_Y - 40 and float(f["y"]) <= CATCH_BASKET_Y + 20 and absf(float(f["x"]) - float(g["basket_x"])) < CATCH_BASKET_W / 2.0 + 20:
			var at := _arena_pos(Vector2(f["x"], CATCH_BASKET_Y - 40))
			if f["kind"] == BOMB:
				g["score"] = int(g["score"]) - 2
				fx.float_text("-2", at, Color("#ff6b6b"), 56)
				Sfx.play("hit")
			else:
				g["score"] = int(g["score"]) + 1
				fx.burst(at, Color("#ffd84a"), 8, 200.0)
				Sfx.play("move", 1.3, -4.0)
			g["score_label"].text = "%d개" % maxi(int(g["score"]), 0)
			l.queue_free()
		elif float(f["y"]) > 1060:
			l.queue_free()   # 놓쳤다
		else:
			keep.append(f)
	g["falling"] = keep


# ─── 🎈 색 풍선 터뜨리기 (어려운 판) ───
# 아래에서 올라오는 풍선 중 정해진 색만 터뜨린다. 다른 색을 누르면 -2.
# 어렵게 하는 것: 비슷한 색(빨강·주황, 파랑·하늘)이 섞여 나오고, 갈수록 빠르고 많아지며,
# 중간(5초)에 터뜨릴 색이 바뀐다. 기록 = 점수.
const BALLOON_SWITCH_AT := 5.0      # 이 시간(초)에 터뜨릴 색이 바뀐다
const BALLOON_WRONG := 2            # 다른 색을 누르면 빼는 점수

func _balloon_start() -> void:
	var targets: Array = BALLOON_TARGETS
	var first: String = targets[rng.randi_range(0, targets.size() - 1)]
	var second := first
	while second == first:
		second = targets[rng.randi_range(0, targets.size() - 1)]
	g["targets"] = [first, second]
	g["target"] = first
	g["score"] = 0
	g["title"] = _arena_label("", Rect2(0, 0, 720, 100), 60)
	g["title"].add_theme_color_override("font_outline_color", Color.WHITE)
	g["title"].add_theme_constant_override("outline_size", 6)
	_balloon_set_title()
	g["score_label"] = _arena_label("0개", Rect2(0, 90, 720, 70), 40)
	# 언제, 어디서, 무슨 색이 올라올지 미리 정한다 (모두 같은 순서)
	var names: Array = BALLOON_COLORS.keys()
	var spawns := []
	var t := 0.1
	var limit: float = Config.PARTY_GAMES["balloon"]["limit"]
	while t < limit - 0.6:
		var p := t / limit
		var now_target: String = first if t < BALLOON_SWITCH_AT else second
		var color_name: String
		var r := rng.randf()
		if r < 0.28:
			color_name = now_target                       # 맞는 색
		elif r < 0.55:
			color_name = BALLOON_LOOKALIKE[now_target]    # 헷갈리는 비슷한 색
		else:
			color_name = names[rng.randi_range(0, names.size() - 1)]
		spawns.append({"at": t, "x": rng.randf_range(80, 640), "speed": lerpf(340, 640, p) * rng.randf_range(0.85, 1.25),
				"color": color_name, "sway": rng.randf_range(10, 30)})
		t += lerpf(0.3, 0.15, p) * rng.randf_range(0.8, 1.2)   # 갈수록 더 자주
	g["spawns"] = spawns
	g["flying"] = []
	g["switched"] = false


func _balloon_set_title() -> void:
	var target: String = g["target"]
	var title: Label = g["title"]
	title.text = "%s 풍선만!" % target
	title.add_theme_color_override("font_color", BALLOON_COLORS[target])


func _balloon_update(delta: float) -> void:
	# 중간에 터뜨릴 색이 바뀐다
	if not g["switched"] and phase_time >= BALLOON_SWITCH_AT:
		g["switched"] = true
		g["target"] = g["targets"][1]
		_balloon_set_title()
		fx.flash(Rect2(ARENA_RECT.position, Vector2(720, 120)), Color(1, 1, 1, 0.5), 0.4)
		fx.float_text("색이 바뀌었어요!", _arena_pos(Vector2(360, 260)), Color.WHITE, 56, 1.2)
		Sfx.play("level")
	var spawns: Array = g["spawns"]
	while not spawns.is_empty() and spawns[0]["at"] <= phase_time:
		var s: Dictionary = spawns.pop_front()
		var color: Color = BALLOON_COLORS[s["color"]]
		var info := {"x": s["x"], "y": 1080.0, "speed": s["speed"], "sway": s["sway"], "color": s["color"], "alive": true}
		var b := _arena_button("", Rect2(Vector2(s["x"] - 55, 1080 - 65), Vector2(110, 130)), color, 40, func(): _balloon_tap(info))
		# 풍선 모양: 아주 둥근 모서리
		for state in ["normal", "hover", "pressed", "disabled"]:
			var st: StyleBoxFlat = b.get_theme_stylebox(state)
			st.corner_radius_top_left = 55
			st.corner_radius_top_right = 55
			st.corner_radius_bottom_left = 48
			st.corner_radius_bottom_right = 48
		info["button"] = b
		g["flying"].append(info)
	var keep := []
	for f in g["flying"]:
		if not f["alive"]:
			continue
		f["y"] = float(f["y"]) - float(f["speed"]) * delta
		var b: Button = f["button"]
		b.position = Vector2(float(f["x"]) - 55 + sin(float(f["y"]) * 0.025) * float(f["sway"]), float(f["y"]) - 65)
		if float(f["y"]) < 170:
			b.queue_free()   # 위로 날아가 버렸다
		else:
			keep.append(f)
	g["flying"] = keep


func _balloon_tap(info: Dictionary) -> void:
	if phase != "play" or not info["alive"]:
		return
	info["alive"] = false
	var b: Button = info["button"]
	var at := _arena_pos(Vector2(info["x"], float(info["y"])))
	if info["color"] == g["target"]:
		g["score"] = int(g["score"]) + 1
		fx.burst(at, BALLOON_COLORS[info["color"]], 14, 300.0)
		Sfx.play("drop", 1.6, -4.0)
	else:
		g["score"] = int(g["score"]) - BALLOON_WRONG
		fx.float_text("-%d" % BALLOON_WRONG, at, Color("#ff6b6b"), 52)
		Sfx.play("block", 0.7, -4.0)
	g["score_label"].text = "%d개" % maxi(int(g["score"]), 0)
	b.queue_free()


# ─── 💣 심지 폭탄 ───
# 불붙은 심지가 폭탄 쪽으로 타들어 간다. 불꽃이 폭탄에 닿기 "직전"에 누르면 이긴다.
# 남은 심지가 짧을수록 좋은 기록, 닿아 버리면 펑(실패).
# 불꽃 속도가 중간중간 바뀌어서(빨라졌다 느려졌다) 끝까지 긴장된다. 모두 같은 속도 (같은 난수 씨앗).
const FUSE_START := Vector2(60, 200)     # 심지 시작 (게임 자리 좌표)
const FUSE_LEN := 1.0                    # 심지 길이를 1로 보고 0까지 줄어든다

func _chicken_start() -> void:
	# 심지가 타는 속도 구간: [언제부터(초), 1초에 타는 양]. 평균 4~7초쯤 걸리게
	var pieces := []
	var t := 0.0
	while t < 12.0:
		pieces.append([t, rng.randf_range(0.08, 0.32)])
		t += rng.randf_range(0.6, 1.4)
	g["pieces"] = pieces
	g["left"] = FUSE_LEN        # 남은 심지 (1 → 0)
	g["done"] = false
	g["pause"] = 0.0
	_arena_label("불꽃이 폭탄에 닿기 직전에 눌러요!\n남은 심지가 짧을수록 이겨요", Rect2(20, 0, 680, 140), 34, Color("#ffd84a"))
	# 심지 길: 왼쪽 위에서 구불구불 내려와 폭탄에 닿는다
	var path := PackedVector2Array()
	for i in range(41):
		var k := i / 40.0
		path.append(Vector2(lerpf(80, 560, k), 230 + sin(k * TAU * 1.5) * 70 + k * 240))
	g["path"] = path
	var line := Line2D.new()      # 심지 (회색 선)
	line.points = path
	line.width = 14
	line.default_color = Color("#c9b79c")
	arena.add_child(line)
	g["line"] = line
	g["bomb"] = _arena_label(BOMB, Rect2(500, 400, 240, 240), 190)
	g["spark"] = _arena_label("🔥", Rect2(0, 0, 90, 90), 60)
	g["left_label"] = _arena_label("", Rect2(0, 680, 720, 70), 44)
	_arena_button("지금 멈춰!", Rect2(110, 770, 500, 210), Color("#2a9d55"), 72, _chicken_tap)
	_chicken_draw()


# 지금 시각에 1초에 타는 양
func _chicken_speed(t: float) -> float:
	var speed: float = 0.15
	for p in g["pieces"]:
		if float(p[0]) <= t:
			speed = float(p[1])
	return speed


# 남은 심지만큼 선을 그리고 불꽃을 끝에 놓는다
func _chicken_draw() -> void:
	var path: PackedVector2Array = g["path"]
	var burned := 1.0 - float(g["left"])          # 탄 비율
	var start := int(burned * (path.size() - 1))
	var rest := PackedVector2Array()
	for i in range(start, path.size()):
		rest.append(path[i])
	var line: Line2D = g["line"]
	line.points = rest
	var spark: Label = g["spark"]
	var tip: Vector2 = path[mini(start, path.size() - 1)]
	spark.position = tip - Vector2(45, 55)
	g["left_label"].text = "남은 심지 %d" % int(round(float(g["left"]) * 100))


func _chicken_update() -> void:
	if g.get("boom_at", -1.0) >= 0.0:
		# 터진 모습을 잠깐 보여 준 뒤 실패로 마감
		if phase_time - float(g["boom_at"]) >= 1.0:
			g["boom_at"] = -1.0
			_finish(Config.PARTY_FAIL)
		return
	if g["done"]:
		return
	var dt := get_process_delta_time()
	g["left"] = maxf(float(g["left"]) - _chicken_speed(phase_time) * dt, 0.0)
	# 불꽃이 깜빡깜빡
	g["spark"].scale = Vector2.ONE * (1.0 + 0.15 * sin(phase_time * 30.0))
	_chicken_draw()
	# 폭탄이 불꽃이 가까워질수록 떨린다
	var shake := (1.0 - float(g["left"])) * 8.0
	g["bomb"].position = Vector2(500 + randf_range(-shake, shake), 400 + randf_range(-shake, shake))
	if float(g["left"]) <= 0.0:
		g["done"] = true
		g["bomb"].text = "💥"
		g["spark"].text = ""
		fx.burst(_arena_pos(Vector2(620, 520)), Color("#ff8a3d"), 40, 520.0)
		fx.float_text("펑!", _arena_pos(Vector2(360, 600)), Color("#ff8a3d"), 90)
		Sfx.play("hit")
		_vibrate_soft(200)
		g["boom_at"] = phase_time   # 1초 뒤 실패로 마감 (위에서)


func _chicken_tap() -> void:
	if phase != "play" or g["done"]:
		return
	g["done"] = true
	var left := float(g["left"]) * 100.0
	var word := "아슬아슬!" if left < 5 else ("좋아요" if left < 20 else "너무 일찍!")
	fx.float_text("%s  남은 심지 %d" % [word, int(round(left))], _arena_pos(Vector2(360, 620)), Color("#7dffb0"), 48, 1.2)
	Sfx.play("item_get")
	_finish(left)


func _vibrate_soft(ms: int) -> void:
	if Config.VIBRATION and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


# ═══════════════ 새 미니게임 (폰만으로, 말 안 해도 되는 것들) ═══════════════

# ─── 🧭 화살표 따라 ───
# 파란 화살표는 같은 쪽, 빨간 화살표는 반대쪽을 누른다. 10개. 틀리면 +1초.
const ARROW_DIRS := {"▲": Vector2(0, -1), "▶": Vector2(1, 0), "▼": Vector2(0, 1), "◀": Vector2(-1, 0)}
const ARROW_OPPOSITE := {"▲": "▼", "▼": "▲", "◀": "▶", "▶": "◀"}


func _arrow_start() -> void:
	g["left"] = 10
	_arrow_new()


func _arrow_new() -> void:
	_clear_arena()
	var keys: Array = ARROW_DIRS.keys()
	var shown: String = keys[rng.randi_range(0, 3)]
	var red := rng.randf() < 0.4
	g["answer"] = ARROW_OPPOSITE[shown] if red else shown
	_arena_label("파랑 = 같은 쪽, 빨강 = 반대쪽!  (남은 %d)" % g["left"], Rect2(0, 0, 720, 70), 32, Color("#cccccc"))
	_arena_label(shown, Rect2(0, 80, 720, 300), 220, Color("#ff5a6e") if red else Color("#4da3ff"))
	# 십자 모양 버튼 4개
	var center := Vector2(360, 700)
	for k in keys:
		var key: String = k
		var at: Vector2 = center + ARROW_DIRS[key] * 190.0
		var rect := Rect2(at - Vector2(85, 85), Vector2(170, 170))
		_arena_button(key, rect, Color("#2f3a56"), 70, func(): _arrow_tap(key, rect))


func _arrow_tap(key: String, rect: Rect2) -> void:
	if phase != "play":
		return
	if key != g["answer"]:
		_wrong(rect.get_center())
		return
	Sfx.play("move", 1.3)
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(_elapsed())
	else:
		_arrow_new()


# ─── ⚖️ 더 큰 쪽 ───
# 두 쪽 중 더 큰 수를 누른다. 뒤로 갈수록 덧셈이 섞인다. 6문제. 틀리면 +1초.
func _bigger_start() -> void:
	g["left"] = 6
	_bigger_new()


func _bigger_side(level: int) -> Array:
	# [보이는 글, 값]
	if level < 2 or rng.randf() < 0.3:
		var n := rng.randi_range(10, 99)
		return [str(n), n]
	var a := rng.randi_range(5, 49)
	var b := rng.randi_range(5, 49)
	return ["%d+%d" % [a, b], a + b]


func _bigger_new() -> void:
	_clear_arena()
	var level := 6 - int(g["left"])
	var l: Array = _bigger_side(level)
	var r: Array = _bigger_side(level)
	while int(l[1]) == int(r[1]):
		r = _bigger_side(level)
	_arena_label("더 큰 쪽을 눌러요!  (남은 %d)" % g["left"], Rect2(0, 0, 720, 80), 34, Color("#cccccc"))
	for k in range(2):
		var side: Array = l if k == 0 else r
		var other: Array = r if k == 0 else l
		var rect := Rect2(30 + k * 340, 220, 320, 560)
		var ok: bool = int(side[1]) > int(other[1])
		_arena_button(side[0], rect, Color("#2f3a56"), 72 if String(side[0]).length() <= 3 else 54, func(): _bigger_tap(ok, rect))


func _bigger_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play":
		return
	if not ok:
		_wrong(rect.get_center())
		return
	Sfx.play("item_get", 1.2, -4.0)
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(_elapsed())
	else:
		_bigger_new()


# ─── 👀 다른 색 찾기 ───
# 칸들 중 하나만 색이 아주 조금 다르다. 4판, 갈수록 칸이 많고 차이가 작다. 틀리면 +1초.
func _shade_start() -> void:
	g["round"] = 0
	_shade_new()


func _shade_new() -> void:
	_clear_arena()
	var r: int = g["round"]
	var n: int = [4, 5, 5, 6][r]
	var diff: float = [0.16, 0.11, 0.08, 0.06][r]
	var base := Color.from_hsv(rng.randf(), rng.randf_range(0.45, 0.75), rng.randf_range(0.6, 0.85))
	var odd := base.lightened(diff)
	var odd_i := rng.randi_range(0, n * n - 1)
	_arena_label("하나만 색이 달라요!  (%d/4)" % (r + 1), Rect2(0, 0, 720, 80), 34, Color("#cccccc"))
	var size := 660.0 / n
	for i in range(n * n):
		var rect := Rect2(30 + (i % n) * size, 110 + (i / n) * size, size - 8, size - 8)
		var ok := i == odd_i
		_arena_button("", rect, odd if ok else base, 10, func(): _shade_tap(ok, rect))


func _shade_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play":
		return
	if not ok:
		_wrong(rect.get_center())
		return
	Sfx.play("item_get", 1.0 + int(g["round"]) * 0.1)
	fx.burst(_arena_pos(rect.get_center()), Color.WHITE, 12, 260.0)
	g["round"] = int(g["round"]) + 1
	if int(g["round"]) >= 4:
		_finish(_elapsed())
	else:
		_shade_new()


# ─── 🧱 탑 쌓기 ───
# 블록이 좌우로 움직인다. 아무 데나 눌러 떨어뜨리면 아래 블록과 겹친 만큼만 남는다. 빗나가면 끝. 높이 기록.
const STACK_H := 46.0
const STACK_BASE_Y := 930.0


func _stack_start() -> void:
	g["blocks"] = []          # [x, 너비]
	g["width"] = 300.0
	g["x"] = 0.0
	g["dir"] = 1.0
	g["speed"] = 330.0
	g["count"] = 0
	_arena_label("눌러서 떨어뜨려요! 겹친 만큼만 남아요", Rect2(0, 0, 720, 70), 32, Color("#cccccc"))
	g["count_label"] = _arena_label("0층", Rect2(0, 70, 720, 90), 64)
	# 바닥 블록
	_stack_add_block(210.0, 300.0, 0)
	g["mover"] = _stack_rect(Color("#ffbe0b"))
	var pad := _arena_button("", Rect2(0, 160, 720, 890), Color(0, 0, 0, 0), 10, _stack_tap)
	pad.flat = true
	g["view_y"] = 0.0


func _stack_rect(color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena.add_child(r)
	return r


func _stack_add_block(x: float, w: float, level: int) -> void:
	g["blocks"].append([x, w])
	var r := _stack_rect(Color.from_hsv(fmod(level * 0.07, 1.0), 0.6, 0.9))
	r.position = Vector2(x, STACK_BASE_Y - level * STACK_H)
	r.size = Vector2(w, STACK_H - 4)
	g["block_nodes"] = g.get("block_nodes", []) + [r]


func _stack_update(delta: float) -> void:
	var m: ColorRect = g["mover"]
	var w: float = g["width"]
	g["x"] = float(g["x"]) + float(g["dir"]) * float(g["speed"]) * delta
	if float(g["x"]) < 0.0:
		g["x"] = 0.0
		g["dir"] = 1.0
	elif float(g["x"]) + w > 720.0:
		g["x"] = 720.0 - w
		g["dir"] = -1.0
	var level: int = g["blocks"].size()
	m.position = Vector2(g["x"], STACK_BASE_Y - level * STACK_H + float(g["view_y"]))
	m.size = Vector2(w, STACK_H - 4)


func _stack_tap() -> void:
	if phase != "play":
		return
	var top: Array = g["blocks"][-1]
	var x: float = g["x"]
	var w: float = g["width"]
	var left := maxf(x, top[0])
	var right := minf(x + w, top[0] + top[1])
	if right - left <= 4.0:
		Sfx.play("lose")
		fx.float_text("빗나감!", _arena_pos(Vector2(360, 400)), Color("#ff8a8a"), 60)
		_finish(float(g["count"]))
		return
	var perfect := absf(x - top[0]) < 6.0
	if perfect:
		left = top[0]
		right = top[0] + top[1]
		fx.float_text("딱 맞아!", _arena_pos(Vector2(360, 420)), Color("#ffd166"), 50, 0.6)
	g["count"] = int(g["count"]) + 1
	g["count_label"].text = "%d층" % g["count"]
	var level: int = g["blocks"].size()
	_stack_add_block(left, right - left, level)
	g["width"] = right - left
	g["speed"] = float(g["speed"]) + 22.0
	g["x"] = 0.0 if rng.randf() < 0.5 else 720.0 - float(g["width"])
	Sfx.play("drop", 1.0 + int(g["count"]) * 0.03, -4.0)
	# 탑이 높아지면 화면을 아래로 내려 위가 보이게
	if level > 12:
		g["view_y"] = (level - 12) * STACK_H
		var nodes: Array = g["block_nodes"]
		for k in range(nodes.size()):
			(nodes[k] as ColorRect).position.y = STACK_BASE_Y - k * STACK_H + float(g["view_y"])


# ─── 🤸 줄넘기 ───
# 줄이 빙글 돌아 발밑에 올 때 "점프!"를 눌러 뛰어넘는다. 갈수록 빨라진다. 걸리면 끝. 넘은 횟수 기록.
func _jump_start() -> void:
	g["count"] = 0
	g["angle"] = 0.0             # 줄 각도 (0 = 머리 위, PI = 발밑)
	g["spin"] = 3.4              # 1초에 도는 각도(라디안)
	g["jump_at"] = -10.0
	g["passed"] = false
	g["count_label"] = _arena_label("0번", Rect2(0, 0, 720, 90), 64)
	_arena_label("줄이 발밑에 올 때 눌러요!", Rect2(0, 80, 720, 60), 32, Color("#cccccc"))
	g["kid"] = _arena_label("🧒", Rect2(260, 260, 200, 200), 130)
	g["rope"] = _jump_rope_node()
	_arena_button("점프!", Rect2(110, 700, 500, 300), Color("#27ae60"), 80, _jump_tap)


func _jump_rope_node() -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = Vector2(720, 700)
	arena.add_child(c)
	c.draw.connect(func():
		var a: float = g.get("angle", 0.0)
		# 줄을 옆에서 본 모습: 위(0) → 앞 → 아래(PI) → 뒤
		var cy := 360.0
		var ry := 200.0
		var y := cy - cos(a) * ry
		var front := sin(a) > 0.0
		var col := Color("#ff5a6e") if front else Color(1, 0.35, 0.43, 0.45)
		var pts := PackedVector2Array()
		for k in range(21):
			var t := k / 20.0
			pts.append(Vector2(200 + t * 320, lerpf(cy, y, sin(t * PI))))
		c.draw_polyline(pts, col, 7.0 if front else 4.0, true))
	return c


func _jump_update(delta: float) -> void:
	g["angle"] = float(g["angle"]) + float(g["spin"]) * delta
	var a: float = fmod(g["angle"], TAU)
	var jumping := _now() - float(g["jump_at"]) < 0.42
	var kid: Label = g["kid"]
	kid.position.y = 260.0 - (sin(clampf((_now() - float(g["jump_at"])) / 0.42, 0.0, 1.0) * PI) * 90.0 if jumping else 0.0)
	# 줄이 발밑(PI 근처)을 지나는 순간 판정
	if a > PI - 0.18 and a < PI + 0.18:
		if not g["passed"]:
			if jumping:
				g["passed"] = true
				g["count"] = int(g["count"]) + 1
				g["count_label"].text = "%d번" % g["count"]
				g["spin"] = float(g["spin"]) + 0.35 + rng.randf_range(-0.1, 0.25)
				Sfx.play("move", 1.0 + int(g["count"]) * 0.03)
			else:
				g["passed"] = true
				Sfx.play("lose")
				fx.float_text("걸렸다!", _arena_pos(Vector2(360, 300)), Color("#ff8a8a"), 60)
				_finish(float(g["count"]))
				return
	else:
		g["passed"] = false
	(g["rope"] as Control).queue_redraw()


func _jump_tap() -> void:
	if phase != "play":
		return
	if _now() - float(g["jump_at"]) > 0.42:
		g["jump_at"] = _now()
		Sfx.play("rotate", 1.4, -6.0)


# ─── 🏹 움직이는 과녁 ───
# 통통 튀어 다니는 과녁을 8번 맞힌다. 맞힐수록 작고 빨라진다. 빗맞히면 +1초.
func _target_start() -> void:
	g["left"] = 8
	g["pos"] = Vector2(rng.randf_range(150, 570), rng.randf_range(300, 800))
	var a := rng.randf_range(0, TAU)
	g["vel"] = Vector2(cos(a), sin(a)) * 260.0
	g["size"] = 190.0
	g["count_label"] = _arena_label("남은 8", Rect2(0, 0, 720, 80), 40, Color("#cccccc"))
	_arena_button("", Rect2(0, 90, 720, 960), Color(1, 1, 1, 0.04), 10, func(): _wrong(Vector2(360, 500)))
	g["target"] = _arena_button("🎯", Rect2(g["pos"], Vector2(g["size"], g["size"])), Color("#c0392b"), 80, _target_hit)


func _target_update(delta: float) -> void:
	var b: Button = g["target"]
	var s: float = g["size"]
	var p: Vector2 = g["pos"] + g["vel"] * delta
	var v: Vector2 = g["vel"]
	if p.x < 0.0 or p.x + s > 720.0:
		v.x = -v.x
		p.x = clampf(p.x, 0.0, 720.0 - s)
	if p.y < 90.0 or p.y + s > 1040.0:
		v.y = -v.y
		p.y = clampf(p.y, 90.0, 1040.0 - s)
	g["pos"] = p
	g["vel"] = v
	b.position = p
	b.size = Vector2(s, s)


func _target_hit() -> void:
	if phase != "play":
		return
	var b: Button = g["target"]
	fx.burst(_arena_pos(b.position + b.size / 2.0), Color("#ffd166"), 14, 320.0)
	Sfx.play("item_get", 1.0 + (8 - int(g["left"])) * 0.06)
	g["left"] = int(g["left"]) - 1
	g["count_label"].text = "남은 %d" % g["left"]
	if int(g["left"]) <= 0:
		_finish(_elapsed())
		return
	g["size"] = maxf(110.0, float(g["size"]) - 11.0)
	var a := rng.randf_range(0, TAU)
	g["vel"] = Vector2(cos(a), sin(a)) * (260.0 + (8 - int(g["left"])) * 45.0)
	g["pos"] = Vector2(rng.randf_range(0, 720 - float(g["size"])), rng.randf_range(100, 1030 - float(g["size"])))


# ─── ➕ 빠른 계산 ───
# 덧셈·뺄셈·곱셈 5문제, 보기 4개. 틀리면 +1초.
func _calc_start() -> void:
	g["left"] = 5
	_calc_new()


func _calc_new() -> void:
	_clear_arena()
	var kind := rng.randi_range(0, 2)
	var a := 0
	var b := 0
	var ans := 0
	var text := ""
	match kind:
		0:
			a = rng.randi_range(12, 59)
			b = rng.randi_range(8, 39)
			ans = a + b
			text = "%d + %d" % [a, b]
		1:
			a = rng.randi_range(30, 89)
			b = rng.randi_range(8, 29)
			ans = a - b
			text = "%d − %d" % [a, b]
		_:
			a = rng.randi_range(3, 9)
			b = rng.randi_range(3, 9)
			ans = a * b
			text = "%d × %d" % [a, b]
	var opts := [ans]
	while opts.size() < 4:
		var o: int = ans + [-10, -2, -1, 1, 2, 10, a, -a][rng.randi_range(0, 7)]
		if o >= 0 and not opts.has(o):
			opts.append(o)
	for k in range(opts.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = opts[k]
		opts[k] = opts[j]
		opts[j] = t
	_arena_label("계산해요!  (남은 %d)" % g["left"], Rect2(0, 0, 720, 80), 34, Color("#cccccc"))
	_arena_label(text + " = ?", Rect2(0, 100, 720, 260), 110)
	for i in range(4):
		var v: int = opts[i]
		var rect := Rect2(40 + (i % 2) * 330, 440 + (i / 2) * 250, 310, 230)
		_arena_button(str(v), rect, Color("#2f3a56"), 80, func(): _calc_tap(v == ans, rect))


func _calc_tap(ok: bool, rect: Rect2) -> void:
	if phase != "play":
		return
	if not ok:
		_wrong(rect.get_center())
		return
	Sfx.play("item_get")
	g["left"] = int(g["left"]) - 1
	if int(g["left"]) <= 0:
		_finish(_elapsed())
	else:
		_calc_new()
