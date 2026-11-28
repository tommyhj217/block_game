# 📦 점 잇기 상자 따먹기: 규칙만 (화면 없음).
# 상자가 가로 w개 × 세로 h개. 점은 (w+1)×(h+1)개.
# 선 번호: 가로선 먼저 (r: 0~h, c: 0~w-1) → r*w + c, 그다음 세로선 (r: 0~h-1, c: 0~w) → 가로선 수 + r*(w+1) + c
# 상자 번호: r*w + c
class_name DotsRules
extends RefCounted

const SIZES := {"small": Vector2i(4, 4), "normal": Vector2i(5, 6), "large": Vector2i(6, 8)}
const SIZE_NAMES := {"small": "작게 4×4", "normal": "보통 5×6", "large": "크게 6×8"}
const TURN_TIME := 20.0
const COLORS := [Color("#e63946"), Color("#3a86ff"), Color("#2fbf71"), Color("#f4a300")]
const ICONS := ["🔴", "🔵", "🟢", "🟡"]

var w := 5
var h := 6
var players := 2
var edges := PackedInt32Array()   # 선마다 그은 사람 (-1 = 아직)
var boxes := PackedInt32Array()   # 상자마다 딴 사람 (-1 = 아직)
var scores := [0, 0, 0, 0]
var turn := 0
var moves_made := 0
var combo := 0                    # 이번 차례에 연속으로 딴 상자 수
var finished := false
var winner := -1                  # 이긴 자리, -2 = 무승부
var events: Array = []


func setup(size_key: String, n_players: int, first: int) -> void:
	var sz: Vector2i = SIZES.get(size_key, SIZES["normal"])
	w = sz.x
	h = sz.y
	players = clampi(n_players, 2, 4)
	edges = PackedInt32Array()
	edges.resize(edge_count())
	edges.fill(-1)
	boxes = PackedInt32Array()
	boxes.resize(w * h)
	boxes.fill(-1)
	scores = [0, 0, 0, 0]
	turn = first % players
	moves_made = 0
	combo = 0
	finished = false
	winner = -1
	events = [{"t": "turn", "p": turn, "again": false}]   # 첫 차례 알림 (시간 막대·AI 대기 시작)


func h_count() -> int:
	return (h + 1) * w


func edge_count() -> int:
	return h_count() + h * (w + 1)


func h_edge(r: int, c: int) -> int:
	return r * w + c


func v_edge(r: int, c: int) -> int:
	return h_count() + r * (w + 1) + c


func is_horizontal(e: int) -> bool:
	return e < h_count()


# 선의 양 끝 점 (점 좌표: x = 열, y = 줄)
func endpoints(e: int) -> Array:
	if is_horizontal(e):
		var r := e / w
		var c := e % w
		return [Vector2i(c, r), Vector2i(c + 1, r)]
	var k := e - h_count()
	var r2 := k / (w + 1)
	var c2 := k % (w + 1)
	return [Vector2i(c2, r2), Vector2i(c2, r2 + 1)]


func box_edges(b: int) -> Array:
	var r := b / w
	var c := b % w
	return [h_edge(r, c), h_edge(r + 1, c), v_edge(r, c), v_edge(r, c + 1)]


# 이 선에 붙은 상자들 (1개 또는 2개)
func edge_boxes(e: int) -> Array:
	var out := []
	if is_horizontal(e):
		var r := e / w
		var c := e % w
		if r > 0:
			out.append((r - 1) * w + c)
		if r < h:
			out.append(r * w + c)
	else:
		var k := e - h_count()
		var r2 := k / (w + 1)
		var c2 := k % (w + 1)
		if c2 > 0:
			out.append(r2 * w + c2 - 1)
		if c2 < w:
			out.append(r2 * w + c2)
	return out


func sides(b: int) -> int:
	var n := 0
	for e in box_edges(b):
		if edges[e] != -1:
			n += 1
	return n


func free_edges() -> Array:
	var out := []
	for e in range(edges.size()):
		if edges[e] == -1:
			out.append(e)
	return out


# 이 선을 그으면 상자의 세 번째 변이 되는지 (상대에게 상자를 내주는 위험한 선)
func is_risky(e: int) -> bool:
	for b in edge_boxes(e):
		if sides(b) == 2:
			return true
	return false


func completes(e: int) -> bool:
	for b in edge_boxes(e):
		if sides(b) == 3:
			return true
	return false


# 선을 긋는다. 상자를 닫으면 그 사람 것이 되고 한 번 더, 아니면 다음 사람.
func play(e: int) -> bool:
	if finished or e < 0 or e >= edges.size() or edges[e] != -1:
		return false
	var who := turn
	edges[e] = who
	moves_made += 1
	var got := []
	for b in edge_boxes(e):
		if sides(b) == 4 and boxes[b] == -1:
			boxes[b] = who
			scores[who] += 1
			got.append(b)
	if got.is_empty():
		combo = 0
		turn = (turn + 1) % players
	else:
		combo += got.size()
	events.append({"t": "line", "e": e, "p": who, "boxes": got, "combo": combo})
	if moves_made >= edges.size():
		_finish()
	else:
		events.append({"t": "turn", "p": turn, "again": not got.is_empty()})
	return true


func _finish() -> void:
	finished = true
	var best := -1
	var tie := false
	for p in range(players):
		if best == -1 or scores[p] > scores[best]:
			best = p
			tie = false
		elif scores[p] == scores[best]:
			tie = true
	winner = -2 if tie else best
	events.append({"t": "end", "winner": winner})


func clone() -> DotsRules:
	var c := DotsRules.new()
	c.w = w
	c.h = h
	c.players = players
	c.edges = edges.duplicate()
	c.boxes = boxes.duplicate()
	c.scores = scores.duplicate()
	c.turn = turn
	c.moves_made = moves_made
	return c
