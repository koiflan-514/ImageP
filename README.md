# ImageP

**面向 Wayland 的轻量级图片查看器** — GTK4 + libadwaita + Vala 编写，只做「打开、查看、翻页、缩放」四件事。

ImageP 是一个刻意保持窄范围的原生图片查看器：单窗口、单张图片、单张全分辨率纹理，不做编辑、不做缩略图墙、不做幻灯片。启动即看，关闭即走。

- 版本：`0.2.0`（SemVer）
- App ID：`io.github.imagep.ImageP`
- 可执行文件：`imagep`
- 平台：仅 Linux / Wayland
- 许可证：GPL-3.0-or-later

## 特性

- **三种打开方式**：命令行参数、文件对话框（`Ctrl+O`）、拖放（`Gdk.FileList`）。
- **同目录浏览**：自动枚举当前文件所在目录，按扩展名 / MIME 过滤受支持图片，自然排序（数字感知、不区分大小写），上一张 / 下一张循环。
- **缩放**：滚轮（光标为锚点，步进 1.2 倍）、捏合手势、工具栏按钮与快捷键；范围 `0.05`–`32.0`。
- **平移**：鼠标拖动；`FIT` 模式下窗口尺寸变化自动重算。
- **适应窗口 / 原始大小**：`0` 或 `F` 适应，`1` 回到 100%，双击在两者间切换。图片小于窗口时，`FIT` 默认不放大超过 100%。
- **全屏查看**：`F11` 进入，`Esc` 退出。
- **动图播放**：构建启用 glycin 时，GIF、动画 WebP、动画 AVIF、APNG 等格式自动逐帧播放并无限循环；**按住 `Ctrl` 冻结当前帧，松开恢复**。未启用 glycin 的构建降级为静态首帧，不崩溃。
- **状态信息**：文件名、序号 `i/N`、像素尺寸、文件大小、格式。
- **异步解码**：解码在工作线程完成，切换图片时取消上一次加载，静态图与动图播放均不阻塞 UI。
- **双语界面**：英语（源语言）与简体中文（`zh_CN`），跟随系统 locale；界面文案经 gettext 本地化。
- **错误不崩溃**：加载失败以 `Adw.Toast` 呈现，应用保持可用。
- **Wayland 强校验**：启动时强制 `GDK_BACKEND=wayland`；`WAYLAND_DISPLAY` 缺失时提前报错，并校验 `Gdk.Display` 为 `Gdk.Wayland.Display`（C：`GdkWaylandDisplay`），不满足则向 `stderr` 输出明确错误并以退出码 `1` 结束。

## 语言 / Languages

界面提供**英语**（源语言）与**简体中文**（`zh_CN`），启动时自动跟随系统 locale：

```bash
# 系统 locale 为中文时显示简体中文
LANG=zh_CN.UTF-8 imagep

# 英文界面
LANG=en_US.UTF-8 imagep
```

翻译由 gettext 驱动，`.mo` 安装在 `<localedir>/<lang>/LC_MESSAGES/imagep.mo`。若当前
locale 没有对应翻译，界面回退到英语，不影响启动。系统需已生成对应 locale
（Arch 系可用 `sudo locale-gen`，并确认 `locale -a` 中存在 `zh_CN.UTF-8`）。

## 支持格式

- **静态图片（随系统加载器）**：PNG、JPEG、GIF、BMP、WebP、TIFF、ICO、AVIF、HEIC、HEIF、JPEG XL（JXL）、SVG/SVGZ、QOI、OpenEXR（EXR）、DDS。
- **动画（启用 glycin 构建）**：GIF、动画 WebP、动画 AVIF、APNG 自动逐帧播放并无限循环；JPEG XL 也交由 glycin 探测（静态 JXL 按首帧显示）。播放中按住 `Ctrl` 暂停、松开恢复。
- **降级行为**：`-Dglycin=disabled` 或无 glycin 依赖的构建中，动图显示静态首帧，其余功能不变。
- **当前不支持**：RAW（CR2/NEF/DNG 等）、JPEG 2000（JP2）、HDR，原因见 [docs/SPEC.md](docs/SPEC.md) 第 2.1 节。

静态格式集合由 `Gdk.Pixbuf.get_formats()` 在运行时枚举，**格式支持取决于系统 gdk-pixbuf 加载器**；启用 glycin 的构建另叠加 glycin 的动画/APNG 能力。Arch / CachyOS 上 `gdk-pixbuf2` 2.44+ 经内置 glycin 后端提供上述现代格式，通常无需额外安装 `webp-pixbuf-loader` 等插件；其他发行版以实际打包的加载器为准。

## 非目标（Non-goals）

以下内容**不在** ImageP 的范围内，v0.2 明确不实现：

- 图像编辑：裁剪、旋转、翻转、调色、滤镜、批处理
- 缩略图墙 / 网格视图 / 文件管理器式浏览
- 幻灯片播放、过渡动画
- EXIF / 元数据面板
- 按文件 loop 次数播放、逐帧步进、单帧导出、播放速度控制（glycin 不暴露 loop count，动图一律无限循环）
- RAW、JPEG 2000（JP2）、HDR 解码（原因见“支持格式”）
- 目录内容实时监控（文件增删需重新打开或切换）
- X11 / Broadway / 其他后端
- 打印、设为壁纸、分享、上传
- 图像比较、色彩管理（ICC）、多窗口

## 截图

> 截图占位：`docs/screenshots/main-window.png`（待后续版本补充）。

```text
┌──────────────────────────────────────────────────────────┐
│  ←  →   [打开]         photo.jpg                  ⋮      │  Adw.HeaderBar
├──────────────────────────────────────────────────────────┤
│                                                          │
│                     （图像画布区域）                      │  ImageP.ImageView
│                                                          │
├──────────────────────────────────────────────────────────┤
│ photo.jpg · 3/128 · 3840×2160 · 2.4 MB · JPEG            │  状态条
└──────────────────────────────────────────────────────────┘
```

## 依赖

| 组件 | 版本要求 | 实测版本（CachyOS） |
| --- | --- | --- |
| glib-2.0 / gio-2.0 / gobject-2.0 | >= 2.76 | 2.90.2 |
| gtk4 | >= 4.12 | 4.24.2 |
| libadwaita-1 | >= 1.4 | 1.10.0 |
| gdk-pixbuf | 随 GTK 提供 | 2.44.8（Arch 上经 glycin 后端） |
| glycin-2 + glycin-gtk4-2（可选） | >= 2.0 | 2.2.6 |
| valac | >= 0.56 | 0.56.19 |
| meson | >= 1.0 | 1.12.1 |
| ninja | 任意可用版本 | 1.13.2 |
| gettext（构建期） | `xgettext` / `msgfmt` | 1.0 |

运行时还需要一个可用的 Wayland 合成器（实测：niri）。`GDK_BACKEND=wayland` 由程序自行设置，无需在外部环境中预设。

`glycin-2` 与 `glycin-gtk4-2` 是**可选**依赖，两者同时存在才启用动图播放；任一缺失时 `-Dglycin=auto`（默认）自动降级为静态首帧，`-Dglycin=disabled` 完全不探测。静态图片始终走 `Gdk.PixbufLoader`，不依赖 glycin。

Wayland 显示类型检查使用 valac 自带的 `gtk4-wayland.vapi` 与 `wayland-client.vapi`（通过 `--pkg` 传入，见 `docs/ARCHITECTURE.md` 第 9 节），不新增运行时依赖。

## 构建与运行

```sh
# 一步完成配置、编译并运行
meson setup build && ninja -C build && ./build/src/imagep

# 分步执行
meson setup build
ninja -C build
./build/src/imagep /path/to/photo.jpg

# 单元测试（无头可跑）
meson test -C build

# 安装到系统前缀
ninja -C build install
```

安装后可通过桌面环境的应用菜单启动（desktop 文件注册了常见图片 MIME 类型），或直接执行 `imagep <file>`。

## 快捷键

| 快捷键 | 动作 |
| --- | --- |
| `Ctrl+O` | 打开文件 |
| `→` / `Page_Down` | 下一张 |
| `←` / `Page_Up` | 上一张 |
| `+` / `=` | 放大 |
| `-` | 缩小 |
| `1` | 原始大小（100%） |
| `0` / `F` | 适应窗口 |
| `F11` | 全屏 |
| `Esc` | 退出全屏 |
| `F1` | 快捷键帮助 |
| `Ctrl+Q` | 退出 |
| 按住 `Ctrl` | 暂停动图；松开恢复（不消费按键，不影响 `Ctrl+O` / `Ctrl+Q`） |

滚轮缩放以光标位置为锚点；双击在「适应窗口」与 100% 之间切换。

## 目录结构

```text
ImageP/
├── meson.build
├── meson_options.txt
├── README.md
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── .editorconfig
├── .gitignore
├── data/
│   ├── meson.build
│   ├── io.github.imagep.ImageP.desktop.in
│   ├── io.github.imagep.ImageP.metainfo.xml.in
│   └── icons/hicolor/scalable/apps/io.github.imagep.ImageP.svg
├── src/
│   ├── meson.build
│   ├── main.vala
│   ├── config.vala.in
│   ├── i18n.vala
│   ├── application.vala
│   ├── window.vala
│   ├── image-view.vala
│   ├── image-loader.vala
│   ├── animation.vala
│   └── image-list.vala
├── po/
│   ├── meson.build
│   ├── POTFILES.in
│   ├── LINGUAS
│   ├── imagep.pot
│   └── zh_CN.po
├── tests/
│   ├── meson.build
│   ├── test-image-list.vala
│   └── test-image-loader.vala
└── docs/
    ├── SPEC.md
    ├── ARCHITECTURE.md
    ├── CODING_STYLE.md
    ├── DEVELOPMENT.md
    ├── TESTING.md
    └── RESEARCH.md
```

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [docs/SPEC.md](docs/SPEC.md) | 功能需求（FR）与非功能需求（NFR）、验收标准、范围外清单、术语表 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 模块划分、公开 API 契约、数据流与时序、线程与错误处理、Wayland 守卫 |
| [docs/RESEARCH.md](docs/RESEARCH.md) | 同类项目与技术文档调研、选型结论 |
| [docs/CODING_STYLE.md](docs/CODING_STYLE.md) | Vala 编码规范（由独立文档维护） |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | 开发环境与工作流（由独立文档维护） |
| [docs/TESTING.md](docs/TESTING.md) | 测试策略与人工检查清单（由独立文档维护） |

## 许可证

本项目以 GNU 通用公共许可证第 3 版（或任何更新版本）发布，SPDX 标识为
`GPL-3.0-or-later`，详见 [LICENSE](LICENSE)。
