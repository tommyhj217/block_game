# 🛡️ 전술 대전: 규칙만 (화면 없음). 운이 하나도 없다 — 피해는 숫자 그대로.
# 판 7×9칸. 편 0은 아래(7~8줄), 편 1은 위(0~1줄)에서 시작. 가운데 (3, 4)가 🏳 깃발.
# 차례마다 서로 다른 병사 2명이 "이동 → 공격"(둘 다 선택)을 한다.
# 승리: 상대 대장을 쓰러뜨림 / 깃발을 내 차례 끝에 4번 연속 차지(깃발 옆에 적이 붙어 있으면 다툼 중이라 안 셈)
#       / 40차례 뒤 남은 체력 합이 많음.
class_name TacticsRules
extends RefCounted

const COLS := 7
const ROWS := 9
const FLAG := Vector2i(3, 4)
const FLAG_WIN := 4             # 깃발을 내 차례 끝에 이만큼 연속 차지하면 승리
const MAX_TURNS := 40
const BUDGET := 10
const MAX_UNITS := 5            # 대장 말고 데려갈 수 있는 병사 수
const PLAIN := 0
const FOREST := 1
const ROCK := 2
const COLORS := [Color("#3d8bff"), Color("#ff5a6e")]
# 병사: 점수, 체력, 이동, 공격, 사거리(최소~최대), 특기
const UNITS := {
	"king": {"icon": "👑", "name": "대장", "cost": 0, "hp": 6, "move": 1, "atk": 1, "rmin": 1, "rmax": 1, "skill": "쓰러지면 패배"},
	"sword": {"icon": "🗡", "name": "검사", "cost": 2, "hp": 5, "move": 2, "atk": 2, "rmin": 1, "rmax": 1, "skill": "튼튼한 기본 병사"},
	"shield": {"icon": "🛡", "name": "방패병", "cost": 2, "hp": 7, "move": 1, "atk": 1, "rmin": 1, "rmax": 1, "skill": "지키기: 옆에 붙은 아군이 받는 피해 −1"},
	"archer": {"icon": "🏹", "name": "궁수", "cost": 2, "hp": 3, "move": 2, "atk": 2, "rmin": 2, "rmax": 3, "skill": "2~3칸 떨어진 적을 쏨 (반격 없음, 붙은 적은 못 쏨)"},
	"horse": {"icon": "🐎", "name": "기병", "cost": 3, "hp": 4, "move": 4, "atk": 2, "rmin": 1, "rmax": 1, "skill": "돌격: 3칸 넘게 달려와 치면 +1"},
	"mage": {"icon": "🔮", "name": "마법사", "cost": 3, "hp": 3, "move": 1, "atk": 1, "rmin": 1, "rmax": 2, "skill": "번개: 맞은 적과 그 옆에 붙은 적 모두 피해"},
}
const KINDS := ["sword", "shield", "archer", "horse", "mage"]
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
# 바로 고르는 부대 (모두 10점)
const PRESETS := {
	"균형": ["sword", "shield", "archer", "horse"],
	"돌격": ["horse", "horse", "sword", "sword"],
	"원거리": ["archer", "archer", "mage", "shield"],
}

var terrain := PackedByteArray()
var units: Array = []           # {id, side, kind, cell, hp, acted, moved}
var turn := 0
var actions_left := 2
var turn_no := 0
var flag_count := [0, 0]
var winner := -1                # -2 = 무승부
var end_reason := ""
var events: Array = []


# ═══════════════ 준비 ═══════════════

static func army_cost(kinds: Array) -> int:
	var c := 0
	for k in kinds:
		c += int(UNITS[k]["cost"])
	return c


static func zone(side: int) -> Array:
	var rows := [7, 8] if side == 0 else [0, 1]
	var out := []
	for y in rows:
		for x in range(COLS):
			out.append(Vector2i(x, y))
	return out


# 기본 배치: 대장은 맨 뒤 가운데, 근접은 앞줄, 원거리는 뒷줄
static func default_layout(side: int, kinds: Array) -> Array:
	var front := 7 if side == 0 else 1
	var back := 8 if side == 0 else 0
	var out := [["king", Vector2i(3, back)]]
	var front_x := [3, 2, 4, 1, 5, 0, 6]
	var back_x := [2, 4, 1, 5, 0, 6]
	var fi := 0
	var bi := 0
	for k in kinds:
		if k in ["archer", "mage"] and bi < back_x.size():
			out.append([k, Vector2i(back_x[bi], back)])
			bi += 1
		else:
			out.append([k, Vector2i(front_x[fi], front)])
			fi += 1
	return out


# 부대 확인: 대장 1명, 점수·인원 안, 내 쪽 칸에 겹치지 않게. 틀리면 기본 부대
static func valid_army(side: int, army: Array) -> bool:
	var kings := 0
	var kinds := []
	var seen := {}
	var z := zone(side)
	for e in army:
		if not (e is Array) or e.size() < 2 or not UNITS.has(e[0]):
			return false
		var c: Vector2i = e[1] if e[1] is Vector2i else Vector2i(int(e[1].x), int(e[1].y))
		if not z.has(c) or seen.has(c):
			return false
		seen[c] = true
		if e[0] == "king":
			kings += 1
		else:
			kinds.append(e[0])
	return kings == 1 and kinds.size() <= MAX_UNITS and army_cost(kinds) <= BUDGET


func setup(seed_value: int, armies: Array, first: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	terrain = PackedByteArray()
	terrain.resize(COLS * ROWS)
	# 지형: 가운데 쪽(2~6줄)에 숲·바위를 점대칭으로
	var placed := 0
	var guard := 0
	while placed < 5 and guard < 200:
		guard += 1
		var c := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(2, 4))
		var m := Vector2i(COLS - 1 - c.x, ROWS - 1 - c.y)
		if c == FLAG or terrain[_i(c)] != PLAIN or terrain[_i(m)] != PLAIN:
			continue
		var kind := ROCK if placed < 2 else FOREST
		terrain[_i(c)] = kind
		terrain[_i(m)] = kind
		placed += 1
	units = []
	for side in range(2):
		var army: Array = armies[side] if side < armies.size() and valid_army(side, armies[side]) else default_layout(side, PRESETS["균형"])
		for e in army:
			var c: Vector2i = e[1] if e[1] is Vector2i else Vector2i(int(e[1].x), int(e[1].y))
			units.append({"id": units.size(), "side": side, "kind": e[0], "cell": c, "hp": int(UNITS[e[0]]["hp"]), "acted": false, "moved": 0})
	turn = first
	actions_left = 2
	turn_no = 0
	flag_count = [0, 0]
	winner = -1
	end_reason = ""
	events = [{"t": "turn", "side": turn}]


func _i(c: Vector2i) -> int:
	return c.y * COLS + c.x


static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS


func terrain_at(c: Vector2i) -> int:
	return terrain[_i(c)] if inside(c) else ROCK


func unit(uid: int) -> Dictionary:
	return units[uid] if uid >= 0 and uid < units.size() else {}


func unit_at(c: Vector2i) -> int:
	for u in units:
		if u["hp"] > 0 and u["cell"] == c:
			return u["id"]
	return -1


func info(uid: int) -> Dictionary:
	return UNITS[units[uid]["kind"]]


func alive(uid: int) -> bool:
	return uid >= 0 and uid < units.size() and int(units[uid]["hp"]) > 0


# ═══════════════ 이동·공격 범위 ═══════════════

# 갈 수 있는 칸 → 걸음 수 (지금 칸 포함, 바위와 다른 병사는 못 지나감)
func reach(uid: int) -> Dictionary:
	var u: Dictionary = units[uid]
	var mv: int = UNITS[u["kind"]]["move"]
	var dist := {u["cell"]: 0}
	var queue := [u["cell"]]
	var k := 0
	while k < queue.size():
		var c: Vector2i = queue[k]
		k += 1
		if int(dist[c]) >= mv:
			continue
		for d in DIRS:
			var n: Vector2i = c + d
			if dist.has(n) or not inside(n) or terrain_at(n) == ROCK or unit_at(n) != -1:
				continue
			dist[n] = int(dist[c]) + 1
			queue.append(n)
	return dist


# 이 칸에 서 있다면 칠 수 있는 적들
func targets_from(uid: int, from: Vector2i) -> Array:
	var u: Dictionary = units[uid]
	var inf: Dictionary = UNITS[u["kind"]]
	var out := []
	for t in units:
		if t["hp"] <= 0 or t["side"] == u["side"]:
			continue
		var d: int = absi(t["cell"].x - from.x) + absi(t["cell"].y - from.y)
		if d >= int(inf["rmin"]) and d <= int(inf["rmax"]):
			out.append(t["id"])
	return out


func can_act(side: int, uid: int) -> bool:
	return winner == -1 and side == turn and actions_left > 0 and alive(uid) \
			and units[uid]["side"] == side and not units[uid]["acted"]


# ═══════════════ 피해 계산 (미리 보기에도 씀) ═══════════════

# 공격자 uid가 from 칸에서(그 차례에 moved칸 달려와서) 대상에게 주는 피해들 [[대상, 피해], ...]
func preview(uid: int, from: Vector2i, moved: int, target: int) -> Array:
	var u: Dictionary = units[uid]
	var inf: Dictionary = UNITS[u["kind"]]
	var atk: int = inf["atk"]
	if u["kind"] == "horse" and moved >= 3:
		atk += 1   # 돌격
	var hits := [target]
	if u["kind"] == "mage":
		var tc: Vector2i = units[target]["cell"]
		for d in DIRS:
			var other := unit_at(tc + d)
			if other != -1 and units[other]["side"] != u["side"] and other != target:
				hits.append(other)
	var out := []
	for h in hits:
		out.append([h, _reduced(h, atk)])
	return out


# 받는 피해 줄이기: 숲 −1, 옆에 아군 방패병 −1 (최소 1)
func _reduced(h: int, dmg: int) -> int:
	var t: Dictionary = units[h]
	if terrain_at(t["cell"]) == FOREST:
		dmg -= 1
	for d in DIRS:
		var a := unit_at(t["cell"] + d)
		if a != -1 and units[a]["side"] == t["side"] and units[a]["kind"] == "shield":
			dmg -= 1
			break
	return maxi(1, dmg)


# 근접 공격을 받고 살아남으면 1 돌려줌 (대상도 근접으로 칠 수 있을 때)
func counters(uid: int, target: int) -> bool:
	var a: Dictionary = UNITS[units[uid]["kind"]]
	var t: Dictionary = UNITS[units[target]["kind"]]
	return int(a["rmax"]) == 1 and int(t["rmin"]) <= 1


# ═══════════════ 행동 ═══════════════

# 병사 하나의 행동: to로 이동(지금 칸이면 이동 안 함) 후 target 공격(-1이면 공격 안 함)
func act(side: int, uid: int, to: Vector2i, target: int) -> bool:
	if not can_act(side, uid):
		return false
	var u: Dictionary = units[uid]
	var r := reach(uid)
	if not r.has(to):
		return false
	if target != -1 and not targets_from(uid, to).has(target):
		return false
	var from: Vector2i = u["cell"]
	u["cell"] = to
	u["moved"] = int(r[to])
	if to != from:
		events.append({"t": "move", "uid": uid, "from": from, "to": to})
	if target != -1:
		var hits := preview(uid, to, int(u["moved"]), target)
		var dealt := []
		for h in hits:
			units[h[0]]["hp"] = maxi(0, int(units[h[0]]["hp"]) - int(h[1]))
			dealt.append(h)
		var counter := 0
		if alive(target) and counters(uid, target):
			counter = 1
			u["hp"] = maxi(0, int(u["hp"]) - 1)
		events.append({"t": "attack", "uid": uid, "target": target, "hits": dealt, "counter": counter})
		for h in hits:
			_check_dead(h[0])
		if counter > 0:
			_check_dead(uid)
	u["acted"] = true
	actions_left -= 1
	return true


func _check_dead(uid: int) -> void:
	if int(units[uid]["hp"]) > 0 or units[uid].get("dead_told", false):
		return
	units[uid]["dead_told"] = true
	events.append({"t": "dead", "uid": uid})
	if units[uid]["kind"] == "king" and winner == -1:
		_end(1 - int(units[uid]["side"]), "king")


# 차례 끝: 깃발 세기 → 다음 사람
func end_turn(side: int) -> bool:
	if winner != -1 or side != turn:
		return false
	var holder := unit_at(FLAG)
	if holder != -1 and units[holder]["side"] == side and flag_contested(side):
		# 깃발 옆에 적이 붙어 있으면 다툼 중: 세지 않음 (지금까지 센 것은 유지)
		events.append({"t": "flag_contested", "side": side})
	elif holder != -1 and units[holder]["side"] == side:
		flag_count[side] = int(flag_count[side]) + 1
		events.append({"t": "flag", "side": side, "count": flag_count[side]})
		if int(flag_count[side]) >= FLAG_WIN:
			_end(side, "flag")
			return true
	else:
		flag_count[side] = 0
	turn_no += 1
	if turn_no >= MAX_TURNS:
		var a := hp_sum(0)
		var b := hp_sum(1)
		_end(-2 if a == b else (0 if a > b else 1), "time")
		return true
	turn = 1 - turn
	actions_left = 2
	for u in units:
		u["acted"] = false
		u["moved"] = 0
	events.append({"t": "turn", "side": turn})
	return true


# 깃발 바로 옆(상하좌우)에 side의 적이 있으면 다툼 중
func flag_contested(side: int) -> bool:
	for d in DIRS:
		var a := unit_at(FLAG + d)
		if a != -1 and units[a]["side"] != side:
			return true
	return false


func hp_sum(side: int) -> int:
	var s := 0
	for u in units:
		if u["side"] == side:
			s += int(u["hp"])
	return s


func _end(w: int, why: String) -> void:
	winner = w
	end_reason = why
	events.append({"t": "end", "winner": w, "reason": why})


func king_of(side: int) -> int:
	for u in units:
		if u["side"] == side and u["kind"] == "king":
			return u["id"]
	return -1


# AI가 미리 해 보려고 복사본
func clone() -> TacticsRules:
	var c := TacticsRules.new()
	c.terrain = terrain
	for u in units:
		c.units.append(u.duplicate())
	c.turn = turn
	c.actions_left = actions_left
	c.turn_no = turn_no
	c.flag_count = flag_count.duplicate()
	c.winner = winner
	return c


func snapshot_hash() -> int:
	var parts := []
	for u in units:
		parts.append([u["cell"], u["hp"]])
	return str([parts, turn, actions_left, flag_count, winner]).hash()
