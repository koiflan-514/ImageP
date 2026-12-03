# Changelog

本项目所有值得注意的变更都记录在此文件。

格式基于 [Keep a Changelog 1.1.0](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [Semantic Versioning 2.0.0](https://semver.org/lang/zh-CN/)。
本项目遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)。

## [Unreleased]

### Added

- 双语界面：英语（源语言）与简体中文（`zh_CN`），启动时跟随系统 locale。
  `main()` 在 GTK 初始化前调用 gettext/locale 初始化；全部用户可见文案经
  `_()` 提取到 `po/imagep.pot`，Meson i18n 模块把 `.mo` 安装到
  `<localedir>/<lang>/LC_MESSAGES`。新增 `po/zh_CN.po`（35 条翻译，零 fuzzy）。
- 新增 AVIF、HEIC、HEIF、JXL、SVG、SVGZ、QOI、EXR、DDS 格式关联
  （desktop `MimeType` 与 AppStream `mediatype`），运行时由
  gdk-pixbuf（Arch 上经 glycin 后端）提供，`src/` 源码零改动。
- 动画格式（GIF、动画 WebP、动画 AVIF）仅显示静态首帧；动图逐帧播放
  仍为非目标。
- 单遍流式解码：`ImageLoader` 改用 `Gdk.PixbufLoader` 逐块 `write` 后
  `close`，消除 `Gdk.Pixbuf.get_file_info()` 的探测解码与随后
  `from_file()` 的二次解码。
- owner GBytes 零拷贝纹理：`GLib.Bytes.new_with_owner` 直接引用 Pixbuf
  像素，省去 4K 图像约 23.7 MiB 的像素复制。
- glibc 分配器调优：启动时执行 `mallopt(M_MMAP_THRESHOLD, 4 MiB)`，
  连续浏览多张大图时堆保留与 RSS 平台期显著下降。
- 新增 `image painted` 计时标记（`Gdk.FrameClock.after_paint` 一次性
  回调），作为 L3 性能验收的正式口径。

### Changed

- 许可证由 MIT 变更为 GPL-3.0-or-later（GNU 通用公共许可证第 3 版或
  任何更新版本）。
- 性能实测（Release、`image painted` 口径）：4K JPEG 263 → 214.9 ms，
  4K PNG 336 → 255.4 ms，4K 16bit PNG 423 → 294.2 ms，21 张 4K 导航
  76 → 60.0 ms；21 张连览 `RssAnon` 稳定在约 43.0 MiB。

### Known Limitations

- 捏合手势与物理按键路径（`Ctrl+O`、方向键、`F11`、`Esc` 等）尚未在
  无按键注入工具的环境中自动验证，需在真实 Wayland 会话人工确认。
- `src/window.vala`（约 855 行）与 `src/image-view.vala`（606 行）超过
  NFR-07 建议的单文件 500 行；不影响功能，后续可按职责拆分。
- 连续浏览多张 4K 图片时，RSS 在约 3 张后进入平台期（分配器保留了解码
  缓冲），不随张数线性增长，但稳态高于 `4 × W × H` 的理论值。

## [0.1.0] - 2026-12-01

ImageP 首个公开版本。轻量、Wayland-only 的 GTK4 图片查看器。

### Added

- 基于 GTK4 + libadwaita 的单窗口图片查看器，App ID 为
  `io.github.imagep.ImageP`，可执行文件为 `imagep`。
- 命令行参数打开图片：`imagep [文件]`。
- 文件对话框打开图片（`Ctrl+O`），以及从文件管理器拖放打开。
- 同目录图片枚举：过滤非图片文件、大小写不敏感、自然排序
  （如 `img2.jpg` 排在 `img10.jpg` 之前）。
- 循环导航：`→` / `Page_Down` 下一张，`←` / `Page_Up` 上一张；
  到达末尾后回到第一张，反之亦然。
- 缩放范围 0.05–32.0：`+` / `=` 放大，`-` 缩小；滚轮以 1.2 为步进
  并锚定光标位置；双击在“适应窗口（FIT）”与 100% 之间切换；
  支持触摸板捏合手势。
- 平移：放大后可拖拽画布查看图片局部。
- `1` 切到 100%，`0` / `F` 切到适应窗口，`F11` 进入全屏，
  `Esc` 退出全屏。
- `F1` 显示快捷键帮助，`Ctrl+Q` 退出。
- 后台工作线程解码（`Gdk.Pixbuf`）；主线程用 `Gdk.MemoryTexture`
  包装像素为 `Gdk.Texture`（不再使用已弃用的 `Gdk.Texture.for_pixbuf`）。
  使用 `GCancellable` 取消过期请求；仅当前图片纹理驻留内存。
- 损坏文件、无法读取或不支持的格式以 Toast 提示，不崩溃。
- 严格的 Wayland-only 启动守卫：非 Wayland 会话在 stderr 报错并以
  退出码 1 退出。
- Meson 安装规则：可执行文件、desktop 文件、metainfo 与 SVG 图标安装到
  标准 XDG 路径；desktop 与 appstream 元数据通过校验。
- 可选性能计时标记：设置 `G_MESSAGES_DEBUG` 时向 stderr 输出
  `startup: first frame` 与 `image ready`，供 `docs/TESTING.md` 的 L3
  脚本测量。
- 单元测试：`ImageList`（排序、过滤、导航边界）与 `ImageLoader`
  （错误映射、取消、正常解码），共 20 个用例。
- MIT 许可证。

### Changed

- 构建选项文件使用 `meson_options.txt`，保持对 meson 1.0 的兼容。
- 文档中的纹理创建说明统一为 `Gdk.MemoryTexture`；`Gdk.Texture.for_pixbuf`
  自 GTK 4.20 起已弃用。

### Fixed

- 快捷键统一绑定到 `win.*` / `app.*` action（`Gtk.NamedAction` +
  `Gtk.ShortcutController`），不再依赖物理键码；空状态下导航与缩放为空操作。
- 打开失败时保留上一次成功的列表、纹理与状态条；导航失败时按 SPEC
  AC-04.8 保留旧纹理与像素元数据，仅文件名与 `i/N` 前进。
- 取消请求的两种错误形式（`LoaderError.CANCELLED` 与
  `GLib.IOError.CANCELLED`）均静默处理，不产生 Toast。

[Unreleased]: https://github.com/imagep/ImageP/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/imagep/ImageP/releases/tag/v0.1.0
