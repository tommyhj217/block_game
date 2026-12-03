# 🛡️ 전술 대전: 혼자 하기 상대(AI).
# 모든 "병사 × 이동할 칸 × 칠 적(또는 안 침)"을 복사본에서 해 보고 점수를 매긴다.
# 점수 = 병사 값어치(체력 비율) 차 + 대장 안전 + 깃발 − (어려울수록) 상대가 다음 차례에 줄 수 있는 피해(위협)
class_name TacticsAI
extends RefCounted

# threat: 위협을 계산할 후보 수(0이면 안 봄), slip: 상위 몇 개 중 무작위로 고르기
const LEVELS := [
	{"name": "쉬움", "threat": 0, "slip": 4, "weight": 0.0},
	{"name": "보통", "threat": 12, "slip": 2, "weight": 0.8},
	{"name": "어려움", "threat": 40, "slip": 1, "weight": 1.0},
]
const VALUE := {"king": 30.0, "sword": 6.0, "spear": 6.0, "shield": 6.0, "archer": 6.5, "horse": 8.0, "mage": 8.0, "healer": 6.5}

var level: Dictionary = LEVELS[1]
var rng := RandomNumberGenerator.new()


func setup(index: int, seed_value: int) -> void:
	level = LEVELS[clampi(index, 0, LEVELS.size() - 1)]
	rng.seed = seed_value


# AI 부대 (이름표 목록)
func pick_army() -> Array:
	var names: Array = TacticsRules.PRESETS.keys()
	return TacticsRules.PRESETS[names[rng.randi_range(0, names.size() - 1)]].duplicate()


# AI 장군 (무작위)
func pick_general() -> String:
	return TacticsRules.GENERAL_ORDER[rng.randi_range(0, TacticsRules.GENERAL_ORDER.size() - 1)]


# AI 부대: 책사 장군이면 12점이라 병사 하나를 더 붙임
func pick_army_for(general: String) -> Array:
	var army := pick_army()
	if general == "owl":
		for k in ["sword", "archer", "healer", "spear"]:
			var more := army + [k]
			if more.size() <= TacticsRules.MAX_UNITS and TacticsRules.army_cost(more) <= TacticsRules.budget_for(general):
				return more
		var more2 := army + ["horse"]
		if TacticsRules.army_cost(more2) <= TacticsRules.budget_for(general) and more2.size() <= TacticsRules.MAX_UNITS:
			return more2
	return army


# 다음 행동 하나 {uid, to, target}. 더 할 게 없으면 {} (차례 끝)
func choose(r: TacticsRules, side: int) -> Dictionary:
	var cands := []
	var base := evaluate(r, side)
	for u in r.units:
		if not r.can_act(side, u["id"]):
			continue
		var reach := r.reach(u["id"])
		for to in reach:
			var options: Array = r.targets_from(u["id"], to)
			options.append(-1)
			for tgt in options:
				var c := r.clone()
				c.events = []
				if not c.act(side, u["id"], to, tgt):
					continue
				cands.append([evaluate(c, side), u["id"], to, tgt, c])
	if cands.is_empty():
		return {}
	cands.sort_custom(func(a, b): return a[0] > b[0])
	# 상위 후보에만 위협(상대가 다음 차례에 줄 수 있는 피해)을 빼서 다시 줄 세움
	# + 내가 다음 차례에 줄 수 있는 피해(공격 기회)는 조금 더해서 너무 웅크리지 않게
	var n: int = mini(int(level["threat"]), cands.size())
	if n > 0:
		var w: float = level["weight"]
		for k in range(n):
			var c: TacticsRules = cands[k][4]
			cands[k][0] = float(cands[k][0]) - _threat(c, side) * w + _threat(c, 1 - side) * w * 0.45
		var top := cands.slice(0, n)
		top.sort_custom(func(a, b): return a[0] > b[0])
		cands = top
		base += -_threat(r, side) * w + _threat(r, 1 - side) * w * 0.45
	var pick: Array = cands[rng.randi_range(0, mini(int(level["slip"]), cands.size()) - 1)]
	# 가만히 있는 것보다 나쁘면 안 함
	if float(pick[0]) < base - 0.01 and int(pick[3]) == -1 and pick[2] == r.unit(pick[1])["cell"]:
		return {}
	return {"uid": pick[1], "to": pick[2], "target": pick[3]}


# 판 점수 (side 입장)
func evaluate(r: TacticsRules, side: int) -> float:
	if r.winner == side:
		return 10000.0
	if r.winner == 1 - side:
		return -10000.0
	var s := 0.0
	var enemy_king := r.king_of(1 - side)
	var ek: Vector2i = r.unit(enemy_king)["cell"]
	for u in r.units:
		if u["hp"] <= 0:
			continue
		var inf: Dictionary = r.info(u["id"])
		var v: float = VALUE[u["kind"]] * (0.35 + 0.65 * float(u["hp"]) / float(inf["hp"]))
		var sign := 1.0 if u["side"] == side else -1.0
		s += v * sign
		if u["side"] == side and u["kind"] != "king":
			# 앞으로 나가기 (상대 대장·깃발 쪽으로 조금씩)
			var dk: int = absi(u["cell"].x - ek.x) + absi(u["cell"].y - ek.y)
			var df: int = absi(u["cell"].x - TacticsRules.FLAG.x) + absi(u["cell"].y - TacticsRules.FLAG.y)
			s -= 0.12 * dk + 0.08 * df
	for sd in range(2):
		var sign := 1.0 if sd == side else -1.0
		s += sign * float(r.flag_count[sd]) * 12.0
		var holder := r.unit_at(TacticsRules.FLAG)
		if holder != -1 and r.unit(holder)["side"] == sd:
			s += sign * 4.0
	return s


# 상대(1-side)가 다음 차례에 줄 수 있는 피해의 값어치 (병사 2명분, 대장은 크게)
func _threat(r: TacticsRules, side: int) -> float:
	var foe := 1 - side
	var best := []
	for u in r.units:
		if u["side"] != foe or u["hp"] <= 0 or int(r.info(u["id"])["atk"]) <= 0:
			continue   # 치유사는 공격을 못 하니 위협 아님
		var top := 0.0
		var reach := _reach_as_if(r, u)
		for to in reach:
			for t in r.targets_from(u["id"], to):
				var hits := r.preview(u["id"], to, int(reach[to]), t)
				var val := 0.0
				for h in hits:
					var target: Dictionary = r.unit(h[0])
					var dmg: int = mini(int(h[1]), int(target["hp"]))
					var per: float = VALUE[target["kind"]] / float(r.max_hp(h[0]))
					if target["kind"] == "king":
						per *= 3.0
						if dmg >= int(target["hp"]):
							val += 200.0   # 대장을 잡을 수 있음
					val += dmg * per
					if dmg >= int(target["hp"]):
						val += VALUE[target["kind"]] * 0.35
				top = maxf(top, val)
		best.append(top)
	best.sort()
	best.reverse()
	var total := 0.0
	for k in range(mini(2, best.size())):
		total += float(best[k])
	return total


# 다음 차례 기준 이동 범위 (acted와 상관없이)
func _reach_as_if(r: TacticsRules, u: Dictionary) -> Dictionary:
	return r.reach(u["id"])
