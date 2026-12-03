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
	bg.color = Config.SCREEN_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 화면 비율이 달라도 내용이 가운데 오도록 720x1280 무대 안에 놓는다 (game.gd와 같은 방식)
	_stage = Control.new()
	_stage.size = Vector2(720, 1280)
	add_child(_stage)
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
	for state in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = color
		if state == "pressed":
			s.bg_color = color.lightened(0.25)
		elif state == "disabled":
			s.bg_color = color.darkened(0.5)
		s.set_corner_radius_all(28)
		b.add_theme_stylebox_override(state, s)
	b.pressed.connect(callback)
	box.add_child(b)
	return b


func _show(page_name: String) -> void:
	_page = page_name
	for key in _pages:
		_pages[key].visible = key == page_name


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

func _build_main() -> void:
	var box := _new_page("main")
	_title(box, "와르르\n블록 대전", 60)

	var name_row := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = "내 이름"
	name_label.custom_minimum_size = Vector2(170, 0)
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.text = Net.my_name
	_name_edit.max_length = 8
	_name_edit.custom_minimum_size = Vector2(430, 100)
	_name_edit.add_theme_font_size_override("font_size", 40)
	_name_edit.text_changed.connect(func(t): Net.set_my_name(t))
	name_row.add_child(_name_edit)
	box.add_child(name_row)

	_button(box, "🏠 방 만들기", _on_host_pressed, Color("#3d6a4f")).custom_minimum_size.y = 88
	_button(box, "🔍 방 찾기", _on_search_pressed, Color("#3a4a78")).custom_minimum_size.y = 88
	# 혼자 하는 놀이 네 가지: 2×2 칸 (GridContainer = 정해진 열 수로 줄 맞춰 놓는 상자)
	box.add_theme_constant_override("separation", 16)   # 놀이가 많아서 줄 사이를 조금 좁힘
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	for b in [
		_button(grid, "🛡️ 전술 대전", func(): Net.start_practice("tactics"), Color("#4f6a2f")),
		_button(grid, "💣 폭탄 미로", func(): Net.start_practice("bomb"), Color("#8a3a3a")),
		_button(grid, "💥 포탄 언덕", func(): Net.start_practice("cannon"), Color("#2f6f8a")),
		_button(grid, "🎨 색칠 대전", func(): Net.start_practice("paint"), Color("#7a3f8a")),
		_button(grid, "📦 상자 따먹기", func(): Net.start_practice("dots"), Color("#8a5a2b")),
		_button(grid, "🗺️ 영토 작전", func(): Net.start_practice("land"), Color("#3f6f3a")),
		_button(grid, "⚔️ 왕국 대전", func(): Net.start_practice("kingdom"), Color("#2f5f8a")),
		_button(grid, "🎮 블록 연습", func(): Net.start_practice("blocks"), Color("#5a4a78")),
		_button(grid, "🖼 숨은그림", _on_hidden_pressed, Color("#6a5a3d")),
		_button(grid, "⚡ 순발력", func(): Net.start_practice("party"), Color("#7a4a3a")),
		_button(grid, "⚙ 순발력 설정", func(): _open_party_settings("main"), Color("#4a4f63")),
	]:
		b.custom_minimum_size = Vector2(294, 76)
		b.add_theme_font_size_override("font_size", 30)

	_main_message = _title(box, "", 30)
	var help := _title(box, "같이 하려면 한 명이 핫스팟을 켜고\n다른 사람은 그 와이파이에 연결해요", 26)
	help.modulate = Color(1, 1, 1, 0.7)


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
	_title(box, "🏠 내 방")
	_host_info = _title(box, "", 28)
	_host_list = _title(box, "", 38)
	_host_list.custom_minimum_size = Vector2(600, 180)
	# 놀이 버튼이 많아서 2칸씩 줄 맞춰 놓는다 (안 되는 놀이는 숨김 → 칸이 앞으로 당겨짐)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	_start_button = _button(grid, "▶ 블록 대전", func(): Net.start_match("blocks"), Color("#3d6a4f"))
	_hidden_start_button = _button(grid, "▶ 숨은그림", func(): Net.start_match("hidden"), Color("#6a5a3d"))
	_party_start_button = _button(grid, "▶ 순발력", func(): Net.start_match("party"), Color("#7a4a3a"))
	_dots_start_button = _button(grid, "▶ 📦 상자 따먹기", func(): Net.start_match("dots"), Color("#8a5a2b"))
	_paint_start_button = _button(grid, "▶ 🎨 색칠 대전", func(): Net.start_match("paint"), Color("#7a3f8a"))
	_cannon_start_button = _button(grid, "▶ 💥 포탄 언덕", func(): Net.start_match("cannon"), Color("#2f6f8a"))
	_bomb_start_button = _button(grid, "▶ 💣 폭탄 미로", func(): Net.start_match("bomb"), Color("#8a3a3a"))
	_tactics_start_button = _button(grid, "▶ 🛡️ 전술 (1:1)", func(): Net.start_match("tactics"), Color("#4f6a2f"))
	_land_start_button = _button(grid, "▶ 🗺️ 영토 (1:1)", func(): Net.start_match("land"), Color("#3f6f3a"))
	_kingdom_start_button = _button(grid, "▶ ⚔️ 왕국 (1:1)", func(): Net.start_match("kingdom"), Color("#2f5f8a"))
	_button(grid, "⚙ 순발력 설정", func(): _open_party_settings("host"), Color("#4a4f63"))
	for c in grid.get_children():
		c.custom_minimum_size = Vector2(294, 96)
		c.add_theme_font_size_override("font_size", 30)
	_button(box, "나가기", _on_leave_pressed, Color("#5a3d3d")).custom_minimum_size.y = 100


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
	_start_button.text = "▶ 블록 대전" if can_start else "친구를 기다려요"
	_hidden_start_button.disabled = not can_start
	_hidden_start_button.visible = can_start   # 친구가 들어오면 두 가지 놀이 중 고를 수 있다
	_party_start_button.disabled = not can_start
	_party_start_button.visible = can_start
	# 왕국 대전은 1:1이라 딱 두 명일 때만
	_kingdom_start_button.visible = Net.players.size() == 2
	_land_start_button.visible = Net.players.size() == 2
	_tactics_start_button.visible = Net.players.size() == 2   # 전술 대전도 1:1
	_dots_start_button.visible = can_start and Net.players.size() <= 4   # 상자 따먹기는 2~4명
	_paint_start_button.visible = can_start and Net.players.size() <= 4  # 색칠 대전도 2~4명
	_cannon_start_button.visible = can_start and Net.players.size() <= 4 # 포탄 언덕도 2~4명
	_bomb_start_button.visible = can_start and Net.players.size() <= 4   # 폭탄 미로도 2~4명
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
