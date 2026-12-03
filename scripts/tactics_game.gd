# 🛡️ 전술 대전 화면: 부대 짜기 → 배치 → 전투 → 끝. 1:1 (혼자 하기는 AI).
#
# 전투 조작
#   내 병사 톡 → 갈 수 있는 칸(파랑)·칠 수 있는 적(빨강, 예상 피해 숫자) → 파랑 칸 톡 = 그 자리로(아직 확정 아님, 다른 칸 톡으로 바꿀 수 있음)
#   → 빨강 적 톡 = 공격하며 확정 / "여기서 끝" = 공격 없이 확정. 적을 톡 하면 그 적이 닿는 범위(주황).
#   행동 2번을 다 쓰면 저절로 차례가 넘어간다. "차례 끝"으로 일찍 끝낼 수도 있다.
#
# 연결 (방장 = 심판, 편 0 / 손님 = 편 1)
#   준비 완료: 손님 "army"{army} → 방장도 준비되면 "start"{seed, armies, first}
#   행동: 손님 "act"{uid,x,y,target} → 방장 확인 → "act"{n, ...} 모두에게 (n = 지금까지 적용한 수, 순서 맞추기)
#   차례 끝: 손님 "end" → 방장 → "endturn"{n}. 방장이 행동 2번을 다 쓴 차례는 저절로 "endturn"
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const BOARD_POS := Vector2(24, 104)
const SETTINGS_PATH := "user://settings.cfg"

var practice := true
var my_side := 0
var phase := "draft"             # "draft", "deploy", "wait", "battle", "over"
var rules := TacticsRules.new()
var ai: TacticsAI = null
var ai_level := 1
var army_kinds: Array = []       # 내가 고른 병사 이름표들
var my_layout: Array = []        # [[이름표, 칸], ...] 배치
var _opp_layout: Array = []
var _opp_ready := false
var _applied := 0                # 적용한 행동·차례끝 수 (연결 순서)
var _ai_wait := 0.0
var _auto_end_at := -1.0
var _clock := 0.0
var _sel := -1                   # 고른 내 병사
var _sel_to := Vector2i(-1, -1)  # 옮길 자리 (확정 전)
var _deploy_pick := -1           # 배치 중 고른 칸 번호
var _waiting_reply := false

var stage: Control
var view: TacticsView
var top_label: Label
var flag_label: Label
var info_label: Label
var hint_label: Label
var actions_label: Label
var skip_button: Button
var end_button: Button
var banner: Label
var fx: Fx
var _overlay: Control = null
var _draft_counts := {}
var _draft_budget: Label
var _draft_next: Button
var _draft_count_labels := {}


func _ready() -> void:
	practice = Net.is_practice()
	my_side = 0 if practice or Net.is_host else 1
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_level = int(cfg.get_value("tactics", "level", 1))
	army_kinds = cfg.get_value("tactics", "army", TacticsRules.PRESETS["균형"].duplicate())
	if TacticsRules.army_cost(army_kinds) > TacticsRules.BUDGET or army_kinds.size() > TacticsRules.MAX_UNITS:
		army_kinds = TacticsRules.PRESETS["균형"].duplicate()
	_build_ui()
	Net.game_msg.connect(_on_msg)
	Net.player_left.connect(func(_id): _opponent_gone())
	_open_draft()


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("tactics", "level", ai_level)
	cfg.set_value("tactics", "army", army_kinds)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#1e2a22")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	GameUI.button(stage, "🏳", Rect2(8, 8, 64, 88), Color("#34453a"), _on_quit_pressed, 28)
	top_label = GameUI.label(stage, "", 30, Rect2(80, 4, 420, 56), HORIZONTAL_ALIGNMENT_LEFT)
	flag_label = GameUI.label(stage, "", 24, Rect2(80, 56, 632, 44), HORIZONTAL_ALIGNMENT_LEFT)
	view = TacticsView.new()
	view.position = BOARD_POS
	view.size = Vector2(TacticsRules.COLS, TacticsRules.ROWS) * TacticsView.CELL
	view.my_side = my_side
	stage.add_child(view)
	# 아래: 고른 병사 설명 + 남은 행동 + 단추
	var panel := ColorRect.new()
	panel.color = Color("#25352b")
	panel.position = Vector2(0, 978)
	panel.size = Vector2(720, 302)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(panel)
	info_label = GameUI.label(stage, "", 26, Rect2(16, 984, 430, 170), HORIZONTAL_ALIGNMENT_LEFT)
	actions_label = GameUI.label(stage, "", 28, Rect2(456, 984, 248, 50))
	skip_button = GameUI.button(stage, "여기서 끝", Rect2(456, 1040, 248, 96), Color("#4a5a7a"), _on_skip_pressed, 28)
	end_button = GameUI.button(stage, "차례 끝 ▶", Rect2(456, 1146, 248, 110), Color("#3d6a4f"), _on_end_pressed, 32)
	hint_label = GameUI.label(stage, "", 22, Rect2(16, 1160, 430, 100), HORIZONTAL_ALIGNMENT_LEFT)
	hint_label.modulate = Color(1, 1, 1, 0.7)
	banner = GameUI.label(stage, "", 56, Rect2(0, 860, 720, 110))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _overlay_panel() -> Control:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.1, 0.14, 0.12, 0.97)
	_overlay.size = STAGE_SIZE
	stage.add_child(_overlay)
	stage.move_child(fx, -1)
	return _overlay


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


# ═══════════════ 1) 부대 짜기 ═══════════════

func _open_draft() -> void:
	phase = "draft"
	var o := _overlay_panel()
	GameUI.label(o, "🛡️ 전술 대전 — 부대 짜기", 40, Rect2(0, 14, 720, 60))
	GameUI.label(o, "10점으로 병사를 골라요 (👑 대장은 공짜). 상대도 몰래 짜요!", 22, Rect2(0, 72, 720, 40))
	_draft_budget = GameUI.label(o, "", 30, Rect2(0, 112, 720, 50))
	_draft_counts = {}
	for k in TacticsRules.KINDS:
		_draft_counts[k] = 0
	for k in army_kinds:
		_draft_counts[k] = int(_draft_counts.get(k, 0)) + 1
	for i in range(TacticsRules.KINDS.size()):
		var kind: String = TacticsRules.KINDS[i]
		var inf: Dictionary = TacticsRules.UNITS[kind]
		var y := 170.0 + i * 148.0
		var card := ColorRect.new()
		card.color = Color("#2c3e33")
		card.position = Vector2(16, y)
		card.size = Vector2(688, 138)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		o.add_child(card)
		GameUI.label(o, inf["icon"], 56, Rect2(20, y, 90, 138))
		GameUI.label(o, "%s  (%d점)" % [inf["name"], inf["cost"]], 30, Rect2(112, y + 6, 330, 42), HORIZONTAL_ALIGNMENT_LEFT)
		var rng_text: String = str(inf["rmax"]) if inf["rmin"] == inf["rmax"] else "%d~%d" % [inf["rmin"], inf["rmax"]]
		GameUI.label(o, "❤%d  👣%d  ⚔%d  🎯%s" % [inf["hp"], inf["move"], inf["atk"], rng_text], 24, Rect2(112, y + 46, 330, 36), HORIZONTAL_ALIGNMENT_LEFT)
		var sk := GameUI.label(o, inf["skill"], 20, Rect2(112, y + 82, 380, 52), HORIZONTAL_ALIGNMENT_LEFT)
		sk.modulate = Color(1, 0.92, 0.7)
		GameUI.button(o, "−", Rect2(494, y + 24, 70, 90), Color("#4a5a7a"), _draft_change.bind(kind, -1), 40)
		_draft_count_labels[kind] = GameUI.label(o, "0", 40, Rect2(564, y + 24, 60, 90))
		GameUI.button(o, "+", Rect2(626, y + 24, 70, 90), Color("#4a5a7a"), _draft_change.bind(kind, 1), 40)
	var px := 16.0
	for pname in TacticsRules.PRESETS:
		GameUI.button(o, pname, Rect2(px, 918, 160, 74), Color("#3a4a3f"), _draft_preset.bind(pname), 28)
		px += 168.0
	if practice:
		var lv_buttons := []
		for k in range(TacticsAI.LEVELS.size()):
			var b := GameUI.button(o, "🤖 " + TacticsAI.LEVELS[k]["name"], Rect2(16 + k * 232, 1004, 224, 74), Color("#3a4a3f"), _pick_level.bind(k), 26)
			lv_buttons.append(b)
		GameUI.highlight(lv_buttons, ai_level)
		for b in lv_buttons:
			b.set_meta("group", lv_buttons)
	_draft_next = GameUI.button(o, "배치하기 ▶", Rect2(16, 1092, 520, 120), Color("#3d6a4f"), _draft_done, 40)
	GameUI.button(o, "나가기", Rect2(548, 1092, 156, 120), Color("#5a3d3d"), _go_lobby, 30)
	_draft_refresh()


func _pick_level(k: int) -> void:
	ai_level = k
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
	if d > 0 and (TacticsRules.army_cost(list) > TacticsRules.BUDGET or list.size() > TacticsRules.MAX_UNITS):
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
	var list := _draft_list()
	var cost := TacticsRules.army_cost(list)
	_draft_budget.text = "남은 점수 %d / %d   ·   병사 %d / %d" % [TacticsRules.BUDGET - cost, TacticsRules.BUDGET, list.size(), TacticsRules.MAX_UNITS]
	for k in _draft_count_labels:
		(_draft_count_labels[k] as Label).text = str(_draft_counts[k])
	_draft_next.disabled = list.is_empty()


func _draft_done() -> void:
	army_kinds = _draft_list()
	_save()
	my_layout = TacticsRules.default_layout(my_side, army_kinds)
	_close_overlay()
	_open_deploy()


# ═══════════════ 2) 배치 ═══════════════

func _open_deploy() -> void:
	phase = "deploy"
	# 판 모양을 미리 보여 주려고 임시 규칙 (지형은 경기 시작 때 정해짐 → 배치 땐 빈 들판)
	rules = TacticsRules.new()
	rules.setup(0, [my_layout if my_side == 0 else TacticsRules.default_layout(0, ["sword"]),
			my_layout if my_side == 1 else TacticsRules.default_layout(1, ["sword"])], 0)
	rules.terrain.fill(TacticsRules.PLAIN)
	view.rules = rules
	view.reset()
	view.hide_enemy = true
	view.zone_cells = TacticsRules.zone(my_side)
	_deploy_pick = -1
	top_label.text = "🧭 배치하기"
	flag_label.text = "내 쪽 두 줄에 병사를 놓아요"
	info_label.text = "병사를 톡 → 칸을 톡 하면 옮겨요\n(병사끼리 톡 톡 하면 자리 바꿈)\n👑 대장은 뒤에 숨기는 게 좋아요"
	actions_label.text = ""
	skip_button.text = "부대 다시"
	skip_button.visible = true
	end_button.text = "⚔️ 준비 완료"
	end_button.visible = true
	end_button.disabled = false
	hint_label.text = ""


func _deploy_tap(c: Vector2i) -> void:
	var idx := -1
	for i in range(my_layout.size()):
		if my_layout[i][1] == c:
			idx = i
	if _deploy_pick == -1:
		if idx != -1:
			_deploy_pick = idx
			Sfx.play("move", 1.2)
	elif TacticsRules.zone(my_side).has(c):
		var from: Vector2i = my_layout[_deploy_pick][1]
		if idx != -1:
			my_layout[idx][1] = from   # 자리 바꿈
		my_layout[_deploy_pick][1] = c
		_deploy_pick = -1
		Sfx.play("drop", 1.2, -6.0)
		# 화면의 임시 병사도 옮김
		_sync_deploy_units()
	else:
		_deploy_pick = -1
	view.selected = _deploy_unit_id(_deploy_pick)


func _deploy_unit_id(idx: int) -> int:
	if idx == -1:
		return -1
	for u in rules.units:
		if u["side"] == my_side and u["cell"] == my_layout[idx][1]:
			return u["id"]
	return -1


func _sync_deploy_units() -> void:
	var mine := rules.units.filter(func(u): return u["side"] == my_side)
	for i in range(mini(mine.size(), my_layout.size())):
		mine[i]["cell"] = my_layout[i][1]


func _deploy_ready() -> void:
	phase = "wait"
	view.zone_cells = []
	end_button.disabled = true
	end_button.text = "상대를 기다려요"
	skip_button.visible = false
	Sfx.play("level")
	var packed := _pack(my_layout)
	if practice:
		ai = TacticsAI.new()
		ai.setup(ai_level, randi())
		var ai_layout := TacticsRules.default_layout(1, ai.pick_army())
		_begin(randi(), [my_layout, ai_layout], randi_range(0, 1))
	elif Net.is_host:
		_try_host_start()
	else:
		Net.send_game("army", {"army": packed})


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
	var seed_value := randi()
	var first := randi_range(0, 1)
	var armies := [my_layout, _opp_layout]
	Net.send_game("start", {"seed": seed_value, "a0": _pack(armies[0]), "a1": _pack(armies[1]), "first": first})
	_begin(seed_value, armies, first)


# ═══════════════ 3) 전투 ═══════════════

func _begin(seed_value: int, armies: Array, first: int) -> void:
	_close_overlay()
	rules = TacticsRules.new()
	rules.setup(seed_value, armies, first)
	view.rules = rules
	view.reset()
	view.hide_enemy = false
	view.zone_cells = []
	phase = "battle"
	_applied = 0
	_sel = -1
	_auto_end_at = -1.0
	skip_button.text = "여기서 끝"
	end_button.text = "차례 끝 ▶"
	_show_banner("⚔️ 전투 시작!", 0.9)
	Sfx.play("level")
	_consume()
	_refresh()


func _authority() -> bool:
	return practice or Net.is_host


func _process(delta: float) -> void:
	_clock += delta
	if phase != "battle" or rules.winner != -1:
		return
	# 혼자 하기: AI 차례
	if practice and rules.turn != my_side:
		_ai_wait -= delta
		if _ai_wait <= 0.0:
			_ai_wait = 0.7
			var pick := ai.choose(rules, rules.turn)
			if pick.is_empty() or rules.actions_left <= 0:
				_do_end(rules.turn)
			else:
				_do_act(rules.turn, int(pick["uid"]), pick["to"], int(pick["target"]))
	# 행동을 다 쓰면 잠깐 뒤 저절로 차례 끝 (심판만)
	if _authority() and _auto_end_at > 0.0 and _clock >= _auto_end_at:
		_auto_end_at = -1.0
		if rules.actions_left <= 0 and rules.winner == -1:
			_do_end(rules.turn)


# 심판만: 행동 적용 + 모두에게 알림
func _do_act(side: int, uid: int, to: Vector2i, target: int) -> void:
	if not rules.act(side, uid, to, target):
		return
	_applied += 1
	if not practice:
		Net.send_game("act", {"n": _applied - 1, "uid": uid, "x": to.x, "y": to.y, "target": target})
	_consume()
	if rules.actions_left <= 0 and rules.winner == -1:
		_auto_end_at = _clock + 0.7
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
			"dead":
				var u: Dictionary = rules.unit(e["uid"])
				Sfx.play("clear3" if u["side"] != my_side else "lose", 1.0, -2.0)
				GameUI.vibrate(80)
			"flag":
				Sfx.play("level", 1.0 + e["count"] * 0.1, -4.0)
			"turn":
				_sel = -1
				view.clear_marks()
				_ai_wait = 0.9
				if e["side"] == my_side:
					_show_banner("내 차례!", 0.45)
			"end":
				get_tree().create_timer(1.2).timeout.connect(_show_result)


func _refresh() -> void:
	if phase != "battle":
		return
	var mine := rules.turn == my_side and rules.winner == -1
	var enemy_name: String = ("🤖 " + TacticsAI.LEVELS[ai_level]["name"]) if practice else _opp_name()
	top_label.text = ("🔵 내 차례" if mine else "🔴 %s 차례…" % enemy_name) + "   %d/%d" % [rules.turn_no + 1, TacticsRules.MAX_TURNS]
	flag_label.text = "🏳 깃발  나 %d/%d  ·  상대 %d/%d" % [
			rules.flag_count[my_side], TacticsRules.FLAG_WIN, rules.flag_count[1 - my_side], TacticsRules.FLAG_WIN]
	actions_label.text = "남은 행동 " + "●".repeat(rules.actions_left) + "○".repeat(maxi(0, 2 - rules.actions_left)) if mine else ""
	end_button.visible = mine
	end_button.disabled = not mine or _waiting_reply
	skip_button.visible = mine and _sel != -1
	if _sel != -1:
		_show_info(_sel)
		hint_label.text = "파랑 칸 = 이동 (바꿀 수 있어요)\n빨강 적 = 공격 (숫자는 예상 피해)"
	elif mine:
		info_label.text = "움직일 병사를 톡!\n적을 톡 하면 그 적이 닿는 곳이\n주황으로 보여요"
		hint_label.text = "🏳 깃발 칸에 내 병사를 두고 차례를 끝내면\n깃발 점수 +1 (옆에 적이 붙으면 다툼 중)"


func _opp_name() -> String:
	for id in Net.match_players:
		if id != Net.my_id():
			return Net.match_players[id]
	return "상대"


func _show_info(uid: int) -> void:
	var u: Dictionary = rules.unit(uid)
	var inf: Dictionary = TacticsRules.UNITS[u["kind"]]
	var rng_text: String = str(inf["rmax"]) if inf["rmin"] == inf["rmax"] else "%d~%d" % [inf["rmin"], inf["rmax"]]
	info_label.text = "%s %s  ❤ %d/%d\n👣 이동 %d  ⚔ 공격 %d  🎯 %s칸\n%s" % [inf["icon"], inf["name"], u["hp"], inf["hp"], inf["move"], inf["atk"], rng_text, inf["skill"]]


# ─── 터치 ───

func _input(event: InputEvent) -> void:
	if _overlay != null or not (event is InputEventScreenTouch) or not event.pressed or event.index != 0:
		return
	var p: Vector2 = event.position - stage.position - BOARD_POS
	if p.x < 0 or p.y < 0 or p.x >= view.size.x or p.y >= view.size.y:
		return
	var c := view.cell_at(p)
	if phase == "deploy":
		_deploy_tap(c)
		return
	if phase != "battle" or rules.winner != -1:
		return
	_battle_tap(c)


func _battle_tap(c: Vector2i) -> void:
	var uid := rules.unit_at(c)
	var my_turn := rules.turn == my_side and not _waiting_reply
	# 1) 고른 병사가 있을 때: 빨강 적 → 공격 확정, 파랑 칸 → 그 자리로
	if _sel != -1 and my_turn:
		if uid != -1 and view.attack_marks.has(uid):
			_commit(_sel, _sel_to, uid)
			return
		if view.move_cells.has(c) and (uid == -1 or uid == _sel):
			_sel_to = c
			_mark_selection()
			Sfx.play("move", 1.3, -8.0)
			return
	# 2) 내 병사 고르기
	if uid != -1 and rules.unit(uid)["side"] == my_side:
		if my_turn and rules.can_act(my_side, uid):
			_sel = uid
			_sel_to = rules.unit(uid)["cell"]
			_mark_selection()
			Sfx.play("move", 1.2)
		else:
			view.clear_marks()
			_sel = -1
			_show_info(uid)
			hint_label.text = "이번 차례에 이미 움직였어요" if rules.unit(uid)["acted"] else ""
		_refresh_keep_info(uid)
		return
	# 3) 적: 그 적이 다음에 닿는 범위(주황)
	if uid != -1:
		_sel = -1
		view.clear_marks()
		view.threat_cells = _threat_of(uid)
		_show_info(uid)
		hint_label.text = "주황 = 이 적이 다음 차례에 공격할 수 있는 곳"
		skip_button.visible = false
		return
	# 4) 빈 칸: 고르기 취소
	_sel = -1
	view.clear_marks()
	_refresh()


func _refresh_keep_info(uid: int) -> void:
	_refresh()
	if _sel == -1:
		_show_info(uid)


# 고른 병사의 이동 칸(파랑)과, 옮길 자리에서 칠 수 있는 적(빨강 + 예상 피해)
func _mark_selection() -> void:
	view.clear_marks()
	view.selected = _sel
	var reach := rules.reach(_sel)
	view.move_cells = reach
	if _sel_to != rules.unit(_sel)["cell"]:
		view.ghost = {"uid": _sel, "cell": _sel_to}
	var moved: int = int(reach.get(_sel_to, 0))
	# 옮길 자리에서 미리 보려고 잠깐 병사를 그 자리로 옮겨 계산
	var u: Dictionary = rules.unit(_sel)
	var home: Vector2i = u["cell"]
	u["cell"] = _sel_to
	for t in rules.targets_from(_sel, _sel_to):
		var hits := rules.preview(_sel, _sel_to, moved, t)
		var dmg := 0
		for h in hits:
			if h[0] == t:
				dmg = h[1]
		var text := "-%d" % dmg
		if hits.size() > 1:
			text += " +%d명" % (hits.size() - 1)
		if rules.counters(_sel, t) and int(rules.unit(t)["hp"]) > dmg:
			text += " ↩1"
		view.attack_marks[t] = text
	u["cell"] = home
	_refresh()


func _threat_of(uid: int) -> Dictionary:
	var out := {}
	var inf: Dictionary = rules.info(uid)
	for c in rules.reach(uid):
		for y in range(TacticsRules.ROWS):
			for x in range(TacticsRules.COLS):
				var d: int = absi(x - c.x) + absi(y - c.y)
				if d >= int(inf["rmin"]) and d <= int(inf["rmax"]):
					out[Vector2i(x, y)] = true
	return out


func _commit(uid: int, to: Vector2i, target: int) -> void:
	view.clear_marks()
	_sel = -1
	if _authority():
		_do_act(my_side, uid, to, target)
	else:
		_waiting_reply = true
		Net.send_game("act", {"n": _applied, "uid": uid, "x": to.x, "y": to.y, "target": target})
		get_tree().create_timer(3.0).timeout.connect(func(): _waiting_reply = false)
	_refresh()


func _on_skip_pressed() -> void:
	if phase == "deploy":
		_close_overlay()
		_open_draft()
		return
	if _sel != -1:
		_commit(_sel, _sel_to, -1)


func _on_end_pressed() -> void:
	if phase == "deploy":
		_deploy_ready()
		return
	if phase != "battle" or rules.turn != my_side:
		return
	view.clear_marks()
	_sel = -1
	if _authority():
		_do_end(my_side)
	else:
		_waiting_reply = true
		Net.send_game("end", {"n": _applied})
		get_tree().create_timer(3.0).timeout.connect(func(): _waiting_reply = false)


# ═══════════════ 연결 ═══════════════

func _on_msg(_id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"army":
			if Net.is_host:
				_opp_layout = _unpack(data["army"])
				_opp_ready = true
				_try_host_start()
		"start":
			if not Net.is_host:
				_begin(int(data["seed"]), [_unpack(data["a0"]), _unpack(data["a1"])], int(data["first"]))
		"act":
			if Net.is_host:
				# 손님 요청: 손님 차례일 때만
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
	GameUI.label(o, "🏆 승리!\n(상대가 나갔어요)", 60, Rect2(0, 360, 720, 220))
	GameUI.button(o, "나가기", Rect2(40, 900, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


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
	var win := w == my_side
	Sfx.play("win" if win else ("level" if w == -2 else "lose"))
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0.1, 0.14, 0.12, 0.82)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), [Color("#3d8bff"), Color("#ffd166"), Color("#2fcf7f"), Color("#ff5a6e")][k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if w == -2 else "😢 패배")
	var t := GameUI.label(o, title, 80, Rect2(0, 160, 720, 140))
	t.pivot_offset = Vector2(360, 70)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var why := {"king": "👑 대장을 쓰러뜨렸어요" if win else "👑 대장이 쓰러졌어요",
			"flag": "🏳 깃발을 %d차례 지켰어요" % TacticsRules.FLAG_WIN if win else "🏳 상대가 깃발을 지켰어요",
			"time": "⏱ 시간 끝 — 남은 체력 %d : %d" % [rules.hp_sum(my_side), rules.hp_sum(1 - my_side)]}
	GameUI.label(o, why.get(rules.end_reason, ""), 34, Rect2(0, 320, 720, 80))
	var lost := [0, 0]
	for u in rules.units:
		if int(u["hp"]) <= 0:
			lost[u["side"]] += 1
	GameUI.label(o, "쓰러뜨린 적 %d  ·  잃은 병사 %d  ·  %d차례" % [lost[1 - my_side], lost[my_side], rules.turn_no + 1], 28, Rect2(0, 410, 720, 60))
	if _authority():
		GameUI.button(o, "🔁 한 번 더 (부대 다시 짜기)", Rect2(40, 800, 640, 150), Color("#3d6a4f"), _on_again_pressed, 38)
	else:
		GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 830, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 990, 640, 120), Color("#5a3d3d"), _go_lobby, 38)


func _on_again_pressed() -> void:
	if not practice:
		Net.send_game("again", {})
	_opp_ready = false
	_open_draft()


func _on_quit_pressed() -> void:
	if practice or phase != "battle":
		_go_lobby()
		return
	var o := _overlay_panel()
	(o as ColorRect).color = Color(0, 0, 0, 0.75)
	GameUI.label(o, "그만할까요?\n(나가면 지게 돼요)", 48, Rect2(0, 360, 720, 200))
	GameUI.button(o, "계속하기", Rect2(40, 620, 640, 140), Color("#3d6a4f"), _close_overlay, 42)
	GameUI.button(o, "그만하기", Rect2(40, 790, 640, 130), Color("#5a3d3d"), _go_lobby, 40)


# 안드로이드 뒤로 가기
func on_back() -> void:
	if phase in ["draft", "over"] or practice:
		_go_lobby()
	elif phase == "deploy":
		_on_skip_pressed()
	elif _overlay != null:
		_close_overlay()
	else:
		_on_quit_pressed()


func _go_lobby() -> void:
	if not practice and phase != "over":
		Net.send_game("leave", {})
	get_tree().change_scene_to_file(Net.LOBBY_SCENE)
