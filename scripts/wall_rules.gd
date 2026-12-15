# 🧱 벽 쌓아 길 막기 규칙 (화면 없음). 2~4명, 차례대로, 운 없음.
#   9×9 판. 내 말을 맞은편 끝 줄에 먼저 닿게 하면 승리.
#   내 차례에는 둘 중 하나: ① 말을 한 칸 움직이기 ② 칸 사이에 벽(두 칸 길이)을 하나 세우기
#   벽으로 누군가의 길을 "완전히" 막는 것은 안 된다(돌아가게만 할 수 있음).
#   바로 옆에 다른 말이 있으면 뛰어넘는다. 뒤가 막혀 있으면 옆으로 비껴 뛴다.
#
# 좌표: 칸 (x, y) 0~8, 위가 y=0. 벽은 칸 네 개가 만나는 "틈 교차점" (x, y) 0~7과 방향(가로 H, 세로 V).
#   가로벽 (x, y): y줄과 y+1줄 사이를, x칸과 x+1칸 넓이로 막음
#   세로벽 (x, y): x칸과 x+1칸 사이를, y줄과 y+1줄 높이로 막음
# 수(move) 번호: 말 이동 = 칸 번호(y*9+x, 0~80). 벽 = WALL_BASE + 방향*64 + y*8 + x (방향 0 가로, 1 세로)
class_name WallRules
extends RefCounted

const N := 9
const WALL_BASE := 100
const H := 0
const V := 1
const STARTS := [Vector2i(4, 8), Vector2i(4, 0), Vector2i(0, 4), Vector2i(8, 4)]   # 자리 0 아래, 1 위, 2 왼쪽, 3 오른쪽
const WALLS_FOR := {2: 10, 3: 7, 4: 5}      # 사람 수 → 한 사람 벽 수
const STEPS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const MAX_MOVES := 400                      # 이만큼 두어도 안 끝나면 목표에 가장 가까운 사람 승리(거의 안 일어남)

var players := 2
var pawns: Array = []        # 자리별 말 위치 Vector2i
var walls_left: Array = []   # 자리별 남은 벽 수
var walls := {}              # 벽 번호(WALL_BASE 빼기 전 0~127) → 놓은 자리
var turn := 0
var winner := -1
var moves_made := 0
var events: Array = []       # {t:"move", p, from, to} / {t:"wall", p, w} / {t:"end", p}
var _block := {}             # 막힌 이음새: "작은칸번호,큰칸번호" → true (벽이 놓일 때 채움)


func setup(n_players: int, first: int) -> void:
	players = clampi(n_players, 2, 4)
	pawns = []
	walls_left = []
	for k in range(players):
		pawns.append(STARTS[k])
		walls_left.append(WALLS_FOR[players])
	walls = {}
	_block = {}
	turn = first % players
	winner = -1
	moves_made = 0
	events = []


func finished() -> bool:
	return winner != -1


static func idx(c: Vector2i) -> int:
	return c.y * N + c.x


static func cell(i: int) -> Vector2i:
	return Vector2i(i % N, i / N)


static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.x < N and c.y >= 0 and c.y < N


static func wall_move(o: int, x: int, y: int) -> int:
	return WALL_BASE + o * 64 + y * 8 + x


# 벽 수 번호 → [방향, x, y]
static func wall_parts(m: int) -> Array:
	var w := m - WALL_BASE
	return [w / 64, w % 8, (w % 64) / 8]


# 자리 p가 닿아야 하는 곳인지
static func is_goal(p: int, c: Vector2i) -> bool:
	match p:
		0: return c.y == 0
		1: return c.y == N - 1
		2: return c.x == N - 1
		_: return c.x == 0


func _key(a: Vector2i, b: Vector2i) -> String:
	var i := idx(a)
	var j := idx(b)
	return "%d,%d" % [mini(i, j), maxi(i, j)]


# 두 이웃 칸 사이가 벽으로 막혔는지
func blocked(a: Vector2i, b: Vector2i) -> bool:
	return _block.has(_key(a, b))


func _occupied(c: Vector2i) -> bool:
	return pawns.has(c)


# ─── 말 움직이기 ───

# 자리 p의 말이 갈 수 있는 칸들 (뛰어넘기 포함)
func pawn_moves(p: int) -> Array:
	var out := []
	var me: Vector2i = pawns[p]
	for d in STEPS:
		var n: Vector2i = me + d
		if not inside(n) or blocked(me, n):
			continue
		if not _occupied(n):
			out.append(n)
			continue
		# 옆에 말이 있음 → 그 뒤로 뛰어넘기
		var j: Vector2i = n + d
		if inside(j) and not blocked(n, j) and not _occupied(j):
			out.append(j)
		else:
			# 뒤가 막혔으면 옆으로 비껴 뛰기
			for s in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
				var side: Vector2i = n + s
				if inside(side) and not blocked(n, side) and not _occupied(side) and not out.has(side):
					out.append(side)
	return out


# ─── 벽 ───

# 벽을 놓을 수 있는 자리인지 (겹침·교차만 확인. 길 막힘은 can_wall에서)
func wall_fits(o: int, x: int, y: int) -> bool:
	if x < 0 or x > 7 or y < 0 or y > 7:
		return false
	if walls.has(wall_move(H, x, y) - WALL_BASE) or walls.has(wall_move(V, x, y) - WALL_BASE):
		return false   # 같은 교차점에 벽이 있으면(같은 방향 겹침, 다른 방향 십자 교차) 안 됨
	if o == H:
		return not walls.has(wall_move(H, x - 1, y) - WALL_BASE) and not walls.has(wall_move(H, x + 1, y) - WALL_BASE)
	return not walls.has(wall_move(V, x, y - 1) - WALL_BASE) and not walls.has(wall_move(V, x, y + 1) - WALL_BASE)


# 벽이 막는 두 이음새 [[a, b], [c, d]]
static func wall_edges(o: int, x: int, y: int) -> Array:
	if o == H:
		return [[Vector2i(x, y), Vector2i(x, y + 1)], [Vector2i(x + 1, y), Vector2i(x + 1, y + 1)]]
	return [[Vector2i(x, y), Vector2i(x + 1, y)], [Vector2i(x, y + 1), Vector2i(x + 1, y + 1)]]


func can_wall(p: int, o: int, x: int, y: int) -> bool:
	if walls_left[p] <= 0 or not wall_fits(o, x, y):
		return false
	_set_wall(o, x, y, true)
	var ok := true
	for k in range(players):
		if distance(k) < 0:
			ok = false
			break
	_set_wall(o, x, y, false)
	return ok


func _set_wall(o: int, x: int, y: int, on: bool) -> void:
	for e in wall_edges(o, x, y):
		if on:
			_block[_key(e[0], e[1])] = true
		else:
			_block.erase(_key(e[0], e[1]))


# 자리 p가 목표까지 가는 가장 짧은 걸음 수 (다른 말은 무시, 벽만 봄). 길이 없으면 -1
func distance(p: int) -> int:
	return _bfs(p)["d"]


# 가장 짧은 길의 칸 목록 (AI·힌트용, 시작 칸 제외)
func shortest_path(p: int) -> Array:
	return _bfs(p)["path"]


func _bfs(p: int) -> Dictionary:
	var start: Vector2i = pawns[p]
	if is_goal(p, start):
		return {"d": 0, "path": []}
	var prev := {start: start}
	var queue := [start]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		for d in STEPS:
			var n: Vector2i = c + d
			if not inside(n) or prev.has(n) or blocked(c, n):
				continue
			prev[n] = c
			if is_goal(p, n):
				var path := [n]
				var back: Vector2i = c
				while back != start:
					path.push_front(back)
					back = prev[back]
				return {"d": path.size(), "path": path}
			queue.append(n)
	return {"d": -1, "path": []}


# ─── 두기 ───

func legal(m: int) -> bool:
	if finished():
		return false
	if m >= WALL_BASE:
		var w := wall_parts(m)
		return m < WALL_BASE + 128 and can_wall(turn, w[0], w[1], w[2])
	return m >= 0 and m < N * N and pawn_moves(turn).has(cell(m))


func play(m: int) -> bool:
	if not legal(m):
		return false
	var p := turn
	if m >= WALL_BASE:
		var w := wall_parts(m)
		walls[m - WALL_BASE] = p
		_set_wall(w[0], w[1], w[2], true)
		walls_left[p] -= 1
		events.append({"t": "wall", "p": p, "w": m})
	else:
		var from: Vector2i = pawns[p]
		pawns[p] = cell(m)
		events.append({"t": "move", "p": p, "from": from, "to": cell(m)})
		if is_goal(p, cell(m)):
			winner = p
	moves_made += 1
	if winner == -1 and moves_made >= MAX_MOVES:
		var best := 0
		for k in range(players):
			if distance(k) < distance(best):
				best = k
		winner = best
	if winner != -1:
		events.append({"t": "end", "p": winner})
	else:
		turn = (turn + 1) % players
	return true


func clone() -> WallRules:
	var r := WallRules.new()
	r.players = players
	r.pawns = pawns.duplicate()
	r.walls_left = walls_left.duplicate()
	r.walls = walls.duplicate()
	r._block = _block.duplicate()
	r.turn = turn
	r.winner = winner
	r.moves_made = moves_made
	return r


func snapshot_hash() -> int:
	var ws := walls.keys()
	ws.sort()
	return hash([pawns, walls_left, ws, turn, winner, moves_made])
