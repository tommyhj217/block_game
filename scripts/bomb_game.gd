# 💣 폭탄 미로 화면: 준비 → 3·2·1 → 미로에서 폭탄 놓기 → 끝 화면. 2~4명 (혼자 하기는 AI 1~3명).
#
# 조작: 왼쪽 둥근 방향 패드(누르고 있는 동안 움직임, 미끄러져도 방향이 바뀜) + 오른쪽 💣 버튼.
#       두 손가락을 동시에 써도 되게 버튼이 아니라 _input에서 손가락마다 직접 본다.
# 연결: 방장이 계산(BombRules)하고 판 모습을 자주 보낸다(Net.send_game_state). 손님은 "want"(방향)·"bomb"만 보낸다.
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_POS := Vector2(22, 140)
const SETTINGS_PATH := "user://settings.cfg"
const COUNTDOWN := 3.0
const PAD_CENTER := Vector2(190, 1110)
const PAD_R := 128.0
const PAD_DEAD := 22.0
const BOMB_CENTER := Vector2(560, 1110)
const BOMB_R := 112.0
const SEND_GAP := 0.05

var practice := true
var phase := "prep"          # "prep", "waiting", "count", "play", "over"
var rules := BombRules.new()
var seats: Array = []        # {name, ai, id}
var my_seat := 0
var ai_count := 1
var ai_level := 1
var _count := 0.0
var _clock := 0.0
var _hellos := {}
var _pad_finger := -1
var _pad_dir := Vector2i.ZERO
var _bomb_flash := 0.0
var _last_sent := 0.0
var _told_10 := false

var stage: Control
var view: BombView
var chips: Control
var timer_label: Label
var pad: Control
var bomb_btn: Control
var banner: Label
var fx: Fx
var _overlay: Control = null


func _ready() -> void:
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_count = int(cfg.get_value("bomb", "ai_count", 1))
	ai_level = int(cfg.get_value("bomb", "level", 1))
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.game_state.connect(_on_state)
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
	cfg.set_value("bomb", "ai_count", ai_count)
	cfg.set_value("bomb", "level", ai_level)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#243024")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	GameUI.button(stage, "🏳", Rect2(8, 8, 64, 84), Color("#3a4a3a"), _on_quit_pressed, 28)
	chips = Control.new()
	chips.position = Vector2(80, 8)
	chips.size = Vector2(632, 84)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(chips)
	chips.draw.connect(_draw_chips)
	timer_label = GameUI.label(stage, "2:00", 30, Rect2(0, 96, 720, 40))
	view = BombView.new()
	view.position = BOARD_POS
	view.size = Vector2(BombRules.COLS, BombRules.ROWS) * 52.0
	stage.add_child(view)
	pad = Control.new()
	pad.position = PAD_CENTER - Vector2(PAD_R, PAD_R)
	pad.size = Vector2(PAD_R, PAD_R) * 2.0
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(pad)
	pad.draw.connect(_draw_pad)
	bomb_btn = Control.new()
	bomb_btn.position = BOMB_CENTER - Vector2(BOMB_R, BOMB_R)
	bomb_btn.size = Vector2(BOMB_R, BOMB_R) * 2.0
	bomb_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(bomb_btn)
	bomb_btn.draw.connect(_draw_bomb_btn)
	banner = GameUI.label(stage, "", 80, Rect2(0, 400, 720, 240))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 18)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _draw_chips() -> void:
	var list := []
	for k in range(seats.size()):
		var alive: bool = k < rules.pl.size() and rules.pl[k]["alive"]
		var kills: int = rules.pl[k]["kills"] if k < rules.pl.size() else 0
		list.append({"name": seats[k]["name"] + (" (나)" if k == my_seat else ""), "color": BombRules.COLORS[k],
				"icon": BombRules.ANIMALS[k], "value": ("💥 %d" % kills) if alive else "👻", "active": false, "out": not alive})
	GameUI.draw_chips(chips, list, -1.0, _clock)


func _draw_pad() -> void:
	var c := Vector2(PAD_R, PAD_R)
	pad.draw_circle(c, PAD_R, Color("#344434"))
	pad.draw_circle(c, PAD_R * 0.32, Color("#243024"))
	for d in BombRules.DIRS:
		var dv := Vector2(d)
		var at := c + dv * PAD_R * 0.66
		var on: bool = d == _pad_dir
		pad.draw_circle(at, PAD_R * 0.3, Color("#5f7f5a") if on else Color("#455a43"))
		var side := Vector2(-dv.y, dv.x)
		var tip := at + dv * 22.0
		pad.draw_colored_polygon(PackedVector2Array([tip, at - dv * 10.0 + side * 20.0, at - dv * 10.0 - side * 20.0]),
				Color.WHITE if on else Color(1, 1, 1, 0.6))


func _draw_bomb_btn() -> void:
	var c := Vector2(BOMB_R, BOMB_R)
	var k := clampf(_bomb_flash / 0.2, 0.0, 1.0)
	var left := 0
	if my_seat < rules.pl.size():
		var mine := 0
		for b in rules.bombs:
			if b["owner"] == my_seat:
				mine += 1
		left = int(rules.pl[my_seat]["bombs"]) - mine
	var col := Color("#c0392b") if left > 0 else Color("#5a3d3d")
	bomb_btn.draw_circle(c, BOMB_R, col.lightened(0.3 * k))
	bomb_btn.draw_arc(c, BOMB_R, 0, TAU, 40, Color(1, 1, 1, 0.6), 4.0)
	var font := bomb_btn.get_theme_default_font()
	bomb_btn.draw_string(font, c + Vector2(-70, 30), "💣", HORIZONTAL_ALIGNMENT_CENTER, 140, 90)
	if my_seat < rules.pl.size():
		var me: Dictionary = rules.pl[my_seat]
		bomb_btn.draw_string(font, c + Vector2(-100, BOMB_R - 14), "×%d  🔥%d" % [left, me["range"]], HORIZONTAL_ALIGNMENT_CENTER, 200, 24)


func _overlay_panel() -> Control:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.08, 0.12, 0.08, 0.94)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)
	return _overlay


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


func _choice_row(o: Control, title: String, y: float, names: Array, chosen: int, on_pick: Callable) -> void:
	GameUI.label(o, title, 30, Rect2(0, y, 720, 50))
	var buttons := []
	for k in range(names.size()):
		var b := GameUI.button(o, names[k], Rect2(40 + k * 220, y + 56, 200, 100), Color("#3a4a3a"), _on_choice.bind(buttons, k, on_pick), 28)
		buttons.append(b)
	GameUI.highlight(buttons, chosen)


func _on_choice(buttons: Array, k: int, on_pick: Callable) -> void:
	on_pick.call(k)
	_save()
	GameUI.highlight(buttons, k)
	Sfx.play("move")


func _open_prep() -> void:
	phase = "prep"
	var o := _overlay_panel()
	GameUI.label(o, "💣 폭탄 미로", 60, Rect2(0, 60, 720, 90))
	GameUI.label(o, "미로를 다니며 💣를 놓아 상자를 부수고,\n상대를 불길에 가둬요! 내 폭탄도 조심!\n마지막까지 남으면 승리.", 28, Rect2(30, 160, 660, 150))
	GameUI.label(o, "🔥 불길 +1   💣 폭탄 +1   👟 빨라짐", 26, Rect2(0, 320, 720, 60))
	_choice_row(o, "상대 수", 420, ["🤖 1명", "🤖 2명", "🤖 3명"], ai_count - 1, func(i): ai_count = i + 1)
	_choice_row(o, "상대 세기", 620, BombAI.LEVELS.map(func(l): return l["name"]), ai_level, func(i): ai_level = i)
	GameUI.button(o, "▶ 시작!", Rect2(40, 860, 640, 150), Color("#3d6a4f"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


func _start_practice() -> void:
	seats = [{"name": Net.my_name, "ai": null, "id": 1}]
	for k in range(ai_count):
		var ai := BombAI.new()
		ai.setup(ai_level, randi())
		seats.append({"name": "🤖 " + BombAI.LEVELS[ai_level]["name"], "ai": ai, "id": 0})
	my_seat = 0
	_begin(randi())


func _open_waiting() -> void:
	phase = "waiting"
	var o := _overlay_panel()
	GameUI.label(o, "💣 폭탄 미로", 60, Rect2(0, 140, 720, 90))
	var ids := Net.seat_ids(4)
	var names := []
	for k in range(ids.size()):
		names.append(BombRules.ANIMALS[k] + " " + Net.name_of(ids[k]))
	GameUI.label(o, "\n".join(names), 36, Rect2(0, 270, 720, 260))
	if Net.is_host:
		var go := GameUI.button(o, "", Rect2(40, 700, 640, 150), Color("#3d6a4f"), _host_start, 44)
		go.name = "go"
		_update_go_button()
	else:
		GameUI.label(o, "방장이 시작하기를 기다려요…", 32, Rect2(0, 720, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


func _update_go_button() -> void:
	if _overlay == null or not _overlay.has_node("go"):
		return
	var need := Net.seat_ids(4).size() - 1
	var b: Button = _overlay.get_node("go")
	b.disabled = _hellos.size() < need
	b.text = "▶ 시작!" if not b.disabled else "친구 화면을 기다려요 (%d/%d)" % [_hellos.size(), need]


func _host_start() -> void:
	var seed_value := randi()
	Net.send_game("go", {"seed": seed_value})
	_start_net(seed_value)


func _start_net(seed_value: int) -> void:
	seats = []
	for id in Net.seat_ids(4):
		seats.append({"name": Net.name_of(id), "ai": null, "id": id})
	_begin(seed_value)


# ═══════════════ 경기 ═══════════════

func _begin(seed_value: int) -> void:
	_close_overlay()
	rules = BombRules.new()
	rules.setup(seats.size(), seed_value)
	view.rules = rules
	view.my_seat = my_seat
	view.reset()
	phase = "count"
	_count = COUNTDOWN
	_told_10 = false
	_pad_finger = -1
	_pad_dir = Vector2i.ZERO


func _process(delta: float) -> void:
	_clock += delta
	_bomb_flash = maxf(0.0, _bomb_flash - delta)
	chips.queue_redraw()
	pad.queue_redraw()
	bomb_btn.queue_redraw()
	match phase:
		"count":
			var before := ceili(_count)
			_count -= delta
			if _count > 0.0:
				banner.text = str(ceili(_count))
				if ceili(_count) != before:
					Sfx.play("move", 1.4)
			else:
				phase = "play"
				_show_banner("시작!", 0.6)
				Sfx.play("level")
		"play":
			if practice or Net.is_host:
				_run_sim(delta)
	if not rules.grid.is_empty():
		var secs := ceili(rules.time_left())
		timer_label.text = "⏱ %d:%02d" % [secs / 60, secs % 60]
		if phase == "play" and not _told_10 and rules.time_left() <= 10.0:
			_told_10 = true
			_show_banner("10초!", 0.6)


func _run_sim(delta: float) -> void:
	for p in range(seats.size()):
		var ai = seats[p]["ai"]
		if ai != null:
			(ai as BombAI).think(rules, p, delta)
	rules.update(delta)
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		_on_event(e)
	if not practice and (_clock - _last_sent >= SEND_GAP or not evs.is_empty()):
		_last_sent = _clock
		var state := rules.encode()
		state.append(evs)
		Net.send_game_state(state)


func _on_event(e: Dictionary) -> void:
	view.handle_event(e)
	match e["t"]:
		"bomb":
			Sfx.play("rotate", 0.7, -4.0)
		"boom":
			Sfx.play("hit", randf_range(0.9, 1.1), -2.0)
		"item":
			Sfx.play("item_get")
		"dead":
			Sfx.play("lose" if e["p"] == my_seat else "clear3")
			if e["p"] == my_seat:
				GameUI.vibrate(250)
				_show_banner("펑! 탈락…", 0.9)
			else:
				_show_banner("%s 탈락!" % BombRules.ANIMALS[e["p"]], 0.7)
		"end":
			if not practice and Net.is_host:
				Net.send_game("end", {"winner": rules.winner})
			get_tree().create_timer(1.0).timeout.connect(_show_result)


# ─── 조작: 패드와 💣 (손가락마다) ───

func _pad_dir_at(p: Vector2) -> Vector2i:
	var d := p - PAD_CENTER
	if d.length() < PAD_DEAD or d.length() > PAD_R + 70.0:
		return Vector2i.ZERO
	if absf(d.x) > absf(d.y):
		return Vector2i(1, 0) if d.x > 0 else Vector2i(-1, 0)
	return Vector2i(0, 1) if d.y > 0 else Vector2i(0, -1)


func _input(event: InputEvent) -> void:
	if (phase != "play" and phase != "count") or _overlay != null:
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var p: Vector2 = event.position - stage.position
	var pressed: bool = event is InputEventScreenDrag or event.pressed
	if event is InputEventScreenTouch and event.pressed and p.distance_to(BOMB_CENTER) <= BOMB_R + 20.0:
		_press_bomb()
		return
	if pressed and (_pad_finger == event.index or (_pad_finger == -1 and p.distance_to(PAD_CENTER) <= PAD_R + 20.0)):
		_pad_finger = event.index
		_set_dir(_pad_dir_at(p))
	elif not pressed and event.index == _pad_finger:
		_pad_finger = -1
		_set_dir(Vector2i.ZERO)


func _set_dir(d: Vector2i) -> void:
	if d == _pad_dir:
		return
	_pad_dir = d
	if practice or Net.is_host:
		rules.set_want(my_seat, d)
	else:
		Net.send_game("want", {"d": BombRules.DIRS.find(d)})


func _press_bomb() -> void:
	if phase != "play":
		return
	_bomb_flash = 0.2
	if practice or Net.is_host:
		rules.place_bomb(my_seat)
	else:
		Net.send_game("bomb", {})


# ═══════════════ 연결 ═══════════════

func _on_msg(id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			if Net.is_host:
				_hellos[id] = true
				_update_go_button()
		"go":
			if not Net.is_host:
				_start_net(int(data["seed"]))
		"want":
			if Net.is_host:
				var seat := Net.seat_ids(4).find(id)
				var di := int(data.get("d", -1))
				if seat >= 0:
					rules.set_want(seat, BombRules.DIRS[di] if di >= 0 and di < 4 else Vector2i.ZERO)
		"bomb":
			if Net.is_host and phase == "play":
				var seat := Net.seat_ids(4).find(id)
				if seat >= 0:
					rules.place_bomb(seat)
		"end":
			if not Net.is_host and phase != "over":
				rules.finished = true
				rules.winner = int(data["winner"])
				get_tree().create_timer(0.6).timeout.connect(_show_result)


func _on_state(state: Array) -> void:
	if Net.is_host or practice or state.size() < 9:
		return
	if phase == "count":
		phase = "play"
		banner.text = ""
	if phase != "play":
		return
	rules.decode(state)
	for e in state[8]:
		_on_event(e)


func _on_player_left(id: int) -> void:
	if not Net.is_host:
		return
	var seat := Net.seat_ids(4).find(id)
	if seat >= 0:
		rules.remove_player(seat)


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
	banner.text = ""
	var w := rules.winner
	var win := w == my_seat
	Sfx.play("win" if win else ("level" if w == -2 else "lose"))
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0.08, 0.12, 0.08, 0.8)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), BombRules.COLORS[k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if w == -2 else "%s %s 승리" % [BombRules.ANIMALS[w], seats[w]["name"]])
	var t := GameUI.label(o, title, 72 if win or w == -2 else 52, Rect2(0, 120, 720, 150))
	t.pivot_offset = Vector2(360, 75)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var lines := []
	for p in range(seats.size()):
		var me: Dictionary = rules.pl[p]
		lines.append("%s %s   %s  💥 %d" % [BombRules.ANIMALS[p], seats[p]["name"] + (" (나)" if p == my_seat else ""), "살아남음" if me["alive"] else "👻", me["kills"]])
	GameUI.label(o, "\n".join(lines), 34, Rect2(0, 300, 720, 280))
	if practice or Net.is_host:
		GameUI.button(o, "🔁 한 번 더", Rect2(40, 800, 640, 150), Color("#3d6a4f"), _on_again_pressed, 46)
	else:
		GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 830, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 990, 640, 120), Color("#5a3d3d"), _go_lobby, 38)


func _on_again_pressed() -> void:
	var seed_value := randi()
	if not practice:
		Net.send_game("go", {"seed": seed_value})
	_begin(seed_value)


func _on_quit_pressed() -> void:
	if practice or phase != "play":
		_go_lobby()
		return
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0, 0, 0, 0.75)
	GameUI.label(o, "그만할까요?", 52, Rect2(0, 380, 720, 120))
	GameUI.button(o, "계속하기", Rect2(40, 600, 640, 140), Color("#3d6a4f"), _close_overlay, 42)
	GameUI.button(o, "그만하기", Rect2(40, 770, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


# 안드로이드 뒤로 가기
func on_back() -> void:
	if phase in ["prep", "waiting", "over"] or practice:
		_go_lobby()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
