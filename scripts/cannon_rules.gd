# 💥 포탄 언덕: 규칙과 물리 (화면 없음).
# 지형은 x(0~W)마다 땅 높이(위에서부터 잰 y, 클수록 아래)를 담은 배열이다.
# 포탄은 중력과 바람을 받아 날아가고, 땅이나 대포에 닿으면 터져서 땅을 둥글게 파고 둘레에 피해를 준다.
#
# 흐름: setup → (차례인 사람) fire() → 매 프레임 step() → 포탄이 다 터지면 _settle()이 떨어짐·탈락·다음 차례를 정함
# events: fire, explode, damage, dead, turn, end (화면·소리용, 화면이 꺼내 쓰고 비운다)
class_name CannonRules
extends RefCounted

const W := 720
const H := 960
const GRAVITY := 620.0
const MAX_SPEED := 940.0        # 힘 100%일 때 포탄 속도
const WIND_MAX := 150.0         # 바람 (옆으로 미는 가속도)
const TANK_R := 20.0
const HP := 100
const MOVE_FUEL := 70.0         # 한 차례에 움직일 수 있는 거리
const TURN_TIME := 20.0
const MAX_TURNS := 30
const DT := 1.0 / 120.0
const FALL_SAFE := 40.0         # 이보다 높이 떨어지면 다침
const WEAPONS := {
	"shell": {"icon": "💣", "name": "포탄", "radius": 30.0, "dmg": 34, "count": -1},
	"big": {"icon": "💥", "name": "큰 폭탄", "radius": 56.0, "dmg": 55, "count": 1},
	"triple": {"icon": "🎆", "name": "세 갈래", "radius": 24.0, "dmg": 22, "count": 2, "spread": 7.0},
}
const WEAPON_ORDER := ["shell", "big", "triple"]
const COLORS := [Color("#ff5a6e"), Color("#3d8bff"), Color("#2fcf7f"), Color("#ffb627")]
const ANIMALS := ["🐱", "🐶", "🐸", "🐥"]

var players := 2
var heights := PackedFloat32Array()
var tanks: Array = []           # {x, y, hp, alive, ammo:{big, triple}, angle}
var turn := 0
var turn_count := 0
var wind := 0.0
var winner := -1                # -2 = 무승부
var flying := false
var shells: Array = []          # {pos, vel, weapon, alive}
var start_x := 0.0              # 이번 차례 시작 자리 (이동 거리 제한)
var events: Array = []
var rng := RandomNumberGenerator.new()
var _acc := 0.0


func setup(n: int, seed_value: int) -> void:
	players = clampi(n, 2, 4)
	rng.seed = seed_value
	# 언덕: 사인 물결 세 개를 겹침
	heights = PackedFloat32Array()
	heights.resize(W)
	var waves := []
	for k in range(3):
		waves.append([rng.randf_range(0.004, 0.02) * (k + 1), rng.randf_range(0, TAU), rng.randf_range(30, 110) / (k + 1)])
	for x in range(W):
		var y := H * 0.62
		for wv in waves:
			y += sin(x * wv[0] + wv[1]) * wv[2]
		heights[x] = clampf(y, H * 0.36, H * 0.86)
	# 대포 자리: 고르게 벌려 놓고 발밑을 평평하게
	tanks = []
	var order := range(players)
	for k in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t = order[k]
		order[k] = order[j]
		order[j] = t
	var xs := []
	for k in range(players):
		xs.append(W * (k + 0.5) / players + rng.randf_range(-20, 20))
	for seat in range(players):
		var x: float = xs[order[seat]]
		_flatten(x, 24)
		tanks.append({"x": x, "y": surface(x), "hp": HP, "alive": true, "ammo": {"big": 1, "triple": 2},
				"angle": 60.0 if x < W / 2.0 else 120.0})
	turn = rng.randi_range(0, players - 1)
	turn_count = 0
	winner = -1
	flying = false
	shells = []
	events = []
	_begin_turn()


func _flatten(cx: float, r: int) -> void:
	var lo := clampi(int(cx) - r, 0, W - 1)
	var hi := clampi(int(cx) + r, 0, W - 1)
	var avg := 0.0
	for x in range(lo, hi + 1):
		avg += heights[x]
	avg /= (hi - lo + 1)
	for x in range(lo, hi + 1):
		heights[x] = avg


func surface(x: float) -> float:
	return heights[clampi(int(x), 0, W - 1)]


func alive_count() -> int:
	var n := 0
	for t in tanks:
		if t["alive"]:
			n += 1
	return n


func _begin_turn() -> void:
	wind = snappedf(rng.randf_range(-WIND_MAX, WIND_MAX), 10.0)
	start_x = tanks[turn]["x"]
	events.append({"t": "turn", "seat": turn, "wind": wind})


# 차례 중 이동 (화면에서 ◀ ▶). 이번 차례 시작 자리에서 MOVE_FUEL 안쪽만
func move(seat: int, dx: float) -> void:
	if flying or winner != -1 or seat != turn:
		return
	var t: Dictionary = tanks[seat]
	t["x"] = clampf(t["x"] + dx, maxf(TANK_R, start_x - MOVE_FUEL), minf(W - TANK_R, start_x + MOVE_FUEL))
	t["y"] = surface(t["x"])


func fuel_left(seat: int) -> float:
	return MOVE_FUEL - absf(tanks[seat]["x"] - start_x)


func ammo(seat: int, weapon: String) -> int:
	var c: int = WEAPONS[weapon]["count"]
	return 999 if c < 0 else int(tanks[seat]["ammo"].get(weapon, 0))


# 포구 자리 (대포 몸통 위에서 각도 방향으로 조금 나간 곳)
func muzzle(seat: int, angle_deg: float) -> Vector2:
	var t: Dictionary = tanks[seat]
	var a := deg_to_rad(angle_deg)
	return Vector2(t["x"], t["y"] - 16.0) + Vector2(cos(a), -sin(a)) * 26.0


# 쏘기. angle: 0 = 오른쪽, 90 = 위, 180 = 왼쪽. power: 0~1. x: 이동한 자리
func fire(seat: int, weapon: String, angle_deg: float, power: float, x: float) -> bool:
	if flying or winner != -1 or seat != turn or not WEAPONS.has(weapon) or ammo(seat, weapon) <= 0:
		return false
	var t: Dictionary = tanks[seat]
	t["x"] = clampf(x, maxf(TANK_R, start_x - MOVE_FUEL), minf(W - TANK_R, start_x + MOVE_FUEL))
	t["y"] = surface(t["x"])
	angle_deg = clampf(angle_deg, 0.0, 180.0)
	power = clampf(power, 0.05, 1.0)
	t["angle"] = angle_deg
	if WEAPONS[weapon]["count"] > 0:
		t["ammo"][weapon] = int(t["ammo"][weapon]) - 1
	var angles := [angle_deg]
	if weapon == "triple":
		var s: float = WEAPONS["triple"]["spread"]
		angles = [angle_deg - s, angle_deg, angle_deg + s]
	shells = []
	for a in angles:
		var r := deg_to_rad(a)
		shells.append({"pos": muzzle(seat, angle_deg), "vel": Vector2(cos(r), -sin(r)) * power * MAX_SPEED, "weapon": weapon, "alive": true})
	flying = true
	_acc = 0.0
	events.append({"t": "fire", "seat": seat, "weapon": weapon, "angle": angle_deg, "power": power, "x": t["x"]})
	return true


# 시간 초과: 쏘지 않고 넘김
func skip_turn() -> void:
	if flying or winner != -1:
		return
	_settle()


func step(delta: float) -> void:
	if not flying:
		return
	_acc += minf(delta, 0.1)
	while _acc >= DT and flying:
		_acc -= DT
		_substep()


func _substep() -> void:
	var any := false
	for s in shells:
		if not s["alive"]:
			continue
		any = true
		s["vel"].x += wind * DT
		s["vel"].y += GRAVITY * DT
		s["pos"] += s["vel"] * DT
		var p: Vector2 = s["pos"]
		if p.x < -20.0 or p.x > W + 20.0 or p.y > H + 20.0:
			s["alive"] = false
			events.append({"t": "miss", "pos": p})
			continue
		var hit := p.x >= 0.0 and p.x < W and p.y >= surface(p.x)
		for t in tanks:
			if t["alive"] and p.distance_to(Vector2(t["x"], t["y"] - 10.0)) < TANK_R:
				hit = true
		if hit:
			s["alive"] = false
			_explode(p, s["weapon"])
	if not any:
		_settle()


func _explode(p: Vector2, weapon: String) -> void:
	var w: Dictionary = WEAPONS[weapon]
	var r: float = w["radius"]
	# 땅 파기
	for x in range(maxi(0, int(p.x - r)), mini(W, int(p.x + r) + 1)):
		var dx := x - p.x
		var dy := sqrt(maxf(0.0, r * r - dx * dx))
		var bottom := minf(p.y + dy, H - 4.0)
		if heights[x] < bottom:
			heights[x] = bottom
	events.append({"t": "explode", "pos": p, "r": r, "weapon": weapon})
	# 피해: 가운데일수록 크게 (끝에서도 30%)
	for seat in range(tanks.size()):
		var t: Dictionary = tanks[seat]
		if not t["alive"]:
			continue
		var d := p.distance_to(Vector2(t["x"], t["y"] - 10.0))
		if d >= r + TANK_R:
			continue
		var k := 1.0 - d / (r + TANK_R)
		var dmg := int(round(float(w["dmg"]) * (0.3 + 0.7 * k)))
		t["hp"] = maxi(0, int(t["hp"]) - dmg)
		events.append({"t": "damage", "seat": seat, "amount": dmg, "pos": Vector2(t["x"], t["y"] - 30.0)})


# 포탄이 다 끝남: 대포가 땅으로 떨어지고, 탈락을 정하고, 다음 차례
func _settle() -> void:
	flying = false
	shells = []
	for seat in range(tanks.size()):
		var t: Dictionary = tanks[seat]
		if not t["alive"]:
			continue
		var ground := surface(t["x"])
		var drop: float = ground - t["y"]
		t["y"] = ground
		if drop > FALL_SAFE:
			var dmg := int((drop - FALL_SAFE) / 5.0)
			if dmg > 0:
				t["hp"] = maxi(0, int(t["hp"]) - dmg)
				events.append({"t": "damage", "seat": seat, "amount": dmg, "pos": Vector2(t["x"], t["y"] - 30.0), "fall": true})
	for seat in range(tanks.size()):
		var t: Dictionary = tanks[seat]
		if t["alive"] and int(t["hp"]) <= 0:
			t["alive"] = false
			events.append({"t": "dead", "seat": seat})
	turn_count += 1
	var left := []
	for seat in range(tanks.size()):
		if tanks[seat]["alive"]:
			left.append(seat)
	if left.size() <= 1:
		_end(left[0] if left.size() == 1 else -2)
		return
	if turn_count >= MAX_TURNS:
		left.sort_custom(func(a, b): return tanks[a]["hp"] > tanks[b]["hp"])
		_end(-2 if tanks[left[0]]["hp"] == tanks[left[1]]["hp"] else left[0])
		return
	for k in range(1, players + 1):
		var s := (turn + k) % players
		if tanks[s]["alive"]:
			turn = s
			break
	_begin_turn()


func _end(w: int) -> void:
	winner = w
	events.append({"t": "end", "winner": w})


# 사람이 나감: 대포를 없애고, 차례였으면 넘김
func remove_seat(seat: int) -> void:
	var t: Dictionary = tanks[seat]
	if not t["alive"]:
		return
	t["hp"] = 0
	if flying:
		return
	if seat == turn:
		_settle()
	else:
		_check_left()


func _check_left() -> void:
	for seat in range(tanks.size()):
		if tanks[seat]["alive"] and int(tanks[seat]["hp"]) <= 0:
			tanks[seat]["alive"] = false
			events.append({"t": "dead", "seat": seat})
	if alive_count() <= 1:
		for seat in range(tanks.size()):
			if tanks[seat]["alive"]:
				_end(seat)
				return
		_end(-2)


# ─── 연결: 방장이 정답 상태를 보냄 ───

func snapshot() -> Dictionary:
	var tl := []
	for t in tanks:
		tl.append([t["x"], t["y"], t["hp"], t["alive"], t["ammo"]["big"], t["ammo"]["triple"], t["angle"]])
	return {"h": heights, "tanks": tl, "turn": turn, "turn_count": turn_count, "wind": wind, "winner": winner, "start_x": start_x}


func apply_snapshot(d: Dictionary) -> void:
	var h: PackedFloat32Array = d["h"]
	if h.size() == W:
		heights = h
	var tl: Array = d["tanks"]
	for k in range(mini(tl.size(), tanks.size())):
		var e: Array = tl[k]
		tanks[k] = {"x": float(e[0]), "y": float(e[1]), "hp": int(e[2]), "alive": bool(e[3]),
				"ammo": {"big": int(e[4]), "triple": int(e[5])}, "angle": float(e[6])}
	turn = int(d["turn"])
	turn_count = int(d["turn_count"])
	wind = float(d["wind"])
	winner = int(d["winner"])
	start_x = float(d.get("start_x", tanks[turn]["x"]))
	flying = false
	shells = []


# AI·조준선용: 이 속도로 쏘면 어디에 떨어지는지 (상태는 바꾸지 않음). 떨어진 자리, 판 밖이면 null
func trace(from: Vector2, vel: Vector2, skip_seat: int, max_steps := 900):
	var p := from
	var v := vel
	for i in range(max_steps):
		v.x += wind * DT * 2.0
		v.y += GRAVITY * DT * 2.0
		p += v * DT * 2.0
		if p.x < -20.0 or p.x > W + 20.0 or p.y > H + 20.0:
			return null
		if p.x >= 0.0 and p.x < W and p.y >= surface(p.x):
			return p
		for s in range(tanks.size()):
			var t: Dictionary = tanks[s]
			if s != skip_seat and t["alive"] and p.distance_to(Vector2(t["x"], t["y"] - 10.0)) < TANK_R:
				return p
	return null
