# 🎨 색칠 대전: 판 그리기 (칠한 칸이 톡 번지기, 둘러싸 채우면 물결처럼 퍼지기, 동물, 아이템).
# 규칙(PaintRules)을 읽기만 한다. 칸이 바뀐 것은 이전 판과 비교해서 찾는다(손님 폰도 똑같이 됨).
class_name PaintView
extends Control

const FLOOR_A := Color("#f4efe4")
const FLOOR_B := Color("#ebe4d4")

var rules: PaintRules
var my_seat := 0
var _clock := 0.0
var _seen := PackedInt32Array()   # 지난번에 그린 칸 주인
var _pop_at := PackedFloat32Array()   # 칸마다 칠해진 시각 (번지기 연출)
var _prev_pos: Array = []
var _move_at: Array = []
var _texts: Array = []            # {pos(px), text, color, t}
var _rings: Array = []            # {pos(px), color, t}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset() -> void:
	_seen = PackedInt32Array()
	_texts = []
	_rings = []
	_prev_pos = []
	_move_at = []
	_last_target = []


func cell() -> float:
	return size.x / PaintRules.COLS


func cell_center(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * cell()


# 규칙 사건 → 연출
func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"fill":
			var from: Vector2i = e["from"]
			for c in e["cells"]:
				var i: int = c.y * PaintRules.COLS + c.x
				if i < _pop_at.size():
					_pop_at[i] = _clock + Vector2(c - from).length() * 0.035   # 가까운 칸부터 물결처럼
					if i < _seen.size():
						_seen[i] = e["p"]
			if int(e["n"]) >= 3:
				_texts.append({"pos": cell_center(from) + Vector2(0, -40), "text": "+%d칸!" % e["n"],
						"color": PaintRules.COLORS[e["p"]].lightened(0.3), "t": 0.0})
		"item":
			var names := {"bomb": "💣 펑!", "speed": "⚡ 빨라짐!", "freeze": "❄️ 꽁꽁!"}
			_texts.append({"pos": cell_center(e["cell"]) + Vector2(0, -30), "text": names.get(e["kind"], ""), "color": Color.WHITE, "t": 0.0})
			_rings.append({"pos": cell_center(e["cell"]), "color": PaintRules.COLORS[e["p"]], "t": 0.0})
		"spawn":
			_rings.append({"pos": cell_center(e["cell"]), "color": Color(1, 1, 1), "t": 0.0})


func _process(delta: float) -> void:
	_clock += delta
	if rules == null:
		return
	var total := PaintRules.COLS * PaintRules.ROWS
	if _seen.size() != total:
		_seen = rules.grid.duplicate()
		_pop_at = PackedFloat32Array()
		_pop_at.resize(total)
		_pop_at.fill(-10.0)
	# 새로 칠해진 칸 찾기
	for i in range(total):
		if rules.grid[i] != _seen[i]:
			_seen[i] = rules.grid[i]
			_pop_at[i] = _clock
	# 동물 움직임 이어 그리기
	while _prev_pos.size() < rules.players:
		_prev_pos.append(rules.pos[_prev_pos.size()])
		_move_at.append(0.0)
	for t in _texts:
		t["t"] += delta
	_texts = _texts.filter(func(t): return t["t"] < 1.0)
	for r in _rings:
		r["t"] += delta
	_rings = _rings.filter(func(r): return r["t"] < 0.5)
	queue_redraw()


var _last_target: Array = []


func _target(p: int) -> Vector2i:
	while _last_target.size() <= p:
		_last_target.append(rules.pos[_last_target.size()])
	if _last_target[p] != rules.pos[p]:
		_prev_pos[p] = _last_target[p]
		_last_target[p] = rules.pos[p]
		_move_at[p] = _clock
	return _last_target[p]


func _player_pos(p: int) -> Vector2:
	_target(p)
	var step := PaintRules.TICK * (0.5 if rules.speed_t[p] > 0.0 else 1.0)
	var k := clampf((_clock - _move_at[p]) / step, 0.0, 1.0)
	var a := cell_center(_prev_pos[p])
	var b := cell_center(rules.pos[p])
	if a.distance_to(b) > cell() * 2.5:
		return b   # 너무 멀면(다시 시작 등) 바로
	return a.lerp(b, k)


func _draw() -> void:
	if rules == null:
		return
	var cs := cell()
	var bg := StyleBoxFlat.new()
	bg.bg_color = FLOOR_A
	bg.set_corner_radius_all(16)
	bg.set_expand_margin_all(6)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	for y in range(PaintRules.ROWS):
		for x in range(PaintRules.COLS):
			var i := y * PaintRules.COLS + x
			var r := Rect2(Vector2(x, y) * cs, Vector2(cs, cs))
			var owner: int = rules.grid[i]
			if owner == -1:
				if (x + y) % 2 == 0:
					draw_rect(r, FLOOR_B)
				continue
			var col: Color = PaintRules.COLORS[owner]
			var age: float = _clock - (_pop_at[i] if i < _pop_at.size() else -10.0)
			if age < 0.0:
				# 아직 물결이 오지 않음: 이전 색처럼 바닥
				if (x + y) % 2 == 0:
					draw_rect(r, FLOOR_B)
				continue
			var k := clampf(age / 0.18, 0.0, 1.0)
			var grow := lerpf(0.2, 1.0, k) + 0.15 * sin(k * PI)
			var half := cs * 0.5 * minf(grow, 1.12)
			var c := r.get_center()
			draw_rect(Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0), col)
			if k < 1.0:
				draw_circle(c, cs * 0.6 * k, Color(1, 1, 1, 0.35 * (1.0 - k)))
	# 칸 사이 옅은 선 (같은 색 덩어리가 너무 밋밋하지 않게)
	for x in range(1, PaintRules.COLS):
		draw_line(Vector2(x * cs, 0), Vector2(x * cs, size.y), Color(0, 0, 0, 0.04), 1.0)
	for y in range(1, PaintRules.ROWS):
		draw_line(Vector2(0, y * cs), Vector2(size.x, y * cs), Color(0, 0, 0, 0.04), 1.0)
	# 아이템
	for it in rules.items:
		var c := cell_center(it["cell"]) + Vector2(0, sin(_clock * 4.0 + it["cell"].x) * 4.0)
		draw_circle(c, cs * 0.55, Color(1, 1, 1, 0.85))
		draw_arc(c, cs * 0.55, 0, TAU, 20, Color("#ffd166"), 3.0)
		_emoji(PaintRules.ITEM_ICONS[it["kind"]], c, int(cs * 0.62))
	for ring in _rings:
		var k: float = ring["t"] / 0.5
		var col: Color = ring["color"]
		col.a = 1.0 - k
		draw_arc(ring["pos"], cs * (0.5 + k * 1.6), 0, TAU, 28, col, 4.0)
	# 동물들 (내 동물은 마지막에 그려서 맨 위)
	var order := []
	for p in range(rules.players):
		if p != my_seat:
			order.append(p)
	order.append(my_seat)
	for p in order:
		if p >= rules.players or rules.gone.has(p):
			continue
		_draw_player(p, cs)
	for t in _texts:
		var k: float = t["t"] / 1.0
		var col: Color = t["color"]
		col.a = clampf((1.0 - k) * 2.0, 0.0, 1.0)
		_text(t["text"], t["pos"] + Vector2(0, -k * 40.0), 34, col)


func _draw_player(p: int, cs: float) -> void:
	var pos := _player_pos(p)
	var col: Color = PaintRules.COLORS[p]
	var r := cs * 0.62
	var bob := sin(_clock * 14.0 + p) * 2.5
	var mine := p == my_seat
	if rules.speed_t[p] > 0.0:
		var back := -Vector2(rules.dir[p]) * cs
		for k in range(3):
			draw_line(pos + back * (0.4 + k * 0.25) + Vector2(-r * 0.5, 0), pos + back * (0.6 + k * 0.25), Color(1, 0.9, 0.4, 0.6 - k * 0.15), 4.0)
	if mine:
		draw_circle(pos, r + 9.0 + sin(_clock * 6.0) * 2.0, Color(1, 1, 1, 0.45))
	draw_circle(pos + Vector2(2, 4), r, Color(0, 0, 0, 0.25))
	draw_circle(pos + Vector2(0, bob), r, col.darkened(0.2))
	draw_arc(pos + Vector2(0, bob), r, 0, TAU, 24, Color.WHITE, 3.0)
	_emoji(PaintRules.ANIMALS[p], pos + Vector2(0, bob), int(r * 1.3))
	# 가는 방향 작은 화살표
	var d := Vector2(rules.dir[p])
	var tip := pos + d * (r + 12.0)
	var side := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([tip + d * 8.0, tip + side * 7.0, tip - side * 7.0]), Color.WHITE)
	if rules.frozen_t[p] > 0.0:
		draw_circle(pos, r + 4.0, Color(0.65, 0.9, 1.0, 0.6))
		_emoji("❄️", pos + Vector2(r * 0.7, -r * 0.7), 20)
	if mine:
		_text("나", pos + Vector2(0, -r - 18.0 + bob), 22, Color.WHITE)


func _emoji(text: String, center: Vector2, font_size: int) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, 7, Color(0, 0, 0, color.a * 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
