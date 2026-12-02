# Changelog

本项目所有值得注意的变更都记录在此文件。

格式基于 [Keep a Changelog 1.1.0](https://keepachangelog.com/zh-CN/1.1.0/)，
版本号遵循 [Semantic Versioning 2.0.0](https://semver.org/lang/zh-CN/)。
本项目遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)。

## [Unreleased]

### Added

- 暂无。

### Changed

- 暂无。

### Fixed

- 暂无。

## [0.1.0] - 待发布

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
- 后台工作线程解码（`Gdk.Pixbuf` → 主线程 `Gdk.Texture`），
  使用 `GCancellable` 取消过期请求；仅当前图片纹理驻留内存。
- 损坏文件、无法读取或不支持的格式以 Toast 提示，不崩溃。
- 严格的 Wayland-only 启动守卫：非 Wayland 会话在 stderr 报错并以
  退出码 1 退出。
- 单元测试：`ImageList`（排序、过滤、导航边界）与 `ImageLoader`
  （错误映射、取消、正常解码）。
- MIT 许可证。

[Unreleased]: https://github.com/imagep/ImageP/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/imagep/ImageP/releases/tag/v0.1.0
