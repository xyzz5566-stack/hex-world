# 地塊切片素材（一個扇形 = 一張圖）

程式入口：`node_2d.gd` 的 `_sector_texture()` / `_add_sector_sprite()`。
**這個資料夾不存在任何檔案時，遊戲完全照舊用程式繪製，不會報錯、不會空白。**

## 為什麼是「切片」而不是「整塊六邊形」

一塊地塊 = 3 片 120° 扇形，每片各自裝一種地形。
每片都獨立旋轉後再組起來，所以 1 色（CCC）、2 色（CCF）、3 色（CFL）都能組出來，
「左旋轉 / 右旋轉」也才有意義。

```
       ╱╲
      ╱ C╲        一片 = 一張 PNG
     ╱────╲       外緣是「尖端」（兩條直邊交於一點），不是圓弧
    ╲ F  L ╱
     ╲    ╱
      ╲  ╱
```

## 檔案規格

| 項目 | 值 |
|---|---|
| 尺寸 | 1024 × 1024 PNG（正方形，程式會自動縮放） |
| 背景 | 全透明（alpha） |
| 形狀 | 120° 扇形，**頂點在圖片正中心** |
| 外緣 | 尖端（兩條直邊交於一點），**不可畫成圓弧** |
| 切片半徑 | 圖片邊長的 45%（= 460px，改這個要同步 `SECTOR_TEX_R_RATIO`） |
| 方向 | **尖端朝正上方**（未旋轉狀態），程式負責轉到正確角度 |
| 立體感 | 不要畫厚土台、不要陰影、不要底座，只畫「地面本身 + 站在上面的小物件」 |
| 壓扁 | **不要**預先壓扁，程式用 `ISO_Y = 0.56` 處理斜視角 |

## 檔名規則

```
<地形>.png            ← 通用版（所有風格共用）
<地形>_<風格>.png     ← 專屬版（優先使用）
```

地形：`city` / `forest` / `lake`
風格索引：`0`、`1`、`2`（對應 `node_2d.gd` 的 `STYLE_NAMES`）

```
city.png          ← 城市通用
city_0.png        ← 中國傳統
city_1.png        ← 歐式城堡
city_2.png        ← 美式摩天樓
forest_0.png      ← 秋楓
forest_1.png      ← 春花
forest_2.png      ← 冬雪
lake.png
lake_0.png        ← 冰湖
lake_1.png        ← 藍湖
```

**先放 3 張通用版（`city.png` / `forest.png` / `lake.png`）就能看到整套效果**，
風格版之後慢慢補，補一張就自動生效，不用改程式。

## Flow 生圖指令（一片一張）

```
A single 120-degree pizza-slice shaped piece of terrain, apex exactly at the
center of the canvas, the outer tip pointed (two straight chords meeting at a
point), not a rounded arc. Fully transparent background outside the slice.
Isometric 2.5D game art, hand-painted cartoon style, thick soft dark outline,
no pedestal, no dirt side wall, no shadow, no text.
Slice radius = 45% of canvas width. Canvas 1024x1024.

Subject: dry earth with light stone paving, a small wooden cart
```

Subject 換成：

- 城市：`dry earth with light stone paving, a small wooden cart`
- 森林：`lush green grass with tiny flowers, a single autumn maple`
- 湖泊：`clear turquoise water with soft ripples, a small wooden dock`

注意：**小物件要畫在切片範圍內**，不要超出扇形邊界，否則會被鄰片覆蓋。
