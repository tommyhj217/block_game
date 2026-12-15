# ⭕ OXO · 🔴 네 알 잇기 판 그리기.
#   OXO: 종이 위에 손으로 그은 듯한 격자, ⭕와 ✕가 붓으로 그려지듯 나타남
#   네 알: 파란 판에 구멍, 알이 위에서 톡 떨어져 통통 튐
# 규칙(rules)은 읽기만 한다. 칸 위치 계산(cell_rect, column_at, cell_at)도 여기서 맡는다.
class_name LineView
extends Control

const COLORS := [Color("#4cc9f0"), Color("#ff6b6b")]       # OXO: ⭕ 파랑, ✕ 빨강
const DISC_COLORS := [Color("#ffd166"), Color("#ff5d73")]  # 네 알: 노랑, 빨강
const PAPER := Color("#f6f1e4")
const INK := Color("#3b4a6b")
const FOUR_BOARD := Color("#2f5fd0")
const DROP_TIME := 0.32           # 알이 떨어지는 시간(초)
const DRAW_TIME := 0.25           # ⭕·✕가 그려지는 시간(초)

var rules: LineRules
var hover := -1                   # 네 알: 손가락이 있는 세로줄 (미리 보기 알)
var hover_player := 0
var _born := {}                   # 칸 번호 → 놓인 시각 (떨어짐·그리기 연출)
var _win_at := -1.0               # 이긴 줄이 그어지기 시작한 시각
var _clock := 0.0


func reset() -> void:
	_born = {}
	_win_at = -1.0
	hover = -1


func on_place(cell: int) -> void:
	_born[cell] = _clock


func on_win() -> void:
	_win_at = _clock


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


# ─── 칸 위치 ───

# 판이 그려지는 네모 (이 노드 안 좌표). 네 알은 위쪽 한 줄을 미리 보기 알 자리로 비워 둠
func board_rect() -> Rect2:
	if rules == null:
		return Rect2()
	var top := 0.0 if not rules.gravity else 100.0
	var cell := minf(size.x / rules.cols, (size.y - top) / rules.rows)
	var w := cell * rules.cols
	var h := cell * rules.rows
	return Rect2(Vector2((size.x - w) / 2.0, top + (size.y - top - h) / 2.0), Vector2(w, h))


func cell_size() -> float:
	return board_rect().size.x / rules.cols


func cell_rect(c: int) -> Rect2:
	var b := board_rect()
	var s := cell_size()
	return Rect2(b.position + Vector2(c % rules.cols, c / rules.cols) * s, Vector2(s, s))


# 손가락 위치 → 칸 번호 (OXO) / 세로줄 (네 알). 밖이면 -1
func cell_at(p: Vector2) -> int:
	var b := board_rect()
	if not b.has_point(p):
		return -1
	var s := cell_size()
	return int((p.y - b.position.y) / s) * rules.cols + int((p.x - b.position.x) / s)


func column_at(p: Vector2) -> int:
	var b := board_rect()
	if p.x < b.position.x or p.x >= b.end.x or p.y > b.end.y + 40:
		return -1
	return int((p.x - b.position.x) / cell_size())


# ─── 그리기 ───

func _draw() -> void:
	if rules == null:
		return
	if rules.gravity:
		_draw_four()
	else:
		_draw_ttt()


func _draw_ttt() -> void:
	var b := board_rect()
	var s := cell_size()
	# 종이 카드
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(28)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 8)
	draw_style_box(sb, b.grow(18))
	# 손으로 그은 듯 살짝 휜 격자선
	for k in range(1, 3):
		var x := b.position.x + k * s
		var y := b.position.y + k * s
		_wobbly(Vector2(x, b.position.y + 14), Vector2(x, b.end.y - 14), 9.0, k)
		_wobbly(Vector2(b.position.x + 14, y), Vector2(b.end.x - 14, y), 9.0, k + 5)
	for c in range(rules.cells.size()):
		var p := rules.cells[c]
		if p == -1:
			continue
		var t := clampf((_clock - float(_born.get(c, -10.0))) / DRAW_TIME, 0.0, 1.0)
		var r := cell_rect(c)
		var center := r.get_center()
		var rad := s * 0.3
		if p == 0:
			# ⭕: 시계 방향으로 그려짐
			draw_arc(center, rad, -PI / 2, -PI / 2 + TAU * t, 48, COLORS[0], s * 0.09, true)
		else:
			# ✕: 두 획이 차례로 그어짐
			var t1 := clampf(t * 2.0, 0.0, 1.0)
			var t2 := clampf(t * 2.0 - 1.0, 0.0, 1.0)
			var a := center + Vector2(-rad, -rad)
			var bb := center + Vector2(rad, rad)
			draw_line(a, a.lerp(bb, t1), COLORS[1], s * 0.09, true)
			if t2 > 0:
				var c2 := center + Vector2(rad, -rad)
				var d2 := center + Vector2(-rad, rad)
				draw_line(c2, c2.lerp(d2, t2), COLORS[1], s * 0.09, true)
	_draw_win_line(COLORS[rules.winner] if rules.winner >= 0 else Color.WHITE)


func _wobbly(a: Vector2, b: Vector2, width: float, seed_k: int) -> void:
	var pts := PackedVector2Array()
	var n := 12
	var normal := (b - a).orthogonal().normalized()
	for i in range(n + 1):
		var t := float(i) / n
		pts.append(a.lerp(b, t) + normal * sin(t * 5.0 + seed_k) * 2.5)
	draw_polyline(pts, INK, width, true)


func _draw_four() -> void:
	var b := board_rect()
	var s := cell_size()
	var rad := s * 0.4
	# 미리 보기 알 (판 위쪽)
	if hover >= 0 and not rules.finished():
		var hx := b.position.x + (hover + 0.5) * s
		var bob := sin(_clock * 6.0) * 4.0
		_disc(Vector2(hx, b.position.y - 54 + bob), rad, DISC_COLORS[hover_player], 0.85)
		draw_rect(Rect2(b.position.x + hover * s, b.position.y, s, b.size.y), Color(1, 1, 1, 0.08))
	# 판 바탕 (둥근 파란 판 + 아래 받침)
	var sb := StyleBoxFlat.new()
	sb.bg_color = FOUR_BOARD
	sb.set_corner_radius_all(26)
	sb.border_width_bottom = 14
	sb.border_color = FOUR_BOARD.darkened(0.4)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 10)
	draw_style_box(sb, b.grow(14))
	# 구멍 + 알 (떨어지는 중이면 위에서 내려옴, 바닥에 닿으면 살짝 통)
	for c in range(rules.cells.size()):
		var r := cell_rect(c)
		var center := r.get_center()
		draw_circle(center, rad, Color("#111a33"))
		draw_arc(center, rad, 0, TAU, 32, FOUR_BOARD.darkened(0.3), 3.0, true)
		var p := rules.cells[c]
		if p == -1:
			continue
		var t := clampf((_clock - float(_born.get(c, -10.0))) / DROP_TIME, 0.0, 1.0)
		var start_y := b.position.y - 54
		var y := lerpf(start_y, center.y, t * t)   # 점점 빨라지며 떨어짐
		if t >= 1.0:
			var since := _clock - float(_born.get(c, -10.0)) - DROP_TIME
			y -= maxf(0.0, sin(since * 18.0)) * 8.0 * maxf(0.0, 1.0 - since * 4.0)   # 통!
		_disc(Vector2(center.x, y), rad * 0.92, DISC_COLORS[p], 1.0)
	_draw_win_line(Color.WHITE)


# 반짝이는 동그란 알
func _disc(center: Vector2, rad: float, col: Color, alpha: float) -> void:
	draw_circle(center, rad, Color(col.darkened(0.25), alpha))
	draw_circle(center, rad * 0.8, Color(col, alpha))
	draw_circle(center + Vector2(-rad * 0.3, -rad * 0.3), rad * 0.22, Color(1, 1, 1, 0.45 * alpha))


# 이긴 줄: 처음 칸에서 끝 칸까지 굵은 선이 쭉 그어짐
func _draw_win_line(col: Color) -> void:
	if _win_at < 0 or rules.win_cells.size() < 2:
		return
	var cs: Array = rules.win_cells.duplicate()
	cs.sort()
	var a := cell_rect(cs[0]).get_center()
	var z := cell_rect(cs[cs.size() - 1]).get_center()
	var t := clampf((_clock - _win_at) / 0.45, 0.0, 1.0)
	var glow := 0.6 + 0.4 * sin(_clock * 8.0)
	draw_line(a, a.lerp(z, t), Color(0, 0, 0, 0.35), cell_size() * 0.16 + 6, true)
	draw_line(a, a.lerp(z, t), Color(col, glow), cell_size() * 0.12, true)
	for c in rules.win_cells:
		draw_arc(cell_rect(c).get_center(), cell_size() * 0.44, 0, TAU, 32, Color(1, 1, 1, glow * t), 4.0, true)
