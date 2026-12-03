# 🛡️ 전술 대전: 판 그리기 (지형, 깃발, 병사, 이동·공격 범위, 예상 피해, 이동·공격 연출).
# 규칙(TacticsRules)을 읽기만 한다. 내 편이 항상 아래에 보이게 편 1이면 판을 180° 돌린다.
class_name TacticsView
extends Control

const CELL := 96.0
const GRASS_A := Color("#8fbf6a")
const GRASS_B := Color("#86b762")
const FOREST := Color("#4f8a43")
const ROCK := Color("#7d7f8a")

var rules: TacticsRules
var my_side := 0
var hide_enemy := false          # 배치하는 동안 상대 병사를 숨김
var zone_cells: Array = []       # 배치할 수 있는 칸 (초록 테두리)
var move_cells: Dictionary = {}  # 갈 수 있는 칸 (파랑)
var attack_marks: Dictionary = {} # 적 아이디 → 예상 글 ("-2", "-2 ↩1")
var threat_cells: Dictionary = {} # 적이 닿는 칸 (주황)
var selected := -1
var ghost := {}                  # 아직 확정 안 한 이동 {uid, cell}
var _clock := 0.0
var _pos := {}                   # 아이디 → 지금 그리는 화면 자리 (미끄러지듯 따라감)
var _lunge := {}                 # 아이디 → [방향, 남은 시간]
var _flash := {}                 # 아이디 → 남은 시간
var _texts: Array = []           # {pos, text, color, t}
var _puffs: Array = []           # {pos, t}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset() -> void:
	_pos = {}
	_lunge = {}
	_flash = {}
	_texts = []
	_puffs = []
	clear_marks()


func clear_marks() -> void:
	move_cells = {}
	attack_marks = {}
	threat_cells = {}
	selected = -1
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


# ─── 사건 → 연출 ───

func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"attack":
			var a: Dictionary = rules.unit(e["uid"])
			var t: Dictionary = rules.unit(e["target"])
			var dir := (to_screen(t["cell"]) - to_screen(a["cell"])).normalized()
			_lunge[e["uid"]] = [dir, 0.22]
			for h in e["hits"]:
				_flash[h[0]] = 0.3
				_texts.append({"pos": to_screen(rules.unit(h[0])["cell"]) + Vector2(0, -30), "text": "-%d" % h[1], "color": Color("#ff6b6b"), "t": 0.0})
			if int(e["counter"]) > 0:
				_flash[e["uid"]] = 0.3
				_texts.append({"pos": to_screen(a["cell"]) + Vector2(0, -30), "text": "반격 -1", "color": Color("#ffd166"), "t": -0.25})
		"dead":
			_puffs.append({"pos": to_screen(rules.unit(e["uid"])["cell"]), "t": 0.0})
		"flag":
			_texts.append({"pos": to_screen(TacticsRules.FLAG) + Vector2(0, -50), "text": "🏳 %d/%d" % [e["count"], TacticsRules.FLAG_WIN], "color": TacticsRules.COLORS[0 if e["side"] == my_side else 1].lightened(0.4), "t": 0.0})
		"flag_contested":
			_texts.append({"pos": to_screen(TacticsRules.FLAG) + Vector2(0, -50), "text": "다툼 중!", "color": Color.WHITE, "t": 0.0})


func _process(delta: float) -> void:
	_clock += delta
	if rules == null:
		return
	for u in rules.units:
		var target := to_screen(u["cell"])
		if not ghost.is_empty() and ghost["uid"] == u["id"]:
			target = to_screen(ghost["cell"])
		var cur: Vector2 = _pos.get(u["id"], target)
		_pos[u["id"]] = cur.lerp(target, minf(1.0, delta * 12.0))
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
	_texts = _texts.filter(func(t): return t["t"] < 1.1)
	for p in _puffs:
		p["t"] += delta
	_puffs = _puffs.filter(func(p): return p["t"] < 0.7)
	queue_redraw()


# ═══════════════ 그리기 ═══════════════

func _draw() -> void:
	if rules == null:
		return
	for y in range(TacticsRules.ROWS):
		for x in range(TacticsRules.COLS):
			var c := Vector2i(x, y)
			var center := to_screen(c)
			var r := Rect2(center - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL))
			draw_rect(r, GRASS_A if (x + y) % 2 == 0 else GRASS_B)
			match rules.terrain_at(c):
				TacticsRules.FOREST:
					draw_rect(r.grow(-3), FOREST)
					_emoji("🌲", center + Vector2(-22, -18), 28)
					_emoji("🌲", center + Vector2(20, 14), 28)
				TacticsRules.ROCK:
					draw_rect(r.grow(-3), ROCK)
					_emoji("⛰", center, 54)
	# 깃발 칸
	var fc := to_screen(TacticsRules.FLAG)
	draw_rect(Rect2(fc - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-4), Color(1, 1, 1, 0.18))
	draw_arc(fc, CELL * 0.44, 0, TAU, 32, Color("#ffd166"), 4.0)
	_emoji("🏳", fc + Vector2(28, -30), 28)
	# 배치 칸, 위협, 이동, 공격 표시
	for c in zone_cells:
		var p := to_screen(c)
		draw_rect(Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-5), Color(1, 1, 1, 0.9), false, 3.0)
	for c in threat_cells:
		var p := to_screen(c)
		draw_rect(Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-2), Color(1, 0.55, 0.1, 0.32))
	for c in move_cells:
		var p := to_screen(c)
		draw_rect(Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)).grow(-4), Color(0.25, 0.55, 1.0, 0.38))
	# 판 줄
	for x in range(TacticsRules.COLS + 1):
		draw_line(Vector2(x * CELL, 0), Vector2(x * CELL, size.y), Color(0, 0, 0, 0.12), 1.0)
	for y in range(TacticsRules.ROWS + 1):
		draw_line(Vector2(0, y * CELL), Vector2(size.x, y * CELL), Color(0, 0, 0, 0.12), 1.0)
	# 병사
	for u in rules.units:
		if int(u["hp"]) <= 0:
			continue
		if hide_enemy and u["side"] != my_side:
			continue
		_draw_unit(u)
	for uid in attack_marks:
		var p: Vector2 = _pos.get(uid, to_screen(rules.unit(uid)["cell"]))
		var pulse := 0.6 + 0.4 * sin(_clock * 8.0)
		draw_arc(p, CELL * 0.46, 0, TAU, 32, Color(1, 0.2, 0.2, pulse), 6.0)
		_text(attack_marks[uid], p + Vector2(0, CELL * 0.62), 24, Color("#ffecec"))
	for pf in _puffs:
		var k: float = pf["t"] / 0.7
		for i in range(6):
			var a := i * TAU / 6.0
			draw_circle(pf["pos"] + Vector2(cos(a), sin(a)) * 40.0 * k, 16.0 * (1.0 - k) + 2, Color(0.85, 0.85, 0.85, 0.7 * (1.0 - k)))
	for t in _texts:
		var k: float = maxf(0.0, t["t"]) / 1.1
		if t["t"] < 0.0:
			continue
		var col: Color = t["color"]
		col.a = clampf((1.0 - k) * 2.0, 0.0, 1.0)
		_text(t["text"], t["pos"] + Vector2(0, -k * 40.0), 32, col)


func _draw_unit(u: Dictionary) -> void:
	var inf: Dictionary = TacticsRules.UNITS[u["kind"]]
	var p: Vector2 = _pos.get(u["id"], to_screen(u["cell"]))
	if _lunge.has(u["id"]):
		var l: Array = _lunge[u["id"]]
		p += (l[0] as Vector2) * sin(float(l[1]) / 0.22 * PI) * 24.0
	var col: Color = TacticsRules.COLORS[0 if u["side"] == my_side else 1]   # 내 편은 항상 파랑, 상대는 빨강
	var done: bool = u["acted"] and rules.turn == u["side"]
	var mine: bool = u["side"] == my_side
	var my_turn_ready: bool = mine and rules.turn == my_side and not u["acted"] and rules.winner == -1 and rules.actions_left > 0
	if u["id"] == selected:
		draw_circle(p, CELL * 0.5, Color(1, 0.9, 0.3, 0.55 + 0.2 * sin(_clock * 6.0)))
	elif my_turn_ready:
		draw_arc(p, CELL * 0.46, 0, TAU, 32, Color(1, 1, 1, 0.35 + 0.25 * sin(_clock * 4.0)), 3.0)
	draw_circle(p + Vector2(3, 5), CELL * 0.38, Color(0, 0, 0, 0.25))
	var body := col if not done else col.darkened(0.45)
	draw_circle(p, CELL * 0.38, body)
	draw_arc(p, CELL * 0.38, 0, TAU, 32, Color.WHITE if u["kind"] != "king" else Color("#ffd166"), 4.0 if u["kind"] == "king" else 2.5)
	_emoji(inf["icon"], p + Vector2(0, -4), 40, Color(1, 1, 1, 0.55 if done else 1.0))
	if _flash.has(u["id"]):
		draw_circle(p, CELL * 0.4, Color(1, 1, 1, 0.6))
	# 체력: 작은 칸들
	var maxhp: int = inf["hp"]
	var w := CELL * 0.8
	var seg := w / maxhp
	var y := p.y + CELL * 0.3
	for k in range(maxhp):
		var r := Rect2(Vector2(p.x - w / 2.0 + k * seg + 1, y), Vector2(seg - 2, 8))
		draw_rect(r, Color("#2fcf7f") if k < int(u["hp"]) else Color(0, 0, 0, 0.45))


func _emoji(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size, color)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, 7, Color(0, 0, 0, color.a * 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
