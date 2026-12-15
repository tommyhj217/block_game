# 🧱 벽 쌓아 길 막기 화면: 준비(혼자 하기: 상대 수·세기) 또는 기다리기(대결) → 경기 → 끝. 2~4명.
# 조작: 🚶 움직이기 = 빛나는 칸을 톡 / 🧱 벽 = 판을 눌러 벽 자리 고르기(끌면 따라옴) → ↔↕ 돌리기 → ✔ 놓기
#
# 연결 (방장이 심판, 상자 따먹기와 같은 방식)
#   손님 "hello" → 방장 ▶ 시작 "go"{first} → 차례인 손님 "pick"{n, m} → 방장 확인 후 "move"{n, m} → 모두 같은 순서로 둠
#   "again"{first}. 나간 사람 자리는 방장이 AI로 대신 둔다
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_POS := Vector2(20, 196)
const SETTINGS_PATH := "user://settings.cfg"
const AI_WAIT := 0.6

var practice := true
var phase := "prep"              # "prep", "waiting", "play", "over"
var rules := WallRules.new()
var seats: Array = []            # 자리마다 {name, ai(WallAI 또는 null), id}
var my_seat := 0
var ai_count := 1
var ai_level := 1
var first := 0
var wall_mode := false           # 벽 놓기 모드
var vis_o := 0                   # 화면에서 본 벽 방향 (0 가로, 1 세로)
var _hellos := {}
var _pending := false
var _ai_wait := 0.0
var _clock := 0.0

var stage: Control
var view: WallView
var chips: Control
var status: Label
var banner: Label
var fx: Fx
var move_button: Button
var wall_button: Button
var rotate_button: Button
var place_button: Button
var _overlay: Control = null


func _ready() -> void:
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_count = int(cfg.get_value("walls", "ai_count", 1))
	ai_level = int(cfg.get_value("walls", "level", 1))
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.player_left.connect(_on_player_left)
	if practice:
		_open_prep()
	else:
		my_seat = maxi(0, Net.seat_ids(4).find(Net.my_id()))
		_open_waiting()
		if not Net.is_host:
			Net.send_game("hello", {})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("walls", "ai_count", ai_count)
	cfg.set_value("walls", "level", ai_level)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#1f2a24")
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
	status = GameUI.label(stage, "", 28, Rect2(10, 116, 700, 70))
	view = WallView.new()
	view.position = BOARD_POS
	view.size = Vector2(680, 680)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(view)
	# 아래 조작 단추 4개
	move_button = GameUI.button(stage, "🚶 움직이기", Rect2(20, 900, 164, 120), Color("#3f62b8"), _set_mode.bind(false), 26)
	wall_button = GameUI.button(stage, "", Rect2(192, 900, 164, 120), Color("#8a5a33"), _set_mode.bind(true), 26)
	rotate_button = GameUI.button(stage, "", Rect2(364, 900, 164, 120), Color("#566080"), _rotate, 26)
	place_button = GameUI.button(stage, "✔ 놓기", Rect2(536, 900, 164, 120), Color("#2f9a62"), _place_preview, 30)
	var help := GameUI.label(stage, "맞은편 색 줄에 먼저 닿으면 승리!\n벽은 돌아가게만, 완전히 막으면 안 돼요", 24, Rect2(20, 1040, 680, 100))
	help.modulate = Color(1, 1, 1, 0.6)
	banner = GameUI.label(stage, "", 68, Rect2(0, 440, 720, 200))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(fx)
	_refresh_controls()


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _draw_chips() -> void:
	var list := []
	for k in range(seats.size()):
		list.append({"name": String(seats[k]["name"]) + (" (나)" if k == my_seat else ""), "color": WallView.COLORS[k],
				"icon": WallView.ICONS[k], "value": "🧱 %d" % (rules.walls_left[k] if k < rules.walls_left.size() else 0),
				"active": phase == "play" and rules.turn == k and not rules.finished()})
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
	GameUI.label(o, "🧱 벽 쌓아 길 막기", 56, Rect2(0, 60, 720, 90))
	GameUI.label(o, "내 차례에는 둘 중 하나!\n🚶 말을 한 칸 움직이거나, 🧱 벽을 하나 세워요.\n맞은편 끝 줄에 먼저 닿으면 승리.", 28, Rect2(30, 170, 660, 160))
	_choice_row(o, "상대 수", 380, ["🤖 1명", "🤖 2명", "🤖 3명"], ai_count - 1, func(i): ai_count = i + 1)
	_choice_row(o, "상대 세기", 580, WallAI.LEVELS.map(func(l): return l["name"]), ai_level, func(i): ai_level = i)
	GameUI.button(o, "▶ 시작!", Rect2(40, 860, 640, 150), Color("#2f9a62"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#8a4a4a"), _go_lobby, 34)


func _choice_row(o: Control, title: String, y: float, names: Array, chosen: int, on_pick: Callable) -> void:
	GameUI.label(o, title, 30, Rect2(0, y, 720, 50))
	var buttons := []
	for k in range(names.size()):
		var b := GameUI.button(o, names[k], Rect2(40 + k * 220, y + 56, 200, 110), Color("#3a4a78"), _on_choice.bind(buttons, k, on_pick), 28)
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
		var ai := WallAI.new()
		ai.setup(ai_level, randi())
		seats.append({"name": "🤖 %s%s" % [WallAI.LEVELS[ai_level]["name"], "" if ai_count == 1 else str(k + 1)], "ai": ai, "id": 0})
	my_seat = 0
	_start(randi_range(0, seats.size() - 1))


# ─── 기다리기 (대결) ───

func _open_waiting() -> void:
	phase = "waiting"
	var o := _overlay_panel()
	GameUI.label(o, "🧱 벽 쌓아 길 막기", 56, Rect2(0, 120, 720, 90))
	var ids := Net.seat_ids(4)
	var names := []
	for k in range(ids.size()):
		names.append(WallView.ICONS[k] + " " + Net.name_of(ids[k]))
	GameUI.label(o, "\n".join(names), 36, Rect2(0, 240, 720, 260))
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
	var need := Net.seat_ids(4).size() - 1
	var b: Button = _overlay.get_node("go")
	b.disabled = _hellos.size() < need
	b.text = "▶ 시작!" if not b.disabled else "친구 화면을 기다려요 (%d/%d)" % [_hellos.size(), need]


func _host_start() -> void:
	var f := randi_range(0, Net.seat_ids(4).size() - 1)
	Net.send_game("go", {"first": f})
	_start_net(f)


func _start_net(f: int) -> void:
	seats = []
	for id in Net.seat_ids(4):
		seats.append({"name": Net.name_of(id), "ai": null, "id": id})
	_start(f)


# ═══════════════ 경기 ═══════════════

func _start(f: int) -> void:
	_close_overlay()
	first = f
	rules = WallRules.new()
	rules.setup(seats.size(), f)
	view.rules = rules
	view.my_seat = my_seat
	view.turns = [0, 2, 3, 1][my_seat]   # 내 말이 아래에서 시작하도록 판을 돌림
	view.reset()
	phase = "play"
	_pending = false
	wall_mode = false
	_ai_wait = AI_WAIT
	Sfx.play("level")
	_show_banner("%s 먼저!" % ("내가" if f == my_seat else String(seats[f]["name"])), 0.7)
	_refresh_controls()


func _process(delta: float) -> void:
	_clock += delta
	chips.queue_redraw()
	if phase != "play" or rules.finished():
		return
	var seat: Dictionary = seats[rules.turn]
	if (practice or Net.is_host) and seat["ai"] != null:
		_ai_wait -= delta
		if _ai_wait <= 0.0:
			_apply((seat["ai"] as WallAI).choose(rules))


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
			"move":
				view.on_move(e["p"], e["from"])
				Sfx.play("move", 1.0 + 0.1 * e["p"])
			"wall":
				view.on_wall(e["w"])
				Sfx.play("drop", 1.2, -2.0)
				GameUI.vibrate(30)
				var r := view.wall_rect(e["w"])
				fx.burst(BOARD_POS + r.get_center(), WallView.COLORS[e["p"]], 10, 240.0)
			"end":
				var p: int = e["p"]
				get_tree().create_timer(WallView.MOVE_TIME).timeout.connect(func():
					fx.burst(BOARD_POS + view.cell_center(rules.pawns[p]), WallView.COLORS[p], 30, 520.0, 9.0))
				get_tree().create_timer(1.3).timeout.connect(_show_result)
	_ai_wait = AI_WAIT
	if rules.turn == my_seat and not rules.finished():
		wall_mode = false
	_refresh_controls()


func _refresh_controls() -> void:
	var mine := phase == "play" and not rules.finished() and rules.turn == my_seat and seats.size() > 0 and seats[my_seat]["ai"] == null
	var left: int = rules.walls_left[my_seat] if my_seat < rules.walls_left.size() else 0
	if not mine or left <= 0:
		wall_mode = false
	view.move_marks = rules.pawn_moves(my_seat) if mine and not wall_mode else []
	if not wall_mode:
		view.preview = -1
	move_button.disabled = not mine
	wall_button.disabled = not mine or left <= 0
	wall_button.text = "🧱 벽 %d" % left
	rotate_button.visible = wall_mode
	place_button.visible = wall_mode
	rotate_button.text = "↔ 가로" if vis_o == 0 else "↕ 세로"
	place_button.disabled = view.preview == -1 or not view.preview_ok
	move_button.modulate = Color.WHITE if not wall_mode else Color(1, 1, 1, 0.5)
	wall_button.modulate = Color.WHITE if wall_mode else Color(1, 1, 1, 0.75)
	if phase != "play":
		return
	if rules.finished():
		status.text = ""
	elif mine:
		status.text = ("🧱 판을 눌러 벽 자리 → ✔ 놓기" if view.preview == -1 else ("✔ 놓기를 눌러요" if view.preview_ok else "⛔ 거기는 못 놓아요")) if wall_mode else "내 차례! 빛나는 칸을 톡 (또는 🧱 벽)"
		status.add_theme_color_override("font_color", WallView.COLORS[my_seat].lightened(0.3))
	else:
		status.text = "%s %s 차례…" % [WallView.ICONS[rules.turn], seats[rules.turn]["name"]]
		status.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))


func _set_mode(on: bool) -> void:
	wall_mode = on
	view.preview = -1
	Sfx.play("move", 1.2, -6.0)
	_refresh_controls()


func _rotate() -> void:
	vis_o = 1 - vis_o
	if view.preview != -1:
		# 같은 교차점에서 방향만 바꿈
		var w := WallRules.wall_parts(view.preview)
		_set_preview(WallRules.wall_move(1 - w[0], w[1], w[2]))
	Sfx.play("rotate")
	_refresh_controls()


func _set_preview(m: int) -> void:
	if m != view.preview:
		Sfx.play("move", 1.4, -12.0)
	view.preview = m
	var w := WallRules.wall_parts(m)
	view.preview_ok = rules.can_wall(my_seat, w[0], w[1], w[2])
	_refresh_controls()


func _place_preview() -> void:
	if view.preview != -1 and view.preview_ok:
		var m := view.preview
		view.preview = -1
		_commit(m)


# ─── 터치 ───

func _input(event: InputEvent) -> void:
	if phase != "play" or _overlay != null or rules.finished() or rules.turn != my_seat or _pending:
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag) or event.index != 0:
		return
	var p: Vector2 = event.position - stage.position - BOARD_POS
	if not Rect2(Vector2(-10, -10), view.board_size() + Vector2(20, 20)).has_point(p):
		return
	if wall_mode:
		if event is InputEventScreenDrag or event.pressed:
			_set_preview(view.wall_at(p, vis_o))
	elif event is InputEventScreenTouch and not event.pressed:
		var c := view.cell_at(p)
		if view.move_marks.has(c):
			_commit(WallRules.idx(c))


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
				_hellos[id] = true
				_update_go_button()
		"go", "again":
			if not Net.is_host:
				_start_net(int(data["first"]))
		"pick":
			if Net.is_host and phase == "play":
				var seat := Net.seat_ids(4).find(id)
				if seat == rules.turn and int(data["n"]) == rules.moves_made:
					_apply(int(data["m"]))
		"move":
			if not Net.is_host and int(data["n"]) == rules.moves_made:
				_pending = false
				rules.play(int(data["m"]))
				_consume()


# 나간 사람 자리는 방장이 AI로 대신 둔다
func _on_player_left(id: int) -> void:
	for k in range(seats.size()):
		if seats[k]["id"] == id and seats[k]["ai"] == null:
			var ai := WallAI.new()
			ai.setup(1, randi())
			seats[k]["ai"] = ai
			seats[k]["name"] = String(seats[k]["name"]) + " (나감)"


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
	if phase == "over":
		return
	phase = "over"
	_refresh_controls()
	var w := rules.winner
	var win := w == my_seat
	Sfx.play("win" if win else "lose")
	var o := _overlay_panel(0.84)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), WallView.COLORS[k], 24, 560.0, 9.0)
	var title := "🏆 승리!" if win else "%s %s 승리" % [WallView.ICONS[w], seats[w]["name"]]
	var t := GameUI.label(o, title, 70 if win else 50, Rect2(0, 160, 720, 140))
	t.pivot_offset = Vector2(360, 70)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var used := 0
	for k in range(rules.players):
		used += WallRules.WALLS_FOR[rules.players] - rules.walls_left[k]
	GameUI.label(o, "%d수 · 벽 %d개" % [rules.moves_made, used], 30, Rect2(0, 320, 720, 50)).modulate = Color(1, 1, 1, 0.7)
	if practice or Net.is_host:
		GameUI.button(o, "🔁 한 번 더", Rect2(40, 700, 640, 150), Color("#2f9a62"), _on_again_pressed, 46)
	else:
		GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 730, 720, 80))
	if practice:
		GameUI.button(o, "⚙ 상대 바꾸기", Rect2(40, 880, 640, 110), Color("#3a4a78"), _open_prep, 32)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#8a4a4a"), _go_lobby, 34)


func _on_again_pressed() -> void:
	var f := (first + 1) % seats.size()   # 먼저 하는 사람을 돌아가며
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
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
