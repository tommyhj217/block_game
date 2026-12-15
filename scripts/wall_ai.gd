# 🧱 벽 쌓아 길 막기 혼자 하기 상대.
# 생각 방법: "내 남은 걸음"과 "가장 앞선 상대의 남은 걸음"을 비교한다.
#   말 움직이기 후보: 갈 수 있는 칸마다 움직인 뒤 내 남은 걸음
#   벽 후보: 가장 앞선 상대의 지름길 위 이음새를 막는 벽들 → 놓은 뒤 상대가 얼마나 돌아가야 하는지
#   점수 = 상대 남은 걸음 − 내 남은 걸음 (벽은 아껴 쓰도록 조금 빼기). 가장 큰 수를 둔다.
class_name WallAI
extends RefCounted

const LEVELS := [
	{"name": "쉬움", "path_edges": 2, "wall_cost": 1.5, "random": 0.3},
	{"name": "보통", "path_edges": 4, "wall_cost": 0.9, "random": 0.08},
	{"name": "어려움", "path_edges": 8, "wall_cost": 0.4, "random": 0.0},
]

var level := 1
var rng := RandomNumberGenerator.new()


func setup(lv: int, seed_value: int) -> void:
	level = clampi(lv, 0, LEVELS.size() - 1)
	rng.seed = seed_value


func choose(r: WallRules) -> int:
	if r.finished():
		return -1
	var me := r.turn
	var info: Dictionary = LEVELS[level]
	var moves := r.pawn_moves(me)
	# 1) 바로 도착하면 무조건
	for c in moves:
		if WallRules.is_goal(me, c):
			return WallRules.idx(c)
	# 2) 가끔 엉뚱한 수 (쉬움·보통)
	if rng.randf() < float(info["random"]) and not moves.is_empty():
		return WallRules.idx(moves[rng.randi_range(0, moves.size() - 1)])
	var best_score := -1000.0
	var best: Array = []
	# 3) 말 움직이기 후보
	for c in moves:
		var t := r.clone()
		t.pawns[me] = c
		var s := _score(t, me) + 0.01 * rng.randf()
		if s > best_score:
			best_score = s
			best = [WallRules.idx(c)]
		elif is_equal_approx(s, best_score):
			best.append(WallRules.idx(c))
	# 4) 벽 후보: 가장 앞선 상대의 지름길을 막는 벽
	if r.walls_left[me] > 0:
		var leader := _leader(r, me)
		var urgent := r.distance(leader) <= 2   # 상대가 곧 도착하면 벽을 아끼지 않음
		var cost: float = 0.0 if urgent else float(info["wall_cost"])
		# 벽이 줄어들수록 하나하나 더 아껴 씀
		cost += 0.15 * (WallRules.WALLS_FOR[r.players] - r.walls_left[me]) * (0.0 if urgent else 1.0)
		for m in _wall_candidates(r, leader, int(info["path_edges"])):
			var w := WallRules.wall_parts(m)
			if not r.can_wall(me, w[0], w[1], w[2]):
				continue
			var t := r.clone()
			t.walls[m - WallRules.WALL_BASE] = me
			t._set_wall(w[0], w[1], w[2], true)
			t.walls_left[me] -= 1
			var s := _score(t, me) - cost + 0.01 * rng.randf()
			if s > best_score:
				best_score = s
				best = [m]
	if best.is_empty():
		return -1
	return best[rng.randi_range(0, best.size() - 1)]


# 판 점수 (나 me 입장): 가장 앞선 상대의 남은 걸음 − 내 남은 걸음
func _score(t: WallRules, me: int) -> float:
	var mine := t.distance(me)
	var opp := 999
	for k in range(t.players):
		if k != me:
			opp = mini(opp, t.distance(k))
	# 상대가 먼저 움직이므로 같은 걸음이면 내가 조금 불리 (−0.5)
	return float(opp - mine) - 0.5


func _leader(r: WallRules, me: int) -> int:
	var best := -1
	for k in range(r.players):
		if k != me and (best == -1 or r.distance(k) < r.distance(best)):
			best = k
	return best


# 상대 p의 지름길 앞쪽 몇 걸음의 이음새를 막는 벽 번호들
func _wall_candidates(r: WallRules, p: int, edges: int) -> Array:
	var out := []
	var path := [r.pawns[p]] + r.shortest_path(p)
	for i in range(mini(edges, path.size() - 1)):
		var a: Vector2i = path[i]
		var b: Vector2i = path[i + 1]
		var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
		if a.x == b.x:
			# 위아래 이음새 → 가로벽 (x, y) 또는 (x-1, y)
			for x in [lo.x, lo.x - 1]:
				if x >= 0 and x <= 7 and lo.y <= 7:
					out.append(WallRules.wall_move(WallRules.H, x, lo.y))
		else:
			# 좌우 이음새 → 세로벽 (x, y) 또는 (x, y-1)
			for y in [lo.y, lo.y - 1]:
				if y >= 0 and y <= 7 and lo.x <= 7:
					out.append(WallRules.wall_move(WallRules.V, lo.x, y))
	return out
