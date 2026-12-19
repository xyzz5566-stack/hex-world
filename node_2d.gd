extends Node2D
# 無限六邊形拼接：純觸控操作，底部按鈕取代所有鍵盤輸入

const HEX_SIZE := 60.0 # 六邊形外接圓半徑（Pointy-top）
const ISO_Y := 0.56 # 斜視壓扁係數（偽 2.5D，對齊參考圖的近等角視角）
const BASE_DEPTH := 9.0 # 底座厚度（視角壓平後收薄，避免側面過重）
const DIRS := [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]

enum Terrain { CITY, FOREST, LAKE }

const TERRAIN_COLORS := [
	Color(0.86, 0.81, 0.71), # CITY 淺砂土（城市＝旱地＋建築）
	Color(0.56, 0.82, 0.31), # FOREST 明亮草綠
	Color(0.23, 0.66, 0.87), # LAKE 天空藍湖水
]
const TERRAIN_SHORT := ["C", "F", "L"]

# 每局隨機風格主題（各抽 1 種，未來對應換圖）
const STYLE_NAMES := [
	["中國傳統", "歐式城堡", "美式摩天樓"],
	["秋楓", "春花", "冬雪"],
	["冰湖", "藍湖"],
]
# 風格色調（乘上地形基色做微調）
# 只做 ±6% 的明度／色溫偏移：地形色相鎖死，否則「冬雪森林」會像冰湖、
# 「美式摩天樓」會像湖泊，配對辨識度直接崩掉。風格差異交給 props 表現。
const STYLE_TINTS := [
	[Color(1.00, 0.97, 0.92), Color(0.98, 0.98, 1.00), Color(0.96, 0.97, 1.00)],
	[Color(1.00, 0.96, 0.90), Color(0.96, 1.00, 0.95), Color(0.94, 0.98, 1.00)],
	[Color(0.94, 0.99, 1.00), Color(0.97, 1.00, 1.00)],
]

# 每局抽一個「氛圍主題」：決定天空色與整體光色，地形形制仍各自抽。
# 一致感（一局＝一個世界）＋變化量（形制還是會換）兩者兼顧，且不需要新美術。
const THEME_NAMES := ["晴日", "黃昏", "雨霧", "極光夜"]
# 天空底色（預設清除色），差異可以大，只影響背景不影響辨識
const THEME_SKY := [
	Color(0.42, 0.74, 0.81),
	Color(0.94, 0.66, 0.48),
	Color(0.62, 0.68, 0.72),
	Color(0.20, 0.22, 0.40),
]
# 光色乘數：只 ±6%，地形色相鎖死（否則冬雪森林會像冰湖，配對辨識崩掉）
const THEME_TINTS := [
	Color(1.00, 1.00, 1.00),
	Color(1.05, 1.00, 0.94),
	Color(0.96, 0.98, 1.00),
	Color(0.94, 0.96, 1.04),
]

var grid_data := {} # { Vector2i: { terrain, rotation, node, match_count } }
var place_order: Array[Vector2i] = []

var preview_tile: Node2D = null
var preview_coord := Vector2i.ZERO
var preview_rotation := 0
var preview_sectors: Array = []
var next_sectors: Array = []
var next_preview: Node2D = null # 右下角迷你六邊形
var pending_preview: Array = [] # 待放預覽的扇形（換格時沿用以保留保留格交換成果）
var hold_sectors: Array = [] # 保留格（左下角）
var hold_preview: Node2D = null # 左下角保留格迷你六邊形
var hold_button: Button = null

var free_undo_left := 5
var undo_button: Button = null

# Camera2D 拖曳／縮放
var camera: Camera2D = null
const ROTATE_DRAG_PX := 40.0 # 每位移 40px 旋轉一格（基準值）
# 地形出現率
const PURE_CHANCE := 0.40 # 1 種地形（如 CCC）
const TWO_TYPE_CHANCE := 0.40 # 2 種地形（如 CCF）
# 拖曳旋轉的磁吸門檻（依當前匹配邊數動態調整）
const ROTATE_PX_LOOSE := 55.0 # 舊相對模式門檻（方向式旋轉不使用，保留備用）
const ROTATE_PX_MID := 80.0 # 舊相對模式門檻（方向式旋轉不使用，保留備用）
const ROTATE_PX_TIGHT := 110.0 # 舊相對模式門檻（方向式旋轉不使用，保留備用）
const ROTATE_DEAD_DEG := 12.0 # 方向式旋轉死區（度）：避免扇形邊界抖動
# 每日挑戰模式獨立的出現率（純色 / 雙色 / 三色）
const DAILY_PURE_CHANCE := 0.20
const DAILY_TWO_TYPE_CHANCE := 0.45
const DRAG_THRESHOLD := 10.0 # 位移門檻：超過即視為拖曳
const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0
var rotate_drag_active := false
var rotate_drag_moved := false # 這次拖曳是否真的轉過格
var last_tap_coord := Vector2i(99999, 99999) # 上次點擊的格（連點判斷用）
var last_tap_ms := 0
var rotate_drag_accum := 0.0
var dragging := false
var drag_moved := false
var drag_total := 0.0
var restart_button: Button = null # 左上角重開（每日挑戰卡關用）
var result_panel: Control = null # 每日挑戰結算卡片
var result_shown := false
var result_backdrop: Control = null # 點擊卡片外部關閉用
var last_earned := 0
var last_extra := 0
var last_prev_best := 0
var daily_result_available := false # 本日已結算，可重看結算卡片
var show_result_button: Button = null # 關掉結算卡片後可再叫出來欣賞成果
var link_flash_tween: Tween = null
const LINK_REST_ALPHA := 0.34 # 色帶靜置透明度：只是「連起來了」的淡提示，不再是一片亮到刺眼的高亮
var ui_root: Control = null # UI 根層（結算卡片掛這裡）
var daily_gem_day := 0 # 每日寶石結算對應的日期種子（同一天只結算一次）
var daily_gem_earned := 0 # 該日已領的每日寶石（重玩只補差額，不重複發）
var best_daily := 0 # 每日挑戰歷史最高分（存檔）
var daily_cleared := 0 # 每日挑戰完成次數（存檔）
var round_milestone_awarded := 0 # 本局已發放的里程碑段數
const SAVE_PATH := "user://hexworld_save.cfg"

# ---- 音效（程式合成 wav，無版權問題）----
const SFX_DIR := "res://assets/sfx/"
var sfx := {} # name -> AudioStream
var sfx_player: AudioStreamPlayer = null
var muted := false
var mute_button: Button = null

# ---- 經濟設定（可調；目標：無課約 20 天買到一個新外觀）----
const GEM_DAILY_BASE := 10 # 完成每日挑戰的基本寶石
const GEM_DAILY_SCORE_DIV := 350 # 每 350 分多 1 顆
const GEM_DAILY_CAP := 20 # 單日上限
const GEM_MILESTONE_STEP := 1000 # 每 1000 分里程碑
const GEM_MILESTONE_REWARD := 2 # 每個里程碑給的寶石
const SKIN_PRICE := 280 # 單一外觀售價（約等於 20 天無課產量）
var touches := {} # 手指 index -> 螢幕座標
var pinch_dist := -1.0

# 分數與每日模式
var hud_label: Label = null
var theme_label: Label = null # 本局風格（氛圍主題）小字
var score := 0
var tiles_left := -1 # -1 表示無限
var is_daily_mode := false
var daily_seed := 0
var rng := RandomNumberGenerator.new()

# 每局風格與寶石里程碑
var style_idx := [0, 0, 0]
var style_tints := [Color.WHITE, Color.WHITE, Color.WHITE]
var theme_idx := 0 # 本局氛圍主題（THEME_NAMES 索引）
var gems := 0
var highest_score := 0 # 復原不回退，避免重複刷寶石
var round_over := false
var mode_button: Button = null

# 連線提示與邊緣融合圖層
var hint_layer: Node2D = null # 合法空位的淡色六邊提示
var bag: Array = [] # 保底抽牌袋（每 10 塊一袋）
var last_sectors: Array = [] # 上一塊抽到的地形（無限模式防連抽用）
var mode_states := {} # { is_daily_mode(bool): 盤面快照 }，切換模式時各自保留進度
var preview_links: Node2D = null # 預覽時的即時連線提示
var edge_links: Node2D = null # 已放置地塊的同地形連通色帶


func _ready() -> void:
	camera = get_node_or_null("Camera2D") as Camera2D
	hint_layer = Node2D.new()
	hint_layer.name = "LegalHints"
	hint_layer.z_index = -300 # 永遠畫在地塊與底座之後
	add_child(hint_layer)
	preview_links = Node2D.new()
	preview_links.name = "PreviewLinks"
	add_child(preview_links)
	edge_links = Node2D.new()
	edge_links.name = "EdgeLinks"
	add_child(edge_links)
	_apply_ui_font()
	_load_progress()
	_build_ui()
	_init_sfx()
	_init_bgm()
	_start_round()


# 套用中文字型（從 slime-idle 複製而來），避免網頁版亂碼
func _apply_ui_font() -> void:
	var path := "res://assets/fonts/ui_font.ttf"
	if not FileAccess.file_exists(path):
		return
	var f := FontFile.new()
	f.data = FileAccess.get_file_as_bytes(path)
	if f.data.is_empty():
		return
	var th := Theme.new()
	th.default_font = f
	th.default_font_size = 24
	# 套到視窗根層，所有 Label / Button 都吃得到
	get_window().theme = th


# 開新一局：清空地圖、重設分數與種子
func _start_round() -> void:
	for c in grid_data.keys():
		var n: Node2D = grid_data[c]["node"]
		if is_instance_valid(n):
			n.queue_free()
	grid_data.clear()
	place_order.clear()
	if preview_tile and is_instance_valid(preview_tile):
		preview_tile.queue_free()
	preview_tile = null
	_clear_preview_links()
	round_over = false
	_close_result_panel()
	if show_result_button:
		show_result_button.visible = false # 新局不顯示「看成績」，等這局結算後再出現
	score = 0
	highest_score = 0
	# 寶石是跨局的永久貨幣，不在開新局時歸零
	round_milestone_awarded = 0
	free_undo_left = 5
	if undo_button:
		undo_button.text = "返回 (%d)" % free_undo_left

	# 每日模式固定當天種子，無限模式每局隨機
	rng = RandomNumberGenerator.new()
	daily_seed = int(Time.get_date_string_from_system().replace("-", ""))
	if is_daily_mode:
		rng.seed = daily_seed
		tiles_left = 60
	else:
		rng.randomize()
		tiles_left = -1
	_roll_styles()
	# 每局風格會變，貼圖快取（含「查無此檔」的紀錄）要跟著失效重掃
	sector_tex_cache.clear()
	bag = []
	last_sectors = []
	next_sectors = _draw_sectors()
	# 新局清空保留格並解鎖
	pending_preview = []
	hold_sectors = []
	_refresh_hold_preview()
	_update_hold_button()

	# 三塊起始地塊（不列入復原紀錄）
	_place_initial(Vector2i(0, 0), Terrain.CITY)
	_place_initial(Vector2i(1, 0), Terrain.FOREST)
	_place_initial(Vector2i(0, 1), Terrain.LAKE)
	for c in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		_recalculate_tile_and_neighbors(c, false)
	_draw_edge_links()
	_refresh_next_preview()
	_refresh_legal_hints()
	_update_hud()


# 每局抽一次：氛圍主題 + 三種地形形制
func _roll_styles() -> void:
	theme_idx = rng.randi() % THEME_NAMES.size()
	_apply_theme()
	for t in 3:
		style_idx[t] = rng.randi() % STYLE_NAMES[t].size()
		# 把主題光色乘進地形色調，_terrain_color() 與 props 都會吃到，不必另寫分支
		style_tints[t] = STYLE_TINTS[t][style_idx[t]] * THEME_TINTS[theme_idx]


# 套用本局氛圍：改天空清除色（純渲染設定，不新增節點）
func _apply_theme() -> void:
	var sky: Color = THEME_SKY[theme_idx % THEME_SKY.size()]
	RenderingServer.set_default_clear_color(sky)


func _place_initial(coord: Vector2i, terrain: int) -> void:
	var secs: Array = [terrain, terrain, terrain]
	var node := _make_tile(coord, secs, 0)
	grid_data[coord] = {
		"terrain": terrain,
		"rotation": 0,
		"node": node,
		"match_count": 0,
		"score": 0,
		"sectors": secs,
	}
	_set_label(node, secs, 0)
func _next_terrain() -> int:
	return rng.randi() % 3


# 依本模式權重抽 3 個扇形地形（不經袋子，袋子補牌用）
func _random_sectors() -> Array:
	return _roll_sectors_by_chance()


# ---------- 保底抽牌袋（每 10 塊一袋） ----------

# 從袋子抽下一塊；用完自動補袋並洗牌
func _draw_sectors() -> Array:
	if bag.is_empty():
		bag = _build_bag()
	if bag.is_empty():
		# 極端防呆：袋子仍空就直接回一組，避免 pop_front 崩潰
		var fallback: Array = _make_pure()
		last_sectors = fallback.duplicate()
		return fallback
	var pick: Array = bag.pop_front()
	if pick.size() < 3:
		pick = _make_pure()
	if not is_daily_mode:
		# 無限模式：袋子洗完後，三色與雙色合計最多 2 張（其餘必為純色），
		# 避免雙色/三色過多造成場上無法連接；防連抽：同樣純色或連續兩張花牌都不行
		if _violates_streak(pick, last_sectors):
			var swapped := false
			for i in bag.size():
				if not _violates_streak(bag[i], last_sectors) and not _violates_streak(pick, bag[i]):
					var tmp = bag[i]
					bag[i] = pick
					pick = tmp
					swapped = true
					break
			if not swapped:
				# 袋內都不合：重抽（硬上限 20 次，超過直接放行）
				for _i in 20:
					var cand: Array = _random_sectors()
					if not _violates_streak(cand, last_sectors):
						pick = cand
						break
	last_sectors = pick.duplicate()
	if not is_daily_mode:
		pick = _ensure_placeable(pick)
		last_sectors = pick.duplicate()
	return pick


# 判斷新的一塊是否違反連續限制（僅無限模式使用）
func _violates_streak(cand: Array, prev: Array) -> bool:
	if prev.is_empty() or cand.is_empty():
		return false
	var kind_c: int = _sector_kind(cand)
	var kind_p: int = _sector_kind(prev)
	# 無限模式：雙色與三色都算「花牌」，不可連續出現
	if not is_daily_mode and kind_c >= 2 and kind_p >= 2:
		return true
	if kind_c == 3 and kind_p == 3:
		return true # 不可連續兩個三色
	if kind_c == 1 and kind_p == 1:
		# 純色時：地形一模一樣才禁止
		return int(cand[0]) == int(prev[0])
	return false


# 檢查這組扇形是否能與目前盤面至少一條相鄰邊配對（轉任何角度都算）
func _has_any_connection(secs: Array) -> bool:
	for coord in grid_data.keys():
		for rot in 6:
			var entry := {"sectors": secs, "rotation": rot}
			for dir_i in 6:
				var nb: Vector2i = coord + DIRS[dir_i]
				if not grid_data.has(nb):
					continue
				var mine: int = _sector_terrain_at(entry, _dir_to_edge(dir_i))
				var theirs: int = _sector_terrain_at(grid_data[nb], _dir_to_edge((dir_i + 3) % 6))
				if mine == theirs:
					return true
	return false


# 無限模式保險：抽到完全接不上的方塊就重抽，保證至少有一面可連接
func _ensure_placeable(secs: Array) -> Array:
	if secs.is_empty() or grid_data.is_empty():
		return secs
	if _has_any_connection(secs):
		return secs
	for _i in 30:
		var cand: Array = _random_sectors()
		if _has_any_connection(cand):
			return cand
	return secs


# 1 = 純色、2 = 兩種、3 = 三種
func _sector_kind(secs: Array) -> int:
	var uniq := {}
	for t in secs:
		uniq[int(t)] = true
	return uniq.size()


# 建立一袋 10 塊：必含指定數量，其餘依本模式機率補齊後洗牌
func _build_bag() -> Array:
	var items: Array = []
	if not is_daily_mode:
		# 無限模式：每袋 10 塊固定 2 張三色、2 張雙色、6 張純色，
		# 花牌（雙色/三色）占比降為 40%，避免場上接不起來。
		for _i in 2:
			items.append(_make_three())
		for _i in 2:
			items.append(_make_two())
		for _i in 6:
			items.append(_make_pure())
		_shuffle_sectors(items)
		return items
	# 每日模式維持原本：3 張三色、3 張雙色，其餘依機率補齊
	for _i in 3:
		items.append(_make_three())
	for _i in 3:
		items.append(_make_two())
	var guard: int = 0
	while items.size() < 10 and guard < 40:
		guard += 1
		items.append(_roll_sectors_by_chance())
	while items.size() < 10:
		items.append(_make_pure())
	_shuffle_sectors(items)
	return items


# 依本模式機率抽一塊（純色 / 雙色 / 三色）
func _roll_sectors_by_chance() -> Array:
	var pure_chance: float = DAILY_PURE_CHANCE if is_daily_mode else PURE_CHANCE
	var two_chance: float = DAILY_TWO_TYPE_CHANCE if is_daily_mode else TWO_TYPE_CHANCE
	var roll: float = rng.randf()
	if roll < pure_chance:
		return _make_pure()
	if roll < pure_chance + two_chance:
		return _make_two()
	return _make_three()


func _make_pure() -> Array:
	var only: int = _next_terrain()
	return [only, only, only]


func _make_two() -> Array:
	var a: int = _next_terrain()
	var b: int = (a + 1 + rng.randi() % 2) % 3 # 保證與 a 不同
	var secs: Array = [a, b, a if rng.randf() < 0.5 else b]
	_shuffle_sectors(secs)
	return secs


func _make_three() -> Array:
	var secs: Array = [0, 1, 2]
	_shuffle_sectors(secs)
	return secs


# 就地洗牌（Fisher–Yates，用本局 rng 保持每日模式可重現）
func _shuffle_sectors(secs: Array) -> void:
	for i in range(secs.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp = secs[i]
		secs[i] = secs[j]
		secs[j] = tmp


# 方向索引 -> 幾何邊索引（Pointy-top：E,NE,NW,W,SW,SE 對應 5,4,3,2,1,0）
func _dir_to_edge(dir_idx: int) -> int:
	return 5 - dir_idx


# 旋轉後，幾何邊 geo_edge 由本地哪個扇形負責（每 2 邊一個扇形）
func _sector_terrain_at(entry: Dictionary, geo_edge: int) -> int:
	var secs: Array = entry["sectors"]
	if secs.size() < 3:
		return -1 # 防呆：資料不完整時不取值，避免 Index out of bounds
	var rot: int = int(entry["rotation"])
	var local_edge: int = (geo_edge - rot + 6) % 6
	return int(secs[clampi(int(local_edge / 2), 0, 2)])


# 該格 6 邊中，與鄰居扇形地形相符的邊數
func _count_edge_matches(coord: Vector2i) -> int:
	if not grid_data.has(coord):
		return 0
	var entry: Dictionary = grid_data[coord]
	var m: int = 0
	for i in 6:
		var nb: Vector2i = coord + DIRS[i]
		if not grid_data.has(nb):
			continue
		if _sector_terrain_at(entry, _dir_to_edge(i)) == _sector_terrain_at(grid_data[nb], _dir_to_edge((i + 3) % 6)):
			m += 1
	return m


# 地形最終色：基色 × 本局風格色調（明確回傳 Color，避免型別推斷失敗）
func _terrain_color(terrain: int) -> Color:
	var base: Color = TERRAIN_COLORS[terrain]
	var tint: Color = style_tints[terrain]
	return base * tint


# ---------- 座標換算 ----------

func _hex_to_pixel(c: Vector2i) -> Vector2:
	var p := Vector2(HEX_SIZE * sqrt(3.0) * (c.x + c.y * 0.5), HEX_SIZE * 1.5 * c.y)
	return _flatten(p)


# 只壓扁 Y，做出斜視角
func _flatten(p: Vector2) -> Vector2:
	return Vector2(p.x, p.y * ISO_Y)


func _pixel_to_hex(p: Vector2) -> Vector2i:
	var up := Vector2(p.x, p.y / ISO_Y) # 先還原壓扁的 Y
	var q := (sqrt(3.0) / 3.0 * up.x - up.y / 3.0) / HEX_SIZE
	var r := (2.0 / 3.0 * up.y) / HEX_SIZE
	return _axial_round(q, r)


func _axial_round(qf: float, rf: float) -> Vector2i:
	var sf := -qf - rf
	var q := int(round(qf))
	var r := int(round(rf))
	var s := int(round(sf))
	var dq := absf(q - qf)
	var dr := absf(r - rf)
	var ds := absf(s - sf)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(q, r)


# ---------- 地塊建立 ----------

func _hex_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60.0 * i + 30.0) # Pointy-top 頂點
		pts.append(_flatten(Vector2(cos(a), sin(a)) * HEX_SIZE))
	return pts


# 第 i 個頂點（已壓扁）
func _hex_vertex(i: int) -> Vector2:
	var a := deg_to_rad(60.0 * i + 30.0)
	return _flatten(Vector2(cos(a), sin(a)) * HEX_SIZE)


func _make_tile(coord: Vector2i, sectors: Array, rotation: int) -> Node2D:
	var tile := Node2D.new()
	tile.name = "Tile"
	tile.position = _hex_to_pixel(coord)
	# 節點永遠不旋轉：斜視外框與底座必須貼平地面
	tile.rotation_degrees = 0.0
	# y 越小越後面，下方地塊蓋在前面
	tile.z_index = clampi(int(tile.position.y / 10.0), -200, 200)

	tile.add_child(_build_hex_visual(sectors, rotation))

	var lbl := Label.new()
	lbl.name = "InfoLabel"
	lbl.position = Vector2(-HEX_SIZE, -12.0)
	lbl.size = Vector2(HEX_SIZE * 2.0, 24.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	lbl.add_theme_constant_override("outline_size", 4)
	tile.add_child(lbl)

	add_child(tile)
	return tile


# 底座 + 三個扇形；旋轉只改扇形頂點索引，不動節點
# with_props=false 時只畫純色扇形（迷你預覽用）
func _build_hex_visual(sectors: Array, rotation: int, with_props := true) -> Node2D:
	var visual := Node2D.new()
	visual.name = "Visual"

	var pts := _hex_points()
	var side := PackedVector2Array()
	for v in pts:
		side.append(v)
	for i in range(pts.size() - 1, -1, -1):
		side.append(pts[i] + Vector2(0.0, BASE_DEPTH))
	var base := Polygon2D.new()
	base.name = "Base"
	base.polygon = side
	base.color = Color(0.93, 0.96, 1.0, 1.0) # 淡藍白側壁（參考圖的邊緣高光感）
	visual.add_child(base)

	# 地塊外緣極細白邊：讓相鄰地塊之間有清楚的分界，不會糊成一團
	var rim := Line2D.new()
	var rim_pts := PackedVector2Array(pts)
	rim_pts.append(pts[0])
	rim.points = rim_pts
	rim.width = 2.0
	rim.default_color = Color(1, 1, 1, 0.55)
	rim.antialiased = true
	visual.add_child(rim)

	var fan := Node2D.new()
	fan.name = "Sectors"
	visual.add_child(fan)
	_redraw_sectors(fan, sectors, rotation, with_props)
	return visual


# 依 rotation 重算 3 個扇形（120° 弧，涵蓋 2 條邊）
# 若有對應的美術切片貼圖就貼圖；沒有則退回純色 Polygon2D + 程式小物件。
# 三片各自旋轉 0/120/240 度後再整體壓扁，即組成一整塊六邊形（含 2 色、3 色塊）。
func _redraw_sectors(fan: Node2D, sectors: Array, rotation: int, with_props := true) -> void:
	for c in fan.get_children():
		c.queue_free()
	var rot: int = ((rotation % 6) + 6) % 6
	for k in 3:
		var i0: int = (2 * k + rot) % 6
		var v1 := _hex_vertex(i0)
		var v2 := _hex_vertex((i0 + 1) % 6)
		var v3 := _hex_vertex((i0 + 2) % 6)
		var terrain: int = int(sectors[k])
		var tex: Texture2D = _sector_texture(terrain)
		if tex != null:
			_add_sector_sprite(fan, tex, k, rot)
			# 貼圖只畫地面：房屋／樹木仍在 fan（未壓扁、未旋轉）上直立繪製，
			# 否則貼圖被轉到側邊時，建築物會跟著歪成倒下去的樣子。
			if with_props:
				_add_sector_props(fan, k, terrain, (v1 + v2 + v3) / 4.0 * 0.84)
			continue
		var poly := Polygon2D.new()
		poly.polygon = PackedVector2Array([Vector2.ZERO, v1, v2, v3])
		poly.color = _terrain_color(terrain)
		fan.add_child(poly)
		if with_props:
			# 四邊形質心往內縮一點，讓小物件站在扇形地面上
			var centroid := (v1 + v2 + v3) / 4.0 * 0.88
			_add_sector_props(fan, k, terrain, centroid)


# ---------- 美術切片（一個扇形 = 一張圖） ----------
# 素材規格：見 assets/art/tiles/README.md
# 切片圖是「未壓扁」的正六邊形切片，尖端朝上、頂點在圖片正中心。
const SECTOR_TEX_PX := 1024.0 # 切片圖邊長
const SECTOR_TEX_R_RATIO := 0.45 # 切片半徑 / 圖片邊長
const SECTOR_TEX_DIR := "res://assets/art/tiles/"
const TERRAIN_FILE_NAMES := ["city", "forest", "lake"]

var sector_tex_cache := {} # path -> Texture2D 或 null（查過就記住，不重複掃硬碟）

# 取某地形的切片貼圖：先找「地形_風格」專屬版，再退回「地形」通用版。
# 都找不到就回 null，上層自動退回程式繪製，不會報錯、不會空白。
func _sector_texture(terrain: int) -> Texture2D:
	if terrain < 0 or terrain >= TERRAIN_FILE_NAMES.size():
		return null
	var base: String = TERRAIN_FILE_NAMES[terrain]
	var style: int = 0
	if terrain < style_idx.size():
		style = int(style_idx[terrain])
	for path in ["%s%s_%d.png" % [SECTOR_TEX_DIR, base, style], "%s%s.png" % [SECTOR_TEX_DIR, base]]:
		if sector_tex_cache.has(path):
			var hit = sector_tex_cache[path]
			if hit != null:
				return hit
			continue
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		sector_tex_cache[path] = tex
		if tex != null:
			return tex
	return null


# 把一片切片放到扇形位置：先旋轉（尖端對齊該扇形），再交給父層壓扁。
# 旋轉在 Squash 子層發生，所以「先轉、後壓扁」，角度才不會被拉歪。
func _add_sector_sprite(fan: Node2D, tex: Texture2D, k: int, rot: int) -> void:
	var squash := Node2D.new()
	squash.name = "Squash"
	squash.scale = Vector2(1.0, ISO_Y)
	fan.add_child(squash)

	var sector := Node2D.new()
	sector.name = "Sector%d" % k
	# 素材尖端朝上（-Y），程式第 k 片尖端在 90+60*rot 度；每次轉 60 度。
	sector.rotation_degrees = -180.0 + 120.0 * float(k) + 60.0 * float(rot)
	squash.add_child(sector)

	var spr := Sprite2D.new()
	spr.texture = tex
	spr.centered = false
	# 讓圖片正中心（切片頂點）落在節點原點
	spr.offset = Vector2(-SECTOR_TEX_PX * 0.5, -SECTOR_TEX_PX * 0.5)
	var px_per_hex: float = SECTOR_TEX_PX * SECTOR_TEX_R_RATIO
	spr.scale = Vector2.ONE * (HEX_SIZE / maxf(px_per_hex, 1.0))
	sector.add_child(spr)


# 在扇形質心附近畫 1～2 個極簡立體小物件剪影
# 只用扇形索引 k 決定擺位，重繪（旋轉）時位置穩定不亂跳
func _add_sector_props(fan: Node2D, k: int, terrain: int, c: Vector2) -> void:
	var tint: Color = style_tints[terrain]
	var sidx: int = int(style_idx[terrain])
	# 各扇形稍微錯開，避免三塊小物件擠在同一點
	var off := Vector2(0.0, 0.0)
	match k:
		1: off = Vector2(9.0, -4.0)
		2: off = Vector2(-8.0, 5.0)
	var p := c + off

	match terrain:
		Terrain.CITY:
			# 淺灰白牆面，屋頂顏色依風格微調
			var wall_col := Color(0.90, 0.90, 0.88).lerp(tint, 0.18)
			var roof_col := Color(0.55, 0.18, 0.16) # 中國傳統：暗紅
			var roof_h := 7.0
			var half_w := 8.0
			var wall_h := 7.0
			if sidx == 1:
				roof_col = Color(0.34, 0.42, 0.56) # 歐式：藍灰尖頂
				roof_h = 11.0
			elif sidx == 2:
				roof_col = Color(0.38, 0.50, 0.62) # 美式：高瘦灰藍
				half_w = 6.0
				wall_h = 11.0
				roof_h = 5.0
			var top := p + Vector2(0.0, -wall_h)
			_add_quad(fan, p, Vector2(half_w, wall_h), wall_col)
			# 深色小斜屋頂（三角形）
			var roof := Polygon2D.new()
			roof.polygon = PackedVector2Array([
				top + Vector2(-half_w - 1.5, 0.0),
				top + Vector2(half_w + 1.5, 0.0),
				top + Vector2(0.0, -roof_h),
			])
			roof.color = roof_col.darkened(0.15)
			fan.add_child(roof)
			# 第二棟更小的房子（只有部分扇形，增加變化）
			if k != 1:
				var q := p + Vector2(half_w + 8.0, 3.0)
				_add_quad(fan, q, Vector2(4.5, 4.0), wall_col.darkened(0.08))
				var r2 := Polygon2D.new()
				r2.polygon = PackedVector2Array([
					q + Vector2(-5.5, -4.0),
					q + Vector2(5.5, -4.0),
					q + Vector2(0.0, -8.0),
				])
				r2.color = roof_col.darkened(0.25)
				fan.add_child(r2)
		Terrain.FOREST:
			# 深棕細短樹幹
			var trunk_col := Color(0.30, 0.20, 0.13)
			var leaf_col := Color(0.90, 0.45, 0.18) # 秋楓橘紅
			if sidx == 1:
				leaf_col = Color(0.32, 0.64, 0.34) # 春花翠綠
			elif sidx == 2:
				leaf_col = Color(0.86, 0.90, 0.92) # 冬雪灰白
			_add_quad(fan, p, Vector2(2.0, 5.0), trunk_col)
			var trunk_top := p + Vector2(0.0, -5.0)
			# 兩層三角形樹冠
			for layer in 2:
				var ly := trunk_top + Vector2(0.0, -layer * 6.0)
				var w := 8.0 - float(layer) * 2.5
				var tri := Polygon2D.new()
				tri.polygon = PackedVector2Array([
					ly + Vector2(-w, 0.0),
					ly + Vector2(w, 0.0),
					ly + Vector2(0.0, -9.0),
				])
				tri.color = leaf_col.darkened(0.12 * layer)
				fan.add_child(tri)
			# 春花風格加一點粉紅花點
			if sidx == 1:
				var flower := Polygon2D.new()
				var fp := trunk_top + Vector2(3.0, -11.0)
				flower.polygon = PackedVector2Array([
					fp + Vector2(-2.0, 0.0), fp + Vector2(0.0, -2.0),
					fp + Vector2(2.0, 0.0), fp + Vector2(0.0, 2.0),
				])
				flower.color = Color(0.98, 0.74, 0.82)
				fan.add_child(flower)
		Terrain.LAKE:
			# 風格 idx 0 = 冰湖（冰裂線）、1 = 藍湖（水平細波紋）
			var icy: bool = sidx == 0
			for i in 2:
				var lp := p + Vector2((i - 0.5) * 5.0, i * 4.0)
				if icy:
					# 冰裂：斜向細短白線
					var d := Vector2(5.0, -3.0) if i == 0 else Vector2(4.0, 3.5)
					_add_line_quad(fan, lp, d, 0.9, Color(0.90, 0.96, 1.0, 0.85))
				else:
					# 藍湖：淺藍／白色水平細波紋
					var w := 9.0 - float(i) * 2.0
					var wave_col := Color(0.80, 0.93, 1.0, 0.9) if i == 0 else Color(0.97, 0.99, 1.0, 0.8)
					_add_quad(fan, lp, Vector2(w, 0.8), wave_col)


# 以中心點與半尺寸畫一個矩形（貼平斜視地面的小色塊）
func _add_quad(parent: Node2D, center: Vector2, half: Vector2, col: Color) -> Polygon2D:
	var q := Polygon2D.new()
	q.polygon = PackedVector2Array([
		center + Vector2(-half.x, -half.y),
		center + Vector2(half.x, -half.y),
		center + Vector2(half.x, half.y),
		center + Vector2(-half.x, half.y),
	])
	q.color = col
	parent.add_child(q)
	return q


# 以中心點、方向與粗細畫一條細線（冰裂紋用）
func _add_line_quad(parent: Node2D, center: Vector2, dir: Vector2, thick: float, col: Color) -> Polygon2D:
	var n := Vector2(-dir.y, dir.x).normalized() * thick * 0.5
	var l := Polygon2D.new()
	l.polygon = PackedVector2Array([
		center - dir + n, center + dir + n,
		center + dir - n, center - dir - n,
	])
	l.color = col
	parent.add_child(l)
	return l


const SHOW_MATCH_LABELS := false # 暫時關閉格上 ×N 文字標籤（僅影響顯示，不影響計分）

func _set_label(tile: Node2D, sectors: Array, lv: int) -> void:
	var lbl := tile.get_node_or_null("InfoLabel") as Label
	if lbl == null:
		return
	if not SHOW_MATCH_LABELS:
		lbl.text = ""
		return
	if sectors.is_empty():
		return
	# 參考圖不在格上寫字：只有真的連起來（lv >= 2）才顯示小小的 ×N
	if lv < 2:
		lbl.text = ""
		return
	lbl.text = "×%d" % lv


# ---------- 預覽與放置 ----------

func _show_preview(coord: Vector2i) -> void:
	var had_preview := preview_tile != null and is_instance_valid(preview_tile)
	if had_preview:
		preview_tile.queue_free()
	if not had_preview:
		preview_rotation = 0
	preview_coord = coord
	# 資料來源優先序：手牌(pending) > 下一塊(next)。
	# 只有真的沒有手牌時，才把「下一塊」升到手上並補抽，兩者永遠不同份。
	if not pending_preview.is_empty():
		preview_sectors = pending_preview.duplicate()
	else:
		if next_sectors.is_empty():
			next_sectors = _draw_sectors()
		preview_sectors = next_sectors.duplicate()
		next_sectors = _draw_sectors()
		_refresh_next_preview()
	pending_preview = preview_sectors.duplicate()
	# 換格時保留目前朝向，避免旋轉成果被清掉
	preview_tile = _make_tile(coord, preview_sectors, preview_rotation)
	preview_tile.modulate = Color(1, 1, 1, 0.55)
	_set_label(preview_tile, preview_sectors, 0)
	_refresh_preview_links()
	_refresh_legal_hints()


# 旋轉預覽地塊：只改朝向並重繪扇形與高亮邊，不動座標、不重抽地形
func _rotate_preview(step: int) -> void:
	if preview_tile == null or not is_instance_valid(preview_tile):
		print("先點空白格產生預覽")
		return
	preview_rotation = ((preview_rotation + step) % 6 + 6) % 6
	var fan := preview_tile.get_node_or_null("Visual/Sectors") as Node2D
	if fan:
		_redraw_sectors(fan, preview_sectors, preview_rotation)
	_refresh_preview_links()


func _on_rotate_pressed() -> void:
	rotate_drag_accum = 0.0 # 按鈕旋轉不沿用拖曳殘量
	_rotate_preview(1)


func _on_rotate_left_pressed() -> void:
	rotate_drag_accum = 0.0
	_rotate_preview(-1)


# 按住預覽地塊左右拖曳：每位移約 40px 轉一格
func _begin_rotate_drag() -> void:
	rotate_drag_active = true
	rotate_drag_moved = false
	rotate_drag_accum = 0.0
	dragging = false
	drag_moved = true # 避免放開時誤判成點擊


func _rotate_drag_step(dx: float) -> void:
	rotate_drag_accum += dx
	var need: float = _rotate_drag_threshold()
	# 最多 6 格，硬性上限避免任何情況卡死爆記憶體
	var guard: int = 0
	while absf(rotate_drag_accum) >= need and guard < 6:
		guard += 1
		var dir: float = 1.0 if rotate_drag_accum > 0.0 else -1.0
		# 往右拖 → 扇形順時針（旋轉索引 -1），與畫面直覺一致
		rotate_drag_accum -= dir * need # 先消耗，確保一定往 0 收斂
		rotate_drag_moved = true
		_rotate_preview(-1 if dir > 0.0 else 1)
		# 轉完重算門檻（磁吸阻力會改變）
		need = _rotate_drag_threshold()
	# 殘量不囤積：最多保留不到一個門檻
	rotate_drag_accum = clampf(rotate_drag_accum, -need * 0.99, need * 0.99)


# 目前預覽朝向的匹配邊數 → 下一格需要的拖曳距離
func _rotate_drag_threshold() -> float:
	var n: int = _preview_match_count()
	if n >= 5:
		return ROTATE_PX_TIGHT
	if n >= 3:
		return ROTATE_PX_MID
	return ROTATE_PX_LOOSE


# 手指位置 → 相對於預覽地塊中心的幾何邊索引（0～5）
# 幾何邊 e 的方向角 = 60*e + 60（頂點在 60*i+30，邊中點落在兩頂點之間）
func _pointer_to_geo_edge(world_pos: Vector2) -> int:
	var v: Vector2 = world_pos - _hex_center(preview_coord)
	v.y /= ISO_Y # 先還原斜視壓扁，角度才會是正六邊形上的真實方位
	if v.length() < HEX_SIZE * 0.3:
		return -1 # 太靠近中心，方位沒有意義
	var ang: float = rad_to_deg(atan2(v.y, v.x))
	var k: int = int(round((ang - 60.0) / 60.0))
	return ((k % 6) + 6) % 6


# 角度差（絕對值，0～180）
func _angle_gap(a: float, b: float) -> float:
	return absf(fposmod(a - b + 180.0, 360.0) - 180.0)


# 方向式旋轉：手指指向哪條邊，就把那條邊轉到扇形 0 的起始邊（rot = geo_edge）
# 6 條邊 → 6 種朝向一一對應，繞一圈可完整循環所有旋轉狀態
func _update_directional_rotation(world_pos: Vector2) -> void:
	if preview_tile == null or not is_instance_valid(preview_tile):
		return
	var geo_edge: int = _pointer_to_geo_edge(world_pos)
	if geo_edge < 0:
		return
	if preview_rotation == geo_edge:
		return
	# 滯後死區：新方位必須比目前方位「明顯更接近」手指才轉，避免交界抖動
	var v: Vector2 = world_pos - _hex_center(preview_coord)
	v.y /= ISO_Y
	var ang: float = rad_to_deg(atan2(v.y, v.x))
	var d_new: float = _angle_gap(ang, float(60 * geo_edge + 60))
	var d_cur: float = _angle_gap(ang, float(60 * preview_rotation + 60))
	if d_new + ROTATE_DEAD_DEG > d_cur:
		return
	preview_rotation = geo_edge
	rotate_drag_moved = true
	var fan := preview_tile.get_node_or_null("Visual/Sectors") as Node2D
	if fan:
		_redraw_sectors(fan, preview_sectors, preview_rotation)
	_refresh_preview_links()
	_play_sfx("rotate", 1.0, -12.0)


func _update_dir_rotation_from_screen(pos: Vector2) -> void:
	_update_directional_rotation(_screen_to_world(pos))


# 以目前 preview_sectors / preview_rotation 算出與鄰居同地形的邊數
func _preview_match_count() -> int:
	if preview_tile == null:
		return 0
	var entry := {"sectors": preview_sectors, "rotation": preview_rotation}
	var m: int = 0
	for i in 6:
		var nb: Vector2i = preview_coord + DIRS[i]
		if not grid_data.has(nb):
			continue
		var mine: int = _sector_terrain_at(entry, _dir_to_edge(i))
		var theirs: int = _sector_terrain_at(grid_data[nb], _dir_to_edge((i + 3) % 6))
		if mine == theirs:
			m += 1
	return m


# 觸點是否落在目前預覽地塊上（用距離判定，比格座標比對寬容）
func _is_on_preview(pos: Vector2) -> bool:
	if preview_tile == null or not is_instance_valid(preview_tile):
		return false
	var world: Vector2 = _screen_to_world(pos)
	if _pixel_to_hex(world) == preview_coord:
		return true
	# 邊緣誤差容許：離預覽中心 1.15 倍外接半徑內都算按在它身上
	return world.distance_to(_hex_center(preview_coord)) <= HEX_SIZE * 1.15


func _on_place_pressed() -> void:
	if preview_tile == null:
		print("沒有預覽地塊")
		return
	if round_over:
		print("本局已結束，請切換模式或重開")
		return
	var coord := preview_coord
	var tile := preview_tile
	tile.modulate = Color(1, 1, 1, 1)
	preview_tile = null
	var secs: Array = preview_sectors.duplicate()
	# 放掉手上這塊後，舊「下一塊」升為手牌，再補抽新的下一塊
	pending_preview = next_sectors.duplicate()
	next_sectors = _draw_sectors()
	preview_sectors = pending_preview.duplicate()
	_refresh_next_preview()
	# 放置後刷新替換按鈕狀態
	_update_hold_button()
	grid_data[coord] = {
		"terrain": int(secs[0]),
		"rotation": preview_rotation,
		"node": tile,
		"match_count": 0,
		"score": 0,
		"sectors": secs,
	}
	place_order.append(coord)
	# 計分：基礎 10 + 每條相符邊 10 + 六邊全中額外 50
	var matched: int = _count_edge_matches(coord)
	var gained := 10 + matched * 10 + (50 if matched >= 6 else 0)
	grid_data[coord]["score"] = gained
	score += gained
	# 放置確認：預覽高亮一律立刻清空，不留下任何線段節點
	_clear_preview_links()
	# 3 連以上彈跳加大，完美匹配更明顯
	_bounce_in(tile, 1.18 if matched >= 3 else 1.1)
	var pop_text := "+%d" % gained
	var pop_col := Color(1, 0.95, 0.55)
	if matched >= 6:
		pop_text = "6邊完美 +%d!" % gained
		pop_col = Color(1, 0.92, 0.35)
	elif matched >= 3:
		pop_text = "%d連 +%d!" % [matched, gained]
		pop_col = Color(1, 0.84, 0.30)
	_float_score(coord, pop_text, pop_col)
	_play_sfx("place", randf_range(0.96, 1.04), -4.0)
	if matched >= 6:
		_play_sfx("perfect", 1.0, -1.0)
	elif matched >= 3:
		_play_sfx("combo", 1.0 + 0.06 * float(matched - 3), -3.0)
	# 免費復原固定每局 5 次，不因連擊增減
	if score > highest_score:
		highest_score = score
	_check_score_milestone(coord)
	if is_daily_mode:
		tiles_left -= 1
		if tiles_left <= 0:
			round_over = true
			print("本局結束：每日 60 格已用盡，總分 %d" % score)
			_settle_daily()
	_recalculate_tile_and_neighbors(coord, true)
	_draw_edge_links()
	# 放置後不殘留高亮或深色底描邊；成立的連線由 _draw_edge_links 以靜置透明度呈現
	_clear_preview_links()
	# 同步右下「下一塊」與左下「保留格」預覽
	_refresh_next_preview()
	_refresh_hold_preview()
	_refresh_legal_hints()
	_update_hud()


# ---------- 保留格（Hold） ----------

# 把當前預覽存進保留格；已有保留格則與之交換
func _on_hold_pressed() -> void:
	# 開局第 1 塊就先按替換：還沒有預覽地塊時，改把待放內容送進閒置格
	if preview_tile == null or not is_instance_valid(preview_tile):
		# 尚未叫出預覽地塊：手牌與閒置格互換，兩者永遠是不同份資料
		var hand: Array = pending_preview if not pending_preview.is_empty() else next_sectors
		if hand.is_empty():
			return
		if hold_sectors.is_empty():
			# 閒置格為空：手牌移入閒置格，下一塊升為手牌，再補抽新的下一塊
			hold_sectors = hand.duplicate()
			pending_preview = next_sectors.duplicate()
			next_sectors = _draw_sectors()
		else:
			# 閒置格已有方塊：與手牌真正交換
			var tmp0: Array = hold_sectors
			hold_sectors = hand.duplicate()
			pending_preview = tmp0.duplicate()
		preview_sectors = pending_preview.duplicate()
		_refresh_next_preview()
		_refresh_hold_preview()
		_refresh_legal_hints()
		_update_hold_button()
		_reset_gesture_flags()
		print("已更新閒置格")
		return
	# 可無限次替換（不再有每回合一次的限制）
	if hold_sectors.is_empty():
		# 空保留格：當前預覽移入保留格，下一塊升為手上，再抽新的下一塊
		hold_sectors = preview_sectors.duplicate()
		preview_sectors = next_sectors.duplicate()
		next_sectors = _draw_sectors()
	else:
		# 已有保留格：兩邊交換（各自複製，避免共用同一個陣列）
		var tmp: Array = hold_sectors
		hold_sectors = preview_sectors.duplicate()
		preview_sectors = tmp.duplicate()
	# 重繪預覽扇形（不重抽座標、不動節點）
	var fan := preview_tile.get_node_or_null("Visual/Sectors") as Node2D
	if fan:
		_redraw_sectors(fan, preview_sectors, preview_rotation)
	_set_label(preview_tile, preview_sectors, 0)
	# 統一「當前預覽」來源：pending_preview 必須與 preview_sectors 同步，
	# 否則放置時會拿到替換前的舊資料（放同一塊的 bug）
	pending_preview = preview_sectors.duplicate()
	_update_hold_button()
	# 換完地形要立刻重算匹配邊與黃光提示
	_refresh_preview_links()
	_refresh_next_preview()
	_refresh_hold_preview()
	_reset_gesture_flags()


# 替換後清掉手勢旗標，確保鏡頭拖曳與按住旋轉不會被卡住
func _reset_gesture_flags() -> void:
	rotate_drag_active = false
	rotate_drag_moved = false
	rotate_drag_accum = 0.0
	dragging = false
	drag_moved = false
	drag_total = 0.0


func _update_hold_button() -> void:
	if hold_button == null or not is_instance_valid(hold_button):
		return
	# 只要有預覽地塊或還有待放/下一塊，就允許替換
	var has_src: bool = preview_tile != null or not pending_preview.is_empty() or not next_sectors.is_empty()
	hold_button.disabled = not has_src
	hold_button.text = "替換"


# 左下角「保留格」迷你斜視六邊形（純色簡潔）
func _build_hold_preview(root: Control) -> void:
	var holder := Control.new()
	holder.anchor_left = 0.0
	holder.anchor_right = 0.0
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.offset_left = 20.0
	holder.offset_right = 170.0
	holder.offset_top = -300.0
	holder.offset_bottom = -140.0
	holder.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(holder)

	var tip := Label.new()
	tip.text = "保留格"
	tip.position = Vector2(0, 0)
	tip.size = Vector2(150, 24)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.add_theme_font_size_override("font_size", 16)
	holder.add_child(tip)

	hold_preview = Node2D.new()
	hold_preview.name = "HoldPreview"
	hold_preview.position = Vector2(75, 88)
	hold_preview.scale = Vector2(0.62, 0.62) # 迷你尺寸
	holder.add_child(hold_preview)

	_refresh_hold_preview()


func _refresh_hold_preview() -> void:
	if hold_preview == null or not is_instance_valid(hold_preview):
		return
	for c in hold_preview.get_children():
		c.queue_free()
	if hold_sectors.is_empty():
		return
	hold_preview.add_child(_build_hex_visual(hold_sectors, 0, false))
func _on_undo_pressed() -> void:
	if place_order.is_empty() or free_undo_left <= 0:
		print("沒有可復原的地塊或次數用盡")
		return
	var coord: Vector2i = place_order.pop_back()
	var entry: Dictionary = grid_data[coord]
	var tile: Node2D = entry["node"]
	grid_data.erase(coord)
	if is_instance_valid(tile):
		tile.queue_free()
	# 同步回退分數與剩餘地塊（寶石以 highest_score 計算，不回收也不重複給）
	score -= int(entry.get("score", 0))
	if is_daily_mode:
		tiles_left += 1
	round_over = false # 復原後解除鎖定
	free_undo_left -= 1
	undo_button.text = "返回 (%d)" % free_undo_left
	_recalculate_tile_and_neighbors(coord, false)
	_draw_edge_links()
	_refresh_legal_hints()
	_update_hud()


# ---------- 連線數重算 ----------

func _recalculate_tile_and_neighbors(coord: Vector2i, animate: bool) -> void:
	var targets: Array = [coord]
	for d in DIRS:
		targets.append(coord + d)
	for c in targets:
		if not grid_data.has(c):
			continue
		var count: int = _count_edge_matches(c)
		var old: int = grid_data[c]["match_count"]
		grid_data[c]["match_count"] = count
		var node: Node2D = grid_data[c]["node"]
		var secs: Array = grid_data[c]["sectors"]
		_set_label(node, secs, count)
		if animate and count > old:
			_pop(node)
			if count >= 5 and node != null and is_instance_valid(node):
				_flash_node(node, Color(1.0, 0.98, 0.72))
			if count >= 6:
				print("六邊全連！ 於 %s" % str(c))
			elif count >= 2:
				print("連線提升 Lv.%d 於 %s" % [count, str(c)])


# 高連擊（5～6 邊）閃一下：短促亮起再回落，不做持續閃爍避免視覺疲勞
# 重點：一顆 tile 連續觸發時，舊 tween 的 prev 會是上一次的黃光，
# 直接快照 prev 會把高亮永久卡在格子上（「拚完還亮著」的元凶）。
# 因此一律先殺舊 tween、把 modulate 歸回純白，再重新閃。
var flash_tweens := {} # instance_id -> Tween

func _flash_node(node: Node2D, col: Color) -> void:
	if node == null or not is_instance_valid(node):
		return
	var key: int = node.get_instance_id()
	var old = flash_tweens.get(key)
	if old != null and is_instance_valid(old) and old.is_valid():
		old.kill()
	node.modulate = Color.WHITE
	node.modulate = col
	var tw := create_tween()
	tw.tween_property(node, "modulate", Color.WHITE, 0.28).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		flash_tweens.erase(key)
		if is_instance_valid(node):
			node.modulate = Color.WHITE)
	flash_tweens[key] = tw


func _pop(node: Node2D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector2(1.2, 1.2), 0.09)
	tw.tween_property(node, "scale", Vector2.ONE, 0.12)


# 確認放置的彈跳：0.7 -> 1.1 -> 1.0，總時長約 0.2 秒
func _bounce_in(node: Node2D, peak := 1.1) -> void:
	node.scale = Vector2(0.7, 0.7)
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector2(peak, peak), 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector2.ONE, 0.1)


# 得分跳字：往上飄並淡出後移除
func _float_score(coord: Vector2i, text: String, col := Color(1, 0.95, 0.55), delay := 0.0) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size = Vector2(160, 40)
	lbl.position = _hex_to_pixel(coord) + Vector2(-80, -HEX_SIZE * 0.8)
	lbl.add_theme_font_size_override("font_size", 30)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("outline_size", 5)
	add_child(lbl)
	# 先放大彈出，再上飄淡出
	lbl.pivot_offset = lbl.size * 0.5
	lbl.scale = Vector2(0.6, 0.6)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "scale", Vector2(1.15, 1.15), 0.12).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "position:y", lbl.position.y - 70.0, 0.7)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.7).set_delay(0.15)
	tw.chain().tween_callback(lbl.queue_free)


# ---------- 連線提示（預覽） ----------

func _hex_center(coord: Vector2i) -> Vector2:
	return _hex_to_pixel(coord)


# 共用邊中點（斜視壓扁後），供色帶與特效定位
func _edge_mid(a: Vector2i, b: Vector2i) -> Vector2:
	var di: int = DIRS.find(b - a)
	if di < 0:
		return _hex_center(a)
	return _hex_center(a) + (_hex_vertex((-1 - di + 12) % 6) + _hex_vertex((-di + 12) % 6)) * 0.5


# 預覽地塊與同地形鄰居之間的亮色連線
func _refresh_preview_links() -> void:
	if preview_links == null:
		return
	_clear_preview_links()
	if preview_tile == null:
		return
	var entry := {"sectors": preview_sectors, "rotation": preview_rotation}
	# 先掃出這一轉所有命中的邊，再統一粗細後一次分層畫完，
	# 避免「邊畫邊加粗」讓前後兩條寬度不同、接縫出現階梯。
	var items: Array = []
	for i in 6:
		var nb: Vector2i = preview_coord + DIRS[i]
		if not grid_data.has(nb):
			continue
		var mine: int = _sector_terrain_at(entry, _dir_to_edge(i))
		var theirs: int = _sector_terrain_at(grid_data[nb], _dir_to_edge((i + 3) % 6))
		if mine == theirs:
			items.append({"a": preview_coord, "b": nb})
	if items.is_empty():
		return
	# 命中越多越粗，但同一轉的每一條都一樣粗
	var w: float = 8.0 + float(items.size()) * 1.5
	for it in items:
		it["w"] = w
		it["z"] = maxi(_link_z(it["a"]), _link_z(it["b"]))
	# 第一層深色底描邊（整組先畫完），第二層亮面色帶
	_draw_link_batch(preview_links, items, Color(0.35, 0.25, 0.0, 0.8), 4.0)
	_draw_link_batch(preview_links, items, Color(1.0, 0.97, 0.55, 1.0), 0.0)


func _clear_preview_links() -> void:
	if preview_links == null:
		return
	# 進行中的淡出 tween 必須先停，否則它會把剛畫好的預覽連線又拉到 alpha 0
	if link_flash_tween != null and link_flash_tween.is_valid():
		link_flash_tween.kill()
	link_flash_tween = null
	# 立刻從場景樹移除再 queue_free，避免「已 queue_free 但尚未生效」的舊線段
	# 在下一幀被 alpha 還原或新的預覽連線一起畫出來（黑色／黃色殘影的來源）。
	for c in preview_links.get_children():
		preview_links.remove_child(c)
		c.queue_free()
	preview_links.visible = true
	preview_links.modulate.a = 1.0
	preview_links.queue_redraw()


# ---------- 合法空位提示 ----------

# 掃出所有「空格且至少一塊鄰居」的位置，畫淡色六邊框與小「+」
func _refresh_legal_hints() -> void:
	if hint_layer == null or not is_instance_valid(hint_layer):
		return
	for c in hint_layer.get_children():
		c.queue_free()
	var seen := {}
	for coord in grid_data.keys():
		for d in DIRS:
			var nb: Vector2i = coord + d
			if grid_data.has(nb) or seen.has(nb):
				continue
			seen[nb] = true
			_draw_legal_hint(nb)


func _draw_legal_hint(coord: Vector2i) -> void:
	var center: Vector2 = _hex_center(coord)
	var pts := _hex_points()
	# 半透明填色，讓空格微微發亮
	var fill := Polygon2D.new()
	fill.polygon = pts
	fill.position = center
	fill.color = Color(1, 1, 1, 0.05)
	hint_layer.add_child(fill)
	# 淡色外框（封閉折線）
	var outline := Line2D.new()
	var loop: Array = pts.duplicate()
	loop.append(pts[0])
	outline.points = PackedVector2Array(loop)
	outline.position = center
	outline.width = 2.0
	outline.default_color = Color(1, 1, 1, 0.22)
	outline.antialiased = true
	hint_layer.add_child(outline)
	# 中央小「+」記號
	var arm := 7.0
	for v in [Vector2(arm, 0.0), Vector2(0.0, arm)]:
		var bar := Line2D.new()
		bar.add_point(center - v)
		bar.add_point(center + v)
		bar.width = 2.5
		bar.default_color = Color(1, 1, 1, 0.26)
		bar.antialiased = true
		hint_layer.add_child(bar)


# ---------- 色帶批次繪製：統一寬度 + 分層 + 接合片 ----------

const LINK_WIDTH_BASE := 9.0
const LINK_WIDTH_PER_MATCH := 1.2
const LINK_JOINT_SEGMENTS := 20

# 一組連通色帶的統一寬度（取組內最高連通數，整組同寬）
func _link_width(peak: int) -> float:
	return LINK_WIDTH_BASE + float(mini(peak, 6)) * LINK_WIDTH_PER_MATCH


# 與地塊共用同一套 y 排序
func _link_z(coord: Vector2i) -> int:
	return clampi(int(_hex_center(coord).y / 10.0), -200, 200)


# 某條邊的兩個端點（斜視壓扁後的本地座標，已加上 a 的中心）
func _link_endpoints(a: Vector2i, b: Vector2i) -> Array:
	var di: int = DIRS.find(b - a)
	if di < 0:
		return []
	var center: Vector2 = _hex_center(a)
	return [center + _hex_vertex((-1 - di + 12) % 6), center + _hex_vertex((-di + 12) % 6)]


# 掃出所有「同地形相連」的接縫（每對只取一次）
func _collect_edge_links() -> Array:
	var segs: Array = []
	for coord in grid_data.keys():
		# 只掃 3 個方向，避免同一對重複畫
		for i in 3:
			var nb: Vector2i = coord + DIRS[i]
			if not grid_data.has(nb):
				continue
			var t1: int = _sector_terrain_at(grid_data[coord], _dir_to_edge(i))
			var t2: int = _sector_terrain_at(grid_data[nb], _dir_to_edge((i + 3) % 6))
			if t1 != t2:
				continue
			segs.append({"a": coord, "b": nb, "terrain": t1})
	return segs


# 併查集：把相連的同地形接縫併成一群（群組鍵 = 格座標 + 地形）
func _uf_find(parent: Dictionary, k: Vector3i) -> Vector3i:
	var r: Vector3i = k
	while parent.has(r) and parent[r] != r:
		r = parent[r]
	var c: Vector3i = k
	while parent.has(c) and parent[c] != r:
		var nxt: Vector3i = parent[c]
		parent[c] = r
		c = nxt
	return r


func _uf_union(parent: Dictionary, a: Vector3i, b: Vector3i) -> void:
	var ra: Vector3i = _uf_find(parent, a)
	var rb: Vector3i = _uf_find(parent, b)
	if ra != rb:
		parent[rb] = ra


# 依連通群組算出每群的統一寬度
func _group_edge_links(segs: Array) -> Dictionary:
	var parent := {}
	for s in segs:
		var ka := Vector3i(s["a"].x, s["a"].y, int(s["terrain"]))
		var kb := Vector3i(s["b"].x, s["b"].y, int(s["terrain"]))
		if not parent.has(ka):
			parent[ka] = ka
		if not parent.has(kb):
			parent[kb] = kb
		_uf_union(parent, ka, kb)
	var info := {}
	for s in segs:
		var ka := Vector3i(s["a"].x, s["a"].y, int(s["terrain"]))
		var root: Vector3i = _uf_find(parent, ka)
		if not info.has(root):
			info[root] = {"edges": 0, "peak": 0}
		info[root]["edges"] = int(info[root]["edges"]) + 1
		var m1: int = int(grid_data[s["a"]].get("match_count", 0))
		var m2: int = int(grid_data[s["b"]].get("match_count", 0))
		info[root]["peak"] = maxi(int(info[root]["peak"]), maxi(m1, m2))
	return {"parent": parent, "info": info}


# 批次畫同色色帶：items 每筆含 a / b / w（寬度）/ z。
# 先畫完整批線段，再在「兩條以上共用」的交會頂點補圓形接合片，
# 讓轉角由一片圓滑蓋過，不會出現階梯狀斷差。
func _draw_link_batch(parent: Node2D, items: Array, col: Color, extra: float) -> void:
	var joints := {}
	for it in items:
		var pts: Array = _link_endpoints(it["a"], it["b"])
		if pts.is_empty():
			continue
		var w: float = float(it["w"]) + extra
		var z: int = int(it["z"])
		var line := Line2D.new()
		line.add_point(pts[0])
		line.add_point(pts[1])
		line.width = w
		line.default_color = col
		line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		line.end_cap_mode = Line2D.LINE_CAP_ROUND
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		line.antialiased = true
		line.z_index = z
		parent.add_child(line)
		for p in pts:
			var k: String = "%d,%d" % [int(round(p.x * 10.0)), int(round(p.y * 10.0))]
			if not joints.has(k):
				joints[k] = {"pos": p, "n": 0, "w": w, "z": z}
			joints[k]["n"] = int(joints[k]["n"]) + 1
			joints[k]["w"] = maxf(float(joints[k]["w"]), w)
			joints[k]["z"] = maxi(int(joints[k]["z"]), z)
	for k in joints.keys():
		var j: Dictionary = joints[k]
		if int(j["n"]) < 2:
			continue
		_add_joint_disc(parent, j["pos"], float(j["w"]) * 0.5, col, int(j["z"]))


# 交會頂點的圓形接合片（補平兩條色帶轉角）
func _add_joint_disc(parent: Node2D, pos: Vector2, radius: float, col: Color, z: int) -> void:
	var pts := PackedVector2Array()
	for i in LINK_JOINT_SEGMENTS:
		var a: float = TAU * float(i) / float(LINK_JOINT_SEGMENTS)
		pts.append(pos + Vector2(cos(a), sin(a)) * radius)
	var disc := Polygon2D.new()
	disc.polygon = pts
	disc.color = col
	disc.z_index = z
	parent.add_child(disc)


# 已放置的同地形相鄰地塊之間畫連通色帶（Approach A 預留接口）
# 兩段式繪製：先整組深色底描邊，再整組亮面色帶，最後各層補接合片。
func _draw_edge_links() -> void:
	# 放置後不畫任何邊緣連線／描邊，避免交界處留下深色殘影
	if edge_links != null:
		for c in edge_links.get_children():
			edge_links.remove_child(c)
			c.queue_free()
	# 暫時不顯示已放置格上的 ×N 標籤：每次刷新時一併清掉舊標籤
	if not SHOW_MATCH_LABELS:
		for c in grid_data.keys():
			var n: Node2D = grid_data[c].get("node")
			if n != null and is_instance_valid(n):
				var lbl := n.get_node_or_null("InfoLabel") as Label
				if lbl != null:
					lbl.text = ""
	return

func _flash_placed_links(_coord: Vector2i) -> void:
	# 放置後不再另外畫高亮線段（會留下黑色底描邊殘影）；
	# 成立的連線已由 _draw_edge_links 以低透明度呈現。
	_clear_preview_links_and_reset()


func _clear_preview_links_and_reset() -> void:
	_clear_preview_links()
	if preview_links != null:
		preview_links.modulate.a = 1.0
		preview_links.queue_redraw()


# ---------- 寶石與每日結算 ----------

# 分數里程碑：每 GEM_MILESTONE_STEP 分發一次寶石，一局只發一次不重複
func _check_score_milestone(at: Vector2i) -> void:
	var reached: int = int(score / float(GEM_MILESTONE_STEP))
	while round_milestone_awarded < reached:
		round_milestone_awarded += 1
		gems += GEM_MILESTONE_REWARD
		_float_score(at, "里程碑 +%d 寶石" % GEM_MILESTONE_REWARD, Color(0.55, 0.95, 1.0), 0.15)
		_save_progress()


# 每日挑戰結束：計算評價與寶石，跳出結算卡片
func _settle_daily() -> void:
	if result_shown:
		return
	result_shown = true
	# 每日寶石：基本 + 分數加成，上限 GEM_DAILY_CAP；同一天重玩只取較好的一次結算
	var earned: int = mini(GEM_DAILY_BASE + int(score / float(GEM_DAILY_SCORE_DIV)), GEM_DAILY_CAP)
	var prev_best: int = best_daily
	if score > best_daily:
		best_daily = score
	var first_today: bool = daily_gem_day != daily_seed
	if first_today:
		daily_gem_day = daily_seed # 新的一天，重新計算可領額度
		daily_gem_earned = 0
	var extra: int = maxi(earned - daily_gem_earned, 0)
	gems += extra
	daily_gem_earned = maxi(daily_gem_earned, earned)
	if first_today:
		daily_cleared += 1 # 同一天重玩不重複計次
	_save_progress()
	_show_result_panel(earned, extra, prev_best)
	_update_hud()


# 依分數給評等（門檻以每日 60 塊的實測分佈調整）
func _daily_grade(total: int) -> Array:
	if total >= 2400:
		return ["S", Color(1.0, 0.86, 0.28), "完美規劃"]
	if total >= 1800:
		return ["A", Color(0.62, 1.0, 0.72), "優秀"]
	if total >= 1200:
		return ["B", Color(0.62, 0.86, 1.0), "不錯"]
	if total >= 600:
		return ["C", Color(0.85, 0.85, 0.85), "還行"]
	return ["D", Color(0.80, 0.66, 0.60), "再試一次"]


func _show_result_panel(earned: int, extra: int, prev_best: int) -> void:
	if ui_root == null:
		return
	last_earned = earned
	last_extra = extra
	last_prev_best = prev_best
	daily_result_available = true
	if result_panel != null and is_instance_valid(result_panel):
		result_panel.queue_free()
	if result_backdrop != null and is_instance_valid(result_backdrop):
		result_backdrop.queue_free()
	var grade: Array = _daily_grade(score)
	var panel := PanelContainer.new()
	panel.name = "ResultPanel"
	# 置中：用明確 offsets，避免 PRESET_CENTER 在 size 尚未計算時偏掉
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -230.0
	panel.offset_right = 230.0
	panel.offset_top = -225.0
	panel.offset_bottom = 225.0
	panel.custom_minimum_size = Vector2(460, 450)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP # 擋住底下觸控
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.10, 0.13, 0.96)
	style.border_color = Color(1, 0.86, 0.45, 0.9)
	style.set_border_width_all(3)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "每日挑戰 完成"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	box.add_child(title)

	var gl := Label.new()
	gl.text = str(grade[0])
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gl.add_theme_font_size_override("font_size", 64)
	var grade_col: Color = grade[1]
	gl.add_theme_color_override("font_color", grade_col)
	box.add_child(gl)

	var nl := Label.new()
	nl.text = str(grade[2])
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.add_theme_font_size_override("font_size", 20)
	box.add_child(nl)

	var sep := HSeparator.new()
	box.add_child(sep)

	var sl := Label.new()
	sl.text = "總分 %d　（最佳 %d）\n寶石 +%d　（累積 %d）" % [score, best_daily, extra, gems]
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.add_theme_font_size_override("font_size", 20)
	box.add_child(sl)
	if prev_best > 0 and score > prev_best:
		var bl := Label.new()
		bl.text = "新紀錄！（前次 %d）" % prev_best
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.add_theme_color_override("font_color", Color(1, 0.88, 0.4))
		bl.add_theme_font_size_override("font_size", 18)
		box.add_child(bl)

	box.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var again := Button.new()
	again.text = "再試一次"
	again.custom_minimum_size = Vector2(170, 62)
	again.add_theme_font_size_override("font_size", 22)
	again.pressed.connect(_on_result_again)
	row.add_child(again)
	var swap := Button.new()
	swap.text = "無限模式"
	swap.custom_minimum_size = Vector2(170, 62)
	swap.add_theme_font_size_override("font_size", 22)
	swap.pressed.connect(_on_result_to_infinite)
	row.add_child(swap)

	# 點卡片外面就關掉，回到盤面欣賞自己的成果
	var backdrop := Control.new()
	backdrop.name = "ResultBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(_on_backdrop_input)
	ui_root.add_child(backdrop)
	result_backdrop = backdrop
	ui_root.add_child(panel)
	result_panel = panel
	if show_result_button:
		show_result_button.visible = false


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_result_panel()
	elif event is InputEventScreenTouch and event.pressed:
		_close_result_panel()


func _close_result_panel() -> void:
	if result_panel != null and is_instance_valid(result_panel):
		result_panel.queue_free()
	result_panel = null
	if result_backdrop != null and is_instance_valid(result_backdrop):
		result_backdrop.queue_free()
	result_backdrop = null
	result_shown = false
	# 關掉卡片後，留下一顆「看成績」；每天已結算過也還能再打開欣賞
	if show_result_button != null:
		show_result_button.visible = daily_result_available


func _on_result_again() -> void:
	_close_result_panel()
	if show_result_button:
		show_result_button.visible = false
	_discard_current_board()
	_start_round()
	_draw_edge_links()


func _on_result_to_infinite() -> void:
	_close_result_panel()
	if show_result_button:
		show_result_button.visible = false
	# 每日已結算完，直接丟棄該盤面；下次切回每日會用同日 seed 重開
	_discard_current_board()
	is_daily_mode = false
	if mode_states.has(false):
		_load_mode_state(false)
	else:
		_start_round()


# 左上角重開：不用等結算，隨時可以放棄本局重來（同 seed）
func _on_restart_pressed() -> void:
	_close_result_panel()
	if show_result_button:
		show_result_button.visible = false
	_discard_current_board()
	round_over = false
	_start_round()
	_draw_edge_links()
	print("已重新開始本局")


func _on_show_result_pressed() -> void:
	_show_result_panel(last_earned, last_extra, last_prev_best)


# 丟棄當前盤面（含節點）與該模式快照，讓 _start_round 從乾淨狀態重建
func _discard_current_board() -> void:
	for c in grid_data.keys():
		var n: Node2D = grid_data[c]["node"]
		if is_instance_valid(n):
			n.queue_free()
	if preview_tile != null and is_instance_valid(preview_tile):
		preview_tile.queue_free()
	preview_tile = null
	_clear_preview_links()
	mode_states.erase(is_daily_mode)
	grid_data = {}
	place_order = []
	pending_preview = []
	hold_sectors = []


func _save_progress() -> void:
	var cf := ConfigFile.new()
	cf.set_value("progress", "gems", gems)
	cf.set_value("progress", "best_daily", best_daily)
	cf.set_value("progress", "daily_cleared", daily_cleared)
	cf.set_value("progress", "daily_gem_day", daily_gem_day)
	cf.set_value("progress", "daily_gem_earned", daily_gem_earned)
	cf.set_value("audio", "muted", muted)
	cf.save(SAVE_PATH)


func _load_progress() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	gems = int(cf.get_value("progress", "gems", 0))
	best_daily = int(cf.get_value("progress", "best_daily", 0))
	daily_cleared = int(cf.get_value("progress", "daily_cleared", 0))
	daily_gem_day = int(cf.get_value("progress", "daily_gem_day", 0))
	daily_gem_earned = int(cf.get_value("progress", "daily_gem_earned", 0))
	muted = bool(cf.get_value("audio", "muted", false))


# ---------- 音效 ----------

func _init_sfx() -> void:
	sfx_player = AudioStreamPlayer.new()
	sfx_player.bus = "Master"
	add_child(sfx_player)
	for n in ["place", "rotate", "combo", "perfect"]:
		var key: String = str(n)
		var path: String = SFX_DIR + key + ".wav"
		var st: AudioStream = null
		if ResourceLoader.exists(path):
			# 正常路徑：走匯入管線產生的 AudioStreamWAV
			st = load(path) as AudioStream
		elif FileAccess.file_exists(path):
			# 保險：匯入檔缺失時直接從原始 wav 位元組解碼，避免整套音效啞掉
			var bytes := FileAccess.get_file_as_bytes(path)
			if not bytes.is_empty():
				var raw := AudioStreamWAV.new()
				if raw.load_from_buffer(bytes) == OK:
					st = raw
		if st != null:
			sfx[key] = st
	if mute_button:
		mute_button.text = "音效：關" if muted else "音效：開"


func _play_sfx(key: String, pitch := 1.0, volume_db := 0.0) -> void:
	if muted or not sfx.has(key):
		return
	if sfx_player == null or not is_instance_valid(sfx_player):
		return
	sfx_player.stream = sfx[key] as AudioStream
	sfx_player.pitch_scale = pitch
	sfx_player.volume_db = volume_db
	sfx_player.play()


func _on_mute_pressed() -> void:
	muted = not muted
	if mute_button:
		mute_button.text = "音效：關" if muted else "音效：開"
	_save_progress()


# ---------- 背景音樂（白噪音播放窗口）----------
# 把 .ogg / .wav 放進 assets/bgm/ 就會隨機輪播；目錄為空則靜音，不會報錯。
const BGM_DIR := "res://assets/bgm/"
var bgm_player: AudioStreamPlayer = null
var bgm_list: Array[String] = []
var bgm_index := -1


func _init_bgm() -> void:
	bgm_player = AudioStreamPlayer.new()
	bgm_player.volume_db = -16.0
	add_child(bgm_player)
	bgm_player.finished.connect(_next_bgm)
	var dir := DirAccess.open(BGM_DIR)
	if dir == null:
		return
	for f in dir.get_files():
		var low := f.to_lower()
		if low.ends_with(".ogg") or low.ends_with(".wav") or low.ends_with(".mp3"):
			bgm_list.append(BGM_DIR + f)
	if bgm_list.is_empty():
		return
	bgm_list.sort()
	_next_bgm()


func _next_bgm() -> void:
	if bgm_list.is_empty() or bgm_player == null:
		return
	bgm_index = (bgm_index + 1) % bgm_list.size()
	var st := load(bgm_list[bgm_index]) as AudioStream
	if st == null:
		return
	bgm_player.stream = st
	bgm_player.play()


# ---------- 觸控輸入：拖曳、縮放、點擊 ----------

func _screen_to_world(pos: Vector2) -> Vector2:
	if camera == null:
		return pos
	var center := get_viewport_rect().size * 0.5
	return camera.position + (pos - center) / camera.zoom


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index] = event.position
			drag_total = 0.0
			drag_moved = false
			if touches.size() == 1:
				# 按在預覽地塊上 → 進入旋轉模式，不改動鏡頭
				if _is_on_preview(event.position):
					_begin_rotate_drag()
				else:
					dragging = true
			elif touches.size() == 2:
				dragging = false
				rotate_drag_active = false
				pinch_dist = _touch_distance()
		else:
			if touches.has(event.index) and touches.size() == 1:
				if not drag_moved or (rotate_drag_active and not rotate_drag_moved):
					_handle_tap(event.position) # 未超過門檻才視為點擊
			touches.erase(event.index)
			if touches.size() < 2:
				pinch_dist = -1.0
			if touches.is_empty():
				dragging = false
				rotate_drag_active = false
	elif event is InputEventScreenDrag:
		touches[event.index] = event.position
		if rotate_drag_active and touches.size() == 1:
			# 方向式：手指指向哪個方位就轉到那裡（絕對角度），期間不拖動地圖
			_update_dir_rotation_from_screen(event.position)
		elif touches.size() >= 2:
			var d := _touch_distance()
			if pinch_dist > 0.0:
				_apply_zoom(pinch_dist / d)
			pinch_dist = d
		elif dragging:
			_move_camera(-event.relative)
			drag_total += event.relative.length()
			if drag_total > DRAG_THRESHOLD:
				drag_moved = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_total = 0.0
			drag_moved = false
			if _is_on_preview(event.position):
				_begin_rotate_drag()
			else:
				dragging = true
		else:
			if not drag_moved or (rotate_drag_active and not rotate_drag_moved):
				_handle_tap(event.position)
			dragging = false
			rotate_drag_active = false
	elif event is InputEventMouseMotion and rotate_drag_active:
		_update_dir_rotation_from_screen(event.position)
	elif event is InputEventMouseMotion and dragging:
		_move_camera(-event.relative)
		drag_total += event.relative.length()
		if drag_total > DRAG_THRESHOLD:
			drag_moved = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
		_apply_zoom(1.1)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
		_apply_zoom(1.0 / 1.1)


func _touch_distance() -> float:
	var pts: Array = touches.values()
	if pts.size() < 2:
		return 0.0
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	return maxf(a.distance_to(b), 1.0)


func _move_camera(delta: Vector2) -> void:
	if camera == null:
		return
	camera.position += delta / camera.zoom


func _apply_zoom(factor: float) -> void:
	if camera == null:
		return
	var z := clampf(camera.zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
	camera.zoom = Vector2(z, z)


func _handle_tap(pos: Vector2) -> void:
	var coord := _pixel_to_hex(_screen_to_world(pos))
	if grid_data.has(coord):
		return # 已有地塊，忽略
	if not _is_legal_spot(coord):
		return # 只能接在既有地塊旁
	var now := Time.get_ticks_msec()
	# 連點兩下放置：同一格、間隔 0.35 秒內，且該格已有預覽地塊
	var is_double: bool = (preview_tile != null and preview_coord == coord
			and last_tap_coord == coord and now - last_tap_ms <= 350)
	if is_double:
		last_tap_coord = Vector2i(99999, 99999) # 清掉，避免第三次點擊再觸發
		last_tap_ms = 0
		_on_place_pressed()
		return
	last_tap_coord = coord
	last_tap_ms = now
	_show_preview(coord)


# 鏡頭平滑回到原點並恢復 1 倍縮放（0.25 秒）
func _on_center_pressed() -> void:
	if camera == null:
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(camera, "position", Vector2.ZERO, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(camera, "zoom", Vector2.ONE, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


# 空白格且至少有一個已放置鄰居才算合法
func _is_legal_spot(coord: Vector2i) -> bool:
	for d in DIRS:
		if grid_data.has(coord + d):
			return true
	return false


# ---------- 底部 UI ----------

# 右下角「下一塊」迷你斜視六邊形
func _build_next_preview(root: Control) -> void:
	var holder := Control.new()
	holder.anchor_left = 1.0
	holder.anchor_right = 1.0
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.offset_left = -170.0
	holder.offset_right = -20.0
	holder.offset_top = -300.0
	holder.offset_bottom = -140.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)

	var tip := Label.new()
	tip.text = "下一塊"
	tip.position = Vector2(0, 0)
	tip.size = Vector2(150, 24)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.add_theme_font_size_override("font_size", 16)
	holder.add_child(tip)

	next_preview = Node2D.new()
	next_preview.name = "NextPreview"
	next_preview.position = Vector2(75, 88)
	next_preview.scale = Vector2(0.62, 0.62) # 迷你尺寸
	holder.add_child(next_preview)
	_refresh_next_preview()


func _refresh_next_preview() -> void:
	if next_preview == null or not is_instance_valid(next_preview):
		return
	for c in next_preview.get_children():
		c.queue_free()
	if next_sectors.is_empty():
		return
	# 迷你預覽維持純色簡潔，不畫小物件也不影響點擊
	next_preview.add_child(_build_hex_visual(next_sectors, 0, false))


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	ui_root = root

	# 底部操作區：金字塔排列（上 2 顆、下 3 顆）
	var pad := VBoxContainer.new()
	pad.alignment = BoxContainer.ALIGNMENT_CENTER
	pad.add_theme_constant_override("separation", 8)
	pad.anchor_left = 0.0
	pad.anchor_right = 1.0
	pad.anchor_top = 1.0
	pad.anchor_bottom = 1.0
	pad.offset_top = -188.0
	pad.offset_bottom = -24.0 # 預留底部安全邊界
	root.add_child(pad)

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_theme_constant_override("separation", 14)
	pad.add_child(top_row)

	var bottom_row := HBoxContainer.new()
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_row.add_theme_constant_override("separation", 14)
	pad.add_child(bottom_row)

	# 頂部 HUD
	hud_label = Label.new()
	hud_label.anchor_left = 0.0
	hud_label.anchor_right = 1.0
	hud_label.anchor_top = 0.0
	hud_label.offset_top = 36.0
	hud_label.offset_bottom = 84.0
	hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud_label.add_theme_font_size_override("font_size", 24)
	root.add_child(hud_label)

	# 本局風格小字（每局抽一次，整局固定）
	theme_label = Label.new()
	theme_label.anchor_left = 0.0
	theme_label.anchor_right = 1.0
	theme_label.anchor_top = 0.0
	theme_label.offset_top = 84.0
	theme_label.offset_bottom = 112.0
	theme_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	theme_label.add_theme_font_size_override("font_size", 17)
	theme_label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.88, 0.85))
	root.add_child(theme_label)

	# HUD 旁的模式切換按鈕
	mode_button = Button.new()
	mode_button.text = "切換模式"
	mode_button.anchor_left = 1.0
	mode_button.anchor_right = 1.0
	mode_button.offset_left = -140.0
	mode_button.offset_right = -20.0
	mode_button.offset_top = 30.0
	mode_button.offset_bottom = 82.0
	mode_button.add_theme_font_size_override("font_size", 18)
	mode_button.pressed.connect(_on_mode_pressed)
	root.add_child(mode_button)

	# 鏡頭回中心：拖太遠或雙指縮放後一鍵復位
	var center_btn := Button.new()
	center_btn.text = "回中心"
	center_btn.anchor_left = 1.0
	center_btn.anchor_right = 1.0
	center_btn.offset_left = -140.0
	center_btn.offset_right = -20.0
	center_btn.offset_top = 88.0
	center_btn.offset_bottom = 132.0
	center_btn.add_theme_font_size_override("font_size", 18)
	center_btn.pressed.connect(_on_center_pressed)
	root.add_child(center_btn)

	# 左上角：隨時重開本局（挑戰模式卡關時不用等結算）
	restart_button = Button.new()
	restart_button.text = "重開"
	restart_button.anchor_left = 0.0
	restart_button.anchor_right = 0.0
	restart_button.offset_left = 20.0
	restart_button.offset_right = 116.0
	restart_button.offset_top = 26.0
	restart_button.offset_bottom = 78.0
	restart_button.add_theme_font_size_override("font_size", 20)
	restart_button.pressed.connect(_on_restart_pressed)
	root.add_child(restart_button)

	# 音效開關（右上、回中心之下）
	mute_button = Button.new()
	mute_button.text = "音效：開"
	mute_button.anchor_left = 1.0
	mute_button.anchor_right = 1.0
	mute_button.offset_left = -140.0
	mute_button.offset_right = -20.0
	mute_button.offset_top = 138.0
	mute_button.offset_bottom = 182.0
	mute_button.add_theme_font_size_override("font_size", 18)
	mute_button.pressed.connect(_on_mute_pressed)
	root.add_child(mute_button)

	# 看成績：結算卡片關掉後還能再打開（不想重玩也能欣賞盤面）
	show_result_button = Button.new()
	show_result_button.text = "看成績"
	show_result_button.anchor_left = 1.0
	show_result_button.anchor_right = 1.0
	show_result_button.offset_left = -140.0
	show_result_button.offset_right = -20.0
	show_result_button.offset_top = 188.0
	show_result_button.offset_bottom = 232.0
	show_result_button.add_theme_font_size_override("font_size", 18)
	show_result_button.visible = false
	show_result_button.pressed.connect(_on_show_result_pressed)
	root.add_child(show_result_button)

	# 上排：返回（復原）｜替換（與保留格交換）
	undo_button = _make_button("返回 (%d)" % free_undo_left)
	undo_button.pressed.connect(_on_undo_pressed)
	hold_button = _make_button("替換")
	hold_button.pressed.connect(_on_hold_pressed)
	for b in [undo_button, hold_button]:
		top_row.add_child(b)

	# 下排：左旋轉｜放置｜右旋轉
	var rot_l_btn := _make_button("左旋轉")
	rot_l_btn.pressed.connect(_on_rotate_left_pressed)
	var place_btn := _make_button("放置")
	place_btn.pressed.connect(_on_place_pressed)
	var rot_r_btn := _make_button("右旋轉")
	rot_r_btn.pressed.connect(_on_rotate_pressed)
	for b in [rot_l_btn, place_btn, rot_r_btn]:
		bottom_row.add_child(b)
	_update_hold_button()

	_build_next_preview(root)
	_build_hold_preview(root)


func _update_hud() -> void:
	if hud_label == null:
		return
	var mode := "每日" if is_daily_mode else "無限"
	var left := str(maxi(tiles_left, 0)) if is_daily_mode else "∞"
	hud_label.text = "%s ｜ 剩餘 %s ｜ 分數 %d ｜ 寶石 %d" % [mode, left, score, gems]
	if theme_label:
		theme_label.text = "本局風格：%s" % THEME_NAMES[theme_idx % THEME_NAMES.size()]
	if mode_button:
		mode_button.text = "切換模式"


func _on_mode_pressed() -> void:
	# 先把目前模式的盤面完整存下，再切到目標模式
	_close_result_panel()
	round_over = false
	_save_mode_state(is_daily_mode)
	var target: bool = not is_daily_mode
	is_daily_mode = target
	print("切換為 %s 模式" % ("每日" if target else "無限"))
	if mode_states.has(target):
		_load_mode_state(target) # 舊進度完整還原，不重置
	else:
		# 目標模式尚未開局：清空現有引用後初始化新盤
		grid_data = {}
		place_order = []
		_start_round()


# 把當前模式的盤面存成快照（地塊節點留在場景中，先隱藏）
func _save_mode_state(mode: bool) -> void:
	for c in grid_data.keys():
		var n: Node2D = grid_data[c]["node"]
		if is_instance_valid(n):
			n.visible = false
	if preview_tile and is_instance_valid(preview_tile):
		preview_tile.queue_free()
	preview_tile = null
	_clear_preview_links()
	mode_states[mode] = {
		"grid_data": grid_data, # 淺拷貝字典即可，地塊節點仍在樹上
		"place_order": place_order.duplicate(),
		"score": score,
		"highest_score": highest_score,
		"round_milestone_awarded": round_milestone_awarded,
		"daily_gem_earned": daily_gem_earned,
		"daily_gem_day": daily_gem_day,
		"tiles_left": tiles_left,
		"round_over": round_over,
		"free_undo_left": free_undo_left,
		"preview_sectors": preview_sectors.duplicate(),
		"preview_coord": preview_coord,
		"preview_rotation": preview_rotation,
		"pending_preview": pending_preview.duplicate(),
		"hold_sectors": hold_sectors.duplicate(),
		"next_sectors": next_sectors.duplicate(),
		"bag": bag.duplicate(true),
		"last_sectors": last_sectors.duplicate(),
		"style_idx": style_idx.duplicate(),
		"style_tints": style_tints.duplicate(),
		"theme_idx": theme_idx,
		"rng_seed": rng.seed,
		"rng_state": rng.state,
		"daily_seed": daily_seed,
	}


# 還原指定模式的盤面與分數
func _load_mode_state(mode: bool) -> void:
	var st: Dictionary = mode_states.get(mode, {})
	if st.is_empty():
		return
	grid_data = st["grid_data"]
	for c in grid_data.keys():
		var n: Node2D = grid_data[c]["node"]
		if is_instance_valid(n):
			n.visible = true
	place_order = st["place_order"]
	score = int(st["score"])
	highest_score = int(st["highest_score"])
	round_milestone_awarded = int(st.get("round_milestone_awarded", 0))
	daily_gem_earned = int(st.get("daily_gem_earned", 0))
	daily_gem_day = int(st.get("daily_gem_day", 0))
	tiles_left = int(st["tiles_left"])
	round_over = bool(st["round_over"])
	free_undo_left = int(st["free_undo_left"])
	preview_sectors = st["preview_sectors"]
	preview_coord = st["preview_coord"]
	preview_rotation = int(st["preview_rotation"])
	pending_preview = st["pending_preview"]
	hold_sectors = st["hold_sectors"]
	next_sectors = st["next_sectors"]
	bag = st.get("bag", [])
	last_sectors = st.get("last_sectors", [])
	style_idx = st["style_idx"]
	style_tints = st["style_tints"]
	theme_idx = int(st.get("theme_idx", 0))
	_apply_theme() # 切換模式要把天空換回該局主題
	daily_seed = int(st["daily_seed"])
	rng.seed = int(st["rng_seed"])
	rng.state = int(st["rng_state"])
	if undo_button:
		undo_button.text = "返回 (%d)" % free_undo_left
	# 重建預覽地塊（若有存過座標）
	if not preview_sectors.is_empty():
		preview_tile = _make_tile(preview_coord, preview_sectors, preview_rotation)
		preview_tile.modulate = Color(1, 1, 1, 0.55)
		_set_label(preview_tile, preview_sectors, 0)
		_refresh_preview_links()
	_update_hold_button()
	_refresh_next_preview()
	_refresh_hold_preview()
	_refresh_legal_hints()
	_draw_edge_links()
	_update_hud()


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(148, 68) # 適合手指點擊
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", Color(0.97, 0.95, 0.90))
	b.add_theme_color_override("font_disabled_color", Color(0.55, 0.55, 0.55))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	# 暖色木質按鈕：圓角 + 深色描邊，貼近參考圖的 UI 質感
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.30, 0.24, 0.17, 0.96)
	normal.border_color = Color(0.72, 0.60, 0.40, 0.95)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(14)
	normal.set_content_margin_all(6)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.38, 0.31, 0.22, 0.98)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.22, 0.17, 0.12, 0.98)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b
