# 📦 상자 따먹기: 판 그리기 (점, 선, 딴 상자, 미리 보기, 방금 그은 선 표시).
class_name DotsView
extends Control

const DOT := Color("#2b2f3f")
const PAPER := Color("#f7f3e8")
const FAINT := Color(0.2, 0.22, 0.3, 0.12)

var rules: DotsRules
var my_seat := 0
var preview := -1           # 손가락이 가리키는 선
var preview_risky := false  # 미리 보는 선이 상자를 내주는 선인지
var last_edge := -1         # 방금 그은 선 (반짝)
var _clock := 0.0
var _pop := {}              # 상자 → 딴 시각 (톡 커지기)
var _drawn_at := {}         # 선 → 그은 시각 (쭉 그어지기)
var _texts: Array = []      # {pos, text, color, t}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func spacing() -> float:
	return minf(size.x / rules.w, size.y / rules.h)


func origin() -> Vector2:
	var s := spacing()
	return (size - Vector2(rules.w, rules.h) * s) / 2.0


func dot_pos(d: Vector2i) -> Vector2:
	return origin() + Vector2(d.x, d.y) * spacing()


func edge_mid(e: int) -> Vector2:
	var ends := rules.endpoints(e)
	return (dot_pos(ends[0]) + dot_pos(ends[1])) / 2.0


# 손가락 자리 → 가장 가까운 아직 안 그은 선 (없으면 -1)
func edge_at(p: Vector2) -> int:
	var best := -1
	var best_d := spacing() * 0.42
	for e in range(rules.edges.size()):
		if rules.edges[e] != -1:
			continue
		var ends := rules.endpoints(e)
		var a := dot_pos(ends[0])
		var b := dot_pos(ends[1])
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		# 선 끝(점) 가까이는 덜 잡히게: 가운데에 가까울수록 유리
		var d := p.distance_to(q) + p.distance_to((a + b) / 2.0) * 0.25
		if d < best_d:
			best_d = d
			best = e
	return best


func on_line(e: int, got: Array, who: int) -> void:
	_drawn_at[e] = _clock
	last_edge = e
	for b in got:
		_pop[b] = _clock
		var r: int = b / rules.w
		var c: int = b % rules.w
		var center := origin() + (Vector2(c, r) + Vector2(0.5, 0.5)) * spacing()
		_texts.append({"pos": center, "text": "+1", "color": DotsRules.COLORS[who].lightened(0.4), "t": 0.0})


func _process(delta: float) -> void:
	_clock += delta
	for t in _texts:
		t["t"] += delta
	_texts = _texts.filter(func(t): return t["t"] < 0.9)
	queue_redraw()


func _draw() -> void:
	if rules == null:
		return
	var s := spacing()
	var o := origin()
	# 종이
	var paper := StyleBoxFlat.new()
	paper.bg_color = PAPER
	paper.set_corner_radius_all(22)
	draw_style_box(paper, Rect2(o - Vector2(28, 28), Vector2(rules.w, rules.h) * s + Vector2(56, 56)))
	# 딴 상자
	for b in range(rules.boxes.size()):
		var who: int = rules.boxes[b]
		if who == -1:
			continue
		var r: int = b / rules.w
		var c: int = b % rules.w
		var age: float = _clock - float(_pop.get(b, -10.0))
		var k := clampf(age / 0.25, 0.0, 1.0)
		var grow := lerpf(0.3, 1.0, k) + 0.12 * sin(k * PI)
		var center := o + (Vector2(c, r) + Vector2(0.5, 0.5)) * s
		var half := s * 0.5 * grow - 6.0
		var col: Color = DotsRules.COLORS[who]
		col.a = 0.55
		draw_rect(Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0), col)
		_emoji(DotsRules.ICONS[who], center, int(s * 0.32 * grow))
	# 아직 안 그은 선: 흐린 점선
	for e in range(rules.edges.size()):
		if rules.edges[e] != -1:
			continue
		var ends := rules.endpoints(e)
		var a := dot_pos(ends[0])
		var b2 := dot_pos(ends[1])
		var n := 6
		for i in range(n):
			if i % 2 == 0:
				draw_line(a.lerp(b2, (i + 0.5) / n), a.lerp(b2, (i + 1.3) / n), FAINT, 3.0)
	# 미리 보기
	if preview != -1 and rules.edges[preview] == -1:
		var ends := rules.endpoints(preview)
		var col: Color = Color("#e63946") if preview_risky else DotsRules.COLORS[my_seat]
		var pulse := 0.6 + 0.4 * sin(_clock * 10.0)
		draw_line(dot_pos(ends[0]), dot_pos(ends[1]), Color(col.r, col.g, col.b, 0.35 + 0.3 * pulse), 14.0)
		if preview_risky:
			_text("⚠ 상자를 내줘요", edge_mid(preview) + Vector2(0, -30), 22, Color("#e63946"))
	# 그은 선 (그을 때 쭉 늘어남)
	for e in range(rules.edges.size()):
		var who: int = rules.edges[e]
		if who == -1:
			continue
		var ends := rules.endpoints(e)
		var a := dot_pos(ends[0])
		var b2 := dot_pos(ends[1])
		var k := clampf((_clock - float(_drawn_at.get(e, -10.0))) / 0.15, 0.0, 1.0)
		var mid := (a + b2) / 2.0
		var aa := mid.lerp(a, k)
		var bb := mid.lerp(b2, k)
		var col: Color = DotsRules.COLORS[who]
		if e == last_edge:
			draw_line(aa, bb, Color(1, 1, 1, 0.5 + 0.4 * sin(_clock * 8.0)), 18.0)
		draw_line(aa, bb, col.darkened(0.15), 10.0)
		draw_circle(aa, 5, col.darkened(0.15))
		draw_circle(bb, 5, col.darkened(0.15))
	# 점
	for y in range(rules.h + 1):
		for x in range(rules.w + 1):
			var p := dot_pos(Vector2i(x, y))
			draw_circle(p, 10, DOT)
			draw_circle(p + Vector2(-2, -2), 3.5, Color(1, 1, 1, 0.5))
	for t in _texts:
		var k: float = t["t"] / 0.9
		var c2: Color = t["color"]
		c2.a = 1.0 - k
		_text(t["text"], t["pos"] + Vector2(0, -k * 40.0), 40, c2)


func _emoji(text: String, center: Vector2, font_size: int) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-160, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 320, font_size, 7, Color(0, 0, 0, color.a * 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 320, font_size, color)
