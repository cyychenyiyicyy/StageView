# StageView v0.1.0

**更好的跨平台视频展台软件** — 首个正式版本发布！

### 核心特性

- **纯正 Material Design 3（MD3）大屏触控界面**：暗色高对比画布（`#111318`），左上角固定 `StageView` 品牌标识，底部三段式悬浮胶囊栏（左：`退出 / 最小化` · 中：`选择 / 画笔 / 橡皮 / 拍照 / 设置` · 右：`展开 / 收起`）。
- **丝滑批注与希沃式防误触清屏**：
  - 钢笔 / 荧光笔切换、6 色预设、4 档粗细、快捷撤销/重做。
  - 橡皮支持单笔滑动擦除与 **「向右滑动清空全部笔迹」** 滑块浮层。
  - 三层离屏烘焙引擎（`O(1)` 纹理贴图 + 周期检查点撤销栈），画满数千笔依旧稳定 60/120fps。
- **多图极速切图不爆内存**：
  - 点击右侧已拍摄照片直接替换主画布画面，当前选中照片卡片显示 **「正在查看 · 再次点击返回实时画面」** 遮罩提示，再次点击 0ms 瞬回实时画面。
  - 全局显存 LRU 预算池硬封顶（最多常驻 4 张显示分辨率解码图与烘焙层），每张照片独立保存视角与矢量笔迹。
- **原生 Windows & Linux UVC 采集**：
  - **Windows**：Media Foundation 硬件管线自动解码 MJPEG / NV12 / YUY2，提供一键安装包（Inno Setup）与绿色便携 ZIP。
  - **Linux**：V4L2 `mmap` + MJPEG / YUYV 原生插件，基于 Debian Buster (`glibc <= 2.28`) 构建，已通过 Debian Buster / Bookworm / Ubuntu 24.04 三环境冒烟测试，提供 `.deb` 与便携 `.tar.gz`。

### 下载说明

| 平台 | 文件 | 说明 |
|---|---|---|
| **Windows x64** | `StageView-0.1.0-Setup-x64.exe` | 推荐，当前用户一键安装（无需管理员权限，内置 VC++ 运行库） |
| **Windows x64** | `StageView-0.1.0-win-x64-portable.zip` | 解压即用绿色便携版 |
| **Linux x64 (Debian/Ubuntu/UOS/麒麟)** | `stageview_0.1.0_amd64.deb` | 通用 `glibc >= 2.28` `.deb` 安装包，含兼容模式启动脚本 |
| **Linux x64 (通用)** | `StageView-0.1.0-linux-x64.tar.gz` | 适用于 Fedora / Arch / openSUSE 等发行版的便携包 |

所有构建产物均附带对应 `.sha256` 校验文件。
