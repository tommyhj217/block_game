# ⚔️ 왕국 대전: 카드 표와 판·시간·마나 설정값. 숫자는 여기서만 바꾼다.
# 좌표 단위는 "칸"(타일). 판은 가로 W칸, 세로 H칸. 편 0은 아래, 편 1은 위.
# class_name: 이 이름(KingdomCards)으로 어디서나 상수를 꺼내 쓸 수 있게 한다.
class_name KingdomCards
extends RefCounted

# ─── 판 ───
const W := 18.0
const H := 28.0
const RIVER_TOP := 13.0          # 강이 차지하는 줄 (13~15)
const RIVER_BOTTOM := 15.0
const BRIDGES := [3.5, 14.5]     # 다리 가운데 x (왼쪽 길, 오른쪽 길)
const BRIDGE_HALF := 1.1         # 다리 반 너비
const DEPLOY_MARGIN := 0.5       # 판 가장자리에서 띄우는 거리

# ─── 성 (편 0 기준. 편 1은 위아래를 뒤집은 자리) ───
const KING_POS := Vector2(9.0, 25.4)
const PRINCESS_POS := [Vector2(3.5, 22.3), Vector2(14.5, 22.3)]
const KING := {"hp": 3400, "dmg": 90, "hit": 1.0, "range": 7.0, "radius": 1.6}
const PRINCESS := {"hp": 2000, "dmg": 70, "hit": 0.8, "range": 7.5, "radius": 1.2}
const SPELL_TOWER_RATE := 0.35   # 마법이 성에 주는 피해 비율

# ─── 마나와 시간 ───
const MANA_MAX := 10.0
const MANA_START := 5.0
const MANA_PER_SEC := 1.0 / 2.6  # 2.6초마다 1
const MATCH_TIME := 180.0        # 경기 시간(초)
const DOUBLE_AT := 120.0         # 이 시간부터 마나 2배 (남은 1분)
const OVERTIME := 60.0           # 연장전 시간
const TICK := 0.05               # 계산 한 걸음 (초). 1초에 20번
const DEPLOY_TIME := 1.0         # 놓은 뒤 준비 시간
const SIGHT := 5.5               # 병사가 적을 알아보는 거리
const HAND_SIZE := 4

# ─── 카드 ───
# kind: "unit"(병사), "building"(건물), "spell"(마법)
# count: 몇 마리, hp: 체력, dmg: 한 번 공격 피해, hit: 공격 간격(초), range: 사거리(칸, 0.7 안팎은 근접)
# speed: 칸/초, radius: 몸 크기, mass: 밀 때 무게, air: 하늘에 뜸
# targets: "ground"(땅만), "any"(땅·하늘), "buildings"(건물·성만)
# splash: 범위 반지름 (0이면 한 명만), proj: 날아가는 것 ("" = 근접, "arrow", "orb", "fire")
# 마법: radius(범위), dmg, freeze(얼리는 초), travel(날아가는 시간)
const CARDS := {
	"knight": {"icon": "🤺", "name": "검사", "cost": 3, "kind": "unit", "count": 1,
		"hp": 950, "dmg": 115, "hit": 1.2, "range": 0.7, "speed": 1.2, "radius": 0.5, "mass": 4.0,
		"air": false, "targets": "ground", "splash": 0.0, "proj": "",
		"desc": "튼튼하고 고른 힘"},
	"archers": {"icon": "🧝", "name": "궁수 둘", "cost": 3, "kind": "unit", "count": 2,
		"hp": 260, "dmg": 62, "hit": 1.0, "range": 5.0, "speed": 1.2, "radius": 0.4, "mass": 1.5,
		"air": false, "targets": "any", "splash": 0.0, "proj": "arrow",
		"desc": "하늘도 쏘는 원거리"},
	"skeletons": {"icon": "💀", "name": "해골 떼", "cost": 2, "kind": "unit", "count": 5,
		"hp": 75, "dmg": 60, "hit": 1.0, "range": 0.6, "speed": 1.6, "radius": 0.3, "mass": 0.6,
		"air": false, "targets": "ground", "splash": 0.0, "proj": "",
		"desc": "싸고 많아서 큰 병사를 잡음"},
	"bats": {"icon": "🦇", "name": "박쥐 떼", "cost": 2, "kind": "unit", "count": 4,
		"hp": 65, "dmg": 55, "hit": 1.1, "range": 0.6, "speed": 2.0, "radius": 0.3, "mass": 0.5,
		"air": true, "targets": "any", "splash": 0.0, "proj": "",
		"desc": "빠르게 나는 무리"},
	"golem": {"icon": "🗿", "name": "돌 거인", "cost": 5, "kind": "unit", "count": 1,
		"hp": 3100, "dmg": 170, "hit": 1.5, "range": 0.8, "speed": 0.8, "radius": 0.85, "mass": 18.0,
		"air": false, "targets": "buildings", "splash": 0.0, "proj": "",
		"desc": "성만 노리는 아주 튼튼한 거인"},
	"rhino": {"icon": "🦏", "name": "돌진 코뿔소", "cost": 4, "kind": "unit", "count": 1,
		"hp": 1250, "dmg": 210, "hit": 1.5, "range": 0.8, "speed": 2.0, "radius": 0.65, "mass": 8.0,
		"air": false, "targets": "buildings", "splash": 0.0, "proj": "",
		"desc": "빠르게 성으로 돌진"},
	"wizard": {"icon": "🧙", "name": "마법사", "cost": 5, "kind": "unit", "count": 1,
		"hp": 560, "dmg": 150, "hit": 1.4, "range": 5.0, "speed": 1.2, "radius": 0.45, "mass": 3.0,
		"air": false, "targets": "any", "splash": 1.5, "proj": "orb",
		"desc": "무리를 한꺼번에 공격"},
	"dragon": {"icon": "🐉", "name": "아기 용", "cost": 4, "kind": "unit", "count": 1,
		"hp": 950, "dmg": 110, "hit": 1.6, "range": 3.5, "speed": 1.6, "radius": 0.6, "mass": 5.0,
		"air": true, "targets": "any", "splash": 1.2, "proj": "fire",
		"desc": "나는 용, 땅 무리에 강함"},
	"bear": {"icon": "🐻", "name": "곰 전사", "cost": 4, "kind": "unit", "count": 1,
		"hp": 1850, "dmg": 150, "hit": 1.4, "range": 0.8, "speed": 1.0, "radius": 0.7, "mass": 10.0,
		"air": false, "targets": "ground", "splash": 0.0, "proj": "",
		"desc": "묵직한 근접 탱커"},
	"tower": {"icon": "🗼", "name": "화살탑", "cost": 4, "kind": "building", "count": 1,
		"hp": 1150, "dmg": 85, "hit": 0.9, "range": 6.0, "speed": 0.0, "radius": 0.9, "mass": 999.0,
		"air": false, "targets": "any", "splash": 0.0, "proj": "arrow", "life": 30.0,
		"desc": "30초 동안 지키는 탑, 하늘도 쏨"},
	"fireball": {"icon": "🔥", "name": "불덩이", "cost": 4, "kind": "spell",
		"radius": 2.5, "dmg": 480, "freeze": 0.0, "travel": 0.8,
		"desc": "큰 폭발 (성에는 약하게)"},
	"arrows": {"icon": "🏹", "name": "화살비", "cost": 3, "kind": "spell",
		"radius": 3.5, "dmg": 190, "freeze": 0.0, "travel": 1.0,
		"desc": "넓은 곳의 작은 무리 싹쓸이"},
	"freeze": {"icon": "❄️", "name": "얼음", "cost": 3, "kind": "spell",
		"radius": 3.0, "dmg": 60, "freeze": 3.0, "travel": 0.0,
		"desc": "3초 동안 얼림 (성도)"},
}
# 카드 순서 (준비 화면에 보이는 순서, 네트워크로 보낼 때 번호)
const ORDER := ["knight", "archers", "skeletons", "bats", "golem", "rhino", "wizard", "dragon", "bear", "tower", "fireball", "arrows", "freeze"]
const DECK_SIZE := 8
const DEFAULT_DECK := ["knight", "archers", "skeletons", "bats", "rhino", "wizard", "fireball", "arrows"]

# ─── 혼자 하기 상대 ───
# think: 생각하는 간격(초), smart: 상성에 맞는 카드를 고르는 비율, push: 공격을 시작하는 마나
const AI_LEVELS := [
	{"name": "쉬움", "think": [1.4, 2.4], "smart": 0.35, "push": 9.5, "defend_from": 19.0},
	{"name": "보통", "think": [0.8, 1.5], "smart": 0.7, "push": 8.0, "defend_from": 15.5},
	{"name": "어려움", "think": [0.45, 0.9], "smart": 0.95, "push": 7.0, "defend_from": 14.5},
]
const AI_DECKS := [
	["knight", "archers", "skeletons", "bats", "rhino", "wizard", "fireball", "arrows"],
	["golem", "wizard", "dragon", "skeletons", "archers", "tower", "arrows", "freeze"],
	["bear", "rhino", "bats", "knight", "dragon", "tower", "fireball", "arrows"],
]

# ─── 감정 표현 ───
const EMOTES := ["👍", "😂", "😱", "😤"]


static func card(id: String) -> Dictionary:
	return CARDS[id]


static func index_of(id: String) -> int:
	return ORDER.find(id)


# 편(side)에 맞게 자리를 뒤집는다. 편 1은 위쪽이라 x·y를 모두 뒤집는다 (180° 돌림)
static func for_side(p: Vector2, side: int) -> Vector2:
	return p if side == 0 else Vector2(W - p.x, H - p.y)


# 덱이 올바른지 (8장, 서로 다른 카드, 있는 카드만)
static func valid_deck(deck: Array) -> bool:
	if deck.size() != DECK_SIZE:
		return false
	var seen := {}
	for id in deck:
		if not CARDS.has(id) or seen.has(id):
			return false
		seen[id] = true
	return true
