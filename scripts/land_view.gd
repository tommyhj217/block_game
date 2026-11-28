# 🗺️ 영토 작전: 지도 그리기 (길, 땅, 내 명령 화살표, 실행 연출).
# 규칙(LandRules)을 읽기만 한다. my_side가 1이면 지도를 180° 돌려 내 수도가 항상 아래에 오게 한다.
class_name LandView
extends Control

const MINE := Color("#3a86ff")
const ENEMY := Color("#e63946")
const NEUTRAL := Color("#8d8f99")
const ROAD := Color("#d8c08a")
const ROAD_EDGE := Color("#9c8253")
const NODE_R := 44.0
const CAPITAL_R := 54.0
# 실행 연출 시간표 (초)
const T_REINF := 0.0
const T_DEPART := 0.7
const T_MARCH := 1.0
const T_MEET := 1.6       # 길 위에서 마주치는 순간
const T_ARRIVE := 2.2
const T_BATTLE_END := 3.1
const ANIM_TIME := 3.7

var rules: LandRules
var my_side := 0
var scouting := false               # 🔭 정찰 중이면 모두 보임
# 작전 중인 내 명령 (화면 표시용, 게임 스크립트가 넣어 줌)
var reinf := {}
var moves: Array = []
var wall := -1
var raid := -1
var selected_move := -1
var drag_from := -1
var drag_to := Vector2.ZERO
var hover := -1
var card_mode := ""                 # "wall"/"raid": 땅을 고르는 중이면 내 땅을 반짝임

var _report := {}                    # 실행 중인 보고서
var _anim_t := -1.0                  # 실행 연출 시간 (-1이면 연출 안 함)
var _clock := 0.0
var _pops: Array = []                # 떠오르는 글자 {pos, text, color, t}
var _sparks: Array = []              # 불꽃 {pos, t, big}
var _shake := 0.0
var _played := {}                    # 연출 중 이미 소리를 낸 순간
signal anim_finished
signal anim_beat(kind: String)       # "reinf", "march", "clash", "battle", "capture" — 소리·진동용


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# ─── 좌표 ───

func to_screen(p: Vector2) -> Vector2:
	var q := p if my_side == 0 else Vector2(LandRules.MAP_W - p.x, LandRules.MAP_H - p.y)
	var pad := Vector2(56, 58)
	var inner := size - pad * 2.0
	return pad + Vector2(q.x / LandRules.MAP_W * inner.x, q.y / LandRules.MAP_H * inner.y)


func node_pos(i: int) -> Vector2:
	return to_screen(rules.nodes[i]["pos"])


func radius_of(i: int) -> float:
	return CAPITAL_R if rules.nodes[i]["kind"] == "capital" else NODE_R


# 화면 자리 → 땅 번호 (없으면 -1). 손가락이 조금 빗나가도 되게 넉넉히
func node_at(s: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in range(rules.nodes.size()):
		var d := node_pos(i).distance_to(s)
		if d < radius_of(i) + 16.0 and d < best_d:
			best_d = d
			best = i
	return best


# 화면 자리 → 내 명령 화살표 번호 (숫자 동그라미 근처)
func move_at(s: Vector2) -> int:
	for k in range(moves.size()):
		if _move_badge(moves[k]).distance_to(s) < 34.0:
			return k
	return -1


func _move_badge(m: Array) -> Vector2:
	return node_pos(m[0]).lerp(node_pos(m[1]), 0.55)


# ─── 실행 연출 ───

func play_report(rep: Dictionary) -> void:
	_report = rep
	_anim_t = 0.0
	_played = {}


func is_animating() -> bool:
	return _anim_t >= 0.0


func _process(delta: float) -> void:
	_clock += delta
	if _anim_t >= 0.0:
		var before := _anim_t
		_anim_t += delta
		_beats(before, _anim_t)
		if _anim_t >= ANIM_TIME:
			_anim_t = -1.0
			anim_finished.emit()
	for p in _pops:
		p["t"] += delta
	_pops = _pops.filter(func(p): return p["t"] < 1.1)
	for s in _sparks:
		s["t"] += delta
	_sparks = _sparks.filter(func(s): return s["t"] < 0.6)
	_shake = maxf(0.0, _shake - delta * 30.0)   # 흔들림은 _draw에서 그리는 자리를 살짝 옮겨 처리
	queue_redraw()


# 연출 시간표의 순간을 지날 때 한 번씩: 글자·불꽃·소리
func _beats(a: float, b: float) -> void:
	if a <= T_REINF + 0.05 and b > T_REINF + 0.05:
		for r in _report["reinf"]:
			if r[2] == my_side or rules.visible(my_side, r[0], scouting):
				_pop(node_pos(r[0]) + Vector2(0, -60), "+%d" % r[1], Color("#7CFC9A"))
		if not _report["reinf"].is_empty():
			anim_beat.emit("reinf")
	if a <= T_MARCH and b > T_MARCH and not _report["marches"].is_empty():
		anim_beat.emit("march")
	if a <= T_MEET and b > T_MEET:
		var any := false
		for m in _report["marches"]:
			if m["clash"] and m["p"] == 0:
				var mid := node_pos(m["from"]).lerp(node_pos(m["to"]), 0.5)
				_sparks.append({"pos": mid, "t": 0.0, "big": true})
				_pop(mid + Vector2(0, -40), "충돌!", Color("#ffd166"))
				any = true
		if any:
			_shake = 10.0
			anim_beat.emit("clash")
	if a <= T_ARRIVE and b > T_ARRIVE:
		var fought := false
		var took := false
		for bt in _report["battles"]:
			var p := node_pos(bt["node"])
			if bt["forces"].size() >= 2 or bt["captured"]:
				_sparks.append({"pos": p, "t": 0.0, "big": bt["forces"].size() >= 2})
				fought = true
			if bt["captured"]:
				took = true
				var col := MINE if bt["winner"] == my_side else ENEMY
				var text := "점령!" if bt["winner"] == my_side else "빼앗김!"
				if bt["from_owner"] == -1:
					text = "차지!" if bt["winner"] == my_side else "상대가 차지"
				_pop(p + Vector2(0, -70), text, col.lightened(0.3))
		if fought:
			_shake = 12.0
			anim_beat.emit("capture" if took else "battle")


func _pop(pos: Vector2, text: String, color: Color) -> void:
	_pops.append({"pos": pos, "text": text, "color": color, "t": 0.0})


# 연출 중 땅의 [주인, 병사] (시간에 따라 이전→이후)
func _node_state(i: int) -> Array:
	var cur: Array = [rules.nodes[i]["owner"], rules.nodes[i]["troops"]]
	if _anim_t < 0.0 or _report.is_empty():
		return cur
	if _anim_t < T_REINF + 0.05:
		return _report["before"][i]
	if _anim_t < T_DEPART:
		return _report["after_reinf"][i]
	if _anim_t < T_ARRIVE:
		return _report["after_depart"][i]
	return _report["after"][i]


# ═══════════════ 그리기 ═══════════════

func _draw() -> void:
	if rules == null:
		return
	var shake := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
	draw_set_transform(shake, 0.0, Vector2.ONE)
	_draw_ground()
	_draw_roads()
	if _anim_t < 0.0:
		_draw_orders()
	for i in range(rules.nodes.size()):
		_draw_node(i)
	if _anim_t >= 0.0:
		_draw_marches()
	if drag_from != -1:
		var from := node_pos(drag_from)
		var to := node_pos(hover) if hover != -1 else drag_to
		var ok := hover != -1 and rules.adjacent(drag_from, hover)
		_arrow(from, to, Color(1, 1, 1, 0.9) if ok else Color(1, 1, 1, 0.45), 8.0)
	for s in _sparks:
		var k: float = s["t"] / 0.6
		var rr := (60.0 if s["big"] else 36.0) * (0.3 + k)
		draw_circle(s["pos"], rr, Color(1, 0.85, 0.3, 0.45 * (1.0 - k)))
		for n in range(8):
			var a: float = n * TAU / 8.0 + s["t"] * 3.0
			draw_line(s["pos"] + Vector2(cos(a), sin(a)) * rr * 0.5, s["pos"] + Vector2(cos(a), sin(a)) * rr, Color(1, 1, 0.7, 1.0 - k), 4.0)
	for p in _pops:
		var k: float = p["t"] / 1.1
		var col: Color = p["color"]
		col.a = clampf((1.0 - k) * 2.0, 0.0, 1.0)
		_text(p["text"], p["pos"] + Vector2(0, -k * 40.0), 34, col, 8)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_ground() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#6fa85a")
	sb.set_corner_radius_all(26)
	sb.border_color = Color("#4f7f40")
	sb.set_border_width_all(4)
	draw_style_box(sb, r)
	# 들판 무늬: 작은 풀포기들
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in range(70):
		var p := Vector2(rng.randf_range(20, size.x - 20), rng.randf_range(20, size.y - 20))
		draw_line(p, p + Vector2(-4, -9), Color(0.33, 0.55, 0.27, 0.6), 2.0)
		draw_line(p, p + Vector2(4, -9), Color(0.33, 0.55, 0.27, 0.6), 2.0)
	# 내 쪽과 상대 쪽을 살짝 다른 색으로
	draw_rect(Rect2(Vector2(4, size.y / 2.0), Vector2(size.x - 8, size.y / 2.0 - 4)), Color(0.23, 0.53, 1.0, 0.06))
	draw_rect(Rect2(Vector2(4, 4), Vector2(size.x - 8, size.y / 2.0 - 4)), Color(0.9, 0.22, 0.27, 0.05))


func _draw_roads() -> void:
	for i in range(rules.nodes.size()):
		for j in rules.nodes[i]["adj"]:
			if j < i:
				continue
			var a := node_pos(i)
			var b := node_pos(j)
			draw_line(a, b, ROAD_EDGE, 22.0)
			draw_line(a, b, ROAD, 16.0)
			# 길 위 점선
			var n := int(a.distance_to(b) / 26.0)
			for k in range(1, n):
				var q := a.lerp(b, float(k) / n)
				draw_circle(q, 2.2, Color(0.6, 0.5, 0.3, 0.6))


func _owner_color(owner: int) -> Color:
	if owner == -1:
		return NEUTRAL
	return MINE if owner == my_side else ENEMY


func _draw_node(i: int) -> void:
	var nd: Dictionary = rules.nodes[i]
	var st := _node_state(i)
	var owner: int = st[0]
	var troops: int = st[1]
	var p := node_pos(i)
	var r := radius_of(i)
	var col := _owner_color(owner)
	var t: Dictionary = LandRules.TYPES[nd["kind"]]
	# 고르는 중(카드)이면 내 땅을 반짝
	if card_mode != "" and owner == my_side:
		draw_circle(p, r + 10.0 + sin(_clock * 6.0) * 3.0, Color(1, 0.85, 0.3, 0.5))
	if hover == i and drag_from != -1:
		draw_circle(p, r + 12.0, Color(1, 1, 1, 0.4))
	draw_circle(p + Vector2(3, 6), r, Color(0, 0, 0, 0.25))
	draw_circle(p, r, col.darkened(0.25))
	draw_circle(p, r - 5.0, col)
	draw_arc(p, r, 0, TAU, 40, Color(1, 1, 1, 0.85), 3.0)
	_emoji(t["icon"], p + Vector2(0, -12), 34 if nd["kind"] != "capital" else 40)
	# 병사 수 (안개면 ?)
	var see := owner == my_side or owner == -1 or rules.visible(my_side, i, scouting) or _anim_t >= T_ARRIVE and _report_touches(i)
	var label := str(troops) if see else "?"
	var badge := p + Vector2(0, r * 0.52)
	draw_circle(badge, 19, Color(0, 0, 0, 0.55))
	_text(label, badge, 26, Color.WHITE, 5)
	# 작전 표시: 증원, 철벽, 기습
	if _anim_t < 0.0:
		var add: int = reinf.get(i, 0)
		if add > 0:
			var rb := p + Vector2(r * 0.8, -r * 0.8)
			draw_circle(rb, 20, Color("#2fbf71"))
			_text("+%d" % add, rb, 22, Color.WHITE, 4)
		if wall == i:
			_emoji("🛡", p + Vector2(-r * 0.85, -r * 0.8), 28)
		if raid == i:
			_emoji("⚔️", p + Vector2(-r * 0.85, r * 0.6), 28)


# 이번 실행에서 싸움이 있었던 땅은 결과 수를 보여 준다
func _report_touches(i: int) -> bool:
	if _report.is_empty():
		return false
	for bt in _report["battles"]:
		if bt["node"] == i:
			return true
	return false


func _draw_orders() -> void:
	for k in range(moves.size()):
		var m: Array = moves[k]
		var a := node_pos(m[0])
		var b := node_pos(m[1])
		var dir := (b - a).normalized()
		var from := a + dir * (radius_of(m[0]) - 4.0)
		var to := b - dir * (radius_of(m[1]) + 4.0)
		var col := Color("#ffd166") if k == selected_move else Color(1, 1, 1, 0.95)
		_arrow(from, to, col, 9.0)
		var badge := _move_badge(m)
		draw_circle(badge, 24, Color(0, 0, 0, 0.7))
		draw_arc(badge, 24, 0, TAU, 24, col, 3.0)
		_text(str(m[2]), badge, 26, col, 4)


func _arrow(from: Vector2, to: Vector2, col: Color, width: float) -> void:
	var dir := (to - from)
	if dir.length() < 2.0:
		return
	dir = dir.normalized()
	var side_v := Vector2(-dir.y, dir.x)
	var head := to - dir * 26.0
	draw_line(from, head, Color(0, 0, 0, 0.35 * col.a), width + 5.0)
	draw_line(from, head, col, width)
	draw_colored_polygon(PackedVector2Array([to, head + side_v * 18.0, head - side_v * 18.0]), col)


# 부대 깃발이 길을 따라 간다. 마주친 부대는 가운데에서 멈췄다가 살아남은 쪽만 계속 간다
func _draw_marches() -> void:
	if _anim_t < T_DEPART:
		return
	for m in _report["marches"]:
		var a := node_pos(m["from"])
		var b := node_pos(m["to"])
		var k := 0.0
		var n: int = m["n"]
		if _anim_t < T_MARCH:
			k = 0.0
		elif m["clash"]:
			if _anim_t < T_MEET:
				k = (_anim_t - T_MARCH) / (T_MEET - T_MARCH) * 0.45
			else:
				n = m["left"]
				if n <= 0:
					continue
				k = 0.45 + clampf((_anim_t - T_MEET) / (T_ARRIVE - T_MEET), 0.0, 1.0) * 0.55
		else:
			k = clampf((_anim_t - T_MARCH) / (T_ARRIVE - T_MARCH), 0.0, 1.0)
		if _anim_t >= T_ARRIVE:
			continue
		var p := a.lerp(b, k)
		var col := _owner_color(m["p"])
		# 깃발 + 병사 수
		draw_circle(p + Vector2(0, 4), 26, Color(0, 0, 0, 0.3))
		draw_circle(p, 25, col)
		draw_arc(p, 25, 0, TAU, 24, Color.WHITE, 3.0)
		var bob := sin(_clock * 14.0) * 2.0
		_emoji("⚔️" if m["raid"] else "🚩", p + Vector2(0, -34 + bob), 24)
		_text(str(n), p, 24, Color.WHITE, 4)


func _emoji(text: String, center: Vector2, font_size: int) -> void:
	var font := get_theme_default_font()
	draw_string(font, center + Vector2(-font_size, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, font_size * 2, font_size)


func _text(text: String, center: Vector2, font_size: int, color := Color.WHITE, outline := 6) -> void:
	var font := get_theme_default_font()
	var pos := center + Vector2(-150, font_size * 0.36)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, outline, Color(0, 0, 0, color.a))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, 300, font_size, color)
