# 🎨 땅따먹기 색칠 대전 화면: 준비 → 3·2·1 → 60초 동안 달리며 칠하기 → 끝 화면. 2~4명 (혼자 하기는 AI 1~3명).
#
# 조작: 화면을 위·아래·왼쪽·오른쪽으로 쓱 밀기, 또는 아래 화살표 버튼.
# 연결: 방장이 계산하고(PaintRules), 한 칸 움직일 때마다 판 모습을 보낸다(Net.send_game_state).
#       손님은 방향만 보낸다("dir"). 시작은 손님 "hello" → 방장 ▶ 시작 → "go"{seed}.
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_POS := Vector2(24, 132)
const SETTINGS_PATH := "user://settings.cfg"
const SWIPE_MIN := 28.0
const PAD_CENTER := Vector2(360, 1128)   # 방향 패드 가운데
const PAD_R := 140.0                     # 방향 패드 반지름
const PAD_DEAD := 22.0                   # 가운데 이만큼은 방향 없음
const COUNTDOWN := 3.0

var practice := true
var phase := "prep"          # "prep", "waiting", "count", "play", "over"
var rules := PaintRules.new()
var seats: Array = []        # {name, ai(PaintAI 또는 null), id}
var my_seat := 0
var ai_count := 1
var ai_level := 1
var _count := 0.0
var _clock := 0.0
var _hellos := {}
var _swipe_from := Vector2(-1, -1)
var _told_10 := false
var _tick_sound := -1
var _last_state_at := 0.0
var _pad_finger := -1                  # 패드를 누르고 있는 손가락 번호
var _pad_dir := Vector2i.ZERO          # 패드에서 지금 누르고 있는 방향
var pad: Control

var stage: Control
var view: PaintView
var bar: Control
var timer_label: Label
var me_label: Label
var banner: Label
var fx: Fx
var _overlay: Control = null


func _ready() -> void:
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_count = int(cfg.get_value("paint", "ai_count", 1))
	ai_level = int(cfg.get_value("paint", "level", 1))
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
	cfg.set_value("paint", "ai_count", ai_count)
	cfg.set_value("paint", "level", ai_level)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#2a2340")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	GameUI.button(stage, "🏳", Rect2(8, 8, 64, 62), Color("#4a4166"), _on_quit_pressed, 26)
	timer_label = GameUI.label(stage, "1:00", 44, Rect2(260, 4, 200, 66))
	me_label = GameUI.label(stage, "", 30, Rect2(470, 4, 240, 66), HORIZONTAL_ALIGNMENT_RIGHT)
	bar = Control.new()
	bar.position = Vector2(20, 78)
	bar.size = Vector2(680, 44)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(bar)
	bar.draw.connect(_draw_bar)
	view = PaintView.new()
	view.position = BOARD_POS
	view.size = Vector2(PaintRules.COLS, PaintRules.ROWS) * 42.0
	stage.add_child(view)
	# 방향 패드: 버튼 4개가 아니라 하나의 둥근 패드. 손가락이 어디에 있는지를 계속 보고 방향을 정하므로
	# 누른 채 ▲에서 ▶로 미끄러져도 바로 바뀐다. (버튼은 누르는 순간에만 알아채서 미끄러지면 놓쳤음)
	pad = Control.new()
	pad.position = PAD_CENTER - Vector2(PAD_R, PAD_R)
	pad.size = Vector2(PAD_R, PAD_R) * 2.0
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(pad)
	pad.draw.connect(_draw_pad)
	var help := GameUI.label(stage, "판을\n쓱 밀어도\n돼요", 20, Rect2(612, 1010, 104, 110))
	help.modulate = Color(1, 1, 1, 0.55)
	banner = GameUI.label(stage, "", 80, Rect2(0, 440, 720, 240))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 18)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


# 방향 패드 그리기: 둥근 바탕 + 화살표 4개, 지금 가는 방향은 밝게
func _draw_pad() -> void:
	var c := Vector2(PAD_R, PAD_R)
	pad.draw_circle(c, PAD_R, Color("#3a3156"))
	pad.draw_circle(c, PAD_R * 0.32, Color("#2a2340"))
	var cur: Vector2i = rules.want[my_seat] if rules.want.size() > my_seat else Vector2i.ZERO
	for d in PaintRules.DIRS:
		var dv := Vector2(d)
		var at := c + dv * PAD_R * 0.66
		var on: bool = d == cur
		var pressed: bool = d == _pad_dir
		pad.draw_circle(at, PAD_R * 0.3, Color("#6a5a9a") if pressed else (Color("#4f4475") if on else Color("#433a63")))
		var side := Vector2(-dv.y, dv.x)
		var tip := at + dv * 24.0
		pad.draw_colored_polygon(PackedVector2Array([tip, at - dv * 10.0 + side * 22.0, at - dv * 10.0 - side * 22.0]),
				Color.WHITE if on else Color(1, 1, 1, 0.55))


# 패드 위 손가락 자리 → 방향 (가운데 가까우면 없음)
func _pad_dir_at(p: Vector2) -> Vector2i:
	var d := p - PAD_CENTER
	if d.length() < PAD_DEAD or d.length() > PAD_R + 60.0:
		return Vector2i.ZERO
	if absf(d.x) > absf(d.y):
		return Vector2i(1, 0) if d.x > 0 else Vector2i(-1, 0)
	return Vector2i(0, 1) if d.y > 0 else Vector2i(0, -1)


# 위쪽 색 비율 막대
func _draw_bar() -> void:
	var total := float(PaintRules.COLS * PaintRules.ROWS)
	var x := 0.0
	var font := bar.get_theme_default_font()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.12)
	sb.set_corner_radius_all(12)
	bar.draw_style_box(sb, Rect2(Vector2.ZERO, bar.size))
	if rules.grid.is_empty():
		return
	for p in range(rules.players):
		var w := bar.size.x * rules.score(p) / total
		if w <= 0.5:
			continue
		var r := Rect2(Vector2(x, 0), Vector2(w, bar.size.y))
		bar.draw_rect(r, PaintRules.COLORS[p])
		if w > 70:
			bar.draw_string(font, Vector2(x, 31), "%s%d%%" % [PaintRules.ANIMALS[p], int(round(rules.score(p) * 100.0 / total))], HORIZONTAL_ALIGNMENT_CENTER, w, 22)
		if p == my_seat:
			bar.draw_rect(r, Color.WHITE, false, 3.0)
		x += w


func _overlay_panel() -> Control:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.1, 0.08, 0.16, 0.94)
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
	GameUI.label(o, "🎨 색칠 대전", 60, Rect2(0, 60, 720, 90))
	GameUI.label(o, "내 동물이 지나간 칸이 내 색이 돼요.\n빙 둘러싸면 안쪽이 한꺼번에 내 땅!\n60초 뒤 가장 많이 칠한 사람이 승리.", 28, Rect2(30, 160, 660, 150))
	GameUI.label(o, "💣 둘레 칠하기   ⚡ 빨라지기   ❄️ 상대 멈추기", 26, Rect2(0, 320, 720, 60))
	_choice_row(o, "상대 수", 420, ["🤖 1명", "🤖 2명", "🤖 3명"], ai_count - 1, func(i): ai_count = i + 1)
	_choice_row(o, "상대 세기", 620, PaintAI.LEVELS.map(func(l): return l["name"]), ai_level, func(i): ai_level = i)
	GameUI.button(o, "▶ 시작!", Rect2(40, 860, 640, 150), Color("#3d6a4f"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


func _choice_row(o: Control, title: String, y: float, names: Array, chosen: int, on_pick: Callable) -> void:
	GameUI.label(o, title, 30, Rect2(0, y, 720, 50))
	var buttons := []
	for k in range(names.size()):
		var b := GameUI.button(o, names[k], Rect2(40 + k * 220, y + 56, 200, 100), Color("#4a4166"), _on_choice.bind(buttons, k, on_pick), 28)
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
		var ai := PaintAI.new()
		ai.setup(ai_level, randi())
		seats.append({"name": "🤖 " + PaintAI.LEVELS[ai_level]["name"], "ai": ai, "id": 0})
	my_seat = 0
	_begin(randi())


# ─── 기다리기 (대결) ───

func _open_waiting() -> void:
	phase = "waiting"
	var o := _overlay_panel()
	GameUI.label(o, "🎨 색칠 대전", 60, Rect2(0, 140, 720, 90))
	var ids := Net.seat_ids(4)
	var names := []
	for k in range(ids.size()):
		names.append(PaintRules.ANIMALS[k] + " " + Net.name_of(ids[k]))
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
	rules = PaintRules.new()
	rules.setup(seats.size(), seed_value)
	view.rules = rules
	view.my_seat = my_seat
	view.reset()
	phase = "count"
	_count = COUNTDOWN
	_told_10 = false
	_tick_sound = -1
	_refresh_top()


func _process(delta: float) -> void:
	_clock += delta
	bar.queue_redraw()
	pad.queue_redraw()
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
				_show_banner("칠해라!", 0.7)
				Sfx.play("level")
		"play":
			if practice or Net.is_host:
				_run_sim(delta)
	_refresh_top()


func _run_sim(delta: float) -> void:
	var before := rules.pos.duplicate()
	rules.update(delta)
	# AI는 움직였을 때 생각한다
	for p in range(seats.size()):
		var ai = seats[p]["ai"]
		if ai != null:
			(ai as PaintAI).think(rules, p)
	var moved := before != rules.pos
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		_on_event(e)
	if not practice and (moved or not evs.is_empty() or _clock - _last_state_at > 0.25):
		_last_state_at = _clock
		var state := rules.encode()
		state.append(evs)
		Net.send_game_state(state)


func _on_event(e: Dictionary) -> void:
	view.handle_event(e)
	match e["t"]:
		"fill":
			if int(e["n"]) >= 3:
				Sfx.play("clear3" if int(e["n"]) >= 12 else "clear2", 1.0, -2.0)
				if e["p"] == my_seat:
					GameUI.vibrate(60)
		"item":
			Sfx.play("item_get")
			if e["kind"] == "freeze" and e["p"] != my_seat:
				_show_banner("❄️ 꽁꽁!", 0.6)
		"end":
			if not practice and Net.is_host:
				Net.send_game("end", {"winner": rules.winner})
			get_tree().create_timer(0.6).timeout.connect(_show_result)


func _refresh_top() -> void:
	if rules.grid.is_empty():
		return
	var left := rules.time_left()
	var secs := ceili(left)
	timer_label.text = "%d:%02d" % [secs / 60, secs % 60]
	var urgent := left <= 10.0 and phase == "play"
	timer_label.add_theme_color_override("font_color", Color("#ff7b8a") if urgent else Color.WHITE)
	var pct := int(round(rules.score(my_seat) * 100.0 / (PaintRules.COLS * PaintRules.ROWS)))
	me_label.text = "%s 나 %d%%" % [PaintRules.ANIMALS[my_seat], pct]
	me_label.add_theme_color_override("font_color", PaintRules.COLORS[my_seat].lightened(0.3))
	if phase == "play":
		if not _told_10 and left <= 10.0:
			_told_10 = true
			_show_banner("10초!", 0.7)
		if left <= 5.0 and secs != _tick_sound and secs > 0:
			_tick_sound = secs
			Sfx.play("move", 1.6)


# ─── 조작 ───

func _turn(d: Vector2i) -> void:
	if phase != "play" and phase != "count":
		return
	if practice or Net.is_host:
		rules.set_dir(my_seat, d)
	else:
		rules.set_dir(my_seat, d)   # 화살표가 바로 바뀌어 보이게 (방장 답이 오면 덮어씀)
		Net.send_game("dir", {"d": PaintRules.DIRS.find(d)})
	Sfx.play("rotate", 1.4, -12.0)


func _input(event: InputEvent) -> void:
	if (phase != "play" and phase != "count") or _overlay != null:
		return
	# 방향 패드: 어느 손가락이든, 누를 때와 끌 때 모두 지금 자리로 방향을 정한다
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		var pp: Vector2 = event.position - stage.position
		var pressed: bool = event is InputEventScreenDrag or event.pressed
		if pressed and (_pad_finger == -1 or _pad_finger == event.index) and (_pad_finger != -1 or pp.distance_to(PAD_CENTER) <= PAD_R + 20.0):
			_pad_finger = event.index
			var d := _pad_dir_at(pp)
			if d != Vector2i.ZERO and d != _pad_dir:
				_pad_dir = d
				_turn(d)
			pad.queue_redraw()
			return
		if not pressed and event.index == _pad_finger:
			_pad_finger = -1
			_pad_dir = Vector2i.ZERO
			pad.queue_redraw()
			return
	if event is InputEventScreenTouch and event.index == 0:
		var p: Vector2 = event.position - stage.position
		_swipe_from = p if event.pressed and p.y < 980.0 else Vector2(-1, -1)
	elif event is InputEventScreenDrag and event.index == 0 and _swipe_from.x >= 0.0:
		var p: Vector2 = event.position - stage.position
		var d := p - _swipe_from
		if d.length() >= SWIPE_MIN:
			# 더 많이 민 쪽으로 (손을 떼지 않아도 바로 바뀜, 이어서 또 밀 수 있음)
			if absf(d.x) > absf(d.y):
				_turn(Vector2i(1, 0) if d.x > 0 else Vector2i(-1, 0))
			else:
				_turn(Vector2i(0, 1) if d.y > 0 else Vector2i(0, -1))
			_swipe_from = p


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
		"dir":
			if Net.is_host:
				var seat := Net.seat_ids(4).find(id)
				var di := int(data.get("d", -1))
				if seat >= 0 and di >= 0 and di < 4:
					rules.set_dir(seat, PaintRules.DIRS[di])
		"end":
			if not Net.is_host and phase != "over":
				rules.finished = true
				rules.winner = int(data["winner"])
				get_tree().create_timer(0.3).timeout.connect(_show_result)


func _on_state(state: Array) -> void:
	if Net.is_host or practice or state.size() < 7:
		return
	if phase == "count":
		phase = "play"
		banner.text = ""
	if phase != "play":
		return
	rules.decode(state)
	for e in state[6]:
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
	(o as ColorRect).color = Color(0.1, 0.08, 0.16, 0.72)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), PaintRules.COLORS[k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if w == -2 else "%s %s 승리" % [PaintRules.ANIMALS[w], seats[w]["name"]])
	var t := GameUI.label(o, title, 72 if win or w == -2 else 52, Rect2(0, 120, 720, 150))
	t.pivot_offset = Vector2(360, 75)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var order := range(seats.size())
	order.sort_custom(func(a, b): return rules.score(a) > rules.score(b))
	var lines := []
	var total := float(PaintRules.COLS * PaintRules.ROWS)
	for p in order:
		lines.append("%s %s   %d%%" % [PaintRules.ANIMALS[p], seats[p]["name"] + (" (나)" if p == my_seat else ""), int(round(rules.score(p) * 100.0 / total))])
	GameUI.label(o, "\n".join(lines), 38, Rect2(0, 300, 720, 300))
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
