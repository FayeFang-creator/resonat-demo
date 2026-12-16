# 3D 模型 refine 指南

给接手 Ambient Home 3D 模型的人（或其他 AI 模型）看。读完应该知道：每个物体现在从哪来、改哪里、怎么换成更好的模型、改完怎么验证，以及哪些坑已经踩过。

App 是 visionOS 26 + RealityKit，工程在 `visionos/AmbientHome`。物体的含义（材质 → 音乐风格、款式 → 音乐倾向）在后端 `backend/data/home_scene.json`。

---

## 1. 现状：每个物体从哪来

物体按房间分，`id` / `shape` 见 `home_scene.json`。外观有三种来源：

| 物体 (`shape`) | 款式 id（App 与后端必须一致） | 外观来源 | 代码 / 文件 |
|---|---|---|---|
| `moka_pot` 摩卡壶 | silver, red, teal, graphite | 银色和石墨色使用下载模型；red 为红色八角壶，teal 保留旧 ID，对应黄色彩壶 | `Models3D/moka_pot.usdz`、`Immersive/MokaPot.swift` |
| `vase` 花瓶 | vase, vase_blue, vase_folk | Blender 脚本建模 | `Models3D/vase*.usdz`，`blender/build_models.py`；花瓣在 App 里再加工：`Immersive/Petals.swift` |
| `chess` 国际象棋 | maple, walnut | Sketchfab 下载 → Blender 加工 | `Models3D/chess.usdz` |
| `plush` 毛绒玩具 | plush, plush_monster, plush_dog, plush_moss, plush_pebble | 前三款用 Blender，后两款随节拍摆动和侧目 | `Immersive/OddPair.swift`、 `Models3D/plush*.usdz`，`blender/build_models.py` |
| `snow_globe` 雪球 | classic, beanie, cocoa, twenty7, knit_tree | Swift 代码生成；classic 里的雪人是 Sketchfab 下载 | `Immersive/SnowGlobe.swift`、`Immersive/WinterScenes.swift`、`Models3D/snowman.usdz` |
| `gummy_jar` 软糖熊罐 | mixed, berry, ocean | 直身宽口、矮圆、收肩高罐。共用 SDF 小熊网格，罐外半透明，罐内不透明 | `Immersive/GummyJar.swift` |
| `street` 街头 | spray, chain, boombox | Swift 代码生成 | `Immersive/StreetThings.swift`，油漆流动 `Immersive/Paint.swift` |
| `groove` 复古 | skates, glasses, flares | 轮滑鞋按截面生成鞋面与鞋底，鞋眼沿鞋面定位 | `Immersive/GrooveThings.swift`、`Immersive/BalloonSkin.swift` |
| `balloon_dog` 气球狗 | balloon_flower, balloon_orange, balloon_fuzzy, balloon_holo | Swift 代码生成 | `Immersive/ObjectFactory.swift`（`balloon_*`）、材质 `Immersive/BalloonSkin.swift` |

共用的积木和材质：`Immersive/Craft.swift`（rod / ring / turned 车削 / disc / box；plastic / metal / rubber / glass）。`BalloonSkin.lathe / sweep / torus` 生成车削体、扫掠管、圆环网格。贴图都是代码画的，不依赖图片文件。

款式列表（名字、色块、用哪个模型文件）在 `Immersive/ObjectVariants.swift`。

---

## 2. 加载规则：模型文件怎么替换代码版本

`ObjectFactory.makeBody` 的逻辑：

1. 先找 `Models3D/<variant.model ?? shape>.usdz`。
2. 找到就用它，按 `ObjectFactory.heights[shape]` 等比缩放到目标高度，底面中心对齐原点。
3. 找不到才用 `ObjectFactory.procedural(shape:style:)` 的代码版本。

所以：

- **放一个 `<shape>.usdz` 会替换这个物体的所有款式**（例如放 `snow_globe.usdz`，5 个雪球款式全部被它顶掉）。
- **只替换某一个款式**：导出成新文件名（如 `snow_cocoa.usdz`），再在 `ObjectVariants.swift` 里给该款式加 `model: "snow_cocoa"`。其他款式继续用代码版本。
- `heights` 里没有的 shape 默认缩放到 0.25 m 高。
- 雪球 classic 款式比较特殊：球是代码建的，里面名为 `snowman` 的占位会被 `snowman.usdz` 替换（`makeBody` 和 `Views/VariantThumbnail.swift` 各有一处）。新建款式**不要**把任何节点命名为 `snowman`。

Xcode 工程用的是文件夹同步组，新 `.swift` / `.usdz` 文件放进目录就会被编进去，不用改工程文件。

---

## 3. 导入模型的规范

- **格式**：USDZ。单个物体建议 ≤ 50k 三角面、文件 ≤ 10 MB（`chess.usdz` 约 6.9 MB）。
- **坐标**：Y 轴朝上，单位米，正面朝 +Z（用户默认从 +Z 方向看）。原点不重要，加载时会重新对齐到底面中心，但高度比例要对。
- **材质**：PBR（baseColor / roughness / metallic / normal）。尽量不要半透明（见第 5 节）。
- **命名部件 = 动画**：`ObjectFactory.animateNamedParts` 按节点名自动加动作，导入模型时按这个约定命名：

| 节点名 | 播放时的动作 |
|---|---|
| `dial`、`spinner` | 绕自身轴旋转 |
| `wave` | 挥手式摆动 |
| `tail` | 快速摇尾 |
| `tulip_*`、`flower_*` | 花茎随风轻摆（一直在动） |
| `petal_*` | 花瓣，播放时一片片掉落（花瓶） |
| `plush`、`snowman` | 左右摇摆 + 轻跳 |
| `piece_*` | 棋子轮流跳起 |
| `spout` | 摩卡壶：从这个位置冒蒸汽 |

  需要新动作时在 `animateNamedParts` 加一条，或者直接挂 `PulseComponent`（样式：spin / show / hop / bloom / dance / sway / wilt，见 `Immersive/Components.swift`）。
- **染色款式**：摩卡壶这类“同一模型换颜色”的款式，用 `ObjectVariant(tint:parts:)` 指定要染色的节点名。

---

## 4. 两条 refine 路线

### A. 换成更好的外部模型（AI 生成 / 扫描 / 下载）

1. 生成或下载模型，转成 USDZ（Blender 4.x 可以直接导出 USD）。
2. 需要清理、改色、拆部件时，写进 `blender/prepare_downloads.py`（下载的模型）或 `blender/build_models.py`（自建的模型），保证可以重跑：

   ```bash
   /Applications/Blender.app/Contents/MacOS/Blender -b --python visionos/blender/build_models.py -- vase_blue
   /Applications/Blender.app/Contents/MacOS/Blender -b --python visionos/blender/prepare_downloads.py -- moka
   ```

   原始下载放 `blender/src/`，输出直接写进 `AmbientHome/AmbientHome/Models3D/`。
3. 按第 2 节决定是整体替换还是只替换一个款式。
4. **授权**：只用 CC0 / CC BY 等允许修改和再发布的模型。署名写进 `visionos/CREDITS.md`。模型上不能出现品牌名或 logo。

### B. 继续改代码版本

1. 每个物体一个 builder 函数（见第 1 节的文件）。尺寸单位是米，y 朝上，原点是底面中心。
2. 优先用 `Craft` / `BalloonSkin` 现成的车削、扫掠、圆环。新的通用网格（带罗纹的车削 `ribbedLathe`、沿路径的圆管 `addTube`）在 `WinterScenes.swift`。
3. 材质直接用 `PhysicallyBasedMaterial`。代码贴图用 `WinterScenes.texture(key, size, pixelFn)` 画，要平铺就加 `repeating()` 采样器，并设置 `textureCoordinateTransform`。
4. 新款式要同时改 3 处：
   - `ObjectVariants.swift` 加款式；
   - builder 里按 `style` 分支；
   - `backend/data/home_scene.json` 该物体的 `styles` 加同名 id（`label`；可选 `tags`，必须是曲库里存在的标签；`lean`，用 `**粗体**` 标出关键词）。

---

## 5. 已经踩过的坑（改之前先看）

- **半透明会闪**：多个会动、会重叠的半透明物体，RealityKit 每帧按物体排序，顺序一变就忽隐忽现。罐子里的软糖、雪球里的雪花都因此改成了不透明。玻璃外壳和罐外分开放置的软糖可用半透明。
- **玻璃挡住里面的东西**：半透明玻璃默认写入深度，里面后画的半透明物体（如导入的雪人）会被挡掉。玻璃材质要设 `writesDepth = false`（见 `SnowGlobe.addGlass`）。
- **白色 sheen 会洗掉颜色**：`sheen` 设成白色，整个毛线 / 绒面看起来发灰发白。sheen 用物体本色。
- **白色 emissive 同理**：会把红色洗成粉色。
- **旋转动画别用累加的 `FromToByAnimation`**：每次“再转 π”会撞上四元数 180° 的接缝，转到一定角度突然重置。要逐帧累加角度（见 `ThumbMotionSystem`、`PulseSystem`）。
- **动作要有缓入缓出**：开始 / 停止播放时直接跳到目标姿态会“一跳一跳”。用一个 0↔1 渐变的系数去乘动作幅度（`PulseComponent.mix`）；弹跳用 `sin²`，不要用 `|sin|`（落地处有硬折点）。
- **缩略图会放大模型，粒子不跟着缩放**：蒸汽在缩略图里会变成一大团雾，点光源会照亮旁边的缩略图。`VariantThumbnail` 已经去掉了这两种组件，新加的同类效果也会被自动去掉。
- **对 `visualBounds` 的误判**：在系统第一帧运行前，单位球占位会按 1 m 计算尺寸，缩略图就会缩得很小。创建时就给部件设好初始位置和缩放。
- **被约束在容器里的粒子**：`DriftComponent.bound` 会把雪花限制在球内。雪花从底部回到顶部时，要重新随机水平位置，否则会全部挤成一根柱子。
- **落地朝向**：花瓣落到桌面时，用自身缩放后的最薄轴朝上（`FallSystem`）。

---

## 6. 验证

**模拟器（每次改完都要看截图，不要只看编译结果）：**

```bash
cd visionos/AmbientHome
xcodebuild -project AmbientHome.xcodeproj -scheme AmbientHome \
  -destination 'generic/platform=visionOS Simulator' -derivedDataPath /tmp/dd build
xcrun simctl install booted /tmp/dd/Build/Products/Debug-xrsimulator/AmbientHome.app
xcrun simctl launch booted com.fayefang.ambienthome -homeYawDegrees 8 \
  -backendURL http://localhost:8000 -variants '{"living_room/snow_globe"="cocoa";}'
xcrun simctl io booted screenshot shot.png
```

- `-variants '{"<room>/<object>"="<款式 id>";}'` 直接指定启动时的款式。必须原样用单引号包起来。
- 模拟器视角偶尔会漂走，`xcrun simctl shutdown booted && xcrun simctl boot <UDID>` 可以重置。
- 动画要隔 0.5–1 s 连拍几张对比；雪花分布这类问题要等 30 s 以上再看。

**后端**（改了 `home_scene.json` 之后）：

```bash
cd backend && uv run pytest -q
```

测试会检查每个标签都在曲库里。改完要重启 8000 端口的后端，App 才会拿到新款式。

**真机**（Vision Pro 需要解锁、在线）：

```bash
xcodebuild -project AmbientHome.xcodeproj -scheme AmbientHome -destination 'generic/platform=visionOS' \
  -derivedDataPath /tmp/dd-signed -allowProvisioningUpdates build
xcrun devicectl device install app --device <设备 ID> /tmp/dd-signed/Build/Products/Debug-xros/AmbientHome.app
```

报错 4016 表示设备在休眠。缩放手势、近看材质、空间音频只能在真机上确认。

---

## 7. 给协作模型的约定

- 一次只改一个物体或一个款式，改完截图对比，再动下一个。
- 不要改物体的 `id`、`shape`、`material` 或款式 id：它们连着后端的音乐推荐和用户保存的摆放位置。
- 保持参考图的“3D icon”风格：圆润、饱和、亮面或绒面质感，单个物体约 15–30 cm 高（摩卡壶 0.24 m、花瓶 0.55 m 例外）。
- 新增的下载模型必须写进 `CREDITS.md`。
