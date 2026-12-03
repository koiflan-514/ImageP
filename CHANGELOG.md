# Changelog

本项目所有值得注意的变更都记录在此文件。

格式基于 [Keep a Changelog 1.1.0](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [Semantic Versioning 2.0.0](https://semver.org/lang/zh-CN/)。
本项目遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)。

## [0.2.0] - 2026-12-03

动图播放、双语界面与性能优化。

### Added

- 动图播放（可选 glycin 后端）：`Gly.Loader` / `Gly.Image` / `Gly.Frame`
  逐帧解码，`GlyGtk4.frame_get_texture` 零拷贝取得 `Gdk.Texture`；
  **不使用**已弃用的 `GdkPixbufAnimation`。
  - 支持 GIF、动画 WebP、动画 AVIF、APNG；JXL 也交由 glycin 探测。
  - 首帧 `delay_us == 0` 判为静态，不创建动画、不请求第二帧；
    `delay_us > 0` 自动播放，每帧按 `delay_us` 计时并下限钳制 20 ms。
  - glycin 不暴露文件 loop 次数，`next_frame()` 末帧后自动回首帧，
    因此动图一律无限循环。
  - 显示当前帧时至多预取下一帧，避免定时与解码叠加造成漂移。
  - **按住 `Ctrl` 冻结当前帧，松开从当前帧恢复**；由
    `Gtk.EventControllerKey` 实现，不消费按键，`Ctrl+O` / `Ctrl+Q`
    等组合键不受影响。
  - 未启用 glycin 或 `-Dglycin=disabled` 时降级为静态首帧，不崩溃。
- 新增 Meson feature 选项 `glycin`（`auto` 默认 / `enabled` / `disabled`）；
  `glycin-2` 与 `glycin-gtk4-2` 两个 pkg-config 模块同时存在才启用动画。
- 目录过滤在启用 glycin 时并入 `image/apng` 与 `.apng` 等 glycin 动画
  扩展名，修复 `.apng` 在目录浏览中被过滤的问题（新增门控单元用例）。
- 双语界面：英语（源语言）与简体中文（`zh_CN`），启动时跟随系统 locale。
  `main()` 在 GTK 初始化前调用 gettext/locale 初始化；全部用户可见文案经
  `_()` 提取到 `po/imagep.pot`，Meson i18n 模块把 `.mo` 安装到
  `<localedir>/<lang>/LC_MESSAGES`。新增 `po/zh_CN.po`（零 fuzzy）。
- 新增 AVIF、HEIC、HEIF、JXL、SVG、SVGZ、QOI、EXR、DDS 格式关联
  （desktop `MimeType` 与 AppStream `mediatype`），并声明 `image/apng`；
  运行时由 gdk-pixbuf / glycin 提供。
- 单元测试增至 24 个（glycin 构建：13 个 `ImageList` + 11 个 `ImageLoader`）；
  无 glycin 构建为 20 个（12 + 8）。

### Fixed

- 修复 GTK 4.24 下快捷键路径的崩溃：改用
  `Gtk.Application.set_accels_for_action` 统一注册加速键，避免手工
  `Gtk.ShortcutController` 留下已 unroot、widget 为 NULL 的条目。
- 修复启用 glycin 时 `.apng` 因只枚举 `Gdk.Pixbuf.get_formats()` 而被
  目录浏览过滤的问题。

### Changed

- 单遍流式解码：`ImageLoader` 改用 `Gdk.PixbufLoader` 逐块 `write` 后
  `close`，消除 `Gdk.Pixbuf.get_file_info()` 的探测解码与随后
  `from_file()` 的二次解码。
- owner GBytes 零拷贝纹理：`GLib.Bytes.new_with_owner` 直接引用 Pixbuf
  像素，省去 4K 图像约 23.7 MiB 的像素复制。
- glibc 分配器调优：启动时执行 `mallopt(M_MMAP_THRESHOLD, 4 MiB)`，
  连续浏览多张大图时堆保留与 RSS 平台期显著下降。
- 新增 `image painted` 计时标记（`Gdk.FrameClock.after_paint` 一次性
  回调），作为 L3 性能验收的正式口径。
- 静态图片继续走 `Gdk.PixbufLoader` 路径，行为与性能目标不变。
- 许可证由 MIT 变更为 GPL-3.0-or-later（GNU 通用公共许可证第 3 版或
  任何更新版本）。
- 版本提升到 `0.2.0`；About 窗口版本改由 Meson `project(version:)`
  经 `config.vala` 注入，不再硬编码。
- 性能实测（Release、`image painted` 口径）：4K JPEG 263 → 214.9 ms，
  4K PNG 336 → 255.4 ms，4K 16bit PNG 423 → 294.2 ms，21 张 4K 导航
  76 → 60.0 ms；21 张连览 `RssAnon` 稳定在约 43.0 MiB。

### Known Limitations

- 捏合手势与部分合成器上的物理按键路径仍需在真实 Wayland 会话人工
  确认；niri 上 `Ctrl` 暂停/恢复与 `Ctrl+Q` 已用 `wtype` 冒烟验证。
- `src/window.vala` 与 `src/image-view.vala` 超过 NFR-07 建议的单文件
  500 行；不影响功能，后续可按职责拆分。
- 连续浏览多张 4K 图片时，RSS 在约 3 张后进入平台期（分配器保留了解码
  缓冲），不随张数线性增长，但稳态高于 `4 × W × H` 的理论值。
- glycin 不提供文件 loop count 或随机 seek：动图一律无限循环；4K 动图
  单帧解码约 40–120 ms，播放高帧率 4K 动画可能达不到声明帧率。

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

[0.2.0]: https://github.com/imagep/ImageP/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/imagep/ImageP/releases/tag/v0.1.0
