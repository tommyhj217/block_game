# 💥 포탄 언덕 화면: 준비 → 차례대로 [이동 → 무기 → 당겼다 놓아 쏘기] → 끝 화면. 2~4명 (혼자 하기는 AI 1~3명).
#
# 연결 (방장이 심판)
#   손님 "hello" → 방장 ▶ 시작 "go"{seed}
#   차례인 손님은 "aim"{tc, weapon, angle, power, x}를 방장에게 → 방장이 확인하고 "fire"를 모두에게 → 모두 같은 포탄을 굴림
#   포탄이 다 끝나면 방장이 "sync"{정답 상태}를 보냄 → 손님은 자기 포탄 연출이 끝난 뒤 맞춤
extends Control

const STAGE_SIZE := Vector2(720, 1280)
const MAP_POS := Vector2(0, 150)
const SETTINGS_PATH := "user://settings.cfg"
const PULL_FULL := 260.0          # 이만큼 당기면 힘 100%
const MOVE_STEP := 120.0          # ◀ ▶를 누르고 있을 때 1초에 움직이는 거리

var practice := true
var phase := "prep"               # "prep", "waiting", "play", "over"
var rules := CannonRules.new()
var seats: Array = []             # {name, ai(CannonAI 또는 null), id}
var my_seat := 0
var ai_count := 1
var ai_level := 1
var weapon := ""                  # 고른 포탄 (경기가 시작되면 내 기본 포탄)
var turn_left := 0.0
var _clock := 0.0
var _hellos := {}
var _ai_wait := 0.0
var _aim_from := Vector2(-1, -1)
var _moving := 0                  # -1 왼쪽, 1 오른쪽 (버튼을 누르고 있는 동안)
var _synced_tc := 0               # 손님: 방장이 맞춰 준 차례 번호 (이 차례에서만 조작 가능)
var _pending_sync: Dictionary = {}
var _sent_aim := false

var stage: Control
var view: CannonView
var chips: Control
var wind_label: Label
var status: Label
var banner: Label
var fx: Fx
var _weapon_buttons := {}      # 칸 번호(0~2) → 버튼
var my_char := "cat"
var _chars := {}               # 대결: 아이디 → 고른 캐릭터
var _char_desc: Label = null
var _waiting_names: Label = null
var _last_chars: Array = []    # 한 번 더 할 때 같은 캐릭터로
var _overlay: Control = null


func _ready() -> void:
	practice = Net.is_practice()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	ai_count = int(cfg.get_value("cannon", "ai_count", 1))
	ai_level = int(cfg.get_value("cannon", "level", 1))
	my_char = String(cfg.get_value("cannon", "char", "cat"))
	if not CannonRules.CHARACTERS.has(my_char):
		my_char = "cat"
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
	cfg.set_value("cannon", "ai_count", ai_count)
	cfg.set_value("cannon", "level", ai_level)
	cfg.set_value("cannon", "char", my_char)
	cfg.save(SETTINGS_PATH)


# ═══════════════ 화면 ═══════════════

func _build_ui() -> void:
	var th := Theme.new()
	th.default_font_size = 30
	theme = th
	var bg := ColorRect.new()
	bg.color = Color("#1c2b3a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	stage = Control.new()
	stage.size = STAGE_SIZE
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)
	GameUI.button(stage, "🏳", Rect2(8, 8, 64, 92), Color("#3a4a5e"), _on_quit_pressed, 28)
	chips = Control.new()
	chips.position = Vector2(80, 8)
	chips.size = Vector2(632, 92)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(chips)
	chips.draw.connect(_draw_chips)
	wind_label = GameUI.label(stage, "", 28, Rect2(0, 104, 720, 44))
	view = CannonView.new()
	view.position = MAP_POS
	view.size = Vector2(CannonRules.W, CannonRules.H)
	stage.add_child(view)
	status = GameUI.label(stage, "", 26, Rect2(0, 156, 720, 50))
	status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	status.add_theme_constant_override("outline_size", 8)
	# 아래: 무기 3개, ◀ ▶ 이동
	# 무기 버튼 3칸: 포탄, (캐릭터마다 다른) 특별 무기, 세 갈래
	for k in range(2):
		var b := GameUI.button(stage, "", Rect2(8 + k * 238, 1116, 230, 156), Color("#3a4a5e"), _pick_slot.bind(k), 28)
		_weapon_buttons[k] = b
	for spec in [["◀", -1, 490.0], ["▶", 1, 604.0]]:
		var b := GameUI.button(stage, spec[0], Rect2(spec[2], 1116, 108, 156), Color("#4a5a3e"), func(): pass, 48)
		b.button_down.connect(func(): _moving = spec[1])
		b.button_up.connect(func(): _moving = 0)
	banner = GameUI.label(stage, "", 72, Rect2(0, 420, 720, 220))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 16)
	fx = Fx.new()
	fx.size = STAGE_SIZE
	stage.add_child(fx)


func _center_stage() -> void:
	stage.position = ((get_viewport_rect().size - STAGE_SIZE) / 2.0).floor()


func _draw_chips() -> void:
	var list := []
	for k in range(seats.size()):
		var t: Dictionary = rules.tanks[k] if k < rules.tanks.size() else {"hp": 0, "alive": false}
		list.append({"name": seats[k]["name"] + (" (나)" if k == my_seat else ""), "color": CannonRules.COLORS[k],
				"icon": rules.icon(k), "value": "❤ %d" % t["hp"] if t["alive"] else "💀",
				"active": phase == "play" and rules.turn == k and rules.winner == -1, "out": not t["alive"]})
	GameUI.draw_chips(chips, list, turn_left / CannonRules.TURN_TIME if phase == "play" and not rules.flying else -1.0, _clock)


func _refresh_weapons() -> void:
	if rules.tanks.size() <= my_seat:
		return
	var slots := rules.weapon_slots(my_seat)
	for k in _weapon_buttons:
		var b: Button = _weapon_buttons[k]
		var wid: String = slots[k]
		var w: Dictionary = CannonRules.WEAPONS[wid]
		var n := rules.ammo(my_seat, wid)
		b.text = "%s\n%s\n%s" % [w["icon"], w["name"], "∞" if wid == rules.basic_of(my_seat) else "×%d" % n]
		b.disabled = n <= 0
		b.modulate = Color(1, 0.92, 0.55) if wid == weapon else Color(1, 1, 1, 0.75)
	view.aim_weapon = weapon


func _pick_slot(k: int) -> void:
	var wid: String = rules.weapon_slots(my_seat)[k]
	if rules.ammo(my_seat, wid) <= 0:
		return
	weapon = wid
	Sfx.play("move", 1.2)
	_refresh_weapons()


func _pick_weapon(wid: String) -> void:
	if rules.ammo(my_seat, wid) <= 0:
		return
	weapon = wid
	_refresh_weapons()


func _overlay_panel() -> Control:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.08, 0.12, 0.18, 0.94)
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
		var b := GameUI.button(o, names[k], Rect2(40 + k * 220, y + 56, 200, 100), Color("#3a4a5e"), _on_choice.bind(buttons, k, on_pick), 28)
		buttons.append(b)
	GameUI.highlight(buttons, chosen)


func _on_choice(buttons: Array, k: int, on_pick: Callable) -> void:
	on_pick.call(k)
	_save()
	GameUI.highlight(buttons, k)
	Sfx.play("move")


# 캐릭터 고르기 칸: 6명을 3칸씩 2줄로, 아래에 설명 한 줄
func _char_picker(o: Control, y: float) -> void:
	GameUI.label(o, "내 캐릭터", 30, Rect2(0, y, 720, 46))
	var buttons := []
	for k in range(CannonRules.CHAR_ORDER.size()):
		var cid: String = CannonRules.CHAR_ORDER[k]
		var ch: Dictionary = CannonRules.CHARACTERS[cid]
		var r := Rect2(40 + (k % 3) * 220, y + 50 + (k / 3) * 112, 200, 104)
		var b := GameUI.button(o, "%s %s" % [ch["icon"], ch["name"]], r, Color("#3a4a5e"), _on_char.bind(buttons, k), 24)
		buttons.append(b)
	GameUI.highlight(buttons, CannonRules.CHAR_ORDER.find(my_char))
	_char_desc = GameUI.label(o, "", 23, Rect2(20, y + 274, 680, 108))
	_char_desc.add_theme_color_override("font_color", Color("#ffe08a"))
	_show_char_desc()


func _on_char(buttons: Array, k: int) -> void:
	my_char = CannonRules.CHAR_ORDER[k]
	_save()
	GameUI.highlight(buttons, k)
	_show_char_desc()
	Sfx.play("move")
	if not practice:
		if Net.is_host:
			_chars[Net.my_id()] = my_char
			Net.send_game("chars", {"c": _chars})
			_refresh_waiting_names()
		else:
			Net.send_game("char", {"c": my_char})


func _show_char_desc() -> void:
	if _char_desc == null:
		return
	var ch: Dictionary = CannonRules.CHARACTERS[my_char]
	var b: Dictionary = CannonRules.WEAPONS[ch["basic"]]
	var s: Dictionary = CannonRules.WEAPONS[ch["special"]]
	_char_desc.text = "%s %s · 체력 %d\n기본 %s %s ∞ · 특별 %s %s ×%d\n✨ %s" % [ch["icon"], ch["name"], ch["hp"],
			b["icon"], b["name"], s["icon"], s["name"], ch["count"], ch["trait"]]


func _open_prep() -> void:
	phase = "prep"
	var o := _overlay_panel()
	GameUI.label(o, "💥 포탄 언덕", 56, Rect2(0, 30, 720, 80))
	GameUI.label(o, "화면을 뒤로 당겼다 놓으면 반대쪽으로 쏴요.\n바람을 읽고 상대 대포를 맞혀요! 마지막까지 남으면 승리.", 26, Rect2(20, 110, 680, 90))
	_char_picker(o, 210)
	_choice_row(o, "상대 수", 600, ["🤖 1명", "🤖 2명", "🤖 3명"], ai_count - 1, func(i): ai_count = i + 1)
	_choice_row(o, "상대 세기", 775, CannonAI.LEVELS.map(func(l): return l["name"]), ai_level, func(i): ai_level = i)
	GameUI.button(o, "▶ 시작!", Rect2(40, 950, 640, 140), Color("#3d6a4f"), _start_practice, 48)
	GameUI.button(o, "나가기", Rect2(40, 1110, 640, 100), Color("#5a3d3d"), _go_lobby, 34)


func _start_practice() -> void:
	seats = [{"name": Net.my_name, "ai": null, "id": 1}]
	var chars := [my_char]
	for k in range(ai_count):
		var ai := CannonAI.new()
		ai.setup(ai_level, randi())
		seats.append({"name": "🤖 " + CannonAI.LEVELS[ai_level]["name"], "ai": ai, "id": 0})
		chars.append(ai.pick_char())
	my_seat = 0
	_begin(randi(), chars)


func _open_waiting() -> void:
	phase = "waiting"
	_chars[Net.my_id()] = my_char
	var o := _overlay_panel()
	GameUI.label(o, "💥 포탄 언덕", 56, Rect2(0, 40, 720, 80))
	_waiting_names = GameUI.label(o, "", 32, Rect2(0, 120, 720, 200))
	_refresh_waiting_names()
	_char_picker(o, 330)
	if Net.is_host:
		var go := GameUI.button(o, "", Rect2(40, 740, 640, 150), Color("#3d6a4f"), _host_start, 44)
		go.name = "go"
		_update_go_button()
		Net.send_game("chars", {"c": _chars})
	else:
		GameUI.label(o, "방장이 시작하기를 기다려요…", 32, Rect2(0, 760, 720, 80))
		Net.send_game("char", {"c": my_char})
	GameUI.button(o, "나가기", Rect2(40, 1050, 640, 110), Color("#5a3d3d"), _go_lobby, 34)


# 기다리는 화면의 사람 목록 (고른 캐릭터 그림과 함께)
func _refresh_waiting_names() -> void:
	if _waiting_names == null or not is_instance_valid(_waiting_names):
		return
	var ids := Net.seat_ids(4)
	var lines := []
	for id in ids:
		var cid: String = _chars.get(id, "")
		var icon: String = CannonRules.CHARACTERS[cid]["icon"] if CannonRules.CHARACTERS.has(cid) else "❔"
		lines.append("%s %s%s" % [icon, Net.name_of(id), " (나)" if id == Net.my_id() else ""])
	_waiting_names.text = "\n".join(lines)


func _update_go_button() -> void:
	if _overlay == null or not _overlay.has_node("go"):
		return
	var need := Net.seat_ids(4).size() - 1
	var b: Button = _overlay.get_node("go")
	b.disabled = _hellos.size() < need
	b.text = "▶ 시작!" if not b.disabled else "친구 화면을 기다려요 (%d/%d)" % [_hellos.size(), need]


func _host_start() -> void:
	var seed_value := randi()
	var chars := _seat_chars()
	Net.send_game("go", {"seed": seed_value, "chars": chars})
	_start_net(seed_value, chars)


# 자리 순서대로 고른 캐릭터 (안 고른 사람은 냥포병)
func _seat_chars() -> Array:
	var out := []
	for id in Net.seat_ids(4):
		out.append(_chars.get(id, "cat"))
	return out


func _start_net(seed_value: int, chars: Array) -> void:
	seats = []
	for id in Net.seat_ids(4):
		seats.append({"name": Net.name_of(id), "ai": null, "id": id})
	_begin(seed_value, chars)


# ═══════════════ 경기 ═══════════════

func _begin(seed_value: int, chars: Array) -> void:
	_close_overlay()
	_last_chars = chars
	rules = CannonRules.new()
	rules.setup(seats.size(), seed_value, chars)
	view.rules = rules
	view.my_seat = my_seat
	view.aim_seat = -1
	weapon = rules.basic_of(my_seat)
	phase = "play"
	_synced_tc = 0
	_pending_sync = {}
	_sent_aim = false
	Sfx.play("level")
	_consume_events()
	_refresh_weapons()


func _authority() -> bool:
	return practice or Net.is_host


func _my_turn_now() -> bool:
	if phase != "play" or rules.flying or rules.winner != -1 or rules.turn != my_seat or _sent_aim:
		return false
	if not rules.tanks[my_seat]["alive"]:
		return false
	return _authority() or rules.turn_count == _synced_tc


func _process(delta: float) -> void:
	_clock += delta
	chips.queue_redraw()
	if phase != "play":
		return
	if rules.flying:
		status.text = "💨 슈웅…"
		status.add_theme_color_override("font_color", Color.WHITE)
		rules.step(delta)
		_consume_events()
		if not rules.flying:
			_after_flight()
		return
	turn_left -= delta
	_update_status()
	if _moving != 0 and _my_turn_now():
		rules.move(my_seat, _moving * MOVE_STEP * delta)
	var seat: Dictionary = seats[rules.turn]
	if _authority() and seat["ai"] != null and rules.winner == -1:
		_ai_wait -= delta
		if _ai_wait <= 0.0:
			var pick: Dictionary = (seat["ai"] as CannonAI).choose(rules, rules.turn)
			_do_fire(rules.turn, pick["weapon"], pick["angle"], pick["power"], pick["x"])
		else:
			# 생각하는 동안 포신을 슬슬 돌림 (보기 좋게)
			rules.tanks[rules.turn]["angle"] = 90.0 + sin(_clock * 2.0) * 40.0
		return
	if turn_left <= -1.0 and _authority() and rules.winner == -1:
		# 시간 초과: 넘김
		rules.skip_turn()
		_consume_events()
		if not practice:
			Net.send_game("sync", {"tc": rules.turn_count, "snap": rules.snapshot()})
	_update_status()


func _update_status() -> void:
	if rules.winner != -1:
		status.text = ""
	elif rules.turn == my_seat and rules.tanks[my_seat]["alive"]:
		status.text = "내 차례! 화면을 뒤로 당겼다 놓아요  ⏱%d" % maxi(0, ceili(turn_left))
		status.add_theme_color_override("font_color", Color("#ffe08a"))
	else:
		status.text = "%s %s 차례…" % [rules.icon(rules.turn), seats[rules.turn]["name"]]
		status.add_theme_color_override("font_color", Color.WHITE)


# 심판(혼자 하기·방장)만: 쏘고 모두에게 알림
func _do_fire(seat: int, wid: String, angle: float, power: float, x: float) -> void:
	var tc := rules.turn_count
	if rules.fire(seat, wid, angle, power, x):
		if not practice:
			Net.send_game("fire", {"tc": tc, "seat": seat, "w": wid, "a": angle, "p": power, "x": x})
		_consume_events()


# 포탄 연출이 끝남
func _after_flight() -> void:
	view.aim_seat = -1
	_sent_aim = false
	if not practice and Net.is_host:
		Net.send_game("sync", {"tc": rules.turn_count, "snap": rules.snapshot()})
	elif not _pending_sync.is_empty():
		_apply_sync(_pending_sync)
		_pending_sync = {}
	_refresh_weapons()


func _consume_events() -> void:
	var evs := rules.events.duplicate()
	rules.events.clear()
	for e in evs:
		view.handle_event(e)
		match e["t"]:
			"fire":
				Sfx.play("send", 0.7 + float(e["power"]) * 0.4)
			"explode":
				Sfx.play("hit", 1.2 - float(e["r"]) / 100.0)
				GameUI.vibrate(60)
			"damage":
				if e["seat"] == my_seat and not e.get("fall", false):
					GameUI.vibrate(150)
				elif e["seat"] != rules.turn and not e.get("fall", false):
					_show_banner("명중!", 0.6)
			"dead":
				Sfx.play("lose" if e["seat"] == my_seat else "clear3")
				_show_banner("%s 탈락!" % rules.icon(e["seat"]), 0.9)
			"turn":
				turn_left = CannonRules.TURN_TIME
				_ai_wait = randf_range(0.9, 1.5)
				var wv: float = e["wind"]
				var arrows := "◀".repeat(clampi(int(absf(wv) / 50.0) + 1, 1, 3)) if wv < 0 else "▶".repeat(clampi(int(absf(wv) / 50.0) + 1, 1, 3))
				wind_label.text = "🍃 바람 %s %d" % [arrows, int(absf(wv))] if absf(wv) >= 1.0 else "🍃 바람 없음"
				# 내 캐릭터 특징도 짧게 (예: "🐱 균형 감각")
				var trait_name: String = String(rules.char_of(my_seat)["trait"]).split(":")[0]
				wind_label.text += "    %s %s" % [rules.icon(my_seat), trait_name]
				if rules.tanks[e["seat"]].get("stuck", false):
					_show_banner("🍯 꿀에 붙어서\n못 움직여요", 0.8)
				if e["seat"] == my_seat:
					_show_banner("내 차례!", 0.6)
					Sfx.play("level", 1.2, -6.0)
				if rules.ammo(my_seat, weapon) <= 0:
					weapon = rules.basic_of(my_seat)
				_refresh_weapons()
			"end":
				get_tree().create_timer(1.2).timeout.connect(_show_result)


# ─── 조준: 당겼다 놓기 ───

func _input(event: InputEvent) -> void:
	if _overlay != null or not _my_turn_now():
		_aim_from = Vector2(-1, -1)
		return
	if event is InputEventScreenTouch and event.index == 0:
		var p: Vector2 = event.position - stage.position
		if event.pressed:
			if p.y > MAP_POS.y and p.y < MAP_POS.y + CannonRules.H - 40.0:
				_aim_from = p
		elif _aim_from.x >= 0.0:
			var pull: Vector2 = _aim_from - p
			_aim_from = Vector2(-1, -1)
			view.aim_seat = -1
			if pull.length() < 25.0:
				return   # 살짝 대고 떼면 취소
			_release(_angle_of(pull), clampf(pull.length() / PULL_FULL, 0.05, 1.0))
	elif event is InputEventScreenDrag and event.index == 0 and _aim_from.x >= 0.0:
		var p: Vector2 = event.position - stage.position
		var pull: Vector2 = _aim_from - p
		view.aim_seat = my_seat
		view.aim_angle = _angle_of(pull)
		view.aim_power = clampf(pull.length() / PULL_FULL, 0.0, 1.0) if pull.length() >= 25.0 else 0.0


# 당긴 방향의 반대(= 손가락 시작 → 지금의 반대)로 쏘는 각도. 아래로는 못 쏨(0~180도)
func _angle_of(pull: Vector2) -> float:
	var a := rad_to_deg(atan2(-pull.y, pull.x))
	if a < 0.0:
		a = 0.0 if a > -90.0 else 180.0
	return a


func _release(angle: float, power: float) -> void:
	var x: float = rules.tanks[my_seat]["x"]
	if _authority():
		_do_fire(my_seat, weapon, angle, power, x)
	else:
		_sent_aim = true
		rules.tanks[my_seat]["angle"] = angle
		Net.send_game("aim", {"tc": rules.turn_count, "w": weapon, "a": angle, "p": power, "x": x})
		get_tree().create_timer(2.5).timeout.connect(func():
			if not rules.flying:
				_sent_aim = false)


# ═══════════════ 연결 ═══════════════

func _on_msg(id: int, kind: String, data: Dictionary) -> void:
	match kind:
		"hello":
			if Net.is_host:
				_hellos[id] = true
				_update_go_button()
		"go":
			if not Net.is_host:
				_start_net(int(data["seed"]), data.get("chars", []))
		"char":
			# 방장: 손님이 캐릭터를 고름 → 모두에게 목록을 다시 알림
			if Net.is_host:
				var cid := String(data.get("c", "cat"))
				_chars[id] = cid if CannonRules.CHARACTERS.has(cid) else "cat"
				Net.send_game("chars", {"c": _chars})
				_refresh_waiting_names()
		"chars":
			if not Net.is_host:
				_chars = data.get("c", {})
				_refresh_waiting_names()
		"aim":
			if Net.is_host and phase == "play" and not rules.flying:
				var seat := Net.seat_ids(4).find(id)
				if seat == rules.turn and int(data["tc"]) == rules.turn_count:
					_do_fire(seat, String(data["w"]), float(data["a"]), float(data["p"]), float(data["x"]))
		"fire":
			if not Net.is_host and phase == "play" and int(data["tc"]) == rules.turn_count and not rules.flying:
				rules.fire(int(data["seat"]), String(data["w"]), float(data["a"]), float(data["p"]), float(data["x"]))
				_consume_events()
		"sync":
			if not Net.is_host and phase == "play":
				if rules.flying:
					_pending_sync = data   # 내 화면의 포탄이 다 끝난 뒤 맞춤
				else:
					_apply_sync(data)


func _apply_sync(data: Dictionary) -> void:
	var before_turn := rules.turn
	var before_tc := rules.turn_count
	rules.events.clear()
	rules.apply_snapshot(data["snap"])
	_synced_tc = int(data["tc"])
	_sent_aim = false
	if rules.turn != before_turn or rules.turn_count != before_tc:
		# 내 계산과 차례가 달랐으면(빠진 신호 등) 방장 것을 따르고 알림만 다시
		rules.events.append({"t": "turn", "seat": rules.turn, "wind": rules.wind})
	if rules.winner != -1 and phase == "play":
		rules.events.append({"t": "end", "winner": rules.winner})
	_consume_events()
	_refresh_weapons()


func _on_player_left(id: int) -> void:
	if not Net.is_host or phase != "play":
		return
	var seat := Net.seat_ids(4).find(id)
	if seat >= 0 and not rules.flying:
		rules.remove_seat(seat)
		_consume_events()
		Net.send_game("sync", {"tc": rules.turn_count, "snap": rules.snapshot()})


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
	(o as ColorRect).color = Color(0.08, 0.12, 0.18, 0.78)
	if win:
		for k in range(4):
			fx.burst(Vector2(120 + k * 160, 260), CannonRules.COLORS[k], 26, 600.0, 10.0)
	var title := "🏆 승리!" if win else ("🤝 무승부" if w == -2 else "%s %s 승리" % [rules.icon(w), seats[w]["name"]])
	var t := GameUI.label(o, title, 72 if win or w == -2 else 52, Rect2(0, 120, 720, 150))
	t.pivot_offset = Vector2(360, 75)
	t.scale = Vector2(0.4, 0.4)
	create_tween().tween_property(t, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var order := range(seats.size())
	order.sort_custom(func(a, b): return int(rules.tanks[a]["hp"]) > int(rules.tanks[b]["hp"]))
	var lines := []
	for k in order:
		var tk: Dictionary = rules.tanks[k]
		lines.append("%s %s   %s" % [rules.icon(k), seats[k]["name"] + (" (나)" if k == my_seat else ""), "❤ %d" % tk["hp"] if tk["alive"] else "💀"])
	GameUI.label(o, "\n".join(lines), 36, Rect2(0, 300, 720, 280))
	if _authority():
		GameUI.button(o, "🔁 한 번 더", Rect2(40, 800, 640, 150), Color("#3d6a4f"), _on_again_pressed, 46)
	else:
		GameUI.label(o, "방장이 한 번 더를 누르기를 기다려요", 28, Rect2(0, 830, 720, 80))
	GameUI.button(o, "나가기", Rect2(40, 990, 640, 120), Color("#5a3d3d"), _go_lobby, 38)


func _on_again_pressed() -> void:
	var seed_value := randi()
	if not practice:
		Net.send_game("go", {"seed": seed_value, "chars": _last_chars})
	_begin(seed_value, _last_chars)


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
