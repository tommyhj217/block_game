# 💥 포탄 언덕: 혼자 하기 상대(AI).
# 바람까지 넣어 각도·힘을 여러 개 미리 쏴 보고(trace), 목표에 가장 가까이 떨어지는 값을 고른다.
# 세기에 따라 각도·힘이 조금씩 빗나간다.
class_name CannonAI
extends RefCounted

# aim: 각도 빗나감(도), power: 힘 빗나감 비율, smart: 약한 상대 노리기·무기 고르기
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


# {weapon, angle, power, x}
func choose(r: CannonRules, seat: int) -> Dictionary:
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
	if target == -1:
		return {"weapon": "shell", "angle": 90.0, "power": 0.3, "x": me["x"]}
	var aim_at := Vector2(r.tanks[target]["x"], r.tanks[target]["y"] - 10.0)
	var best_angle := 45.0
	var best_power := 0.7
	var best_d := INF
	var left: bool = aim_at.x < me["x"]
	for ai in range(0, 16):
		var a: float = 20.0 + ai * 5.0          # 20~95도
		if left:
			a = 180.0 - a
		for pi in range(0, 15):
			var pw := 0.3 + pi * 0.05
			var rad := deg_to_rad(a)
			var land = r.trace(r.muzzle(seat, a), Vector2(cos(rad), -sin(rad)) * pw * CannonRules.MAX_SPEED, seat)
			if land == null:
				continue
			var d: float = (land as Vector2).distance_to(aim_at)
			if (land as Vector2).distance_to(Vector2(me["x"], me["y"])) < 60.0:
				d += 300.0   # 내 발밑은 피함
			if d < best_d:
				best_d = d
				best_angle = a
				best_power = pw
	var weapon := "shell"
	if level["smart"]:
		if r.ammo(seat, "big") > 0 and best_d < 40.0 and int(r.tanks[target]["hp"]) > 30:
			weapon = "big"
		elif r.ammo(seat, "triple") > 0 and best_d < 70.0:
			weapon = "triple"
	elif rng.randf() < 0.25:
		var opts := ["big", "triple"].filter(func(w): return r.ammo(seat, w) > 0)
		if not opts.is_empty():
			weapon = opts[rng.randi_range(0, opts.size() - 1)]
	return {"weapon": weapon,
			"angle": clampf(best_angle + rng.randf_range(-1, 1) * float(level["aim"]), 0.0, 180.0),
			"power": clampf(best_power * (1.0 + rng.randf_range(-1, 1) * float(level["power"])), 0.05, 1.0),
			"x": me["x"]}
