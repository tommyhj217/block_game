# 상자 따먹기·색칠 대전이 같이 쓰는 화면 도우미 (큰 둥근 버튼, 글자, 사람 칩 줄).
# static func: 객체를 만들지 않고 GameUI.button(...)처럼 바로 부르는 함수
class_name GameUI
extends RefCounted


static func button(parent: Control, text: String, rect: Rect2, color: Color, callback: Callable, font_size := 34) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color
		if state == "pressed":
			s.bg_color = color.lightened(0.25)
		elif state == "disabled":
			s.bg_color = color.darkened(0.55)
		s.set_corner_radius_all(20)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b


static func label(parent: Control, text: String, font_size: int, rect: Rect2, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.position = rect.position
	l.size = rect.size
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


# 고르기 버튼 묶음: 고른 것만 밝게
static func highlight(buttons: Array, chosen: int) -> void:
	for k in range(buttons.size()):
		(buttons[k] as Button).modulate = Color.WHITE if k == chosen else Color(1, 1, 1, 0.4)


# 사람 칩 줄을 그린다 (Control의 draw 신호에서 부름)
# chips: [{name, color, icon, value(점수 글자), active(차례), out(탈락)}], time_ratio: 차례 시간 남은 비율 (0~1, 음수면 안 그림)
static func draw_chips(c: Control, chips: Array, time_ratio: float, clock: float) -> void:
	var n := chips.size()
	if n == 0:
		return
	var gap := 8.0
	var w := (c.size.x - gap * (n - 1)) / n
	var font := c.get_theme_default_font()
	for k in range(n):
		var ch: Dictionary = chips[k]
		var r := Rect2(Vector2(k * (w + gap), 0), Vector2(w, c.size.y))
		var col: Color = ch["color"]
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.55) if not ch.get("out", false) else Color(0.2, 0.2, 0.22)
		sb.set_corner_radius_all(18)
		if ch.get("active", false):
			var pulse := 0.5 + 0.5 * sin(clock * 6.0)
			sb.border_color = Color(1, 0.85, 0.3).lerp(Color.WHITE, pulse * 0.4)
			sb.set_border_width_all(5)
		c.draw_style_box(sb, r)
		c.draw_circle(r.position + Vector2(30, r.size.y / 2.0), 17, col)
		c.draw_string(font, r.position + Vector2(17, r.size.y / 2.0 + 9), ch.get("icon", ""), HORIZONTAL_ALIGNMENT_CENTER, 26, 22)
		var name_col := Color.WHITE if not ch.get("out", false) else Color(1, 1, 1, 0.4)
		c.draw_string(font, r.position + Vector2(54, 36), ch["name"], HORIZONTAL_ALIGNMENT_LEFT, w - 60, 22, name_col)
		c.draw_string(font, r.position + Vector2(54, 72), ch["value"], HORIZONTAL_ALIGNMENT_LEFT, w - 60, 32, name_col)
		if ch.get("active", false) and time_ratio >= 0.0:
			var bar := Rect2(r.position + Vector2(12, r.size.y - 12), Vector2((w - 24) * clampf(time_ratio, 0.0, 1.0), 6))
			c.draw_rect(bar, Color("#ffd166") if time_ratio > 0.3 else Color("#ff6b6b"))


static func vibrate(ms: int) -> void:
	if Config.VIBRATION and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
