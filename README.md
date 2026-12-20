<div align="center">

<img src="assets/icons/icon256.png" alt="StageView Logo" width="112" height="112" />

# StageView

**更好的跨平台视频展台软件**

采用 **Flutter 3.50+ · Material Design 3 · 原生 UVC 采集** 打造的轻量化教室实物展台  
支持 **Windows** 与 **全部主流 Linux 发行版** · 极速切图 · 海量笔迹零卡顿

<p>
  <a href="https://github.com/cyychenyiyicyy/StageView/releases/latest">
    <img src="https://img.shields.io/github/v/release/cyychenyiyicyy/StageView?style=flat-square&color=1A64E8&label=Release" alt="Latest Release" />
  </a>
  <a href="https://github.com/cyychenyiyicyy/StageView/actions/workflows/test-build.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/cyychenyiyicyy/StageView/test-build.yml?branch=main&style=flat-square&label=Desktop%20CI" alt="Desktop CI" />
  </a>
  <img src="https://img.shields.io/badge/Platform-Windows%20%7C%20Linux-1A64E8?style=flat-square" alt="Platforms" />
  <img src="https://img.shields.io/badge/Design-Material%20Design%203-0B84F3?style=flat-square" alt="Material Design 3" />
  <img src="https://img.shields.io/badge/Flutter-3.50%2B-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50+" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-2E7D32?style=flat-square" alt="MIT License" />
  </a>
</p>

</div>

---

## 为什么做 StageView？

传统教室视频展台软件往往存在**安装包臃肿、内存持续上涨、拍几十张照片来回切换与大量批注后严重卡顿、Linux 生态缺失**等痛点。**StageView** 从第一行代码起就为教室大屏和老旧一体机重新设计：

- **纯正 Material Design 3（MD3）大屏触控界面**：暗色沉浸画布（`#111318`）高对比衬托白色试卷与教具，底部三段式悬浮胶囊栏，54dp+ 大触控热区，讲台边盲点不误触。
- **海量笔迹恒定 60/120fps（O(1) 离屏烘焙引擎）**：
  - **三层分离渲染**：Layer 0（原生相机 GPU 纹理 / LRU 照片）+ Layer 1（历史笔迹离屏 `ui.Image` 增量烘焙层，每帧仅 1 次贴图）+ Layer 2（活跃笔迹独立 `RepaintBoundary`）。
  - 紧凑 `Float32List` 矢量笔迹存储 + 点位抽稀 + 二次贝塞尔平滑 + 周期检查点撤销栈，单张画数千笔依然丝滑。
- **多图来回瞬切不爆内存（严格显存 LRU 预算池）**：
  - 拍照仅抓取干净原帧并异步落盘 + 生成轻量缩略图，笔迹独立绑定给每张照片，互不干扰。
  - 全局显存池硬性封顶（默认最多常驻 4 张显示分辨率解码图与烘焙层），切出视野自动显式 `.dispose()` 释放纹理；回看照片时原生摄像头自动暂停纹理上传释放 CPU/GPU，返回实时画面 **0ms 瞬回**。
- **原生 Win + Linux UVC 采集插件（零重型外部依赖）**：
  - **Windows**：Media Foundation (`IMFSourceReader`) 硬件管线自动处理 MJPEG / NV12 / YUY2，双缓冲直送 Flutter `PixelBufferTexture`。
  - **Linux**：V4L2 `mmap` 环形缓冲（优先 MJPEG 高清高帧率，兼容 YUYV）直供 `FlPixelBufferTexture`，基于 Debian Buster (`glibc 2.28`) 基线构建，通吃 Ubuntu / Debian / UOS / 麒麟等主流发行版。

---

## 界面交互设计

底部采用简洁克制的**三段式 MD3 悬浮胶囊栏**，覆盖课堂 100% 高频动作：

| 分区 | 按钮顺序 | 核心交互 |
|---|---|---|
| **左侧胶囊** | `退出` · `最小化` | 安全释放摄像头并退出；最小化后台暂停相机纹理上传省电 |
| **中间主胶囊** | `选择` · `画笔` · `橡皮` · `拍照` · `设置` | • **选择**：自由拖动平移、双指/滚轮居中缩放（0.6×–6×）、双击复位<br>• **画笔**：钢笔/荧光笔切换、6 色预设、4 档粗细、快捷撤销/重做<br>• **橡皮**：滑动擦除单条笔迹 + 参考希沃白板的 **「向右滑动清空全部笔迹」** 防误触滑块<br>• **拍照**：快门微闪捕获干净原帧，存入右侧已拍摄照片列表<br>• **设置**：小悬浮窗集中调节 **±90° 旋转、摄像头切换、分辨率、水平镜像与 GPU 画质增强** |
| **右侧胶囊** | `展开` / `收起` | 点击变为「收起」并平滑展开右侧**已拍摄照片列表**（带拍摄数量角标） |

### 照片回看与返回实时画面

1. 在右侧单列 16:9 照片列表中点击**任意已拍摄照片**，直接替换当前主画布画面（每张照片保留独立的缩放、旋转与矢量笔迹层）。
2. 当前正在查看的照片缩略图会自动叠加 **MD3 高亮边框 + 半透明遮罩提示（「正在查看 · 再次点击返回实时画面」）**。
3. **再次点击该照片缩略图**（或点击顶部状态胶囊 / 按 `Esc`），立刻 0ms 返回实时摄像头画面。

---

## 快捷键一览

| 快捷键 | 功能 |
|---|---|
| `Ctrl + Z` / `Ctrl + Y` | 撤销 / 重做当前画面笔迹 |
| `R` | 当前画面顺时针旋转 90° |
| `0` | 复位缩放、平移与旋转 |
| `Esc` | 关闭当前悬浮窗 / 从照片回看返回实时画面 |

---

## 下载与安装

前往 [**GitHub Releases**](https://github.com/cyychenyiyicyy/StageView/releases/latest) 获取最新打包产物：

- **Windows x64**：下载 `StageView-*-Setup-x64.exe` 一键安装（无需管理员权限），或下载 `-win-x64-portable.zip` 解压即用。
- **Linux x64（Debian / Ubuntu / UOS / 麒麟等）**：下载 `stageview_*_amd64.deb` 执行 `sudo apt install ./stageview_*_amd64.deb`，或下载 `-linux-x64.tar.gz` 便携运行。

每次推送至 `main`、发起 PR 或打 `v*` 标签，GitHub Actions ([test-build.yml](.github/workflows/test-build.yml)) 都会自动执行：
1. **静态分析 + 单元/压测/UI 契约测试**（含 60 张照片 × 150 笔迹切换 LRU 显存封顶压测）+ 真实中文字体 MD3 截图产物。
2. **Linux 通用包与三容器冒烟**：Debian Buster (`glibc <= 2.28`) 构建 `.deb` 与便携 `.tar.gz`，并在 `debian:buster`、`debian:bookworm-slim`、`ubuntu:24.04` 容器中通过无推荐依赖安装与 Xvfb 真实启动冒烟测试。
3. **Windows x64 安装包与生命周期测试**：编译 Release 并打包 Inno Setup 单文件安装程序与便携 ZIP，自动执行静默安装、覆盖安装与卸载完整验证。

---

## 本地开发构建

需要 **Flutter 3.50+** 与对应平台 C++ 工具链：

```bash
# 获取依赖并运行分析与测试
flutter pub get
flutter analyze
flutter test

# Windows 桌面端运行
flutter config --enable-windows-desktop
flutter run -d windows

# Linux 桌面端运行（需安装 libgtk-3-dev 等基础构建包）
flutter config --enable-linux-desktop
flutter run -d linux
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
