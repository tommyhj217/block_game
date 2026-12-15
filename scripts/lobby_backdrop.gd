# 로비 바탕: 위→아래 색이 바뀌는 바탕 + 천천히 떨어지는 옅은 블록 + "와르르" 글자 로고.
# _draw(): Godot가 이 노드를 그릴 때 부르는 함수. queue_redraw()를 부르면 다음 프레임에 다시 그린다.
class_name LobbyBackdrop
extends Control

const TOP := Color("#1d2440")       # 위쪽 바탕색
const BOTTOM := Color("#0f1220")    # 아래쪽 바탕색
const BLOCK_COLORS := [Color("#ff6b6b"), Color("#ffd166"), Color("#06d6a0"), Color("#4cc9f0"), Color("#b388ff"), Color("#ff9f43")]
const BLOCK_COUNT := 16             # 떨어지는 블록 수
const BLOCK_SIZE := 34.0            # 블록 한 칸 크기

var show_logo := true               # 첫 화면에서만 로고를 그림
var logo_y := 40.0                  # 로고 위치 (무대 좌표)
var _blocks := []                   # 떨어지는 블록: {pos, speed, color, shape, spin}
var _clock := 0.0
var _rng := RandomNumberGenerator.new()

# 블록 모양 (칸 좌표 목록)
const SHAPES := [
	[Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)],
	[Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)],
	[Vector2(0, 0), Vector2(0, 1), Vector2(0, 2), Vector2(1, 2)],
	[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(2, 1)],
	[Vector2(0, 0), Vector2(0, 1), Vector2(0, 2), Vector2(0, 3)],
]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # 바탕은 터치를 받지 않음 (버튼으로 그대로 감)
	_rng.seed = 7
	for i in range(BLOCK_COUNT):
		_blocks.append(_new_block(_rng.randf_range(-100, 1280)))


func _new_block(y: float) -> Dictionary:
	return {
		"pos": Vector2(_rng.randf_range(-40, 700), y),
		"speed": _rng.randf_range(18, 46),
		"color": BLOCK_COLORS[_rng.randi_range(0, BLOCK_COLORS.size() - 1)],
		"shape": SHAPES[_rng.randi_range(0, SHAPES.size() - 1)],
		"rot": _rng.randf_range(-0.4, 0.4),
	}


# _process(delta): 매 프레임 불림. delta = 지난 프레임에서 흐른 초
func _process(delta: float) -> void:
	_clock += delta
	for b in _blocks:
		b["pos"].y += b["speed"] * delta
		if b["pos"].y > 1320:
			var nb := _new_block(-160)
			b.merge(nb, true)   # 화면 아래로 나가면 위에서 새로 떨어짐
	queue_redraw()


func _draw() -> void:
	# 1) 세로 그러데이션 바탕 (네 꼭짓점 색이 다른 사각형)
	var r := Rect2(Vector2(-400, -400), size + Vector2(800, 800))
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([TOP, TOP, BOTTOM, BOTTOM]))
	# 2) 떨어지는 옅은 블록
	for b in _blocks:
		draw_set_transform(b["pos"], b["rot"], Vector2.ONE)
		var col: Color = b["color"]
		for c in b["shape"]:
			var cell := Rect2(c * BLOCK_SIZE, Vector2(BLOCK_SIZE - 4, BLOCK_SIZE - 4))
			draw_rect(cell, Color(col, 0.10))
			draw_rect(cell, Color(col, 0.22), false, 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if show_logo:
		_draw_logo()


# 로고: 글자마다 색 블록 위에 올리고, 글자가 하나씩 통통 튄다
func _draw_logo() -> void:
	var font := get_theme_default_font()
	var word := "와르르"
	var cell := 92.0
	var gap := 12.0
	var x0 := (size.x - (cell * 3 + gap * 2)) / 2.0
	for i in range(word.length()):
		var bounce := maxf(0.0, sin(_clock * 3.0 - i * 0.7)) * 10.0
		var p := Vector2(x0 + i * (cell + gap), logo_y - bounce)
		var col: Color = BLOCK_COLORS[i * 2 % BLOCK_COLORS.size()]
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(18)
		sb.border_width_bottom = 8
		sb.border_color = col.darkened(0.45)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 6)
		draw_style_box(sb, Rect2(p, Vector2(cell, cell)))
		draw_rect(Rect2(p + Vector2(10, 8), Vector2(cell - 20, 10)), Color(1, 1, 1, 0.25))   # 윗면 반짝
		draw_string_outline(font, p + Vector2(0, 66), word[i], HORIZONTAL_ALIGNMENT_CENTER, cell, 58, 8, col.darkened(0.6))
		draw_string(font, p + Vector2(0, 66), word[i], HORIZONTAL_ALIGNMENT_CENTER, cell, 58, Color.WHITE)
	var sub := "블록 대전 · 놀이 모음"
	draw_string_outline(font, Vector2(0, logo_y + cell + 46), sub, HORIZONTAL_ALIGNMENT_CENTER, size.x, 30, 6, Color(0, 0, 0, 0.5))
	draw_string(font, Vector2(0, logo_y + cell + 46), sub, HORIZONTAL_ALIGNMENT_CENTER, size.x, 30, Color("#ffd98a"))
