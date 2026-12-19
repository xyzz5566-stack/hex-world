# 切片美術產生器

`node tools/gen_tiles.js` 會輸出 `assets/art/tiles/*.png`（11 張，1024×1024 透明 PNG）。

- 需要一次性安裝：`cd tools && npm i @napi-rs/canvas`
- 只產生「地面」：石板／草地／水面。
- **不要**把房屋、樹木畫進貼圖：貼圖會被旋轉 120°/240°，建築會歪成躺著的。
  立體物件由 `node_2d.gd` 的 `_add_sector_props()` 直立繪製。
- 地形色相鎖死（城市砂土、森林綠、湖泊藍），風格差異只靠色調 ±6% 與物件造型。
