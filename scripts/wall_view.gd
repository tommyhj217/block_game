# 🧱 벽 쌓아 길 막기 판 그리기. 내 말이 항상 아래에서 위로 가도록 판을 돌려서 그린다(turns: 90° 몇 번).
# 규칙(rules)은 읽기만. 손가락 위치 → 칸/벽 자리 계산도 여기서 한다.
class_name WallView
extends Control

const COLORS := [Color("#4cc9f0"), Color("#ff6b6b"), Color("#06d6a0"), Color("#ffd166")]
const ICONS := ["🐱", "🐶", "🐸", "🐥"]
const CELL := 64.0                 # 칸 크기
const GAP := 10.0                  # 칸 사이 틈 (벽이 들어가는 곳)
const PITCH := CELL + GAP
const MARGIN := 12.0
const WOOD := Color("#8a5a33")
const MOVE_TIME := 0.22            # 말이 움직이는 시간

var rules: WallRules
var turns := 0                     # 0: 그대로, 1: 시계 방향 90°, 2: 180°, 3: 반시계 90°
var my_seat := 0
var move_marks: Array = []         # 갈 수 있는 칸 (논리 좌표)
var preview := -1                  # 놓아 볼 벽 수 번호 (-1이면 없음)
var preview_ok := false
var _anim := {}                    # 자리 → {from, at}
var _wall_born := {}               # 벽 번호 → 놓인 시각
var _clock := 0.0


func reset() -> void:
	_anim = {}
	_wall_born = {}
	move_marks = []
	preview = -1


func on_move(p: int, from: Vector2i) -> void:
	_anim[p] = {"from": from, "at": _clock}


func on_wall(m: int) -> void:
	_wall_born[m] = _clock


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


# ─── 돌리기 (논리 좌표 ↔ 화면 좌표) ───

# 0~mx 범위 점을 turns만큼 돌림. 칸은 mx=8, 칸 꼭짓점(벽 교차점+1)은 mx=9
static func _rot(c: Vector2i, k: int, mx: int) -> Vector2i:
	match k % 4:
		1: return Vector2i(mx - c.y, c.x)
		2: return Vector2i(mx - c.x, mx - c.y)
		3: return Vector2i(c.y, mx - c.x)
	return c


func vis_cell(c: Vector2i) -> Vector2i:
	return _rot(c, turns, 8)


func logic_cell(v: Vector2i) -> Vector2i:
	return _rot(v, (4 - turns) % 4, 8)


func cell_pos(c: Vector2i) -> Vector2:
	var v := vis_cell(c)
	return Vector2(MARGIN + v.x * PITCH, MARGIN + v.y * PITCH)


func cell_center(c: Vector2i) -> Vector2:
	return cell_pos(c) + Vector2(CELL, CELL) / 2.0


# 손가락 위치 → 칸 (논리 좌표, 밖이면 (-1,-1))
func cell_at(p: Vector2) -> Vector2i:
	var vx := int(floor((p.x - MARGIN + GAP / 2.0) / PITCH))
	var vy := int(floor((p.y - MARGIN + GAP / 2.0) / PITCH))
	if vx < 0 or vx > 8 or vy < 0 or vy > 8:
		return Vector2i(-1, -1)
	return logic_cell(Vector2i(vx, vy))


# 손가락 위치 + 화면에서의 방향(0 가로, 1 세로) → 벽 수 번호 (가장 가까운 교차점)
func wall_at(p: Vector2, vis_o: int) -> int:
	var vx := clampi(int(round((p.x - MARGIN + GAP / 2.0) / PITCH)), 1, 8)
	var vy := clampi(int(round((p.y - MARGIN + GAP / 2.0) / PITCH)), 1, 8)
	var corner := _rot(Vector2i(vx, vy), (4 - turns) % 4, 9)
	var o := vis_o if turns % 2 == 0 else 1 - vis_o
	return WallRules.wall_move(o, corner.x - 1, corner.y - 1)


# 벽 수 번호 → 화면 네모
func wall_rect(m: int) -> Rect2:
	var w := WallRules.wall_parts(m)
	var vc := _rot(Vector2i(w[1] + 1, w[2] + 1), turns, 9)
	var o: int = w[0] if turns % 2 == 0 else 1 - w[0]
	var center := Vector2(MARGIN + vc.x * PITCH - GAP / 2.0, MARGIN + vc.y * PITCH - GAP / 2.0)
	var long := CELL * 2.0 + GAP
	if o == WallRules.H:
		return Rect2(center - Vector2(long / 2.0, GAP / 2.0), Vector2(long, GAP))
	return Rect2(center - Vector2(GAP / 2.0, long / 2.0), Vector2(GAP, long))


func board_size() -> Vector2:
	return Vector2.ONE * (MARGIN * 2 + PITCH * 9 - GAP)


# ─── 그리기 ───

func _draw() -> void:
	if rules == null:
		return
	var bs := board_size()
	# 나무 판
	var sb := StyleBoxFlat.new()
	sb.bg_color = WOOD
	sb.set_corner_radius_all(22)
	sb.border_width_bottom = 12
	sb.border_color = WOOD.darkened(0.45)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 8)
	draw_style_box(sb, Rect2(Vector2.ZERO, bs))
	# 칸: 목표 줄은 그 줄에 가야 하는 사람 색으로 물들임
	for y in range(9):
		for x in range(9):
			var c := Vector2i(x, y)
			var r := Rect2(cell_pos(c), Vector2(CELL, CELL))
			var col := Color("#f3e3c3")
			for p in range(rules.players):
				if WallRules.is_goal(p, c):
					col = col.lerp(COLORS[p], 0.35)
			var cb := StyleBoxFlat.new()
			cb.bg_color = col
			cb.set_corner_radius_all(10)
			cb.border_width_bottom = 4
			cb.border_color = col.darkened(0.25)
			draw_style_box(cb, r)
	# 갈 수 있는 칸 (통통 뛰는 점)
	var pulse := 0.5 + 0.5 * sin(_clock * 6.0)
	for c in move_marks:
		var center := cell_center(c)
		draw_circle(center, 13 + 4 * pulse, Color(COLORS[my_seat], 0.55))
		draw_arc(center, 24, 0, TAU, 32, Color(COLORS[my_seat], 0.5 + 0.4 * pulse), 3.0, true)
	# 놓인 벽 (놓을 때 쑥 자라남)
	for w in rules.walls:
		var m: int = w + WallRules.WALL_BASE
		var t := clampf((_clock - float(_wall_born.get(m, -10.0))) / 0.2, 0.0, 1.0)
		_draw_wall(wall_rect(m), COLORS[rules.walls[w]], t, 1.0)
	# 놓아 볼 벽
	if preview != -1:
		var a := 0.55 + 0.3 * pulse
		_draw_wall(wall_rect(preview), Color("#7dffb0") if preview_ok else Color("#ff5b5b"), 1.0, a)
	# 말
	var font := get_theme_default_font()
	for p in range(rules.players):
		var pos := cell_center(rules.pawns[p])
		if _anim.has(p):
			var t := clampf((_clock - float(_anim[p]["at"])) / MOVE_TIME, 0.0, 1.0)
			var from := cell_center(_anim[p]["from"])
			pos = from.lerp(pos, t) - Vector2(0, sin(t * PI) * 22.0)   # 깡충
		var active := rules.turn == p and not rules.finished()
		draw_circle(pos + Vector2(0, 5), 27, Color(0, 0, 0, 0.3))
		draw_circle(pos, 27, COLORS[p].darkened(0.3))
		draw_circle(pos, 23, COLORS[p])
		if active:
			draw_arc(pos, 31 + 2 * pulse, 0, TAU, 32, Color(1, 1, 1, 0.9), 4.0, true)
		draw_string(font, pos + Vector2(-30, 10), ICONS[p], HORIZONTAL_ALIGNMENT_CENTER, 60, 26)
		if p == my_seat:
			draw_string_outline(font, pos + Vector2(-30, -32), "나", HORIZONTAL_ALIGNMENT_CENTER, 60, 20, 5, Color.BLACK)
			draw_string(font, pos + Vector2(-30, -32), "나", HORIZONTAL_ALIGNMENT_CENTER, 60, 20, Color.WHITE)


func _draw_wall(r: Rect2, col: Color, grow: float, alpha: float) -> void:
	var c := r.get_center()
	var rr := Rect2(c - r.size * grow / 2.0, r.size * grow).grow(2)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Color("#5a3a20"), alpha)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(0, 0, 0, 0.35 * alpha)
	sb.shadow_size = 4
	draw_style_box(sb, rr)
	draw_style_box(_stripe(col, alpha), rr.grow(-3))


func _stripe(col: Color, alpha: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, alpha)
	sb.set_corner_radius_all(4)
	return sb
