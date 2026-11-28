# ⚔️ 왕국 대전: 화면 아래 카드 줄 (손에 든 카드 4장, 다음 카드, 마나 막대).
# 그리기만 하고, 누르기는 kingdom_game.gd가 slot_at()으로 어느 카드인지 물어본다.
class_name KingdomHand
extends Control

const SLOT_X := 104.0
const SLOT_W := 148.0
const SLOT_GAP := 5.0
const SLOT_Y := 10.0
const SLOT_H := 168.0
const BAR := Rect2(104, 190, 606, 32)
const KIND_COLORS := {"unit": Color("#3b4f7a"), "building": Color("#6b4a2f"), "spell": Color("#5b3a7a")}
const MANA_COLOR := Color("#d14bff")

var cards: Array = ["", "", "", ""]
var next_card := ""
var mana := 0.0
var selected := -1        # 톡 눌러 들어 올린 카드
var dragging := -1        # 끌고 있는 카드 (자리가 비어 보임)
var pending: Array = [false, false, false, false]   # 손님: 놓았다고 보내고 답을 기다리는 칸
var _shake := [0.0, 0.0, 0.0, 0.0]
var _new_at := [-9.0, -9.0, -9.0, -9.0]           # 새 카드가 들어온 시각 (톡 올라오기)
var _clock := 0.0
var _shown_mana := 0.0     # 막대는 부드럽게 따라 차오른다


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_cards(list: Array, nxt: String) -> void:
	for i in range(mini(4, list.size())):
		if cards[i] != list[i] and cards[i] != "":
			_new_at[i] = _clock
		cards[i] = list[i]
	next_card = nxt


func shake(i: int) -> void:
	if i >= 0 and i < 4:
		_shake[i] = 0.35


func slot_rect(i: int) -> Rect2:
	return Rect2(SLOT_X + i * (SLOT_W + SLOT_GAP), SLOT_Y, SLOT_W, SLOT_H)


# 이 노드 안의 자리 → 카드 칸 번호 (없으면 -1). 손가락이 조금 빗나가도 되게 넉넉히
func slot_at(p: Vector2) -> int:
	for i in range(4):
		if slot_rect(i).grow(4).has_point(p):
			return i
	return -1


func _process(delta: float) -> void:
	_clock += delta
	for i in range(4):
		_shake[i] = maxf(0.0, _shake[i] - delta)
	_shown_mana = move_toward(_shown_mana, mana, delta * 6.0)
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), Color("#1d2233"))
	draw_rect(Rect2(0, 0, size.x, 3), Color("#3a4466"))
	# 다음 카드
	draw_string(font, Vector2(6, 34), "다음", HORIZONTAL_ALIGNMENT_CENTER, 88, 20, Color(1, 1, 1, 0.7))
	if next_card != "":
		var c: Dictionary = KingdomCards.CARDS[next_card]
		_card_box(Rect2(14, 44, 72, 90), next_card, 0.85, false)
		draw_string(font, Vector2(6, 160), "%d" % c["cost"], HORIZONTAL_ALIGNMENT_CENTER, 88, 22, MANA_COLOR.lightened(0.3))
	# 카드 4장
	for i in range(4):
		var r := slot_rect(i)
		if dragging == i or cards[i] == "":
			draw_rect(r, Color(1, 1, 1, 0.06))
			_round_outline(r, Color(1, 1, 1, 0.25))
			continue
		var lift := -16.0 if selected == i else 0.0
		var pop := clampf((_clock - _new_at[i]) / 0.25, 0.0, 1.0)
		lift += (1.0 - pop) * 40.0
		var sx: float = sin(_shake[i] * 40.0) * 8.0 * (_shake[i] / 0.35)
		_card_box(Rect2(r.position + Vector2(sx, lift), r.size), cards[i], 1.0, selected == i)
		var cost: int = KingdomCards.CARDS[cards[i]]["cost"]
		if mana < cost or pending[i]:
			# 마나가 모자라면 어둡게 + 차오르는 정도
			var dark := Rect2(r.position + Vector2(sx, lift), r.size)
			draw_rect(dark, Color(0, 0, 0, 0.55))
			if not pending[i]:
				var fill := clampf(mana / cost, 0.0, 1.0)
				draw_rect(Rect2(dark.position + Vector2(0, dark.size.y * (1.0 - fill)), Vector2(dark.size.x, dark.size.y * fill)), Color(MANA_COLOR.r, MANA_COLOR.g, MANA_COLOR.b, 0.22))
	# 마나 숫자 (큰 물방울)
	var mc := Vector2(52, 206)
	draw_circle(mc, 34, MANA_COLOR.darkened(0.35))
	draw_circle(mc, 30, MANA_COLOR)
	draw_string_outline(font, mc + Vector2(-40, 13), str(int(floor(mana))), HORIZONTAL_ALIGNMENT_CENTER, 80, 38, 6, Color(0, 0, 0, 0.6))
	draw_string(font, mc + Vector2(-40, 13), str(int(floor(mana))), HORIZONTAL_ALIGNMENT_CENTER, 80, 38, Color.WHITE)
	# 마나 막대 10칸
	draw_rect(BAR.grow(3), Color(0, 0, 0, 0.5))
	var seg := BAR.size.x / KingdomCards.MANA_MAX
	for k in range(int(KingdomCards.MANA_MAX)):
		var cell := Rect2(BAR.position + Vector2(k * seg + 2, 2), Vector2(seg - 4, BAR.size.y - 4))
		draw_rect(cell, Color(1, 1, 1, 0.07))
		var part := clampf(_shown_mana - k, 0.0, 1.0)
		if part > 0.0:
			var col := MANA_COLOR if part >= 1.0 else MANA_COLOR.darkened(0.3)
			draw_rect(Rect2(cell.position, Vector2(cell.size.x * part, cell.size.y)), col)
	if mana >= KingdomCards.MANA_MAX - 0.01:
		# 가득 차면 반짝 (낭비 중이라는 신호)
		var a := 0.25 + 0.25 * sin(_clock * 8.0)
		draw_rect(BAR.grow(3), Color(1, 1, 1, a), false, 3.0)


func _round_outline(r: Rect2, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	draw_style_box(sb, r)


# 카드 한 장 그리기
func _card_box(r: Rect2, card_id: String, scale_text: float, glow: bool) -> void:
	var c: Dictionary = KingdomCards.CARDS[card_id]
	var font := get_theme_default_font()
	var sb := StyleBoxFlat.new()
	sb.bg_color = KIND_COLORS.get(c["kind"], Color("#3b4f7a"))
	sb.set_corner_radius_all(14)
	sb.border_color = Color("#ffd166") if glow else sb.bg_color.lightened(0.35)
	sb.set_border_width_all(5 if glow else 3)
	draw_style_box(sb, r)
	var big := r.size.x > 100
	var es := int((64 if big else 38) * scale_text)
	draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + es * 0.36), c["icon"],
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, es)
	if big:
		draw_string(font, Vector2(r.position.x, r.end.y - 12), c["name"], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, Color.WHITE)
		# 비용 동그라미
		var cc := r.position + Vector2(22, 22)
		draw_circle(cc, 19, Color(0, 0, 0, 0.5))
		draw_circle(cc, 16, MANA_COLOR)
		var cost_col := Color.WHITE if mana >= c["cost"] else Color("#ffb3b3")
		draw_string(font, cc + Vector2(-20, 9), str(c["cost"]), HORIZONTAL_ALIGNMENT_CENTER, 40, 24, cost_col)
