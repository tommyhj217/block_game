# 첫 화면(로비). 이름 정하기, 혼자 연습, 방 만들기, 방 찾기, 방에서 기다리기.
# 화면 4장을 만들어 두고 하나만 보이게 바꿔 가며 쓴다.
extends Control

var _theme := Theme.new()
var _stage: Control
var _pages := {}             # 화면 이름 → VBoxContainer
var _name_edit: LineEdit
var _host_info: Label
var _host_list: Label
var _start_button: Button
var _hidden_start_button: Button
var _party_start_button: Button
var _kingdom_start_button: Button
var _land_start_button: Button
var _dots_start_button: Button
var _paint_start_button: Button
var _cannon_start_button: Button
var _bomb_start_button: Button
var _tactics_start_button: Button
var _line_start_buttons: Array = []   # ⭕ OXO·🔴 네 알 잇기 (1:1)
var _walls_start_button: Button     # 🧱 벽 쌓기 (2~4명)
var _guest_list: Label
var _room_box: VBoxContainer  # 찾은 방 버튼들이 들어가는 곳
var _ip_edit: LineEdit
var _search_status: Label
var _main_message: Label
var _found := {}             # 찾은 방 주소 → 버튼 (같은 방이 여러 번 안 나오게)


func _ready() -> void:
	_theme.default_font_size = 34
	theme = _theme

	var bg := ColorRect.new()
	bg.color = LobbyBackdrop.BOTTOM
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 화면 비율이 달라도 내용이 가운데 오도록 720x1280 무대 안에 놓는다 (game.gd와 같은 방식)
	_stage = Control.new()
	_stage.size = Vector2(720, 1280)
	add_child(_stage)
	# 무대 바탕: 그러데이션 + 떨어지는 블록 + 로고 (무대보다 넓게 칠함)
	_backdrop = LobbyBackdrop.new()
	_backdrop.size = _stage.size
	_stage.add_child(_backdrop)
	_center_stage()
	get_viewport().size_changed.connect(_center_stage)

	_build_main()
	_build_host()
	_build_search()
	_build_guest()
	_build_party_settings()

	Net.players_changed.connect(_refresh_players)
	Net.room_found.connect(_on_room_found)
	Net.joined.connect(_on_joined)
	Net.join_failed.connect(_on_join_failed)

	# 게임에서 돌아왔을 때 아직 방 안이면 방 화면을 보여 준다
	if Net.in_room:
		_show("host" if Net.is_host else "guest")
		_refresh_players()
	else:
		_show("main")
		_main_message.text = Net.last_message
		Net.last_message = ""


# ─── 화면 만들기 도우미 ───

func _center_stage() -> void:
	_stage.position = ((get_viewport_rect().size - _stage.size) / 2.0).floor()


func _new_page(page_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.position = Vector2(60, 80)
	box.size = Vector2(600, 1120)
	box.add_theme_constant_override("separation", 26)
	_stage.add_child(box)
	_pages[page_name] = box
	return box


func _title(box: Control, text: String, font_size: int = 56) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	box.add_child(l)
	return l


func _button(box: Control, text: String, callback: Callable, color := Color("#3a4a78")) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(600, 150)
	b.add_theme_font_size_override("font_size", 44)
	b.focus_mode = Control.FOCUS_NONE
	# 입체 버튼: 아래 테두리를 진하게 두껍게 → 누르면 얇아져서 눌린 느낌
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color
		s.border_width_bottom = 8
		s.border_color = color.darkened(0.45)
		if state == "pressed":
			s.bg_color = color.lightened(0.15)
			s.border_width_bottom = 3
			s.content_margin_top = 5
		elif state == "disabled":
			s.bg_color = color.darkened(0.5)
			s.border_color = color.darkened(0.7)
		s.set_corner_radius_all(26)
		b.add_theme_stylebox_override(state, s)
	for key in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(key, Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))
	b.add_theme_constant_override("outline_size", 6)
	b.pressed.connect(callback)
	box.add_child(b)
	return b


func _show(page_name: String) -> void:
	_page = page_name
	for key in _pages:
		_pages[key].visible = key == page_name
	_backdrop.show_logo = page_name == "main"   # 로고는 첫 화면에서만


var _backdrop: LobbyBackdrop
var _page := "main"          # 지금 보이는 화면
var _back_at := -10.0        # 첫 화면에서 뒤로 가기를 누른 시각 (두 번 누르면 앱 끄기)


# 안드로이드 뒤로 가기: 방·방 찾기·설정 화면이면 한 단계 뒤로, 첫 화면이면 두 번 눌러야 앱이 꺼진다
func on_back() -> void:
	match _page:
		"main":
			var now := Time.get_ticks_msec() / 1000.0
			if now - _back_at < 2.0:
				get_tree().quit()
			else:
				_back_at = now
				_main_message.text = "한 번 더 누르면 나가요"
		"party_settings":
			_show(_ps_back)
		_:
			_on_leave_pressed()   # 방(방장·손님)·방 찾기 → 방에서 나가고 첫 화면




# ─── 첫 화면 ───

# 놀이 목록: [이름표, 아이콘, 이름, 한 줄 설명(인원·방식), 색]
# 첫 화면과 방장 화면이 같이 쓴다. 놀이를 추가하면 여기에 한 줄 넣는다.
const GAMES_THINK := [
	["tactics", "🛡️", "전술 대전", "1:1 · 차례 전략 · 🧩문제", "#5f8a3a"],
	["land", "🗺️", "영토 작전", "1:1 · 몰래 동시 작전", "#3f8a5a"],
	["kingdom", "⚔️", "왕국 대전", "1:1 · 실시간 카드", "#3a6fae"],
	["dots", "📦", "상자 따먹기", "2~4명 · 선 긋기", "#b0752f"],
	["cannon", "💥", "포탄 언덕", "2~4명 · 당겨서 쏘기", "#2f88a8"],
	["four", "🔴", "네 알 잇기", "1:1 · 떨어뜨려 4줄", "#c94060"],
	["ttt", "⭕", "OXO", "1:1 · 3×3 세 줄", "#3f8fb0"],
	["walls", "🧱", "벽 쌓기", "2~4명 · 벽 세워 길 막기", "#9a6a3a"],
]
const GAMES_QUICK := [
	["bomb", "💣", "폭탄 미로", "2~4명 · 미로 폭탄", "#b04848"],
	["paint", "🎨", "색칠 대전", "2~4명 · 60초 땅따먹기", "#9a4fae"],
	["blocks", "🎮", "블록 대전", "여럿 · 블록 쌓기", "#6a5aa8"],
	["party", "⚡", "순발력", "여럿 · 미니게임 20가지", "#c0603a"],
	["hidden", "🖼", "숨은그림", "여럿 · 숨은 물건 찾기", "#8a7440"],
]
const CARD_SIZE := Vector2(314, 84)   # 놀이 카드 크기


func _build_main() -> void:
	var box := _new_page("main")
	# 로고는 바탕(LobbyBackdrop)이 위쪽에 그리므로 그 아래부터 놓는다
	box.position = Vector2(40, 214)
	box.size = Vector2(640, 1050)
	box.add_theme_constant_override("separation", 10)

	# 이름 칸: 둥근 카드 안에 "내 이름" + 입력 칸
	var name_card := PanelContainer.new()
	name_card.add_theme_stylebox_override("panel", _panel_style(Color(1, 1, 1, 0.07), 22))
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 12)
	name_card.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "  🙂 내 이름"
	name_label.custom_minimum_size = Vector2(210, 0)
	name_label.add_theme_font_size_override("font_size", 30)
	name_label.add_theme_color_override("font_color", Color("#ffd98a"))
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.text = Net.my_name
	_name_edit.max_length = 8
	_name_edit.custom_minimum_size = Vector2(400, 76)
	_name_edit.add_theme_font_size_override("font_size", 36)
	_name_edit.add_theme_stylebox_override("normal", _panel_style(Color(0, 0, 0, 0.3), 16))
	_name_edit.add_theme_stylebox_override("focus", _panel_style(Color(0, 0, 0, 0.4), 16, Color("#ffd166")))
	_name_edit.text_changed.connect(func(t): Net.set_my_name(t))
	name_row.add_child(_name_edit)
	box.add_child(name_card)

	# 같이 하기: 방 만들기 · 방 찾기 (나란히)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	for b in [_button(row, "🏠 방 만들기", _on_host_pressed, Color("#2f9a62")),
			_button(row, "🔍 방 찾기", _on_search_pressed, Color("#3f62b8"))]:
		b.custom_minimum_size = Vector2(314, 104)
		b.add_theme_font_size_override("font_size", 38)

	# 혼자 하기: 두 묶음으로 나눈 놀이 카드
	_section(box, "🧠 머리 쓰는 놀이  ·  혼자 하기")
	var grid1 := _grid(box)
	for g in GAMES_THINK:
		_game_card(grid1, g, _practice.bind(g[0]))
	_section(box, "⚡ 손이 빠른 놀이  ·  혼자 하기")
	var grid2 := _grid(box)
	for g in GAMES_QUICK:
		_game_card(grid2, g, _practice.bind(g[0]))
	_game_card(grid2, ["", "⚙", "순발력 설정", "판 수·팀전·게임 고르기", "#566080"], func(): _open_party_settings("main"))

	_main_message = _title(box, "", 28)
	_main_message.add_theme_color_override("font_color", Color("#ffd166"))
	var help := _title(box, "같이 하기: 한 명이 핫스팟을 켜고, 다른 사람은 그 와이파이에 연결", 22)
	help.modulate = Color(1, 1, 1, 0.6)


# 혼자 하기 시작 (숨은그림은 총점을 0으로 하고 시작)
func _practice(id: String) -> void:
	if id == "hidden":
		_on_hidden_pressed()
	else:
		Net.start_practice(id)


# 묶음 제목 한 줄
func _section(box: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	box.add_child(l)


# 2칸씩 줄 맞춰 놓는 상자 (GridContainer = 정해진 열 수로 줄 맞춰 놓는 상자)
func _grid(box: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	return grid


# 놀이 카드: 왼쪽 동그란 아이콘 + 이름 + 한 줄 설명. 누르면 살짝 눌린 모양(아래 테두리가 얇아짐)
func _game_card(parent: Control, g: Array, callback: Callable) -> Button:
	var col := Color(g[4])
	var b := Button.new()
	b.custom_minimum_size = CARD_SIZE
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = col.darkened(0.42)
		s.set_corner_radius_all(22)
		s.border_width_bottom = 7
		s.border_width_top = 2
		s.border_color = col.darkened(0.7)
		s.border_blend = false
		if state == "pressed":
			s.bg_color = col.darkened(0.25)
			s.border_width_bottom = 2
			s.content_margin_top = 5   # 눌리면 내용이 살짝 아래로
		elif state == "disabled":
			s.bg_color = Color(0.2, 0.21, 0.25)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	parent.add_child(b)
	# 아이콘 동그라미
	var icon := Label.new()
	icon.text = g[1]
	icon.position = Vector2(12, 9)
	icon.size = Vector2(62, 62)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size", 34)
	var circle := StyleBoxFlat.new()
	circle.bg_color = col
	circle.set_corner_radius_all(31)
	icon.add_theme_stylebox_override("normal", circle)
	var name_l := Label.new()
	name_l.text = g[2]
	name_l.position = Vector2(86, 4)
	name_l.size = Vector2(222, 44)
	name_l.add_theme_font_size_override("font_size", 30)
	var tag := Label.new()
	tag.text = g[3]
	tag.position = Vector2(86, 46)
	tag.size = Vector2(222, 30)
	tag.clip_text = true
	tag.add_theme_font_size_override("font_size", 18)
	tag.add_theme_color_override("font_color", col.lightened(0.55))
	for l in [icon, name_l, tag]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 글자가 터치를 가로채지 않게
		b.add_child(l)
	b.set_meta("name_label", name_l)   # 나중에 이름 글자만 바꿀 때 씀 (set_meta: 노드에 이름 붙은 값을 달아 두기)
	return b


# 카드 이름 글자 바꾸기
func _card_title(b: Button, text: String) -> void:
	(b.get_meta("name_label") as Label).text = text


# 둥근 판 모양 (이름 칸 등)
func _panel_style(color: Color, radius: int, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	if border.a > 0:
		s.set_border_width_all(3)
		s.border_color = border
	return s


func _on_host_pressed() -> void:
	Net.set_my_name(_name_edit.text)
	if Net.host_room():
		_show("host")
		_refresh_players()
	else:
		_main_message.text = "방을 만들지 못했어요"


func _on_search_pressed() -> void:
	Net.set_my_name(_name_edit.text)
	for child in _room_box.get_children():
		child.queue_free()
	_found.clear()
	_search_status.text = "방을 찾고 있어요..."
	Net.start_search()
	_show("search")


# ─── 방장 화면 ───

func _build_host() -> void:
	var box := _new_page("host")
	box.position = Vector2(40, 60)
	box.size = Vector2(640, 1180)
	box.add_theme_constant_override("separation", 14)
	_title(box, "🏠 내 방", 52)
	_host_info = _title(box, "", 24)
	_host_info.modulate = Color(1, 1, 1, 0.7)
	# 들어온 사람 목록: 둥근 카드 안에
	var people := PanelContainer.new()
	people.add_theme_stylebox_override("panel", _panel_style(Color(1, 1, 1, 0.07), 22))
	people.custom_minimum_size = Vector2(640, 150)
	box.add_child(people)
	_host_list = Label.new()
	_host_list.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_host_list.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_host_list.add_theme_font_size_override("font_size", 32)
	people.add_child(_host_list)
	_section(box, "▶ 누르면 모두 함께 시작해요")
	# 놀이 카드 2칸씩 (안 되는 놀이는 숨김 → 칸이 앞으로 당겨짐)
	var grid := _grid(box)
	var all: Array = GAMES_QUICK + GAMES_THINK
	var by_id := {}
	for g in all:
		by_id[g[0]] = _game_card(grid, g, Net.start_match.bind(g[0]))
	_start_button = by_id["blocks"]
	_hidden_start_button = by_id["hidden"]
	_party_start_button = by_id["party"]
	_dots_start_button = by_id["dots"]
	_paint_start_button = by_id["paint"]
	_cannon_start_button = by_id["cannon"]
	_bomb_start_button = by_id["bomb"]
	_tactics_start_button = by_id["tactics"]
	_land_start_button = by_id["land"]
	_kingdom_start_button = by_id["kingdom"]
	_line_start_buttons = [by_id["ttt"], by_id["four"]]
	_walls_start_button = by_id["walls"]
	_game_card(grid, ["", "⚙", "순발력 설정", "판 수·팀전·게임 고르기", "#566080"], func(): _open_party_settings("host"))
	_button(box, "나가기", _on_leave_pressed, Color("#8a4a4a")).custom_minimum_size.y = 96


# ─── 방 찾기 화면 ───

func _build_search() -> void:
	var box := _new_page("search")
	_title(box, "🔍 방 찾기")
	_search_status = _title(box, "", 30)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 480)
	box.add_child(scroll)
	_room_box = VBoxContainer.new()
	_room_box.add_theme_constant_override("separation", 16)
	scroll.add_child(_room_box)

	# 자동으로 안 찾아질 때: 방장 화면의 번호를 직접 넣기
	var hint := _title(box, "안 보이면 방장 화면의 번호를 넣어요", 26)
	hint.modulate = Color(1, 1, 1, 0.7)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "192.168.0.1"
	_ip_edit.custom_minimum_size = Vector2(400, 110)
	_ip_edit.add_theme_font_size_override("font_size", 36)
	row.add_child(_ip_edit)
	var go := Button.new()
	go.text = "연결"
	go.custom_minimum_size = Vector2(188, 110)
	go.pressed.connect(func(): _join(_ip_edit.text))
	row.add_child(go)
	box.add_child(row)

	_button(box, "뒤로", _on_leave_pressed, Color("#5a3d3d"))


func _on_room_found(ip: String, room_name: String, count: int) -> void:
	var text := "%s의 방 (%d명)" % [room_name, count]
	if _found.has(ip):
		_found[ip].text = text  # 이미 있는 방은 인원만 바꿈
		return
	var b := _button(_room_box, text, func(): _join(ip), Color("#3d6a4f"))
	b.custom_minimum_size = Vector2(580, 130)
	_found[ip] = b
	_search_status.text = "들어갈 방을 눌러요"


func _join(ip: String) -> void:
	if ip.strip_edges().is_empty():
		return
	_search_status.text = "연결하는 중..."
	Net.join_room(ip)


func _on_joined() -> void:
	_show("guest")
	_refresh_players()


func _on_join_failed() -> void:
	_search_status.text = "연결하지 못했어요. 다시 해 볼까요?"
	# 다시 찾기 시작
	Net.start_search()


# ─── 손님 화면 ───

func _build_guest() -> void:
	var box := _new_page("guest")
	_title(box, "🙌 방에 들어왔어요")
	_guest_list = _title(box, "", 38)
	_guest_list.custom_minimum_size = Vector2(600, 420)
	_title(box, "방장이 시작하기를 기다려요", 30)
	_button(box, "나가기", _on_leave_pressed, Color("#5a3d3d"))


# ─── 공통 ───

func _refresh_players() -> void:
	var lines := []
	var ids: Array = Net.players.keys()
	ids.sort()  # 방장(1)이 맨 위
	for id in ids:
		var mark := "👑 " if id == 1 else "🙂 "
		var me := " (나)" if id == Net.my_id() else ""
		lines.append(mark + str(Net.players[id]) + me)
	var text := "\n".join(lines)
	_host_list.text = text
	_guest_list.text = text
	var can_start := Net.players.size() >= 2
	_start_button.disabled = not can_start
	_card_title(_start_button, "블록 대전" if can_start else "친구 기다림…")
	_hidden_start_button.disabled = not can_start
	_hidden_start_button.visible = can_start   # 친구가 들어오면 두 가지 놀이 중 고를 수 있다
	_party_start_button.disabled = not can_start
	_party_start_button.visible = can_start
	# 왕국 대전은 1:1이라 딱 두 명일 때만
	_kingdom_start_button.visible = Net.players.size() == 2
	_land_start_button.visible = Net.players.size() == 2
	_tactics_start_button.visible = Net.players.size() == 2   # 전술 대전도 1:1
	for b in _line_start_buttons:
		b.visible = Net.players.size() == 2   # OXO·네 알 잇기도 1:1
	_dots_start_button.visible = can_start and Net.players.size() <= 4   # 상자 따먹기는 2~4명
	_paint_start_button.visible = can_start and Net.players.size() <= 4  # 색칠 대전도 2~4명
	_cannon_start_button.visible = can_start and Net.players.size() <= 4 # 포탄 언덕도 2~4명
	_bomb_start_button.visible = can_start and Net.players.size() <= 4   # 폭탄 미로도 2~4명
	_walls_start_button.visible = can_start and Net.players.size() <= 4  # 벽 쌓기도 2~4명
	var ips := Net.local_ips()
	_host_info.text = "내 번호: %s" % (", ".join(ips) if not ips.is_empty() else "없음 (와이파이를 확인해요)")


func _on_leave_pressed() -> void:
	Net.stop_search()
	Net.leave()
	_show("main")


# 숨은그림 찾기 혼자 하기: 총점을 0으로 하고 시작한다 (저장된 단계부터 이어서)
func _on_hidden_pressed() -> void:
	Net.hidden_run_score = 0
	Net.start_practice("hidden")


# ─── 순발력 설정 화면 ───
# 판 수(3·5·7), 팀전, 꼴찌 도움, 나올 미니게임 켜고 끄기. 이 폰에 저장되고,
# 방장이면 대결을 시작할 때 모두에게 이 설정이 전해진다.

var _ps_back := "main"           # 뒤로 누르면 돌아갈 화면
var _ps_rounds: Button
var _ps_team: Button
var _ps_help: Button
var _ps_note: Label
var _ps_games := {}              # 미니게임 이름표 → 켜고 끄는 버튼
const PS_MIN_GAMES := 3          # 최소한 켜 두어야 하는 미니게임 수


func _build_party_settings() -> void:
	var box := _new_page("party_settings")
	box.add_theme_constant_override("separation", 16)
	_title(box, "⚙ 순발력 설정", 48)
	_ps_rounds = _button(box, "", _ps_cycle_rounds, Color("#3a4a78"))
	_ps_team = _button(box, "", _ps_toggle_team, Color("#3a4a78"))
	_ps_help = _button(box, "", _ps_toggle_help, Color("#3a4a78"))
	for b in [_ps_rounds, _ps_team, _ps_help]:
		b.custom_minimum_size.y = 96
		b.add_theme_font_size_override("font_size", 34)
	_title(box, "나올 미니게임 (눌러서 켜고 끄기)", 26)
	# GridContainer: 칸을 정해진 열 수로 줄 맞춰 놓아 주는 상자
	var grid := GridContainer.new()
	grid.columns = 4   # 미니게임이 20개라 4칸씩
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for id in Config.PARTY_GAMES:
		var info: Dictionary = Config.PARTY_GAMES[id]
		var b := Button.new()
		b.custom_minimum_size = Vector2(144, 74)
		b.add_theme_font_size_override("font_size", 19)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_ps_toggle_game.bind(id))   # bind: 누른 게임 이름표를 함께 넘긴다
		grid.add_child(b)
		_ps_games[id] = b
	_ps_note = _title(box, "", 26)
	_ps_note.modulate = Color(1, 0.85, 0.5)
	var back := _button(box, "뒤로", func(): _show(_ps_back), Color("#5a3d3d"))
	back.custom_minimum_size.y = 96


func _open_party_settings(back: String) -> void:
	_ps_back = back
	_ps_note.text = ""
	_ps_refresh()
	_show("party_settings")


func _ps_refresh() -> void:
	var s: Dictionary = Net.party_settings
	_ps_rounds.text = "판 수: %d판" % int(s["rounds"])
	_ps_team.text = "팀전 (4명 이상 짝수): %s" % ("켬" if s["team"] else "끔")
	_ps_help.text = "🎁 꼴찌 도움: %s" % ("켬" if s["help"] else "끔")
	for id in _ps_games:
		var b: Button = _ps_games[id]
		var on: bool = not s["off"].has(id)
		var info: Dictionary = Config.PARTY_GAMES[id]
		b.text = "%s %s" % [info["icon"], info["name"]]
		for state in ["normal", "hover", "pressed"]:
			var st := StyleBoxFlat.new()
			st.bg_color = Color("#3d6a4f") if on else Color("#33363f")
			st.set_corner_radius_all(16)
			b.add_theme_stylebox_override(state, st)
		b.modulate = Color.WHITE if on else Color(1, 1, 1, 0.45)


func _ps_cycle_rounds() -> void:
	var order: Array = Config.PARTY_ROUND_CHOICES
	var now := order.find(int(Net.party_settings["rounds"]))
	Net.party_settings["rounds"] = order[(now + 1) % order.size()]
	Net.save_party_settings()
	_ps_refresh()


func _ps_toggle_team() -> void:
	Net.party_settings["team"] = not Net.party_settings["team"]
	Net.save_party_settings()
	_ps_note.text = "팀전은 4명 이상, 짝수일 때만 돼요 (아니면 개인전)" if Net.party_settings["team"] else ""
	_ps_refresh()


func _ps_toggle_help() -> void:
	Net.party_settings["help"] = not Net.party_settings["help"]
	Net.save_party_settings()
	_ps_note.text = "총점 꼴찌는 다음 판 기록이 조금 좋아져요" if Net.party_settings["help"] else ""
	_ps_refresh()


func _ps_toggle_game(id: String) -> void:
	var off: Array = Net.party_settings["off"]
	if off.has(id):
		off.erase(id)
	else:
		if Config.PARTY_GAMES.size() - off.size() <= PS_MIN_GAMES:
			_ps_note.text = "미니게임은 %d개 이상 켜 두어야 해요" % PS_MIN_GAMES
			return
		off.append(id)
	_ps_note.text = ""
	Net.save_party_settings()
	_ps_refresh()
