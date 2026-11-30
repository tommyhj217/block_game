# 🗺️ 영토 작전 화면: (혼자 하기면 상대 세기 고르기) → 라운드마다 [작전 30초 → 동시 공개·실행 연출] → 끝 화면.
#
# 조작
#   - 내 땅을 톡: 증원 1명 (이번 라운드 수입만큼)
#   - 내 땅에서 이웃 땅으로 끌기: 이동 명령 (처음엔 보낼 수 있는 병사 모두, − / + 로 조절, 🗑 지우기)
#   - 작전 카드: 🛡 철벽·⚔️ 기습은 누른 뒤 내 땅을 톡, 🔭 정찰은 바로 켜짐. 한 판에 한 번씩
#   - ↺ 되돌리기, ✔ 작전 완료 (시간이 다 되면 저절로 완료)
#
# 연결: 손님은 "orders"(내 명령)만 보내고, 방장은 둘 다 모이면 "reveal"(두 명령)을 보낸다.
#       두 폰이 같은 LandRules로 똑같이 계산한다.
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const MAP_POS := Vector2(10, 120)
const MAP_SIZE := Vector2(700, 880)
const SETTINGS_PATH := "user://settings.cfg"

var practice := true
var my_side := 0
var phase := "prep"          # "prep", "waiting", "plan", "wait", "anim", "over"
var rules: LandRules
var ai: LandAI = null
var ai_level := 1
var opp_name := "상대"
var plan_left := 0.0
var _tick_sound := -1

# 내 명령 (작전 중)
var reinf := {}
var moves: Array = []
var wall := -1
var raid := -1
var scout := false
var _undo: Array = []
var _card_mode := ""
var _selected := -1
var _press_node := -1
var _press_pos := Vector2.ZERO
var _dragging := false
# 연결
var _my_orders: Dictionary = {}
var _opp_orders: Dictionary = {}
var _opp_done := false
var _clock := 0.0

# 화면 요소
var stage: Control
var view: LandView
var fx: Fx
var top_round: Label
var top_score: Label
var timer_bar: ColorRect
var timer_back: ColorRect
var info: Label
var status: Label
var banner: Label
var _stepper: Control
var _step_label: Label
var _card_buttons := {}
var _done_button: Button
var _undo_button: Button
var _overlay: Control = null


func _ready() -> void:
	practice = Net.is_practice()
	my_side = 0 if practice or Net.is_host else 1
	for id in Net.match_players:
		if id != Net.my_id():
			opp_name = Net.match_players[id]
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_level = int(cfg.get_value("land", "level", 1))
	_build_ui()
	Net.land_msg.connect(_on_msg)
	Net.player_left.connect(func(_id): _opponent_gone())
	if practice:
		_open_prep()
	else:
		phase = "waiting"
		_show_wait_overlay("상대를 기다려요…")
		if Net.is_host:
			pass   # 손님의 "hello"를 기다림
		else:
			Net.send_land("hello", {})


# ═══════════════ 화면 만들기 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#141826")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)

	_button(stage, "🏳", Rect2(6, 6, 60, 52), Color("#3a3f55"), _on_quit_pressed, 28)
	top_round = _label("", 30, Vector2(74, 4), Vector2(220, 54))
	top_score = _label("", 24, Vector2(290, 4), Vector2(424, 54), HORIZONTAL_ALIGNMENT_RIGHT)
	timer_back = ColorRect.new()
	timer_back.color = Color(1, 1, 1, 0.12)
	timer_back.position = Vector2(14, 66)
	timer_back.size = Vector2(692, 14)
	timer_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(timer_back)
	timer_bar = ColorRect.new()
	timer_bar.position = timer_back.position
	timer_bar.size = timer_back.size
	timer_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(timer_bar)
	status = _label("", 24, Vector2(14, 82), Vector2(692, 36), HORIZONTAL_ALIGNMENT_CENTER)

	view = LandView.new()
	view.position = MAP_POS
	view.size = MAP_SIZE
	view.my_side = my_side
	stage.add_child(view)
	view.anim_finished.connect(_on_anim_finished)
	view.anim_beat.connect(_on_anim_beat)

	# 안내 줄 + 고른 명령 조절(− 수 + 🗑)
	info = _label("", 25, Vector2(14, 1006), Vector2(692, 64), HORIZONTAL_ALIGNMENT_CENTER)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stepper = Control.new()
	_stepper.visible = false
	stage.add_child(_stepper)
	var cap := Label.new()
	cap.text = "보낼 병사"
	cap.position = Vector2(20, 1006)
	cap.size = Vector2(170, 66)
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", 28)
	_stepper.add_child(cap)
	_button(_stepper, "−", Rect2(190, 1008, 100, 62), Color("#3a4a78"), _step.bind(-1), 40)
	_step_label = Label.new()
	_step_label.position = Vector2(292, 1006)
	_step_label.size = Vector2(110, 66)
	_step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_step_label.add_theme_font_size_override("font_size", 40)
	_stepper.add_child(_step_label)
	_button(_stepper, "+", Rect2(404, 1008, 100, 62), Color("#3a4a78"), _step.bind(1), 40)
	_button(_stepper, "🗑", Rect2(530, 1008, 90, 62), Color("#5a3d3d"), _delete_move, 30)
	_button(_stepper, "✕", Rect2(626, 1008, 80, 62), Color("#3a3f55"), _deselect, 30)

	# 작전 카드 3장, 되돌리기, 완료
	var specs := [["wall", "🛡", "철벽"], ["raid", "⚔️", "기습"], ["scout", "🔭", "정찰"]]
	for k in range(specs.size()):
		var sp: Array = specs[k]
		var b := _button(stage, "%s\n%s" % [sp[1], sp[2]], Rect2(12 + k * 128, 1080, 120, 120), Color("#4a3d6b"), _card_pressed.bind(sp[0]), 28)
		_card_buttons[sp[0]] = b
	_undo_button = _button(stage, "↺", Rect2(398, 1080, 100, 120), Color("#3a3f55"), _undo_last, 44)
	_done_button = _button(stage, "✔ 작전\n완료", Rect2(508, 1080, 200, 120), Color("#3d6a4f"), _submit, 34)
	var legend := _label("🏰수도+3  🏘마을+1  ⛏광산+2  🏯요새+1(방어↑)  💎보물+3", 20, Vector2(10, 1210), Vector2(700, 50), HORIZONTAL_ALIGNMENT_CENTER)
	legend.modulate = Color(1, 1, 1, 0.6)

	banner = _label("", 64, Vector2(0, 420), Vector2(720, 220), HORIZONTAL_ALIGNMENT_CENTER)
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _label(text: String, font_size: int, pos: Vector2, label_size: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = label_size
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(l)
	return l


func _button(parent: Control, text: String, rect: Rect2, color: Color, callback: Callable, font_size := 34) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color
		if state == "pressed":
			s.bg_color = color.lightened(0.25)
		elif state == "disabled":
			s.bg_color = color.darkened(0.55)
		s.set_corner_radius_all(18)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b


func _overlay_panel(alpha := 0.85) -> Control:
	_close_overlay()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.05, 0.06, 0.1, alpha)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)
	return _overlay


func _overlay_label(text: String, font_size: int, y: float, h: float) -> Label:
	var l := Label.new()
	l.text = text
	l.position = Vector2(30, y)
	l.size = Vector2(660, h)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	_overlay.add_child(l)
	return l


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# ─── 혼자 하기 준비 화면 ───

func _open_prep() -> void:
	phase = "prep"
	_overlay_panel(0.95)
	_overlay_label("🗺️ 영토 작전", 60, 70, 100)
	_overlay_label("두 사람이 동시에 몰래 작전을 짜고,\n한꺼번에 공개해서 실행해요.", 28, 180, 100)
	var rules_text := "• 내 땅을 톡 → 증원 (땅이 많을수록 많이)\n• 내 땅에서 이웃 땅으로 끌기 → 공격·이동\n• 같은 길에서 마주 오면 길 위에서 충돌!\n• 지키는 쪽은 방어 배수 (🏯요새가 가장 단단)\n• 상대 땅 병사는 붙어 있을 때만 보여요\n• 🏰 상대 수도를 점령하면 승리\n   (12라운드가 끝나면 땅이 많은 쪽)"
	var l := _overlay_label(rules_text, 27, 290, 330)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_overlay_label("상대 세기", 30, 650, 50)
	for k in range(LandAI.LEVELS.size()):
		var b := _button(_overlay, "🤖 " + LandAI.LEVELS[k]["name"], Rect2(40 + k * 220, 710, 200, 100), Color("#3a4a78"), _set_level.bind(k), 30)
		b.modulate = Color.WHITE if k == ai_level else Color(1, 1, 1, 0.45)
	_button(_overlay, "▶ 시작!", Rect2(40, 860, 640, 150), Color("#3d6a4f"), _start_practice, 48)
	_button(_overlay, "나가기", Rect2(40, 1040, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


func _set_level(k: int) -> void:
	ai_level = k
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("land", "level", k)
	cfg.save(SETTINGS_PATH)
	Sfx.play("move")
	_open_prep()


func _start_practice() -> void:
	var seed_value := randi()
	ai = LandAI.new()
	ai.setup(1, ai_level, seed_value + 3)
	_start_match(seed_value)


func _show_wait_overlay(text: String) -> void:
	_overlay_panel(0.9)
	_overlay_label("🗺️ 영토 작전", 60, 300, 100)
	_overlay_label(text, 34, 460, 100)
	_button(_overlay, "나가기", Rect2(40, 1040, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


# 새 판 시작
func _start_match(seed_value: int) -> void:
	_close_overlay()
	_opp_orders = {}
	_opp_done = false
	rules = LandRules.new()
	rules.setup(seed_value)
	view.rules = rules
	Sfx.play("level")
	_begin_plan()


# ═══════════════ 작전 시간 ═══════════════

func _begin_plan() -> void:
	phase = "plan"
	plan_left = LandRules.PLAN_TIME
	_tick_sound = -1
	reinf = {}
	moves = []
	wall = -1
	raid = -1
	scout = false
	_undo = []
	_card_mode = ""
	_selected = -1
	_my_orders = {}
	# (상대 명령·완료 표시는 여기서 지우지 않는다: 상대가 연출을 먼저 끝내고 벌써 보냈을 수 있음)
	view.scouting = false
	_sync_view()
	_show_banner("라운드 %d" % rules.round_no + ("\n마지막 라운드!" if rules.round_no == LandRules.ROUNDS else ""), 0.9)
	_refresh()


func _process(delta: float) -> void:
	_clock += delta
	if phase == "plan":
		plan_left -= delta
		var secs := ceili(plan_left)
		if secs <= 5 and secs != _tick_sound and secs > 0:
			_tick_sound = secs
			Sfx.play("move", 1.5)
		if plan_left <= 0.0:
			_submit()
	_update_timer()


func _update_timer() -> void:
	var k := clampf(plan_left / LandRules.PLAN_TIME, 0.0, 1.0) if phase == "plan" else 0.0
	timer_bar.size.x = timer_back.size.x * k
	timer_bar.color = Color("#2fbf71").lerp(Color("#e63946"), 1.0 - k) if k > 0.0 else Color(0, 0, 0, 0)


func _reinf_used() -> int:
	var s := 0
	for i in reinf:
		s += int(reinf[i])
	return s


func _reinf_left() -> int:
	return rules.income(my_side) - _reinf_used()


# 이 땅에서 더 보낼 수 있는 병사
func _avail(i: int) -> int:
	var n: int = int(rules.nodes[i]["troops"]) + int(reinf.get(i, 0))
	for m in moves:
		if m[0] == i:
			n -= int(m[2])
	return n


func _sync_view() -> void:
	view.reinf = reinf
	view.moves = moves
	view.wall = wall
	view.raid = raid
	view.selected_move = _selected
	view.card_mode = _card_mode
	view.scouting = scout


func _refresh() -> void:
	_sync_view()
	top_round.text = "라운드 %d/%d" % [mini(rules.round_no, LandRules.ROUNDS), LandRules.ROUNDS]
	var enemy: String = ("🤖 " + LandAI.LEVELS[ai_level]["name"]) if practice else opp_name
	top_score.text = "🔵 나 땅%d +%d   🔴 %s 땅%d" % [rules.territory(my_side), rules.income(my_side), enemy, rules.territory(1 - my_side)]
	var planning := phase == "plan"
	_stepper.visible = planning and _selected != -1
	info.visible = not _stepper.visible
	if _stepper.visible:
		_step_label.text = str(moves[_selected][2])
	elif planning:
		if _card_mode == "wall":
			info.text = "🛡 철벽으로 지킬 내 땅을 톡 (방어 ×2)"
		elif _card_mode == "raid":
			info.text = "⚔️ 기습할 부대가 나갈 내 땅을 톡 (공격 ×1.5)"
		elif _reinf_left() > 0:
			info.text = "증원 %d명 남음 · 내 땅을 톡! · 끌어서 공격·이동" % _reinf_left()
		else:
			info.text = "끌어서 공격·이동 · 다 짰으면 ✔ 작전 완료"
	elif phase == "wait":
		info.text = "몰래 짠 작전을 보냈어요. 둘 다 완료하면 함께 공개!"
	elif phase == "anim":
		info.text = "두 작전이 동시에 실행되고 있어요"
	else:
		info.text = ""
	for kind in _card_buttons:
		var b: Button = _card_buttons[kind]
		var unused: bool = rules.cards[my_side][kind]
		var on: bool = (kind == "wall" and wall != -1) or (kind == "raid" and raid != -1) or (kind == "scout" and scout) or _card_mode == kind
		b.disabled = not unused or not planning
		b.modulate = Color(1, 0.9, 0.5) if on else (Color.WHITE if unused else Color(1, 1, 1, 0.35))
	_done_button.disabled = not planning
	_undo_button.disabled = not planning or _undo.is_empty()
	match phase:
		"plan":
			status.text = ("상대: ✔ 완료!" if _opp_done else "상대: 작전 짜는 중…") + "   ⏱ %d초" % ceili(maxf(plan_left, 0.0))
		"wait":
			status.text = "✔ 작전 완료 — 상대를 기다려요…"
		"anim":
			status.text = "⚔️ 작전 공개!"
		_:
			status.text = ""


func _save_undo() -> void:
	_undo.append({"reinf": reinf.duplicate(), "moves": moves.duplicate(true), "wall": wall, "raid": raid, "scout": scout})


func _undo_last() -> void:
	if _undo.is_empty() or phase != "plan":
		return
	var s: Dictionary = _undo.pop_back()
	reinf = s["reinf"]
	moves = s["moves"]
	wall = s["wall"]
	raid = s["raid"]
	scout = s["scout"]
	_selected = -1
	_card_mode = ""
	Sfx.play("rotate", 0.8)
	_refresh()


# ─── 터치 ───

func _input(event: InputEvent) -> void:
	if phase != "plan" or _overlay != null:
		return
	if event is InputEventScreenTouch and event.index == 0:
		var p: Vector2 = event.position - stage.position - MAP_POS
		if event.pressed:
			_press(p)
		else:
			_release(p)
	elif event is InputEventScreenDrag and event.index == 0:
		_move(event.position - stage.position - MAP_POS)


func _in_map(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, MAP_SIZE).has_point(p)


func _press(p: Vector2) -> void:
	_press_node = -1
	_dragging = false
	if not _in_map(p):
		return
	var k := view.move_at(p)
	if k != -1 and _card_mode == "":
		_selected = k
		Sfx.play("move", 1.2)
		_refresh()
		return
	var i := view.node_at(p)
	if i == -1:
		if _selected != -1 or _card_mode != "":
			_selected = -1
			_card_mode = ""
			_refresh()
		return
	if _card_mode != "":
		_apply_card(i)
		return
	if rules.nodes[i]["owner"] == my_side:
		_press_node = i
		_press_pos = p
	else:
		_node_info(i)


func _move(p: Vector2) -> void:
	if _press_node == -1:
		return
	if not _dragging and p.distance_to(_press_pos) > 22.0:
		_dragging = true
	if _dragging:
		view.drag_from = _press_node
		view.drag_to = p
		var j := view.node_at(p)
		view.hover = j if j != -1 and j != _press_node and rules.adjacent(_press_node, j) else -1


func _release(p: Vector2) -> void:
	if _press_node == -1:
		return
	var a := _press_node
	_press_node = -1
	view.drag_from = -1
	view.hover = -1
	if _dragging:
		_dragging = false
		var j := view.node_at(p)
		if j != -1 and j != a and rules.adjacent(a, j):
			_add_move(a, j)
		elif j != -1 and j != a:
			_toast("이웃한 땅(길로 이어진 곳)으로만 갈 수 있어요")
		return
	# 톡: 증원
	if _reinf_left() <= 0:
		_toast("증원을 다 썼어요 (↺로 되돌릴 수 있어요)")
		return
	_save_undo()
	reinf[a] = int(reinf.get(a, 0)) + 1
	_selected = -1
	Sfx.play("move", 1.0 + 0.04 * _reinf_used())
	_refresh()


func _add_move(a: int, b: int) -> void:
	var n := _avail(a)
	if n <= 0:
		_toast("보낼 병사가 없어요 (먼저 증원하거나 − 로 줄여요)")
		return
	_save_undo()
	var found := -1
	for k in range(moves.size()):
		if moves[k][0] == a and moves[k][1] == b:
			found = k
	if found == -1:
		moves.append([a, b, n])
		found = moves.size() - 1
	else:
		moves[found][2] = int(moves[found][2]) + n
	_selected = found
	Sfx.play("send", 1.2, -4.0)
	_refresh()


func _step(d: int) -> void:
	if _selected == -1 or phase != "plan":
		return
	var m: Array = moves[_selected]
	var n: int = int(m[2]) + d
	if d > 0 and _avail(m[0]) <= 0:
		_toast("더 보낼 병사가 없어요")
		return
	if n < 1:
		return
	_save_undo()
	m[2] = n
	Sfx.play("move", 1.0 + n * 0.02)
	_refresh()


func _delete_move() -> void:
	if _selected == -1:
		return
	_save_undo()
	moves.remove_at(_selected)
	_selected = -1
	Sfx.play("rotate", 0.8)
	_refresh()


func _deselect() -> void:
	_selected = -1
	_refresh()


func _node_info(i: int) -> void:
	var nd: Dictionary = rules.nodes[i]
	var t: Dictionary = LandRules.TYPES[nd["kind"]]
	var who := "중립" if nd["owner"] == -1 else ("상대" if nd["owner"] != my_side else "내")
	var troops := str(nd["troops"]) if rules.visible(my_side, i, scout) else "?"
	_toast("%s %s (%s 땅) · 병사 %s · 수입 +%d · 방어 ×%.2f" % [t["icon"], t["name"], who, troops, t["income"], rules.defense(i) / 100.0])


# ─── 작전 카드 ───

func _card_pressed(kind: String) -> void:
	if phase != "plan" or not rules.cards[my_side][kind]:
		return
	_selected = -1
	match kind:
		"scout":
			_save_undo()
			scout = not scout
			if scout:
				_toast("🔭 정찰: 상대 병사 수가 모두 보여요 (이번 라운드)")
				Sfx.play("item_get")
		"wall", "raid":
			var current := wall if kind == "wall" else raid
			if current != -1:
				_save_undo()
				if kind == "wall":
					wall = -1
				else:
					raid = -1
				_card_mode = ""
			else:
				_card_mode = "" if _card_mode == kind else kind
			Sfx.play("move", 1.3)
	_refresh()


func _apply_card(i: int) -> void:
	if rules.nodes[i]["owner"] != my_side:
		_toast("내 땅을 골라요")
		return
	_save_undo()
	if _card_mode == "wall":
		wall = i
		_toast("🛡 철벽: 이 땅의 방어 ×2 (이번 라운드)")
	else:
		raid = i
		_toast("⚔️ 기습: 이 땅에서 나가는 부대 공격 ×1.5")
	_card_mode = ""
	Sfx.play("item_use")
	_refresh()


# ═══════════════ 완료와 공개 ═══════════════

func _orders() -> Dictionary:
	var o := LandRules.empty_orders()
	for i in reinf:
		o["reinf"].append([i, reinf[i]])
	o["moves"] = moves.duplicate(true)
	o["wall"] = wall
	o["raid"] = raid
	o["scout"] = scout
	return o


func _submit() -> void:
	if phase != "plan":
		return
	_card_mode = ""
	_selected = -1
	_my_orders = _orders()
	phase = "wait"
	Sfx.play("level")
	_refresh()
	if practice:
		_run_round(_my_orders, ai.plan(rules))
	elif Net.is_host:
		Net.send_land("done", {})
		_try_reveal()
	else:
		Net.send_land("orders", {"round": rules.round_no, "o": _my_orders})


# 방장: 둘 다 모이면 공개
func _try_reveal() -> void:
	if not Net.is_host or _my_orders.is_empty() or _opp_orders.is_empty():
		return
	var o0 := _my_orders
	var o1 := _opp_orders
	Net.send_land("reveal", {"round": rules.round_no, "o0": o0, "o1": o1})
	_run_round(o0, o1)


func _run_round(o0: Dictionary, o1: Dictionary) -> void:
	phase = "anim"
	reinf = {}
	moves = []
	wall = -1
	raid = -1
	_opp_orders = {}
	_opp_done = false
	_my_orders = {}   # 지난 라운드 명령이 다음 라운드에 다시 쓰이지 않게
	_sync_view()
	var rep := rules.resolve(o0, o1)
	view.scouting = scout
	view.play_report(rep)
	_show_banner("⚔️ 작전 공개!", 0.6)
	_refresh()


func _on_anim_beat(kind: String) -> void:
	match kind:
		"reinf":
			Sfx.play("item_get", 1.0, -6.0)
		"march":
			Sfx.play("send", 0.8)
		"clash":
			Sfx.play("hit")
			_vibrate(80)
		"battle":
			Sfx.play("drop")
		"capture":
			Sfx.play("clear3")
			_vibrate(120)


func _on_anim_finished() -> void:
	if phase != "anim":
		return
	if rules.winner != -1:
		_show_result()
	else:
		_begin_plan()


func _on_msg(_id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			# 방장: 손님 화면이 준비됨 → 같이 시작
			if Net.is_host and phase == "waiting":
				var seed_value := randi()
				Net.send_land("go", {"seed": seed_value})
				_start_match(seed_value)
		"go":
			if not Net.is_host:
				_start_match(int(data["seed"]))
		"orders":
			if Net.is_host and rules != null and int(data.get("round", -1)) == rules.round_no:
				_opp_orders = data.get("o", {})
				_opp_done = true
				_refresh()
				_try_reveal()
		"done":
			_opp_done = true
			if phase == "plan":
				_refresh()
		"reveal":
			if not Net.is_host and rules != null and int(data.get("round", -1)) == rules.round_no:
				_run_round(data["o0"], data["o1"])
		"again":
			if not Net.is_host:
				_start_match(int(data["seed"]))
		"leave":
			_opponent_gone()


func _opponent_gone() -> void:
	if practice or phase == "over":
		return
	phase = "over"
	_overlay_panel()
	_overlay_label("🏆 승리!\n(상대가 나갔어요)", 60, 360, 220)
	_button(_overlay, "나가기", Rect2(40, 900, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


# ═══════════════ 알림, 끝 화면 ═══════════════

var _banner_until := 0.0


func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	_banner_until = _clock + secs
	banner.pivot_offset = banner.size / 2.0
	banner.scale = Vector2(0.5, 0.5)
	var tw := create_tween()
	tw.tween_property(banner, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(secs)
	tw.tween_callback(_clear_banner)


func _clear_banner() -> void:
	if _clock >= _banner_until - 0.01:
		banner.text = ""


func _toast(text: String) -> void:
	info.visible = true
	_stepper.visible = false
	info.text = text
	info.modulate = Color(1, 0.9, 0.55)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_callback(func():
		info.modulate = Color.WHITE
		_refresh())


func _vibrate(ms: int) -> void:
	if Config.VIBRATION and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


func _show_result() -> void:
	phase = "over"
	_refresh()
	var w := rules.winner
	var win := w == my_side
	var draw := w == 2
	Sfx.play("win" if win else ("level" if draw else "lose"))
	_overlay_panel(0.92)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 300), [Color("#ffd166"), Color("#3a86ff"), Color("#06d6a0"), Color("#ef476f")][k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if draw else "😢 패배")
	var t := _overlay_label(title, 84, 140, 140)
	t.pivot_offset = Vector2(330, 70)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var reason := "🏰 수도를 점령했어요!" if rules.end_reason == "capital" and win else ("🏰 수도를 빼앗겼어요" if rules.end_reason == "capital" else "12라운드 끝 — 땅이 많은 쪽이 승리")
	_overlay_label(reason, 32, 290, 60)
	_overlay_label("땅  나 %d  :  %d 상대\n병사  나 %d  :  %d 상대" % [rules.territory(my_side), rules.territory(1 - my_side),
			rules.total_troops(my_side), rules.total_troops(1 - my_side)], 32, 360, 110)
	# 라운드별 땅 수 그래프
	var graph := Control.new()
	graph.position = Vector2(60, 490)
	graph.size = Vector2(600, 260)
	_overlay.add_child(graph)
	graph.draw.connect(_draw_graph.bind(graph))
	graph.queue_redraw()
	var can_again: bool = practice or (Net.is_host and Net.in_room)
	if can_again:
		_button(_overlay, "🔁 한 번 더", Rect2(40, 800, 640, 140), Color("#3d6a4f"), _on_again_pressed, 44)
	else:
		_overlay_label("방장이 한 번 더를 누르기를 기다려요", 28, 820, 80)
	_button(_overlay, "나가기", Rect2(40, 970, 640, 120), Color("#5a3d3d"), _go_lobby, 38)


func _draw_graph(g: Control) -> void:
	var sz := g.size
	g.draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.06))
	var font := g.get_theme_default_font()
	g.draw_string(font, Vector2(10, 28), "라운드별 땅 수", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.7))
	var h: Array = rules.history
	if h.size() < 2:
		return
	var top := 19.0
	for side in [1 - my_side, my_side]:
		var pts := PackedVector2Array()
		for k in range(h.size()):
			var x := 20.0 + (sz.x - 40.0) * k / float(h.size() - 1)
			var y := sz.y - 20.0 - (sz.y - 60.0) * float(h[k][side]) / top
			pts.append(Vector2(x, y))
		var col := LandView.MINE if side == my_side else LandView.ENEMY
		g.draw_polyline(pts, col, 5.0, true)
		for p in pts:
			g.draw_circle(p, 5, col)


func _on_again_pressed() -> void:
	var seed_value := randi()
	if practice:
		ai = LandAI.new()
		ai.setup(1, ai_level, seed_value + 3)
	else:
		Net.send_land("again", {"seed": seed_value})
	_start_match(seed_value)


func _on_quit_pressed() -> void:
	if practice or phase == "over" or phase == "waiting":
		_go_lobby()
		return
	_overlay_panel(0.75)
	_overlay_label("그만할까요?\n(나가면 지게 돼요)", 48, 360, 200)
	_button(_overlay, "계속하기", Rect2(40, 640, 640, 140), Color("#3d6a4f"), _close_overlay, 42)
	_button(_overlay, "그만하기", Rect2(40, 810, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


# 안드로이드 뒤로 가기: 준비·기다림·끝 화면이면 나가고, 경기 중이면 "그만할까요?"(한 번 더 누르면 닫힘)
func on_back() -> void:
	if phase in ["prep", "waiting", "over"]:
		_go_lobby()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	if not practice and phase != "over":
		Net.send_land("leave", {})
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
