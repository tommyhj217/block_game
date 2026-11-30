# 💣 폭탄 미로: 규칙만 (화면 없음). 혼자 하기·방장 폰에서만 계산한다.
# 칸으로 된 미로. 기둥(못 부숨)과 상자(폭발로 부서짐, 아이템이 나올 수 있음)가 있다.
# 방향을 누르고 있으면 한 칸씩 움직이고, 💣를 누르면 발밑에 폭탄. 폭탄은 잠시 뒤 +자로 터진다.
# 불길에 닿으면 탈락. 마지막까지 남은 사람이 승리. 시간이 다 되면 남은 사람 중 많이 잡은 사람.
class_name BombRules
extends RefCounted

const COLS := 13
const ROWS := 15
const MATCH_TIME := 120.0
const MOVE_TIME := 0.2          # 한 칸 움직이는 시간 (신발을 먹으면 줄어듦)
const MOVE_MIN := 0.11
const FUSE := 2.2               # 폭탄이 터지기까지
const FIRE_TIME := 0.5          # 불길이 남는 시간
const BOX_RATE := 0.62          # 빈 칸 중 상자 비율
const ITEM_RATE := 0.35         # 상자에서 아이템이 나올 확률
const COLORS := [Color("#ff5a6e"), Color("#3d8bff"), Color("#2fcf7f"), Color("#ffb627")]
const ANIMALS := ["🐱", "🐶", "🐸", "🐥"]
const ITEMS := {"fire": "🔥", "bomb": "💣", "shoe": "👟"}
const ITEM_KINDS := ["fire", "bomb", "shoe"]
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
# 칸 종류
const EMPTY := 0
const PILLAR := 1
const BOX := 2

var players := 2
var grid := PackedByteArray()      # 칸 종류
var items := {}                    # 칸(Vector2i) → 아이템 종류 (바닥에 놓인 것)
var pl: Array = []                 # 자리마다 {cell, alive, want(Vector2i), cool, bombs, range, speed, kills, moved_at}
var bombs: Array = []              # {cell, owner, timer, range}
var fires := {}                    # 칸 → 남은 시간
var time := 0.0
var finished := false
var winner := -1                   # -2 = 무승부
var gone: Array = []
var events: Array = []
var rng := RandomNumberGenerator.new()


func setup(n: int, seed_value: int) -> void:
	players = clampi(n, 2, 4)
	rng.seed = seed_value
	grid = PackedByteArray()
	grid.resize(COLS * ROWS)
	var starts := [Vector2i(0, ROWS - 1), Vector2i(COLS - 1, 0), Vector2i(COLS - 1, ROWS - 1), Vector2i(0, 0)]
	for y in range(ROWS):
		for x in range(COLS):
			var c := Vector2i(x, y)
			var kind := EMPTY
			if x % 2 == 1 and y % 2 == 1:
				kind = PILLAR
			elif rng.randf() < BOX_RATE:
				kind = BOX
			# 시작 자리 둘레는 비워 둠 (처음에 숨을 곳)
			for s in starts:
				if absi(c.x - s.x) + absi(c.y - s.y) <= 2:
					kind = EMPTY if kind != PILLAR else PILLAR
			grid[_i(c)] = kind
	items = {}
	pl = []
	for p in range(players):
		pl.append({"cell": starts[p], "alive": true, "want": Vector2i.ZERO, "cool": 0.0, "bombs": 1, "range": 2,
				"speed": MOVE_TIME, "kills": 0, "moved_at": -1.0, "from": starts[p]})
	bombs = []
	fires = {}
	time = 0.0
	finished = false
	winner = -1
	gone = []
	events = []


func _i(c: Vector2i) -> int:
	return c.y * COLS + c.x


static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS


func cell_kind(c: Vector2i) -> int:
	return grid[_i(c)] if inside(c) else PILLAR


func bomb_at(c: Vector2i) -> int:
	for k in range(bombs.size()):
		if bombs[k]["cell"] == c:
			return k
	return -1


func can_walk(c: Vector2i) -> bool:
	return inside(c) and grid[_i(c)] == EMPTY and bomb_at(c) == -1


func time_left() -> float:
	return maxf(0.0, MATCH_TIME - time)


func alive_list() -> Array:
	var out := []
	for p in range(players):
		if pl[p]["alive"] and not gone.has(p):
			out.append(p)
	return out


# ─── 조작 ───

func set_want(p: int, d: Vector2i) -> void:
	if p >= 0 and p < players:
		pl[p]["want"] = d


func place_bomb(p: int) -> bool:
	var me: Dictionary = pl[p]
	if finished or not me["alive"]:
		return false
	var mine := 0
	for b in bombs:
		if b["owner"] == p:
			mine += 1
	if mine >= int(me["bombs"]) or bomb_at(me["cell"]) != -1:
		return false
	bombs.append({"cell": me["cell"], "owner": p, "timer": FUSE, "range": me["range"]})
	events.append({"t": "bomb", "p": p, "cell": me["cell"]})
	return true


# ─── 한 걸음 ───

func update(delta: float) -> void:
	if finished:
		return
	time += delta
	# 움직이기
	for p in range(players):
		var me: Dictionary = pl[p]
		if not me["alive"] or gone.has(p):
			continue
		me["cool"] = maxf(0.0, float(me["cool"]) - delta)
		var d: Vector2i = me["want"]
		if d != Vector2i.ZERO and me["cool"] <= 0.0:
			var next: Vector2i = me["cell"] + d
			if can_walk(next):
				me["from"] = me["cell"]
				me["cell"] = next
				me["cool"] = me["speed"]
				me["moved_at"] = time
				_pick(p)
	# 폭탄 심지
	for b in bombs.duplicate():
		b["timer"] = float(b["timer"]) - delta
	var guard := 0
	while guard < 50:
		guard += 1
		var due := -1
		for k in range(bombs.size()):
			if float(bombs[k]["timer"]) <= 0.0:
				due = k
				break
		if due == -1:
			break
		_explode(due)
	# 불길
	for c in fires.keys():
		fires[c] = float(fires[c]) - delta
		if float(fires[c]) <= 0.0:
			fires.erase(c)
	# 불길에 닿으면 탈락
	for p in range(players):
		var me: Dictionary = pl[p]
		if me["alive"] and fires.has(me["cell"]):
			me["alive"] = false
			var killer: int = _fire_owner.get(me["cell"], -1)
			if killer >= 0 and killer != p:
				pl[killer]["kills"] = int(pl[killer]["kills"]) + 1
			events.append({"t": "dead", "p": p, "cell": me["cell"], "by": killer})
	_check_end()


var _fire_owner := {}               # 칸 → 그 불길을 만든 폭탄 주인 (누가 잡았는지)


func _explode(k: int) -> void:
	var b: Dictionary = bombs[k]
	bombs.remove_at(k)
	var c0: Vector2i = b["cell"]
	var owner: int = b["owner"]
	var cells := [c0]
	for d in DIRS:
		for step in range(1, int(b["range"]) + 1):
			var c: Vector2i = c0 + d * step
			if not inside(c) or grid[_i(c)] == PILLAR:
				break
			cells.append(c)
			if grid[_i(c)] == BOX:
				grid[_i(c)] = EMPTY
				events.append({"t": "box", "cell": c})
				if rng.randf() < ITEM_RATE:
					items[c] = ITEM_KINDS[rng.randi_range(0, ITEM_KINDS.size() - 1)]
					_fresh_items[c] = true
				break
			var other := bomb_at(c)
			if other != -1:
				bombs[other]["timer"] = 0.0   # 옆 폭탄도 함께 터짐
				break
	for c in cells:
		fires[c] = FIRE_TIME
		_fire_owner[c] = owner
		# 불길에 닿은 아이템은 타서 없어짐 (방금 상자에서 나온 것은 남김)
		if items.has(c) and not _fresh_items.has(c):
			items.erase(c)
	_fresh_items = {}
	events.append({"t": "boom", "cell": c0, "cells": cells, "p": owner})


var _fresh_items := {}


func _pick(p: int) -> void:
	var me: Dictionary = pl[p]
	var c: Vector2i = me["cell"]
	if not items.has(c):
		return
	var kind: String = items[c]
	items.erase(c)
	match kind:
		"fire":
			me["range"] = mini(int(me["range"]) + 1, 7)
		"bomb":
			me["bombs"] = mini(int(me["bombs"]) + 1, 6)
		"shoe":
			me["speed"] = maxf(MOVE_MIN, float(me["speed"]) - 0.03)
	events.append({"t": "item", "p": p, "kind": kind, "cell": c})


func _check_end() -> void:
	if finished:
		return
	var left := alive_list()
	if left.size() <= 1:
		_finish(left[0] if left.size() == 1 else -2)
	elif time >= MATCH_TIME:
		# 시간 끝: 남은 사람 중 가장 많이 잡은 사람
		left.sort_custom(func(a, b): return int(pl[a]["kills"]) > int(pl[b]["kills"]))
		_finish(-2 if int(pl[left[0]]["kills"]) == int(pl[left[1]]["kills"]) else left[0])


func _finish(w: int) -> void:
	finished = true
	winner = w
	events.append({"t": "end", "winner": w})


func remove_player(p: int) -> void:
	if not gone.has(p):
		gone.append(p)
		pl[p]["alive"] = false
		_check_end()


# 폭탄이 터지면 불이 닿을 칸들 (AI의 위험 지도용)
func blast_cells(cell: Vector2i, rng_len: int) -> Array:
	var out := [cell]
	for d in DIRS:
		for step in range(1, rng_len + 1):
			var c: Vector2i = cell + d * step
			if not inside(c) or grid[_i(c)] == PILLAR:
				break
			out.append(c)
			if grid[_i(c)] == BOX:
				break
	return out


# ─── 연결: 방장 → 손님 판 모습 ───

func encode() -> Array:
	var it := []
	for c in items:
		it.append([c.x, c.y, ITEM_KINDS.find(items[c])])
	var ps := []
	for p in range(players):
		var me: Dictionary = pl[p]
		ps.append([me["cell"].x, me["cell"].y, me["alive"], me["kills"], me["range"], me["bombs"], me["speed"], me["from"].x, me["from"].y, me["moved_at"]])
	var bs := []
	for b in bombs:
		bs.append([b["cell"].x, b["cell"].y, b["owner"], b["timer"]])
	var fs := []
	for c in fires:
		fs.append([c.x, c.y, fires[c]])
	return [time, grid, it, ps, bs, fs, finished, winner]


func decode(d: Array) -> void:
	time = float(d[0])
	grid = d[1]
	items = {}
	for e in d[2]:
		items[Vector2i(int(e[0]), int(e[1]))] = ITEM_KINDS[int(e[2])]
	var ps: Array = d[3]
	for p in range(mini(ps.size(), pl.size())):
		var e: Array = ps[p]
		var me: Dictionary = pl[p]
		me["cell"] = Vector2i(int(e[0]), int(e[1]))
		me["alive"] = bool(e[2])
		me["kills"] = int(e[3])
		me["range"] = int(e[4])
		me["bombs"] = int(e[5])
		me["speed"] = float(e[6])
		me["from"] = Vector2i(int(e[7]), int(e[8]))
		me["moved_at"] = float(e[9])
	bombs = []
	for e in d[4]:
		bombs.append({"cell": Vector2i(int(e[0]), int(e[1])), "owner": int(e[2]), "timer": float(e[3]), "range": 0})
	fires = {}
	for e in d[5]:
		fires[Vector2i(int(e[0]), int(e[1]))] = float(e[2])
	finished = bool(d[6])
	winner = int(d[7])
