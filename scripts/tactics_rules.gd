# 🛡️ 전술 대전: 규칙만 (화면 없음). 운이 하나도 없다 — 피해는 숫자 그대로.
# 판 7×9칸. 편 0은 아래(7~8줄), 편 1은 위(0~1줄)에서 시작. 가운데 (3, 4)가 🏳 깃발.
# 차례마다 서로 다른 병사 2명이 "이동 → 행동(공격·치료)"(둘 다 선택)을 한다.
# 승리: 상대 대장을 쓰러뜨림 / 깃발을 내 차례 끝에 4번 연속 차지(깃발 옆에 적이 붙어 있으면 다툼 중이라 안 셈)
#       / 40차례 뒤 남은 체력 합이 많음.
#
# 전략 규칙 (모두 숫자 그대로)
#   협공 +1   : 치는 적 바로 옆에 내 다른 병사가 붙어 있으면
#   언덕 +1   : 언덕 위에서 치면 (궁수·마법사는 사거리도 +1)
#   돌격 +1   : 기병이 3칸 넘게 달려와 치면 (창병에게는 안 통함)
#   숲 −1     : 숲에 선 병사가 받는 피해
#   방패 −1   : 옆에 아군 방패병이 붙어 있으면 받는 피해
#   반격      : 근접으로 맞고 살아남으면 1 (창병은 2, 기병에게는 3) 돌려줌
#
# 장군 (부대마다 하나 고름, 👑 대장 자리에 섬. 쓰러지면 패배)
#   🦁 용맹 : 호령 — 장군 2칸 안에서 내 병사가 치면 +1 (장군은 공격 2)
#   🏰 성벽 : 장군 체력 8, 방패병 지키기가 −2이고 장군도 옆 아군을 지킴(−2)
#   🌪 질풍 : 기병 말고 내 병사 모두 이동 +1 (장군은 체력 5)
#   🦉 책사 : 부대 점수 12점 (장군은 체력 4)
class_name TacticsRules
extends RefCounted

const COLS := 7
const ROWS := 9
const FLAG := Vector2i(3, 4)
const FLAG_WIN := 4             # 깃발을 내 차례 끝에 이만큼 연속 차지하면 승리
const MAX_TURNS := 40
const BUDGET := 10
const MAX_UNITS := 5            # 대장 말고 데려갈 수 있는 병사 수
# 지형
const PLAIN := 0
const FOREST := 1
const ROCK := 2
const HILL := 3
const WATER := 4
const BRIDGE := 5
const SPRING := 6
const TERRAIN_INFO := {
	PLAIN: {"name": "들판", "desc": "평범한 땅"},
	FOREST: {"name": "숲", "desc": "여기 선 병사는 받는 피해 −1"},
	ROCK: {"name": "바위", "desc": "지나갈 수 없음"},
	HILL: {"name": "언덕", "desc": "여기서 치면 +1, 궁수·마법사 사거리 +1"},
	WATER: {"name": "강", "desc": "지나갈 수 없음 (화살·마법은 넘어감)"},
	BRIDGE: {"name": "다리", "desc": "강을 건너는 길"},
	SPRING: {"name": "샘", "desc": "내 차례 끝에 여기 있으면 체력 +1"},
}
const COLORS := [Color("#3d8bff"), Color("#ff5a6e")]
# 병사: 점수, 체력, 이동, 공격, 사거리(최소~최대), 특기
const UNITS := {
	"king": {"icon": "👑", "name": "대장", "cost": 0, "hp": 6, "move": 1, "atk": 1, "rmin": 1, "rmax": 1, "skill": "쓰러지면 패배"},
	"sword": {"icon": "🗡", "name": "검사", "cost": 2, "hp": 5, "move": 2, "atk": 2, "rmin": 1, "rmax": 1, "skill": "튼튼하고 고른 기본 병사"},
	"spear": {"icon": "🔱", "name": "창병", "cost": 2, "hp": 5, "move": 2, "atk": 2, "rmin": 1, "rmax": 1, "skill": "창 반격 2 (기병에게 3), 기병 돌격이 안 통함"},
	"shield": {"icon": "🛡", "name": "방패병", "cost": 2, "hp": 7, "move": 1, "atk": 1, "rmin": 1, "rmax": 1, "skill": "지키기: 옆에 붙은 아군이 받는 피해 −1"},
	"archer": {"icon": "🏹", "name": "궁수", "cost": 2, "hp": 3, "move": 2, "atk": 2, "rmin": 2, "rmax": 3, "skill": "2~3칸 떨어진 적을 쏨 (반격 없음, 붙은 적은 못 쏨)"},
	"horse": {"icon": "🐎", "name": "기병", "cost": 3, "hp": 4, "move": 4, "atk": 2, "rmin": 1, "rmax": 1, "skill": "돌격: 3칸 넘게 달려와 치면 +1"},
	"mage": {"icon": "🔮", "name": "마법사", "cost": 3, "hp": 3, "move": 1, "atk": 1, "rmin": 1, "rmax": 2, "skill": "번개: 맞은 적과 그 옆에 붙은 적 모두 피해"},
	"healer": {"icon": "🌿", "name": "치유사", "cost": 2, "hp": 3, "move": 2, "atk": 0, "rmin": 1, "rmax": 2, "skill": "치료: 1~2칸 안 아군 체력 +2 (공격은 못 함)"},
}
# 장군: 대장 자리의 능력치를 바꾸고 부대 전체에 능력 하나
const GENERALS := {
	"lion": {"icon": "🦁", "name": "용맹 장군", "hp": 6, "atk": 2, "skill": "호령: 장군 2칸 안에서 치면 +1"},
	"castle": {"icon": "🏰", "name": "성벽 장군", "hp": 8, "atk": 1, "skill": "성벽: 체력 8, 장군·방패병 옆은 피해 −2"},
	"wind": {"icon": "🌪", "name": "질풍 장군", "hp": 5, "atk": 1, "skill": "질풍: 기병 말고 모두 이동 +1"},
	"owl": {"icon": "🦉", "name": "책사 장군", "hp": 4, "atk": 1, "skill": "책략: 부대 점수 12점"},
}
const GENERAL_ORDER := ["lion", "castle", "wind", "owl"]
const OWL_BUDGET := 12
const RALLY_RANGE := 2         # 🦁 호령이 닿는 거리 (장군에서 몇 칸)
const KINDS := ["sword", "spear", "shield", "archer", "horse", "mage", "healer"]
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const HEAL := 2
# 바로 고르는 부대 (10점 이하)
const PRESETS := {
	"균형": ["sword", "shield", "archer", "horse"],
	"돌격": ["horse", "horse", "sword", "sword"],
	"원거리": ["archer", "archer", "mage", "shield"],
	"수비": ["shield", "spear", "healer", "archer", "sword"],
}
# 지도: 2~4줄을 적으면 5~6줄은 점대칭으로 채움 (4줄은 좌우 대칭이어야 함)
#   . 들판  f 숲  r 바위  h 언덕  w 강  b 다리  s 샘
const MAPS := {
	"초원": ["..f.r..", ".f...h.", "r..h..r"],
	"강 건너기": ["..f.f..", "h.....h", "wwb.bww"],
	"언덕 요새": [".h.r.h.", "r.....r", "..hfh.."],
	"숲 속": ["ff...ff", ".f.s.f.", "f..f..f"],
	"샘 다툼": ["r.....r", "s.r.r.s", ".w...w."],
}
const MAP_ORDER := ["초원", "강 건너기", "언덕 요새", "숲 속", "샘 다툼", "무작위"]
const MAP_CHARS := {".": PLAIN, "f": FOREST, "r": ROCK, "h": HILL, "w": WATER, "b": BRIDGE, "s": SPRING}

var terrain := PackedByteArray()
var map_name := ""
var units: Array = []           # {id, side, kind, cell, hp, acted, moved}
var turn := 0
var actions_left := 2
var turn_no := 0
var flag_count := [0, 0]
var winner := -1                # -2 = 무승부
var end_reason := ""
var events: Array = []
var stats := [{"dealt": 0, "kills": 0, "healed": 0}, {"dealt": 0, "kills": 0, "healed": 0}]
var generals := ["lion", "lion"]   # 편마다 장군
var _info: Array = []             # 병사 아이디 → 장군 능력이 반영된 능력치 (setup에서 만듦)


# ═══════════════ 준비 ═══════════════

static func budget_for(general: String) -> int:
	return OWL_BUDGET if general == "owl" else BUDGET


static func valid_general(g: String) -> bool:
	return GENERALS.has(g)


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


# 기본 배치: 대장은 맨 뒤 가운데, 근접은 앞줄, 원거리·치유사는 뒷줄
static func default_layout(side: int, kinds: Array) -> Array:
	var front := 7 if side == 0 else 1
	var back := 8 if side == 0 else 0
	var out := [["king", Vector2i(3, back)]]
	var front_x := [3, 2, 4, 1, 5, 0, 6]
	var back_x := [2, 4, 1, 5, 0, 6]
	var fi := 0
	var bi := 0
	for k in kinds:
		if k in ["archer", "mage", "healer"] and bi < back_x.size():
			out.append([k, Vector2i(back_x[bi], back)])
			bi += 1
		else:
			out.append([k, Vector2i(front_x[fi], front)])
			fi += 1
	return out


# 부대 확인: 대장 1명, 점수·인원 안, 내 쪽 칸에 겹치지 않게
static func valid_army(side: int, army: Array, general := "lion") -> bool:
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
	return kings == 1 and kinds.size() <= MAX_UNITS and army_cost(kinds) <= budget_for(general)


# 지도 이름 → 지형 배열 (무작위는 씨앗으로 만듦)
static func build_terrain(name: String, seed_value: int) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(COLS * ROWS)
	if MAPS.has(name):
		var rows: Array = MAPS[name]
		for k in range(3):
			var line: String = rows[k]
			for x in range(COLS):
				var v: int = MAP_CHARS.get(line[x], PLAIN)
				t[(k + 2) * COLS + x] = v
				t[(ROWS - 1 - (k + 2)) * COLS + (COLS - 1 - x)] = v
		return t
	# 무작위: 바위·숲·언덕·샘을 점대칭으로
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var plan := [ROCK, ROCK, FOREST, FOREST, HILL, HILL, SPRING]
	var guard := 0
	var k := 0
	while k < plan.size() and guard < 300:
		guard += 1
		var c := Vector2i(rng.randi_range(0, COLS - 1), rng.randi_range(2, 4))
		var m := Vector2i(COLS - 1 - c.x, ROWS - 1 - c.y)
		if c == FLAG or t[c.y * COLS + c.x] != PLAIN or t[m.y * COLS + m.x] != PLAIN:
			continue
		if plan[k] == SPRING and c.y == 4:
			continue
		t[c.y * COLS + c.x] = plan[k]
		t[m.y * COLS + m.x] = plan[k]
		k += 1
	return t


func setup(seed_value: int, armies: Array, first: int, map := "무작위", gens := ["lion", "lion"]) -> void:
	map_name = map if MAP_ORDER.has(map) else "무작위"
	terrain = build_terrain(map_name, seed_value)
	generals = []
	for side in range(2):
		var g: String = String(gens[side]) if side < gens.size() else "lion"
		generals.append(g if valid_general(g) else "lion")
	units = []
	_info = []
	for side in range(2):
		var army: Array = armies[side] if side < armies.size() and valid_army(side, armies[side], generals[side]) else default_layout(side, PRESETS["균형"])
		for e in army:
			var c: Vector2i = e[1] if e[1] is Vector2i else Vector2i(int(e[1].x), int(e[1].y))
			var inf := make_info(e[0], generals[side])
			_info.append(inf)
			units.append({"id": units.size(), "side": side, "kind": e[0], "cell": c, "hp": int(inf["hp"]), "acted": false, "moved": 0})
	turn = first
	actions_left = 2
	turn_no = 0
	flag_count = [0, 0]
	winner = -1
	end_reason = ""
	stats = [{"dealt": 0, "kills": 0, "healed": 0}, {"dealt": 0, "kills": 0, "healed": 0}]
	events = [{"t": "turn", "side": turn}]


# 🧩 문제 판: 정한 자리·체력으로 바로 놓음 (배치 규칙을 건너뜀). 언제나 편 0(아래)의 차례, 행동 2번.
#   p = {"map": 지도 이름, "gens": [장군0, 장군1], "units": [[편, 종류, x, y, 체력], ...]}
func setup_puzzle(p: Dictionary) -> void:
	setup(0, [], 0, String(p["map"]), p["gens"])   # 지도·장군·기록을 정상으로 맞춘 뒤
	units = []
	_info = []
	for e in p["units"]:
		var side: int = int(e[0])
		var inf := make_info(String(e[1]), generals[side])
		_info.append(inf)
		units.append({"id": units.size(), "side": side, "kind": String(e[1]), "cell": Vector2i(int(e[2]), int(e[3])),
				"hp": mini(int(e[4]), int(inf["hp"])), "acted": false, "moved": 0})
	events = [{"t": "turn", "side": 0}]


# 🧩 이번 차례 안에 side가 이기는 행동들 찾기 (최대 actions번).
#   돌려줌: 이기는 첫 행동마다 [[uid, to, target], (다음 행동)] 목록. 비면 이길 수 없음.
#   limit: 이만큼 찾으면 멈춤 (문제 만들 때 "답이 너무 많은지"만 보면 돼서)
func winning_lines(side: int, actions: int, limit := 99) -> Array:
	var out := []
	for u in units:
		if not can_act(side, u["id"]):
			continue
		for to in reach(u["id"]):
			var options: Array = targets_from(u["id"], to)
			options.append(-1)
			for tgt in options:
				var c := clone()
				c.events = []
				if not c.act(side, u["id"], to, tgt):
					continue
				var step := [u["id"], to, tgt]
				if c.winner == side:
					out.append([step])
				elif actions > 1 and c.actions_left > 0:
					var rest := c.winning_lines(side, actions - 1, 1)
					if not rest.is_empty():
						out.append([step] + rest[0])
				if out.size() >= limit:
					return out
	return out


func _i(c: Vector2i) -> int:
	return c.y * COLS + c.x


static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLS and c.y < ROWS


func terrain_at(c: Vector2i) -> int:
	return terrain[_i(c)] if inside(c) else ROCK


static func blocks(kind: int) -> bool:
	return kind == ROCK or kind == WATER


func unit(uid: int) -> Dictionary:
	return units[uid] if uid >= 0 and uid < units.size() else {}


func unit_at(c: Vector2i) -> int:
	for u in units:
		if u["hp"] > 0 and u["cell"] == c:
			return u["id"]
	return -1


# 병사 능력치 (장군 능력 반영): 대장 자리는 장군의 아이콘·이름·체력·공격, 질풍이면 이동 +1
static func make_info(kind: String, general: String) -> Dictionary:
	var inf: Dictionary = UNITS[kind].duplicate()
	if kind == "king":
		var g: Dictionary = GENERALS[general]
		for key in ["icon", "name", "hp", "atk"]:
			inf[key] = g[key]
		inf["skill"] = "쓰러지면 패배 · " + String(g["skill"])
	if general == "wind" and kind != "horse":   # 기병까지 5칸이면 너무 셈
		inf["move"] = int(inf["move"]) + 1
	return inf


func info(uid: int) -> Dictionary:
	return _info[uid]


func max_hp(uid: int) -> int:
	return int(_info[uid]["hp"])


func alive(uid: int) -> bool:
	return uid >= 0 and uid < units.size() and int(units[uid]["hp"]) > 0


static func dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


# ═══════════════ 이동·행동 범위 ═══════════════

# 갈 수 있는 칸 → 걸음 수 (지금 칸 포함, 바위·강·다른 병사는 못 지나감)
func reach(uid: int) -> Dictionary:
	return _reach_full(uid)[0]


# 갈 수 있는 칸까지의 길 (화면의 화살표용): [칸들] (출발 칸 제외)
func path_to(uid: int, to: Vector2i) -> Array:
	var full := _reach_full(uid)
	var parent: Dictionary = full[1]
	if not parent.has(to) and to != units[uid]["cell"]:
		return []
	var out := []
	var c := to
	while c != units[uid]["cell"]:
		out.push_front(c)
		c = parent[c]
	return out


func _reach_full(uid: int) -> Array:
	var u: Dictionary = units[uid]
	var mv: int = _info[uid]["move"]
	var dist_map := {u["cell"]: 0}
	var parent := {}
	var queue := [u["cell"]]
	var k := 0
	while k < queue.size():
		var c: Vector2i = queue[k]
		k += 1
		if int(dist_map[c]) >= mv:
			continue
		for d in DIRS:
			var n: Vector2i = c + d
			if dist_map.has(n) or not inside(n) or blocks(terrain_at(n)) or unit_at(n) != -1:
				continue
			dist_map[n] = int(dist_map[c]) + 1
			parent[n] = c
			queue.append(n)
	return [dist_map, parent]


# 이 칸의 최대 사거리 (궁수·마법사·치유사는 언덕에서 +1)
func range_max(uid: int, from: Vector2i) -> int:
	var r: int = _info[uid]["rmax"]
	if r >= 2 and terrain_at(from) == HILL:
		r += 1
	return r


# 이 칸에 서 있다면 행동할 수 있는 대상들 (치유사는 다친 아군, 나머지는 적)
func targets_from(uid: int, from: Vector2i) -> Array:
	var u: Dictionary = units[uid]
	var inf: Dictionary = _info[uid]
	var healer: bool = u["kind"] == "healer"
	var rmax := range_max(uid, from)
	var out := []
	for t in units:
		if t["hp"] <= 0 or t["id"] == uid:
			continue
		if healer:
			if t["side"] != u["side"] or int(t["hp"]) >= max_hp(t["id"]):
				continue
		elif t["side"] == u["side"]:
			continue
		var d := dist(t["cell"], from)
		if d >= int(inf["rmin"]) and d <= rmax:
			out.append(t["id"])
	return out


func can_act(side: int, uid: int) -> bool:
	return winner == -1 and side == turn and actions_left > 0 and alive(uid) \
			and units[uid]["side"] == side and not units[uid]["acted"]


# ═══════════════ 피해 계산 (화면의 예상 창에도 씀) ═══════════════

# 공격 예상: {hits: [[대상, 피해]...], counter: 돌려받는 피해, bonus: ["협공 +1", ...]}
func forecast(uid: int, from: Vector2i, moved: int, target: int) -> Dictionary:
	var u: Dictionary = units[uid]
	var inf: Dictionary = _info[uid]
	var t: Dictionary = units[target]
	if u["kind"] == "healer":
		var amount: int = mini(HEAL, max_hp(target) - int(t["hp"]))
		return {"hits": [[target, -amount]], "counter": 0, "bonus": [], "heal": true}
	var atk: int = inf["atk"]
	var bonus := []
	if u["kind"] == "horse" and moved >= 3:
		if t["kind"] == "spear":
			bonus.append("돌격 막힘 (창병)")
		else:
			atk += 1
			bonus.append("돌격 +1")
	if terrain_at(from) == HILL:
		atk += 1
		bonus.append("언덕 +1")
	if _flanked(uid, target):
		atk += 1
		bonus.append("협공 +1")
	if _rallied(uid, from):
		atk += 1
		bonus.append("호령 +1")
	var hits := [[target, _reduced(target, atk)]]
	if u["kind"] == "mage":
		var tc: Vector2i = t["cell"]
		for d in DIRS:
			var other := unit_at(tc + d)
			if other != -1 and units[other]["side"] != u["side"] and other != target:
				hits.append([other, _reduced(other, int(inf["atk"]))])
	if terrain_at(t["cell"]) == FOREST:
		bonus.append("숲 −1")
	if _shielded(target):
		bonus.append("방패 −%d" % _shield_amount(target))
	var counter := 0
	if int(t["hp"]) > int(hits[0][1]) and counters(uid, target):
		counter = counter_damage(uid, target)
	return {"hits": hits, "counter": counter, "bonus": bonus, "heal": false}


# 예전 이름 (AI·시험에서 씀): [[대상, 피해], ...]
func preview(uid: int, from: Vector2i, moved: int, target: int) -> Array:
	return forecast(uid, from, moved, target)["hits"]


# 치는 적 옆에 (치는 병사 말고) 내 병사가 붙어 있는지
func _flanked(uid: int, target: int) -> bool:
	var side: int = units[uid]["side"]
	var tc: Vector2i = units[target]["cell"]
	for d in DIRS:
		var a := unit_at(tc + d)
		if a != -1 and a != uid and units[a]["side"] == side:
			return true
	return false


# 🦁 용맹 장군: 장군 2칸 안에서 치면 +1 (장군 자신은 아님)
func _rallied(uid: int, from: Vector2i) -> bool:
	var side: int = units[uid]["side"]
	if generals[side] != "lion" or units[uid]["kind"] == "king":
		return false
	var k := king_of(side)
	return k != -1 and alive(k) and dist(units[k]["cell"], from) <= RALLY_RANGE


# 방패가 줄여 주는 양 (🏰 성벽 장군이면 2)
func _shield_amount(h: int) -> int:
	return 2 if generals[units[h]["side"]] == "castle" else 1


func _shielded(h: int) -> bool:
	var t: Dictionary = units[h]
	for d in DIRS:
		var a := unit_at(t["cell"] + d)
		if a != -1 and a != h and units[a]["side"] == t["side"]:
			if units[a]["kind"] == "shield":
				return true
			if units[a]["kind"] == "king" and generals[t["side"]] == "castle":
				return true   # 🏰 성벽 장군도 옆 아군을 지킴
	return false


# 받는 피해 줄이기: 숲 −1, 옆에 아군 방패병 −1 (최소 1)
func _reduced(h: int, dmg: int) -> int:
	if terrain_at(units[h]["cell"]) == FOREST:
		dmg -= 1
	if _shielded(h):
		dmg -= _shield_amount(h)
	return maxi(1, dmg)


# 근접 공격을 받고 살아남으면 돌려줌 (대상도 근접으로 칠 수 있을 때)
func counters(uid: int, target: int) -> bool:
	var a: Dictionary = _info[uid]
	var t: Dictionary = _info[target]
	return int(a["rmax"]) == 1 and int(a["atk"]) > 0 and int(t["rmin"]) <= 1 and int(t["atk"]) > 0


func counter_damage(uid: int, target: int) -> int:
	if units[target]["kind"] == "spear":
		return 3 if units[uid]["kind"] == "horse" else 2
	return 1


# ═══════════════ 행동 ═══════════════

# 병사 하나의 행동: to로 이동(지금 칸이면 이동 안 함) 후 target에게 행동(-1이면 안 함)
func act(side: int, uid: int, to: Vector2i, target: int) -> bool:
	if not can_act(side, uid):
		return false
	var u: Dictionary = units[uid]
	var r := reach(uid)
	if not r.has(to):
		return false
	var from: Vector2i = u["cell"]
	var path := path_to(uid, to)   # 화면이 이 길을 따라 걸어가게
	u["cell"] = to
	if target != -1 and not targets_from(uid, to).has(target):
		u["cell"] = from
		return false
	u["moved"] = int(r[to])
	if to != from:
		events.append({"t": "move", "uid": uid, "from": from, "to": to, "path": path})
	if target != -1:
		var fc := forecast(uid, to, int(u["moved"]), target)
		if fc["heal"]:
			var amount: int = -int(fc["hits"][0][1])
			units[target]["hp"] = int(units[target]["hp"]) + amount
			stats[side]["healed"] += amount
			events.append({"t": "heal", "uid": uid, "target": target, "amount": amount})
		else:
			for h in fc["hits"]:
				units[h[0]]["hp"] = maxi(0, int(units[h[0]]["hp"]) - int(h[1]))
				stats[side]["dealt"] += int(h[1])
			var counter: int = 0
			if alive(target) and counters(uid, target):
				counter = counter_damage(uid, target)
				u["hp"] = maxi(0, int(u["hp"]) - counter)
			events.append({"t": "attack", "uid": uid, "target": target, "hits": fc["hits"], "counter": counter, "bonus": fc["bonus"]})
			for h in fc["hits"]:
				_check_dead(h[0], side)
			if counter > 0:
				_check_dead(uid, 1 - side)
	u["acted"] = true
	actions_left -= 1
	return true


func _check_dead(uid: int, by_side: int) -> void:
	if int(units[uid]["hp"]) > 0 or units[uid].get("dead_told", false):
		return
	units[uid]["dead_told"] = true
	stats[by_side]["kills"] += 1
	events.append({"t": "dead", "uid": uid})
	if units[uid]["kind"] == "king" and winner == -1:
		_end(1 - int(units[uid]["side"]), "king")


# 차례 끝: 샘 회복 → 깃발 세기 → 다음 사람
func end_turn(side: int) -> bool:
	if winner != -1 or side != turn:
		return false
	for u in units:
		if u["side"] == side and int(u["hp"]) > 0 and terrain_at(u["cell"]) == SPRING:
			var maxhp: int = max_hp(u["id"])
			if int(u["hp"]) < maxhp:
				u["hp"] = int(u["hp"]) + 1
				events.append({"t": "heal", "uid": u["id"], "target": u["id"], "amount": 1, "spring": true})
	var holder := unit_at(FLAG)
	if holder != -1 and units[holder]["side"] == side and flag_contested(side):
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
	c.map_name = map_name
	c.generals = generals
	c._info = _info
	for u in units:
		c.units.append(u.duplicate())
	c.turn = turn
	c.actions_left = actions_left
	c.turn_no = turn_no
	c.flag_count = flag_count.duplicate()
	c.winner = winner
	c.stats = [stats[0].duplicate(), stats[1].duplicate()]
	return c


func snapshot_hash() -> int:
	var parts := []
	for u in units:
		parts.append([u["cell"], u["hp"]])
	return str([parts, turn, actions_left, flag_count, winner]).hash()
