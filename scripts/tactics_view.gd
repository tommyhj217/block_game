# 🛡️ 전술 대전: 판 그리기 (고급판).
# - 지형을 그림으로: 들판(풀포기), 숲(나무), 언덕(봉긋한 흙더미), 바위, 강(물결), 다리(널빤지), 샘(반짝이는 웅덩이)
# - 병사는 메달 모양: 편 색 고리 + 체력 고리(초록→노랑→빨강) + 그림 + 체력 숫자, 대장은 금테
# - 이동 칸·경로 화살표·공격 조준선·치료 표시·위협 범위, 화살·번개·베기·치료 연출, 쓰러질 때 조각
# 규칙(TacticsRules)을 읽기만 한다. 내 편이 항상 아래에 보이게 편 1이면 판을 180° 돌린다.
class_name TacticsView
extends Control

const CELL := 96.0
const MINE := Color("#3d8bff")
const ENEMY := Color("#ff5a6e")
const GOLD := Color("#ffd166")
const INK := Color("#1b2230")

var rules: TacticsRules
var my_side := 0
var hide_enemy := false          # 배치하는 동안 상대 병사를 숨김
var zone_cells: Array = []       # 배치할 수 있는 칸
var move_cells: Dictionary = {}  # 갈 수 있는 칸
var attack_marks: Dictionary = {} # 대상 아이디 → 짧은 글 ("-2")
var heal_marks: Dictionary = {}  # 치료할 아군 아이디 → 글
var focus_target := -1           # 예상 창을 띄운 대상 (크게 강조)
var threat_cells: Dictionary = {} # 적이 닿는 칸
var path: Array = []             # 이동 경로 (칸들, 화살표)
var selected := -1
var ghost := {}                  # 아직 확정 안 한 이동 {uid, cell}
var drag_uid := -1               # 배치 중 끌고 있는 병사
var drag_pos := Vector2.ZERO
var _clock := 0.0
var _pos := {}                   # 아이디 → 지금 그리는 화면 자리
var _walk := {}                  # 아이디 → 남은 경로 점들 (한 칸씩 걸어감)
var _lunge := {}                 # 아이디 → [방향, 남은 시간]
var _flash := {}                 # 아이디 → 남은 시간
var _texts: Array = []           # {pos, text, color, t, size}
var _shards: Array = []          # 쓰러질 때 조각 {pos, vel, color, t}
var _fx: Array = []              # 화살·번개·베기·치료 {type, from, to, t, dur}
var _dead_seen := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset() -> void:
	_pos = {}
	_walk = {}
	_lunge = {}
	_flash = {}
	_texts = []
	_shards = []
	_fx = []
	_dead_seen = {}
	clear_marks()


func clear_marks() -> void:
	move_cells = {}
	attack_marks = {}
	heal_marks = {}
	threat_cells = {}
	path = []
	selected = -1
	focus_target = -1
	ghost = {}


# ─── 좌표 (편 1이면 180° 돌림) ───

func to_screen(c: Vector2i) -> Vector2:
	var q := c if my_side == 0 else Vector2i(TacticsRules.COLS - 1 - c.x, TacticsRules.ROWS - 1 - c.y)
	return (Vector2(q) + Vector2(0.5, 0.5)) * CELL


func cell_at(p: Vector2) -> Vector2i:
	var q := Vector2i(int(floor(p.x / CELL)), int(floor(p.y / CELL)))
	if my_side == 1:
		q = Vector2i(TacticsRules.COLS - 1 - q.x, TacticsRules.ROWS - 1 - q.y)
	return q


func unit_screen_pos(uid: int) -> Vector2:
	return _pos.get(uid, to_screen(rules.unit(uid)["cell"]))


func team_color(side: int) -> Color:
	return MINE if side == my_side else ENEMY


# ─── 사건 → 연출 ───

func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"move":
			var pts := []
			for c in e.get("path", []):
				pts.append(to_screen(c))
			if pts.is_empty():
				pts.append(to_screen(e["to"]))
			_walk[e["uid"]] = pts
		"attack":
			var a: Dictionary = rules.unit(e["uid"])
			var t: Dictionary = rules.unit(e["target"])
			var ap := to_screen(a["cell"])
			var tp := to_screen(t["cell"])
			match a["kind"]:
				"archer":
					_fx.append({"type": "arrow", "from": ap, "to": tp, "t": 0.0, "dur": 0.28})
				"mage":
					for h in e["hits"]:
						_fx.append({"type": "bolt", "from": ap, "to": to_screen(rules.unit(h[0])["cell"]), "t": 0.0, "dur": 0.35})
				_:
					_lunge[e["uid"]] = [(tp - ap).normalized(), 0.24]
					_fx.append({"type": "slash", "from": ap, "to": tp, "t": 0.0, "dur": 0.3})
			for h in e["hits"]:
				_flash[h[0]] = 0.35
				_texts.append({"pos": to_screen(rules.unit(h[0])["cell"]) + Vector2(0, -34), "text": "-%d" % h[1], "color": Color("#ff6b6b"), "t": -0.12, "size": 40})
			var by := 0
			for b in e.get("bonus", []):
				if String(b).ends_with("+1"):
					_texts.append({"pos": tp + Vector2(0, 20 + by * 26), "text": b, "color": GOLD, "t": -0.05, "size": 22})
					by += 1
			if int(e["counter"]) > 0:
				_flash[e["uid"]] = 0.35
				_texts.append({"pos": ap + Vector2(0, -34), "text": "반격 -%d" % e["counter"], "color": Color("#ffb347"), "t": -0.35, "size": 30})
		"heal":
			var tp2 := to_screen(rules.unit(e["target"])["cell"])
			_fx.append({"type": "heal", "from": tp2, "to": tp2, "t": 0.0, "dur": 0.7})
			_texts.append({"pos": tp2 + Vector2(0, -34), "text": "+%d" % e["amount"], "color": Color("#6ee7a0"), "t": 0.0, "size": 36})
		"dead":
			var p := to_screen(rules.unit(e["uid"])["cell"])
			var col := team_color(rules.unit(e["uid"])["side"])
			for k in range(14):
				var ang := k * TAU / 14.0 + randf() * 0.3
				_shards.append({"pos": p, "vel": Vector2(cos(ang), sin(ang)) * randf_range(120, 300), "color": col if k % 2 == 0 else Color("#e8e8e8"), "t": 0.0})
		"flag":
			_texts.append({"pos": to_screen(TacticsRules.FLAG) + Vector2(0, -56), "text": "🏳 %d/%d" % [e["count"], TacticsRules.FLAG_WIN], "color": team_color(e["side"]).lightened(0.45), "t": 0.0, "size": 32})
		"flag_contested":
			_texts.append({"pos": to_screen(TacticsRules.FLAG) + Vector2(0, -56), "text": "⚔ 다툼 중!", "color": Color.WHITE, "t": 0.0, "size": 28})


func _process(delta: float) -> void:
	_clock += delta
	if rules == null:
		return
	for u in rules.units:
		var id: int = u["id"]
		var target := to_screen(u["cell"])
		if not ghost.is_empty() and ghost["uid"] == id:
			target = to_screen(ghost["cell"])
		if not _pos.has(id):
			_pos[id] = target
		if _walk.has(id) and not (_walk[id] as Array).is_empty():
			# 경로를 따라 한 칸씩 걸어감
			var pts: Array = _walk[id]
			var nxt: Vector2 = pts[0]
			var cur: Vector2 = _pos[id]
			var step := CELL * 7.0 * delta
			if cur.distance_to(nxt) <= step:
				_pos[id] = nxt
				pts.pop_front()
			else:
				_pos[id] = cur + (nxt - cur).normalized() * step
		else:
			_pos[id] = (_pos[id] as Vector2).lerp(target, minf(1.0, delta * 14.0))
	for k in _lunge.keys():
		_lunge[k][1] -= delta
		if _lunge[k][1] <= 0.0:
			_lunge.erase(k)
	for k in _flash.keys():
		_flash[k] -= delta
		if _flash[k] <= 0.0:
			_flash.erase(k)
	for t in _texts:
		t["t"] += delta
	_texts = _texts.filter(func(t): return t["t"] < 1.2)
	for s in _shards:
		s["t"] += delta
		s["vel"].y += 600.0 * delta
		s["pos"] += s["vel"] * delta
	_shards = _shards.filter(func(s): return s["t"] < 0.8)
	for f in _fx:
		f["t"] += delta
	_fx = _fx.filter(func(f): return f["t"] < f["dur"])
	queue_redraw()


# ═══════════════ 그리기 ═══════════════

func _draw() -> void:
	if rules == null:
		return
	_draw_frame()
	for y in range(TacticsRules.ROWS):
		for x in range(TacticsRules.COLS):
			_draw_tile(Vector2i(x, y))
	_draw_flag()
	for c in zone_cells:
		_cell_box(c, Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.75 + 0.2 * sin(_clock * 4.0)), 3.0)
	for c in threat_cells:
		_hatch(c, Color(1.0, 0.55, 0.15, 0.55))
	for c in move_cells:
		var a := 0.26 + 0.06 * sin(_clock * 5.0)
		_cell_box(c, Color(0.3, 0.6, 1.0, a), Color(0.55, 0.8, 1.0, 0.85), 2.5)
	if not path.is_empty():
		_draw_path()
	# 병사: 화면 아래쪽일수록 나중에 (겹칠 때 자연스럽게)
	var order := []
	for u in rules.units:
		if int(u["hp"]) > 0 and not (hide_enemy and u["side"] != my_side) and u["id"] != drag_uid:
			order.append(u)
	order.sort_custom(func(a, b): return unit_screen_pos(a["id"]).y < unit_screen_pos(b["id"]).y)
	for u in order:
		_draw_unit(u, unit_screen_pos(u["id"]), 1.0)
	if drag_uid != -1:
		_draw_unit(rules.unit(drag_uid), drag_pos, 1.15)
	for uid in attack_marks:
		_draw_target(uid, attack_marks[uid], Color("#ff4d5e"))
	for uid in heal_marks:
		_draw_target(uid, heal_marks[uid], Color("#3ddc84"))
	_draw_fx()
	for s in _shards:
		var k: float = s["t"] / 0.8
		var c: Color = s["color"]
		c.a = 1.0 - k
		var r := Rect2(s["pos"] - Vector2(6, 6), Vector2(12, 12))
		draw_rect(r, c)
	for t in _texts:
		if t["t"] < 0.0:
			continue
		var k: float = t["t"] / 1.2
		var pop := clampf(t["t"] / 0.12, 0.0, 1.0)
		var col: Color = t["color"]
		col.a = clampf((1.0 - k) * 2.2, 0.0, 1.0)
		_text(t["text"], t["pos"] + Vector2(0, -k * 44.0), int(t["size"] * lerpf(0.6, 1.0, pop)), col, 8)


# 판 둘레: 나무 테두리와 그림자
func _draw_frame() -> void:
	var outer := Rect2(Vector2(-14, -14), size + Vector2(28, 28))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#5a3d26")
	sb.set_corner_radius_all(20)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 6)
	sb.border_color = Color("#8a6038")
	sb.set_border_width_all(4)
	draw_style_box(sb, outer)
	draw_rect(Rect2(Vector2(-4, -4), size + Vector2(8, 8)), Color("#2b1c10"))


# 사각형에 위→아래 그라데이션
func _grad_rect(r: Rect2, top: Color, bottom: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _hash(c: Vector2i, k: int) -> float:
	return fmod(abs(sin(float(c.x * 73 + c.y * 151 + k * 37)) * 43758.5453), 1.0)


func _draw_tile(c: Vector2i) -> void:
	var center := to_screen(c)
	var r := Rect2(center - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL))
	var kind := rules.terrain_at(c)
	var light := (c.x + c.y) % 2 == 0
	var g_top := Color("#a6d672") if light else Color("#9acb68")
	var g_bot := Color("#86b85a") if light else Color("#7cae52")
	match kind:
		TacticsRules.WATER, TacticsRules.BRIDGE:
			_grad_rect(r, Color("#58b4f0"), Color("#2f86cc"))
			for k in range(3):
				var y := r.position.y + 22 + k * 26
				var off := sin(_clock * 2.0 + k + c.x) * 8.0
				var pts := PackedVector2Array()
				for i in range(7):
					var x := r.position.x + 8 + i * 13.5
					pts.append(Vector2(x + off, y + sin(i * 1.3 + _clock * 3.0) * 3.0))
				draw_polyline(pts, Color(1, 1, 1, 0.35), 2.0)
			if kind == TacticsRules.BRIDGE:
				var deck := Rect2(r.position + Vector2(14, -2), Vector2(CELL - 28, CELL + 4))
				draw_rect(deck, Color("#a8743f"))
				for i in range(6):
					var py := deck.position.y + 4 + i * 16
					draw_line(Vector2(deck.position.x, py), Vector2(deck.end.x, py), Color("#7a5029"), 2.0)
				draw_line(deck.position, Vector2(deck.position.x, deck.end.y), Color("#5b3a1c"), 4.0)
				draw_line(Vector2(deck.end.x, deck.position.y), deck.end, Color("#5b3a1c"), 4.0)
		_:
			_grad_rect(r, g_top, g_bot)
			# 풀포기
			for k in range(3):
				var p := r.position + Vector2(10 + _hash(c, k) * 76, 14 + _hash(c, k + 5) * 70)
				draw_line(p, p + Vector2(-3, -7), Color(0.32, 0.55, 0.25, 0.55), 2.0)
				draw_line(p, p + Vector2(3, -8), Color(0.32, 0.55, 0.25, 0.55), 2.0)
	match kind:
		TacticsRules.FOREST:
			draw_rect(r.grow(-2), Color(0.18, 0.4, 0.2, 0.35))
			for k in range(3):
				var offs: Array[Vector2] = [Vector2(28, 40), Vector2(66, 34), Vector2(48, 70)]
				var tp: Vector2 = r.position + offs[k]
				draw_circle(tp + Vector2(3, 18), 16, Color(0, 0, 0, 0.18))
				draw_rect(Rect2(tp + Vector2(-3, 8), Vector2(6, 14)), Color("#6b4a2b"))
				draw_circle(tp, 17, Color("#2f7d3a"))
				draw_circle(tp + Vector2(-5, -5), 10, Color("#4aa356"))
		TacticsRules.HILL:
			var base_y := r.end.y - 14
			var mound := PackedVector2Array()
			for i in range(13):
				var t := float(i) / 12.0
				mound.append(Vector2(r.position.x + 6 + t * (CELL - 12), base_y - sin(t * PI) * 44.0))
			mound.append(Vector2(r.end.x - 6, base_y))
			mound.append(Vector2(r.position.x + 6, base_y))
			draw_colored_polygon(mound, Color("#b79a5e"))
			var top := PackedVector2Array()
			for i in range(9):
				var t := 0.15 + float(i) / 8.0 * 0.5
				top.append(Vector2(r.position.x + 6 + t * (CELL - 12), base_y - sin(t * PI) * 44.0))
			draw_polyline(top, Color(1, 0.95, 0.75, 0.6), 4.0)
			draw_polyline(mound, Color("#7d6637"), 2.0)
		TacticsRules.ROCK:
			var cx := center + Vector2(0, 6)
			var rock := PackedVector2Array([cx + Vector2(-34, 22), cx + Vector2(-30, -8), cx + Vector2(-12, -30), cx + Vector2(16, -26),
					cx + Vector2(34, -4), cx + Vector2(32, 22)])
			draw_colored_polygon(PackedVector2Array([cx + Vector2(-30, 28), cx + Vector2(36, 28), cx + Vector2(30, 18), cx + Vector2(-34, 18)]), Color(0, 0, 0, 0.2))
			draw_colored_polygon(rock, Color("#8b8f9c"))
			draw_polyline(PackedVector2Array([cx + Vector2(-26, -6), cx + Vector2(-10, -26), cx + Vector2(14, -22)]), Color(1, 1, 1, 0.45), 4.0)
			draw_line(cx + Vector2(4, -10), cx + Vector2(-4, 10), Color("#5d606b"), 2.0)
			var outline := rock.duplicate()
			outline.append(rock[0])
			draw_polyline(outline, Color("#4d505a"), 2.0)
		TacticsRules.SPRING:
			draw_set_transform(center, 0.0, Vector2(1.0, 0.62))
			draw_circle(Vector2.ZERO, 34, Color("#2a7fbf"))
			draw_circle(Vector2.ZERO, 28, Color("#7fd3ff"))
			draw_circle(Vector2(-8, -8), 9, Color(1, 1, 1, 0.5))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var sp := 0.5 + 0.5 * sin(_clock * 5.0 + c.x)
			draw_circle(center + Vector2(18, -16), 3.0 + sp * 2.0, Color(1, 1, 1, sp))
			_text("+1", center + Vector2(26, 28), 18, Color(0.85, 1, 1, 0.9), 4)
	draw_rect(r, Color(0, 0, 0, 0.10), false, 1.0)


func _draw_flag() -> void:
	var p := to_screen(TacticsRules.FLAG)
	var holder := rules.unit_at(TacticsRules.FLAG)
	var col := Color.WHITE
	if holder != -1:
		col = team_color(rules.unit(holder)["side"]).lightened(0.2)
	# 깃발 칸 둘레 빛
	draw_arc(p, CELL * 0.47, 0, TAU, 40, Color(GOLD.r, GOLD.g, GOLD.b, 0.55 + 0.25 * sin(_clock * 3.0)), 3.0)
	var pole := p + Vector2(30, 34)
	draw_line(pole, pole + Vector2(0, -64), Color("#5b3a1c"), 4.0)
	var cloth := PackedVector2Array()
	for i in range(6):
		var t := float(i) / 5.0
		cloth.append(pole + Vector2(-t * 34.0, -64 + sin(_clock * 6.0 + t * 4.0) * 3.0 * t))
	for i in range(5, -1, -1):
		var t := float(i) / 5.0
		cloth.append(pole + Vector2(-t * 34.0, -42 + sin(_clock * 6.0 + t * 4.0) * 3.0 * t))
	draw_colored_polygon(cloth, col)
	draw_polyline(cloth, Color(0, 0, 0, 0.35), 1.5)


func _cell_box(c: Vector2i, fill: Color, border: Color, width: float) -> void:
	var p := to_screen(c)
	var r := Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-5)
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(14)
	sb.border_color = border
	sb.set_border_width_all(int(width))
	draw_style_box(sb, r)


func _hatch(c: Vector2i, col: Color) -> void:
	var p := to_screen(c)
	var r := Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-3)
	draw_rect(r, Color(col.r, col.g, col.b, 0.14))
	for k in range(-4, 5):
		var a := Vector2(r.position.x + k * 22.0, r.position.y)
		var b := a + Vector2(CELL, CELL)
		# 칸 안으로 잘라서 그림
		var a2 := Vector2(maxf(a.x, r.position.x), a.y + maxf(0.0, r.position.x - a.x))
		var b2 := Vector2(minf(b.x, r.end.x), b.y - maxf(0.0, b.x - r.end.x))
		if a2.y < r.end.y and b2.x > r.position.x:
			draw_line(a2, Vector2(b2.x, minf(b2.y, r.end.y)), col, 2.0)


# 이동 경로: 하얀 화살표
func _draw_path() -> void:
	var pts := PackedVector2Array()
	if selected != -1:
		pts.append(to_screen(rules.unit(selected)["cell"]))
	for c in path:
		pts.append(to_screen(c))
	if pts.size() < 2:
		return
	# 화살촉이 도착 칸 병사(유령)에 가리지 않게 끝을 조금 앞에서 멈춤
	var last := pts[pts.size() - 1]
	var dir := (last - pts[pts.size() - 2]).normalized()
	var end := last - dir * 42.0
	pts[pts.size() - 1] = end - dir * 8.0
	draw_polyline(pts, Color(0, 0, 0, 0.35), 14.0, true)
	draw_polyline(pts, Color(1, 1, 1, 0.92), 8.0, true)
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([end + dir * 12.0, end - dir * 14.0 + side * 16.0, end - dir * 14.0 - side * 16.0]), Color(0, 0, 0, 0.35))
	draw_colored_polygon(PackedVector2Array([end + dir * 10.0, end - dir * 12.0 + side * 13.0, end - dir * 12.0 - side * 13.0]), Color.WHITE)


func _draw_unit(u: Dictionary, p: Vector2, scale_k: float) -> void:
	var inf: Dictionary = rules.info(u["id"])   # 장군이면 장군 그림·체력
	if _lunge.has(u["id"]):
		var l: Array = _lunge[u["id"]]
		p += (l[0] as Vector2) * sin(float(l[1]) / 0.24 * PI) * 26.0
	var col := team_color(u["side"])
	var done: bool = u["acted"] and rules.turn == u["side"]
	var my_ready: bool = u["side"] == my_side and rules.turn == my_side and not u["acted"] and rules.winner == -1 and rules.actions_left > 0 and not hide_enemy
	if my_ready and u["id"] != selected:
		p.y -= absf(sin(_clock * 3.0 + u["id"])) * 3.0
	var r := CELL * 0.4 * scale_k
	# 그림자
	draw_set_transform(p + Vector2(0, r * 0.82), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, r * 0.95, Color(0, 0, 0, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 고른 병사: 금빛 도는 고리 / 움직일 수 있는 병사: 은은한 빛
	if u["id"] == selected:
		draw_circle(p, r + 10, Color(GOLD.r, GOLD.g, GOLD.b, 0.25))
		for k in range(8):
			var a := _clock * 2.0 + k * TAU / 8.0
			draw_arc(p, r + 8, a, a + 0.45, 6, GOLD, 4.0)
	elif my_ready:
		draw_arc(p, r + 6, 0, TAU, 36, Color(1, 1, 1, 0.3 + 0.2 * sin(_clock * 4.0)), 2.5)
	# 메달: 편 색 고리 + 안쪽 짙은 판
	var ring := col if not done else col.darkened(0.5)
	draw_circle(p, r, ring.darkened(0.25))
	draw_circle(p, r - 3, ring)
	draw_arc(p, r - 3, PI * 1.1, PI * 1.9, 16, ring.lightened(0.45), 3.0)   # 윗쪽 반짝
	draw_circle(p, r * 0.74, INK if not done else Color("#2a2f3a"))
	if u["kind"] == "king":
		draw_arc(p, r + 1, 0, TAU, 40, GOLD, 4.0)
	_emoji(inf["icon"], p + Vector2(0, -1), int(36 * scale_k), Color(1, 1, 1, 0.5 if done else 1.0))
	# 체력 고리 (초록 → 노랑 → 빨강)
	var maxhp: int = inf["hp"]
	var ratio := float(u["hp"]) / float(maxhp)
	var hp_col := Color("#3ddc84") if ratio > 0.6 else (Color("#ffd166") if ratio > 0.3 else Color("#ff5a5a"))
	draw_arc(p, r * 0.86, -PI / 2.0, -PI / 2.0 + TAU, 40, Color(0, 0, 0, 0.5), 4.0)
	draw_arc(p, r * 0.86, -PI / 2.0, -PI / 2.0 + TAU * ratio, 40, hp_col, 4.0)
	# 체력 숫자 방울
	var badge := p + Vector2(r * 0.72, r * 0.68)
	draw_circle(badge, 13, Color(0, 0, 0, 0.75))
	draw_arc(badge, 13, 0, TAU, 20, hp_col, 2.0)
	_text(str(u["hp"]), badge, 18, Color.WHITE, 3)
	if _flash.has(u["id"]):
		draw_circle(p, r, Color(1, 1, 1, 0.6 * float(_flash[u["id"]]) / 0.35))
	if done:
		_text("✓", p + Vector2(-r * 0.72, -r * 0.62), 18, Color(1, 1, 1, 0.75), 3)


# 공격·치료 대상 표시: 도는 조준선 + 숫자 꼬리표
func _draw_target(uid: int, label: String, col: Color) -> void:
	var p := unit_screen_pos(uid)
	var focus := uid == focus_target
	var r := CELL * (0.5 if not focus else 0.56)
	var a0 := _clock * 2.5
	for k in range(4):
		var a := a0 + k * TAU / 4.0
		draw_arc(p, r, a, a + 0.9, 10, col, 5.0 if focus else 4.0)
	for k in range(4):
		var a := k * TAU / 4.0 + PI / 4.0
		var d := Vector2(cos(a), sin(a))
		draw_line(p + d * (r - 6), p + d * (r + 8), col, 3.0)
	var tag := p + Vector2(0, -CELL * 0.6)
	var w := 22.0 + label.length() * 12.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = col.darkened(0.25)
	sb.set_corner_radius_all(10)
	sb.border_color = Color.WHITE
	sb.set_border_width_all(2)
	draw_style_box(sb, Rect2(tag - Vector2(w / 2.0, 15), Vector2(w, 30)))
	_text(label, tag, 20, Color.WHITE, 2)


func _draw_fx() -> void:
	for f in _fx:
		var k: float = f["t"] / f["dur"]
		var a: Vector2 = f["from"]
		var b: Vector2 = f["to"]
		match f["type"]:
			"arrow":
				var p := a.lerp(b, k) + Vector2(0, -sin(k * PI) * 30.0)
				var dir := (b - a).normalized()
				draw_line(p - dir * 22.0, p + dir * 6.0, Color("#5b3a1c"), 4.0)
				draw_colored_polygon(PackedVector2Array([p + dir * 14.0, p + Vector2(-dir.y, dir.x) * 6.0, p - Vector2(-dir.y, dir.x) * 6.0]), Color("#d9d9d9"))
			"bolt":
				var pts := PackedVector2Array()
				var n := 7
				for i in range(n + 1):
					var t := float(i) / n
					var side := Vector2(-(b - a).y, (b - a).x).normalized()
					var jitter := 0.0 if i == 0 or i == n else randf_range(-14, 14)
					pts.append(a.lerp(b, t) + side * jitter)
				draw_polyline(pts, Color(0.75, 0.6, 1.0, 1.0 - k), 8.0)
				draw_polyline(pts, Color(1, 1, 1, 1.0 - k), 3.0)
			"slash":
				var dir := (b - a).normalized()
				var ang := dir.angle()
				draw_arc(b, CELL * 0.42, ang - 1.2 + k * 1.4, ang - 0.2 + k * 1.4, 12, Color(1, 1, 1, 1.0 - k), 6.0)
			"heal":
				for i in range(6):
					var ox := sin(i * 1.7) * 26.0
					var oy := -k * 60.0 - i * 8.0
					var c := Color(0.5, 1.0, 0.7, 1.0 - k)
					var q := a + Vector2(ox, oy + 20)
					draw_line(q - Vector2(6, 0), q + Vector2(6, 0), c, 3.0)
					draw_line(q - Vector2(0, 6), q + Vector2(0, 6), c, 3.0)


func _emoji(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size, color)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE, outline := 6) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, outline, Color(0, 0, 0, color.a * 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
