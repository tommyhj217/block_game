# 🛡️ 전술 대전 화면 (고급판): 부대 짜기 → 지도·배치 → 전투 → 끝. 1:1 (혼자 하기는 AI).
#
# 전투 조작
#   내 병사 톡 → 파랑 칸(이동, 경로 화살표) · 빨강 조준(공격) · 초록 조준(치료)
#   파랑 칸 톡 = 그 자리로 (확정 전이라 바꿀 수 있음)
#   빨강/초록 대상 톡 = 아래에 "전투 예상" 창 → ⚔ 공격! (또는 같은 대상을 한 번 더 톡) 으로 확정
#   ✓ 대기 = 공격 없이 확정. 적 톡 = 그 적의 위협 범위(주황 빗금). 행동 2번을 다 쓰면 저절로 차례 끝.
#
# 연결 (방장 = 심판, 편 0 / 손님 = 편 1)
#   손님 "hello" → 방장 "map"{name, seed} (방장이 지도를 바꿀 때마다) → 손님 "army" → 방장 "start"{seed, map, a0, a1, first}
#   행동: 손님 "act"{n,uid,x,y,target} → 방장 확인 → "act"{n,...} / 차례 끝: "end" → "endturn"{n}
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_POS := Vector2(24, 112)
const PANEL_Y := 990.0
const SETTINGS_PATH := "user://settings.cfg"
const BG_TOP := Color("#1b2a24")
const BG_BOTTOM := Color("#101722")
const PANEL := Color("#1f2b33")
const ACCENT := Color("#ffd166")
const CARD_PITCH := 190.0        # 부대 짜기 병사 카드 줄 간격
const PUZZLE_COLS := 5           # 문제 목록 한 줄의 단추 수
const CARD_TOP := 244.0          # 부대 짜기 병사 카드가 시작하는 높이 (위에 장군 줄·점수 줄)

var practice := true
var my_side := 0
var phase := "draft"             # "draft", "deploy", "wait", "battle", "over"
var rules := TacticsRules.new()
var ai: TacticsAI = null
var ai_level := 1
var army_kinds: Array = []
var my_general := "lion"          # 내가 고른 장군 (TacticsRules.GENERALS)
var _opp_general := "lion"        # 방장: 손님이 보낸 장군
var my_layout: Array = []
var map_name := "초원"
var map_seed := 0
var _opp_layout: Array = []
var _opp_ready := false
var _applied := 0
var _ai_wait := 0.0
var _auto_end_at := -1.0
var _clock := 0.0
var _sel := -1
var _sel_to := Vector2i(-1, -1)
var _forecast_target := -1
var _deploy_pick := -1
var _drag_idx := -1
var _drag_moved := false
var _waiting_reply := false
var _info_uid := -1               # 아래 카드에 보여 줄 병사
# 🧩 문제 풀기 (혼자 하기에서만): TacticsPuzzles.LIST의 판을 이번 차례 안에 풀기
var puzzle_mode := false
var puzzle_index := 0             # 지금 푸는 문제 (0부터)
var puzzle_done := 0              # 푼 문제 수 (이 다음 문제까지 열림)
var _puzzle_list_open := false
var _hint_step := 0               # 💡를 누른 횟수 (1: 병사 고르기, 2: 갈 칸까지)
var hint_button: Button

var stage: Control
var view: TacticsView
var hud: Control
var card: Control
var ribbon: Control
var fx: Fx
var wait_button: Button
var end_button: Button
var attack_button: Button
var cancel_button: Button
var map_row: Control
var _overlay: Control = null
var _ribbon_text := ""
var _ribbon_t := 9.0
var _draft_counts := {}
var _draft_budget: Control
var _draft_next: Button
var _draft_count_labels := {}


func _ready() -> void:
	practice = Net.is_practice()
	my_side = 0 if practice or Net.is_host else 1
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_level = int(cfg.get_value("tactics", "level", 1))
	map_name = String(cfg.get_value("tactics", "map", "초원"))
	if not TacticsRules.MAP_ORDER.has(map_name):
		map_name = "초원"
	my_general = String(cfg.get_value("tactics", "general", "lion"))
	if not TacticsRules.valid_general(my_general):
		my_general = "lion"
	army_kinds = cfg.get_value("tactics", "army", TacticsRules.PRESETS["균형"].duplicate())
	for k in army_kinds:
		if not TacticsRules.UNITS.has(k):
			army_kinds = TacticsRules.PRESETS["균형"].duplicate()
			break
	if TacticsRules.army_cost(army_kinds) > TacticsRules.budget_for(my_general) or army_kinds.size() > TacticsRules.MAX_UNITS:
		army_kinds = TacticsRules.PRESETS["균형"].duplicate()
	puzzle_done = int(cfg.get_value("tactics", "puzzle_done", 0))
	map_seed = randi()
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.player_left.connect(func(_id): _opponent_gone())
	_open_draft()
	if not practice and not Net.is_host:
		Net.send_game("hello", {})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("tactics", "level", ai_level)
	cfg.set_value("tactics", "army", army_kinds)
	cfg.set_value("tactics", "map", map_name)
	cfg.set_value("tactics", "general", my_general)
	cfg.set_value("tactics", "puzzle_done", puzzle_done)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 꾸미기 도우미 ═══════════════

# 입체감 있는 단추: 둥근 모서리 + 아래쪽 짙은 테두리(눌리는 두께) + 그림자
func _btn(parent: Control, text: String, rect: Rect2, color: Color, cb: Callable, fs := 30) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.4))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color
		s.set_corner_radius_all(18)
		s.border_color = color.darkened(0.45)
		s.border_width_bottom = 7
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 6
		s.shadow_offset = Vector2(0, 3)
		if state == "hover":
			s.bg_color = color.lightened(0.06)
		elif state == "pressed":
			s.bg_color = color.darkened(0.08)
			s.border_width_bottom = 2
			s.content_margin_top = 5
		elif state == "disabled":
			s.bg_color = color.darkened(0.55)
			s.border_color = color.darkened(0.7)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _lbl(parent: Control, text: String, fs: int, rect: Rect2, align := HORIZONTAL_ALIGNMENT_CENTER, color := Color.WHITE) -> Label:
	var l := GameUI.label(parent, text, fs, rect, align)
	l.add_theme_color_override("font_color", color)
	return l


func _panel_box(c: Control, r: Rect2, color := PANEL, radius := 18, border := Color(1, 1, 1, 0.08)) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 8
	c.draw_style_box(sb, r)


func _text_on(c: Control, text: String, pos: Vector2, fs: int, color := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := 600.0) -> void:
	c.draw_string(c.get_theme_default_font(), pos, text, align, width, fs, color)


# 메달(병사 얼굴) 그리기 — 카드·부대 짜기에서 함께 씀
# icon: 그릴 그림(이모지), gold: 장군이면 금테
func _medal(c: Control, p: Vector2, r: float, icon: String, side_col: Color, gold := false) -> void:
	c.draw_circle(p + Vector2(0, 4), r, Color(0, 0, 0, 0.35))
	c.draw_circle(p, r, side_col.darkened(0.25))
	c.draw_circle(p, r - 3, side_col)
	c.draw_circle(p, r * 0.76, TacticsView.INK)
	if gold:
		c.draw_arc(p, r + 1, 0, TAU, 40, TacticsView.GOLD, 4.0)
	var fs := int(r * 0.95)
	c.draw_string(c.get_theme_default_font(), p + Vector2(-fs, fs * 0.36), icon, HORIZONTAL_ALIGNMENT_CENTER, fs * 2, fs)


# 판 위 병사 메달 (장군 능력이 반영된 그림)
func _unit_medal(c: Control, p: Vector2, r: float, uid: int) -> void:
	var u: Dictionary = rules.unit(uid)
	_medal(c, p, r, String(rules.info(uid)["icon"]), view.team_color(u["side"]), u["kind"] == "king")


func _pips_text() -> String:
	return "남은 행동 " + "●".repeat(rules.actions_left) + "○".repeat(maxi(0, 2 - rules.actions_left))


# ═══════════════ 화면 만들기 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 28
	theme = th
	var bg := Control.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.draw.connect(func():
		var s := bg.size
		bg.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
				PackedColorArray([BG_TOP, BG_TOP, BG_BOTTOM, BG_BOTTOM])))
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	hud = Control.new()
	hud.size = Vector2(720, 104)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(hud)
	hud.draw.connect(_draw_hud)
	_btn(stage, "🏳", Rect2(8, 8, 56, 44), Color("#3b4652"), _on_quit_pressed, 22)
	_btn(stage, "❔", Rect2(8, 58, 56, 44), Color("#3b4652"), _open_help, 22)
	view = TacticsView.new()
	view.position = BOARD_POS
	view.size = Vector2(TacticsRules.COLS, TacticsRules.ROWS) * TacticsView.CELL
	view.my_side = my_side
	stage.add_child(view)
	# 아래 카드 (병사 정보 / 전투 예상)
	card = Control.new()
	card.position = Vector2(0, PANEL_Y)
	card.size = Vector2(720, 1280 - PANEL_Y)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(card)
	card.draw.connect(_draw_card)
	wait_button = _btn(stage, "✓ 대기", Rect2(476, PANEL_Y + 70, 232, 88), Color("#4a5f8a"), _on_wait_pressed, 30)
	hint_button = _btn(stage, "💡 힌트", Rect2(476, PANEL_Y + 70, 232, 88), Color("#8a6a1f"), _on_hint_pressed, 30)
	end_button = _btn(stage, "차례 끝 ⏭", Rect2(476, PANEL_Y + 170, 232, 100), Color("#2f8a5a"), _on_end_pressed, 32)
	attack_button = _btn(stage, "⚔ 공격!", Rect2(476, PANEL_Y + 20, 232, 150), Color("#c0392b"), _on_attack_pressed, 38)
	cancel_button = _btn(stage, "취소", Rect2(476, PANEL_Y + 186, 232, 84), Color("#4b525c"), _cancel_forecast, 28)
	# 배치 화면의 지도 고르기 줄
	map_row = Control.new()
	map_row.position = Vector2(0, PANEL_Y)
	map_row.visible = false
	stage.add_child(map_row)
	ribbon = Control.new()
	ribbon.size = STAGE_SIZE
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(ribbon)
	ribbon.draw.connect(_draw_ribbon)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(fx)
	_set_buttons()


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _overlay_panel(alpha := 0.97) -> Control:
	if _overlay != null:
		_overlay.queue_free()
	var o := Control.new()
	o.size = STAGE_SIZE
	stage.add_child(o)
	o.draw.connect(func():
		o.draw_rect(Rect2(Vector2.ZERO, STAGE_SIZE), Color(0.06, 0.09, 0.11, alpha)))
	stage.move_child(fx, -1)
	_overlay = o
	return o


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# ─── 위쪽: 두 사람 판 (이름, 남은 병사, 깃발) ───

func _draw_hud() -> void:
	var plates := [[Rect2(72, 6, 296, 96), my_side, "나"], [Rect2(452, 6, 260, 96), 1 - my_side, _enemy_name()]]
	var battle := phase == "battle" or phase == "over"
	for pl in plates:
		var r: Rect2 = pl[0]
		var side: int = pl[1]
		var col: Color = TacticsView.MINE if side == my_side else TacticsView.ENEMY
		var active: bool = battle and rules.turn == side and rules.winner == -1
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.55)
		sb.set_corner_radius_all(16)
		sb.border_color = ACCENT if active else col.darkened(0.2)
		sb.set_border_width_all(4 if active else 2)
		if active:
			sb.shadow_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35 + 0.2 * sin(_clock * 4.0))
			sb.shadow_size = 10
		hud.draw_style_box(sb, r)
		_text_on(hud, ("▶ " if active else "") + String(pl[2]), r.position + Vector2(14, 32), 24, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 100)
		# 남은 병사 (쓰러진 병사는 흐리게, 상대 부대는 전투 전에 숨김)
		var x := r.position.x + 12
		if battle or side == my_side:
			for u in rules.units:
				if u["side"] != side:
					continue
				var alive: bool = int(u["hp"]) > 0
				var icon: String = rules.info(u["id"])["icon"]
				hud.draw_string(hud.get_theme_default_font(), Vector2(x, r.position.y + 76), icon, HORIZONTAL_ALIGNMENT_LEFT, -1, 24,
						Color(1, 1, 1, 1.0 if alive else 0.25))
				if not alive:
					hud.draw_line(Vector2(x, r.position.y + 56), Vector2(x + 26, r.position.y + 80), Color("#ff6b6b"), 3.0)
				x += 34
		else:
			_text_on(hud, "❔ 부대는 비밀", Vector2(x, r.position.y + 76), 20, Color(1, 1, 1, 0.6))
		# 깃발 진행 (작은 동그라미 4개)
		if battle:
			for k in range(TacticsRules.FLAG_WIN):
				var cp := Vector2(r.end.x - 18 - (TacticsRules.FLAG_WIN - 1 - k) * 20, r.position.y + 22)
				hud.draw_circle(cp, 7, Color(0, 0, 0, 0.5))
				if k < int(rules.flag_count[side]):
					hud.draw_circle(cp, 6, ACCENT)
	# 가운데: 차례 수
	var mid := Rect2(374, 20, 72, 68)
	_panel_box(hud, mid, Color("#263440"), 14)
	if battle:
		_text_on(hud, "%d" % (rules.turn_no + 1), mid.position + Vector2(0, 34), 28, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, mid.size.x)
		_text_on(hud, "/%d" % TacticsRules.MAX_TURNS, mid.position + Vector2(0, 58), 16, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER, mid.size.x)
	else:
		_text_on(hud, "⚔", mid.position + Vector2(0, 46), 30, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, mid.size.x)


func _enemy_name() -> String:
	if puzzle_mode:
		return "🧩 문제 %d" % (puzzle_index + 1)
	if practice:
		return "🤖 " + String(TacticsAI.LEVELS[ai_level]["name"])
	for id in Net.match_players:
		if id != Net.my_id():
			return String(Net.match_players[id])
	return "상대"


# ─── 아래 카드: 병사 정보 또는 전투 예상 ───

func _draw_card() -> void:
	var full := Rect2(8, 0, 704, 1280 - PANEL_Y - 8)
	_panel_box(card, full, PANEL, 22)
	if _forecast_target != -1 and _sel != -1 and phase == "battle":
		_draw_forecast()
		return
	if phase == "deploy" or phase == "wait":
		# 위쪽 지도 띠는 배치 중에는 map_row가 그림
		if phase == "wait":
			_text_on(card, "🗺 " + map_name, Vector2(28, 66), 28, ACCENT)
		_text_on(card, "🧭 끌어서 놓거나, 톡 → 칸 톡" if phase == "deploy" else "⏳ 준비 완료! 기다리는 중", Vector2(28, 132), 22, Color(1, 1, 1, 0.9))
		var mg: Dictionary = TacticsRules.GENERALS[my_general]
		_text_on(card, "%s %s" % [mg["icon"], mg["skill"]], Vector2(28, 168), 20, Color("#ffd98a"), HORIZONTAL_ALIGNMENT_LEFT, 440)
		_text_on(card, "🌲숲 피해−1  ⛰언덕 공격+1  💧샘 회복", Vector2(28, 210), 20, Color("#9fe3b5"))
		_text_on(card, "🌊강·바위는 못 지나가요 (🌉다리로)", Vector2(28, 242), 20, Color("#9fe3b5"))
		return
	if phase != "battle":
		return
	var mine := rules.turn == my_side and rules.winner == -1
	var uid := _sel if _sel != -1 else _info_uid
	if mine:
		_text_on(card, _pips_text(), Vector2(476, 46), 24, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, 232)
	if uid == -1 and puzzle_mode:
		# 🧩 문제 안내
		var pz: Dictionary = TacticsPuzzles.LIST[puzzle_index]
		var eg: Dictionary = TacticsRules.GENERALS[rules.generals[1]]
		_text_on(card, "🧩 문제 %d" % (puzzle_index + 1), Vector2(28, 52), 30, ACCENT)
		_text_on(card, "이번 차례에 %s 상대 장군을 잡아라!" % eg["icon"], Vector2(28, 96), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 440)
		_text_on(card, "행동 1번이면 돼요" if int(pz["acts"]) == 1 else "행동 2번을 잘 이어야 해요", Vector2(28, 134), 21, Color("#ffd98a"))
		_text_on(card, "협공·언덕·돌격·호령 보너스를 써 봐요", Vector2(28, 170), 20, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_LEFT, 440)
		_text_on(card, "적을 톡 → 그 적의 체력·능력", Vector2(28, 204), 20, Color(1, 1, 1, 0.6))
		return
	if uid == -1:
		_text_on(card, "움직일 병사를 톡!" if mine else "상대가 생각하는 중…", Vector2(28, 56), 30, ACCENT if mine else Color(1, 1, 1, 0.7))
		_text_on(card, "적을 톡 하면 그 적이 닿는 곳이 보여요", Vector2(28, 100), 21, Color(1, 1, 1, 0.75))
		_text_on(card, "협공+1 (치는 적 옆에 내 병사가 또 있으면)", Vector2(28, 140), 20, Color("#ffd98a"), HORIZONTAL_ALIGNMENT_LEFT, 440)
		var mg: Dictionary = TacticsRules.GENERALS[rules.generals[my_side]]
		_text_on(card, "언덕+1 · 돌격+1 · 숲−1 · 방패−1 · %s %s" % [mg["icon"], String(mg["name"]).replace(" 장군", "")], Vector2(28, 172), 20, Color("#ffd98a"), HORIZONTAL_ALIGNMENT_LEFT, 440)
		_text_on(card, "🏳 깃발에서 차례를 %d번 끝내면 승리" % TacticsRules.FLAG_WIN, Vector2(28, 210), 20, Color(1, 1, 1, 0.75))
		return
	var u: Dictionary = rules.unit(uid)
	var inf: Dictionary = rules.info(uid)   # 장군 능력이 반영된 능력치
	_unit_medal(card, Vector2(70, 70), 46, uid)
	_text_on(card, String(inf["name"]), Vector2(130, 52), 30, Color.WHITE)
	# 체력 막대
	var bar := Rect2(130, 66, 300, 16)
	card.draw_rect(bar, Color(0, 0, 0, 0.5))
	var ratio := float(u["hp"]) / float(inf["hp"])
	var hp_col: Color = Color("#3ddc84") if ratio > 0.6 else (Color("#ffd166") if ratio > 0.3 else Color("#ff5a5a"))
	card.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), hp_col)
	_text_on(card, "❤ %d / %d" % [u["hp"], inf["hp"]], Vector2(130, 108), 20, Color(1, 1, 1, 0.85))
	# 능력치 알약들
	var rng_text: String = str(inf["rmax"]) if inf["rmin"] == inf["rmax"] else "%d~%d" % [inf["rmin"], inf["rmax"]]
	var atk_text: String = str(inf["atk"]) if int(inf["atk"]) > 0 else "-"
	var chips := [["👣", str(inf["move"])], ["⚔", atk_text], ["🎯", rng_text]]
	var cx := 28.0
	for ch in chips:
		var cr := Rect2(cx, 132, 132, 40)
		_panel_box(card, cr, Color("#2c3a46"), 12)
		_text_on(card, "%s %s" % [ch[0], ch[1]], cr.position + Vector2(0, 29), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, cr.size.x)
		cx += 142
	_text_on(card, "✨ " + String(inf["skill"]), Vector2(28, 206), 19, Color("#ffd98a"), HORIZONTAL_ALIGNMENT_LEFT, 440)
	var terr: int = rules.terrain_at(u["cell"])
	if terr != TacticsRules.PLAIN:
		var ti: Dictionary = TacticsRules.TERRAIN_INFO[terr]
		_text_on(card, "📍 %s: %s" % [ti["name"], ti["desc"]], Vector2(28, 240), 18, Color("#9fe3b5"), HORIZONTAL_ALIGNMENT_LEFT, 440)


# 전투 예상: 나 ⚔ 상대, 피해·반격·보너스·결과
func _draw_forecast() -> void:
	var u: Dictionary = rules.unit(_sel)
	var t: Dictionary = rules.unit(_forecast_target)
	var fc := _forecast()
	_text_on(card, "전투 예상", Vector2(28, 44), 26, ACCENT)
	_unit_medal(card, Vector2(90, 116), 40, _sel)
	_unit_medal(card, Vector2(380, 116), 40, _forecast_target)
	var heal: bool = fc["heal"]
	var hits: Array = fc["hits"]
	var amount: int = absi(int(hits[0][1]))
	var mid := ("💚 +%d" % amount) if heal else ("⚔ -%d" % amount)
	_text_on(card, mid, Vector2(150, 130), 40, Color("#6ee7a0") if heal else Color("#ff6b6b"), HORIZONTAL_ALIGNMENT_CENTER, 170)
	if heal:
		var maxhp: int = rules.max_hp(_forecast_target)
		_text_on(card, "❤ %d → %d" % [t["hp"], mini(maxhp, int(t["hp"]) + amount)], Vector2(320, 186), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 120)
		return
	var after := maxi(0, int(t["hp"]) - amount)
	_text_on(card, "❤ %d → %d" % [t["hp"], after], Vector2(320, 186), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 120)
	if after == 0:
		_text_on(card, "쓰러뜨림!", Vector2(320, 216), 24, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, 120)
	if int(fc["counter"]) > 0:
		var mine_after := maxi(0, int(u["hp"]) - int(fc["counter"]))
		_text_on(card, "↩ 반격 -%d (❤ %d→%d)" % [fc["counter"], u["hp"], mine_after], Vector2(28, 186), 21, Color("#ffb347"))
	else:
		_text_on(card, "반격 없음 👍", Vector2(28, 186), 21, Color("#9fe3b5"))
	var bonus: Array = fc["bonus"].duplicate()
	if hits.size() > 1:
		bonus.append("번개 +%d명" % (hits.size() - 1))
	var btext := "  ".join(PackedStringArray(bonus)) if not bonus.is_empty() else "보너스 없음"
	_text_on(card, btext, Vector2(28, 240), 20, Color("#ffd98a"), HORIZONTAL_ALIGNMENT_LEFT, 440)


func _forecast() -> Dictionary:
	var u: Dictionary = rules.unit(_sel)
	var home: Vector2i = u["cell"]
	var moved: int = int(rules.reach(_sel).get(_sel_to, 0))
	u["cell"] = _sel_to
	var fc := rules.forecast(_sel, _sel_to, moved, _forecast_target)
	u["cell"] = home
	return fc


# ─── 차례 띠 (가운데로 스르륵 들어왔다 나감) ───

func _show_ribbon(text: String) -> void:
	_ribbon_text = text
	_ribbon_t = 0.0


func _draw_ribbon() -> void:
	if _ribbon_t > 1.3:
		return
	var k := _ribbon_t / 1.3
	var slide := 0.0
	if k < 0.2:
		slide = (1.0 - k / 0.2) * 720.0
	elif k > 0.8:
		slide = -((k - 0.8) / 0.2) * 720.0
	var y := BOARD_POS.y + 864.0 / 2.0 - 50.0
	var col: Color = TacticsView.MINE if _ribbon_text.begins_with("내") else TacticsView.ENEMY
	ribbon.draw_rect(Rect2(Vector2(slide, y), Vector2(720, 100)), Color(col.r, col.g, col.b, 0.88))
	ribbon.draw_rect(Rect2(Vector2(slide, y), Vector2(720, 6)), ACCENT)
	ribbon.draw_rect(Rect2(Vector2(slide, y + 94), Vector2(720, 6)), ACCENT)
	var font := ribbon.get_theme_default_font()
	ribbon.draw_string_outline(font, Vector2(slide, y + 68), _ribbon_text, HORIZONTAL_ALIGNMENT_CENTER, 720, 52, 10, Color(0, 0, 0, 0.6))
	ribbon.draw_string(font, Vector2(slide, y + 68), _ribbon_text, HORIZONTAL_ALIGNMENT_CENTER, 720, 52, Color.WHITE)


# 단추들 보이기/숨기기
func _set_buttons() -> void:
	var battle := phase == "battle" and rules.winner == -1
	var mine := battle and rules.turn == my_side
	var forecasting := battle and _forecast_target != -1 and _sel != -1
	attack_button.visible = forecasting
	cancel_button.visible = forecasting
	if forecasting:
		attack_button.text = "💚 치료!" if rules.unit(_sel)["kind"] == "healer" else "⚔ 공격!"
	wait_button.visible = mine and _sel != -1 and not forecasting
	end_button.visible = (mine and not forecasting) or phase == "deploy" or phase == "wait"
	end_button.disabled = _waiting_reply or phase == "wait"
	if phase == "deploy":
		end_button.text = "⚔ 준비 완료"
		wait_button.visible = true
		wait_button.text = "↩ 부대 다시"
	elif phase == "wait":
		end_button.text = "기다리는 중…"
		wait_button.visible = false
	else:
		end_button.text = "↺ 처음부터" if puzzle_mode else "차례 끝 ⏭"
		wait_button.text = "✓ 대기"
	# 🧩 문제에서는 병사를 안 골랐을 때 💡 힌트 (대기 단추 자리)
	hint_button.visible = puzzle_mode and mine and _sel == -1 and not forecasting
	map_row.visible = phase == "deploy"


# ═══════════════ 1) 부대 짜기 ═══════════════

func _open_draft() -> void:
	phase = "draft"
	puzzle_mode = false
	_puzzle_list_open = false
	_set_buttons()
	var o := _overlay_panel()
	_lbl(o, "🛡️ 전술 대전", 40, Rect2(0, 8, 720, 56), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	# 장군 고르기 줄: 장군마다 큰 단추 (고른 장군은 밝게)
	var gen_buttons := []
	for k in range(TacticsRules.GENERAL_ORDER.size()):
		var gid: String = TacticsRules.GENERAL_ORDER[k]
		var g: Dictionary = TacticsRules.GENERALS[gid]
		var b := _btn(o, "%s %s" % [g["icon"], String(g["name"]).replace(" 장군", "")], Rect2(14 + k * 176, 66, 168, 84), Color("#5a4a2a"), _pick_general.bind(gid), 26)
		gen_buttons.append(b)
	GameUI.highlight(gen_buttons, TacticsRules.GENERAL_ORDER.find(my_general))
	var mg: Dictionary = TacticsRules.GENERALS[my_general]
	_lbl(o, "%s 장군 ❤%d · %s · 상대도 몰래 짜요" % [mg["icon"], mg["hp"], mg["skill"]], 20, Rect2(0, 156, 720, 32), HORIZONTAL_ALIGNMENT_CENTER, Color("#ffd98a"))
	_draft_counts = {}
	for k in TacticsRules.KINDS:
		_draft_counts[k] = 0
	for k in army_kinds:
		_draft_counts[k] = int(_draft_counts.get(k, 0)) + 1
	# 점수 동전 줄
	_draft_budget = Control.new()
	_draft_budget.position = Vector2(0, 188)
	_draft_budget.size = Vector2(720, 56)
	_draft_budget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	o.add_child(_draft_budget)
	_draft_budget.draw.connect(_draw_budget.bind(_draft_budget))   # 그릴 노드를 묶어 둠 (화면을 다시 만들 때 옛 노드가 새 노드에 그리지 않게)
	# 병사 카드 2열
	_draft_count_labels = {}
	for i in range(TacticsRules.KINDS.size()):
		var kind: String = TacticsRules.KINDS[i]
		var r := Rect2(14 + (i % 2) * 350, CARD_TOP + (i / 2) * CARD_PITCH, 342, CARD_PITCH - 10)
		var c := Control.new()
		c.position = r.position
		c.size = r.size
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		o.add_child(c)
		c.draw.connect(_draw_unit_card.bind(c, kind))
		# 특기 설명 (두 줄까지 줄바꿈)
		var sk := _lbl(o, String(TacticsRules.UNITS[kind]["skill"]), 16, Rect2(r.position.x + 14, r.position.y + 80, 316, 46), HORIZONTAL_ALIGNMENT_LEFT, Color("#ffd98a"))
		sk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sk.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		sk.size = Vector2(316, 46)   # 줄바꿈을 켠 뒤 폭을 다시 고정
		var by := r.position.y + r.size.y - 60
		_btn(o, "−", Rect2(r.position.x + 150, by, 60, 52), Color("#4a5f8a"), _draft_change.bind(kind, -1), 32)
		_draft_count_labels[kind] = _lbl(o, "0", 34, Rect2(r.position.x + 210, by - 2, 60, 56))
		_btn(o, "+", Rect2(r.position.x + 270, by, 60, 52), Color("#4a5f8a"), _draft_change.bind(kind, 1), 32)
	# 바로 고르기 (마지막 칸)
	var pr := Rect2(364, CARD_TOP + 3 * CARD_PITCH, 342, CARD_PITCH - 10)
	var pc := Control.new()
	pc.position = pr.position
	pc.size = pr.size
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	o.add_child(pc)
	pc.draw.connect(func():
		_panel_box(pc, Rect2(Vector2.ZERO, pr.size), Color("#22303a"), 18)
		_text_on(pc, "⚡ 바로 고르기", Vector2(16, 34), 22, ACCENT))
	var pk := 0
	for pname in TacticsRules.PRESETS:
		_btn(o, pname, Rect2(pr.position.x + 12 + (pk % 2) * 162, pr.position.y + 54 + (pk / 2) * 64, 154, 56), Color("#3d5a48"), _draft_preset.bind(pname), 24)
		pk += 1
	var y := CARD_TOP + 4 * CARD_PITCH + 4.0
	if practice:
		var lv_buttons := []
		for k in range(TacticsAI.LEVELS.size()):
			var b := _btn(o, "🤖 " + String(TacticsAI.LEVELS[k]["name"]), Rect2(14 + k * 176, y, 168, 64), Color("#3b4652"), _pick_level.bind(k), 24)
			lv_buttons.append(b)
		GameUI.highlight(lv_buttons, ai_level)
		# 🧩 문제 풀기 (혼자 하기만)
		_btn(o, "🧩 문제 %d/%d" % [puzzle_done, TacticsPuzzles.LIST.size()], Rect2(14 + 3 * 176, y, 168, 64), Color("#8a6a1f"), _open_puzzles, 22)
		y += 76
	_draft_next = _btn(o, "지도·배치 ▶", Rect2(14, y, 520, 100), Color("#2f8a5a"), _draft_done, 36)
	_btn(o, "나가기", Rect2(546, y, 160, 100), Color("#7a3b3b"), _go_lobby, 28)
	_draft_refresh()


func _draw_budget(c: Control) -> void:
	var list := _draft_list()
	var cost := TacticsRules.army_cost(list)
	var budget := TacticsRules.budget_for(my_general)   # 🦉 책사 장군이면 12점
	var start := 110.0
	_text_on(c, "점수", Vector2(start - 74, 36), 22, Color(1, 1, 1, 0.7))
	for k in range(budget):
		var p := Vector2(start + k * 26.0, 28)
		var used := k < cost
		c.draw_circle(p, 11, Color("#5a4b25") if used else ACCENT)
		c.draw_arc(p, 11, 0, TAU, 20, Color(0, 0, 0, 0.4), 2.0)
	_text_on(c, "남은 %d점 · 병사 %d/%d" % [budget - cost, list.size(), TacticsRules.MAX_UNITS],
			Vector2(start + budget * 26.0 + 4, 36), 22, Color.WHITE)


func _draw_unit_card(c: Control, kind: String) -> void:
	var inf: Dictionary = TacticsRules.make_info(kind, my_general)   # 🌪 질풍이면 이동 +1이 보임
	var n: int = int(_draft_counts.get(kind, 0))
	var sz := c.size
	_panel_box(c, Rect2(Vector2.ZERO, sz), Color("#26343e") if n == 0 else Color("#2b4237"), 18, ACCENT if n > 0 else Color(1, 1, 1, 0.08))
	_medal(c, Vector2(46, 52), 34, String(inf["icon"]), TacticsView.MINE)
	_text_on(c, String(inf["name"]), Vector2(92, 38), 26, Color.WHITE)
	# 점수 동전
	c.draw_circle(Vector2(sz.x - 30, 30), 18, ACCENT)
	_text_on(c, str(inf["cost"]), Vector2(sz.x - 48, 39), 22, Color("#3a2a00"), HORIZONTAL_ALIGNMENT_CENTER, 36)
	var rng_text: String = str(inf["rmax"]) if inf["rmin"] == inf["rmax"] else "%d~%d" % [inf["rmin"], inf["rmax"]]
	var atk_text: String = str(inf["atk"]) if int(inf["atk"]) > 0 else "-"
	_text_on(c, "❤%d 👣%d ⚔%s 🎯%s" % [inf["hp"], inf["move"], atk_text, rng_text], Vector2(92, 72), 19, Color(1, 1, 1, 0.85))


# 장군 바꾸기: 점수가 줄면(책사 → 다른 장군) 넘치는 병사를 뒤에서부터 뺌
func _pick_general(gid: String) -> void:
	my_general = gid
	var list := _draft_list()
	while not list.is_empty() and TacticsRules.army_cost(list) > TacticsRules.budget_for(gid):
		list.pop_back()
	army_kinds = list
	_save()
	Sfx.play("item_get")
	_open_draft()


func _pick_level(k: int) -> void:
	ai_level = k
	army_kinds = _draft_list()
	_save()
	Sfx.play("move")
	_open_draft()


func _draft_list() -> Array:
	var out := []
	for k in TacticsRules.KINDS:
		for i in range(int(_draft_counts.get(k, 0))):
			out.append(k)
	return out


func _draft_change(kind: String, d: int) -> void:
	var n: int = int(_draft_counts[kind]) + d
	if n < 0:
		return
	_draft_counts[kind] = n
	var list := _draft_list()
	if d > 0 and (TacticsRules.army_cost(list) > TacticsRules.budget_for(my_general) or list.size() > TacticsRules.MAX_UNITS):
		_draft_counts[kind] = n - 1
		Sfx.play("danger")
		return
	Sfx.play("move", 1.0 + d * 0.1)
	_draft_refresh()


func _draft_preset(pname: String) -> void:
	for k in TacticsRules.KINDS:
		_draft_counts[k] = 0
	for k in TacticsRules.PRESETS[pname]:
		_draft_counts[k] = int(_draft_counts[k]) + 1
	Sfx.play("item_get")
	_draft_refresh()


func _draft_refresh() -> void:
	for k in _draft_count_labels:
		(_draft_count_labels[k] as Label).text = str(_draft_counts[k])
	_draft_next.disabled = _draft_list().is_empty()
	if _overlay != null:
		for ch in _overlay.get_children():
			if ch is Control and not (ch is Button) and not (ch is Label):
				(ch as Control).queue_redraw()


func _draft_done() -> void:
	army_kinds = _draft_list()
	_save()
	my_layout = TacticsRules.default_layout(my_side, army_kinds)
	_close_overlay()
	_open_deploy()


# ═══════════════ 2) 지도와 배치 ═══════════════

func _open_deploy() -> void:
	phase = "deploy"
	_build_deploy_rules()
	view.reset()
	view.hide_enemy = true
	view.zone_cells = TacticsRules.zone(my_side)
	_deploy_pick = -1
	_build_map_row()
	_set_buttons()


# 배치 화면용 판: 고른 지도 + 내 병사 (상대는 숨김)
func _build_deploy_rules() -> void:
	rules = TacticsRules.new()
	var other := TacticsRules.default_layout(1 - my_side, [])
	var armies := [my_layout, other] if my_side == 0 else [other, my_layout]
	var gens := [my_general, "lion"] if my_side == 0 else ["lion", my_general]
	rules.setup(map_seed, armies, 0, map_name, gens)
	view.rules = rules
	hud.queue_redraw()


# 지도 고르기 (혼자 하기·방장만, 손님은 보기만)
func _build_map_row() -> void:
	for ch in map_row.get_children():
		ch.queue_free()
	var can_pick := practice or Net.is_host
	var r := Rect2(16, 10, 452, 92)
	var bar := Control.new()
	bar.position = r.position
	bar.size = r.size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_row.add_child(bar)
	bar.draw.connect(func():
		_panel_box(bar, Rect2(Vector2.ZERO, r.size), Color(0.08, 0.1, 0.13, 0.92), 16, ACCENT)
		_text_on(bar, "🗺 " + map_name, Vector2(0, 42), 28, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		_text_on(bar, "지도 바꾸기" if can_pick else "지도는 방장이 골라요", Vector2(0, 74), 17, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER, r.size.x))
	if can_pick:
		_btn(map_row, "◀", Rect2(22, 16, 80, 80), Color("#3b4652"), _change_map.bind(-1), 32)
		_btn(map_row, "▶", Rect2(382, 16, 80, 80), Color("#3b4652"), _change_map.bind(1), 32)


func _change_map(d: int) -> void:
	var i := TacticsRules.MAP_ORDER.find(map_name)
	map_name = TacticsRules.MAP_ORDER[(i + d + TacticsRules.MAP_ORDER.size()) % TacticsRules.MAP_ORDER.size()]
	map_seed = randi()
	_save()
	Sfx.play("move", 1.2)
	_build_deploy_rules()
	_build_map_row()
	if not practice and Net.is_host:
		Net.send_game("map", {"name": map_name, "seed": map_seed})


func _deploy_cell_index(c: Vector2i) -> int:
	for i in range(my_layout.size()):
		if my_layout[i][1] == c:
			return i
	return -1


# 배치판의 내 병사 아이디 (my_layout 순서와 같음)
func _deploy_uid(idx: int) -> int:
	if idx == -1:
		return -1
	var k := 0
	for u in rules.units:
		if u["side"] == my_side:
			if k == idx:
				return int(u["id"])
			k += 1
	return -1


func _deploy_place(idx: int, c: Vector2i) -> void:
	if idx == -1 or not TacticsRules.zone(my_side).has(c):
		return
	var from: Vector2i = my_layout[idx][1]
	var other := _deploy_cell_index(c)
	if other != -1:
		my_layout[other][1] = from   # 자리 바꿈
		var ou := _deploy_uid(other)
		if ou != -1:
			rules.unit(ou)["cell"] = from
	my_layout[idx][1] = c
	var mu := _deploy_uid(idx)
	if mu != -1:
		rules.unit(mu)["cell"] = c
	Sfx.play("drop", 1.2, -6.0)


func _deploy_ready() -> void:
	phase = "wait"
	view.zone_cells = []
	view.selected = -1
	_set_buttons()
	Sfx.play("level")
	if practice:
		ai = TacticsAI.new()
		ai.setup(ai_level, randi())
		var ai_general := ai.pick_general()
		var ai_layout := TacticsRules.default_layout(1, ai.pick_army_for(ai_general))
		_begin(map_seed, map_name, [my_layout, ai_layout], randi_range(0, 1), [my_general, ai_general])
	elif Net.is_host:
		_try_host_start()
	else:
		Net.send_game("army", {"army": _pack(my_layout), "gen": my_general})


func _pack(layout: Array) -> Array:
	var out := []
	for e in layout:
		out.append([e[0], e[1].x, e[1].y])
	return out


func _unpack(packed: Array) -> Array:
	var out := []
	for e in packed:
		out.append([String(e[0]), Vector2i(int(e[1]), int(e[2]))])
	return out


func _try_host_start() -> void:
	if not Net.is_host or phase != "wait" or not _opp_ready:
		return
	var first := randi_range(0, 1)
	var armies := [my_layout, _opp_layout]
	var gens := [my_general, _opp_general]
	Net.send_game("start", {"seed": map_seed, "map": map_name, "a0": _pack(armies[0]), "a1": _pack(armies[1]), "first": first, "g0": gens[0], "g1": gens[1]})
	_begin(map_seed, map_name, armies, first, gens)


# ═══════════════ 3) 전투 ═══════════════

# gens: 편마다 장군 [편 0, 편 1]
func _begin(seed_value: int, mname: String, armies: Array, first: int, gens: Array) -> void:
	_close_overlay()
	map_name = mname
	rules = TacticsRules.new()
	rules.setup(seed_value, armies, first, mname, gens)
	view.rules = rules
	view.reset()
	view.hide_enemy = false
	view.zone_cells = []
	phase = "battle"
	_applied = 0
	_sel = -1
	_forecast_target = -1
	_info_uid = -1
	_auto_end_at = -1.0
	Sfx.play("level")
	_consume()
	_refresh()


func _authority() -> bool:
	return practice or Net.is_host


func _process(delta: float) -> void:
	_clock += delta
	_ribbon_t += delta
	hud.queue_redraw()
	card.queue_redraw()
	ribbon.queue_redraw()
	if phase != "battle" or rules.winner != -1:
		return
	if practice and rules.turn != my_side:
		_ai_wait -= delta
		if _ai_wait <= 0.0:
			_ai_wait = 0.85
			var pick := ai.choose(rules, rules.turn)
			if pick.is_empty() or rules.actions_left <= 0:
				_do_end(rules.turn)
			else:
				_do_act(rules.turn, int(pick["uid"]), pick["to"], int(pick["target"]))
	if _authority() and _auto_end_at > 0.0 and _clock >= _auto_end_at:
		_auto_end_at = -1.0
		if rules.actions_left <= 0 and rules.winner == -1:
			_do_end(rules.turn)


func _do_act(side: int, uid: int, to: Vector2i, target: int) -> void:
	if not rules.act(side, uid, to, target):
		return
	_applied += 1
	if not practice:
		Net.send_game("act", {"n": _applied - 1, "uid": uid, "x": to.x, "y": to.y, "target": target})
	_consume()
	if rules.actions_left <= 0 and rules.winner == -1:
		if puzzle_mode:
			get_tree().create_timer(1.0).timeout.connect(_puzzle_fail)   # 행동을 다 썼는데 못 잡음
		else:
			_auto_end_at = _clock + 0.9
	_refresh()


func _do_end(side: int) -> void:
	if not rules.end_turn(side):
		return
	_applied += 1
	if not practice:
		Net.send_game("endturn", {"n": _applied - 1})
	_consume()
	_refresh()


func _consume() -> void:
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		view.handle_event(e)
		match e["t"]:
			"move":
				Sfx.play("move", 1.1, -6.0)
			"attack":
				Sfx.play("hit", 1.1, -4.0)
				if int(e["counter"]) > 0:
					Sfx.play("block", 0.9, -6.0)
			"heal":
				Sfx.play("item_get", 1.2, -6.0)
			"dead":
				var u: Dictionary = rules.unit(e["uid"])
				Sfx.play("clear3" if u["side"] != my_side else "lose", 1.0, -2.0)
				GameUI.vibrate(80)
			"flag":
				Sfx.play("level", 1.0 + e["count"] * 0.1, -4.0)
			"turn":
				_sel = -1
				_forecast_target = -1
				_info_uid = -1
				view.clear_marks()
				_ai_wait = 1.1
				_show_ribbon("내 차례" if e["side"] == my_side else "%s 차례" % _enemy_name())
			"end":
				get_tree().create_timer(1.3).timeout.connect(_puzzle_clear if puzzle_mode else _show_result)


func _refresh() -> void:
	_set_buttons()
	hud.queue_redraw()
	card.queue_redraw()


# ─── 터치 ───

func _input(event: InputEvent) -> void:
	if _overlay != null or not (event is InputEventScreenTouch or event is InputEventScreenDrag) or event.index != 0:
		return
	var p: Vector2 = event.position - stage.position - BOARD_POS
	var on_board := p.x >= 0 and p.y >= 0 and p.x < view.size.x and p.y < view.size.y
	if phase == "deploy":
		_deploy_input(event, p, on_board)
		return
	if not (event is InputEventScreenTouch) or not event.pressed or not on_board:
		return
	if phase != "battle" or rules.winner != -1:
		return
	_battle_tap(view.cell_at(p))


# 배치: 끌어서 놓기 + 톡 톡
func _deploy_input(event: InputEvent, p: Vector2, on_board: bool) -> void:
	if event is InputEventScreenTouch and event.pressed and on_board:
		var c := view.cell_at(p)
		var idx := _deploy_cell_index(c)
		if _deploy_pick != -1 and idx != _deploy_pick:
			_deploy_place(_deploy_pick, c)   # 톡 → 톡
			_deploy_pick = -1
			view.selected = -1
			return
		if idx != -1:
			_drag_idx = idx
			_drag_moved = false
			view.drag_uid = _deploy_uid(idx)
			view.drag_pos = p
	elif event is InputEventScreenDrag and _drag_idx != -1:
		if p.distance_to(view.drag_pos) > 4.0:
			_drag_moved = true
		view.drag_pos = p
	elif event is InputEventScreenTouch and not event.pressed and _drag_idx != -1:
		var idx := _drag_idx
		_drag_idx = -1
		view.drag_uid = -1
		if _drag_moved and on_board and view.cell_at(p) != my_layout[idx][1]:
			_deploy_place(idx, view.cell_at(p))
			_deploy_pick = -1
			view.selected = -1
		elif _deploy_pick == idx:
			_deploy_pick = -1
			view.selected = -1
		else:
			_deploy_pick = idx
			view.selected = _deploy_uid(idx)
			Sfx.play("move", 1.2)


func _battle_tap(c: Vector2i) -> void:
	var uid := rules.unit_at(c)
	var my_turn := rules.turn == my_side and not _waiting_reply
	if _sel != -1 and my_turn:
		# 예상 창이 떠 있는 대상을 한 번 더 톡 = 확정
		if uid != -1 and uid == _forecast_target:
			_on_attack_pressed()
			return
		if uid != -1 and (view.attack_marks.has(uid) or view.heal_marks.has(uid)):
			_forecast_target = uid
			view.focus_target = uid
			Sfx.play("rotate", 1.2, -6.0)
			_refresh()
			return
		if view.move_cells.has(c) and (uid == -1 or uid == _sel):
			_sel_to = c
			_forecast_target = -1
			_mark_selection()
			Sfx.play("move", 1.3, -8.0)
			return
	_forecast_target = -1
	if uid != -1 and rules.unit(uid)["side"] == my_side:
		if my_turn and rules.can_act(my_side, uid):
			_sel = uid
			_sel_to = rules.unit(uid)["cell"]
			_mark_selection()
			Sfx.play("move", 1.2)
		else:
			_sel = -1
			view.clear_marks()
			_info_uid = uid
		_refresh()
		return
	if uid != -1:
		_sel = -1
		view.clear_marks()
		view.threat_cells = _threat_of(uid)
		_info_uid = uid
		_refresh()
		return
	_sel = -1
	_info_uid = -1
	view.clear_marks()
	_refresh()


# 고른 병사: 이동 칸, 경로 화살표, 옮길 자리에서의 공격·치료 대상
func _mark_selection() -> void:
	view.clear_marks()
	view.selected = _sel
	var reach := rules.reach(_sel)
	view.move_cells = reach
	var u: Dictionary = rules.unit(_sel)
	var home: Vector2i = u["cell"]
	if _sel_to != home:
		view.ghost = {"uid": _sel, "cell": _sel_to}
		view.path = rules.path_to(_sel, _sel_to)
	var moved: int = int(reach.get(_sel_to, 0))
	u["cell"] = _sel_to
	for t in rules.targets_from(_sel, _sel_to):
		var fc := rules.forecast(_sel, _sel_to, moved, t)
		var hits: Array = fc["hits"]
		if fc["heal"]:
			view.heal_marks[t] = "+%d" % absi(int(hits[0][1]))
		else:
			var text := "-%d" % int(hits[0][1])
			if int(fc["counter"]) > 0:
				text += " ↩%d" % int(fc["counter"])
			view.attack_marks[t] = text
	u["cell"] = home
	_refresh()


func _threat_of(uid: int) -> Dictionary:
	var out := {}
	var inf: Dictionary = rules.info(uid)
	if int(inf["atk"]) <= 0:
		return out
	for c in rules.reach(uid):
		var rmax := rules.range_max(uid, c)
		for y in range(TacticsRules.ROWS):
			for x in range(TacticsRules.COLS):
				var d: int = absi(x - c.x) + absi(y - c.y)
				if d >= int(inf["rmin"]) and d <= rmax:
					out[Vector2i(x, y)] = true
	return out


func _commit(uid: int, to: Vector2i, target: int) -> void:
	view.clear_marks()
	_sel = -1
	_forecast_target = -1
	if _authority():
		_do_act(my_side, uid, to, target)
	else:
		_waiting_reply = true
		Net.send_game("act", {"n": _applied, "uid": uid, "x": to.x, "y": to.y, "target": target})
		get_tree().create_timer(3.0).timeout.connect(func(): _waiting_reply = false)
	_refresh()


func _on_attack_pressed() -> void:
	if _sel != -1 and _forecast_target != -1:
		_commit(_sel, _sel_to, _forecast_target)


func _cancel_forecast() -> void:
	_forecast_target = -1
	view.focus_target = -1
	_refresh()


func _on_wait_pressed() -> void:
	if phase == "deploy":
		_open_draft()
		return
	if _sel != -1:
		_commit(_sel, _sel_to, -1)


func _on_end_pressed() -> void:
	if phase == "deploy":
		_deploy_ready()
		return
	if puzzle_mode:
		_start_puzzle(puzzle_index)   # 문제에서는 차례 끝 대신 처음부터
		return
	if phase != "battle" or rules.turn != my_side:
		return
	view.clear_marks()
	_sel = -1
	_forecast_target = -1
	if _authority():
		_do_end(my_side)
	else:
		_waiting_reply = true
		Net.send_game("end", {"n": _applied})
		get_tree().create_timer(3.0).timeout.connect(func(): _waiting_reply = false)
	_refresh()


# ═══════════════ 🧩 문제 풀기 ═══════════════

# 문제 목록: 푼 문제 ✓, 다음 문제까지 열림, 그 뒤는 🔒
func _open_puzzles() -> void:
	puzzle_mode = false
	phase = "draft"
	_set_buttons()
	var o := _overlay_panel()
	_puzzle_list_open = true
	_lbl(o, "🧩 전술 문제", 44, Rect2(0, 20, 720, 64), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	_lbl(o, "이번 차례 안에 상대 장군을 잡아라!", 24, Rect2(0, 86, 720, 40))
	_lbl(o, "1~6: 한 번에 · 7~30: 두 번을 이어서 · 운 없음", 20, Rect2(0, 124, 720, 34), HORIZONTAL_ALIGNMENT_CENTER, Color(1, 1, 1, 0.65))
	for i in range(TacticsPuzzles.LIST.size()):
		var col := i % PUZZLE_COLS
		var row := i / PUZZLE_COLS
		var r := Rect2(24 + col * 136, 176 + row * 116, 128, 104)
		var done := i < puzzle_done
		var open := i <= puzzle_done
		var color := Color("#2f8a5a") if done else (Color("#8a6a1f") if open else Color("#3b4652"))
		var b := _btn(o, ("✓ %d" if done else "%d") % (i + 1) if open else "🔒", r, color, _start_puzzle.bind(i), 34)
		b.disabled = not open
	_btn(o, "◀ 부대 짜기", Rect2(60, 1100, 600, 110), Color("#4a5f8a"), _open_draft, 34)


func _start_puzzle(i: int) -> void:
	_close_overlay()
	_puzzle_list_open = false
	puzzle_mode = true
	puzzle_index = i
	_hint_step = 0
	rules = TacticsRules.new()
	rules.setup_puzzle(TacticsPuzzles.LIST[i])
	map_name = rules.map_name
	view.rules = rules
	view.reset()
	view.hide_enemy = false
	view.zone_cells = []
	phase = "battle"
	_applied = 0
	_sel = -1
	_forecast_target = -1
	_info_uid = -1
	_auto_end_at = -1.0
	_consume()
	_show_ribbon("🧩 문제 %d" % (i + 1))
	_refresh()


# 💡 1번 누름: 먼저 움직일 병사를 골라 줌 / 2번: 갈 칸까지 (쓸 때마다 지금 판에서 다시 찾음)
func _on_hint_pressed() -> void:
	if not puzzle_mode or rules.winner != -1 or rules.actions_left <= 0:
		return
	var lines := rules.winning_lines(my_side, rules.actions_left, 1)
	if lines.is_empty():
		_show_ribbon("이제는 못 잡아요 ↺")
		Sfx.play("danger")
		return
	var step: Array = lines[0][0]
	_hint_step += 1
	_sel = int(step[0])
	_sel_to = rules.unit(_sel)["cell"]
	if _hint_step >= 2:
		_sel_to = step[1]
	_forecast_target = -1
	_mark_selection()
	if _hint_step >= 2 and int(step[2]) != -1:
		view.focus_target = int(step[2])
	_show_ribbon("💡 %s 부터!" % rules.info(_sel)["name"] if _hint_step < 2 else "💡 여기로!")
	Sfx.play("item_get")


func _puzzle_fail() -> void:
	if not puzzle_mode or rules.winner != -1 or phase != "battle":
		return
	var o := _overlay_panel(0.8)
	_lbl(o, "아깝다!\n다시 해볼까?", 54, Rect2(0, 300, 720, 200), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	_lbl(o, "장군을 잡으려면 보너스를 모아 봐요", 24, Rect2(0, 510, 720, 40), HORIZONTAL_ALIGNMENT_CENTER, Color(1, 1, 1, 0.75))
	_btn(o, "↺ 다시 하기", Rect2(60, 620, 600, 130), Color("#2f8a5a"), _start_puzzle.bind(puzzle_index), 40)
	_btn(o, "문제 목록", Rect2(60, 790, 600, 110), Color("#4a5f8a"), _open_puzzles, 32)


func _puzzle_clear() -> void:
	if not puzzle_mode:
		return
	phase = "over"
	_set_buttons()
	if puzzle_index + 1 > puzzle_done:
		puzzle_done = puzzle_index + 1
		_save()
	Sfx.play("win")
	var o := _overlay_panel(0.82)
	for k in range(4):
		fx.burst(Vector2(120 + k * 160, 260), [ACCENT, TacticsView.MINE, Color("#2fcf7f"), Color.WHITE][k], 24, 560.0, 9.0)
	_lbl(o, "🧩 문제 %d\n성공!" % (puzzle_index + 1), 64, Rect2(0, 260, 720, 220), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	_lbl(o, "💡 힌트 %d번 썼어요" % _hint_step if _hint_step > 0 else "🌟 힌트 없이 풀었어요!", 28, Rect2(0, 500, 720, 50))
	var y := 620.0
	if puzzle_index + 1 < TacticsPuzzles.LIST.size():
		_btn(o, "다음 문제 ▶", Rect2(60, y, 600, 130), Color("#2f8a5a"), _start_puzzle.bind(puzzle_index + 1), 40)
		y += 160
	else:
		_lbl(o, "🏆 모든 문제를 풀었어요!", 34, Rect2(0, y, 720, 60), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
		y += 100
	_btn(o, "문제 목록", Rect2(60, y, 600, 110), Color("#4a5f8a"), _open_puzzles, 32)


# ═══════════════ 도움말 ═══════════════

func _open_help() -> void:
	var o := _overlay_panel(0.96)
	_lbl(o, "❔ 전술 대전 규칙", 40, Rect2(0, 18, 720, 60), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	var lines := [
		"🎯 이기기: 상대 장군(🦁🏰🌪🦉)을 쓰러뜨리거나, 🏳 깃발 위에서 내 차례를 %d번 끝내기 (옆에 적이 있으면 멈춤)" % TacticsRules.FLAG_WIN,
		"🔁 차례마다 병사 2명이 한 번씩 '이동 → 공격(또는 치료)'",
		"⚔ 피해 = 공격력 + 보너스 − 막기 (최소 1), 운은 없어요",
		"➕ 협공 +1: 치는 적 옆에 내 병사가 또 있으면",
		"➕ 언덕 +1: 언덕 위에서 치면 (멀리 쏘는 병사는 사거리 +1)",
		"➕ 돌격 +1: 기병이 3칸 넘게 달려와 치면 (창병에겐 안 통함)",
		"➖ 숲에 있으면 −1, 방패병 옆이면 −1",
		"↩ 반격: 붙어서 맞고 살면 1 (창병은 2, 기병에게 3)",
		"💧 샘: 내 차례 끝에 서 있으면 체력 +1",
		"🌊 강과 바위는 못 지나가요 (화살·마법은 넘어감), 🌉 다리로 건너요",
	]
	var y := 90.0
	for l in lines:
		var h := 64.0 if String(l).length() > 32 else 42.0
		_lbl(o, l, 21, Rect2(30, y, 660, h), HORIZONTAL_ALIGNMENT_LEFT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		y += h + 4
	y += 8
	for kind in TacticsRules.KINDS:
		var inf: Dictionary = TacticsRules.UNITS[kind]
		_lbl(o, "%s %s ❤%d 👣%d — %s" % [inf["icon"], inf["name"], inf["hp"], inf["move"], inf["skill"]], 18, Rect2(30, y, 660, 34), HORIZONTAL_ALIGNMENT_LEFT, Color(1, 1, 1, 0.85))
		y += 34
	# 장군 (쓰러지면 패배)
	y += 6
	for gid in TacticsRules.GENERAL_ORDER:
		var g: Dictionary = TacticsRules.GENERALS[gid]
		_lbl(o, "%s %s ❤%d ⚔%d — %s" % [g["icon"], g["name"], g["hp"], g["atk"], g["skill"]], 18, Rect2(30, y, 660, 34), HORIZONTAL_ALIGNMENT_LEFT, Color("#ffd98a"))
		y += 34
	_btn(o, "알겠어요", Rect2(160, 1176, 400, 90), Color("#2f8a5a"), _close_overlay, 32)


# ═══════════════ 연결 ═══════════════

func _on_msg(_id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			if Net.is_host:
				Net.send_game("map", {"name": map_name, "seed": map_seed})
		"map":
			if not Net.is_host:
				map_name = String(data["name"])
				map_seed = int(data["seed"])
				if phase == "deploy":
					_build_deploy_rules()
					_build_map_row()
		"army":
			if Net.is_host:
				_opp_layout = _unpack(data["army"])
				_opp_general = String(data.get("gen", "lion"))
				_opp_ready = true
				_try_host_start()
		"start":
			if not Net.is_host:
				_begin(int(data["seed"]), String(data["map"]), [_unpack(data["a0"]), _unpack(data["a1"])], int(data["first"]),
						[String(data.get("g0", "lion")), String(data.get("g1", "lion"))])
		"act":
			if Net.is_host:
				if phase == "battle" and rules.turn == 1 and int(data["n"]) == _applied:
					_do_act(1, int(data["uid"]), Vector2i(int(data["x"]), int(data["y"])), int(data["target"]))
			elif int(data["n"]) == _applied:
				_waiting_reply = false
				rules.act(rules.turn, int(data["uid"]), Vector2i(int(data["x"]), int(data["y"])), int(data["target"]))
				_applied += 1
				_consume()
				_refresh()
		"end":
			if Net.is_host and phase == "battle" and rules.turn == 1:
				_do_end(1)
		"endturn":
			if not Net.is_host and int(data["n"]) == _applied:
				_waiting_reply = false
				rules.end_turn(rules.turn)
				_applied += 1
				_consume()
				_refresh()
		"again":
			if not Net.is_host:
				_open_draft()
		"leave":
			_opponent_gone()


func _opponent_gone() -> void:
	if practice or phase == "over":
		return
	phase = "over"
	var o := _overlay_panel()
	_lbl(o, "🏆 승리!\n(상대가 나갔어요)", 60, Rect2(0, 360, 720, 220), HORIZONTAL_ALIGNMENT_CENTER, ACCENT)
	_btn(o, "나가기", Rect2(40, 900, 640, 130), Color("#7a3b3b"), _go_lobby, 40)


# ═══════════════ 끝 화면 ═══════════════

func _show_result() -> void:
	if phase == "over":
		return
	phase = "over"
	_set_buttons()
	var w := rules.winner
	var win := w == my_side
	Sfx.play("win" if win else ("level" if w == -2 else "lose"))
	var o := _overlay_panel(0.86)
	if win:
		var cols: Array[Color] = [TacticsView.MINE, ACCENT, Color("#2fcf7f"), TacticsView.ENEMY, Color.WHITE]
		for k in range(5):
			fx.burst(Vector2(80 + k * 140, 240), cols[k], 28, 620.0, 10.0)
	var title := "승리!" if win else ("무승부" if w == -2 else "패배")
	var col: Color = ACCENT if win else (Color("#8a96a3") if w == -2 else Color("#c25b5b"))
	var why := {"king": "⚔ 상대 장군을 쓰러뜨렸어요" if win else "⚔ 내 장군이 쓰러졌어요",
			"flag": ("🏳 깃발을 %d차례 지켰어요" % TacticsRules.FLAG_WIN) if win else "🏳 상대가 깃발을 지켰어요",
			"time": "⏱ 시간 끝 — 남은 체력 %d : %d" % [rules.hp_sum(my_side), rules.hp_sum(1 - my_side)]}
	var reason: String = why.get(rules.end_reason, "")
	var me: Dictionary = rules.stats[my_side]
	var them: Dictionary = rules.stats[1 - my_side]
	var banner := Control.new()
	banner.size = STAGE_SIZE
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	o.add_child(banner)
	banner.draw.connect(func():
		# 리본 제목
		var rr := Rect2(80, 150, 560, 130)
		var dark := col.darkened(0.4)
		banner.draw_colored_polygon(PackedVector2Array([rr.position + Vector2(-40, 30), rr.position + Vector2(0, 14), rr.position + Vector2(0, 144), rr.position + Vector2(-40, 130), rr.position + Vector2(-22, 80)]), dark)
		banner.draw_colored_polygon(PackedVector2Array([Vector2(rr.end.x + 40, rr.position.y + 30), Vector2(rr.end.x + 22, rr.position.y + 80), Vector2(rr.end.x + 40, rr.position.y + 130), Vector2(rr.end.x, rr.position.y + 144), Vector2(rr.end.x, rr.position.y + 14)]), dark)
		_panel_box(banner, rr, col.darkened(0.1), 14, Color(1, 1, 1, 0.8))
		var font := banner.get_theme_default_font()
		var ttl := ("🏆 " if win else "") + title
		banner.draw_string_outline(font, Vector2(rr.position.x, rr.position.y + 92), ttl, HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 72, 10, Color(0, 0, 0, 0.5))
		banner.draw_string(font, Vector2(rr.position.x, rr.position.y + 92), ttl, HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 72, Color.WHITE)
		_text_on(banner, reason, Vector2(0, 340), 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 720)
		_text_on(banner, "🗺 %s · %d차례" % [map_name, rules.turn_no + 1], Vector2(0, 384), 22, Color(1, 1, 1, 0.65), HORIZONTAL_ALIGNMENT_CENTER, 720)
		# 기록 카드: 나 vs 상대 막대
		_panel_box(banner, Rect2(40, 410, 640, 330), Color("#1c2731"), 20)
		_text_on(banner, "나", Vector2(70, 450), 24, TacticsView.MINE)
		_text_on(banner, _enemy_name(), Vector2(330, 450), 24, TacticsView.ENEMY, HORIZONTAL_ALIGNMENT_RIGHT, 320)
		var rows := [["⚔ 준 피해", int(me["dealt"]), int(them["dealt"])], ["💀 쓰러뜨림", int(me["kills"]), int(them["kills"])], ["💚 치료", int(me["healed"]), int(them["healed"])]]
		var y := 470.0
		for row in rows:
			var a: int = row[1]
			var b: int = row[2]
			_text_on(banner, String(row[0]), Vector2(0, y + 24), 22, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 720)
			var bar := Rect2(120, y + 38, 480, 24)
			banner.draw_rect(bar, Color(0, 0, 0, 0.4))
			if a + b > 0:
				var wl := bar.size.x * float(a) / float(a + b)
				banner.draw_rect(Rect2(bar.position, Vector2(wl, bar.size.y)), TacticsView.MINE)
				banner.draw_rect(Rect2(bar.position + Vector2(wl, 0), Vector2(bar.size.x - wl, bar.size.y)), TacticsView.ENEMY)
			_text_on(banner, str(a), Vector2(60, y + 60), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 50)
			_text_on(banner, str(b), Vector2(610, y + 60), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 50)
			y += 86)
	banner.queue_redraw()
	if _authority():
		_btn(o, "🔁 한 번 더", Rect2(60, 790, 600, 130), Color("#2f8a5a"), _on_again_pressed, 38)
	else:
		_lbl(o, "방장이 한 번 더를 누르기를 기다려요", 26, Rect2(0, 820, 720, 80))
	_btn(o, "나가기", Rect2(60, 950, 600, 110), Color("#7a3b3b"), _go_lobby, 34)


func _on_again_pressed() -> void:
	if not practice:
		Net.send_game("again", {})
	_opp_ready = false
	map_seed = randi()
	_open_draft()


func _on_quit_pressed() -> void:
	if puzzle_mode and phase == "battle":
		_open_puzzles()
		return
	if practice or phase != "battle":
		_go_lobby()
		return
	var o := _overlay_panel(0.8)
	_lbl(o, "그만할까요?\n(나가면 지게 돼요)", 46, Rect2(0, 360, 720, 200))
	_btn(o, "계속하기", Rect2(60, 620, 600, 130), Color("#2f8a5a"), _close_overlay, 40)
	_btn(o, "그만하기", Rect2(60, 780, 600, 120), Color("#7a3b3b"), _go_lobby, 38)


# 안드로이드 뒤로 가기: 창 닫기 → 한 단계 뒤로
func on_back() -> void:
	if _puzzle_list_open:
		_open_draft()                 # 문제 목록 → 부대 짜기
	elif puzzle_mode:
		_open_puzzles()               # 문제 푸는 중 → 문제 목록
	elif _overlay != null and phase in ["battle", "deploy", "wait"]:
		_close_overlay()
	elif phase == "deploy":
		_open_draft()
	elif phase in ["draft", "over"] or practice:
		_go_lobby()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	if not practice and phase != "over":
		Net.send_game("leave", {})
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
