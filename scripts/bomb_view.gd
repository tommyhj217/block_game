# 💣 폭탄 미로: 판 그리기 (바닥, 기둥, 상자, 아이템, 폭탄, 불길, 동물, 부서지는 조각).
# 규칙(BombRules)을 읽기만 한다.
class_name BombView
extends Control

const FLOOR_A := Color("#7cc46a")
const FLOOR_B := Color("#72ba60")
const PILLAR := Color("#6e7281")
const BOX := Color("#c08a4f")

var rules: BombRules
var my_seat := 0
var _clock := 0.0
var _bits: Array = []        # {pos, vel, color, t, life}
var _texts: Array = []       # {pos, text, color, t}
var _ghosts: Array = []      # {pos, icon, t}
var _shake := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func cell() -> float:
	return size.x / BombRules.COLS


func center_of(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * cell()


func reset() -> void:
	_bits = []
	_texts = []
	_ghosts = []


func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"box":
			var p := center_of(e["cell"])
			for k in range(10):
				var a := randf_range(0, TAU)
				_bits.append({"pos": p, "vel": Vector2(cos(a), sin(a)) * randf_range(80, 260), "color": BOX.darkened(randf() * 0.3), "t": 0.0, "life": 0.5})
		"boom":
			_shake = maxf(_shake, 7.0)
		"item":
			var names := {"fire": "🔥 불길 +1", "bomb": "💣 폭탄 +1", "shoe": "👟 빨라짐"}
			_texts.append({"pos": center_of(e["cell"]) + Vector2(0, -30), "text": names.get(e["kind"], ""), "color": Color.WHITE, "t": 0.0})
		"dead":
			_ghosts.append({"pos": center_of(e["cell"]), "icon": BombRules.ANIMALS[e["p"]], "t": 0.0})
			_shake = maxf(_shake, 12.0)


func _process(delta: float) -> void:
	_clock += delta
	for b in _bits:
		b["t"] += delta
		b["vel"] *= 0.92
		b["pos"] += b["vel"] * delta
	_bits = _bits.filter(func(b): return b["t"] < b["life"])
	for t in _texts:
		t["t"] += delta
	_texts = _texts.filter(func(t): return t["t"] < 1.0)
	for g in _ghosts:
		g["t"] += delta
	_ghosts = _ghosts.filter(func(g): return g["t"] < 1.5)
	_shake = maxf(0.0, _shake - delta * 40.0)
	queue_redraw()


# 동물의 지금 그릴 자리 (이전 칸 → 지금 칸 사이를 이어서)
func _player_pos(p: int) -> Vector2:
	var me: Dictionary = rules.pl[p]
	var k := clampf((rules.time - float(me["moved_at"])) / float(me["speed"]), 0.0, 1.0)
	return center_of(me["from"]).lerp(center_of(me["cell"]), k)


func _draw() -> void:
	if rules == null:
		return
	draw_set_transform(Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake, 0.0, Vector2.ONE)
	var cs := cell()
	for y in range(BombRules.ROWS):
		for x in range(BombRules.COLS):
			var c := Vector2i(x, y)
			var r := Rect2(Vector2(x, y) * cs, Vector2(cs, cs))
			draw_rect(r, FLOOR_A if (x + y) % 2 == 0 else FLOOR_B)
			match rules.cell_kind(c):
				BombRules.PILLAR:
					draw_rect(r.grow(-2), PILLAR)
					draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(cs - 4, 8)), PILLAR.lightened(0.25))
					draw_rect(Rect2(r.position + Vector2(2, cs - 10), Vector2(cs - 4, 8)), PILLAR.darkened(0.25))
				BombRules.BOX:
					var b := r.grow(-4)
					draw_rect(b, BOX)
					draw_rect(b, BOX.darkened(0.35), false, 3.0)
					draw_line(b.position, b.end, BOX.darkened(0.3), 3.0)
					draw_line(Vector2(b.end.x, b.position.y), Vector2(b.position.x, b.end.y), BOX.darkened(0.3), 3.0)
	# 아이템
	for c in rules.items:
		var p := center_of(c) + Vector2(0, sin(_clock * 4.0 + c.x) * 3.0)
		draw_circle(p, cs * 0.42, Color(1, 1, 1, 0.75))
		_emoji(BombRules.ITEMS[rules.items[c]], p, int(cs * 0.55))
	# 불길: 칸마다 일렁이는 불
	for c in rules.fires:
		var r := Rect2(Vector2(c) * cs, Vector2(cs, cs))
		var k: float = clampf(float(rules.fires[c]) / BombRules.FIRE_TIME, 0.0, 1.0)
		draw_rect(r.grow(-1), Color(1.0, 0.45, 0.1, 0.85 * k + 0.1))
		draw_rect(r.grow(-cs * 0.22), Color(1.0, 0.85, 0.3, k))
		draw_circle(r.get_center(), cs * 0.18 * (0.8 + 0.2 * sin(_clock * 30.0 + c.x)), Color(1, 1, 0.85, k))
	# 폭탄: 터질 때가 가까울수록 빨리 커졌다 작아졌다
	for b in rules.bombs:
		var p := center_of(b["cell"])
		var left: float = b["timer"]
		var pulse := 1.0 + 0.12 * sin(_clock * (8.0 + (BombRules.FUSE - left) * 10.0))
		draw_circle(p + Vector2(2, 4), cs * 0.35, Color(0, 0, 0, 0.25))
		_emoji("💣", p, int(cs * 0.7 * pulse))
		if left < 0.6:
			draw_circle(p, cs * 0.45, Color(1, 0.3, 0.2, 0.3 + 0.3 * sin(_clock * 40.0)))
	# 동물들 (내 동물은 마지막에 그려 맨 위)
	var order := []
	for p in range(rules.players):
		if p != my_seat:
			order.append(p)
	order.append(my_seat)
	for p in order:
		if p >= rules.players or not rules.pl[p]["alive"] or rules.gone.has(p):
			continue
		var pos := _player_pos(p)
		var col: Color = BombRules.COLORS[p]
		var moving := rules.time - float(rules.pl[p]["moved_at"]) < float(rules.pl[p]["speed"])
		var bob := -absf(sin(_clock * 18.0)) * 4.0 if moving else 0.0
		if p == my_seat:
			draw_circle(pos, cs * 0.55 + sin(_clock * 6.0) * 2.0, Color(1, 1, 1, 0.45))
		draw_circle(pos + Vector2(2, 5), cs * 0.4, Color(0, 0, 0, 0.25))
		draw_circle(pos + Vector2(0, bob), cs * 0.42, col)
		draw_arc(pos + Vector2(0, bob), cs * 0.42, 0, TAU, 24, Color.WHITE, 3.0)
		_emoji(BombRules.ANIMALS[p], pos + Vector2(0, bob), int(cs * 0.55))
		if p == my_seat:
			_text("나", pos + Vector2(0, -cs * 0.62 + bob), 20, Color.WHITE)
	for g in _ghosts:
		var k: float = g["t"] / 1.5
		_emoji("👻", g["pos"] + Vector2(0, -k * 70.0), int(cs * 0.7), Color(1, 1, 1, 1.0 - k))
	for b in _bits:
		var c: Color = b["color"]
		c.a = 1.0 - b["t"] / b["life"]
		draw_rect(Rect2(b["pos"] - Vector2(4, 4), Vector2(8, 8)), c)
	for t in _texts:
		var k: float = t["t"]
		var c: Color = t["color"]
		c.a = clampf((1.0 - k) * 2.0, 0.0, 1.0)
		_text(t["text"], t["pos"] + Vector2(0, -k * 40.0), 26, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _emoji(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size, color)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, 7, Color(0, 0, 0, color.a * 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
