# 🗺️ 영토 작전: 혼자 하기 상대(AI).
# 안개 규칙을 지킨다. 안 보이는 상대 땅은 마지막으로 본 수(없으면 짐작)를 쓴다.
# 순서: ① 위협 재기 → ② 이길 수 있는 땅을 여러 땅에서 모아 치기(모자라면 증원으로 채움)
#       → ③ 남은 증원으로 위협받는 땅 지키기 → ④ 작전 카드
class_name LandAI
extends RefCounted

# guard: 위협받는 땅에 남겨 둘 병사 비율(수도는 항상 다 남김), margin: 공격에 더 얹는 여유,
# predict: 상대 증원을 예상하는 비율(%), blunder: 엉뚱한 판단 확률, focus: 한 라운드에 노리는 땅 수
const LEVELS := [
	{"name": "쉬움", "guard": 0.3, "margin": 0, "predict": 0, "blunder": 0.3, "focus": 2},
	{"name": "보통", "guard": 0.5, "margin": 1, "predict": 25, "blunder": 0.1, "focus": 3},
	{"name": "어려움", "guard": 0.6, "margin": 1, "predict": 40, "blunder": 0.0, "focus": 4},
]

var side := 1
var level: Dictionary = LEVELS[1]
var rng := RandomNumberGenerator.new()
var _seen := {}            # 땅 → 마지막으로 본 병사 수


func setup(ai_side: int, level_index: int, seed_value: int) -> void:
	side = ai_side
	level = LEVELS[clampi(level_index, 0, LEVELS.size() - 1)]
	rng.seed = seed_value


func _est(rules: LandRules, i: int) -> int:
	if rules.visible(side, i):
		_seen[i] = int(rules.nodes[i]["troops"])
		return _seen[i]
	return int(_seen.get(i, 6))


func plan(rules: LandRules) -> Dictionary:
	var o: Dictionary = LandRules.empty_orders()
	var me := side
	var foe := 1 - side
	var budget: int = rules.income(me)
	var foe_income: int = rules.income(foe)
	var cap: int = rules.capital_of(me)
	var reinf := {}
	var mine := []
	for i in range(rules.nodes.size()):
		if rules.nodes[i]["owner"] == me:
			mine.append(i)
	# ── ① 위협: 이웃 상대 중 가장 큰 부대 + 나머지의 절반 + 예상 증원 ──
	var need_def := {}         # 땅 → 버티는 데 필요한 병사
	for i in mine:
		var biggest := 0
		var rest := 0
		for j in rules.nodes[i]["adj"]:
			if rules.nodes[j]["owner"] == foe:
				var e := _est(rules, j)
				rest += mini(biggest, e)
				biggest = maxi(biggest, e)
		if biggest == 0:
			continue
		var threat: int = biggest + rest / 2 + foe_income * int(level["predict"]) / 100
		var def: int = rules.defense(i)
		need_def[i] = (threat * 100 + def - 1) / def + 1
	# 남겨 둘 병사: 수도는 필요한 만큼 모두, 다른 땅은 비율만큼
	var avail := {}
	for i in mine:
		var keep := 0
		if need_def.has(i):
			keep = int(need_def[i]) if i == cap else int(need_def[i] * float(level["guard"]))
		avail[i] = int(rules.nodes[i]["troops"]) - keep
	# 수도가 버티기 어려우면 증원부터
	if need_def.has(cap):
		var lack: int = int(need_def[cap]) - int(rules.nodes[cap]["troops"])
		if lack > 0:
			var add := mini(lack, budget)
			reinf[cap] = add
			budget -= add
			avail[cap] = int(avail[cap]) + add
	# ── ② 공격: 이웃 목표마다 가치 ÷ 필요 병사로 줄 세우고, 이웃한 내 땅들에서 모아 친다 ──
	var targets := {}
	for i in mine:
		for j in rules.nodes[i]["adj"]:
			if rules.nodes[j]["owner"] != me:
				targets[j] = true
	var cands := []
	for j in targets:
		var nd: Dictionary = rules.nodes[j]
		var est := _est(rules, j)
		if nd["owner"] == foe:
			est += foe_income * int(level["predict"]) / 200
		var need: int = (est * rules.defense(j) + 99) / 100 + 1 + int(level["margin"])
		var value: int = int(LandRules.TYPES[nd["kind"]]["income"]) * 10 + 6
		if nd["owner"] == foe:
			value += 10
			if nd["kind"] == "capital":
				value += 300
		if rng.randf() < float(level["blunder"]):
			value = rng.randi_range(1, 40)
		cands.append([value * 1000 / maxi(need, 1), j, need])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var best_raid := [-1, 0]
	var done := 0
	for c in cands:
		if done >= int(level["focus"]):
			break
		var j: int = c[1]
		var need: int = c[2]
		if rng.randf() < float(level["blunder"]):
			need = maxi(1, need * 2 / 3)   # 쉬움: 가끔 모자라게 보냄
		var srcs := []
		for i in rules.nodes[j]["adj"]:
			if rules.nodes[i]["owner"] == me and int(avail.get(i, 0)) > 0:
				srcs.append(i)
		if srcs.is_empty():
			continue
		srcs.sort_custom(func(a, b): return avail[a] > avail[b])
		var have := 0
		for i in srcs:
			have += int(avail[i])
		if have < need:
			if budget >= need - have:
				var add := need - have
				reinf[srcs[0]] = int(reinf.get(srcs[0], 0)) + add
				avail[srcs[0]] = int(avail[srcs[0]]) + add
				budget -= add
				have = need
			else:
				continue
		# 상대 땅이면 가진 만큼 다 보내 확실히, 중립이면 필요한 만큼만
		var goal: int = have if rules.nodes[j]["owner"] == foe else need
		var sent := 0
		for i in srcs:
			if sent >= goal:
				break
			var n := mini(int(avail[i]), goal - sent)
			if n <= 0:
				continue
			o["moves"].append([i, j, n])
			avail[i] = int(avail[i]) - n
			sent += n
			if rules.nodes[j]["owner"] == foe and n > best_raid[1]:
				best_raid = [i, n]
		done += 1
	# ── ③ 남은 증원: 가장 모자란 경계 땅 → 없으면 가장 큰 공격 출발지 ──
	while budget > 0:
		var worst := -1
		var worst_lack := 0
		for i in need_def:
			var have_i: int = int(rules.nodes[i]["troops"]) + int(reinf.get(i, 0))
			for m in o["moves"]:
				if m[0] == i:
					have_i -= int(m[2])
			var lack: int = int(need_def[i]) - have_i
			if lack > worst_lack:
				worst_lack = lack
				worst = i
		if worst == -1:
			worst = best_raid[0] if best_raid[0] != -1 else cap
			reinf[worst] = int(reinf.get(worst, 0)) + budget
			budget = 0
		else:
			var add := mini(worst_lack, budget)
			reinf[worst] = int(reinf.get(worst, 0)) + add
			budget -= add
	for i in reinf:
		o["reinf"].append([i, reinf[i]])
	# ── ④ 작전 카드 ──
	if rules.cards[me]["raid"] and best_raid[0] != -1 and best_raid[1] >= 6:
		o["raid"] = best_raid[0]
	if rules.cards[me]["wall"] and need_def.has(cap) and int(level["predict"]) > 0:
		var cap_have: int = int(rules.nodes[cap]["troops"]) + int(reinf.get(cap, 0))
		if int(need_def[cap]) > cap_have:
			o["wall"] = cap
	if rules.cards[me]["scout"] and rules.round_no >= 4 and rng.randf() < 0.3:
		o["scout"] = true
	return o
