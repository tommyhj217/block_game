# ⚔️ 왕국 대전: 경기 규칙 계산만 하는 곳 (화면 없음).
# 방장 폰(대결)이나 내 폰(혼자 하기)에서만 돌린다. 손님 폰은 방장이 보내 주는 모습을 그리기만 한다.
#
# 쓰는 법
#   var sim := KingdomSim.new()
#   sim.setup(씨앗, 편0 덱, 편1 덱)
#   매 TICK(0.05초)마다 sim.step()
#   카드 놓기: sim.play(편, 손 칸 번호, 자리)
#   sim.events: 이번에 생긴 일 목록 (맞음, 쓰러짐, 성 부서짐…). 화면이 꺼내 쓰고 비운다.
#
# 좌표는 칸 단위(KingdomCards.W × H). 편 0은 아래쪽, 편 1은 위쪽.
class_name KingdomSim
extends RefCounted


# 병사·건물·성 하나. (class 안의 class: Python의 중첩 클래스와 같다)
class Unit:
	var id := 0
	var card := ""          # 카드 이름표. 성은 "king"(큰 성) / "princess"(작은 성)
	var side := 0           # 0 = 아래 편, 1 = 위 편
	var pos := Vector2.ZERO
	var hp := 0.0
	var max_hp := 0.0
	var radius := 0.5
	var speed := 0.0
	var reach := 0.7        # 사거리 (range는 GDScript 함수 이름이라 reach로 씀)
	var dmg := 0.0
	var hit := 1.0          # 공격 간격(초)
	var cooldown := 0.0     # 다음 공격까지 남은 시간
	var mass := 1.0
	var air := false
	var targets := "ground"
	var splash := 0.0
	var proj := ""          # 날리는 것. ""면 근접
	var building := false   # 건물(성 포함)인지: 움직이지 않고, 성만 노리는 병사의 목표가 됨
	var tower := ""         # "", "king", "princess"
	var decay := 0.0        # 건물이 1초마다 잃는 체력
	var deploy := 0.0       # 남은 준비 시간
	var frozen := 0.0       # 남은 얼음 시간
	var target := -1        # 노리는 상대 아이디
	var awake := true       # 큰 성은 처음엔 잠들어 있음
	var attacking := false  # 사거리 안에서 공격 중
	var facing := 1.0       # 1 = 오른쪽을 봄, -1 = 왼쪽
	var swing := 0          # 공격할 때마다 1씩 늘어남 (화면에서 찌르기 연출용)


var time := 0.0                  # 흐른 경기 시간(초)
var overtime := false            # 연장전인지
var winner := -1                 # -1 = 아직, 0/1 = 이긴 편, 2 = 무승부
var mana := [KingdomCards.MANA_START, KingdomCards.MANA_START]
var crowns := [0, 0]             # 편마다 딴 👑 수
var hands := [[], []]            # 편마다 손에 든 카드 4장
var queues := [[], []]           # 편마다 다음에 들어올 카드 줄 (맨 앞 = 다음 카드)
var units: Array = []            # 살아 있는 Unit들
var projectiles: Array = []      # 날아가는 것들 {kind, pos, tid, tpos, speed, dmg, splash, side, tg}
var pending_spells: Array = []   # 날아가는 중인 마법 {side, card, pos, at}
var events: Array = []           # 이번에 생긴 일 (화면·소리용)
var stats := [{"cards": 0, "tower_dmg": 0.0}, {"cards": 0, "tower_dmg": 0.0}]
var rng := RandomNumberGenerator.new()
var _next_id := 1
var _by_id := {}                 # 아이디 → Unit (빨리 찾기)
var _double_told := false


# ═══════════════ 준비 ═══════════════

func setup(seed_value: int, deck0: Array, deck1: Array) -> void:
	rng.seed = seed_value
	var decks := [deck0.duplicate(), deck1.duplicate()]
	for side in range(2):
		if not KingdomCards.valid_deck(decks[side]):
			decks[side] = KingdomCards.DEFAULT_DECK.duplicate()
		# 덱을 섞어서 앞 4장은 손, 나머지는 다음 카드 줄
		var d: Array = decks[side]
		for k in range(d.size() - 1, 0, -1):
			var j := rng.randi_range(0, k)
			var t = d[k]
			d[k] = d[j]
			d[j] = t
		hands[side] = d.slice(0, KingdomCards.HAND_SIZE)
		queues[side] = d.slice(KingdomCards.HAND_SIZE)
		# 성 세 개
		_add_tower(side, "king", KingdomCards.for_side(KingdomCards.KING_POS, side), KingdomCards.KING)
		for p in KingdomCards.PRINCESS_POS:
			_add_tower(side, "princess", KingdomCards.for_side(p, side), KingdomCards.PRINCESS)


func _add_tower(side: int, kind: String, p: Vector2, info: Dictionary) -> void:
	var u := Unit.new()
	u.card = kind
	u.tower = kind
	u.side = side
	u.pos = p
	u.hp = info["hp"]
	u.max_hp = info["hp"]
	u.dmg = info["dmg"]
	u.hit = info["hit"]
	u.reach = info["range"]
	u.radius = info["radius"]
	u.mass = 999.0
	u.building = true
	u.targets = "any"
	u.proj = "ball" if kind == "king" else "arrow"
	u.awake = kind != "king"
	_add(u)


func _add(u: Unit) -> void:
	u.id = _next_id
	_next_id += 1
	units.append(u)
	_by_id[u.id] = u


func get_unit(id: int) -> Unit:
	return _by_id.get(id, null)


# 다음 카드 (손 칸이 비면 들어올 카드)
func next_card(side: int) -> String:
	return queues[side][0] if not queues[side].is_empty() else ""


# 남은 시간(초). 연장전이면 연장전 남은 시간
func time_left() -> float:
	if overtime:
		return maxf(0.0, KingdomCards.MATCH_TIME + KingdomCards.OVERTIME - time)
	return maxf(0.0, KingdomCards.MATCH_TIME - time)


func mana_rate() -> float:
	var double := time >= KingdomCards.DOUBLE_AT
	return KingdomCards.MANA_PER_SEC * (2.0 if double else 1.0)


# ═══════════════ 카드 놓기 ═══════════════

# 이 편이 병사를 놓을 수 있는 네모들 (내 땅 + 상대 작은 성을 부순 쪽의 앞마당)
func deploy_rects(side: int) -> Array:
	return rects_for(side, [_princess_down(1 - side, 0), _princess_down(1 - side, 1)])


# static: 시뮬레이션 없이도 부를 수 있는 함수 (손님 폰이 받은 모습만으로 계산할 때 씀)
# enemy_down: [판 왼쪽 상대 작은 성이 부서졌나, 오른쪽이 부서졌나]
static func rects_for(side: int, enemy_down: Array) -> Array:
	var m := KingdomCards.DEPLOY_MARGIN
	var w := KingdomCards.W
	var rects := []
	if side == 0:
		rects.append(Rect2(m, KingdomCards.RIVER_BOTTOM + 0.3, w - 2 * m, KingdomCards.H - m - KingdomCards.RIVER_BOTTOM - 0.3))
	else:
		rects.append(Rect2(m, m, w - 2 * m, KingdomCards.RIVER_TOP - 0.3 - m))
	for lane in range(2):
		if not enemy_down[lane]:
			continue
		var x0 := m if lane == 0 else w / 2.0 + 0.1
		var width := w / 2.0 - 0.1 - m
		if side == 0:
			rects.append(Rect2(x0, KingdomCards.RIVER_TOP - 5.0, width, 5.0 - 0.3))
		else:
			rects.append(Rect2(x0, KingdomCards.RIVER_BOTTOM + 0.3, width, 5.0 - 0.3))
	return rects


# 편(side)의 lane쪽 (0 = 판 왼쪽 x<9, 1 = 오른쪽) 작은 성이 부서졌는지
func _princess_down(side: int, lane: int) -> bool:
	for u in units:
		if u.tower == "princess" and u.side == side and (0 if u.pos.x < KingdomCards.W / 2.0 else 1) == lane:
			return false
	return true


func can_deploy_at(side: int, card_id: String, p: Vector2) -> bool:
	if KingdomCards.CARDS[card_id]["kind"] == "spell":
		return Rect2(0, 0, KingdomCards.W, KingdomCards.H).has_point(p)
	for r in deploy_rects(side):
		if r.grow(0.001).has_point(p):
			return true
	return false


# 놓을 수 없는 자리면 가장 가까운 놓을 수 있는 자리로 옮긴다
func clamp_deploy(side: int, card_id: String, p: Vector2) -> Vector2:
	if KingdomCards.CARDS[card_id]["kind"] == "spell":
		return Vector2(clampf(p.x, 0.0, KingdomCards.W), clampf(p.y, 0.0, KingdomCards.H))
	var best := p
	var best_d := INF
	for r in deploy_rects(side):
		var q := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
		var d := q.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = q
	return best


# 카드를 놓는다. 마나가 모자라거나 경기가 끝났으면 false.
func play(side: int, slot: int, p: Vector2) -> bool:
	if winner != -1 or slot < 0 or slot >= hands[side].size():
		return false
	var card_id: String = hands[side][slot]
	var c: Dictionary = KingdomCards.CARDS[card_id]
	if mana[side] < c["cost"]:
		return false
	p = clamp_deploy(side, card_id, p)
	mana[side] -= c["cost"]
	# 쓴 카드는 줄 맨 뒤로, 줄 맨 앞 카드가 손으로
	hands[side][slot] = queues[side].pop_front()
	queues[side].append(card_id)
	stats[side]["cards"] += 1
	events.append({"t": "play", "side": side, "card": card_id, "pos": p})
	match c["kind"]:
		"spell":
			_cast(side, card_id, p)
		_:
			_spawn(side, card_id, p)
	return true


func _spawn(side: int, card_id: String, p: Vector2) -> void:
	var c: Dictionary = KingdomCards.CARDS[card_id]
	var n: int = c["count"]
	for k in range(n):
		var off := Vector2.ZERO
		if n == 2:
			off = Vector2(-0.6 if k == 0 else 0.6, 0.0)
		elif n > 2:
			var a := TAU * k / n
			off = Vector2(cos(a), sin(a)) * 0.75
		var u := Unit.new()
		u.card = card_id
		u.side = side
		u.pos = p + off
		u.hp = c["hp"]
		u.max_hp = c["hp"]
		u.dmg = c["dmg"]
		u.hit = c["hit"]
		u.reach = c["range"]
		u.speed = c["speed"]
		u.radius = c["radius"]
		u.mass = c["mass"]
		u.air = c["air"]
		u.targets = c["targets"]
		u.splash = c["splash"]
		u.proj = c["proj"]
		u.building = c["kind"] == "building"
		if u.building:
			u.decay = u.max_hp / float(c.get("life", 30.0))
		u.deploy = KingdomCards.DEPLOY_TIME
		u.facing = 1.0 if side == 0 else -1.0
		_add(u)
		_keep_inside(u)


func _cast(side: int, card_id: String, p: Vector2) -> void:
	var c: Dictionary = KingdomCards.CARDS[card_id]
	var travel: float = c["travel"]
	var from := KingdomCards.for_side(KingdomCards.KING_POS, side)
	events.append({"t": "cast", "side": side, "card": card_id, "from": from, "pos": p, "travel": travel})
	if travel <= 0.0:
		_spell_land(side, card_id, p)
	else:
		pending_spells.append({"side": side, "card": card_id, "pos": p, "at": time + travel})


func _spell_land(side: int, card_id: String, p: Vector2) -> void:
	var c: Dictionary = KingdomCards.CARDS[card_id]
	var r: float = c["radius"]
	events.append({"t": "spell", "side": side, "card": card_id, "pos": p, "r": r})
	for u in units.duplicate():
		if u.side == side or u.hp <= 0.0:
			continue
		if u.pos.distance_to(p) > r + u.radius:
			continue
		var amount: float = c["dmg"]
		if u.tower != "":
			amount *= KingdomCards.SPELL_TOWER_RATE
		_damage(u, amount, side)
		if c["freeze"] > 0.0:
			u.frozen = maxf(u.frozen, c["freeze"])


# ═══════════════ 한 걸음 ═══════════════

func step() -> void:
	if winner != -1:
		return
	var dt := KingdomCards.TICK
	time += dt
	for side in range(2):
		mana[side] = minf(KingdomCards.MANA_MAX, mana[side] + mana_rate() * dt)
	if not _double_told and time >= KingdomCards.DOUBLE_AT:
		_double_told = true
		events.append({"t": "double"})
	# 날아가던 마법이 떨어짐
	for s in pending_spells.duplicate():
		if time >= s["at"]:
			pending_spells.erase(s)
			_spell_land(s["side"], s["card"], s["pos"])
	for u in units.duplicate():
		if u.hp > 0.0:
			_update_unit(u, dt)
	_update_projectiles(dt)
	_separate()
	_remove_dead()
	_check_time()


func _check_time() -> void:
	if winner != -1:
		return
	if not overtime and time >= KingdomCards.MATCH_TIME:
		if crowns[0] != crowns[1]:
			_end(0 if crowns[0] > crowns[1] else 1)
		else:
			overtime = true
			events.append({"t": "overtime"})
	elif overtime and time >= KingdomCards.MATCH_TIME + KingdomCards.OVERTIME:
		# 연장전도 끝: 가장 많이 부서진 성이 있는 편이 진다
		var low := [_lowest_tower(0), _lowest_tower(1)]
		if absf(low[0] - low[1]) < 0.001:
			_end(2)
		else:
			_end(1 if low[1] < low[0] else 0)


func _lowest_tower(side: int) -> float:
	var low := 1.0
	for u in units:
		if u.side == side and u.tower != "":
			low = minf(low, u.hp / u.max_hp)
	return low


func _end(w: int) -> void:
	winner = w
	events.append({"t": "end", "winner": w})


func _update_unit(u: Unit, dt: float) -> void:
	if u.decay > 0.0:
		u.hp -= u.decay * dt
	if u.deploy > 0.0:
		u.deploy -= dt
		return
	if u.frozen > 0.0:
		u.frozen -= dt
		return
	if not u.awake:
		return
	u.cooldown = maxf(0.0, u.cooldown - dt)
	# 지금 목표가 없어졌거나 사거리 밖이면 다시 고른다
	var t: Unit = get_unit(u.target)
	if t == null or t.hp <= 0.0 or not _can_hit(u, t):
		t = null
	if t == null or not _in_range(u, t):
		var best := _find_target(u)
		if best != null:
			t = best
		u.target = t.id if t != null else -1
	if t == null:
		u.attacking = false
		return
	if _in_range(u, t):
		if not u.attacking:
			u.attacking = true
			u.cooldown = maxf(u.cooldown, u.hit * 0.35)   # 처음 닿으면 살짝 뜸을 들인 뒤 공격
		if absf(t.pos.x - u.pos.x) > 0.05:
			u.facing = signf(t.pos.x - u.pos.x)
		if u.cooldown <= 0.0:
			u.cooldown = u.hit
			_attack(u, t)
		return
	u.attacking = false
	if u.speed <= 0.0:
		return
	var goal := _waypoint(u, t.pos)
	var dir := goal - u.pos
	if dir.length() > 0.001:
		dir = dir.normalized()
		u.pos += dir * u.speed * dt
		if absf(dir.x) > 0.2:
			u.facing = signf(dir.x)


func _can_hit(u: Unit, t: Unit) -> bool:
	if t.side == u.side:
		return false
	match u.targets:
		"buildings":
			return t.building
		"ground":
			return not t.air
	return true


func _in_range(u: Unit, t: Unit) -> bool:
	return u.pos.distance_to(t.pos) - t.radius - u.radius <= u.reach


# 목표 고르기
# - 움직이지 않는 것(성·건물): 사거리 안의 가장 가까운 적
# - 병사: 시야 안의 가장 가까운 적. 없으면 가장 가까운 적 성(성만 노리는 병사는 가장 가까운 건물)
func _find_target(u: Unit) -> Unit:
	var best: Unit = null
	var best_d := INF
	var limit := u.reach if u.speed <= 0.0 else KingdomCards.SIGHT
	for t in units:
		if t.hp <= 0.0 or not _can_hit(u, t):
			continue
		var d: float = u.pos.distance_to(t.pos) - t.radius
		if d <= limit + u.radius and d < best_d:
			best_d = d
			best = t
	if best != null or u.speed <= 0.0:
		return best
	# 시야에 아무도 없음 → 성(또는 건물)으로 간다
	for t in units:
		if t.side == u.side or t.hp <= 0.0:
			continue
		if t.tower == "" and not (u.targets == "buildings" and t.building):
			continue
		var d: float = u.pos.distance_to(t.pos)
		if d < best_d:
			best_d = d
			best = t
	return best


# 땅 병사는 강을 다리로만 건넌다. 목표가 강 건너면 가까운 다리 입구 → 건너편 → 목표 순서로 간다.
func _waypoint(u: Unit, goal: Vector2) -> Vector2:
	if u.air:
		return goal
	var mid := (KingdomCards.RIVER_TOP + KingdomCards.RIVER_BOTTOM) / 2.0
	var below := u.pos.y > mid
	if below == (goal.y > mid):
		return goal
	# 다리 고르기: 나와 목표 모두에게 가까운 다리
	var bx: float = KingdomCards.BRIDGES[0]
	var best := INF
	for b in KingdomCards.BRIDGES:
		var cost := absf(u.pos.x - b) + absf(goal.x - b)
		if cost < best:
			best = cost
			bx = b
	var near_edge := KingdomCards.RIVER_BOTTOM + 0.5 if below else KingdomCards.RIVER_TOP - 0.5
	var far_edge := KingdomCards.RIVER_TOP - 0.6 if below else KingdomCards.RIVER_BOTTOM + 0.6
	var on_bridge := absf(u.pos.x - bx) < KingdomCards.BRIDGE_HALF * 0.6
	var in_band := u.pos.y > KingdomCards.RIVER_TOP - 0.7 and u.pos.y < KingdomCards.RIVER_BOTTOM + 0.7
	if on_bridge and in_band:
		return Vector2(bx, far_edge)
	return Vector2(bx, near_edge)


func _attack(u: Unit, t: Unit) -> void:
	u.swing += 1
	if u.proj == "":
		# 근접: 바로 맞음
		_damage(t, u.dmg, u.side)
		return
	var speeds := {"arrow": 14.0, "orb": 9.0, "fire": 8.0, "ball": 11.0}
	projectiles.append({"kind": u.proj, "pos": u.pos, "tid": t.id, "tpos": t.pos,
			"speed": speeds.get(u.proj, 10.0), "dmg": u.dmg, "splash": u.splash, "side": u.side, "tg": u.targets})


func _update_projectiles(dt: float) -> void:
	for p in projectiles.duplicate():
		var t: Unit = get_unit(p["tid"])
		if t != null and t.hp > 0.0:
			p["tpos"] = t.pos   # 살아 있으면 따라간다
		var to: Vector2 = p["tpos"] - p["pos"]
		var stepv: float = p["speed"] * dt
		if to.length() <= stepv:
			projectiles.erase(p)
			_impact(p, t)
		else:
			p["pos"] += to.normalized() * stepv


func _impact(p: Dictionary, t: Unit) -> void:
	if p["splash"] > 0.0:
		events.append({"t": "boom", "pos": p["tpos"], "r": p["splash"], "kind": p["kind"]})
		for u in units.duplicate():
			if u.side == p["side"] or u.hp <= 0.0:
				continue
			if p["tg"] == "ground" and u.air:
				continue
			if u.pos.distance_to(p["tpos"]) <= p["splash"] + u.radius:
				_damage(u, p["dmg"], p["side"])
	elif t != null and t.hp > 0.0:
		_damage(t, p["dmg"], p["side"])


func _damage(t: Unit, amount: float, from_side: int) -> void:
	if t.hp <= 0.0:
		return
	t.hp -= amount
	if t.tower == "king":
		t.awake = true
	if t.tower != "":
		stats[from_side]["tower_dmg"] += amount
	events.append({"t": "hit", "id": t.id, "amt": amount, "pos": t.pos})


# 겹친 병사끼리 무게에 따라 밀어낸다. 땅끼리, 하늘끼리만.
func _separate() -> void:
	var n := units.size()
	for i in range(n):
		var a: Unit = units[i]
		for j in range(i + 1, n):
			var b: Unit = units[j]
			if a.air != b.air or (a.building and b.building):
				continue
			var d := b.pos - a.pos
			var dist := d.length()
			var min_d := a.radius + b.radius
			if dist >= min_d:
				continue
			if dist < 0.001:
				d = Vector2(0.01 * (1 if (a.id + b.id) % 2 == 0 else -1), 0.01)
				dist = d.length()
			var push := (min_d - dist) * 0.5
			var normal := d / dist
			var wa := 0.0 if a.building else (1.0 if b.building else b.mass / (a.mass + b.mass))
			var wb := 0.0 if b.building else (1.0 if a.building else a.mass / (a.mass + b.mass))
			a.pos -= normal * push * wa * 2.0
			b.pos += normal * push * wb * 2.0
	for u in units:
		if not u.building:
			_keep_inside(u)


# 판 밖으로, (땅 병사는) 강으로 나가지 않게
func _keep_inside(u: Unit) -> void:
	u.pos.x = clampf(u.pos.x, u.radius, KingdomCards.W - u.radius)
	u.pos.y = clampf(u.pos.y, u.radius, KingdomCards.H - u.radius)
	if u.air:
		return
	if u.pos.y > KingdomCards.RIVER_TOP and u.pos.y < KingdomCards.RIVER_BOTTOM:
		for b in KingdomCards.BRIDGES:
			if absf(u.pos.x - b) < KingdomCards.BRIDGE_HALF + 0.35:
				u.pos.x = clampf(u.pos.x, b - KingdomCards.BRIDGE_HALF + 0.15, b + KingdomCards.BRIDGE_HALF - 0.15)
				return
		# 다리 밖 강물: 가까운 강가로 밀어냄
		var mid := (KingdomCards.RIVER_TOP + KingdomCards.RIVER_BOTTOM) / 2.0
		u.pos.y = KingdomCards.RIVER_TOP if u.pos.y < mid else KingdomCards.RIVER_BOTTOM


func _remove_dead() -> void:
	var dead := []
	for u in units:
		if u.hp <= 0.0:
			dead.append(u)
	for u in dead:
		units.erase(u)
		_by_id.erase(u.id)
		events.append({"t": "die", "id": u.id, "card": u.card, "pos": u.pos, "side": u.side, "air": u.air})
		if u.tower == "":
			continue
		var enemy: int = 1 - u.side
		if u.tower == "king":
			crowns[enemy] = 3
			events.append({"t": "tower_down", "side": u.side, "kind": "king", "pos": u.pos})
			_end(enemy)
			return
		crowns[enemy] += 1
		events.append({"t": "tower_down", "side": u.side, "kind": "princess", "pos": u.pos})
		# 작은 성이 부서지면 큰 성이 깨어난다
		for k in units:
			if k.side == u.side and k.tower == "king":
				k.awake = true
		if overtime:
			_end(enemy)   # 연장전: 먼저 부수면 승리
			return
