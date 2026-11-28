# 🎨 땅따먹기 색칠 대전: 규칙만 (화면 없음). 혼자 하기·방장 폰에서만 계산한다.
# 판은 COLS×ROWS 칸. 각자 TICK마다 한 칸씩 움직이며 지나간 칸을 칠한다.
# 내 색 칸으로 빙 둘러싼 곳(벽에 닿지 않고, 다른 사람이 안에 없는 곳)은 한꺼번에 내 색이 된다.
class_name PaintRules
extends RefCounted

const COLS := 16
const ROWS := 20
const TICK := 0.14             # 한 칸 움직이는 시간(초)
const MATCH_TIME := 60.0
const SPEED_TIME := 3.0        # ⚡ 번개: 두 배 속도
const FREEZE_TIME := 1.5       # ❄️ 얼음: 다른 사람 멈춤
const ITEM_EVERY := 4.5        # 아이템이 나오는 간격(초)
const ITEM_MAX := 3
const BOMB_R := 2              # 💣 둘레 (2면 5×5칸)
const COLORS := [Color("#ff5a6e"), Color("#3d8bff"), Color("#2fcf7f"), Color("#ffb627")]
const ANIMALS := ["🐱", "🐶", "🐸", "🐥"]
const ITEM_KINDS := ["bomb", "speed", "freeze"]
const ITEM_ICONS := {"bomb": "💣", "speed": "⚡", "freeze": "❄️"}
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]   # 위, 오른쪽, 아래, 왼쪽

var players := 2
var grid := PackedInt32Array()   # 칸마다 주인 (-1 = 빈 칸)
var pos: Array = []              # 자리마다 Vector2i
var dir: Array = []              # 지금 가는 방향
var want: Array = []             # 다음에 갈 방향 (손가락으로 바꾼 것)
var speed_t: Array = []
var frozen_t: Array = []
var gone: Array = []             # 나간 사람
var items: Array = []            # {cell: Vector2i, kind}
var time := 0.0
var finished := false
var winner := -1                 # -2 = 무승부
var events: Array = []
var rng := RandomNumberGenerator.new()
var _acc := 0.0
var _item_acc := 0.0


func setup(n: int, seed_value: int) -> void:
	players = clampi(n, 2, 4)
	rng.seed = seed_value
	grid = PackedInt32Array()
	grid.resize(COLS * ROWS)
	grid.fill(-1)
	var starts := [Vector2i(2, ROWS - 3), Vector2i(COLS - 3, 2), Vector2i(COLS - 3, ROWS - 3), Vector2i(2, 2)]
	var first_dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	pos = []
	dir = []
	want = []
	speed_t = []
	frozen_t = []
	gone = []
	for p in range(players):
		pos.append(starts[p])
		dir.append(first_dirs[p])
		want.append(first_dirs[p])
		speed_t.append(0.0)
		frozen_t.append(0.0)
		# 처음 땅 3×3
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				grid[_idx(starts[p] + Vector2i(dx, dy))] = p
	items = []
	time = 0.0
	finished = false
	winner = -1
	events = []
	_acc = 0.0
	_item_acc = ITEM_EVERY - 1.5


func _idx(c: Vector2i) -> int:
	return c.y * COLS + c.x


static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS


func score(p: int) -> int:
	var n := 0
	for v in grid:
		if v == p:
			n += 1
	return n


func time_left() -> float:
	return maxf(0.0, MATCH_TIME - time)


func set_dir(p: int, d: Vector2i) -> void:
	if p >= 0 and p < players and DIRS.has(d):
		want[p] = d


func update(delta: float) -> void:
	if finished:
		return
	time += delta
	for p in range(players):
		speed_t[p] = maxf(0.0, speed_t[p] - delta)
		frozen_t[p] = maxf(0.0, frozen_t[p] - delta)
	_item_acc += delta
	if _item_acc >= ITEM_EVERY:
		_item_acc = 0.0
		_spawn_item()
	_acc += delta
	while _acc >= TICK:
		_acc -= TICK
		_tick(false)
		# ⚡ 번개: 반 박자마다 한 번 더
		_tick(true)
	if time >= MATCH_TIME:
		_finish()


func _tick(only_fast: bool) -> void:
	for p in range(players):
		if gone.has(p) or frozen_t[p] > 0.0:
			continue
		if only_fast and speed_t[p] <= 0.0:
			continue
		dir[p] = want[p]
		var next: Vector2i = pos[p] + dir[p]
		if not inside(next):
			continue   # 벽: 멈춰서 기다림
		pos[p] = next
		var i := _idx(next)
		var changed: bool = grid[i] != p
		grid[i] = p
		_take_item(p)
		if changed:
			_enclose(p)


func _take_item(p: int) -> void:
	for it in items.duplicate():
		if it["cell"] != pos[p]:
			continue
		items.erase(it)
		var kind: String = it["kind"]
		events.append({"t": "item", "p": p, "kind": kind, "cell": it["cell"]})
		match kind:
			"bomb":
				var cells := []
				for dy in range(-BOMB_R, BOMB_R + 1):
					for dx in range(-BOMB_R, BOMB_R + 1):
						var c: Vector2i = pos[p] + Vector2i(dx, dy)
						if inside(c) and grid[_idx(c)] != p:
							grid[_idx(c)] = p
							cells.append(c)
				events.append({"t": "fill", "p": p, "n": cells.size(), "cells": cells, "from": pos[p]})
				_enclose(p)
			"speed":
				speed_t[p] = SPEED_TIME
			"freeze":
				for q in range(players):
					if q != p:
						frozen_t[q] = FREEZE_TIME


# 둘러싸기: 내 색이 아닌 칸들을 이어진 덩어리로 나눠서, 벽에 닿지 않고
# 다른 사람이 안에 없는 덩어리(= 내 색으로 빙 둘러싼 곳)는 모두 내 색으로 칠한다.
func _enclose(p: int) -> void:
	var comp := PackedInt32Array()
	comp.resize(COLS * ROWS)
	comp.fill(-1)
	var groups := []      # [칸 목록, 다른 사람이 있나]
	var heads := {}
	for q in range(players):
		if q != p and not gone.has(q):
			heads[_idx(pos[q])] = true
	for start in range(COLS * ROWS):
		if grid[start] == p or comp[start] != -1:
			continue
		var cells := [start]
		comp[start] = groups.size()
		var has_head := heads.has(start)
		var k := 0
		while k < cells.size():
			var i: int = cells[k]
			k += 1
			var c := Vector2i(i % COLS, i / COLS)
			for d in DIRS:
				var nc: Vector2i = c + d
				if not inside(nc):
					has_head = true   # 벽에 닿은 덩어리는 둘러싼 것이 아님 (벽은 담이 아니다)
					continue
				var ni := _idx(nc)
				if grid[ni] == p or comp[ni] != -1:
					continue
				comp[ni] = groups.size()
				cells.append(ni)
				if heads.has(ni):
					has_head = true
		groups.append([cells, has_head])
	var filled := []
	for g in range(groups.size()):
		if groups[g][1]:
			continue
		for i in groups[g][0]:
			grid[i] = p
			filled.append(Vector2i(i % COLS, i / COLS))
	if not filled.is_empty():
		events.append({"t": "fill", "p": p, "n": filled.size(), "cells": filled, "from": pos[p]})


func _spawn_item() -> void:
	if items.size() >= ITEM_MAX:
		return
	for attempt in range(20):
		var c := Vector2i(rng.randi_range(1, COLS - 2), rng.randi_range(1, ROWS - 2))
		var busy := false
		for q in range(players):
			if pos[q] == c:
				busy = true
		for it in items:
			if it["cell"] == c:
				busy = true
		if not busy:
			var kind: String = ITEM_KINDS[rng.randi_range(0, ITEM_KINDS.size() - 1)]
			items.append({"cell": c, "kind": kind})
			events.append({"t": "spawn", "cell": c, "kind": kind})
			return


func _finish() -> void:
	finished = true
	var best := -1
	var tie := false
	for p in range(players):
		if gone.has(p):
			continue
		if best == -1 or score(p) > score(best):
			best = p
			tie = false
		elif score(p) == score(best):
			tie = true
	winner = -2 if tie else best
	events.append({"t": "end", "winner": winner})


func remove_player(p: int) -> void:
	if not gone.has(p):
		gone.append(p)


# ─── 연결: 방장 → 손님 판 모습 ───

func encode() -> Array:
	var g := PackedByteArray()
	g.resize(grid.size())
	for i in range(grid.size()):
		g[i] = grid[i] + 1
	var pl := PackedFloat32Array()
	for p in range(players):
		pl.append_array(PackedFloat32Array([pos[p].x, pos[p].y, dir[p].x, dir[p].y, speed_t[p], frozen_t[p], 1.0 if gone.has(p) else 0.0]))
	var it := []
	for x in items:
		it.append([x["cell"].x, x["cell"].y, ITEM_KINDS.find(x["kind"])])
	return [time, g, pl, it, finished, winner]


func decode(d: Array) -> void:
	time = float(d[0])
	var g: PackedByteArray = d[1]
	for i in range(mini(g.size(), grid.size())):
		grid[i] = int(g[i]) - 1
	var pl: PackedFloat32Array = d[2]
	for p in range(players):
		var k := p * 7
		if k + 6 >= pl.size():
			break
		pos[p] = Vector2i(int(pl[k]), int(pl[k + 1]))
		dir[p] = Vector2i(int(pl[k + 2]), int(pl[k + 3]))
		speed_t[p] = pl[k + 4]
		frozen_t[p] = pl[k + 5]
		if pl[k + 6] > 0.5 and not gone.has(p):
			gone.append(p)
	items = []
	for x in d[3]:
		items.append({"cell": Vector2i(int(x[0]), int(x[1])), "kind": ITEM_KINDS[int(x[2])]})
	finished = bool(d[4])
	winner = int(d[5])
