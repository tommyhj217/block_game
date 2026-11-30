# 💥 포탄 언덕: 혼자 하기 상대(AI).
# 바람까지 넣어 각도·힘을 여러 개 미리 쏴 보고(trace), 목표에 가장 가까이 떨어지는 값을 고른다.
# 캐릭터 특별 무기도 쓴다 (저격탄은 바람 없이·빠르게 따로 계산). 세기에 따라 각도·힘이 조금씩 빗나간다.
class_name CannonAI
extends RefCounted

# aim: 각도 빗나감(도), power: 힘 빗나감 비율, smart: 약한 상대 노리기·무기 잘 고르기
const LEVELS := [
	{"name": "쉬움", "aim": 7.0, "power": 0.09, "smart": false},
	{"name": "보통", "aim": 3.5, "power": 0.045, "smart": false},
	{"name": "어려움", "aim": 1.4, "power": 0.018, "smart": true},
]

var level: Dictionary = LEVELS[1]
var rng := RandomNumberGenerator.new()


func setup(index: int, seed_value: int) -> void:
	level = LEVELS[clampi(index, 0, LEVELS.size() - 1)]
	rng.seed = seed_value


# AI가 고를 캐릭터 (아무거나)
func pick_char() -> String:
	return CannonRules.CHAR_ORDER[rng.randi_range(0, CannonRules.CHAR_ORDER.size() - 1)]


# {weapon, angle, power, x}
func choose(r: CannonRules, seat: int) -> Dictionary:
	var me: Dictionary = r.tanks[seat]
	var basic := r.basic_of(seat)
	var target := _target(r, seat)
	if target == -1:
		return {"weapon": basic, "angle": 90.0, "power": 0.3, "x": me["x"]}
	var aim_at := Vector2(r.tanks[target]["x"], r.tanks[target]["y"] - 10.0)
	var special: String = r.char_of(seat)["special"]
	var shot := _search(r, seat, aim_at, basic)            # [각도, 힘, 거리]
	var weapon := basic
	if special == "snipe" and r.ammo(seat, "snipe") > 0 and (level["smart"] or rng.randf() < 0.5):
		var sn := _search(r, seat, aim_at, "snipe")
		if sn[2] < 25.0:
			shot = sn
			weapon = "snipe"
	if weapon == basic and special != "teleport" and special != "snipe" and r.ammo(seat, special) > 0:
		var d: float = shot[2]
		var hp: int = r.tanks[target]["hp"]
		var good := false
		match special:
			"big", "five":
				good = d < 45.0 and hp > 25
			"dig":
				good = d < 60.0
			"honey":
				good = d < 50.0
		if (level["smart"] and good) or (not level["smart"] and rng.randf() < 0.25):
			weapon = special
	return {"weapon": weapon,
			"angle": clampf(shot[0] + rng.randf_range(-1, 1) * float(level["aim"]), 0.0, 180.0),
			"power": clampf(shot[1] * (1.0 + rng.randf_range(-1, 1) * float(level["power"])), 0.05, 1.0),
			"x": me["x"]}


func _target(r: CannonRules, seat: int) -> int:
	var me: Dictionary = r.tanks[seat]
	var target := -1
	for s in range(r.tanks.size()):
		var t: Dictionary = r.tanks[s]
		if s == seat or not t["alive"]:
			continue
		if target == -1:
			target = s
			continue
		var cur: Dictionary = r.tanks[target]
		if level["smart"]:
			if t["hp"] < cur["hp"] or (t["hp"] == cur["hp"] and absf(t["x"] - me["x"]) < absf(cur["x"] - me["x"])):
				target = s
		elif absf(t["x"] - me["x"]) < absf(cur["x"] - me["x"]):
			target = s
	return target


# 각도 16 × 힘 15가지를 미리 쏴 보고 가장 가까운 것 [각도, 힘, 거리]
func _search(r: CannonRules, seat: int, aim_at: Vector2, weapon: String) -> Array:
	var me: Dictionary = r.tanks[seat]
	var w: Dictionary = CannonRules.WEAPONS[weapon]
	var speed_mult: float = w.get("speed", 1.0)
	var wind_k := r.wind_factor(seat, weapon)
	var grav_k: float = w.get("gravity", 1.0)
	var best := [45.0, 0.7, INF]
	var left: bool = aim_at.x < me["x"]
	for ai in range(0, 16):
		var a: float = 20.0 + ai * 5.0          # 20~95도
		if left:
			a = 180.0 - a
		for pi in range(0, 15):
			var pw := 0.3 + pi * 0.05
			var rad := deg_to_rad(a)
			var land = r.trace(r.muzzle(seat, a), Vector2(cos(rad), -sin(rad)) * pw * CannonRules.MAX_SPEED * speed_mult, seat, 900, wind_k, grav_k)
			if land == null:
				continue
			var d: float = (land as Vector2).distance_to(aim_at)
			if (land as Vector2).distance_to(Vector2(me["x"], me["y"])) < 60.0:
				d += 300.0   # 내 발밑은 피함
			if d < best[2]:
				best = [a, pw, d]
	return best
