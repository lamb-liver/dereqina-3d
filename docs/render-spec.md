# 渲染規格

這份只記規格，不含模型檔。日常編譯不需要原模型。

原工程在擁有者的 Mac 上：`Desktop/德蕾琪娜3D-0.5.16-完整工程/04_渲染與模型`。約 169 MB，含第三方 MMD 模型壓縮檔。不要提交進倉庫。擁有者已備份到外接碟 `/Volumes/ex/德蕾琪娜3D素材`，大小 169 MB，並核對過與原工程相同。

輸出工具套件名 `dereqina-pose-export` 0.5.16。相依：three 0.167.1、esbuild 0.25.12、fflate 0.8.2。`bake.sh` 先跑 `node src/build.mjs`，再跑 `node inspect.mjs <in> export <out>`。

## 渲染器

- three.js `WebGLRenderer`：`alpha: true`、`preserveDrawingBuffer: true`、`antialias: true`
- 材質貼圖：`emissive *= 0.06`

## 鏡頭

`OrthographicCamera`，near 為 `.001`。

`fit()`：

- `mid` 是模型包圍盒中心，`model.position -= mid`
- `frame = max(extent.y/0.935, extent.x*13/12/0.91, extent.z*13/12/0.91)`
- left/right = `∓frame*6/13`，top/bottom = `±frame/2`，比例 12:13
- `camera.position.z = 2*frame`，`far = 5*frame`

匯出使用 zoom（scale）100%、pan 0。模型依各動作的 yaw 角度旋轉。

## 燈光

- `HemisphereLight(0xf7f9ff, 0xefe2df, 1.05)`
- 主光 `DirectionalLight` `0xfffaf6`，強度 1.58，位置 `(-4, 8, 7)`
- 輪廓光 `DirectionalLight` `0xe8f0ff`，強度 0.85，位置 `(5, 3, -4)`

## 比例

`rigScale` 是左右兩側 `(足.worldY − 足首.worldY)/8` 的平均。結果落在 `(0.15, 6)` 才採用，否則用 1。

## 影格包

- schema `dereqina-3d-pack-v1`
- fps 15，canonicalPt 144，sizesPt `[108, 144, 216]`
- 影格 288×312，也就是 144 pt 的 2 倍，比例 12:13
- 遮罩 144×156，alpha 以 raw deflate、level 6 壓縮
- alphaThreshold 24
- 第 i 格取樣在 `t = i/15`。`wind` 用 `i%24`
- 取樣器內部 30 fps，物理步進 60 Hz，子步在 `(f−0.5)/fps` 與 `f/fps`

## 錨點

- `footYFrac = max(0.005, (156−1−idle maxY)/156)`
- 座位：`y = bbox.min.y+(4.82+offset*0.16)*rigScale`，`z = −4.13*rigScale`，尺寸 `8.5×0.42×5.1 * rigScale`
- `seatYFrac` 由座面頂 `bbox.min.y+(4.82+0.21)*rigScale` 算出：`ndcY=(seatTopWorld−cam.y)/cam.top`，再 `clamp((ndcY+1)/2, 0.08, 0.65)`
- `sitXFrac` 預設 0.48

目前倉庫清單是 `footYFrac` 0.0321、`seatYFrac` 0.3158、`sitXFrac` 0.48。

## 0.5.16 核心動作

| id | vmd | yaw | loop | seated |
| --- | --- | --- | --- | --- |
| idle | idle | 0 | 是 | 否 |
| start | start | −90 | 否 | 否 |
| walk | walk | −90 | 是 | 否 |
| stop | stop | −90 | 否 | 否 |
| stretch | stretch | 0 | 否 | 否 |
| tuck | tuck | 15 | 否 | 否 |
| look | look | 0 | 否 | 否 |
| greeting | greeting | 0 | 否 | 否 |
| drowsy | drowsy | 0 | 是 | 否 |
| sit | sit | 35 | 否 | 是 |
| perch | perch | 35 | 是 | 是 |
| rise | rise | 35 | 否 | 是 |

上表與目前 `macos/pack/manifest.json` 的 id、yaw、loop、seated 一致。

## 0.5.16 之後才出現在倉庫裡的動作

這些在 `macos/Extras/manifest.json`。原始渲染設定這次沒有從擁有者工具重新核對，標成來源設定未知，先以清單為準：

| id | 清單裡的 yaw | loop | seated |
| --- | --- | --- | --- |
| gaze | 0 | 否 | 否 |
| wriggle | 0 | 是 | 否 |
| nuzzle | 0 | 否 | 否 |
| rightstart | 90 | 否 | 否 |
| rightwalk | 90 | 是 | 否 |
| rightstop | 90 | 否 | 否 |
| settle | 35 | 否 | 是 |
| flight | 35 | 否 | 是 |
| breath | 0 | 否 | 否 |
| swing | 35 | 是 | 是 |
| seatpat | 35 | 否 | 是 |
| boot | 0 | 否 | 否 |
| wind | 0 | 否 | 否 |
| leftboot | 0 | 否 | 否 |
| tilt | 0 | 否 | 否 |
| seattilt | 35 | 否 | 是 |
| twirl | 0 | 否 | 否 |

`Extras` 裡也有 `start`、`stop`，yaw 與核心包相同。0.9.7 起 `stretch` 與 `greeting` 也放在 `Extras`，用來覆寫核心包同名片段。重繪前要再對一次原工具，不要只靠這張表。
