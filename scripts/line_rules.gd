# ⭕ OXO · 🔴 네 알 잇기 규칙 (화면 없음). 두 놀이 모두 "내 표시를 한 줄로 먼저 잇기"라 규칙 하나로 함께 쓴다.
#   OXO("ttt"):  3×3 칸 아무 데나 놓기, 3개 잇기
#   네 알("four"): 7칸 × 6줄, 칸(세로줄)을 고르면 맨 아래 빈칸으로 떨어짐, 4개 잇기
# 수(move) 번호: OXO는 칸 번호(y*열+x), 네 알 잇기는 세로줄 번호(x).
class_name LineRules
extends RefCounted

const VARIANTS := {
	"ttt": {"cols": 3, "rows": 3, "need": 3, "gravity": false},
	"four": {"cols": 7, "rows": 6, "need": 4, "gravity": true},
}
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]   # 가로·세로·두 대각선

var variant := "ttt"
var cols := 3
var rows := 3
var need := 3
var gravity := false
var cells := PackedInt32Array()   # 칸마다 -1(빈칸) 또는 0·1(누구 것)
var turn := 0                     # 지금 둘 사람 (0 또는 1)
var winner := -1                  # -1: 아직, 0·1: 이긴 사람, -2: 비김
var win_cells: Array = []         # 이긴 줄의 칸 번호들 (줄 긋기 연출에 씀)
var moves_made := 0               # 지금까지 둔 수 (연결에서 순서 확인용)
var history: Array = []           # 놓인 칸 번호 순서 (되돌리기용)
var events: Array = []            # 화면이 읽어 갈 일들: {t:"place", cell, p} / {t:"end"}


func setup(v: String, first: int) -> void:
	variant = v
	var info: Dictionary = VARIANTS[v]
	cols = info["cols"]
	rows = info["rows"]
	need = info["need"]
	gravity = info["gravity"]
	cells = PackedInt32Array()
	cells.resize(cols * rows)
	cells.fill(-1)
	turn = first
	winner = -1
	win_cells = []
	moves_made = 0
	history = []
	events = []


func finished() -> bool:
	return winner != -1


# 둘 수 있는 수 목록
func legal_moves() -> Array:
	var out := []
	if finished():
		return out
	if gravity:
		for x in range(cols):
			if cells[x] == -1:   # 맨 윗칸이 비어 있으면 그 줄에 넣을 수 있음
				out.append(x)
	else:
		for i in range(cells.size()):
			if cells[i] == -1:
				out.append(i)
	return out


# 수 → 실제로 놓일 칸 번호 (못 두면 -1)
func target_cell(m: int) -> int:
	if gravity:
		if m < 0 or m >= cols:
			return -1
		for y in range(rows - 1, -1, -1):   # 아래에서 위로 빈칸 찾기
			if cells[y * cols + m] == -1:
				return y * cols + m
		return -1
	if m < 0 or m >= cells.size() or cells[m] != -1:
		return -1
	return m


# 한 수 두기. 성공하면 true (차례가 넘어가고, 이기거나 비기면 끝)
func play(m: int) -> bool:
	if finished():
		return false
	var c := target_cell(m)
	if c == -1:
		return false
	var p := turn
	cells[c] = p
	history.append(c)
	moves_made += 1
	events.append({"t": "place", "cell": c, "p": p})
	var line := _line_through(c)
	if not line.is_empty():
		winner = p
		win_cells = line
	elif history.size() == cells.size():
		winner = -2
	if finished():
		events.append({"t": "end"})
	else:
		turn = 1 - turn
	return true


# AI가 미리 둬 보고 되돌릴 때 쓰는 빠른 두기·되돌리기 (사건 없음)
func push(m: int) -> bool:
	var c := target_cell(m)
	if c == -1:
		return false
	cells[c] = turn
	history.append(c)
	if not _line_through(c).is_empty():
		winner = turn
	elif history.size() == cells.size():
		winner = -2
	turn = 1 - turn
	return true


func pop() -> void:
	var c: int = history.pop_back()
	cells[c] = -1
	winner = -1
	turn = 1 - turn


# 칸 c를 지나는 need개 줄이 있으면 그 칸들을 돌려줌
func _line_through(c: int) -> Array:
	var p := cells[c]
	var x0 := c % cols
	var y0 := c / cols
	for d in DIRS:
		var line := [c]
		for s in [1, -1]:   # 양쪽으로 같은 표시 세기
			var x: int = x0 + d.x * s
			var y: int = y0 + d.y * s
			while x >= 0 and x < cols and y >= 0 and y < rows and cells[y * cols + x] == p:
				line.append(y * cols + x)
				x += d.x * s
				y += d.y * s
		if line.size() >= need:
			return line
	return []


# 두 폰이 같은 판인지 비교하는 값 (시험용)
func snapshot_hash() -> int:
	return hash([cells, turn, winner, moves_made])
