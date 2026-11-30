# 💣 폭탄 미로: 혼자 하기 상대(AI).
# ① 위험한 칸(곧 터질 폭탄의 불길 자리)에 있으면 가장 가까운 안전한 칸으로 도망
# ② 옆에 상자가 있거나 상대가 불길 줄 위에 있고, 폭탄을 놓아도 도망갈 곳이 있으면 폭탄
# ③ 아니면 아이템 → 상자 옆 → 상대 쪽으로, 위험한 칸은 피해서 간다
class_name BombAI
extends RefCounted

# think: 생각 간격(초), slip: 엉뚱하게 움직일 확률, bomb_eager: 상자 옆에서 폭탄 놓을 확률, hunt: 상대를 노리는 정도
const LEVELS := [
	{"name": "쉬움", "think": 0.35, "slip": 0.25, "bomb_eager": 0.5, "hunt": 0.3},
	{"name": "보통", "think": 0.2, "slip": 0.08, "bomb_eager": 0.8, "hunt": 0.6},
	{"name": "어려움", "think": 0.1, "slip": 0.0, "bomb_eager": 1.0, "hunt": 1.0},
]

var level: Dictionary = LEVELS[1]
var rng := RandomNumberGenerator.new()
var _wait := 0.0
var _last_cell := Vector2i(-1, -1)


func setup(index: int, seed_value: int) -> void:
	level = LEVELS[clampi(index, 0, LEVELS.size() - 1)]
	rng.seed = seed_value


func think(r: BombRules, p: int, delta: float) -> void:
	var me: Dictionary = r.pl[p]
	if not me["alive"] or r.finished:
		return
	var here: Vector2i = me["cell"]
	# 한 칸 움직였으면 방향을 떼고 바로 다시 생각 (방향을 계속 누르고 있으면 위험한 칸으로 미끄러져 들어감)
	if here != _last_cell:
		_last_cell = here
		r.set_want(p, Vector2i.ZERO)
		_wait = minf(_wait, float(level["think"]) * 0.5)
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = float(level["think"])
	var danger := _danger(r, [])
	# ① 도망
	if danger.has(here):
		r.set_want(p, _step_to_safe(r, here, danger))
		return
	if rng.randf() < float(level["slip"]):
		# 엉뚱하게 움직이기 (그래도 위험한 칸으로는 안 감)
		var d: Vector2i = BombRules.DIRS[rng.randi_range(0, 3)]
		r.set_want(p, d if not danger.has(here + d) else Vector2i.ZERO)
		return
	# ② 폭탄 놓기
	if _worth_bomb(r, p) and _has_escape(r, p):
		if r.place_bomb(p):
			var d2 := _danger(r, [])
			r.set_want(p, _step_to_safe(r, here, d2))
			return
	# ③ 목표로 이동 (위험한 칸은 안 밟음)
	r.set_want(p, _step_to_goal(r, p, danger))


# 곧 불이 닿을 칸들 (+ 지금 불길)
func _danger(r: BombRules, extra: Array) -> Dictionary:
	var out := {}
	for b in r.bombs:
		var rng_len: int = r.pl[b["owner"]]["range"] if b["owner"] < r.pl.size() else 2
		for c in r.blast_cells(b["cell"], rng_len):
			out[c] = true
	for e in extra:
		for c in r.blast_cells(e[0], e[1]):
			out[c] = true
	for c in r.fires:
		out[c] = true
	return out


# 곧(0.7초 안에) 불이 붙을 칸 + 지금 불길: 도망칠 때도 지나가면 안 되는 칸
func _imminent(r: BombRules) -> Dictionary:
	var out := {}
	for b in r.bombs:
		if float(b["timer"]) < 0.7:
			for c in r.blast_cells(b["cell"], int(r.pl[b["owner"]]["range"])):
				out[c] = true
	for c in r.fires:
		out[c] = true
	return out


# 너비 우선 길 찾기: 시작 칸에서 조건을 만족하는 가장 가까운 칸으로 가는 첫걸음
func _bfs_first_step(r: BombRules, start: Vector2i, goal: Callable, avoid: Dictionary, max_d := 30) -> Vector2i:
	var blocked := _imminent(r)
	var first := {start: Vector2i.ZERO}
	var dist := {start: 0}
	var queue := [start]
	var k := 0
	while k < queue.size():
		var c: Vector2i = queue[k]
		k += 1
		if c != start and goal.call(c):
			return first[c]
		if int(dist[c]) >= max_d:
			continue
		for d in BombRules.DIRS:
			var n: Vector2i = c + d
			if dist.has(n) or not r.can_walk(n) or blocked.has(n) or avoid.has(n):
				continue   # 위험한 칸은 목표라도 밟지 않음
			dist[n] = int(dist[c]) + 1
			first[n] = d if c == start else first[c]
			queue.append(n)
	return Vector2i.ZERO


func _step_to_safe(r: BombRules, here: Vector2i, danger: Dictionary) -> Vector2i:
	var step := _bfs_first_step(r, here, func(c): return not danger.has(c), {})
	return step


func _worth_bomb(r: BombRules, p: int) -> bool:
	var me: Dictionary = r.pl[p]
	var here: Vector2i = me["cell"]
	var cells := r.blast_cells(here, int(me["range"]))
	for q in r.alive_list():
		if q != p and cells.has(r.pl[q]["cell"]) and rng.randf() < float(level["hunt"]):
			return true
	for d in BombRules.DIRS:
		if r.cell_kind(here + d) == BombRules.BOX:
			return rng.randf() < float(level["bomb_eager"])
	return false


# 지금 자리에 폭탄을 놓았다고 치고, 안전한 칸으로 도망갈 길이 있는지
func _has_escape(r: BombRules, p: int) -> bool:
	var me: Dictionary = r.pl[p]
	var here: Vector2i = me["cell"]
	var danger := _danger(r, [[here, int(me["range"])]])
	# 근처 폭탄이 먼저 터지면 내 폭탄도 연쇄로 일찍 터진다 → 가장 이른 시간을 기준으로
	var fuse := BombRules.FUSE
	var mine_cells := r.blast_cells(here, int(me["range"]))
	for b in r.bombs:
		var their: Array = r.blast_cells(b["cell"], int(r.pl[b["owner"]]["range"]))
		if mine_cells.has(b["cell"]) or their.has(here):
			fuse = minf(fuse, float(b["timer"]))
	# 터지기 전에 실제로 갈 수 있는 칸 수 (한 칸마다 움직이는 시간 + 생각하는 시간), 여유 2칸
	var step_time := float(me["speed"]) + float(level["think"]) * 0.5
	var limit := int(fuse / step_time) - 2
	if limit < 1:
		return false
	return _bfs_first_step(r, here, func(c): return not danger.has(c), {}, limit) != Vector2i.ZERO


func _step_to_goal(r: BombRules, p: int, danger: Dictionary) -> Vector2i:
	var here: Vector2i = r.pl[p]["cell"]
	# 아이템
	var step := _bfs_first_step(r, here, func(c): return r.items.has(c), danger, 12)
	if step != Vector2i.ZERO:
		return step
	# 상자 옆 칸
	step = _bfs_first_step(r, here, func(c):
		for d in BombRules.DIRS:
			if r.cell_kind(c + d) == BombRules.BOX:
				return true
		return false, danger, 20)
	if step != Vector2i.ZERO:
		return step
	# 상대 쪽 (같은 줄에 서면 폭탄을 놓기 좋음)
	var foes := {}
	for q in r.alive_list():
		if q != p:
			foes[r.pl[q]["cell"]] = true
	step = _bfs_first_step(r, here, func(c):
		for f in foes:
			if (c.x == f.x or c.y == f.y) and absi(c.x - f.x) + absi(c.y - f.y) <= 2:
				return true
		return false, danger, 30)
	return step
