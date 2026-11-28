# 📦 점 잇기 상자 따먹기: 혼자 하기 상대(AI).
# 쉬움: 가끔 따고 나머지는 아무 선 / 보통: 반드시 따고, 세 번째 변은 피하고, 어쩔 수 없으면 적게 내줌
# 어려움: 보통 + 내줄 상자 수를 늘 정확히 계산 + 마지막 두 칸을 일부러 넘기는 수(상대가 다음 연쇄를 열게 함)
class_name DotsAI
extends RefCounted

const LEVELS := [
	{"name": "쉬움", "take": 0.6, "safe": 0.5, "think": 0.0},
	{"name": "보통", "take": 1.0, "safe": 1.0, "think": 0.75},
	{"name": "어려움", "take": 1.0, "safe": 1.0, "think": 1.0},
]

var level: Dictionary = LEVELS[1]
var level_index := 1
var rng := RandomNumberGenerator.new()


func setup(index: int, seed_value: int) -> void:
	level_index = clampi(index, 0, LEVELS.size() - 1)
	level = LEVELS[level_index]
	rng.seed = seed_value


func choose(r: DotsRules) -> int:
	var free := r.free_edges()
	if free.is_empty():
		return -1
	var taking := []
	var safe := []
	for e in free:
		if r.completes(e):
			taking.append(e)
		elif not r.is_risky(e):
			safe.append(e)
	# 어려움: 마지막 두 칸 넘기기 (딸 상자가 하나뿐이고, 남은 곳이 모두 긴 연쇄일 때만)
	if level_index == 2 and taking.size() == 1 and safe.is_empty():
		var dd := _double_deal(r)
		if dd != -1:
			return dd
	if not taking.is_empty() and rng.randf() < float(level["take"]):
		return taking[rng.randi_range(0, taking.size() - 1)]
	if not safe.is_empty() and rng.randf() < float(level["safe"]):
		return safe[rng.randi_range(0, safe.size() - 1)]
	if not taking.is_empty():
		return taking[0]
	if rng.randf() < float(level["think"]):
		# 내줄 수밖에 없을 때: 상대가 가장 적게 따가는 선
		var best := []
		var best_n := 9999
		for e in free:
			var n := _given(r, e)
			if n < best_n:
				best_n = n
				best = [e]
			elif n == best_n:
				best.append(e)
		return best[rng.randi_range(0, best.size() - 1)]
	return free[rng.randi_range(0, free.size() - 1)]


# 이 선을 그었을 때 다음 사람이 욕심껏 따 가는 상자 수
func _given(r: DotsRules, e: int) -> int:
	var c := r.clone()
	var me := c.turn
	c.play(e)
	if c.turn == me:
		return 0
	var opp := c.turn
	var before: int = c.scores[opp]
	var guard := 0
	while not c.finished and c.turn == opp and guard < 200:
		var took := false
		for f in c.free_edges():
			if c.completes(f):
				c.play(f)
				took = true
				break
		if not took:
			break
		guard += 1
	return c.scores[opp] - before


# 두 칸 넘기기: 3변 상자 A와 붙은 2변 상자 B만 남은 연쇄 끝이면, A를 따는 대신 B의 바깥 변을 긋는다.
# 그러면 상대는 A·B를 한 줄로 따고 나서 다른 긴 연쇄를 열어 줘야 한다.
func _double_deal(r: DotsRules) -> int:
	var unclaimed := 0
	for b in range(r.boxes.size()):
		if r.boxes[b] == -1:
			unclaimed += 1
	for a in range(r.boxes.size()):
		if r.boxes[a] != -1 or r.sides(a) != 3:
			continue
		var ea := -1
		for e in r.box_edges(a):
			if r.edges[e] == -1:
				ea = e
		var across := r.edge_boxes(ea).filter(func(x): return x != a)
		if across.is_empty():
			continue
		var b: int = across[0]
		if r.sides(b) != 2:
			continue
		var eb := -1
		for e in r.box_edges(b):
			if r.edges[e] == -1 and e != ea:
				eb = e
		if eb == -1:
			continue
		var beyond := r.edge_boxes(eb).filter(func(x): return x != b)
		if not beyond.is_empty() and r.sides(beyond[0]) >= 2:
			continue   # 연쇄가 더 이어짐 → 아직 끝이 아님
		if unclaimed - 2 < 3:
			continue
		# 남은 다른 곳이 모두 긴 연쇄(내주면 3개 이상)여야 넘길 값어치가 있다
		var c := r.clone()
		c.edges[eb] = c.turn
		c.edges[ea] = c.turn
		var all_long := true
		var any := false
		for e in c.free_edges():
			any = true
			if _given(c, e) < 3:
				all_long = false
				break
		if any and all_long:
			return eb
	return -1
