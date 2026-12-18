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


func _ready() -> void:
	camera = get_node_or_null("Camera2D") as Camera2D
	_init_daily_seed()
	# 三塊測試地塊
	_make_tile(Vector2i(0, 0), Terrain.CITY, 0)
	_make_tile(Vector2i(1, 0), Terrain.FOREST, 0)
	_make_tile(Vector2i(0, 1), Terrain.LAKE, 0)
	for c in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		_recalculate_tile_and_neighbors(c, false)
	_build_ui()
	_update_hud()


# 每日挑戰固定種子：YYYYMMDD 轉整數
func _init_daily_seed() -> void:
	daily_seed = int(Time.get_date_string_from_system().replace("-", ""))
	if is_daily_mode:
		rng.seed = daily_seed
	else:
		rng.randomize()
	if is_daily_mode:
		tiles_left = 60


func _next_terrain() -> int:
	return rng.randi() % 3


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
	poly.color = TERRAIN_COLORS[terrain]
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


func _on_rotate_pressed() -> void:
	if preview_tile == null:
		print("先點空白格產生預覽")
		return
	preview_rotation = (preview_rotation + 1) % 6
	preview_tile.rotation_degrees = preview_rotation * 60.0
	preview_tile.get_node("InfoLabel").rotation_degrees = -preview_rotation * 60.0


func _on_place_pressed() -> void:
	if preview_tile == null:
		print("沒有預覽地塊")
		return
	if is_daily_mode and tiles_left <= 0:
		print("每日地塊已用盡")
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
	if is_daily_mode:
		tiles_left -= 1
	_recalculate_tile_and_neighbors(coord, true)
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
	# 同步回退分數與剩餘地塊
	score -= int(entry.get("score", 0))
	if is_daily_mode:
		tiles_left += 1
	free_undo_left -= 1
	undo_button.text = "復原 (%d)" % free_undo_left
	_recalculate_tile_and_neighbors(coord, false)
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
	var left := str(tiles_left) if is_daily_mode else "∞"
	hud_label.text = "%s ｜ 剩餘 %s ｜ 分數 %d" % [mode, left, score]


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(148, 72) # 適合手指點擊
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 24)
	return b
