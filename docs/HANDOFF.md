# 交接文档 · Ambient Home（换电脑继续）

最后更新：2026-12-16 · 分支 `visionos-ambient-home`（尚未合并到 `main`）

## 1. 在新电脑上恢复

```bash
git clone https://github.com/FayeFang-creator/resonat-demo.git
cd resonat-demo
git switch visionos-ambient-home
```

需要的工具：Xcode 26（visionOS 26 SDK）、[uv](https://docs.astral.sh/uv/)（后端用 Python 3.13）。

### 不在 git 里、要手动带过去的东西

| 东西 | 放在哪 | 怎么办 |
|---|---|---|
| `.env`（OpenAI key、`JAMENDO_CLIENT_ID`） | 仓库根目录 | 从旧电脑拷过去，或照 `.env.sample` 重新填。**不要提交** |
| `LocalServer.txt` | `visionos/AmbientHome/AmbientHome/` | 新建，一行写新 Mac 的地址，如 `http://新mac名.local:8000`（系统设置 → 通用 → 共享 里能看到 `.local` 名字） |
| 23 张封面图 `cover_01.jpg … cover_23.jpg` | `visionos/AmbientHome/AmbientHome/Covers/` | 从旧电脑拷过去（原图在上一级 `Hackathon/pic/`）。没有也能跑，只是不显示封面。来源/版权未确认，所以没进公开仓库 |
| Sketchfab 原始下载、Blender 工作文件 | `visionos/blender/src/`、`visionos/blender/out/` | 只有要重做模型时才需要；从旧电脑拷，或按 `visionos/CREDITS.md` 重新下载 |

### 跑起来

```bash
cd backend && uv sync && uv run uvicorn app:app --port 8000
```

- 模拟器：打开 `visionos/AmbientHome/AmbientHome.xcodeproj`，scheme **AmbientHome**，选 Apple Vision Pro 模拟器运行。
- 真机：后端改用 `--host 0.0.0.0`（只在信任的网络上），写好 `LocalServer.txt`，Xcode 里在 Signing 选自己的团队，Vision Pro 需要在新 Mac 上重新配对（Xcode → Devices and Simulators）。免费个人团队签的包 7 天过期。
- 模拟器启动时可以用启动参数指定后端：`-backendURL http://localhost:8000`。
- 后端测试：`cd backend && uv run pytest -q`（目前 25 个全过）。

## 2. 现在的状态

都已在 VP 上验证过、并在本分支：

- **首页**：邮票做成无限循环的手势滑动 carousel（不再用眼动/hover），3D 模型渲染好之前显示等待界面。
- **物体副本**：同一个物体可以在房间里摆多份，但**同一个 style 只能一份**；每份有自己的 style、位置、大小和空间锚点。key 格式 `room/object`（第一份）和 `room/object~N`（其余）。
- **音频**：同一首歌在家和空间之间切换不打断（同曲同输出 = 不动；换输出 = 从当前进度接着放，旧的淡出）。
- **详情页**：捏住物体直接拖进房间。
- **后端** `/ambient/*`：物体 → 标签 → 曲目的解释链；候选池 `config.AMBIENT_POOL = 160`（必须大于 App 记的 80 首"最近听过"，否则必然重复）。
- **开源清理**：去掉硬编码的主机名/IP、LICENSE 加了版权行、英文 `visionos/README.md`、`CREDITS.md`。

## 3. 待办（按优先级）

1. **扩大曲库**（脚本已改好、未真正运行）：到 https://devportal.jamendo.com 申请 Client ID 填进 `.env`，然后
   `cd backend && uv run python build_catalog.py`（约 3–5 分钟，目标 3 万首，老的 2401 首全保留）。
   跑完把 `README.md` 里写的 "2,401 tracks"（3 处）改成实际数量，提交 `backend/data/demo_catalog.json`。
2. **合并分支**：在 GitHub 上从 `visionos-ambient-home` 开 PR 合到 `main`。
3. **`backend/profile/tag_base_rates.json`**：这是 Cyanite 标签在 844 首上的聚合频率，已在公开的 `main` 上。黑客松协议第 2 条禁止公开 Cyanite 输出"及其衍生物"。建议：改用本地 Jamendo 曲库计算 IDF、删掉该文件、清理 git 历史。**还没决定**。
4. **封面图来源**：确认 23 张图的出处和许可（看起来像公有领域木刻扫描），确认后再提交；有几张裸体木刻，上 App Store 会影响年龄分级。
5. **3D 模型优化**：另一个 agent（GPT）在改 `GummyJar.swift`、`BalloonSkin.swift`、`GrooveThings.swift`、`OddPair.swift`、`ObjectVariants.swift`、`Models3D/chess.usdz` 以及 `SpatialPlayer.swift` 里的 dance-beat、`Components.swift` 里的 `PulseComponent.beat`。本分支是推送时的快照，它后续的改动要再提交。
6. **字段改名**：代码里的 `cyanite_id`（后端、前端、Swift 都有）改成中性名字，等上面第 5 条结束再做，避免冲突。
7. 可选：删除单个副本的手势。

## 4. 已知坑

- 首页 carousel 中间那张邮票的 3D 缩放**不能正好等于 1**，否则 visionOS 会把它的纸面藏掉；代码里夹到 `0.999`。
- 模拟器里拖动会误触发邮票按钮：用 `scrolled` 标记屏蔽滚动结束时的那次点击。
- 第一次拖物体进房间时，房间实体可能还没建好：`copyToCarry` 最多等 5 秒。
- 读模拟器里 App 的设置要用 `plutil -p "$(xcrun simctl get_app_container <UDID> com.fayefang.ambienthome data)/Library/Preferences/com.fayefang.ambienthome.plist"`，`simctl spawn defaults` 读不到 App 容器。
- 空间音频的流畅度在模拟器里听不出来，要在 VP 上试。
- 录屏：VP 控制中心 → 录制我的视图；高画质用 Reality Composer Pro → File → Developer Capture。

## 5. 上 App Store 前还差什么（结论备忘）

- **音乐版权**：曲库约 82% 是 NC（禁止商用）许可。可选：只用 BY/BY-SA 的歌、改用 Apple Music（MusicKit）、或买 Jamendo 商用授权。商业化还需要 Cyanite 事先书面同意（协议第 1 条）。
- **后端**：要部署到云上走 HTTPS（仓库已有 Dockerfile），去掉 `Info.plist` 的 `NSAllowsArbitraryLoads`，隐藏设置里的 Server 输入框。
- **隐私**：用户文字会发给 OpenAI → 需要隐私政策、App 隐私标签、`PrivacyInfo.xcprivacy`。
- **Spotify**：新应用拿不到推荐/音频特征接口，开发模式最多 5 个用户，VP 上没有 Spotify App，音频也不能挂到物体上发声。最多做"导入口味"。

## 6. 主要文件

| 文件 | 内容 |
|---|---|
| `visionos/AmbientHome/AmbientHome/Views/ControlPanel.swift` | 首页 carousel、等待界面、物体详情页、拖进房间 |
| `.../Model/AppModel.swift` | 状态中心：副本/style/摆放、触发推荐、音频去向 |
| `.../Immersive/HomeImmersiveView.swift` | 沉浸空间：建房间实体、手势、脉冲、Now Playing 卡跟随 |
| `.../Audio/SpatialPlayer.swift` | 空间播放与无缝切换 |
| `.../Immersive/HomeAnchors.swift` | 世界锚点持久化 |
| `backend/ambient.py`、`backend/app.py` | `/ambient/*` 接口与解释链 |
| `backend/data/home_scene.json` | 房间、物体、材质 → 音乐家族、标签 |
| `backend/build_catalog.py` | 从 Jamendo 抓曲库 |
| `visionos/WORKFLOW.md`、`MODELS.md`、`CREDITS.md` | 设计规则、模型与 style、署名 |
