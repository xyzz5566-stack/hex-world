// 產生六邊形「扇形切片」美術圖（一片一張 PNG）
// 規格見 assets/art/tiles/README.md：1024×1024、全透明、頂點在正中心、尖端朝上、
// 半徑 = 邊長 45%、不預壓扁、不畫底座陰影。
// 構圖原則：每片只放 1 個主體 + 少量點綴，旋轉三次後才不會變成 9 棟房子擠成一團。
// 用法：node tools/gen_tiles.js
const fs = require("fs");
const path = require("path");
const { createCanvas } = require("@napi-rs/canvas");

const OUT = path.join(__dirname, "..", "assets", "art", "tiles");
const S = 1024;
const C = S / 2;
const R = S * 0.45; // 460

// 扇形四點：中心 + 三個六邊頂點（30° / 90° / 150°，尖端朝上）
function slicePoints() {
  const pts = [];
  for (const deg of [30, 90, 150]) {
    const a = (deg * Math.PI) / 180;
    pts.push([C + Math.cos(a) * R, C - Math.sin(a) * R]);
  }
  return [[C, C], ...pts];
}

function slicePath(ctx) {
  const p = slicePoints();
  ctx.beginPath();
  ctx.moveTo(p[0][0], p[0][1]);
  for (let i = 1; i < p.length; i++) ctx.lineTo(p[i][0], p[i][1]);
  ctx.closePath();
}

function makeRng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

// 扇形內取點：a ∈ [34°,146°]，r 越靠近尖端可用角度越窄，避免突出邊界
function pick(rng, minR, maxR) {
  const r = minR + rng() * (maxR - minR);
  const limit = 56 - (r / R) * 16; // 越外面越收斂，留邊距
  const a = (90 + (rng() * 2 - 1) * limit) * (Math.PI / 180);
  return [C + Math.cos(a) * r, C - Math.sin(a) * r];
}

// 極座標取點：deg 以「尖端朝上」為 90°，r 為 0~1 的半徑比例
function at(deg, r) {
  const a = (deg * Math.PI) / 180;
  return [C + Math.cos(a) * R * r, C - Math.sin(a) * R * r];
}

function mix(a, b, t) {
  const pa = parseInt(a.slice(1), 16);
  const pb = parseInt(b.slice(1), 16);
  const ch = (sh) => Math.round(((pa >> sh) & 255) * (1 - t) + ((pb >> sh) & 255) * t);
  return `rgb(${ch(16)},${ch(8)},${ch(0)})`;
}

function shade(hex, amt) {
  const n = parseInt(hex.slice(1), 16);
  const f = (v) => Math.max(0, Math.min(255, Math.round(v + amt * 255)));
  return `rgb(${f((n >> 16) & 255)},${f((n >> 8) & 255)},${f(n & 255)})`;
}

// ---------- 地面：徑向漸層 + 斑駁 ----------
// 關鍵：漸層圓心必須是「六邊形中心」（= 圖片正中心 = 扇形頂點），
// 這樣三片同地形的扇形旋轉拼起來才會連成一整塊，
// 不會每片各自一條垂直漸層，在接縫處出現三條硬邊。
function ground(ctx, rng, top, bottom, grain) {
  // 幾乎平坦的徑向漸層：只在邊緣暗一階，避免中央出現「聚光燈」亮斑
  const g = ctx.createRadialGradient(C, C, R * 0.15, C, C, R * 1.02);
  g.addColorStop(0, top);
  g.addColorStop(0.6, mix(top, bottom, 0.45));
  g.addColorStop(1, bottom);
  ctx.fillStyle = g;
  ctx.fill();

  for (let i = 0; i < grain; i++) {
    const [x, y] = pick(rng, 30, R * 1.03);
    const r = 1.1 + rng() * 2.2;
    ctx.beginPath();
    ctx.arc(x, y, r, 0, Math.PI * 2);
    ctx.fillStyle = rng() > 0.5 ? "rgba(255,255,255,0.075)" : "rgba(0,0,0,0.035)";
    ctx.fill();
  }

  // 尖端方向打光，靠近中心稍亮（手繪光感）
  const lg = ctx.createRadialGradient(C, C, 30, C, C, R * 1.05);
  lg.addColorStop(0, "rgba(255,255,255,0.05)");
  lg.addColorStop(0.6, "rgba(255,255,255,0.01)");
  lg.addColorStop(1, "rgba(0,0,0,0.06)");
  ctx.fillStyle = lg;
  ctx.fill();
}

// 極淡的邊界收邊：只保留 0.06 透明度的一條細線。
// 太重會讓「三片同地形」的六邊形被切成三塊，看起來像拼貼。
function edgeInk(ctx, alpha = 0.06) {
  const p = slicePoints();
  ctx.save();
  ctx.beginPath();
  ctx.moveTo(p[1][0], p[1][1]);
  ctx.lineTo(p[2][0], p[2][1]);
  ctx.lineTo(p[3][0], p[3][1]);
  ctx.strokeStyle = `rgba(38,30,22,${alpha})`;
  ctx.lineWidth = 5;
  ctx.lineJoin = "round";
  ctx.stroke();
  ctx.restore();
}

function shadow(ctx, x, y, w) {
  ctx.beginPath();
  ctx.ellipse(x, y, w * 0.55, w * 0.15, 0, 0, Math.PI * 2);
  ctx.fillStyle = "rgba(45,35,22,0.18)";
  ctx.fill();
}

// ---------- 城市：一棟主屋 + 一段石階 + 草叢 ----------
function house(ctx, x, y, w, h, roof, roofDark) {
  // 屋身
  const wall = ctx.createLinearGradient(x - w / 2, 0, x + w / 2, 0);
  wall.addColorStop(0, "#fbf3e2");
  wall.addColorStop(1, "#ddcfb4");
  ctx.fillStyle = wall;
  ctx.beginPath();
  ctx.roundRect(x - w / 2, y - h, w, h, 6);
  ctx.fill();
  ctx.strokeStyle = "rgba(48,38,28,0.6)";
  ctx.lineWidth = 3;
  ctx.stroke();

  // 屋瓦：屋脊高起，左右兩坡有明暗
  const rh = w * 0.62;
  ctx.fillStyle = roof;
  ctx.beginPath();
  ctx.moveTo(x - w / 2 - 10, y - h);
  ctx.lineTo(x, y - h - rh);
  ctx.lineTo(x + w / 2 + 10, y - h);
  ctx.closePath();
  ctx.fill();
  ctx.fillStyle = roofDark;
  ctx.beginPath();
  ctx.moveTo(x, y - h - rh);
  ctx.lineTo(x + w / 2 + 10, y - h);
  ctx.lineTo(x, y - h);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = "rgba(40,30,22,0.65)";
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.moveTo(x - w / 2 - 10, y - h);
  ctx.lineTo(x, y - h - rh);
  ctx.lineTo(x + w / 2 + 10, y - h);
  ctx.stroke();

  // 門 + 窗
  ctx.fillStyle = "rgba(66,46,32,0.85)";
  ctx.beginPath();
  ctx.roundRect(x - w * 0.11, y - h * 0.6, w * 0.22, h * 0.6, 3);
  ctx.fill();
  ctx.fillStyle = "rgba(120,180,205,0.9)";
  ctx.beginPath();
  ctx.roundRect(x + w * 0.18, y - h * 0.85, w * 0.2, h * 0.22, 3);
  ctx.fill();
  ctx.strokeStyle = "rgba(48,38,28,0.5)";
  ctx.lineWidth = 2;
  ctx.stroke();
}

function drawCity(ctx, rng, style) {
  const tops = ["#f2e6cb", "#efe4cd", "#f3e9d4"];
  ground(ctx, rng, tops[style % 3], "#cdb287", 1500);

  // 石板路：朝尖端方向的一條窄路
  ctx.save();
  ctx.globalAlpha = 0.45;
  for (let r = 0; r < 7; r++) {
    for (let c = -1; c <= 1; c++) {
      const x = C + c * 70;
      const y = C - 150 - r * 42;
      ctx.beginPath();
      ctx.roundRect(x - 34, y - 16, 68, 32, 9);
      ctx.fillStyle = (r + c) % 2 ? "#e9d9b8" : "#dfcda7";
      ctx.fill();
    }
  }
  ctx.restore();

  // 只畫地面：石板 + 草叢 + 土斑。
  // 建築物交給程式「直立」繪製，貼圖才不會被旋轉成躺著。
  for (let i = 0; i < 10; i++) {
    const [x, y] = pick(rng, 100, R * 0.98);
    ctx.beginPath();
    ctx.ellipse(x, y, 12 + rng() * 16, 7 + rng() * 8, rng(), 0, Math.PI * 2);
    ctx.fillStyle = "rgba(198,180,142,0.15)";
    ctx.fill();
  }
  for (let i = 0; i < 14; i++) {
    const [x, y] = pick(rng, 120, R * 0.95);
    grassTuft(ctx, x, y, 12 + rng() * 6, "rgba(150,158,92,0.5)");
  }
  edgeInk(ctx);
}

function grassTuft(ctx, x, y, s, col) {
  ctx.strokeStyle = col;
  ctx.lineWidth = 2.6;
  ctx.lineCap = "round";
  for (let i = -2; i <= 2; i++) {
    ctx.beginPath();
    ctx.moveTo(x + i * s * 0.2, y);
    ctx.quadraticCurveTo(x + i * s * 0.3, y - s * 0.5, x + i * s * 0.44, y - s * (0.75 + Math.abs(i) * 0.1));
    ctx.stroke();
  }
}

// ---------- 森林：主樹 + 小樹 + 花草 ----------
const FOREST_PAL = [
  { grass: ["#93d762", "#4e9c37"], leaf: "#e0802f", dark: "#b1541b", flower: "#ffd479" }, // 秋楓
  { grass: ["#a3e070", "#5cae44"], leaf: "#f2a3c0", dark: "#cf7495", flower: "#fff0a8" }, // 春花
  { grass: ["#d5e9ea", "#96bcc1"], leaf: "#f4fafb", dark: "#b6cfd3", flower: "#ffffff" }, // 冬雪
];

function tree(ctx, x, y, h, leaf, dark, trunk) {
  // 樹幹
  ctx.strokeStyle = trunk;
  ctx.lineWidth = Math.max(6, h * 0.1);
  ctx.lineCap = "round";
  ctx.beginPath();
  ctx.moveTo(x, y);
  ctx.lineTo(x, y - h * 0.48);
  ctx.stroke();

  // 樹冠：三球堆疊，右下加深
  const blobs = [
    [0, -h * 0.56, h * 0.30],
    [-h * 0.19, -h * 0.45, h * 0.24],
    [h * 0.19, -h * 0.44, h * 0.24],
    [0, -h * 0.74, h * 0.23],
  ];
  for (const [dx, dy, r] of blobs) {
    ctx.beginPath();
    ctx.arc(x + dx, y + dy, r, 0, Math.PI * 2);
    ctx.fillStyle = leaf;
    ctx.fill();
  }
  ctx.beginPath();
  ctx.arc(x + h * 0.13, y - h * 0.4, h * 0.2, 0, Math.PI * 2);
  ctx.fillStyle = dark;
  ctx.fill();
  // 高光一點點，避免整片死平面
  ctx.beginPath();
  ctx.arc(x - h * 0.1, y - h * 0.66, h * 0.09, 0, Math.PI * 2);
  ctx.fillStyle = "rgba(255,255,255,0.35)";
  ctx.fill();
}

function flower(ctx, x, y, r, petal, core) {
  for (let i = 0; i < 5; i++) {
    const a = (i / 5) * Math.PI * 2;
    ctx.beginPath();
    ctx.arc(x + Math.cos(a) * r, y + Math.sin(a) * r * 0.7, r * 0.6, 0, Math.PI * 2);
    ctx.fillStyle = petal;
    ctx.fill();
  }
  ctx.beginPath();
  ctx.arc(x, y, r * 0.5, 0, Math.PI * 2);
  ctx.fillStyle = core;
  ctx.fill();
}

function drawForest(ctx, rng, style) {
  const p = FOREST_PAL[style % 3];
  ground(ctx, rng, p.grass[0], p.grass[1], 1700);

  // 草地色塊
  for (let i = 0; i < 20; i++) {
    const [x, y] = pick(rng, 90, R * 0.98);
    const r = 34 + rng() * 52;
    ctx.beginPath();
    ctx.ellipse(x, y, r, r * 0.5, 0, 0, Math.PI * 2);
    ctx.fillStyle = rng() > 0.5 ? "rgba(255,255,255,0.10)" : "rgba(18,55,18,0.07)";
    ctx.fill();
  }

  // 只畫草地質感：色塊 + 草叢 + 花，樹木由程式直立繪製
  for (let i = 0; i < 14; i++) {
    const [x, y] = pick(rng, 110, R * 0.97);
    grassTuft(ctx, x, y, 12 + rng() * 8, "rgba(40,100,36,0.5)");
  }
  for (let i = 0; i < 5; i++) {
    const [x, y] = pick(rng, 140, R * 0.92);
    flower(ctx, x, y, 8 + rng() * 4, p.flower, "#e8a92e");
  }
  edgeInk(ctx);
}

// ---------- 湖泊：水面波紋 + 小棧橋 + 荷葉 ----------
const LAKE_PAL = [
  { top: "#d8f2f7", bottom: "#7cc3d8", ripple: 0.82 }, // 冰湖
  { top: "#9fe1f4", bottom: "#2b96c4", ripple: 0.72 }, // 藍湖
];

function wave(ctx, x, y, w, h, col, lw) {
  ctx.strokeStyle = col;
  ctx.lineWidth = lw;
  ctx.lineCap = "round";
  ctx.beginPath();
  ctx.moveTo(x - w / 2, y);
  ctx.quadraticCurveTo(x - w * 0.22, y - h, x, y);
  ctx.quadraticCurveTo(x + w * 0.22, y + h, x + w / 2, y);
  ctx.stroke();
}

function drawLake(ctx, rng, style) {
  const p = LAKE_PAL[style % 2];
  ground(ctx, rng, p.top, p.bottom, 950);

  // 波紋：越靠尖端越小，做出縱深
  for (let i = 0; i < 14; i++) {
    const [x, y] = pick(rng, 100, R * 0.95);
    const far = (C - y) / R;
    wave(
      ctx,
      x,
      y,
      36 + (1 - far) * 70,
      5 + rng() * 5,
      `rgba(255,255,255,${(0.35 + rng() * 0.4) * p.ripple})`,
      3 + rng() * 2.5
    );
  }

  // 荷葉 + 水面反光
  for (let i = 0; i < 5; i++) {
    const [x, y] = pick(rng, 140, R * 0.9);
    ctx.beginPath();
    ctx.ellipse(x, y, 16 + rng() * 8, 8 + rng() * 4, rng() * 0.6, 0, Math.PI * 2);
    ctx.fillStyle = "rgba(72,158,96,0.9)";
    ctx.fill();
    ctx.beginPath();
    ctx.ellipse(x, y, 16 + rng() * 8, 8 + rng() * 4, rng() * 0.6, Math.PI * 0.15, Math.PI * 0.9);
    ctx.fillStyle = "rgba(255,255,255,0.18)";
    ctx.fill();
  }
  for (let i = 0; i < 26; i++) {
    const [x, y] = pick(rng, 80, R * 0.98);
    ctx.beginPath();
    ctx.arc(x, y, 1.8 + rng() * 2.6, 0, Math.PI * 2);
    ctx.fillStyle = "rgba(255,255,255,0.65)";
    ctx.fill();
  }
  edgeInk(ctx);
}

function render(name, painter, style) {
  const canvas = createCanvas(S, S);
  const ctx = canvas.getContext("2d");
  ctx.clearRect(0, 0, S, S);
  const rng = makeRng(20261219 + name.charCodeAt(0) * 31 + style * 977);
  ctx.save();
  slicePath(ctx);
  ctx.clip();
  painter(ctx, rng, style);
  ctx.restore();
  fs.writeFileSync(path.join(OUT, `${name}.png`), canvas.encodeSync("png"));
}

fs.mkdirSync(OUT, { recursive: true });
render("city", drawCity, 0);
render("forest", drawForest, 0);
render("lake", drawLake, 0);
render("city_0", drawCity, 0);
render("city_1", drawCity, 1);
render("city_2", drawCity, 2);
render("forest_0", drawForest, 0);
render("forest_1", drawForest, 1);
render("forest_2", drawForest, 2);
render("lake_0", drawLake, 0);
render("lake_1", drawLake, 1);
console.log("done:", fs.readdirSync(OUT).filter((f) => f.endsWith(".png")).length, "png");
