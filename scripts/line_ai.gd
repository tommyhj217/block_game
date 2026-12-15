# ⭕ OXO · 🔴 네 알 잇기 혼자 하기 상대.
# 미니맥스(서로 가장 좋은 수를 둔다고 보고 몇 수 앞까지 읽기) + 알파-베타 가지치기(볼 필요 없는 수는 건너뜀).
#   OXO는 판이 작아서 끝까지 다 읽는다(어려움은 절대 안 짐). 네 알 잇기는 정해진 수만큼만 읽고 판 모양 점수로 어림.
class_name LineAI
extends RefCounted

const LEVELS := [
	{"name": "쉬움", "ttt_depth": 2, "four_depth": 2, "mistake": 0.35},
	{"name": "보통", "ttt_depth": 9, "four_depth": 3, "mistake": 0.12},
	{"name": "어려움", "ttt_depth": 9, "four_depth": 5, "mistake": 0.0},
]
const WIN := 100000

var level := 1
var rng := RandomNumberGenerator.new()
var _me := 0


func setup(lv: int, seed_value: int) -> void:
	level = clampi(lv, 0, LEVELS.size() - 1)
	rng.seed = seed_value


# 둘 수 하나 고르기 (판 r은 건드리지 않음: 복사해서 생각)
func choose(r: LineRules) -> int:
	var moves := r.legal_moves()
	if moves.is_empty():
		return -1
	var info: Dictionary = LEVELS[level]
	var t := LineRules.new()
	t.setup(r.variant, r.turn)
	t.cells = r.cells.duplicate()
	t.history = r.history.duplicate()
	_me = r.turn
	# 바로 이기는 수는 쉬움도 둔다
	for m in moves:
		t.push(m)
		var won := t.winner == _me
		t.pop()
		if won:
			return m
	# 실수: 가끔 아무 데나 (단, 상대가 바로 이기는 걸 막는 건 보통부터는 안 놓침)
	if rng.randf() < float(info["mistake"]):
		if level >= 1:
			var block := _must_block(t, moves)
			if block != -1:
				return block
		return moves[rng.randi_range(0, moves.size() - 1)]
	var depth: int = info["ttt_depth"] if r.variant == "ttt" else info["four_depth"]
	var best := -WIN * 10
	var best_moves := []
	for m in _ordered(t, moves):
		t.push(m)
		var v := -_negamax(t, depth - 1, -WIN * 10, WIN * 10, 1)
		t.pop()
		if v > best:
			best = v
			best_moves = [m]
		elif v == best:
			best_moves.append(m)
	return best_moves[rng.randi_range(0, best_moves.size() - 1)]


# 상대가 다음에 바로 이기는 자리가 있으면 그 자리
func _must_block(t: LineRules, moves: Array) -> int:
	for m in moves:
		t.turn = 1 - _me
		t.push(m)
		var lose := t.winner == 1 - _me
		t.pop()
		t.turn = _me
		if lose:
			return m
	return -1


# 가운데 수부터 보면 가지치기가 잘 된다
func _ordered(t: LineRules, moves: Array) -> Array:
	var out := moves.duplicate()
	var mid := (t.cols - 1) / 2.0
	if t.gravity:
		out.sort_custom(func(a, b): return absf(a - mid) < absf(b - mid))
	else:
		out.sort_custom(func(a, b): return absf(a % t.cols - mid) + absf(a / t.cols - mid) < absf(b % t.cols - mid) + absf(b / t.cols - mid))
	return out


# 지금 둘 사람 입장의 점수 (클수록 좋음). ply: 지금까지 읽은 수 (빨리 이길수록 점수 큼)
func _negamax(t: LineRules, depth: int, alpha: int, beta: int, ply: int) -> int:
	if t.winner >= 0:
		return -(WIN - ply)   # 바로 전에 둔 사람(상대)이 이김 → 나에게 나쁨
	if t.winner == -2:
		return 0
	if depth <= 0:
		return _evaluate(t, t.turn)
	var best := -WIN * 10
	for m in _ordered(t, t.legal_moves()):
		t.push(m)
		var v := -_negamax(t, depth - 1, -beta, -alpha, ply + 1)
		t.pop()
		best = maxi(best, v)
		alpha = maxi(alpha, v)
		if alpha >= beta:
			break
	return best


# 판 모양 점수: need칸짜리 창마다 한 사람 것만 있으면 개수에 따라 점수, 가운데 줄 보너스
func _evaluate(t: LineRules, p: int) -> int:
	var score := 0
	var center := t.cols / 2
	for y in range(t.rows):
		var c := t.cells[y * t.cols + center]
		if c == p:
			score += 3
		elif c == 1 - p:
			score -= 3
	var mine_pts: Array = MINE_PTS if t.need == 4 else [0, 1, 2, 3]
	var their_pts: Array = THEIR_PTS if t.need == 4 else [0, 1, 2, 3]
	var cells := t.cells
	for w in _windows(t):
		var mine := 0
		var theirs := 0
		for i in w:
			var v := cells[i]
			if v == p:
				mine += 1
			elif v != -1:
				theirs += 1
		if theirs == 0:
			score += mine_pts[mine]
		elif mine == 0:
			score -= their_pts[theirs]
	return score


const MINE_PTS := [0, 1, 4, 20, 0]
const THEIR_PTS := [0, 1, 5, 25, 0]
var _win_cache := {}   # 놀이 종류 → need칸짜리 창(칸 번호 묶음) 목록. 한 번만 만든다


func _windows(t: LineRules) -> Array:
	if _win_cache.has(t.variant):
		return _win_cache[t.variant]
	var list := []
	for y in range(t.rows):
		for x in range(t.cols):
			for d in LineRules.DIRS:
				var ex: int = x + d.x * (t.need - 1)
				var ey: int = y + d.y * (t.need - 1)
				if ex < 0 or ex >= t.cols or ey < 0 or ey >= t.rows:
					continue
				var w := PackedInt32Array()
				for k in range(t.need):
					w.append((y + d.y * k) * t.cols + x + d.x * k)
				list.append(w)
	_win_cache[t.variant] = list
	return list
