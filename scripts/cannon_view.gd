# 💥 포탄 언덕: 그리기 (하늘·해·구름, 언덕, 대포, 포탄 꼬리, 폭발, 피해 숫자, 조준선).
# 규칙(CannonRules)을 읽기만 한다. 판 좌표 = 이 노드 안의 화면 좌표 (1:1).
class_name CannonView
extends Control

const SKY_TOP := Color("#7ec8ff")
const SKY_BOTTOM := Color("#d9f1ff")
const GRASS := Color("#4caf50")
const DIRT := Color("#8d6e4a")
const DIRT_DARK := Color("#6b5236")

var rules: CannonRules
var my_seat := 0
var aim_seat := -1               # 조준 중인 대포 (조준선 그림)
var aim_angle := 45.0
var aim_power := 0.0
var aim_weapon := "yarn"         # 고른 포탄 (속도·무게·바람에 맞게 조준선을 그림)
var _clock := 0.0
var _trails: Array = []          # 포탄마다 지나온 자리들
var _booms: Array = []           # {pos, r, t}
var _bits: Array = []            # 흙·불꽃 조각 {pos, vel, color, t, life}
var _nums: Array = []            # 피해 숫자 {pos, text, color, t}
var _clouds: Array = []          # {pos, size}
var _shake := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in range(5):
		_clouds.append({"pos": Vector2(randf_range(0, CannonRules.W), randf_range(40, 300)), "size": randf_range(30, 60)})


func handle_event(e: Dictionary) -> void:
	match e["t"]:
		"fire":
			_trails = []
			for k in range(rules.shells.size()):
				_trails.append([])
		"explode":
			_booms.append({"pos": e["pos"], "r": e["r"], "t": 0.0})
			for k in range(int(e["r"])):
				var a := randf_range(PI * 1.05, PI * 1.95)   # 대부분 위쪽으로
				var sp := randf_range(150, 520)
				_bits.append({"pos": e["pos"], "vel": Vector2(cos(a), sin(a)) * sp,
						"color": DIRT if k % 3 != 0 else Color("#ffb347"), "t": 0.0, "life": randf_range(0.5, 1.0)})
			_shake = maxf(_shake, e["r"] * 0.35)
		"damage":
			_nums.append({"pos": e["pos"], "text": "-%d" % e["amount"], "color": Color("#ff6b6b") if not e.get("fall", false) else Color("#ffd166"), "t": 0.0})
		"dead":
			var t: Dictionary = rules.tanks[e["seat"]]
			_booms.append({"pos": Vector2(t["x"], t["y"] - 10), "r": 40.0, "t": 0.0})
		"teleport":
			for k in range(24):
				var a := TAU * k / 24.0
				_bits.append({"pos": e["pos"] + Vector2(0, -12), "vel": Vector2(cos(a), sin(a)) * 260.0,
						"color": Color("#b388ff"), "t": 0.0, "life": 0.5})
			_nums.append({"pos": e["pos"] + Vector2(0, -50), "text": "🌀 휙!", "color": Color("#d0b8ff"), "t": 0.0})
		"bounce":
			for k in range(10):
				var a := randf_range(PI * 1.1, PI * 1.9)
				_bits.append({"pos": e["pos"], "vel": Vector2(cos(a), sin(a)) * randf_range(120, 300),
						"color": Color("#6cc6ff"), "t": 0.0, "life": 0.5})
			_nums.append({"pos": e["pos"] + Vector2(0, -20), "text": "통!", "color": Color("#a8e0ff"), "t": 0.0})
		"stuck":
			_nums.append({"pos": e["pos"] + Vector2(0, -30), "text": "🍯 찰싹!", "color": Color("#ffd166"), "t": 0.0})


func _process(delta: float) -> void:
	_clock += delta
	if rules == null:
		return
	# 포탄 꼬리 기록
	for k in range(rules.shells.size()):
		if k < _trails.size() and rules.shells[k]["alive"]:
			_trails[k].append(rules.shells[k]["pos"])
			if _trails[k].size() > 40:
				_trails[k].pop_front()
	for b in _booms:
		b["t"] += delta
	_booms = _booms.filter(func(b): return b["t"] < 0.6)
	for p in _bits:
		p["t"] += delta
		p["vel"].y += 900.0 * delta
		p["pos"] += p["vel"] * delta
	_bits = _bits.filter(func(p): return p["t"] < p["life"])
	for n in _nums:
		n["t"] += delta
	_nums = _nums.filter(func(n): return n["t"] < 1.2)
	for c in _clouds:
		c["pos"].x += rules.wind * 0.12 * delta
		if c["pos"].x > CannonRules.W + 80:
			c["pos"].x = -80
		elif c["pos"].x < -80:
			c["pos"].x = CannonRules.W + 80
	_shake = maxf(0.0, _shake - delta * 40.0)
	queue_redraw()


func _draw() -> void:
	if rules == null:
		return
	draw_set_transform(Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake, 0.0, Vector2.ONE)
	var w := float(CannonRules.W)
	var h := float(CannonRules.H)
	# 하늘 (위에서 아래로 밝아짐)
	var steps := 12
	for k in range(steps):
		draw_rect(Rect2(0, h * k / steps, w, h / steps + 1), SKY_TOP.lerp(SKY_BOTTOM, float(k) / steps))
	draw_circle(Vector2(610, 90), 44, Color(1, 0.93, 0.5, 0.45))
	draw_circle(Vector2(610, 90), 32, Color("#ffe066"))
	for c in _clouds:
		var p: Vector2 = c["pos"]
		var s: float = c["size"]
		for o in [Vector2(-s * 0.6, 4), Vector2(0, -s * 0.25), Vector2(s * 0.6, 4)]:
			draw_circle(p + o, s * 0.55, Color(1, 1, 1, 0.85))
	# 언덕: 땅 높이를 이은 다각형
	var poly := PackedVector2Array()
	poly.append(Vector2(0, h))
	for x in range(0, CannonRules.W, 4):
		poly.append(Vector2(x, rules.heights[x]))
	poly.append(Vector2(w - 1, rules.heights[CannonRules.W - 1]))
	poly.append(Vector2(w, h))
	draw_colored_polygon(poly, DIRT)
	# 흙 무늬와 풀
	for x in range(0, CannonRules.W, 4):
		var y: float = rules.heights[x]
		if (x / 4) % 5 == 0:
			draw_line(Vector2(x, y + 30), Vector2(x + 6, y + 36), DIRT_DARK, 3.0)
		draw_line(Vector2(x, y), Vector2(x + 4, rules.heights[mini(x + 4, CannonRules.W - 1)]), GRASS, 8.0)
	# 대포
	for seat in range(rules.tanks.size()):
		_draw_tank(seat)
	# 조준선 (처음 일부만)
	if aim_seat != -1 and aim_power > 0.05:
		_draw_aim()
	# 포탄 꼬리와 포탄
	for k in range(_trails.size()):
		var tr: Array = _trails[k]
		for i in range(1, tr.size()):
			var a := float(i) / tr.size()
			draw_line(tr[i - 1], tr[i], Color(1, 0.6, 0.2, a * 0.8), 2.0 + a * 4.0)
	for s in rules.shells:
		if s["alive"]:
			# 포탄마다 그림이 다르다 (🧶 🦴 💧 🍬 🪨 🥕 💥 🎯 ⛏ 🎇 🍯 🌀), 빙글빙글 돌면서
			var p: Vector2 = s["pos"]
			draw_circle(p, 16, Color(1, 0.75, 0.3, 0.3))
			var icon: String = CannonRules.WEAPONS[s["weapon"]]["icon"]
			draw_set_transform(p, _clock * 8.0, Vector2.ONE)
			_emoji(icon, Vector2.ZERO, 26)
			draw_set_transform(Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake, 0.0, Vector2.ONE)
	# 폭발
	for b in _booms:
		var k: float = b["t"] / 0.6
		var rr: float = b["r"] * (0.5 + k * 0.9)
		draw_circle(b["pos"], rr, Color(1, 0.75, 0.2, 0.55 * (1.0 - k)))
		draw_circle(b["pos"], rr * 0.6, Color(1, 0.95, 0.7, 0.8 * (1.0 - k)))
	for p in _bits:
		var c: Color = p["color"]
		c.a = 1.0 - p["t"] / p["life"]
		draw_rect(Rect2(p["pos"] - Vector2(3, 3), Vector2(6, 6)), c)
	for n in _nums:
		var k: float = n["t"] / 1.2
		var c: Color = n["color"]
		c.a = clampf((1.0 - k) * 2.0, 0.0, 1.0)
		_text(n["text"], n["pos"] + Vector2(0, -k * 50.0), 34, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tank(seat: int) -> void:
	var t: Dictionary = rules.tanks[seat]
	var base := Vector2(t["x"], t["y"])
	var col: Color = CannonRules.COLORS[seat]
	if not t["alive"]:
		col = Color(0.35, 0.35, 0.38)
		draw_circle(base + Vector2(0, -12) + Vector2(sin(_clock * 3.0) * 4, -20 - fmod(_clock * 20.0, 30.0)), 8, Color(0.4, 0.4, 0.4, 0.5))
	var active: bool = seat == rules.turn and t["alive"] and rules.winner == -1
	if active:
		draw_circle(base + Vector2(0, -12), 34 + sin(_clock * 6.0) * 3.0, Color(1, 0.9, 0.4, 0.35))
	# 포신
	var a := deg_to_rad(aim_angle if seat == aim_seat else t["angle"])
	var pivot := base + Vector2(0, -18)
	draw_line(pivot, pivot + Vector2(cos(a), -sin(a)) * 30.0, Color("#2b2d38"), 9.0)
	draw_line(pivot, pivot + Vector2(cos(a), -sin(a)) * 30.0, col.darkened(0.3), 5.0)
	# 몸통과 바퀴
	var body := Rect2(base + Vector2(-22, -20), Vector2(44, 18))
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	sb.border_color = col.darkened(0.4)
	sb.set_border_width_all(2)
	draw_style_box(sb, body)
	for wx in [-14, 0, 14]:
		draw_circle(base + Vector2(wx, -2), 5, Color("#2b2d38"))
	_emoji(rules.icon(seat), base + Vector2(0, -34), 28)
	if t.get("stuck", false) and t["alive"]:
		_emoji("🍯", base + Vector2(26, -8), 22)
	# 체력 막대
	var hp_ratio: float = float(t["hp"]) / float(t["max_hp"])
	var bar := Rect2(base + Vector2(-24, -62), Vector2(48, 7))
	draw_rect(bar.grow(2), Color(0, 0, 0, 0.5))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_ratio, bar.size.y)), Color("#2fcf7f") if hp_ratio > 0.5 else (Color("#ffb627") if hp_ratio > 0.25 else Color("#ff5a6e")))
	if seat == my_seat and t["alive"]:
		_text("나", base + Vector2(0, -78), 20, Color.WHITE)


# 조준선: 바람까지 넣은 길을 점으로, 처음 0.45초만 (끝까지 알려 주면 너무 쉬움)
func _draw_aim() -> void:
	var a := deg_to_rad(aim_angle)
	var p := rules.muzzle(aim_seat, aim_angle)
	var w: Dictionary = CannonRules.WEAPONS.get(aim_weapon, CannonRules.WEAPONS["yarn"])
	var v := Vector2(cos(a), -sin(a)) * aim_power * CannonRules.MAX_SPEED * float(w.get("speed", 1.0))
	var wnd: float = rules.wind * rules.wind_factor(aim_seat, aim_weapon) if CannonRules.WEAPONS.has(aim_weapon) else rules.wind
	var grav: float = CannonRules.GRAVITY * float(w.get("gravity", 1.0))
	var col := Color("#2fbf71").lerp(Color("#ff5a6e"), aim_power)
	# 🐶 매의 눈: 조준선이 두 배로 길게
	var dots := 28 if rules.char_of(aim_seat).get("aim_long", false) else 14
	for i in range(dots):
		var dt := 0.032
		for k in range(4):
			v.x += wnd * dt / 4.0
			v.y += grav * dt / 4.0
			p += v * dt / 4.0
		var c := col
		c.a = 1.0 - float(i) / (dots + 1)
		draw_circle(p, 5.0 - i * 0.15, c)
	var tank: Dictionary = rules.tanks[aim_seat]
	_text("%d°  %d%%" % [int(round(aim_angle)), int(round(aim_power * 100))], Vector2(tank["x"], tank["y"] - 100), 28, col.lightened(0.2))


func _emoji(text: String, center: Vector2, font_size: int) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, 7, Color(0, 0, 0, color.a * 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
