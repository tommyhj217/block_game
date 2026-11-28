# ⚔️ 왕국 대전: 혼자 하기 상대(AI).
# 잠깐씩(think 간격) 판을 보고 ① 막기 → ② 뭉친 적에게 마법 → ③ 공격 순서로 할 일을 하나 고른다.
# 계산은 "AI가 아래쪽에 있다"고 생각하는 자리(로컬 좌표)에서 하고, 카드를 놓을 때만 실제 자리로 바꾼다.
class_name KingdomAI
extends RefCounted

var side := 1
var level: Dictionary = KingdomCards.AI_LEVELS[1]
var rng := RandomNumberGenerator.new()
var _wait := 2.0
var _support_lane := -1   # 방금 탱커를 보낸 길 (뒤따라 지원 병사를 붙이려고)

# 상황별로 좋은 카드 (앞에 있을수록 먼저 고름)
const COUNTERS := {
	"swarm": ["arrows", "wizard", "dragon", "fireball", "knight"],
	"air": ["archers", "tower", "wizard", "bats", "dragon", "arrows"],
	"buildings": ["skeletons", "tower", "bats", "knight", "bear"],
	"tank": ["skeletons", "bats", "knight", "bear", "tower"],
	"normal": ["knight", "bear", "archers", "skeletons", "wizard", "dragon", "bats"],
}
const TANKS := ["golem", "bear", "rhino", "knight"]
const RANGED := ["archers", "wizard", "dragon"]


func setup(ai_side: int, level_index: int, seed_value: int) -> void:
	side = ai_side
	level = KingdomCards.AI_LEVELS[clampi(level_index, 0, KingdomCards.AI_LEVELS.size() - 1)]
	rng.seed = seed_value
	_wait = 2.5   # 시작하자마자 놓지 않게


# AI가 고를 덱 (난수로 셋 중 하나)
func pick_deck() -> Array:
	return KingdomCards.AI_DECKS[rng.randi_range(0, KingdomCards.AI_DECKS.size() - 1)].duplicate()


# 매 계산 걸음마다 부른다
func think(sim: KingdomSim, dt: float) -> void:
	if sim.winner != -1:
		return
	_wait -= dt
	if _wait > 0.0:
		return
	_wait = rng.randf_range(level["think"][0], level["think"][1])
	if _defend(sim):
		return
	if _spell(sim):
		return
	if _support(sim):
		return
	_push(sim)


# ─── 도우미 ───

func _local(p: Vector2) -> Vector2:
	return KingdomCards.for_side(p, side)


func _slot_of(sim: KingdomSim, card_id: String) -> int:
	return sim.hands[side].find(card_id)


func _affordable(sim: KingdomSim, card_id: String) -> bool:
	return _slot_of(sim, card_id) != -1 and sim.mana[side] >= KingdomCards.CARDS[card_id]["cost"]


# 로컬 자리에 카드를 놓는다
func _play(sim: KingdomSim, card_id: String, local_pos: Vector2) -> bool:
	var slot := _slot_of(sim, card_id)
	if slot == -1:
		return false
	return sim.play(side, slot, KingdomCards.for_side(local_pos, side))


# 목록에서 손에 있고 마나가 되는 첫 카드 (smart 확률로 목록 순서를 따르고, 아니면 아무 병사나)
func _choose(sim: KingdomSim, wanted: Array) -> String:
	if rng.randf() < float(level["smart"]):
		for id in wanted:
			if _affordable(sim, id):
				return id
		return ""
	var any := []
	for id in sim.hands[side]:
		if KingdomCards.CARDS[id]["kind"] != "spell" and _affordable(sim, id):
			any.append(id)
	return any[rng.randi_range(0, any.size() - 1)] if not any.is_empty() else ""


# ─── ① 막기 ───

func _defend(sim: KingdomSim) -> bool:
	# 내 땅 가까이 온 적들 중 가장 깊이 들어온 것
	var threat: KingdomSim.Unit = null
	for u in sim.units:
		if u.side == side or u.tower != "" or u.building:
			continue
		var lp := _local(u.pos)
		if lp.y < float(level["defend_from"]):
			continue
		if threat == null or lp.y > _local(threat.pos).y:
			threat = u
	if threat == null:
		return false
	var tp := _local(threat.pos)
	# 그 둘레의 적과 내 편 힘 비교
	var enemy_hp := 0.0
	var small := 0
	var any_air := false
	var any_buildings := false
	for u in sim.units:
		if u.tower != "" or u.pos.distance_to(threat.pos) > 3.0:
			continue
		if u.side != side:
			enemy_hp += u.hp
			if u.max_hp < 300.0:
				small += 1
			any_air = any_air or u.air
			any_buildings = any_buildings or u.targets == "buildings"
	var mine_hp := 0.0
	for u in sim.units:
		if u.side == side and u.tower == "" and u.pos.distance_to(threat.pos) < 4.5:
			mine_hp += u.hp
	if mine_hp >= enemy_hp * 0.8:
		return false   # 이미 막고 있음
	var kind := "normal"
	if small >= 3:
		kind = "swarm"
	elif any_air:
		kind = "air"
	elif any_buildings:
		kind = "buildings"
	elif enemy_hp > 1500.0:
		kind = "tank"
	var card_id := _choose(sim, COUNTERS[kind])
	if card_id == "":
		return true   # 마나를 모으며 기다림
	var c: Dictionary = KingdomCards.CARDS[card_id]
	var place := tp
	if c["kind"] == "spell":
		place = tp + Vector2(0, 0.8)          # 조금 앞을 노림 (적이 다가오니까)
	elif card_id == "tower":
		place = Vector2(KingdomCards.W / 2.0, 19.8)   # 가운데: 성만 노리는 병사를 끌어당김
	elif RANGED.has(card_id):
		place = Vector2(tp.x, tp.y + 4.0)     # 원거리는 뒤에서
	else:
		place = Vector2(tp.x, tp.y + 2.2)     # 근접은 바로 앞을 막음
	return _play(sim, card_id, place)


# ─── ② 뭉친 적에게 마법 ───

func _spell(sim: KingdomSim) -> bool:
	for spell_id in ["fireball", "arrows"]:
		if not _affordable(sim, spell_id):
			continue
		var c: Dictionary = KingdomCards.CARDS[spell_id]
		var r: float = c["radius"] - 0.4
		var best_value := 0.0
		var best_pos := Vector2.ZERO
		for u in sim.units:
			if u.side == side or u.tower != "" or u.building:
				continue
			var value := 0.0
			for v in sim.units:
				if v.side == side or v.tower != "" or v.pos.distance_to(u.pos) > r:
					continue
				var vc: Dictionary = KingdomCards.CARDS.get(v.card, {})
				if vc.is_empty():
					continue
				# 마법을 버틸 만큼 튼튼하면 값어치를 적게 친다
				var share: float = float(vc["cost"]) / float(vc.get("count", 1))
				value += share * clampf(c["dmg"] / v.hp, 0.0, 1.0)
			if value > best_value:
				best_value = value
				best_pos = u.pos
		if best_value >= float(c["cost"]) + 0.5 and rng.randf() < float(level["smart"]) + 0.2:
			var lp := _local(best_pos)
			return _play(sim, spell_id, lp + Vector2(0, 0.5))
	return false


# ─── ③ 공격 ───

func _push(sim: KingdomSim) -> void:
	var full: bool = sim.mana[side] >= KingdomCards.MANA_MAX - 0.2
	if sim.mana[side] < float(level["push"]) and not full:
		return
	# 약한 쪽 길 (적 작은 성 체력이 낮은 쪽)
	var lane := rng.randi_range(0, 1)
	var low := INF
	for u in sim.units:
		if u.side != side and u.tower == "princess":
			var l := 0 if _local(u.pos).x < KingdomCards.W / 2.0 else 1
			if u.hp < low:
				low = u.hp
				lane = l
	var bx: float = KingdomCards.BRIDGES[lane]
	var tank := _choose(sim, TANKS)
	if tank != "":
		var y := 25.0 if tank == "golem" else 16.2   # 느린 거인은 뒤에서 출발 (마나를 모을 시간)
		_play(sim, tank, Vector2(bx, y))
		_support_lane = lane
		return
	if full:
		# 마나가 넘치면 아무 병사나 다리 앞에
		var any := _choose(sim, ["archers", "knight", "skeletons", "bats", "wizard", "dragon", "bear"])
		if any != "":
			_play(sim, any, Vector2(bx, 17.0))


# 탱커가 앞장서 가면 그 뒤에 원거리·무리 병사를 붙인다
func _support(sim: KingdomSim) -> bool:
	if _support_lane == -1:
		return false
	var lead: KingdomSim.Unit = null
	for u in sim.units:
		if u.side == side and TANKS.has(u.card):
			lead = u
	if lead == null:
		_support_lane = -1
		return false
	var lp := _local(lead.pos)
	if lp.y > 18.0:
		return false   # 아직 뒤에 있음
	var card_id := _choose(sim, ["wizard", "archers", "dragon", "skeletons", "bats", "knight"])
	if card_id == "" or KingdomCards.CARDS[card_id]["kind"] == "spell":
		return false
	_support_lane = -1
	return _play(sim, card_id, Vector2(lp.x, maxf(lp.y + 2.0, 15.6)))
