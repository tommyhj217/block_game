# ⭕ OXO · 🔴 네 알 잇기 화면 (1:1, 차례대로). 어느 놀이인지는 Net.match_mode("ttt" / "four")로 정한다.
# 흐름: 준비(혼자 하기: 상대 세기) 또는 기다리기(대결) → 경기 → 끝 화면(이긴 판 수 누적) → 한 번 더
#
# 연결 (방장이 심판, 상자 따먹기와 같은 방식)
#   손님 화면이 열리면 "hello" → 방장 ▶ 시작 "go"{first}
#   차례인 손님은 "pick"{n, m} → 방장이 확인하고 "move"{n, m}를 보냄 → 두 폰이 같은 순서로 둔다
#   "again"{first}: 한 번 더. 상대가 나가면 끝 화면
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_RECT := Rect2(20, 210, 680, 760)
const SETTINGS_PATH := "user://settings.cfg"
const TITLES := {"ttt": "⭕ OXO", "four": "🔴 네 알 잇기"}
const RULE_TEXT := {
	"ttt": "3×3 칸에 번갈아 ⭕와 ✕를 그려요.\n가로·세로·대각선으로 3개를 먼저 이으면 승리!",
	"four": "세로줄을 골라 알을 떨어뜨려요.\n가로·세로·대각선으로 4개를 먼저 이으면 승리!",
}
const AI_MIN_WAIT := 0.55        # AI가 너무 빨리 두지 않게 (생각하는 척)

var variant := "ttt"
var practice := true
var phase := "prep"              # "prep", "waiting", "play", "over"
var rules := LineRules.new()
var names := ["나", "상대"]
var my_seat := 0
var ai_level := 1
var wins := [0, 0]               # 이번에 이긴 판 수 (자리별)
var draws := 0
var first := 0                   # 이번 판 먼저 두는 사람 (판마다 번갈아)
var _hellos := 0
var _pending := false            # 손님: 보낸 수의 답을 기다리는 중
var _clock := 0.0
var _ai_thread: Thread = null
var _ai: LineAI = null           # 생각 중인 AI (실이 도는 동안 사라지지 않게 붙잡아 둠)
var _ai_started := 0.0
var _left := false               # 상대가 나감

var stage: Control
var view: LineView
var chips: Control
var status: Label
var banner: Label
var fx: Fx
var _overlay: Control = null


func _ready() -> void:
	variant = Net.match_mode if LineRules.VARIANTS.has(Net.match_mode) else "ttt"
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_level = int(cfg.get_value("line", "level_" + variant, 1))
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.player_left.connect(_on_player_left)
	if practice:
		names = [Net.my_name, "🤖 " + String(LineAI.LEVELS[ai_level]["name"])]
		_open_prep()
	else:
		var ids := Net.seat_ids(2)
		my_seat = maxi(0, ids.find(Net.my_id()))
		names = [Net.name_of(ids[0]), Net.name_of(ids[1])]
		_open_waiting()
		if not Net.is_host:
			Net.send_game("hello", {})


func _exit_tree() -> void:
	if _ai_thread != null:
		_ai_thread.wait_to_finish()   # 생각 중인 AI를 기다려 정리 (안 하면 경고)


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("line", "level_" + variant, ai_level)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#182036") if variant == "four" else Color("#1f2a3a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	GameUI.button(stage, "🏳", Rect2(8, 10, 64, 96), Color("#3a3f55"), _on_quit_pressed, 28)
	chips = Control.new()
	chips.position = Vector2(80, 10)
	chips.size = Vector2(632, 96)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(chips)
	chips.draw.connect(_draw_chips)
	status = GameUI.label(stage, "", 34, Rect2(10, 122, 700, 70))
	view = LineView.new()
	view.position = BOARD_RECT.position
	view.size = BOARD_RECT.size
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(view)
	var help := GameUI.label(stage, RULE_TEXT[variant], 24, Rect2(20, 1010, 680, 110))
	help.modulate = Color(1, 1, 1, 0.6)
	banner = GameUI.label(stage, "", 72, Rect2(0, 480, 720, 200))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _mark(seat: int) -> String:
	if variant == "ttt":
		return "⭕" if seat == 0 else "❌"
	return "🟡" if seat == 0 else "🔴"


func _seat_color(seat: int) -> Color:
	return LineView.COLORS[seat] if variant == "ttt" else LineView.DISC_COLORS[seat]


func _draw_chips() -> void:
	var list := []
	for k in range(2):
		list.append({"name": names[k] + (" (나)" if k == my_seat else ""), "color": _seat_color(k), "icon": _mark(k),
				"value": "🏆 %d" % wins[k], "active": phase == "play" and rules.turn == k and not rules.finished()})
	GameUI.draw_chips(chips, list, -1.0, _clock)


func _overlay_panel(alpha := 0.94) -> Control:
	_close_overlay()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.07, 0.08, 0.13, alpha)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)
	return _overlay


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# ─── 준비 (혼자 하기) ───

func _open_prep() -> void:
	phase = "prep"
	var o := _overlay_panel()
	GameUI.label(o, TITLES[variant], 64, Rect2(0, 120, 720, 100))
	GameUI.label(o, RULE_TEXT[variant], 30, Rect2(30, 250, 660, 140))
	GameUI.label(o, "상대 세기", 30, Rect2(0, 470, 720, 50))
	var buttons := []
	for k in range(LineAI.LEVELS.size()):
		var b := GameUI.button(o, "🤖 " + String(LineAI.LEVELS[k]["name"]), Rect2(40 + k * 220, 530, 200, 110), Color("#3a4a78"), _pick_level.bind(buttons, k), 30)
		buttons.append(b)
	GameUI.highlight(buttons, ai_level)
	if variant == "ttt":
		var note := GameUI.label(o, "어려움은 절대 안 져요. 비기면 잘한 거예요!", 24, Rect2(0, 660, 720, 50))
		note.modulate = Color(1, 0.85, 0.5)
	GameUI.button(o, "▶ 시작!", Rect2(40, 860, 640, 150), Color("#2f9a62"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#8a4a4a"), _go_lobby, 34)


func _pick_level(buttons: Array, k: int) -> void:
	ai_level = k
	_save()
	GameUI.highlight(buttons, k)
	Sfx.play("move")


func _start_practice() -> void:
	names = [Net.my_name, "🤖 " + String(LineAI.LEVELS[ai_level]["name"])]
	wins = [0, 0]
	draws = 0
	_start(randi_range(0, 1))


# ─── 기다리기 (대결) ───

func _open_waiting() -> void:
	phase = "waiting"
	var o := _overlay_panel()
	GameUI.label(o, TITLES[variant], 64, Rect2(0, 120, 720, 100))
	GameUI.label(o, "%s %s\nvs\n%s %s" % [_mark(0), names[0], _mark(1), names[1]], 38, Rect2(0, 260, 720, 240))
	if Net.is_host:
		var go := GameUI.button(o, "", Rect2(40, 640, 640, 150), Color("#2f9a62"), _host_start, 44)
		go.name = "go"
		_update_go_button()
	else:
		GameUI.label(o, "방장이 시작하기를 기다려요…", 32, Rect2(0, 660, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#8a4a4a"), _go_lobby, 34)


func _update_go_button() -> void:
	if _overlay == null or not _overlay.has_node("go"):
		return
	var b: Button = _overlay.get_node("go")
	b.disabled = _hellos < 1
	b.text = "▶ 시작!" if not b.disabled else "친구 화면을 기다려요…"


func _host_start() -> void:
	var f := randi_range(0, 1)
	Net.send_game("go", {"first": f})
	_start(f)


# ═══════════════ 경기 ═══════════════

func _start(f: int) -> void:
	_close_overlay()
	first = f
	rules = LineRules.new()
	rules.setup(variant, f)
	view.rules = rules
	view.reset()
	view.hover_player = my_seat
	phase = "play"
	_pending = false
	_ai_started = _clock
	Sfx.play("level")
	_show_banner("%s 먼저!" % ("내가" if f == my_seat else names[f]), 0.7)
	_refresh_status()


func _process(delta: float) -> void:
	_clock += delta
	chips.queue_redraw()
	if phase != "play" or rules.finished():
		return
	# 혼자 하기: AI 차례면 다른 실(thread)에서 생각하고, 끝나면 둔다 (화면이 멈추지 않게)
	if practice and rules.turn != my_seat:
		if _ai_thread == null:
			var copy := LineRules.new()
			copy.setup(variant, rules.turn)
			copy.cells = rules.cells.duplicate()
			copy.history = rules.history.duplicate()
			_ai = LineAI.new()
			_ai.setup(ai_level, randi())
			_ai_thread = Thread.new()
			_ai_thread.start(_ai.choose.bind(copy))   # Thread: 따로 도는 일꾼. start(함수) → wait_to_finish()로 결과
			_ai_started = _clock
		elif not _ai_thread.is_alive() and _clock - _ai_started >= AI_MIN_WAIT:
			var m: int = _ai_thread.wait_to_finish()
			_ai_thread = null
			_apply(m)


# 심판(혼자 하기·방장)만: 두고, 대결이면 모두에게 알림
func _apply(m: int) -> void:
	var n := rules.moves_made
	if rules.play(m):
		if not practice:
			Net.send_game("move", {"n": n, "m": m})
		_consume()


func _consume() -> void:
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		match e["t"]:
			"place":
				view.on_place(e["cell"])
				if variant == "four":
					get_tree().create_timer(LineView.DROP_TIME).timeout.connect(func(): Sfx.play("drop", 1.1, -4.0))
				else:
					Sfx.play("rotate", 1.0 + 0.1 * e["p"], -2.0)
				GameUI.vibrate(25)
			"end":
				_on_end()
	view.hover = -1
	_refresh_status()


func _on_end() -> void:
	var w := rules.winner
	if w >= 0:
		wins[w] += 1
		view.on_win()
		var cs: Array = rules.win_cells
		var mid := BOARD_RECT.position + view.cell_rect(cs[cs.size() / 2]).get_center()
		get_tree().create_timer(0.35).timeout.connect(func():
			fx.burst(mid, _seat_color(w), 30, 520.0, 9.0)
			Sfx.play("clear3" if w == my_seat else "danger"))
	else:
		draws += 1
	get_tree().create_timer(1.5).timeout.connect(_show_result)


func _refresh_status() -> void:
	if phase != "play":
		return
	if rules.finished():
		status.text = "🤝 비겼어요" if rules.winner == -2 else ("🎉 이겼어요!" if rules.winner == my_seat else "아쉬워요!")
	elif rules.turn == my_seat:
		status.text = "%s 내 차례! %s" % [_mark(my_seat), "칸을 톡!" if variant == "ttt" else "줄을 골라 톡!"]
		status.add_theme_color_override("font_color", _seat_color(my_seat).lightened(0.3))
	else:
		status.text = "%s %s 생각 중…" % [_mark(rules.turn), names[rules.turn]]
		status.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))


# ─── 터치 ───

func _input(event: InputEvent) -> void:
	if phase != "play" or _overlay != null or rules.finished() or rules.turn != my_seat or _pending:
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag) or event.index != 0:
		return
	var p: Vector2 = event.position - stage.position - BOARD_RECT.position
	if variant == "four":
		var col := view.column_at(p)
		if event is InputEventScreenDrag or (event is InputEventScreenTouch and event.pressed):
			if col != view.hover and col != -1:
				Sfx.play("move", 1.3, -10.0)
			view.hover = col
		elif event is InputEventScreenTouch and not event.pressed:
			view.hover = -1
			if col != -1 and rules.target_cell(col) != -1:
				_commit(col)
	elif event is InputEventScreenTouch and not event.pressed:
		var c := view.cell_at(p)
		if c != -1 and rules.target_cell(c) != -1:
			_commit(c)


func _commit(m: int) -> void:
	if practice or Net.is_host:
		_apply(m)
	else:
		_pending = true
		Net.send_game("pick", {"n": rules.moves_made, "m": m})
		get_tree().create_timer(2.0).timeout.connect(func(): _pending = false)


# ═══════════════ 연결 ═══════════════

func _on_msg(id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			if Net.is_host:
				_hellos += 1
				_update_go_button()
		"go", "again":
			if not Net.is_host:
				_start(int(data["first"]))
		"pick":
			if Net.is_host and phase == "play":
				var seat := Net.seat_ids(2).find(id)
				if seat == rules.turn and int(data["n"]) == rules.moves_made:
					_apply(int(data["m"]))
		"move":
			if not Net.is_host and int(data["n"]) == rules.moves_made:
				_pending = false
				rules.play(int(data["m"]))
				_consume()
		"leave":
			_on_player_left(id)


func _on_player_left(_id: int) -> void:
	if practice or _left:
		return
	_left = true
	_close_overlay()
	if phase == "play" and not rules.finished():
		phase = "over"
	_show_result()


# ═══════════════ 알림, 끝 ═══════════════

func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	banner.pivot_offset = banner.size / 2.0
	banner.scale = Vector2(0.5, 0.5)
	var tw := create_tween()
	tw.tween_property(banner, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(secs)
	tw.tween_callback(func(): banner.text = "")


func _show_result() -> void:
	if phase == "over" and _overlay != null:
		return
	phase = "over"
	var w := rules.winner
	var win := w == my_seat
	status.text = ""   # 끝 화면 제목과 겹치지 않게
	var o := _overlay_panel(0.82)
	var title: String
	if _left:
		title = "상대가 나갔어요"
	elif w == -2:
		title = "🤝 비겼어요"
	elif win:
		title = "🏆 승리!"
	else:
		title = "😢 아쉬워요"
	if win and not _left:
		Sfx.play("win")
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), [_seat_color(0), _seat_color(1), Color("#06d6a0"), Color.WHITE][k], 24, 560.0, 9.0)
	elif not _left:
		Sfx.play("level" if w == -2 else "lose")
	var t := GameUI.label(o, title, 70, Rect2(0, 150, 720, 140))
	t.pivot_offset = Vector2(360, 70)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 이번에 이긴 판 수
	GameUI.label(o, "%s %s   %d  :  %d   %s %s" % [_mark(0), names[0], wins[0], wins[1], names[1], _mark(1)], 32, Rect2(0, 330, 720, 60))
	if draws > 0:
		GameUI.label(o, "비김 %d판" % draws, 26, Rect2(0, 390, 720, 40)).modulate = Color(1, 1, 1, 0.6)
	if not _left:
		if practice or Net.is_host:
			GameUI.button(o, "🔁 한 번 더", Rect2(40, 700, 640, 150), Color("#2f9a62"), _on_again_pressed, 46)
		else:
			GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 730, 720, 80))
		if practice:
			GameUI.button(o, "⚙ 상대 세기 바꾸기", Rect2(40, 880, 640, 110), Color("#3a4a78"), _open_prep, 32)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#8a4a4a"), _go_lobby, 34)


func _on_again_pressed() -> void:
	var f := 1 - first   # 먼저 두는 사람을 번갈아
	if not practice:
		Net.send_game("again", {"first": f})
	_start(f)


func _on_quit_pressed() -> void:
	if practice or phase != "play":
		_go_lobby()
		return
	var o := _overlay_panel(0.8)
	GameUI.label(o, "그만할까요?", 52, Rect2(0, 380, 720, 120))
	GameUI.button(o, "계속하기", Rect2(40, 600, 640, 140), Color("#2f9a62"), _close_overlay, 42)
	GameUI.button(o, "그만하기", Rect2(40, 770, 640, 130), Color("#8a4a4a"), _go_lobby, 40)


# 안드로이드 뒤로 가기: 준비·기다림·끝 화면이면 나가고, 대결 중이면 "그만할까요?"(한 번 더 누르면 닫힘)
func on_back() -> void:
	if phase in ["prep", "waiting", "over"] or practice:
		_go_lobby()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	if not practice and not _left:
		Net.send_game("leave", {})
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
