# 🎨 색칠 대전: 혼자 하기 상대(AI).
# 몇 칸 앞을 내다보고 "내 색이 아닌 칸(남의 칸은 더 좋게) + 아이템"이 많은 방향을 고른다.
# 쉬움은 가끔 엉뚱한 쪽으로, 어려움은 멀리 보고 아이템·상대 땅을 잘 노린다.
class_name PaintAI
extends RefCounted

# look: 앞을 보는 칸 수, noise: 엉뚱함, every: 몇 칸마다 생각, seek: 판 전체에서 좋은 칸을 찾아가는 확률
const LEVELS := [
	{"name": "쉬움", "look": 3, "noise": 2.5, "every": 3, "seek": 0.0},
	{"name": "보통", "look": 5, "noise": 1.0, "every": 2, "seek": 0.6},
	{"name": "어려움", "look": 7, "noise": 0.3, "every": 1, "seek": 1.0},
]

var level: Dictionary = LEVELS[1]
var rng := RandomNumberGenerator.new()
var _count := 0
var _last_pos := Vector2i(-1, -1)


func setup(index: int, seed_value: int) -> void:
	level = LEVELS[clampi(index, 0, LEVELS.size() - 1)]
	rng.seed = seed_value


# 한 칸 움직일 때마다 부른다 (같은 칸이면 아무것도 안 함)
func think(r: PaintRules, p: int) -> void:
	if r.pos[p] == _last_pos:
		# 벽에 막혀 멈춤 → 바로 다른 방향
		if r.frozen_t[p] <= 0.0:
			_choose(r, p, true)
		return
	_last_pos = r.pos[p]
	_count += 1
	if _count % int(level["every"]) != 0:
		return
	_choose(r, p, false)


func _choose(r: PaintRules, p: int, stuck: bool) -> void:
	if rng.randf() < float(level["seek"]):
		var step := _seek(r, p)
		if step != Vector2i.ZERO:
			r.set_dir(p, step)
			return
	var best := Vector2i.ZERO
	var best_score := -INF
	var cur: Vector2i = r.dir[p]
	for d in PaintRules.DIRS:
		var first: Vector2i = r.pos[p] + d
		if not PaintRules.inside(first):
			continue
		var s := 0.0
		for k in range(1, int(level["look"]) + 1):
			var c: Vector2i = r.pos[p] + d * k
			if not PaintRules.inside(c):
				s -= 1.0
				break
			var owner: int = r.grid[c.y * PaintRules.COLS + c.x]
			var w := 1.0 / k
			if owner == -1:
				s += 1.0 * w
			elif owner != p:
				s += 1.4 * w
			for it in r.items:
				if it["cell"] == c:
					s += 4.0 * w
		if d == cur and not stuck:
			s += 0.3     # 같은 방향을 조금 좋아함 (덜 흔들리게)
		if d == -cur:
			s -= 0.5     # 되돌아가기는 조금 싫어함
		s += rng.randf_range(0.0, float(level["noise"]))
		if s > best_score:
			best_score = s
			best = d
	if best != Vector2i.ZERO:
		r.set_dir(p, best)


# 판 전체를 길 찾기(너비 우선)로 훑어서 "값어치 − 거리"가 가장 좋은 칸을 고르고, 그쪽 첫걸음 방향을 돌려준다.
# 값어치: 아이템 6, 상대 칸 1.6, 빈 칸 1 (내 칸은 0)
func _seek(r: PaintRules, p: int) -> Vector2i:
	var cols := PaintRules.COLS
	var total := cols * PaintRules.ROWS
	# 칸 번호(y*COLS+x)로 된 정수 배열만 써서 빠르게 (폰에서도 1ms 안쪽)
	var dist := PackedInt32Array()
	dist.resize(total)
	dist.fill(-1)
	var first := PackedInt32Array()   # 그 칸으로 가는 첫걸음 방향 번호 (DIRS 안의 순서)
	first.resize(total)
	var item_at := PackedByteArray()
	item_at.resize(total)
	for it in r.items:
		item_at[it["cell"].y * cols + it["cell"].x] = 1
	var start: int = r.pos[p].y * cols + r.pos[p].x
	dist[start] = 0
	var queue := PackedInt32Array([start])
	var best_dir := -1
	var best_score := 0.0
	var k := 0
	while k < queue.size():
		var i: int = queue[k]
		k += 1
		var dc: int = dist[i]
		if dc > 12:
			break
		if i != start:
			var owner: int = r.grid[i]
			var value := 0.0
			if item_at[i] == 1:
				value = 6.0
			elif owner == -1:
				value = 1.0
			elif owner != p:
				value = 1.6
			if value > 0.0 and value - dc * 0.3 > best_score:
				best_score = value - dc * 0.3
				best_dir = first[i]
		var x := i % cols
		var y := i / cols
		for di in range(4):
			var d: Vector2i = PaintRules.DIRS[di]
			var nx := x + d.x
			var ny := y + d.y
			if nx < 0 or ny < 0 or nx >= cols or ny >= PaintRules.ROWS:
				continue
			var ni := ny * cols + nx
			if dist[ni] != -1:
				continue
			dist[ni] = dc + 1
			first[ni] = di if i == start else first[i]
			queue.append(ni)
	return PaintRules.DIRS[best_dir] if best_dir != -1 else Vector2i.ZERO
