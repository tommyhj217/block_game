# 📦 점 잇기 상자 따먹기 화면: 준비 → 차례대로 선 긋기 → 끝 화면. 2~4명 (혼자 하기는 AI 1~3명).
#
# 연결 (방장이 심판)
#   손님 화면이 열리면 "hello" → 방장이 판 크기를 골라 ▶ 시작 → "go"{seed, size, first}
#   차례인 손님은 "pick"{n, e}를 방장에게 → 방장이 확인하고 "move"{n, e}를 모두에게 → 모두 같은 순서로 긋는다
#   시간 초과나 나간 사람 차례는 방장이 대신 둔다(AI)
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_RECT := Rect2(30, 190, 660, 900)
const SETTINGS_PATH := "user://settings.cfg"

var practice := true
var phase := "prep"          # "prep", "waiting", "play", "over"
var rules := DotsRules.new()
var seats: Array = []        # 자리마다 {name, ai(DotsAI 또는 null), id}
var my_seat := 0
var size_key := "normal"
var ai_count := 1
var ai_level := 1
var hints := true            # 위험한 선 미리 알려 주기
var turn_left := 0.0
var _ai_wait := 0.0
var _clock := 0.0
var _hellos := {}
var _last_turn := -1
var _pending_pick := -1      # 손님: 보냈고 답을 기다리는 선

var stage: Control
var view: DotsView
var chips: Control
var status: Label
var banner: Label
var fx: Fx
var _overlay: Control = null
var _hint_button: Button


func _ready() -> void:
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	size_key = cfg.get_value("dots", "size", "normal")
	ai_count = int(cfg.get_value("dots", "ai_count", 1))
	ai_level = int(cfg.get_value("dots", "level", 1))
	hints = bool(cfg.get_value("dots", "hints", true))
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.player_left.connect(_on_player_left)
	if practice:
		_open_prep()
	else:
		var ids := Net.seat_ids(4)
		my_seat = maxi(0, ids.find(Net.my_id()))
		_open_waiting()
		if not Net.is_host:
			Net.send_game("hello", {})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("dots", "size", size_key)
	cfg.set_value("dots", "ai_count", ai_count)
	cfg.set_value("dots", "level", ai_level)
	cfg.set_value("dots", "hints", hints)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#1c2233")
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
	status = GameUI.label(stage, "", 30, Rect2(10, 116, 700, 64))
	view = DotsView.new()
	view.position = BOARD_RECT.position
	view.size = BOARD_RECT.size
	stage.add_child(view)
	_hint_button = GameUI.button(stage, "", Rect2(20, 1120, 330, 100), Color("#3a4a78"), _toggle_hints, 26)
	var help := GameUI.label(stage, "네 번째 변을 그으면 상자를 따고\n한 번 더!", 24, Rect2(360, 1110, 350, 120))
	help.modulate = Color(1, 1, 1, 0.7)
	banner = GameUI.label(stage, "", 64, Rect2(0, 500, 720, 200))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)
	_refresh_hint_button()


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _toggle_hints() -> void:
	hints = not hints
	_save()
	_refresh_hint_button()


func _refresh_hint_button() -> void:
	_hint_button.text = "⚠ 위험한 선 알려 주기: %s" % ("켬" if hints else "끔")


func _draw_chips() -> void:
	var list := []
	for k in range(seats.size()):
		var s: Dictionary = seats[k]
		list.append({"name": s["name"] + (" (나)" if k == my_seat else ""), "color": DotsRules.COLORS[k],
				"icon": "", "value": "📦 %d" % rules.scores[k], "active": phase == "play" and rules.turn == k})
	GameUI.draw_chips(chips, list, turn_left / DotsRules.TURN_TIME if phase == "play" else -1.0, _clock)


func _overlay_panel() -> Control:
	_close_overlay()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.07, 0.08, 0.13, 0.94)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)
	return _overlay


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# ─── 준비 화면 (혼자 하기) ───

func _open_prep() -> void:
	phase = "prep"
	var o := _overlay_panel()
	GameUI.label(o, "📦 상자 따먹기", 58, Rect2(0, 50, 720, 90))
	GameUI.label(o, "두 점 사이에 선을 하나씩 그어요.\n네 번째 변을 그으면 상자를 따고 한 번 더!\n상자를 많이 딴 사람이 승리.", 28, Rect2(30, 150, 660, 150))
	_choice_row(o, "판 크기", 330, DotsRules.SIZES.keys().map(func(k): return DotsRules.SIZE_NAMES[k]),
			DotsRules.SIZES.keys().find(size_key), func(i): size_key = DotsRules.SIZES.keys()[i])
	_choice_row(o, "상대 수", 520, ["🤖 1명", "🤖 2명", "🤖 3명"], ai_count - 1, func(i): ai_count = i + 1)
	_choice_row(o, "상대 세기", 710, DotsAI.LEVELS.map(func(l): return l["name"]), ai_level, func(i): ai_level = i)
	GameUI.button(o, "▶ 시작!", Rect2(40, 920, 640, 150), Color("#3d6a4f"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1100, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


# 제목 + 버튼 세 개 고르기 줄
func _choice_row(o: Control, title: String, y: float, names: Array, chosen: int, on_pick: Callable) -> void:
	GameUI.label(o, title, 30, Rect2(0, y, 720, 50))
	var buttons := []
	for k in range(names.size()):
		var b := GameUI.button(o, names[k], Rect2(40 + k * 220, y + 56, 200, 100), Color("#3a4a78"), _on_choice.bind(buttons, k, on_pick), 28)
		buttons.append(b)
	GameUI.highlight(buttons, chosen)


func _on_choice(buttons: Array, k: int, on_pick: Callable) -> void:
	on_pick.call(k)
	_save()
	GameUI.highlight(buttons, k)
	Sfx.play("move")


func _start_practice() -> void:
	seats = [{"name": Net.my_name, "ai": null, "id": 1}]
	for k in range(ai_count):
		var ai := DotsAI.new()
		ai.setup(ai_level, randi())
		seats.append({"name": "🤖 %s%s" % [DotsAI.LEVELS[ai_level]["name"], "" if ai_count == 1 else str(k + 1)], "ai": ai, "id": 0})
	my_seat = 0
	_start(randi_range(0, seats.size() - 1))


# ─── 기다리기 화면 (대결) ───

func _open_waiting() -> void:
	phase = "waiting"
	var o := _overlay_panel()
	GameUI.label(o, "📦 상자 따먹기", 58, Rect2(0, 120, 720, 90))
	var ids := Net.seat_ids(4)
	var names := []
	for k in range(ids.size()):
		names.append(DotsRules.ICONS[k] + " " + Net.name_of(ids[k]))
	GameUI.label(o, "\n".join(names), 34, Rect2(0, 240, 720, 220))
	if Net.is_host:
		_choice_row(o, "판 크기", 500, DotsRules.SIZES.keys().map(func(k): return DotsRules.SIZE_NAMES[k]),
				DotsRules.SIZES.keys().find(size_key), func(i): size_key = DotsRules.SIZES.keys()[i])
		var go := GameUI.button(o, "▶ 시작!", Rect2(40, 760, 640, 150), Color("#3d6a4f"), _host_start, 48)
		go.name = "go"
		_update_go_button()
	else:
		GameUI.label(o, "방장이 시작하기를 기다려요…", 32, Rect2(0, 620, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 1100, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


func _update_go_button() -> void:
	if _overlay == null or not _overlay.has_node("go"):
		return
	var need := Net.seat_ids(4).size() - 1
	var b: Button = _overlay.get_node("go")
	b.disabled = _hellos.size() < need
	b.text = "▶ 시작!" if not b.disabled else "친구 화면을 기다려요 (%d/%d)" % [_hellos.size(), need]


func _host_start() -> void:
	var first := randi_range(0, Net.seat_ids(4).size() - 1)
	Net.send_game("go", {"size": size_key, "first": first})
	_start_net(size_key, first)


func _start_net(sz: String, first: int) -> void:
	size_key = sz
	seats = []
	for id in Net.seat_ids(4):
		seats.append({"name": Net.name_of(id), "ai": null, "id": id})
	_start(first)


# ═══════════════ 경기 ═══════════════

func _start(first: int) -> void:
	_close_overlay()
	rules = DotsRules.new()
	rules.setup(size_key, seats.size(), first)
	view.rules = rules
	view.my_seat = my_seat
	view.last_edge = -1
	_last_turn = -1
	_pending_pick = -1
	phase = "play"
	Sfx.play("level")
	_consume_events()


func _process(delta: float) -> void:
	_clock += delta
	chips.queue_redraw()
	if phase != "play":
		return
	turn_left -= delta
	var authority := practice or Net.is_host
	var seat: Dictionary = seats[rules.turn]
	if authority and seat["ai"] != null:
		_ai_wait -= delta
		if _ai_wait <= 0.0:
			_apply((seat["ai"] as DotsAI).choose(rules))
		return
	if turn_left <= 0.0 and authority:
		# 시간 초과: 대신 둔다 (보통 세기 AI가 고른 선)
		var helper := DotsAI.new()
		helper.setup(1, randi())
		_apply(helper.choose(rules))


# 규칙에서 생긴 일 → 화면·소리
func _consume_events() -> void:
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		match e["t"]:
			"line":
				view.on_line(e["e"], e["boxes"], e["p"])
				if e["boxes"].is_empty():
					Sfx.play("rotate", 0.9 + randf() * 0.2, -3.0)
				else:
					Sfx.play("item_get", 1.0 + 0.08 * mini(int(e["combo"]), 8))
					GameUI.vibrate(40)
					var center := BOARD_RECT.position + view.edge_mid(e["e"])
					fx.burst(center, DotsRules.COLORS[e["p"]], 14, 300.0)
					if int(e["combo"]) >= 2:
						_show_banner("%d연속!" % e["combo"], 0.7)
			"turn":
				turn_left = DotsRules.TURN_TIME
				_ai_wait = randf_range(0.5, 0.9)
				if e["p"] == my_seat and (e["p"] != _last_turn) and not seats[my_seat].get("ai"):
					_show_banner("내 차례!", 0.6)
					Sfx.play("level", 1.2, -6.0)
				elif e["again"] and e["p"] == my_seat:
					status.text = "한 번 더!"
				_last_turn = e["p"]
			"end":
				get_tree().create_timer(1.0).timeout.connect(_show_result)
	_refresh_status()


func _refresh_status() -> void:
	if phase != "play" or rules.finished:
		return
	if rules.turn == my_seat:
		status.text = "내 차례! 두 점 사이를 눌러 선을 그어요" if rules.combo == 0 else "한 번 더! 또 그어요"
		status.add_theme_color_override("font_color", DotsRules.COLORS[my_seat].lightened(0.4))
	else:
		status.text = "%s %s 차례…" % [DotsRules.ICONS[rules.turn], seats[rules.turn]["name"]]
		status.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))


# 심판(혼자 하기·방장)만: 선을 긋고 모두에게 알림
func _apply(e: int) -> void:
	if e == -1 or rules.finished:
		return
	var n := rules.moves_made
	if rules.play(e):
		if not practice:
			Net.send_game("move", {"n": n, "e": e})
		_consume_events()


# ─── 터치: 누르고 있으면 미리 보기, 떼면 긋기 ───

func _input(event: InputEvent) -> void:
	if phase != "play" or _overlay != null or rules.turn != my_seat or _pending_pick != -1:
		return
	var p := Vector2(-1, -1)
	if event is InputEventScreenTouch and event.index == 0:
		p = event.position - stage.position - BOARD_RECT.position
		if event.pressed:
			_set_preview(view.edge_at(p))
		else:
			var e := view.edge_at(p)
			view.preview = -1
			if e != -1:
				_commit(e)
	elif event is InputEventScreenDrag and event.index == 0:
		p = event.position - stage.position - BOARD_RECT.position
		_set_preview(view.edge_at(p))


func _set_preview(e: int) -> void:
	if e != view.preview and e != -1:
		Sfx.play("move", 1.3, -10.0)
	view.preview = e
	view.preview_risky = hints and e != -1 and rules.is_risky(e) and not rules.completes(e)


func _commit(e: int) -> void:
	if practice or Net.is_host:
		_apply(e)
	else:
		_pending_pick = e
		Net.send_game("pick", {"n": rules.moves_made, "e": e})
		get_tree().create_timer(2.0).timeout.connect(func(): _pending_pick = -1)


# ═══════════════ 연결 ═══════════════

func _on_msg(id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			if Net.is_host:
				_hellos[id] = true
				_update_go_button()
		"go":
			if not Net.is_host:
				_start_net(String(data["size"]), int(data["first"]))
		"pick":
			if Net.is_host and phase == "play":
				var seat := Net.seat_ids(4).find(id)
				if seat == rules.turn and int(data["n"]) == rules.moves_made:
					_apply(int(data["e"]))
		"move":
			if not Net.is_host and int(data["n"]) == rules.moves_made:
				_pending_pick = -1
				rules.play(int(data["e"]))
				_consume_events()
		"again":
			if not Net.is_host:
				_start_net(String(data["size"]), int(data["first"]))


# 나간 사람 자리는 방장이 AI로 대신 둔다
func _on_player_left(id: int) -> void:
	for k in range(seats.size()):
		if seats[k]["id"] == id and seats[k]["ai"] == null:
			var ai := DotsAI.new()
			ai.setup(1, randi())
			seats[k]["ai"] = ai
			seats[k]["name"] += " (나감)"


# ═══════════════ 알림, 끝 ═══════════════

var _banner_until := 0.0


func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	_banner_until = _clock + secs
	banner.pivot_offset = banner.size / 2.0
	banner.scale = Vector2(0.5, 0.5)
	var tw := create_tween()
	tw.tween_property(banner, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(secs)
	tw.tween_callback(func():
		if _clock >= _banner_until - 0.01:
			banner.text = "")


func _show_result() -> void:
	if phase == "over":
		return
	phase = "over"
	var w := rules.winner
	var win := w == my_seat
	Sfx.play("win" if win else ("level" if w == -2 else "lose"))
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0.07, 0.08, 0.13, 0.86)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), DotsRules.COLORS[k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if w == -2 else "%s %s 승리" % [DotsRules.ICONS[w], seats[w]["name"]])
	var t := GameUI.label(o, title, 72 if win or w == -2 else 52, Rect2(0, 120, 720, 150))
	t.pivot_offset = Vector2(360, 75)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 순위
	var order := range(seats.size())
	order.sort_custom(func(a, b): return rules.scores[a] > rules.scores[b])
	var lines := []
	for k in order:
		lines.append("%s %s   📦 %d" % [DotsRules.ICONS[k], seats[k]["name"], rules.scores[k]])
	GameUI.label(o, "\n".join(lines), 36, Rect2(0, 300, 720, 280))
	if practice or Net.is_host:
		GameUI.button(o, "🔁 한 번 더", Rect2(40, 760, 640, 150), Color("#3d6a4f"), _on_again_pressed, 46)
	else:
		GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 790, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 950, 640, 120), Color("#5a3d3d"), _go_lobby, 38)


func _on_again_pressed() -> void:
	var first := randi_range(0, seats.size() - 1)
	if not practice:
		Net.send_game("again", {"size": size_key, "first": first})
	_start(first)


func _on_quit_pressed() -> void:
	if practice or phase != "play":
		_go_lobby()
		return
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0, 0, 0, 0.75)
	GameUI.label(o, "그만할까요?", 52, Rect2(0, 380, 720, 120))
	GameUI.button(o, "계속하기", Rect2(40, 600, 640, 140), Color("#3d6a4f"), _close_overlay, 42)
	GameUI.button(o, "그만하기", Rect2(40, 770, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


# 안드로이드 뒤로 가기: 준비·기다림·끝 화면이면 나가고, 경기 중이면 "그만할까요?"(한 번 더 누르면 닫힘)
func on_back() -> void:
	if phase in ["prep", "waiting", "over"] or practice:
		_go_lobby()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
