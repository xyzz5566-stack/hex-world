# HANDOVER — 方向式旋轉（已完成，2026-12-18）

## 專案現況

- Repo：`xyzz5566-stack/hex-world`（分支 `main`）
- 唯一邏輯檔：`node_2d.gd`（繁中註解、不重寫整檔；**禁止執行 godot**）
- 部署：push `main` → GitHub Actions `deploy-web.yml` 自動匯出 Web 並發佈 gh-pages
- 已可運作：抽牌袋、閒置格替換、連點放置、拖曳旋轉（角度累積式）、連通色帶、合法空位提示

## 需求（本次要做的）

目前旋轉是「拖曳位移累積到門檻才轉一格」（`_rotate_drag_step()`）。
要改成**方向式**：按住預覽地塊後，手指滑到六邊形的哪個方位，就讓地塊轉到那個方位（絕對角度，不是相對累積）。

### 幾何對照（很重要，別重算錯）

- 頂點：`_hex_vertex(i)` = 角度 `60*i + 30`（Pointy-top，已做斜視 `_flatten`）
- 方向：`DIRS[i]`，`i = 0..5` 對應 E, NE, NW, W, SW, SE
- 幾何邊：`_dir_to_edge(i) = 5 - i`
- 旋轉與扇形的關係（`_sector_terrain_at()`）：

```
local_edge  = (geo_edge - rot + 6) % 6
sector_idx  = local_edge / 2        # 每 2 條邊一個扇形
```

### 建議實作

1. 新增 `_pointer_to_geo_edge(world_pos) -> int`：
   - `v = world_pos - _hex_center(preview_coord)`
   - 先還原斜視：`v.y /= ISO_Y`
   - `ang = atan2(v.y, v.x)`（度），`k = int(round(ang / 60.0))`
   - 幾何邊索引 `geo_edge = k`（邊的正中央方向約在 30°+60k，需以實測微調 ±1；用 `_hex_vertex` 反推確認）
2. 新增 `_rotation_for_geo_edge(geo_edge) -> int`：期望該 `geo_edge` 落在扇形 0 或 1 的邊界，取 `rot = (geo_edge) % 6` 後用 `_sector_terrain_at` 驗算，選出讓「目標邊屬於最接近的扇形」的 rot。
3. `_on_rotate_drag` 路徑改為：
   - 每次 `InputEventScreenDrag` / `InputEventMouseMotion`（`rotate_drag_active`）時算出目標 `rot`
   - 若 `rot != preview_rotation` → `preview_rotation = rot` 並重繪（`_redraw_sectors` + `_refresh_preview_links`）
   - 保留 10~15° 的死區（dead zone）避免抖動
4. 方向式旋轉**不需要**磁吸門檻 `ROTATE_PX_*`；可保留常數但不再使用，或留給「相對模式」備用。

### 已知地雷（前幾次踩過，別重犯）

- ❌ **不要在 `_rotate_preview()` 內重置 `rotate_drag_accum`**：拖曳每格都會呼叫它，會讓累加永遠歸零 → 完全不能拖。
- ❌ `_rotate_drag_step()` 的 `while` 必須「先消耗位移再轉」，且殘量 `clampf(±0.99*need)`，否則會無限迴圈 → 每圈 `_redraw_sectors()` 建節點 → 瀏覽器 OOM。
- ❌ 存取 `sectors[0]` 前一律 `if arr.is_empty(): return`，避免 `Index 0 out of bounds`。
- ❌ 手牌（`pending_preview`）與 `next_sectors` **不可共用同一份陣列**；`_show_preview()` 只認 `pending_preview`，否則會出現「替換後手上還是同一塊」。
- ❌ 替換後要 `_reset_gesture_flags()`，否則拖曳旗標卡住。


### 實作結果（2026-12-18 已上線）

- commit `f3fba33`，gh-pages 已部署成功（run #50294310181）。
- `_pointer_to_geo_edge()`：`v = world_pos - _hex_center(preview_coord)`，`v.y /= ISO_Y`，
  `k = round((atan2deg(v) - 60) / 60)`，`geo_edge = (k % 6 + 6) % 6`（幾何邊 e 的邊中點在 `60*e+60`）。
  離中心 < `HEX_SIZE*0.3` 回 -1（方位無意義）。
- `_update_directional_rotation()`：`preview_rotation = geo_edge`（絕對角度）；12° 滯後死區
  （`d_new + ROTATE_DEAD_DEG > d_cur` 就不轉）防交界抖動；朝向真的變才重繪。
- 輸入：`InputEventScreenDrag`（旋轉中單指）與 `InputEventMouseMotion` 改呼叫
  `_update_dir_rotation_from_screen(event.position)`；`_rotate_drag_step()` 與 `ROTATE_PX_*` 保留但已無呼叫點。
- 手感微調只需改 `ROTATE_DEAD_DEG`（現 12°）。
- 憑證：push 用 `GITHUB_PAT_HEXWORLD`（受保護憑證庫）；
  `~/.config/openclaw-git/github-token` 那顆舊 PAT 缺 Contents 寫入權限，push 會 403，勿用。

## 驗收

- 按住預覽地塊 → 手指移到正上方 → 地塊轉到該方位；移到右下 → 轉到右下，且不會抖動。
- 拖曳三圈不會卡頓、記憶體不爆。
- 鏡頭拖曳（非預覽處）、連點放置、替換仍正常。
- `git diff --check` 通過，單行 commit，push 後等 Actions 部署，Ctrl+Shift+R 重載測試。
