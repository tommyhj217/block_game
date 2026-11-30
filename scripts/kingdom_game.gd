# ⚔️ 왕국 대전 화면: 준비(덱 고르기) → 3·2·1 → 경기 → 끝 화면.
#
# 누가 계산하나
#   - 혼자 하기: 내 폰이 KingdomSim을 돌리고, 위쪽 편은 KingdomAI가 둔다.
#   - 대결: 방장 폰이 KingdomSim을 돌린다(방장 = 아래 편 0). 손님(편 1)은 카드를 놓을 때 "몇 번째 카드, 어디"만
#     방장에게 보내고, 방장이 0.1초마다 보내 주는 판 모습을 그린다. 손님 화면은 판을 180° 돌려 그린다.
#
# 화면 구성 (720x1280 무대)
#   맨 위 64px: 상대 이름·👑 | 남은 시간 | 내 👑·이름
#   가운데: 판 (KingdomView)
#   아래 230px: 카드 줄과 마나 (KingdomHand)
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const VIEW_POS := Vector2(45, 66)
const HAND_POS := Vector2(0, 1050)
const SETTINGS_PATH := "user://settings.cfg"
const SEND_EVERY := 2          # 방장: 계산 몇 걸음마다 손님에게 모습을 보낼지 (2 × 0.05초 = 0.1초)
const END_DELAY := 1.6         # 승부가 난 뒤 끝 화면까지 기다리는 시간 (폭발을 보여 주려고)
const PENDING_TIMEOUT := 0.8   # 손님: 놓은 카드의 답을 기다리는 최대 시간
const EMOTE_COOLDOWN := 2.0
const PROJ_KINDS := ["arrow", "orb", "fire", "ball"]
const KING_CODE := 100
const PRINCESS_CODE := 101

# 상태
var practice := true
var my_side := 0
var phase := "prep"            # "prep", "countdown", "play", "ending", "over"
var sim: KingdomSim = null     # 계산하는 폰(혼자 하기·방장)에만 있음
var ai: KingdomAI = null
var my_deck: Array = []
var ai_level := 1
var my_ready := false
var opp_ready := false
var opp_deck: Array = []
var opp_name := "상대"
var _acc := 0.0                # 계산 걸음을 쌓아 두는 시간
var _ticks := 0
var _outbox: Array = []        # 방장: 손님에게 보낼 사건들
var _count := 0.0              # 3·2·1 남은 시간
var _end_at := -1.0
var _clock := 0.0
var _last_state_at := 0.0      # 손님: 마지막으로 모습을 받은 시각
var _state_gap := 0.1
var _pending_at := [-1.0, -1.0, -1.0, -1.0]
var _hud := {"time_left": KingdomCards.MATCH_TIME, "time": 0.0, "overtime": false, "mana": KingdomCards.MANA_START,
		"crowns": [0, 0], "hand": [], "next": "", "winner": -1}
var _enemy_down := [false, false]   # 상대 작은 성이 부서졌는지 [판 왼쪽, 오른쪽] (놓을 수 있는 곳 계산)
var _told_double := false
var _told_overtime := false
var _told_10 := false
var _last_hit_sound := 0.0
var _emote_at := -9.0
var _result := {}

# 조작
var _drag := {}                # 끌고 있는 카드 {slot, start, moved}
var _selected := -1

# 화면 요소
var stage: Control
var view: KingdomView
var hand: KingdomHand
var fx: Fx
var top_enemy: Label
var top_me: Label
var top_time: Label
var banner: Label
var toast: Label
var _shake_power := 0.0
var _prep: Control
var _prep_tiles := {}          # 카드 이름표 → 버튼
var _prep_info: Label
var _prep_avg: Label
var _prep_go: Button
var _prep_status: Label
var _level_buttons: Array = []
var _emote_row: Control
var _overlay: Control = null
var _bubbles: Array = []       # 감정 표현 말풍선 {node, until}


# ═══════════════ 시작 ═══════════════

func _ready() -> void:
	practice = Net.is_practice()
	my_side = 0 if practice or Net.is_host else 1
	for id in Net.match_players:
		if id != Net.my_id():
			opp_name = Net.match_players[id]
	_load_settings()
	_build_ui()
	Net.kingdom_msg.connect(_on_msg)
	Net.kingdom_state.connect(_on_state)
	Net.player_left.connect(_on_player_left)
	_open_prep()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	my_deck = cfg.get_value("kingdom", "deck", KingdomCards.DEFAULT_DECK.duplicate())
	if not KingdomCards.valid_deck(my_deck):
		my_deck = KingdomCards.DEFAULT_DECK.duplicate()
	ai_level = int(cfg.get_value("kingdom", "level", 1))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("kingdom", "deck", my_deck)
	cfg.set_value("kingdom", "level", ai_level)
	cfg.save(SETTINGS_PATH)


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

	view = KingdomView.new()
	view.my_side = my_side
	view.position = VIEW_POS
	view.size = view.board_size()
	stage.add_child(view)

	# 위쪽 줄
	var top := ColorRect.new()
	top.color = Color("#1d2233")
	top.size = Vector2(720, 62)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(top)
	var quit := _button(stage, "🏳", Rect2(4, 4, 56, 54), Color("#3a3f55"), _on_quit_pressed, 28)
	quit.focus_mode = Control.FOCUS_NONE
	top_enemy = _label("", 26, Vector2(66, 0), Vector2(250, 62), HORIZONTAL_ALIGNMENT_LEFT)
	top_enemy.add_theme_color_override("font_color", KingdomView.ENEMY.lightened(0.35))
	top_time = _label("3:00", 36, Vector2(290, 0), Vector2(140, 62), HORIZONTAL_ALIGNMENT_CENTER)
	top_me = _label("", 26, Vector2(430, 0), Vector2(282, 62), HORIZONTAL_ALIGNMENT_RIGHT)
	top_me.add_theme_color_override("font_color", KingdomView.MINE.lightened(0.35))

	hand = KingdomHand.new()
	hand.position = HAND_POS
	hand.size = Vector2(720, 230)
	stage.add_child(hand)

	# 감정 표현 버튼과 고르는 줄
	_button(stage, "😀", Rect2(652, 972, 62, 62), Color(0.1, 0.12, 0.2, 0.75), _toggle_emotes, 32)
	_emote_row = Control.new()
	_emote_row.visible = false
	stage.add_child(_emote_row)
	for k in range(KingdomCards.EMOTES.size()):
		var e: String = KingdomCards.EMOTES[k]
		_button(_emote_row, e, Rect2(652, 900 - k * 70, 62, 62), Color(0.1, 0.12, 0.2, 0.85), _send_emote.bind(e), 32)

	banner = _label("", 64, Vector2(0, 470), Vector2(720, 200), HORIZONTAL_ALIGNMENT_CENTER)
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast = _label("", 30, Vector2(0, 960), Vector2(720, 60), HORIZONTAL_ALIGNMENT_CENTER)
	toast.add_theme_color_override("font_outline_color", Color.BLACK)
	toast.add_theme_constant_override("outline_size", 10)

	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)
	_build_prep()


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
			s.bg_color = color.darkened(0.5)
		s.set_corner_radius_all(18)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b


# ─── 준비 화면: 덱 고르기, (혼자 하기면) 상대 세기, 시작/준비 ───

func _build_prep() -> void:
	_prep = ColorRect.new()
	(_prep as ColorRect).color = Color("#141826")
	_prep.size = STAGE_SIZE
	stage.add_child(_prep)
	var title := Label.new()
	title.text = "⚔️ 왕국 대전"
	title.position = Vector2(0, 14)
	title.size = Vector2(720, 80)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	_prep.add_child(title)
	var sub := Label.new()
	sub.text = "내 덱 8장을 골라요 (카드를 눌러 넣고 빼기)"
	sub.position = Vector2(0, 92)
	sub.size = Vector2(720, 44)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 24)
	sub.modulate = Color(1, 1, 1, 0.75)
	_prep.add_child(sub)
	# 카드 13장: 4줄 × 4칸 (마지막 줄 1장)
	for k in range(KingdomCards.ORDER.size()):
		var id: String = KingdomCards.ORDER[k]
		var c: Dictionary = KingdomCards.CARDS[id]
		var r := Rect2(30 + (k % 4) * 168, 146 + (k / 4) * 168, 156, 156)
		var b := _button(_prep, "", r, KingdomHand.KIND_COLORS[c["kind"]], _toggle_card.bind(id))
		var icon := Label.new()
		icon.text = c["icon"]
		icon.position = Vector2(0, 14)
		icon.size = Vector2(156, 80)
		icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon.add_theme_font_size_override("font_size", 58)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(icon)
		var nm := Label.new()
		nm.text = c["name"]
		nm.position = Vector2(0, 104)
		nm.size = Vector2(156, 40)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.add_theme_font_size_override("font_size", 24)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(nm)
		var cost := Label.new()
		cost.text = str(c["cost"])
		cost.position = Vector2(6, 4)
		cost.size = Vector2(40, 40)
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost.add_theme_font_size_override("font_size", 26)
		cost.add_theme_color_override("font_color", KingdomHand.MANA_COLOR.lightened(0.45))
		cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(cost)
		var check := Label.new()
		check.name = "check"
		check.text = "✔"
		check.position = Vector2(112, 4)
		check.size = Vector2(40, 40)
		check.add_theme_font_size_override("font_size", 28)
		check.add_theme_color_override("font_color", Color("#ffd166"))
		check.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(check)
		_prep_tiles[id] = b
	_prep_info = Label.new()
	_prep_info.position = Vector2(20, 822)
	_prep_info.size = Vector2(680, 70)
	_prep_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prep_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prep_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prep_info.add_theme_font_size_override("font_size", 24)
	_prep_info.add_theme_color_override("font_color", Color("#ffe8a3"))
	_prep.add_child(_prep_info)
	_prep_avg = Label.new()
	_prep_avg.position = Vector2(20, 888)
	_prep_avg.size = Vector2(680, 40)
	_prep_avg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prep_avg.add_theme_font_size_override("font_size", 24)
	_prep.add_child(_prep_avg)
	if practice:
		for k in range(KingdomCards.AI_LEVELS.size()):
			var lv: Dictionary = KingdomCards.AI_LEVELS[k]
			var b := _button(_prep, "🤖 " + lv["name"], Rect2(30 + k * 224, 940, 212, 96), Color("#3a4a78"), _set_level.bind(k), 30)
			_level_buttons.append(b)
	_prep_status = Label.new()
	_prep_status.position = Vector2(20, 940)
	_prep_status.size = Vector2(680, 96)
	_prep_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prep_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prep_status.add_theme_font_size_override("font_size", 28)
	_prep_status.visible = not practice
	_prep.add_child(_prep_status)
	_prep_go = _button(_prep, "", Rect2(30, 1056, 500, 150), Color("#3d6a4f"), _on_go_pressed, 44)
	_button(_prep, "나가기", Rect2(546, 1056, 144, 150), Color("#5a3d3d"), _go_lobby, 30)


func _open_prep() -> void:
	phase = "prep"
	my_ready = false
	opp_ready = false
	_prep.visible = true
	_prep_info.text = "카드를 누르면 설명이 나와요"
	_refresh_prep()


func _refresh_prep() -> void:
	for id in _prep_tiles:
		var b: Button = _prep_tiles[id]
		var on := my_deck.has(id)
		b.modulate = Color.WHITE if on else Color(1, 1, 1, 0.45)
		b.get_node("check").visible = on
		var s := StyleBoxFlat.new()
		s.bg_color = KingdomHand.KIND_COLORS[KingdomCards.CARDS[id]["kind"]]
		s.set_corner_radius_all(18)
		s.border_color = Color("#ffd166") if on else Color(0, 0, 0, 0)
		s.set_border_width_all(5 if on else 0)
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_stylebox_override("hover", s)
	var total := 0.0
	for id in my_deck:
		total += KingdomCards.CARDS[id]["cost"]
	var avg := total / maxf(1.0, my_deck.size())
	_prep_avg.text = "덱 %d/8장 · 평균 마나 %.1f" % [my_deck.size(), avg]
	for k in range(_level_buttons.size()):
		var b: Button = _level_buttons[k]
		b.modulate = Color.WHITE if k == ai_level else Color(1, 1, 1, 0.45)
	var full := my_deck.size() == KingdomCards.DECK_SIZE
	_prep_go.disabled = not full or my_ready
	if practice:
		_prep_go.text = "⚔️ 시작!" if full else "8장을 골라요"
	else:
		_prep_go.text = ("준비 완료 ✔" if my_ready else "⚔️ 준비!") if full else "8장을 골라요"
		var mine := "✔ 나 준비 완료" if my_ready else "나: 덱 고르는 중"
		var theirs := "✔ %s 준비 완료" % opp_name if opp_ready else "%s: 덱 고르는 중…" % opp_name
		_prep_status.text = mine + "\n" + theirs


func _toggle_card(id: String) -> void:
	if my_ready:
		return
	var c: Dictionary = KingdomCards.CARDS[id]
	_prep_info.text = "%s %s · 마나 %d · %s" % [c["icon"], c["name"], c["cost"], c["desc"]]
	if my_deck.has(id):
		my_deck.erase(id)
	elif my_deck.size() < KingdomCards.DECK_SIZE:
		my_deck.append(id)
	else:
		_prep_info.text += "\n(덱이 꽉 찼어요. 먼저 뺄 카드를 눌러요)"
	Sfx.play("move")
	_save_settings()
	_refresh_prep()


func _set_level(k: int) -> void:
	ai_level = k
	Sfx.play("move")
	_save_settings()
	_refresh_prep()


func _on_go_pressed() -> void:
	if my_deck.size() != KingdomCards.DECK_SIZE:
		return
	Sfx.play("level")
	if practice:
		_begin(randi(), my_deck, [])
		return
	my_ready = true
	Net.send_kingdom("ready", {"deck": my_deck})
	_refresh_prep()
	_try_host_start()


func _try_host_start() -> void:
	if Net.is_host and my_ready and opp_ready:
		var seed_value := randi()
		Net.send_kingdom("start", {"seed": seed_value, "deck0": my_deck, "deck1": opp_deck})
		_begin(seed_value, my_deck, opp_deck)


# 경기 시작 (3·2·1부터)
func _begin(seed_value: int, deck0: Array, deck1: Array) -> void:
	_prep.visible = false
	_close_overlay()
	phase = "countdown"
	_count = 3.0
	_acc = 0.0
	_ticks = 0
	_end_at = -1.0
	_told_double = false
	_told_overtime = false
	_told_10 = false
	_outbox.clear()
	_enemy_down = [false, false]
	_selected = -1
	_drag = {}
	_result = {}
	view.reset()
	if practice or Net.is_host:
		sim = KingdomSim.new()
		if practice:
			ai = KingdomAI.new()
			ai.setup(1, ai_level, seed_value + 7)
			deck1 = ai.pick_deck()
		sim.setup(seed_value, deck0, deck1)
		_push_local_state()
	else:
		sim = null
	_update_hud()


# ═══════════════ 흐름 ═══════════════

func _process(delta: float) -> void:
	_clock += delta
	_update_shake(delta)
	_update_bubbles()
	match phase:
		"countdown":
			var before := ceili(_count)
			_count -= delta
			if _count > 0.0:
				banner.text = str(ceili(_count))
				if ceili(_count) != before:
					Sfx.play("move", 1.4)
			else:
				phase = "play"
				_show_banner("⚔️ 싸워라!", 0.9)
				Sfx.play("level")
		"play", "ending":
			if sim != null:
				_run_sim(delta)
			if phase == "ending" and _clock >= _end_at:
				_show_result()
	# 손님: 답이 너무 늦으면 기다림 표시를 푼다
	for i in range(4):
		if _pending_at[i] >= 0.0 and _clock - _pending_at[i] > PENDING_TIMEOUT:
			_pending_at[i] = -1.0
			hand.pending[i] = false
	if phase != "prep":
		_update_hud()


# 계산하는 폰: TICK마다 한 걸음
func _run_sim(delta: float) -> void:
	_acc += delta
	var steps := 0
	while _acc >= KingdomCards.TICK and steps < 4:   # 폰이 잠깐 멈췄다 와도 한 번에 너무 많이 돌리지 않게
		_acc -= KingdomCards.TICK
		steps += 1
		if ai != null and phase == "play":
			ai.think(sim, KingdomCards.TICK)
		sim.step()
		_ticks += 1
		var evs := sim.events.duplicate()
		sim.events.clear()
		for e in evs:
			_on_event(e)
		if not practice:
			_outbox.append_array(evs)
			if _ticks % SEND_EVERY == 0:
				Net.send_kingdom_state(_encode_state())
				_outbox.clear()
		_push_local_state()
	if _acc > KingdomCards.TICK * 4:
		_acc = 0.0


func _push_local_state() -> void:
	var units := []
	for u in sim.units:
		units.append({"id": u.id, "card": u.card, "side": u.side, "x": u.pos.x, "y": u.pos.y, "hp": u.hp, "max": u.max_hp,
				"air": u.air, "dep": u.deploy > 0.0, "frz": u.frozen > 0.0, "face": u.facing, "sw": u.swing,
				"tower": u.tower, "awake": u.awake})
	var proj := []
	for p in sim.projectiles:
		proj.append({"k": p["kind"], "x": p["pos"].x, "y": p["pos"].y})
	view.push_state({"units": units, "proj": proj}, KingdomCards.TICK)
	_hud["time"] = sim.time
	_hud["time_left"] = sim.time_left()
	_hud["overtime"] = sim.overtime
	_hud["mana"] = sim.mana[my_side]
	_hud["crowns"] = sim.crowns.duplicate()
	_hud["hand"] = sim.hands[my_side].duplicate()
	_hud["next"] = sim.next_card(my_side)
	_hud["winner"] = sim.winner
	_enemy_down = [sim._princess_down(1 - my_side, 0), sim._princess_down(1 - my_side, 1)]


# 사건 하나 → 연출·소리
func _on_event(e: Dictionary) -> void:
	view.handle_event(e)
	match e["t"]:
		"play":
			Sfx.play("drop" if e["side"] == my_side else "rotate", 1.0, -4.0)
		"cast":
			Sfx.play("send", 0.8)
		"spell":
			Sfx.play("drop", 0.8)
			if e["card"] == "fireball":
				_shake(6.0)
		"hit":
			if _clock - _last_hit_sound > 0.09:
				_last_hit_sound = _clock
				Sfx.play("move", randf_range(0.5, 0.7), -10.0)
		"die":
			Sfx.play("clear1", randf_range(0.6, 0.8), -12.0)
		"tower_down":
			_on_tower_down(e)
		"end":
			if phase == "play":
				phase = "ending"
				_end_at = _clock + END_DELAY
				if not practice and Net.is_host:
					Net.send_kingdom("end", _end_info())


func _on_tower_down(e: Dictionary) -> void:
	var lost_side: int = e["side"]
	Sfx.play("hit")
	_shake(16.0 if e["kind"] == "king" else 11.0)
	_vibrate(160)
	var from: Vector2 = VIEW_POS + view.to_screen(e["pos"])
	fx.burst(from, Color("#ffd166"), 30, 520.0, 10.0)
	fx.burst(from, Color("#9a9ca8"), 20, 380.0, 12.0)
	# 👑가 딴 쪽의 점수로 날아간다
	var to := Vector2(600, 30) if lost_side != my_side else Vector2(150, 30)
	fx.shoot(from, to, Color("#ffd166"), "👑", 0.7)
	if lost_side == my_side:
		_toast("내 성이 부서졌어요!", Color("#ff8a8a"))
	else:
		_toast("👑 성을 부쉈어요!", Color("#ffd166"))
		if practice and ai != null and randf() < 0.6:
			_show_bubble(1 - my_side, ["😱", "😤"][randi() % 2])
	if practice and ai != null and lost_side == my_side and randf() < 0.5:
		_show_bubble(1 - my_side, "😂")


func _end_info() -> Dictionary:
	return {"winner": sim.winner, "crowns": sim.crowns.duplicate(), "stats": sim.stats.duplicate(true)}


# ═══════════════ 위쪽 줄, 알림 ═══════════════

func _update_hud() -> void:
	var left: float = _hud["time_left"]
	var secs := int(ceil(left))
	top_time.text = "%d:%02d" % [secs / 60, secs % 60]
	var ot: bool = _hud["overtime"]
	var t: float = _hud["time"]
	var urgent := (left <= 10.0 and phase == "play") or ot
	top_time.add_theme_color_override("font_color", Color("#ff8a8a") if urgent else (Color("#e9b6ff") if t >= KingdomCards.DOUBLE_AT else Color.WHITE))
	var cr: Array = _hud["crowns"]
	var enemy_name: String = ("🤖 " + KingdomCards.AI_LEVELS[ai_level]["name"]) if practice else opp_name
	top_enemy.text = "%s  👑%d" % [enemy_name, cr[1 - my_side]]
	top_me.text = "👑%d  나" % cr[my_side]
	hand.mana = _hud["mana"]
	if not _hud["hand"].is_empty():
		hand.set_cards(_hud["hand"], _hud["next"])
	hand.selected = _selected
	hand.dragging = int(_drag.get("slot", -1)) if _drag.get("moved", false) else -1
	# 카드를 톡 들어 올려 두면 놓을 수 있는 곳을 보여 준다
	if _drag.is_empty():
		var sel_card: String = hand.cards[_selected] if _selected >= 0 else ""
		view.show_zones = sel_card != "" and KingdomCards.CARDS[sel_card]["kind"] != "spell" and phase == "play"
		if view.show_zones:
			view.zones = KingdomSim.rects_for(my_side, _enemy_down)
	if phase == "play":
		if not _told_double and t >= KingdomCards.DOUBLE_AT:
			_told_double = true
			_show_banner("⏰ 1분 남음!\n마나 2배", 1.6)
			Sfx.play("level", 0.8)
		if not _told_overtime and ot:
			_told_overtime = true
			_show_banner("🔥 연장전!\n먼저 부수면 승리", 1.8)
			Sfx.play("danger")
		if not _told_10 and left <= 10.0 and left > 0.0 and not ot:
			_told_10 = true
			_toast("10초 남았어요!", Color("#ff8a8a"))


var _banner_until := 0.0


func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	_banner_until = _clock + secs
	banner.scale = Vector2.ONE
	banner.pivot_offset = banner.size / 2.0
	var tw := create_tween()
	banner.scale = Vector2(0.5, 0.5)
	tw.tween_property(banner, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(secs)
	tw.tween_callback(_clear_banner)


func _clear_banner() -> void:
	# 그사이 새 알림이 떴으면 지우지 않는다
	if _clock >= _banner_until - 0.01:
		banner.text = ""


func _toast(text: String, color := Color.WHITE) -> void:
	toast.text = text
	toast.add_theme_color_override("font_color", color)
	toast.modulate = Color.WHITE
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(toast, "modulate", Color(1, 1, 1, 0), 0.4)


func _shake(power: float) -> void:
	_shake_power = maxf(_shake_power, power)


func _update_shake(delta: float) -> void:
	if _shake_power <= 0.2:
		view.position = VIEW_POS
		_shake_power = 0.0
		return
	view.position = VIEW_POS + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake_power
	_shake_power = lerpf(_shake_power, 0.0, minf(1.0, delta * 9.0))


func _vibrate(ms: int) -> void:
	if Config.VIBRATION and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


# ═══════════════ 조작: 끌어 놓기, 톡톡 놓기 ═══════════════

func _input(event: InputEvent) -> void:
	if phase != "play" or _overlay != null:
		return
	var pos := Vector2(-1, -1)
	if event is InputEventScreenTouch and event.index == 0:
		pos = event.position - stage.position
		if event.pressed:
			_press(pos)
		else:
			_release(pos)
	elif event is InputEventScreenDrag and event.index == 0:
		pos = event.position - stage.position
		_move(pos)


func _in_arena(p: Vector2) -> bool:
	return Rect2(VIEW_POS, view.board_size()).has_point(p)


func _press(p: Vector2) -> void:
	# 😀 감정 표현 버튼 자리는 판이 아니라 버튼이 받는다
	if Rect2(640, 960, 80, 80).has_point(p) or (_emote_row.visible and Rect2(640, 660, 80, 310).has_point(p)):
		return
	var slot := hand.slot_at(p - HAND_POS)
	if slot != -1:
		_drag = {"slot": slot, "start": p, "moved": false}
		return
	if _selected != -1 and _in_arena(p):
		_try_deploy(_selected, view.to_world(p - VIEW_POS))


func _move(p: Vector2) -> void:
	if _drag.is_empty():
		return
	var slot: int = _drag["slot"]
	if p.distance_to(_drag["start"]) > 18.0:
		_drag["moved"] = true
	if not _drag["moved"]:
		return
	var card_id: String = hand.cards[slot]
	if card_id == "":
		return
	if p.y < HAND_POS.y - 6.0:
		# 판 위: 손가락보다 조금 위에 놓일 자리를 보여 준다 (손가락에 가려지지 않게)
		var world := view.to_world(p - VIEW_POS + Vector2(0, -36))
		var spell: bool = KingdomCards.CARDS[card_id]["kind"] == "spell"
		var placed := _clamp_deploy(card_id, world)
		view.ghost = {"card": card_id, "pos": placed, "ok": _hud["mana"] >= KingdomCards.CARDS[card_id]["cost"]}
		view.show_zones = not spell
		view.zones = KingdomSim.rects_for(my_side, _enemy_down)
	else:
		view.ghost = {}
		view.show_zones = false


func _release(p: Vector2) -> void:
	if _drag.is_empty():
		return
	var slot: int = _drag["slot"]
	var moved: bool = _drag["moved"]
	var ghost := view.ghost
	_drag = {}
	view.ghost = {}
	view.show_zones = false
	if moved and not ghost.is_empty():
		_try_deploy(slot, ghost["pos"])
	elif not moved and hand.slot_at(p - HAND_POS) == slot:
		# 톡: 카드를 들어 올리기 / 내리기
		_selected = -1 if _selected == slot else slot
		Sfx.play("move", 1.2)
		if _selected != -1 and _hud["mana"] < KingdomCards.CARDS[hand.cards[slot]]["cost"]:
			_toast("마나가 모이면 놓을 수 있어요", Color("#e9b6ff"))


func _clamp_deploy(card_id: String, world: Vector2) -> Vector2:
	if KingdomCards.CARDS[card_id]["kind"] == "spell":
		return Vector2(clampf(world.x, 0, KingdomCards.W), clampf(world.y, 0, KingdomCards.H))
	var best := world
	var best_d := INF
	for r in KingdomSim.rects_for(my_side, _enemy_down):
		var rr: Rect2 = r
		var q := Vector2(clampf(world.x, rr.position.x, rr.end.x), clampf(world.y, rr.position.y, rr.end.y))
		var d := q.distance_squared_to(world)
		if d < best_d:
			best_d = d
			best = q
	return best


func _try_deploy(slot: int, world: Vector2) -> void:
	var card_id: String = hand.cards[slot]
	if card_id == "" or hand.pending[slot]:
		return
	var cost: int = KingdomCards.CARDS[card_id]["cost"]
	var mana: float = _hud["mana"]
	if mana < cost:
		hand.shake(slot)
		_toast("마나가 모자라요 (%d/%d)" % [int(mana), cost], Color("#e9b6ff"))
		Sfx.play("danger")
		return
	world = _clamp_deploy(card_id, world)
	_selected = -1
	if sim != null:
		sim.play(my_side, slot, world)
	else:
		Net.send_kingdom("play", {"slot": slot, "card": card_id, "x": world.x, "y": world.y})
		hand.pending[slot] = true
		_pending_at[slot] = _clock
		view.mark_pending(world)
		Sfx.play("drop", 1.0, -4.0)


# ═══════════════ 감정 표현 ═══════════════

func _toggle_emotes() -> void:
	_emote_row.visible = not _emote_row.visible


func _send_emote(e: String) -> void:
	_emote_row.visible = false
	if _clock - _emote_at < EMOTE_COOLDOWN:
		return
	_emote_at = _clock
	_show_bubble(my_side, e)
	if not practice:
		Net.send_kingdom("emote", {"e": e})
	elif ai != null and randf() < 0.5:
		# 혼자 하기: 가끔 AI도 답한다
		get_tree().create_timer(0.8).timeout.connect(func(): _show_bubble(1 - my_side, KingdomCards.EMOTES[randi() % 4]))


func _show_bubble(side: int, e: String) -> void:
	var b := Label.new()
	b.text = e
	b.add_theme_font_size_override("font_size", 64)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.92)
	sb.set_corner_radius_all(26)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	b.add_theme_stylebox_override("normal", sb)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(b)
	var at := VIEW_POS + view.tower_screen_pos(side, "king")
	b.position = at + (Vector2(40, -150) if side == my_side else Vector2(40, 40))
	b.pivot_offset = Vector2(50, 50)
	b.scale = Vector2(0.3, 0.3)
	var tw := create_tween()
	tw.tween_property(b, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_bubbles.append({"node": b, "until": _clock + 2.0})
	Sfx.play("item_get", 1.3, -6.0)


func _update_bubbles() -> void:
	for bb in _bubbles.duplicate():
		if _clock >= bb["until"]:
			(bb["node"] as Node).queue_free()
			_bubbles.erase(bb)


# ═══════════════ 연결 (손님·방장) ═══════════════

# 방장 → 손님 판 모습: [머리, 손님 손, 병사들, 날아가는 것, 사건들]
func _encode_state() -> Array:
	var head := PackedFloat32Array([sim.time, sim.time_left(), 1.0 if sim.overtime else 0.0,
			sim.mana[0], sim.mana[1], sim.crowns[0], sim.crowns[1], sim.winner])
	var hand1 := PackedInt32Array()
	for id in sim.hands[1]:
		hand1.append(KingdomCards.index_of(id))
	hand1.append(KingdomCards.index_of(sim.next_card(1)))
	var units := PackedFloat32Array()
	for u in sim.units:
		var code := KingdomCards.index_of(u.card)
		if u.tower == "king":
			code = KING_CODE
		elif u.tower == "princess":
			code = PRINCESS_CODE
		var flags := (1 if u.air else 0) | (2 if u.deploy > 0.0 else 0) | (4 if u.frozen > 0.0 else 0) | (8 if u.awake else 0)
		units.append_array(PackedFloat32Array([u.id, code, u.side, u.pos.x, u.pos.y, u.hp, u.max_hp, flags, u.facing, u.swing]))
	var proj := PackedFloat32Array()
	for p in sim.projectiles:
		proj.append_array(PackedFloat32Array([PROJ_KINDS.find(p["kind"]), p["pos"].x, p["pos"].y]))
	return [head, hand1, units, proj, _outbox.duplicate()]


func _on_state(state: Array) -> void:
	if Net.is_host or practice or state.size() < 5:
		return
	if phase != "play" and phase != "ending" and phase != "countdown":
		return
	var head: PackedFloat32Array = state[0]
	var hand1: PackedInt32Array = state[1]
	var raw: PackedFloat32Array = state[2]
	var praw: PackedFloat32Array = state[3]
	var evs: Array = state[4]
	if phase == "countdown":
		phase = "play"   # 방장 쪽이 먼저 시작했으면 따라간다
	var units := []
	var left_alive := false
	var right_alive := false
	for k in range(0, raw.size(), 10):
		var code := int(raw[k + 1])
		var tower := ""
		var card := ""
		if code == KING_CODE:
			tower = "king"
			card = "king"
		elif code == PRINCESS_CODE:
			tower = "princess"
			card = "princess"
		else:
			card = KingdomCards.ORDER[code] if code >= 0 and code < KingdomCards.ORDER.size() else ""
		var flags := int(raw[k + 7])
		var side := int(raw[k + 2])
		units.append({"id": int(raw[k]), "card": card, "side": side, "x": raw[k + 3], "y": raw[k + 4],
				"hp": raw[k + 5], "max": raw[k + 6], "air": flags & 1 != 0, "dep": flags & 2 != 0,
				"frz": flags & 4 != 0, "awake": flags & 8 != 0, "face": raw[k + 8], "sw": int(raw[k + 9]), "tower": tower})
		if tower == "princess" and side != my_side:
			if raw[k + 3] < KingdomCards.W / 2.0:
				left_alive = true
			else:
				right_alive = true
	var proj := []
	for k in range(0, praw.size(), 3):
		var kind_i := int(praw[k])
		proj.append({"k": PROJ_KINDS[kind_i] if kind_i >= 0 and kind_i < PROJ_KINDS.size() else "arrow", "x": praw[k + 1], "y": praw[k + 2]})
	var gap := _clock - _last_state_at
	_last_state_at = _clock
	_state_gap = lerpf(_state_gap, clampf(gap, 0.05, 0.25), 0.3)
	view.push_state({"units": units, "proj": proj}, _state_gap)
	_enemy_down = [not left_alive, not right_alive]
	_hud["time"] = head[0]
	_hud["time_left"] = head[1]
	_hud["overtime"] = head[2] > 0.5
	_hud["mana"] = head[3 + my_side]
	_hud["crowns"] = [int(head[5]), int(head[6])]
	_hud["winner"] = int(head[7])
	var new_hand := []
	for k in range(4):
		new_hand.append(KingdomCards.ORDER[hand1[k]] if hand1[k] >= 0 else "")
	# 카드가 바뀐 칸은 기다림 표시를 푼다
	for k in range(4):
		if _hud["hand"].size() == 4 and new_hand[k] != _hud["hand"][k]:
			hand.pending[k] = false
			_pending_at[k] = -1.0
	_hud["hand"] = new_hand
	_hud["next"] = KingdomCards.ORDER[hand1[4]] if hand1[4] >= 0 else ""
	for e in evs:
		_on_event(e)


func _on_msg(_id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"ready":
			opp_ready = true
			opp_deck = data.get("deck", [])
			if not KingdomCards.valid_deck(opp_deck):
				opp_deck = KingdomCards.DEFAULT_DECK.duplicate()
			if phase == "prep":
				_refresh_prep()
			_try_host_start()
		"start":
			if not Net.is_host:
				_begin(int(data["seed"]), data["deck0"], data["deck1"])
		"play":
			# 방장: 손님이 카드를 놓음. 손에 그 카드가 그대로 있을 때만 (늦게 온 중복 방지)
			if sim != null and Net.is_host and phase == "play":
				var slot := int(data.get("slot", -1))
				if slot >= 0 and slot < 4 and sim.hands[1][slot] == data.get("card", ""):
					sim.play(1, slot, Vector2(float(data["x"]), float(data["y"])))
		"emote":
			_show_bubble(1 - my_side, String(data.get("e", "👍")))
		"end":
			if not Net.is_host:
				_result = data
				if phase != "over":
					phase = "ending"
					_end_at = _clock + END_DELAY * 0.6
		"again":
			if not Net.is_host:
				_open_prep_from_result()
		"leave":
			_opponent_gone()


func _on_player_left(_id: int) -> void:
	if not practice:
		_opponent_gone()


func _opponent_gone() -> void:
	if phase == "over" or phase == "prep":
		if phase == "prep":
			_prep_status.text = "상대가 나갔어요"
		return
	_result = {"winner": my_side, "crowns": _hud["crowns"], "stats": [], "gone": true}
	sim = null
	_show_result()


# ═══════════════ 끝 화면 ═══════════════

func _show_result() -> void:
	if phase == "over":
		return
	phase = "over"
	banner.text = ""
	if _result.is_empty() and sim != null:
		_result = _end_info()
	var w := int(_result.get("winner", -1))
	var cr: Array = _result.get("crowns", [0, 0])
	var win := w == my_side
	var draw := w == 2
	if win:
		Sfx.play("win")
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 400), [Color("#ffd166"), Color("#3a86ff"), Color("#06d6a0"), Color("#ef476f")][k], 24, 600.0, 10.0)
	elif not draw:
		Sfx.play("lose")
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0, 0, 0, 0.72)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)   # 색종이 조각이 끝 화면 위에 보이게
	var title := "🏆 승리!" if win else ("🤝 무승부" if draw else "😢 패배")
	if _result.get("gone", false):
		title = "🏆 승리!\n(상대가 나갔어요)"
	var t := Label.new()
	t.text = title
	t.position = Vector2(0, 250)
	t.size = Vector2(720, 200)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 84 if not _result.get("gone", false) else 60)
	t.add_theme_color_override("font_outline_color", Color.BLACK)
	t.add_theme_constant_override("outline_size", 16)
	_overlay.add_child(t)
	t.pivot_offset = Vector2(360, 100)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var crowns := Label.new()
	crowns.text = "나  👑 %d   :   %d 👑  상대" % [int(cr[my_side]), int(cr[1 - my_side])]
	crowns.position = Vector2(0, 470)
	crowns.size = Vector2(720, 80)
	crowns.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crowns.add_theme_font_size_override("font_size", 40)
	_overlay.add_child(crowns)
	var st: Array = _result.get("stats", [])
	if st.size() == 2:
		var mine: Dictionary = st[my_side]
		var theirs: Dictionary = st[1 - my_side]
		var info := Label.new()
		info.text = "낸 카드  %d장  :  %d장\n성에 준 피해  %d  :  %d" % [mine["cards"], theirs["cards"], int(mine["tower_dmg"]), int(theirs["tower_dmg"])]
		info.position = Vector2(0, 560)
		info.size = Vector2(720, 120)
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		info.add_theme_font_size_override("font_size", 30)
		info.modulate = Color(1, 1, 1, 0.85)
		_overlay.add_child(info)
	var can_again: bool = practice or (Net.is_host and Net.in_room and not _result.get("gone", false))
	if can_again:
		_button(_overlay, "🔁 한 번 더", Rect2(60, 760, 600, 150), Color("#3d6a4f"), _on_again_pressed, 44)
	elif not practice and not _result.get("gone", false):
		var wait := Label.new()
		wait.text = "방장이 한 번 더를 누르기를 기다려요"
		wait.position = Vector2(0, 790)
		wait.size = Vector2(720, 80)
		wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wait.add_theme_font_size_override("font_size", 28)
		_overlay.add_child(wait)
	_button(_overlay, "나가기", Rect2(60, 940, 600, 130), Color("#5a3d3d"), _go_lobby, 40)


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


func _on_again_pressed() -> void:
	if not practice:
		Net.send_kingdom("again", {})
	_open_prep_from_result()


func _open_prep_from_result() -> void:
	_close_overlay()
	sim = null
	ai = null
	_open_prep()


func _on_quit_pressed() -> void:
	if phase == "prep" or phase == "over" or practice:
		_go_lobby()
		return
	# 대결 중: 한 번 더 물어본다 (나가면 지게 됨)
	if _overlay != null:
		return
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0, 0, 0, 0.7)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	var l := Label.new()
	l.text = "그만할까요?\n(나가면 지게 돼요)"
	l.position = Vector2(0, 380)
	l.size = Vector2(720, 200)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 48)
	_overlay.add_child(l)
	_button(_overlay, "계속하기", Rect2(60, 640, 600, 140), Color("#3d6a4f"), _close_overlay, 42)
	_button(_overlay, "그만하기", Rect2(60, 810, 600, 130), Color("#5a3d3d"), _go_lobby, 40)


# 안드로이드 뒤로 가기: 준비·끝 화면이면 나가고, 경기 중이면 "그만할까요?"(한 번 더 누르면 닫힘)
func on_back() -> void:
	if phase == "prep" or phase == "over":
		_go_lobby()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	if not practice and phase != "over":
		Net.send_kingdom("leave", {})
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
