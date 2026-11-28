# ⚔️ 왕국 대전: 판 그리기 (풀밭, 강, 다리, 성, 병사, 날아가는 것, 마법 연출).
# 규칙은 모르고, 받은 "모습(state)"만 그린다. 혼자 하기든 손님 폰이든 똑같이 쓴다.
#
# state = {"units": [{id, card, side, x, y, hp, max, air, dep, frz, face, sw, tower, awake}, ...],
#          "proj": [{k, x, y}, ...]}
# push_state()로 새 모습을 받으면, 이전 모습과 새 모습 사이를 부드럽게 이어 그린다(보간).
# my_side가 1(위쪽 편)이면 판을 180° 돌려서 내 성이 항상 아래에 보이게 한다.
class_name KingdomView
extends Control

const MINE := Color("#3a86ff")      # 내 편 색
const ENEMY := Color("#e63946")     # 상대 편 색
const GRASS_A := Color("#5fae4c")
const GRASS_B := Color("#58a446")
const RIVER := Color("#3b9be0")
const RIVER_LIGHT := Color("#7cc6fe")
const WOOD := Color("#a8743f")
const WOOD_DARK := Color("#7a5029")
const STONE := Color("#9a9ca8")
const STONE_DARK := Color("#5d6070")

var tile := 35.0                   # 한 칸의 화면 크기(px)
var my_side := 0
var ghost := {}                    # 끌어 놓는 중인 카드 {card, pos(판 자리), ok}
var show_zones := false            # 놓을 수 있는 곳 표시
var zones: Array = []              # 놓을 수 있는 네모들 (판 좌표)
var clock := 0.0                   # 그리기용 시계 (물결, 통통 튀기)

var _prev := {}                    # 아이디 → 이전 모습
var _cur := {}                     # 아이디 → 새 모습
var _proj_prev := []
var _proj := []
var _recv_at := 0.0                # 새 모습을 받은 시각
var _interval := 0.05              # 모습이 오는 간격 (보간 길이)
var _seen := {}                    # 아이디 → 처음 본 시각 (나타날 때 톡 커지기)
var _flash := {}                   # 아이디 → 번쩍 남은 시간 (맞았을 때)
var _lunge := {}                   # 아이디 → 찌르기 남은 시간
var _fx: Array = []                # 연출 목록 {type, pos, t, dur, ...}
var _ruins: Array = []             # 부서진 성 자리 [{pos, king}]
var _tower_home := {}              # 성 아이디 → {pos, side, king} (부서진 자리 기억)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false


# ─── 좌표 바꾸기 ───

# 판 자리(칸) → 이 노드 안의 화면 자리(px)
func to_screen(p: Vector2) -> Vector2:
	var q := p if my_side == 0 else Vector2(KingdomCards.W - p.x, KingdomCards.H - p.y)
	return q * tile


# 화면 자리(px) → 판 자리(칸)
func to_world(s: Vector2) -> Vector2:
	var q := s / tile
	return q if my_side == 0 else Vector2(KingdomCards.W - q.x, KingdomCards.H - q.y)


func board_size() -> Vector2:
	return Vector2(KingdomCards.W, KingdomCards.H) * tile


# 새 경기: 이전 경기의 모습과 연출을 모두 지운다
func reset() -> void:
	_prev = {}
	_cur = {}
	_proj_prev = []
	_proj = []
	_seen = {}
	_flash = {}
	_lunge = {}
	_fx = []
	_ruins = []
	_tower_home = {}
	ghost = {}
	show_zones = false


# ─── 모습 받기 ───

func push_state(state: Dictionary, interval: float) -> void:
	_interval = clampf(interval, 0.03, 0.25)
	_prev = _cur
	_proj_prev = _proj
	_cur = {}
	for u in state["units"]:
		_cur[u["id"]] = u
		if not _seen.has(u["id"]):
			_seen[u["id"]] = clock
		elif _prev.has(u["id"]) and int(u["sw"]) != int(_prev[u["id"]]["sw"]):
			_lunge[u["id"]] = 0.16
		if u["tower"] != "" and not _tower_home.has(u["id"]):
			_tower_home[u["id"]] = {"pos": Vector2(u["x"], u["y"]), "side": u["side"], "king": u["tower"] == "king"}
	_proj = state["proj"]
	_recv_at = clock


# 규칙 쪽 사건을 받아 연출을 만든다
func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"hit":
			_flash[e["id"]] = 0.12
			if _cur.has(e["id"]) and _cur[e["id"]]["tower"] != "":
				# 피해 숫자는 성 옆에서 떠오른다 (체력 숫자와 겹치지 않게 좌우로 흩음)
				var side_x := randf_range(1.2, 1.9) * (1.0 if randf() < 0.5 else -1.0)
				_fx.append({"type": "num", "pos": e["pos"] + Vector2(side_x, 0.0), "t": 0.0, "dur": 0.8, "text": "-%d" % int(e["amt"])})
		"die":
			_fx.append({"type": "puff", "pos": e["pos"], "t": 0.0, "dur": 0.45, "air": e.get("air", false)})
		"play":
			_fx.append({"type": "spawn", "pos": e["pos"], "t": 0.0, "dur": 0.5, "side": e["side"]})
		"cast":
			if e["card"] == "fireball":
				_fx.append({"type": "flight", "from": e["from"], "pos": e["pos"], "t": 0.0, "dur": e["travel"]})
			elif e["card"] == "arrows":
				_fx.append({"type": "rain", "pos": e["pos"], "t": 0.0, "dur": e["travel"],
						"r": KingdomCards.CARDS["arrows"]["radius"], "side": e["side"]})
		"spell":
			var col := Color("#ff8a3d")
			if e["card"] == "freeze":
				col = Color("#9be7ff")
			elif e["card"] == "arrows":
				col = Color("#ffe08a")
			_fx.append({"type": "ring", "pos": e["pos"], "t": 0.0, "dur": 0.5, "r": e["r"], "color": col})
		"boom":
			var bc := Color("#c77dff") if e["kind"] == "orb" else Color("#ff8a3d")
			_fx.append({"type": "ring", "pos": e["pos"], "t": 0.0, "dur": 0.3, "r": e["r"], "color": bc})
		"tower_down":
			_ruins.append({"pos": e["pos"], "king": e["kind"] == "king"})
			_fx.append({"type": "ring", "pos": e["pos"], "t": 0.0, "dur": 0.7, "r": 3.5, "color": Color("#ffd166")})
			_fx.append({"type": "puff", "pos": e["pos"], "t": 0.0, "dur": 0.9, "big": true})


# 손님 폰: 놓았다고 보낸 자리에 잠깐 표시 (방장 답을 기다리는 동안)
func mark_pending(world_pos: Vector2) -> void:
	_fx.append({"type": "spawn", "pos": world_pos, "t": 0.0, "dur": 0.6, "side": my_side})


func _process(delta: float) -> void:
	clock += delta
	for id in _flash.keys():
		_flash[id] -= delta
		if _flash[id] <= 0.0:
			_flash.erase(id)
	for id in _lunge.keys():
		_lunge[id] -= delta
		if _lunge[id] <= 0.0:
			_lunge.erase(id)
	for f in _fx:
		f["t"] += delta
	_fx = _fx.filter(func(f): return f["t"] < f["dur"])
	queue_redraw()


# 지금 그릴 자리 (이전 → 새 모습 사이)
func _alpha() -> float:
	return clampf((clock - _recv_at) / _interval, 0.0, 1.0)


func _unit_pos(u: Dictionary) -> Vector2:
	var p := Vector2(u["x"], u["y"])
	if _prev.has(u["id"]):
		var q: Dictionary = _prev[u["id"]]
		p = Vector2(q["x"], q["y"]).lerp(p, _alpha())
	return p


# 판에 있는 병사의 지금 화면 자리 (감정 표현 말풍선 등에 씀)
func tower_screen_pos(side: int, kind: String) -> Vector2:
	for u in _cur.values():
		if u["side"] == side and u["tower"] == kind:
			return to_screen(Vector2(u["x"], u["y"]))
	return to_screen(KingdomCards.for_side(KingdomCards.KING_POS, side))


# ═══════════════ 그리기 ═══════════════

func _draw() -> void:
	_draw_ground()
	if show_zones:
		_draw_zones()
	for r in _ruins:
		_draw_ruin(r)
	# 성·건물·땅 병사를 화면 아래쪽일수록 앞에 오게 (y 순서)
	var ground := []
	var flying := []
	for u in _cur.values():
		(flying if u["air"] else ground).append(u)
	ground.sort_custom(func(a, b): return to_screen(_unit_pos(a)).y < to_screen(_unit_pos(b)).y)
	for u in ground:
		if u["tower"] != "":
			_draw_tower(u)
		else:
			_draw_unit(u)
	for u in flying:
		_draw_unit(u)
	_draw_projectiles()
	_draw_effects()
	if not ghost.is_empty():
		_draw_ghost()


func _draw_ground() -> void:
	var w := int(KingdomCards.W)
	var h := int(KingdomCards.H)
	draw_rect(Rect2(Vector2.ZERO, board_size()), GRASS_A)
	# 바둑판 무늬 풀밭
	for y in range(h):
		for x in range(w):
			if (x + y) % 2 == 0:
				draw_rect(Rect2(Vector2(x, y) * tile, Vector2(tile, tile)), GRASS_B)
	# 흙길: 다리에서 각 성으로
	var path_col := Color(0.86, 0.75, 0.52, 0.35)
	for side in range(2):
		var king := KingdomCards.for_side(KingdomCards.KING_POS, side)
		for lane in range(2):
			var pr := KingdomCards.for_side(KingdomCards.PRINCESS_POS[lane], side)
			var bx: float = pr.x   # 작은 성과 같은 쪽 다리
			var edge := KingdomCards.RIVER_BOTTOM + 0.5 if side == 0 else KingdomCards.RIVER_TOP - 0.5
			draw_line(to_screen(Vector2(bx, edge)), to_screen(pr), path_col, tile * 1.1)
			draw_line(to_screen(pr), to_screen(king), path_col, tile * 0.9)
	# 강 (물결이 흘러감)
	var top := to_screen(Vector2(0, KingdomCards.RIVER_TOP))
	var bottom := to_screen(Vector2(KingdomCards.W, KingdomCards.RIVER_BOTTOM))
	var river_rect := Rect2(Vector2(0, minf(top.y, bottom.y)), Vector2(board_size().x, absf(bottom.y - top.y)))
	draw_rect(river_rect, RIVER)
	draw_rect(Rect2(river_rect.position, Vector2(river_rect.size.x, 4)), Color(0.2, 0.45, 0.3, 0.6))
	draw_rect(Rect2(river_rect.position + Vector2(0, river_rect.size.y - 4), Vector2(river_rect.size.x, 4)), Color(0.2, 0.45, 0.3, 0.6))
	for k in range(9):
		var wx := fmod(k * 83.0 + clock * 26.0, river_rect.size.x + 60.0) - 30.0
		var wy := river_rect.position.y + 14.0 + (k % 3) * 20.0
		draw_line(Vector2(wx, wy), Vector2(wx + 26, wy), RIVER_LIGHT, 3.0)
	# 다리 (나무 판자)
	for bx in KingdomCards.BRIDGES:
		var a := to_screen(Vector2(bx - KingdomCards.BRIDGE_HALF, KingdomCards.RIVER_TOP - 0.25))
		var b := to_screen(Vector2(bx + KingdomCards.BRIDGE_HALF, KingdomCards.RIVER_BOTTOM + 0.25))
		var r := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
		draw_rect(r, WOOD)
		var plank := r.size.y / 6.0
		for i in range(1, 6):
			draw_line(Vector2(r.position.x, r.position.y + i * plank), Vector2(r.end.x, r.position.y + i * plank), WOOD_DARK, 2.0)
		draw_rect(r, WOOD_DARK, false, 3.0)


# 끌어 놓는 동안: 놓을 수 없는 곳은 붉게, 놓을 수 있는 곳은 테두리
func _draw_zones() -> void:
	draw_rect(Rect2(Vector2.ZERO, board_size()), Color(0.9, 0.1, 0.1, 0.22))
	for r in zones:
		var a := to_screen(r.position)
		var b := to_screen(r.end)
		var sr := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
		# 붉은 칠을 덮어 지우는 대신, 놓을 수 있는 곳을 밝은 풀색으로 다시 칠한다
		draw_rect(sr, Color(0.55, 0.85, 0.45, 0.45))
		draw_rect(sr, Color(1, 1, 1, 0.7), false, 3.0)


func _emoji(text: String, center: Vector2, font_size: float, color := Color.WHITE, flip := false) -> void:
	var font := get_theme_default_font()
	var fs := int(font_size)
	if flip:
		draw_set_transform(center, 0.0, Vector2(-1, 1))
		draw_string(font, Vector2(-fs, fs * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, fs * 2, fs, color)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_string(font, center + Vector2(-fs, fs * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, fs * 2, fs, color)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE, outline := 6) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, outline, Color(0, 0, 0, color.a))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)


func _team(side: int) -> Color:
	return MINE if side == my_side else ENEMY


func _hp_bar(center: Vector2, width: float, ratio: float, side: int, big := false) -> void:
	var h := 9.0 if big else 6.0
	var r := Rect2(center - Vector2(width / 2.0, h / 2.0), Vector2(width, h))
	draw_rect(r.grow(2), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(r.position, Vector2(width * clampf(ratio, 0.0, 1.0), h)), _team(side).lightened(0.15))


func _draw_tower(u: Dictionary) -> void:
	var c := to_screen(_unit_pos(u))
	var king: bool = u["tower"] == "king"
	var info: Dictionary = KingdomCards.KING if king else KingdomCards.PRINCESS
	var half: float = info["radius"] * tile * 1.05
	var team := _team(u["side"])
	var flash: bool = _flash.has(u["id"])
	# 그림자
	draw_circle(c + Vector2(4, half * 0.7), half * 1.05, Color(0, 0, 0, 0.18))
	# 돌 몸통 + 성가퀴(위쪽 톱니)
	var body := Rect2(c - Vector2(half, half * 0.85), Vector2(half * 2, half * 1.85))
	draw_rect(body, STONE.lightened(0.4) if flash else STONE)
	var notch := half * 2.0 / 5.0
	for i in range(0, 5, 2):
		draw_rect(Rect2(body.position + Vector2(i * notch, -notch * 0.7), Vector2(notch, notch * 0.7)), STONE)
	draw_rect(body, STONE_DARK, false, 3.0)
	# 편 색 깃발 띠와 문
	draw_rect(Rect2(body.position + Vector2(0, half * 0.55), Vector2(body.size.x, half * 0.32)), team)
	draw_rect(Rect2(c + Vector2(-half * 0.28, half * 0.35), Vector2(half * 0.56, half * 0.65)), Color("#4a3426"))
	# 맨 위 그림
	if king:
		_emoji("👑", c + Vector2(0, -half * 0.25), half * 0.95)
		if not u["awake"]:
			_emoji("💤", c + Vector2(half * 0.9, -half * 0.9), half * 0.5)
	else:
		_emoji("🏹", c + Vector2(0, -half * 0.2), half * 0.8)
	if u["frz"]:
		draw_rect(body, Color(0.6, 0.9, 1.0, 0.45))
	# 체력 막대 + 숫자: 판 가운데 쪽에 단다 (큰 성은 판 끝에 붙어 있어서 바깥에 달면 가려진다)
	var mine: bool = u["side"] == my_side
	var outward := not mine   # 작은 성: 상대 성은 위, 내 성은 아래
	if king:
		outward = mine        # 큰 성: 상대 성은 아래, 내 성은 위
	var bar_y := -half * 1.45 if outward else half * 1.3
	_hp_bar(c + Vector2(0, bar_y), half * 2.1, float(u["hp"]) / float(u["max"]), u["side"], true)
	_text(str(int(ceil(u["hp"]))), c + Vector2(0, bar_y + (-16 if outward else 16)), 18, Color.WHITE, 5)


func _draw_ruin(r: Dictionary) -> void:
	var c := to_screen(r["pos"])
	var s := tile * (1.6 if r["king"] else 1.2)
	draw_circle(c, s, Color(0.3, 0.28, 0.25, 0.55))
	for k in range(6):
		var a := k * 1.7
		draw_rect(Rect2(c + Vector2(cos(a), sin(a)) * s * 0.6 - Vector2(6, 6), Vector2(12, 10)), STONE_DARK)


func _draw_unit(u: Dictionary) -> void:
	var c: Dictionary = KingdomCards.CARDS.get(u["card"], {})
	if c.is_empty():
		return
	var p := to_screen(_unit_pos(u))
	var r: float = c["radius"] * tile
	var team := _team(u["side"])
	var moving := _prev.has(u["id"]) and Vector2(_prev[u["id"]]["x"], _prev[u["id"]]["y"]).distance_to(Vector2(u["x"], u["y"])) > 0.001
	var deploying: bool = u["dep"]
	var alpha := 0.55 if deploying else 1.0
	# 나타날 때 톡 커지기
	var age: float = clock - float(_seen.get(u["id"], clock))
	var pop := clampf(age / 0.18, 0.0, 1.0)
	var scale_now := lerpf(0.4, 1.0, pop) + 0.15 * sin(pop * PI)
	# 걸을 때 통통, 공격할 때 앞으로 찌르기
	var offset := Vector2.ZERO
	if moving and not u["frz"]:
		offset.y = -absf(sin(clock * 11.0 + u["id"])) * 4.0
	var screen_face: float = u["face"] * (1.0 if my_side == 0 else -1.0)
	if _lunge.has(u["id"]):
		var k: float = _lunge[u["id"]] / 0.16
		var toward := Vector2(screen_face * 0.6, -1.0 if u["side"] == my_side else 1.0).normalized()
		offset += toward * sin(k * PI) * r * 0.5
	var lift := Vector2(0, -tile * 0.9) if u["air"] else Vector2.ZERO
	# 그림자, 편 색 발판(발밑 타원) + 편 색 테두리 — 한눈에 내 편·상대 편이 보이게
	draw_set_transform(p + Vector2(0, r * 0.62), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, r * 1.15, Color(0, 0, 0, 0.25 * alpha))
	var feet := team
	feet.a = 0.95 * alpha
	draw_circle(Vector2.ZERO, r * 0.95 * scale_now, feet)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var base := team
	base.a = 0.45 * alpha
	draw_circle(p + lift + offset * 0.3, r * 0.95 * scale_now, base)
	var rim := team.lightened(0.25)
	rim.a = alpha
	draw_arc(p + lift + offset * 0.3, r * 0.95 * scale_now, 0, TAU, 24, rim, 3.0)
	# 그림
	var col := Color(1, 1, 1, alpha)
	_emoji(c["icon"], p + lift + offset, maxf(22.0, r * 2.2) * scale_now, col, screen_face > 0)
	if _flash.has(u["id"]):
		draw_circle(p + lift + offset, r * 1.05, Color(1, 1, 1, 0.55))
	if u["frz"]:
		draw_circle(p + lift, r * 1.1, Color(0.6, 0.9, 1.0, 0.5))
		_emoji("❄", p + lift + Vector2(r * 0.8, -r * 0.8), 16)
	if deploying:
		# 준비 시계: 작은 원이 채워진다
		draw_arc(p + lift, r * 1.25, -PI / 2, -PI / 2 + TAU * clampf(age / KingdomCards.DEPLOY_TIME, 0, 1), 24, Color(1, 1, 1, 0.9), 3.0)
	elif float(u["hp"]) < float(u["max"]):
		_hp_bar(p + lift + Vector2(0, -r * 1.35), maxf(26.0, r * 2.0), float(u["hp"]) / float(u["max"]), u["side"])


func _draw_projectiles() -> void:
	for k in range(_proj.size()):
		var pr: Dictionary = _proj[k]
		var now := Vector2(pr["x"], pr["y"])
		var before := now
		if k < _proj_prev.size() and _proj_prev[k]["k"] == pr["k"]:
			before = Vector2(_proj_prev[k]["x"], _proj_prev[k]["y"])
		var p := to_screen(before.lerp(now, _alpha()))
		var dir := to_screen(now) - to_screen(before)
		if dir.length() < 0.01:
			dir = Vector2(0, -1)
		dir = dir.normalized()
		match pr["k"]:
			"arrow":
				draw_line(p - dir * 12, p + dir * 6, Color("#5a3b1d"), 3.0)
				draw_circle(p + dir * 6, 2.5, Color("#dddddd"))
			"orb":
				draw_circle(p, 10, Color(0.78, 0.49, 1.0, 0.35))
				draw_circle(p, 6, Color("#c77dff"))
			"fire":
				draw_circle(p, 11, Color(1.0, 0.55, 0.2, 0.35))
				draw_circle(p, 7, Color("#ff8a3d"))
			_:
				draw_circle(p, 7, Color("#2b2d38"))
				draw_circle(p + Vector2(-2, -2), 2.5, Color(1, 1, 1, 0.5))


func _draw_effects() -> void:
	for f in _fx:
		var k: float = f["t"] / f["dur"]
		var p := to_screen(f["pos"])
		match f["type"]:
			"ring":
				var col: Color = f["color"]
				var rr: float = f["r"] * tile * (0.4 + 0.6 * k)
				var fill := col
				fill.a = 0.35 * (1.0 - k)
				draw_circle(p, rr, fill)
				col.a = 1.0 - k
				draw_arc(p, rr, 0, TAU, 40, col, 5.0)
			"puff":
				var big: bool = f.get("big", false)
				var size := tile * (1.6 if big else 0.6)
				for i in range(5 if not big else 10):
					var a := i * 2.4
					var q := p + Vector2(cos(a), sin(a)) * size * k
					draw_circle(q, size * 0.45 * (1.0 - k) + 2, Color(0.85, 0.85, 0.85, 0.7 * (1.0 - k)))
			"spawn":
				var col: Color = _team(f["side"])
				col.a = 1.0 - k
				draw_arc(p, tile * (0.5 + k * 1.2), 0, TAU, 28, col, 4.0)
			"flight":
				var from := to_screen(f["from"])
				var q := from.lerp(p, k) + Vector2(0, -sin(k * PI) * tile * 3.0)
				draw_circle(q, 18, Color(1.0, 0.5, 0.1, 0.35))
				draw_circle(q, 12, Color("#ff8a3d"))
				draw_circle(q, 6, Color("#fff1a8"))
				draw_circle(p, f["r"] if f.has("r") else tile * 2.5, Color(1, 0.4, 0.1, 0.12))
			"rain":
				var rr: float = f["r"] * tile
				draw_circle(p, rr, Color(1, 0.9, 0.5, 0.12))
				for i in range(14):
					var seed_x := fmod(i * 37.0, 2.0) - 1.0
					var ox := (fmod(i * 53.0, rr * 2.0) - rr) * 0.9
					var oy := (fmod(i * 29.0, rr * 2.0) - rr) * 0.9
					var fall := fmod(k * 2.2 + i * 0.13, 1.0)
					var q := p + Vector2(ox + seed_x * 4, oy - (1.0 - fall) * tile * 3)
					draw_line(q, q + Vector2(3, 14), Color("#5a3b1d"), 2.5)
			"num":
				var col := Color(1, 0.95, 0.6, 1.0 - k)
				_text(f["text"], p + Vector2(0, -tile * 0.5 - k * 30.0), 22, col, 5)


func _draw_ghost() -> void:
	var c: Dictionary = KingdomCards.CARDS[ghost["card"]]
	var p := to_screen(ghost["pos"])
	var ok: bool = ghost.get("ok", true)
	var col := Color(1, 1, 1, 0.85) if ok else Color(1, 0.5, 0.5, 0.85)
	if c["kind"] == "spell":
		var rr: float = c["radius"] * tile
		draw_circle(p, rr, Color(1, 1, 1, 0.18))
		draw_arc(p, rr, 0, TAU, 48, col, 3.0)
		_emoji(c["icon"], p, 46, Color(1, 1, 1, 0.9))
		return
	var n: int = c["count"]
	for k in range(n):
		var off := Vector2.ZERO
		if n == 2:
			off = Vector2(-0.6 if k == 0 else 0.6, 0.0)
		elif n > 2:
			var a := TAU * k / n
			off = Vector2(cos(a), sin(a)) * 0.75
		var q := to_screen(ghost["pos"] + (off if my_side == 0 else -off))
		var r: float = c["radius"] * tile
		draw_circle(q, r, Color(MINE.r, MINE.g, MINE.b, 0.45))
		_emoji(c["icon"], q, maxf(22.0, r * 2.2), Color(1, 1, 1, 0.75))
	if c["kind"] == "building" or c.get("range", 0.0) > 2.0:
		# 사거리 표시
		draw_arc(p, (c["range"] + c["radius"]) * tile, 0, TAU, 48, Color(1, 1, 1, 0.35), 2.0)
	draw_arc(p, tile * 0.9, 0, TAU, 28, col, 3.0)
