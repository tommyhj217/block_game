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
	# 판 순서: 모두 같은 씨앗으로 섞어서 같은 순서를 얻는다
	var r := RandomNumberGenerator.new()
	r.seed = Net.match_seed
	var ids: Array = Config.PARTY_GAMES.keys()
	while order.size() < Config.PARTY_ROUNDS:
		var pool := ids.duplicate()
		for k in range(pool.size() - 1, 0, -1):
			var j := r.randi_range(0, k)
			var t = pool[k]
			pool[k] = pool[j]
			pool[j] = t
		order.append_array(pool)
	order = order.slice(0, Config.PARTY_ROUNDS)

	_build_ui()
	Net.party_msg.connect(_on_party_msg)
	Net.player_left.connect(_on_player_left)
	_refresh_board()
	big_label.text = "준비!"
	if _is_leader():
		_next_at = 0.8   # 잠깐 뒤 첫 판 시작 (모두 화면을 여는 시간)


func _is_leader() -> bool:
	return practice or Net.is_host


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
	for id in _sorted_ids():
		parts.append("%s %d" % [Net.name_of(id), totals.get(id, 0)])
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
			_begin_round(int(data["i"]))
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
		Net.send_party("round", {"i": round_i + 1})


func _begin_round(i: int) -> void:
	if overlay != null:
		overlay.queue_free()
		overlay = null
	round_i = i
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
	_set_phase("intro")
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
		var v: float = _results.get(id, Config.PARTY_FAIL)
		entries.append([id, v])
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
		ranks.append([id, v, pts, place])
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
		lines.append("%s %s   %s   +%d" % [medal, Net.name_of(id), _format(game_id, v), r[2]])
	var text := "\n".join(lines)
	if practice:
		text = _practice_record(my_value)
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
		"mole": return "%d마리" % int(v)
		"five": return "±%.2f초" % v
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


func _update_game(delta: float) -> void:
	match game_id:
		"green": _green_update()
		"mash": _mash_update()
		"five": _five_update()
		"mole": _mole_update(delta)


# 제한 시간이 다 됐을 때: 세는 게임은 센 만큼, 나머지는 실패
func _time_up() -> void:
	match game_id:
		"mash": _finish(float(g.get("count", 0)))
		"mole": _finish(float(maxi(g.get("hits", 0), 0)))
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
	if phase != "play" or game_id != "mash":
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


# ─── 🐹 두더지 잡기 ───
func _mole_start() -> void:
	g["hits"] = 0
	g["score_label"] = _arena_label("0마리", Rect2(0, 0, 720, 120), 70)
	g["holes"] = []
	for i in range(9):
		var rect := Rect2(30 + (i % 3) * 225, 150 + (i / 3) * 260, 210, 230)
		var idx := i
		var b := _arena_button("", rect, Color("#6d4c41"), 110, func(): _mole_tap(idx, rect))
		g["holes"].append({"button": b, "kind": "", "until": 0.0})
	# 언제 어디서 튀어나올지 미리 정한다 (모두 같은 순서)
	var events := []
	var t := 0.3
	var limit: float = Config.PARTY_GAMES["mole"]["limit"]
	while t < limit - 0.4:
		var stay := lerpf(1.0, 0.6, t / limit)   # 갈수록 빨리 숨는다
		events.append({"at": t, "hole": rng.randi_range(0, 8), "kind": BOMB if rng.randf() < 0.18 else MOLE, "stay": stay})
		t += rng.randf_range(0.35, 0.6)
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
	if h["kind"] == MOLE:
		g["hits"] = int(g["hits"]) + 1
		fx.burst(_arena_pos(rect.get_center()), Color("#f4a261"), 10, 260.0)
		Sfx.play("drop", 1.4, -4.0)
	elif h["kind"] == BOMB:
		g["hits"] = int(g["hits"]) - 2   # 폭탄을 누르면 2마리 빼기
		fx.float_text("-2", _arena_pos(rect.get_center()), Color("#ff6b6b"), 60)
		Sfx.play("hit")
	else:
		return
	h["kind"] = ""
	h["button"].text = ""
	g["score_label"].text = "%d마리" % maxi(int(g["hits"]), 0)
