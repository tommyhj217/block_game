# 🗺️ 영토 작전: 규칙만 담당 (화면 없음).
# 두 사람이 몰래 짠 명령을 resolve()에 함께 넣으면 동시에 실행하고, 무슨 일이 있었는지(보고서)를 돌려준다.
# 같은 씨앗 + 같은 명령이면 두 폰에서 결과가 똑같다 (정수로만 계산, 순서가 정해진 배열만 씀).
#
# 명령(orders) 모양
#   {"reinf": [[땅, 수], ...],          증원
#    "moves": [[출발, 도착, 수], ...],   이동 (도착은 이웃 땅)
#    "wall": 땅 또는 -1, "raid": 땅 또는 -1, "scout": true/false}   작전 카드
class_name LandRules
extends RefCounted

const ROUNDS := 12
const PLAN_TIME := 30.0
const BASE_INCOME := 2
const START_TROOPS := 6
const ATTACK := 100          # 공격 배수(%)
const RAID := 150            # ⚔️ 기습 공격 배수(%)
const NEUTRAL_DEF := 100     # 중립 병사의 방어 배수(%)
const MAP_W := 6.0           # 지도 크기 (화면이 맞춰 늘림)
const MAP_H := 10.0
# 땅 종류: 수입, 방어 배수(%), 처음 중립 병사
const TYPES := {
	"capital": {"icon": "🏰", "name": "수도", "income": 3, "def": 150, "guard": 0},
	"village": {"icon": "🏘", "name": "마을", "income": 1, "def": 125, "guard": 2},
	"mine": {"icon": "⛏", "name": "광산", "income": 2, "def": 125, "guard": 4},
	"fort": {"icon": "🏯", "name": "요새", "income": 1, "def": 175, "guard": 3},
	"treasure": {"icon": "💎", "name": "보물 광산", "income": 3, "def": 125, "guard": 7},
}
# 아래쪽 절반(편 0) 땅 자리. 위쪽 절반은 가운데를 중심으로 돌린 자리(점대칭). 마지막에 가운데 💎.
const HALF := [
	Vector2(3.0, 9.3),   # 0 수도
	Vector2(1.2, 8.5),   # 1
	Vector2(4.8, 8.5),   # 2
	Vector2(3.0, 7.55),  # 3 수도 앞
	Vector2(0.6, 6.8),   # 4 왼쪽 길 입구
	Vector2(2.0, 6.25),  # 5
	Vector2(4.0, 6.25),  # 6
	Vector2(5.4, 6.8),   # 7 오른쪽 길 입구
	Vector2(0.6, 5.0),   # 8 왼쪽 길 가운데
]
const HALF_EDGES := [[0, 1], [0, 2], [0, 3], [1, 3], [2, 3], [1, 4], [2, 7], [3, 5], [3, 6], [4, 5], [5, 6], [6, 7], [4, 8]]
const HALF_KINDS := ["village", "village", "village", "mine", "mine", "fort", "fort", "village"]   # 1~8번에 섞어 놓음
const CENTER := 18

var nodes: Array = []        # [{pos, kind, owner(-1 중립/0/1), troops, adj:[...]}]
var round_no := 1            # 지금 라운드 (1부터)
var winner := -1             # -1 = 아직, 0/1 = 이긴 편, 2 = 무승부
var cards := [{"wall": true, "raid": true, "scout": true}, {"wall": true, "raid": true, "scout": true}]   # 아직 쓸 수 있는 작전 카드
var history: Array = []      # 라운드마다 [편0 땅 수, 편1 땅 수]
var end_reason := ""         # "capital"(수도 점령), "rounds"(12라운드 끝)


# ═══════════════ 지도 만들기 ═══════════════

func setup(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var kinds: Array = HALF_KINDS.duplicate()
	for k in range(kinds.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = kinds[k]
		kinds[k] = kinds[j]
		kinds[j] = t
	nodes = []
	for side in range(2):
		for i in range(HALF.size()):
			var p: Vector2 = HALF[i]
			if side == 1:
				p = Vector2(MAP_W - p.x, MAP_H - p.y)   # 점대칭
			var kind: String = "capital" if i == 0 else kinds[i - 1]
			nodes.append({"pos": p, "kind": kind, "owner": side if i == 0 else -1,
					"troops": START_TROOPS if i == 0 else int(TYPES[kind]["guard"]), "adj": []})
	nodes.append({"pos": Vector2(MAP_W / 2.0, MAP_H / 2.0), "kind": "treasure", "owner": -1,
			"troops": int(TYPES["treasure"]["guard"]), "adj": []})
	var n := HALF.size()
	for e in HALF_EDGES:
		_link(e[0], e[1])
		_link(e[0] + n, e[1] + n)
	# 가운데와 이어지는 길, 양쪽 가장자리 길
	for i in [5, 6]:
		_link(i, CENTER)
		_link(i + n, CENTER)
	_link(8, 7 + n)   # 왼쪽 길: 내 8번 ↔ 상대 7번
	_link(8 + n, 7)   # 오른쪽 길
	round_no = 1
	winner = -1
	history = [[1, 1]]


func _link(a: int, b: int) -> void:
	if not nodes[a]["adj"].has(b):
		nodes[a]["adj"].append(b)
	if not nodes[b]["adj"].has(a):
		nodes[b]["adj"].append(a)


func capital_of(p: int) -> int:
	return 0 if p == 0 else HALF.size()


# ═══════════════ 보기 도우미 ═══════════════

func income(p: int) -> int:
	var total := BASE_INCOME
	for nd in nodes:
		if nd["owner"] == p:
			total += int(TYPES[nd["kind"]]["income"])
	return total


func territory(p: int) -> int:
	var c := 0
	for nd in nodes:
		if nd["owner"] == p:
			c += 1
	return c


func total_troops(p: int) -> int:
	var c := 0
	for nd in nodes:
		if nd["owner"] == p:
			c += int(nd["troops"])
	return c


func adjacent(a: int, b: int) -> bool:
	return nodes[a]["adj"].has(b)


# 편 p가 땅 i의 병사 수를 볼 수 있는지 (안개). scouting이면 모두 보임
func visible(p: int, i: int, scouting := false) -> bool:
	var nd: Dictionary = nodes[i]
	if scouting or nd["owner"] == p or nd["owner"] == -1:
		return true
	for j in nd["adj"]:
		if nodes[j]["owner"] == p:
			return true
	return false


func defense(i: int) -> int:
	if nodes[i]["owner"] == -1:
		return NEUTRAL_DEF
	return int(TYPES[nodes[i]["kind"]]["def"])


# ═══════════════ 명령 확인 ═══════════════

static func empty_orders() -> Dictionary:
	return {"reinf": [], "moves": [], "wall": -1, "raid": -1, "scout": false}


# 잘못된 명령은 고치거나 버린다 (상대 폰에서 온 명령도 믿지 않고 확인)
func sanitize(p: int, o: Dictionary) -> Dictionary:
	var out := empty_orders()
	var budget := income(p)
	var avail := {}
	for i in range(nodes.size()):
		if nodes[i]["owner"] == p:
			avail[i] = int(nodes[i]["troops"])
	for r in o.get("reinf", []):
		if not (r is Array) or r.size() < 2:
			continue
		var i := int(r[0])
		var n := mini(int(r[1]), budget)
		if n <= 0 or not avail.has(i):
			continue
		budget -= n
		avail[i] += n
		out["reinf"].append([i, n])
	for m in o.get("moves", []):
		if not (m is Array) or m.size() < 3:
			continue
		var a := int(m[0])
		var b := int(m[1])
		if not avail.has(a) or b < 0 or b >= nodes.size() or not adjacent(a, b):
			continue
		var n := mini(int(m[2]), int(avail[a]))
		if n <= 0:
			continue
		avail[a] -= n
		out["moves"].append([a, b, n])
	var w := int(o.get("wall", -1))
	if w >= 0 and w < nodes.size() and nodes[w]["owner"] == p and cards[p]["wall"]:
		out["wall"] = w
	var rd := int(o.get("raid", -1))
	if rd >= 0 and rd < nodes.size() and nodes[rd]["owner"] == p and cards[p]["raid"]:
		out["raid"] = rd
	out["scout"] = bool(o.get("scout", false)) and cards[p]["scout"]
	return out


# ═══════════════ 동시 실행 ═══════════════

# 두 명령을 한꺼번에 실행한다. 보고서(화면 연출용)를 돌려준다.
func resolve(o0: Dictionary, o1: Dictionary) -> Dictionary:
	var orders := [sanitize(0, o0), sanitize(1, o1)]
	var rep := {"round": round_no, "orders": orders, "reinf": [], "marches": [], "battles": [],
			"before": _snapshot()}
	for p in range(2):
		if orders[p]["wall"] != -1:
			cards[p]["wall"] = false
		if orders[p]["raid"] != -1:
			cards[p]["raid"] = false
		if orders[p]["scout"]:
			cards[p]["scout"] = false
	# 1) 증원
	for p in range(2):
		for r in orders[p]["reinf"]:
			nodes[r[0]]["troops"] += r[1]
			rep["reinf"].append([r[0], r[1], p])
	rep["after_reinf"] = _snapshot()
	# 2) 출발 (같은 출발·도착은 한 부대로)
	var armies := []
	for p in range(2):
		for m in orders[p]["moves"]:
			nodes[m[0]]["troops"] -= m[2]
			var merged := false
			for a in armies:
				if a["p"] == p and a["from"] == m[0] and a["to"] == m[1]:
					a["n"] += m[2]
					merged = true
			if not merged:
				armies.append({"p": p, "from": m[0], "to": m[1], "n": m[2],
						"mult": RAID if orders[p]["raid"] == m[0] else ATTACK})
	for a in armies:
		a["start"] = a["n"]
		a["clash"] = false
	rep["after_depart"] = _snapshot()
	# 3) 같은 길에서 마주 오는 부대끼리 부딪침
	for a in armies:
		if a["p"] != 0:
			continue
		for b in armies:
			if b["p"] == 1 and b["from"] == a["to"] and b["to"] == a["from"] and a["n"] > 0 and b["n"] > 0:
				var sa: int = a["n"] * a["mult"]
				var sb: int = b["n"] * b["mult"]
				a["clash"] = true
				b["clash"] = true
				if sa > sb:
					a["n"] = _survivors(a["n"], sa, sb)
					b["n"] = 0
				elif sb > sa:
					b["n"] = _survivors(b["n"], sb, sa)
					a["n"] = 0
				else:
					a["n"] = 0
					b["n"] = 0
	for a in armies:
		rep["marches"].append({"p": a["p"], "from": a["from"], "to": a["to"], "n": a["start"], "left": a["n"],
				"clash": a["clash"], "raid": a["mult"] == RAID})
	# 4) 도착한 곳에서 싸움 (땅 번호 순서대로)
	var walls := [orders[0]["wall"], orders[1]["wall"]]
	for t in range(nodes.size()):
		var arriving := armies.filter(func(a): return a["to"] == t and a["n"] > 0)
		if arriving.is_empty():
			continue
		_battle(t, arriving, walls, rep)
	rep["after"] = _snapshot()
	# 5) 승패
	var lost := [nodes[capital_of(0)]["owner"] != 0, nodes[capital_of(1)]["owner"] != 1]
	if lost[0] or lost[1]:
		end_reason = "capital"
		if lost[0] and lost[1]:
			winner = _score_winner()
		else:
			winner = 1 if lost[0] else 0
	history.append([territory(0), territory(1)])
	round_no += 1
	if winner == -1 and round_no > ROUNDS:
		end_reason = "rounds"
		winner = _score_winner()
	rep["winner"] = winner
	return rep


# 살아남는 병사 = 병사 × (내 힘 − 상대 힘) ÷ 내 힘, 올림
static func _survivors(troops: int, top: int, second: int) -> int:
	if top <= 0:
		return 0
	return (troops * (top - second) + top - 1) / top


func _battle(t: int, arriving: Array, walls: Array, rep: Dictionary) -> void:
	var nd: Dictionary = nodes[t]
	var owner: int = nd["owner"]
	var def := defense(t)
	if owner >= 0 and walls[owner] == t:
		def *= 2
	# 편(-1 중립, 0, 1)마다 병사 수와 힘
	var troops := {-1: 0, 0: 0, 1: 0}
	var power := {-1: 0, 0: 0, 1: 0}
	troops[owner] += int(nd["troops"])
	power[owner] += int(nd["troops"]) * def
	for a in arriving:
		var p: int = a["p"]
		troops[p] += a["n"]
		# 내 땅에 도착한 우리 편은 함께 지킨다 (방어 배수)
		power[p] += a["n"] * (def if p == owner else a["mult"])
	var sides := []
	for s in [-1, 0, 1]:
		if power[s] > 0:
			sides.append(s)
	var forces := []
	for s in [-1, 0, 1]:
		if troops[s] > 0 or s == owner:
			forces.append([s, troops[s]])
	if sides.size() <= 1:
		# 싸움 없음: 우리 땅에 합류하거나, 빈 땅을 그냥 차지
		var who: int = sides[0] if sides.size() == 1 else owner
		var captured := who != owner
		nd["owner"] = who
		nd["troops"] = troops[who]
		if captured:
			rep["battles"].append({"node": t, "forces": forces, "winner": who, "left": nd["troops"], "captured": true, "from_owner": owner})
		return
	sides.sort_custom(func(a, b): return power[a] > power[b])
	var top: int = power[sides[0]]
	var second: int = power[sides[1]]
	var captured := false
	var w: int = sides[0]
	if top == second:
		# 비김: 모두 쓰러지고 주인은 그대로
		nd["troops"] = 0
		w = owner
	else:
		nd["troops"] = _survivors(troops[w], top, second)
		captured = w != owner
		nd["owner"] = w
	rep["battles"].append({"node": t, "forces": forces, "winner": w, "left": nd["troops"], "captured": captured, "from_owner": owner})


func _score_winner() -> int:
	var a := territory(0)
	var b := territory(1)
	if a != b:
		return 0 if a > b else 1
	a = total_troops(0)
	b = total_troops(1)
	if a != b:
		return 0 if a > b else 1
	return 2


func _snapshot() -> Array:
	var s := []
	for nd in nodes:
		s.append([nd["owner"], nd["troops"]])
	return s
