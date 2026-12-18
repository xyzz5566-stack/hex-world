extends Node2D
# 無限六邊形拼接：純觸控操作，底部按鈕取代所有鍵盤輸入

const HEX_SIZE := 60.0 # 六邊形外接圓半徑（Pointy-top）
const DIRS := [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]

enum Terrain { CITY, FOREST, LAKE }

const TERRAIN_COLORS := [
	Color(0.36, 0.46, 0.57), # CITY 灰藍
	Color(0.18, 0.42, 0.25), # FOREST 森林綠
	Color(0.18, 0.55, 0.75), # LAKE 湖水藍
]
const TERRAIN_SHORT := ["C", "F", "L"]

# 每局隨機風格主題（各抽 1 種，未來對應換圖）
const STYLE_NAMES := [
	["中國傳統", "歐式城堡", "美式摩天樓"],
	["秋楓", "春花", "冬雪"],
	["冰湖", "藍湖"],
]
# 風格色調（乘上地形基色做微調）
const STYLE_TINTS := [
	[Color(0.95, 0.74, 0.56), Color(0.86, 0.87, 0.92), Color(0.62, 0.75, 0.95)],
	[Color(1.0, 0.62, 0.28), Color(0.95, 0.78, 0.86), Color(0.84, 0.93, 1.0)],
	[Color(0.78, 0.93, 1.0), Color(0.36, 0.62, 0.95)],
]

var grid_data := {} # { Vector2i: { terrain, rotation, node, match_count } }
var place_order: Array[Vector2i] = []

var preview_tile: Node2D = null
var preview_coord := Vector2i.ZERO
var preview_rotation := 0
var preview_terrain := 0

var free_undo_left := 5
var undo_button: Button = null

# Camera2D 拖曳／縮放
var camera: Camera2D = null
const DRAG_THRESHOLD := 10.0 # 位移門檻：超過即視為拖曳
const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0
var dragging := false
var drag_moved := false
var drag_total := 0.0
var touches := {} # 手指 index -> 螢幕座標
var pinch_dist := -1.0

# 分數與每日模式
var hud_label: Label = null
var score := 0
var tiles_left := -1 # -1 表示無限
var is_daily_mode := false
var daily_seed := 0
var rng := RandomNumberGenerator.new()

# 每局風格與寶石里程碑
var style_idx := [0, 0, 0]
var style_tints := [Color.WHITE, Color.WHITE, Color.WHITE]
var gems := 0
var highest_score := 0 # 復原不回退，避免重複刷寶石
var round_over := false
var mode_button: Button = null

# 連線提示與邊緣融合圖層
var preview_links: Node2D = null # 預覽時的即時連線提示
var edge_links: Node2D = null # 已放置地塊的同地形連通色帶


func _ready() -> void:
	camera = get_node_or_null("Camera2D") as Camera2D
	preview_links = Node2D.new()
	preview_links.name = "PreviewLinks"
	add_child(preview_links)
	edge_links = Node2D.new()
	edge_links.name = "EdgeLinks"
	add_child(edge_links)
	_build_ui()
	_start_round()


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
	score = 0
	highest_score = 0
	gems = 0
	free_undo_left = 5
	if undo_button:
		undo_button.text = "復原 (%d)" % free_undo_left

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

	# 三塊起始地塊（不列入復原紀錄）
	_place_initial(Vector2i(0, 0), Terrain.CITY)
	_place_initial(Vector2i(1, 0), Terrain.FOREST)
	_place_initial(Vector2i(0, 1), Terrain.LAKE)
	for c in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		_recalculate_tile_and_neighbors(c, false)
	_draw_edge_links()
	_update_hud()


# 每局抽一次三種地形風格
func _roll_styles() -> void:
	for t in 3:
		style_idx[t] = rng.randi() % STYLE_NAMES[t].size()
		style_tints[t] = STYLE_TINTS[t][style_idx[t]]


func _place_initial(coord: Vector2i, terrain: int) -> void:
	grid_data[coord] = {
		"terrain": terrain,
		"rotation": 0,
		"node": _make_tile(coord, terrain, 0),
		"match_count": 0,
		"score": 0,
	}


func _next_terrain() -> int:
	return rng.randi() % 3


# 地形最終色：基色 × 本局風格色調（明確回傳 Color，避免型別推斷失敗）
func _terrain_color(terrain: int) -> Color:
	var base: Color = TERRAIN_COLORS[terrain]
	var tint: Color = style_tints[terrain]
	return base * tint


# ---------- 座標換算 ----------

func _hex_to_pixel(c: Vector2i) -> Vector2:
	return Vector2(HEX_SIZE * sqrt(3.0) * (c.x + c.y * 0.5), HEX_SIZE * 1.5 * c.y)


func _pixel_to_hex(p: Vector2) -> Vector2i:
	var q := (sqrt(3.0) / 3.0 * p.x - p.y / 3.0) / HEX_SIZE
	var r := (2.0 / 3.0 * p.y) / HEX_SIZE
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
		var a := deg_to_rad(60.0 * i + 30.0) # Pointy-top
		pts.append(Vector2(cos(a), sin(a)) * HEX_SIZE)
	return pts


func _make_tile(coord: Vector2i, terrain: int, rotation: int) -> Node2D:
	var tile := Node2D.new()
	tile.position = _hex_to_pixel(coord)
	tile.rotation_degrees = rotation * 60.0

	var poly := Polygon2D.new()
	poly.polygon = _hex_points()
	poly.color = _terrain_color(terrain)
	tile.add_child(poly)

	var lbl := Label.new()
	lbl.name = "InfoLabel"
	lbl.position = Vector2(-HEX_SIZE, -12.0)
	lbl.size = Vector2(HEX_SIZE * 2.0, 24.0)
	lbl.rotation_degrees = -rotation * 60.0 # 文字保持水平
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	lbl.add_theme_constant_override("outline_size", 4)
	tile.add_child(lbl)

	add_child(tile)
	return tile


func _set_label(tile: Node2D, terrain: int, lv: int) -> void:
	var lbl := tile.get_node_or_null("InfoLabel") as Label
	if lbl:
		lbl.text = "%s Lv.%d" % [TERRAIN_SHORT[terrain], lv]


# ---------- 預覽與放置 ----------

func _show_preview(coord: Vector2i) -> void:
	if preview_tile and is_instance_valid(preview_tile):
		preview_tile.queue_free()
	preview_coord = coord
	preview_terrain = _next_terrain()
	preview_rotation = 0
	preview_tile = _make_tile(coord, preview_terrain, 0)
	preview_tile.modulate = Color(1, 1, 1, 0.55)
	_set_label(preview_tile, preview_terrain, 0)
	_refresh_preview_links()


func _on_rotate_pressed() -> void:
	if preview_tile == null:
		print("先點空白格產生預覽")
		return
	preview_rotation = (preview_rotation + 1) % 6
	preview_tile.rotation_degrees = preview_rotation * 60.0
	preview_tile.get_node("InfoLabel").rotation_degrees = -preview_rotation * 60.0
	_refresh_preview_links()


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
	grid_data[coord] = {
		"terrain": preview_terrain,
		"rotation": preview_rotation,
		"node": tile,
		"match_count": 0,
		"score": 0,
	}
	place_order.append(coord)
	# 計分：基礎 10 + 每相鄰同地形 10 + 六連額外 50
	var same := 0
	for d in DIRS:
		var nb: Vector2i = coord + d
		if grid_data.has(nb) and grid_data[nb]["terrain"] == preview_terrain:
			same += 1
	var gained := 10 + same * 10 + (50 if same >= 6 else 0)
	grid_data[coord]["score"] = gained
	score += gained
	_clear_preview_links()
	_bounce_in(tile)
	var pop_text := "+%d" % gained
	if same >= 6:
		pop_text = "6連 +%d!" % gained
	_float_score(coord, pop_text)
	if score > highest_score:
		highest_score = score
	# 每 100 分 1 顆寶石（以歷史最高分計算，復原不會重複刷）
	gems = int(highest_score / 100.0)
	if is_daily_mode:
		tiles_left -= 1
		if tiles_left <= 0:
			round_over = true
			print("本局結束：每日 60 格已用盡，總分 %d" % score)
	_recalculate_tile_and_neighbors(coord, true)
	_draw_edge_links()
	_update_hud()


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
	undo_button.text = "復原 (%d)" % free_undo_left
	_recalculate_tile_and_neighbors(coord, false)
	_draw_edge_links()
	_update_hud()


# ---------- 連線數重算 ----------

func _recalculate_tile_and_neighbors(coord: Vector2i, animate: bool) -> void:
	var targets: Array = [coord]
	for d in DIRS:
		targets.append(coord + d)
	for c in targets:
		if not grid_data.has(c):
			continue
		var terrain: int = grid_data[c]["terrain"]
		var count := 0
		for d in DIRS:
			var nb: Vector2i = c + d
			if grid_data.has(nb) and grid_data[nb]["terrain"] == terrain:
				count += 1
		var old: int = grid_data[c]["match_count"]
		grid_data[c]["match_count"] = count
		var node: Node2D = grid_data[c]["node"]
		_set_label(node, terrain, count)
		if animate and count > old:
			_pop(node)
			if count >= 6:
				print("六連達成！ %s 於 %s" % [TERRAIN_SHORT[terrain], str(c)])
			elif count >= 2:
				print("升級 Lv.%d：%s 於 %s" % [count, TERRAIN_SHORT[terrain], str(c)])


func _pop(node: Node2D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector2(1.2, 1.2), 0.09)
	tw.tween_property(node, "scale", Vector2.ONE, 0.12)


# 確認放置的彈跳：0.7 -> 1.1 -> 1.0，總時長約 0.2 秒
func _bounce_in(node: Node2D) -> void:
	node.scale = Vector2(0.7, 0.7)
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector2(1.1, 1.1), 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector2.ONE, 0.1)


# 得分跳字：往上飄並淡出後移除
func _float_score(coord: Vector2i, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size = Vector2(160, 40)
	lbl.position = _hex_to_pixel(coord) + Vector2(-80, -HEX_SIZE * 0.8)
	lbl.add_theme_font_size_override("font_size", 30)
	lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.55))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("outline_size", 5)
	add_child(lbl)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 70.0, 0.7)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.7)
	tw.chain().tween_callback(lbl.queue_free)


# ---------- 連線提示（預覽） ----------

func _hex_center(coord: Vector2i) -> Vector2:
	return _hex_to_pixel(coord)


# 預覽地塊與同地形鄰居之間的亮色連線
func _refresh_preview_links() -> void:
	if preview_links == null:
		return
	_clear_preview_links()
	if preview_tile == null:
		return
	for d in DIRS:
		var nb: Vector2i = preview_coord + d
		if grid_data.has(nb) and int(grid_data[nb]["terrain"]) == preview_terrain:
			_draw_link(preview_links, preview_coord, nb, Color(1, 1, 0.6, 0.95), 12.0)


func _clear_preview_links() -> void:
	if preview_links == null:
		return
	for c in preview_links.get_children():
		c.queue_free()


func _draw_link(parent: Node2D, a: Vector2i, b: Vector2i, color: Color, width: float) -> void:
	var line := Line2D.new()
	line.add_point(_hex_center(a))
	line.add_point(_hex_center(b))
	line.width = width
	line.default_color = color
	line.z_index = -1
	parent.add_child(line)


# 已放置的同地形相鄰地塊之間畫連通色帶（Approach A 預留接口）
func _draw_edge_links() -> void:
	if edge_links == null:
		return
	for c in edge_links.get_children():
		c.queue_free()
	for coord in grid_data.keys():
		var terrain: int = grid_data[coord]["terrain"]
		# 只往兩個方向畫，避免重複
		for d in [DIRS[0], DIRS[1], DIRS[2]]:
			var nb: Vector2i = coord + d
			if grid_data.has(nb) and int(grid_data[nb]["terrain"]) == terrain:
				var col: Color = _terrain_color(terrain)
				col.a = 0.45
				_draw_link(edge_links, coord, nb, col, 18.0)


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
				dragging = true
			elif touches.size() == 2:
				dragging = false
				pinch_dist = _touch_distance()
		else:
			if touches.has(event.index) and touches.size() == 1:
				if not drag_moved:
					_handle_tap(event.position) # 未超過門檻才視為點擊
			touches.erase(event.index)
			if touches.size() < 2:
				pinch_dist = -1.0
			if touches.is_empty():
				dragging = false
	elif event is InputEventScreenDrag:
		touches[event.index] = event.position
		if touches.size() >= 2:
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
			dragging = true
		else:
			if not drag_moved:
				_handle_tap(event.position)
			dragging = false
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
	_show_preview(coord)


# ---------- 底部 UI ----------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	box.anchor_left = 0.0
	box.anchor_right = 1.0
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_top = -108.0
	box.offset_bottom = -32.0 # 預留底部安全邊界
	root.add_child(box)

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

	var rotate_btn := _make_button("旋轉")
	rotate_btn.pressed.connect(_on_rotate_pressed)
	var place_btn := _make_button("確認放置")
	place_btn.pressed.connect(_on_place_pressed)
	undo_button = _make_button("復原 (%d)" % free_undo_left)
	undo_button.pressed.connect(_on_undo_pressed)

	for b in [rotate_btn, place_btn, undo_button]:
		box.add_child(b)


func _update_hud() -> void:
	if hud_label == null:
		return
	var mode := "每日" if is_daily_mode else "無限"
	var left := str(maxi(tiles_left, 0)) if is_daily_mode else "∞"
	hud_label.text = "%s ｜ 剩餘 %s ｜ 分數 %d ｜ 寶石 %d" % [mode, left, score, gems]
	if mode_button:
		mode_button.text = "切換模式"


func _on_mode_pressed() -> void:
	is_daily_mode = not is_daily_mode
	print("切換為 %s 模式，重新開局" % ("每日" if is_daily_mode else "無限"))
	_start_round()


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(148, 72) # 適合手指點擊
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 24)
	return b
