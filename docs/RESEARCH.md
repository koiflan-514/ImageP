# ImageP 技术调研（RESEARCH）

- 文档版本：1.1（对应应用版本 0.2.0）
- 目的：记录 v0.1/v0.2 技术选型所依据的同类项目、官方文档与编码规范，并给出可执行的结论
- 关联文档：[SPEC.md](SPEC.md)、[ARCHITECTURE.md](ARCHITECTURE.md)

本文只记录**影响决策**的调研结论。每条包含：来源、关键事实、对本项目的启示（采纳 / 不采纳及理由）。调研时间为 2026 年，实测环境为 CachyOS（Arch 系）、niri Wayland 会话，valac 0.56.19、GTK 4.24.2、libadwaita 1.10.0、glib 2.90.2、meson 1.12.1、ninja 1.13.2。

## 1. 同类项目

### 1.1 GNOME Loupe

- 来源：<https://gitlab.gnome.org/GNOME/loupe>
- 定位：GNOME 桌面的现代图片查看器，GTK4 + libadwaita + Rust，已替代 Eye of GNOME 成为默认查看器。
- 关键事实：
  - 使用 libadwaita 构建单窗口界面，HeaderBar 集成打开、导航、缩放、全屏等操作；
  - 图像解码通过 **glycin** 完成。glycin 将加载器放入沙箱子进程，按图像格式隔离解码风险，并支持多种解码后端；
  - 面向桌面交互做了大量细节：平滑缩放、手势、拖放、键盘导航、错误提示。
- 对本项目的启示：
  - **交互基准**：HeaderBar + 单画布 + 键盘/手势的交互模型是 GTK4 查看器的成熟形态，ImageP 的窗口结构（`Adw.ToolbarView` + `Adw.HeaderBar` + 自定义画布）与之同构，但规模更小。
  - **静态格式经 gdk-pixbuf 间接使用 glycin；动图可选直接使用 glycin 帧 API**：Arch 的 `gdk-pixbuf2` 自 2.44 起已将 glycin 列为运行时依赖，并以**内置 loader** 形式暴露其解码能力，因此 `Gdk.Pixbuf` 静态路径已经过 glycin 解码。v0.2 为逐帧播放只增加**可选**的直接依赖（`glycin-2` + `glycin-gtk4-2`），且仅用于动画格式；依赖缺失时构建自动降级，静态路径与轻量定位不变（`ARCHITECTURE.md` §4.7）。
  - **不复制其功能广度**：Loupe 的打印、旋转、图像信息等能力不在 ImageP 范围内；ImageP 只保留查看、翻页、缩放、平移。

#### 1.1.1 图片格式支持调研（2026 实测）

**背景与结论修正**：本文早期版本写有"不引入 glycin"，该表述在 Arch 上已经过时——glycin 不是可选替代品，而是 `gdk-pixbuf2` 的既有依赖，沙箱解码已处于默认路径中。v0.1 的立场是**静态格式仅经 gdk-pixbuf 间接使用 glycin**；v0.2 起为动图播放额外引入**可选、scoped** 的直接 glycin 依赖，静态格式仍走原路径。

**glycin 后端事实**：

- Arch `gdk-pixbuf2` 2.44.8 的依赖包含 `glycin`；可选依赖含 `libheif`（AVIF/HEIC/HEIF）与 `libopenraw`（RAW）。
- glycin 开箱支持 AVIF、BMP、DDS、Farbfeld、QOI、GIF、HEIC、ICO、JPEG、JPEG XL、OpenEXR、PNG、PNM、SVG、TGA、TIFF、WebP；其中 AVIF/HEIC/JXL 使用 libheif/libjxl，其余多为 Rust 实现。
- gdk-pixbuf 的 glycin 内置 loader 不出现在 `gdk-pixbuf-query-loaders` 的输出中；后者只反映 `loaders.cache` 里的外部 `.so` 模块。

**实测结果（CachyOS / Arch，gdk-pixbuf 2.44.8）**：

- `Gdk.Pixbuf.get_formats()` 返回 **29 个 loader 条目、24 种格式名**：`Digital camera RAW`、`ani`、`avif`、`bmp`、`dds`、`gif`、`heic`、`icns`、`ico`、`jpeg`、`jxl`、`legacy-xpm`、`openexr`、`png`、`pnm`、`qoi`、`qtif`、`raw`、`svg`、`tga`、`tiff`、`webp`、`xbm`、`xpm`。
- 与 v0.1 相关的既有格式（PNG/JPEG/GIF/BMP/WebP/TIFF/ICO）均可解码；新增声明覆盖 AVIF、HEIC/HEIF、JXL、SVG/SVGZ、QOI、EXR、DDS。
- `gdk-pixbuf-query-loaders` 在参考环境只列出 `Digital camera RAW`，进一步说明不能拿它判断内置格式是否可用。

**`webp-pixbuf-loader` 隔离测试**：

- 安装外部 `webp-pixbuf-loader` 后，`get_formats()` 出现重复的 `webp` 条目，且该 loader 声明了 `audio/x-riff` MIME；这会污染 desktop 文件关联、误导文件管理器与 MIME 探测。移除后恢复为单一条目、29 个格式名不变。
- 结论：Arch 上**不要安装 `webp-pixbuf-loader`**；glycin 已覆盖 WebP，额外模块纯属冗余。

**RAW 遮蔽实测**：

- 即使安装了 `libopenraw`，glycin 的 TIFF 加载器仍按优先级先行匹配 RAW 容器；实测 Canon CR2 解码失败，Nikon NEF 只能取到内嵌缩略图而非全分辨率图像。该行为与上游"RAW 仍是实验性、非正式 loader"的说明一致，故 RAW **不列入支持格式**。

**JPEG 2000（JP2）**：

- gdk-pixbuf 无内置 JP2 加载器；AUR 的 `jp2-pixbuf-loader` 依赖 JasPer/OpenJPEG，其 `get_file_info` 实现存在缺陷（探测返回失败或错误的尺寸信息），会使调用方在真正解码前就判为不支持，不能作为可靠依赖，故不声明 JP2。

**动画 API 弃用**：

- gdk-pixbuf 2.44 起将 `GdkPixbufAnimation` 相关 API 标记为弃用，官方建议改用其他图像加载库处理动画资源。v0.1 因此只取静态首帧；v0.2 改用 glycin 帧 API 播放（GIF/WebP/AVIF/APNG），不实现也不依赖 `GdkPixbufAnimation`。

**未来项**：

- 动画与 APNG 已在 v0.2 通过可选 glycin 帧 API 实现（见 §5.7），不改变 `ImageLoader.load()` 的静态度量契约：动画格式走 scoped `Gly.Loader`，静态格式仍走 gdk-pixbuf。JP2、HDR 与 RAW 解码仍不在范围内。

**来源**：

- gdk-pixbuf NEWS（2.44 动画 API 弃用、glycin 相关条目）：<https://github.com/GNOME/gdk-pixbuf/blob/master/NEWS>
- Arch `gdk-pixbuf2` 包页与 PKGBUILD：<https://archlinux.org/packages/extra/x86_64/gdk-pixbuf2/>、<https://gitlab.archlinux.org/archlinux/packaging/packages/gdk-pixbuf2>
- glycin 文档与仓库：<https://gnome.pages.gitlab.gnome.org/glycin/>、<https://gitlab.gnome.org/GNOME/glycin>
- gdk-pixbuf 接入 glycin 的背景说明：<https://blogs.gnome.org/sophieh/2025/06/13/making-gnomes-gdkpixbuf-image-loading-safer/>
- AUR `jp2-pixbuf-loader`：<https://aur.archlinux.org/packages/jp2-pixbuf-loader>

### 1.2 vipsdisp

- 来源：<https://github.com/libvips/vipsdisp>
- 定位：基于 libvips + GTK4 的图像查看器，重点解决**超大图、低内存、快速区域刷新**。
- 关键事实：
  - 使用 libvips 的按需（lazy）管线与分块（tile）求值，只解码当前视口所需的区域；
  - 支持金字塔 TIFF、幻灯片、色彩管理等面向专业图像的能力；
  - 依赖 libvips 这一较大的 C 库及其格式插件生态。
- 对本项目的启示：
  - **分块渲染是重型方案**：它需要瓦片缓存、区域调度、与滚动/缩放状态耦合，代码量与测试面远超越"轻量查看器"的预算。
  - **单纹理足够**：ImageP 的目标是常规尺寸照片（数千万像素以内），一张 `Gdk.Texture` 即可覆盖；对超出内存预算的极端图片，按 `SPEC.md` NFR-04 允许失败并提示，而不是引入分块引擎。
  - **性能取向不同**：vipsdisp 优化"任意大小图像的浏览"，ImageP 优化"冷启动快、单张打开快、内存恒定"。

### 1.3 Image Roll

- 来源：<https://github.com/weclaw1/image-roll>
- 定位：GTK4 + Rust 的简洁图片查看器，提供裁剪、旋转、翻转、缩放等轻量编辑。
- 关键事实：
  - 单窗口、键盘导航、缩放/平移的手感接近原生查看器；
  - 在查看之外叠加了编辑操作（裁剪、旋转、翻转），并需要保存/覆盖文件的流程与确认逻辑。
- 对本项目的启示：
  - **明确不做的部分**：编辑正是决策表列为"冗余功能"的方向。引入编辑会带来撤销栈、文件写入权限、格式另存、误操作保护等一系列需求，直接破坏"轻量"定位。
  - **可借鉴的部分**：其导航与缩放的交互直觉（方向键翻页、滚轮缩放、适应窗口）与 ImageP 一致；ImageP 以更严格的缩放范围（0.05–32.0）、光标锚点与 FIT 不放大策略细化体验。
  - **验证了技术栈**：GTK4 自定义绘制 + 手势足以承载流畅的查看器，无需额外渲染框架。

### 1.4 vala-lang/gtk4-samples

- 来源：
  - <https://github.com/vala-lang/gtk4-samples>
  - <https://docs.vala.dev/sample-code/gtk4-samples.html>
- 定位：Vala 官方/社区维护的 GTK4 示例集合，覆盖控件、手势、绘制、异步等主题。
- 关键事实：
  - 每个示例以独立、可编译的最小工程组织，Meson 配置简洁；
  - 展示 Vala 中 GTK4 的常见写法：`Gtk.Application` 子类、`Gtk.Widget` 自定义 `snapshot()`、`Gtk.Gesture*`、`GLib async`；
  - 示例可直接作为 API 用法参照，避免从 C 文档逐条翻译。
- 对本项目的启示：
  - **工程组织参考**：采用 `src/` + `tests/` + `data/` 的分层与每目录一个 `meson.build`，与示例的"小步可编译"风格一致。
  - **API 写法参考**：`ImageView` 的 `snapshot()`/`measure()` 重写、`Gtk.DropTarget` 接收 `Gdk.FileList`、`Gtk.GestureZoom` 的用法均可在示例中找到对应范式。
  - **不以示例代替文档**：示例偏向演示，错误处理与取消路径往往省略；这些部分以 GTK/Gio 官方文档与 `SPEC.md` 为准。

## 2. 构建与平台文档

### 2.1 Meson 的 Vala 支持

- 来源：<https://mesonbuild.com/Vala.html>
- 关键事实：
  - Vala 源文件通过 `executable()` / `library()` 的源列表直接编译，Meson 调用 `valac` 并处理中间 C 代码；
  - **必须显式声明 `glib-2.0` 与 `gobject-2.0` 依赖**（GTK 的 VAPI 依赖它们，但 Meson 需要显式 `dependency()` 才能把 VAPI 加入编译参数）；
  - `dependency('gtk4')` 等通过 pkg-config 自动解析 `.vapi` 搜索路径，无需手写 `--vapidir`；
  - 可用 `add_project_arguments('--target-glib=2.76', language: 'vala')` 约束 Vala 可用的 GLib API 下限；
  - `gnome.compile_resources()` 可用于打包 `.gresource`（含 UI 模板），但并非 Vala 工程的必需项。
- 对本项目的启示：
  - `src/meson.build` 中显式列出 `glib-2.0`、`gio-2.0`、`gobject-2.0`、`gtk4`、`libadwaita-1` 五个依赖；`--target-glib=2.76` 与决策表的 GLib 下限对齐。
  - v0.1 的 UI 全部由 Vala 代码构建，**不使用 `gnome.compile_resources()` 打包 UI**；图标与 desktop/metainfo 由 `data/meson.build` 直接 `install_data()`，减少构建链环节。
  - 单元测试用独立 `executable()`，只编译被测模块，避免把 GTK 窗口代码拖进无头测试。

### 2.2 GTK / GDK 的 Wayland 文档

- 来源：
  - <https://docs.gtk.org/gtk4/wayland.html>
  - <https://docs.gtk.org/gdk4/wayland.html>
- 关键事实：
  - GDK 通过 `GDK_BACKEND` 选择后端；值为 `wayland` 时只尝试 Wayland，可用逗号分隔候选列表；
  - Wayland 连接依赖 `WAYLAND_DISPLAY`（socket 名）与 `XDG_RUNTIME_DIR`（socket 所在目录）；
  - Wayland 显示器对象类型为 `GdkWaylandDisplay`，C 侧用 `GDK_IS_WAYLAND_DISPLAY()` 判定；Vala 绑定中的类型名是 `Gdk.Wayland.Display`，等价写法为 `display is Gdk.Wayland.Display`，需在构建参数中加入 `--pkg=gtk4-wayland --pkg=wayland-client`；
  - GTK4 的 Wayland 后端是原生实现，CSD、DnD、手势、全屏均通过 Wayland 协议完成，不依赖 X11。
- 对本项目的启示：
  - 守卫分两步：`main()` 最先调用 `GLib.Environment.set_variable("GDK_BACKEND", "wayland", true)`，并在 GTK 初始化前检查 `WAYLAND_DISPLAY` 是否为空以快速失败；`Application.startup()` 中再用类型判定确认 `Gdk.Display.get_default() is Gdk.Wayland.Display`，失败输出 `stderr` 并以退出码 1 结束。
  - 不修改 `WAYLAND_DISPLAY` / `XDG_RUNTIME_DIR`，只把变量名写入错误提示，帮助用户定位"没有 Wayland 会话"的问题。
  - 因为只支持 Wayland，测试矩阵可省去 X11/XWayland 分支；但人工检查清单必须包含"X11 会话下拒绝启动"这一负向用例（见 `docs/TESTING.md`）。

### 2.3 Geary 编码规范与 vala-lint

- 来源：
  - Geary Vala Coding Conventions（历史地址）：<https://wiki.gnome.org/Apps(2f)Geary(2f)CodingConventions.html>
  - 迁移后的 GNOME 文档入口：<https://handbook.gnome.org/>
  - vala-lint：<https://github.com/vala-lang/vala-lint>
- 关键事实：
  - Geary 规范是 Vala 社区广泛引用的风格基准，覆盖命名、缩进、行宽、信号与方法命名、GObject 惯例等；
  - 原 wiki 页面已随 GNOME Wiki 迁移，历史链接可能重定向或失效，规范内容以 GNOME Handbook 与 vala-lint 的现行规则为准；
  - vala-lint 提供机械化检查（命名、行宽、空白、冗余修饰符等），通过仓库根目录的 `vala-lint.conf` 配置启用项与阈值。
- 对本项目的启示：
  - `docs/CODING_STYLE.md`（由独立文档维护）以 Geary 规范为骨架，并以 vala-lint 作为可执行的底线；两者冲突时以 vala-lint 能自动检查的规则优先。
  - 在 CI/本地开发中加入 `vala-lint` 检查（NFR-07），避免风格讨论停留在口头。
  - 本文不重复规范细节，避免与 `CODING_STYLE.md` 产生双份事实来源。

## 3. 方案对比

| 维度 | 选择 | 备选 | 结论依据 |
| --- | --- | --- | --- |
| 语言 | Vala | C、Rust | Vala 直接产出 GObject/C ABI，无运行时、无 GC 停顿；语法贴近 GTK 对象模型；团队环境已具备 valac 0.56 |
| UI 工具包 | GTK4 + libadwaita | GTK3、Qt | GTK4 原生 Wayland、CSD、手势与 `Gdk.Texture`；libadwaita 提供 HeaderBar/Toast/About 等成品控件 |
| 解码 | gdk-pixbuf（Arch 上经 glycin 后端） | 直接依赖 glycin、libvips | 随 GTK 提供、零直接依赖、同步 API 易于搬到工作线程；Arch 上已自动获得 glycin 的格式与沙箱能力；分块留作未来扩展 |
| UI 构建 | Vala 代码 | Blueprint、`.ui` | UI 规模小（一窗一画布），代码构建少一层编译步骤与模板绑定，便于 Vala 单一语言维护 |
| 平台 | Wayland-only | Wayland + X11 | 目标用户与现代桌面一致；免除 X11 坐标/缩放/DnD 分支；守卫强制失败而非静默降级 |
| 列表/容器 | GLib 容器 + Vala 泛型 | libgee | 少一个依赖；本项目数据结构简单（`GPtrArray` / `Gee` 非必需） |
| 导航排序 | 自然排序 + 循环 | 字典序 + 边界停止 | 符合文件管理器直觉；循环避免在末张反复按键无响应 |

## 4. 结论

### 4.1 为何是 Vala + GTK4 + libadwaita

- **ABI 与生态**：Vala 编译为 C，直接使用 GObject 类型系统，与 GTK/Gio 的异步、信号、属性模型零阻抗；不需要绑定层或运行时。
- **平台契合**：GTK4 在 Wayland 上是原生后端，CSD、DnD、手势、全屏、分数缩放均由工具包处理；libadwaita 提供 `Adw.ApplicationWindow`、`Adw.HeaderBar`、`Adw.ToastOverlay`、`Adw.AboutDialog`，正好覆盖本项目所需的窗口骨架与提示能力。
- **规模匹配**：项目约 6 个源文件、单一窗口，Vala 的表达力足以在无框架的情况下保持清晰；引入更重的语言/框架只会增加构建与分发成本。
- **可测试性**：纯逻辑模块（`ImageList`、`ImageLoader` 错误路径）可脱离显示服务器编译与测试，符合 NFR-10。

### 4.2 为何静态图经 gdk-pixbuf 解码，动图才直接使用 glycin

- **gdk-pixbuf 是 GTK 的既有依赖**：静态格式不新增直接运行时库；`Gdk.Pixbuf.get_formats()` 在运行时枚举系统实际可用的加载器，PNG/JPEG/GIF/BMP/WebP/TIFF/ICO 以及 AVIF/HEIC/JXL/SVG/QOI/EXR/DDS 等格式的可用性随发行版加载器而定，行为可解释。Arch 的 `gdk-pixbuf2` 已依赖 glycin，因此当前路径实际已获得 glycin 的格式覆盖与沙箱解码，而应用无需感知 glycin API。
- **直接依赖 glycin 仅用于动画**：逐帧播放需要 `Gly.Loader` / `Gly.Image` / `Gly.Frame` 帧 API，gdk-pixbuf 的动画接口已弃用。v0.2 以**可选依赖**引入，只对 GIF/WebP/AVIF/JXL/APNG 生效；依赖缺失时自动退回静态首帧。静态格式继续留在 gdk-pixbuf 内部，保留轻量定位与既有性能，不需要为全部格式自管沙箱。JP2/HDR/RAW 仍不在范围内。
- **libvips 解决的是"超大图低内存"**：其价值在分块与金字塔，代价是重量级依赖与复杂的状态管理。ImageP 明确以单张全分辨率纹理为内存模型（NFR-04），不为极端尺寸引入第二套渲染架构。
- **实现简单**：`Gdk.Pixbuf.from_file` 在工作线程执行，主线程用 `Gdk.MemoryTexture` 包装像素为 `Gdk.Texture`（`for_pixbuf` 自 GTK 4.20 起弃用），配合 `GCancellable` 即可满足"切换取消、UI 不阻塞"的要求。

### 4.3 为何用代码构建 UI，而非 Blueprint / `.ui`

- UI 规模小：一个 `Adw.ApplicationWindow`、一个 HeaderBar、一个自定义绘制控件、一个状态条；代码构建的可读性高于模板文件。
- 少一层工具链：不需要 Blueprint 编译器或 `gtk-builder` 运行时加载，构建依赖收敛为 valac + meson + ninja。
- 类型安全：控件引用、信号连接、action 注册都在编译期检查；模板中的 ID 拼写错误只能运行期发现。
- 自定义绘制是核心：`ImageView` 本来就必须用 Vala 实现 `snapshot()`/手势，UI 其余部分保持同一语言可降低上下文切换。
- 代价：无法用 Glade/Blueprint 可视化编辑；对本项目可接受，UI 变更频率低且结构固定。

### 4.4 为何强制 Wayland-only

- **目标明确**：决策表将平台限定为"仅支持 Wayland 的 Linux"，强制守卫把这一约束变成可验证行为，而非文档口号。
- **减少分支**：X11 下的坐标换算、DnD、全屏、缩放行为与 Wayland 不同；不支持就不需要测试与兼容代码，NFR-08 因此可判定。
- **现代桌面趋势**：GNOME、niri 等会话默认 Wayland；GTK4 的 Wayland 后端成熟，XWayland 仅作为兼容层存在。
- **失败要显式**：与其在 X11 下"能跑但行为不可预期"，不如启动即报错退出（退出码 1），把问题定位成本降到最低。
- **代价**：X11 用户无法使用；这是产品范围的自觉取舍，已在 `SPEC.md` 的 Out of Scope 中列明。

## 5. 性能与调度调研（2026-12）

测量环境：CachyOS、niri Wayland、valac 0.56.19、GTK 4.24.2、libadwaita 1.10.0；Release 构建。除特别说明外，时间均为墙钟时间，口径为"触发打开到实际提交绘制"。

### 5.1 测量口径修正：从 image ready 到 image painted

早期基线以 "image ready" tick 作为完成标记（纹理赋值后立即记录）。实测该标记比真正上屏早约 **21ms**：纹理赋值只完成 `queue_resize()`，真正的纹理上传与首帧绘制发生在后续帧。改用 `Gdk.FrameClock.after_paint` 记录 "image painted" 标记后，基线修正为：

| 输入 | 修正后基线（打开 → 上屏） |
| --- | --- |
| 4K JPEG | 263ms |
| 4K PNG | 336ms |
| 4K 16-bit PNG | 423ms |

启示：性能验收与回归必须使用 `after_paint` 口径，否则会系统性低估约 21ms，并可能把优化收益记到错误阶段。

### 5.2 热点分解

串行路径上的主要耗时（同机实测）：

| 阶段 | 实测 | 说明 |
| --- | --- | --- |
| `get_file_info()` 探测 | JPEG 72ms / PNG 99ms / 16-bit 141ms | 名为探测，实际会完整解码一次 |
| `from_file()` 二次解码 | 与上表同量级 | 探测后再解码一次，重复整幅解码 |
| `GBytes` 复制 | 13–16ms | 4K 纹理 23.7MiB 的 `memcpy` |
| GPU 上传 + 首帧 | 约 21ms | 纹理上传、渲染与提交；与 5.1 的标记偏移同量级但成因不同 |
| 目录枚举 | 23–31ms | 固定开销，与图片大小无关 |

启示：单遍 `Gdk.PixbufLoader` 可同时消除"探测解码"与部分二次解码；用 owner GBytes 可消除 23.7MiB 复制；两者都不改变公开契约。

### 5.3 内存与分配器

- 浏览后常驻内存存在约 **70MiB 的平台（plateau）**，主因是 glibc 的动态 mmap 阈值把已释放的大块堆保留在进程内，RSS 不随图片释放而回落。
- `mallopt(M_MMAP_THRESHOLD, 4MiB)` 后，连续浏览 21 张图片的 plateau 由 **218MiB 降至 145MiB**，且曲线保持平坦。本轮（2026-12-03）同口径复测 `RssAnon` 约 43.0MiB、`VmRSS` 约 158.7MiB；后者较高的部分来自本机 `RssFile` 映射偏移（约 112.8MiB），非堆增长。
- `MALLOC_ARENA_MAX` 只降低 `VmSize`，不改变 RSS plateau，故不采用。
- 周期性 `malloc_trim()` 能回收内存但引入可见停顿，故不采用。
- 4K 图片在 CPU 后端驻留 **23.7MiB** 是 GTK 的设计行为：`gdkmemorytexture.c` 持有 `GBytes` 直到 texture dispose，不是泄漏。
- Arch 上 gdk-pixbuf 经 glycin loader 子进程解码，该子进程另占约 **12MiB**，不计入本进程 RSS。

启示：内存指标应区分"纹理驻留"与"分配器保留"；S1 只处理后者，不应以 `malloc_trim` 换取停顿。

### 5.4 渲染器对比

| 渲染器 | 启动 | RSS | 结论 |
| --- | --- | --- | --- |
| Vulkan（GTK 默认） | 100ms | 144MiB | 本机最均衡，保留默认 |
| OpenGL | 相近 | 231MiB | RSS 明显更差 |
| Cairo | 更快 | — | 缩放走 CPU，不适合本项目的连续缩放 |

启示：不设置 `GSK_RENDERER`，交由 GTK 按平台选择；性能优化集中在解码、内存与绘制时机，而非替换渲染器。

### 5.5 本期优化落地（S1–S4）

| 编号 | 措施 | 收益（含本期实测） |
| --- | --- | --- |
| S1 | `mallopt(M_MMAP_THRESHOLD, 4MiB)` | 连览堆占用不再随张数抬升；本轮 21 张 4K 的 `RssAnon` 稳定在约 43.0MiB，`VmRSS` 稳定在约 158.7MiB（其中约 112.8MiB 为本机 `RssFile` 映射偏移） |
| S2 | `Gdk.PixbufLoader` 单遍 `write`/`close` | 去掉探测解码与二次解码 |
| S3 | owner GBytes（`GLib.Bytes.new_with_owner`） | 省去 23.7MiB 复制（13–16ms） |
| S4 | `Gdk.FrameClock.after_paint` 作为 "image painted" 标记 | 修正测量口径约 21ms |

端到端实测（2026-12-03，Release 构建，`image painted` 口径，N=10 + 预热，取中位数 / P90）：

| 场景 | 修正基线 | 优化后实测 | 变化 |
| --- | --- | --- | --- |
| 4K JPEG | 263ms | **214.9 / 218.8ms** | −18% |
| 4K PNG | 336ms | **255.4 / 262.2ms** | −24% |
| 4K 16bit PNG | 423ms | **294.2 / 309.0ms** | −30% |
| 导航（21 张 4K） | 76ms | **60.0 / 65.9ms**（N=20） | −21% |

结论：S1–S4 均达到或优于预期区间；导航实测 60.0ms 与预期 60ms 一致。

### 5.6 未来项与否决

| 项 | 评估 | 处置 |
| --- | --- | --- |
| dmabuf / GPU-only 纹理 | 可避免 CPU 侧 23.7MiB 驻留，但依赖渲染器与 dmabuf 路径 | 未来 |
| glycin 直接后端 | 格式覆盖与沙箱更好，但增加子进程与集成复杂度 | 已落地：v0.2 仅对动图使用 scoped 可选依赖 |
| 渐进纹理 | 先低清后高清可改善感知延迟，但需双纹理与额外状态 | 未来 |
| S5 解码与目录枚举并发 | 打开路径可再省约 20–30ms，但需状态机重构与取消/错误顺序回归 | 本期不做 |
| S6 相邻图预取 | 预取 Texture 违反 NFR-04；预取 Pixbuf 约 +24MiB 仅省约 33ms | 默认不做；若未来做须为可选开关、默认关，并修订 NFR-04 |

### 5.7 动画播放实现（glycin 2.2.6，2026-12-03）

**API 选型**：动画播放使用 `Gly.Loader` → `Gly.Image` → `Gly.Frame` 帧 API。
`Gly.Frame.get_delay()` 的单位是**微秒**（`0` 表示静态图），纹理经
`GlyGtk4.frame_get_texture()` 直接得到 `Gdk.Texture`，零拷贝（glycin 以只读
`memfd` 共享内存映射帧缓冲）。**不使用** gdk-pixbuf 自 2.44 起弃用的
`GdkPixbufAnimation`。实测 glycin 可播放 GIF、动画 WebP、动画 AVIF 与 APNG；
JXL 也作为候选交给 glycin 探测，静态 JXL 按首帧处理。静态格式继续走
`Gdk.PixbufLoader`：实验显示 glycin 静态解码并不慢，但 4K PNG 默认返回
16-bit 像素（约 49.7 MB/帧）且首次加载多约 10 ms 沙箱初始化，维持分流
更简单、内存更可控。

**四条硬规则**（每条都在 `imagep-anim-lab` 中复现为错误或崩溃）：

1. **同一 `Gly.Image` 至多一个在途帧请求**：同时发起两个
   `next_frame_async()` 时第二个 GTask 可能永不完成（
   `GTask finalized without ever returning`），更极端的并发会让 glycin 的
   Rust 侧 panic/abort。`Animation.next_frame()` 由 `ImageView` 严格串行调用。
2. **绝不向 glycin 传可取消的 `Cancellable`、绝不取消帧请求**：取消一次会使
   该 `Gly.Image` 永久报废，后续帧全部返回 `FAILED`
   （"Operation was explicitly canceled"）。暂停只停 `GLib.Timeout` 并保留
   已预取帧；切换图片/关闭窗口只停止调度并丢弃迟到帧，帧请求本身不取消。
3. **`Gly.Loader` 一次性**：`load()` 只能调用一次；取消或失败后不能复用，
   每次打开都必须新建 Loader。
4. **首帧 `delay_us == 0` 即静态**：不得再请求下一帧。单帧 GIF 的第二次
   `next_frame()` 返回 `LoaderError.FAILED`（而不是 `NO_MORE_FRAMES`），
   因此 `ImageLoader` 以首帧延迟判定是否创建 `Animation`。

补充约束：帧缓冲是只读映射，**写入会 SIGSEGV**；`Gdk.Texture` 零拷贝且在
`Gly.Frame` / `Gly.Image` 释放后仍有效，显示完只需保留纹理。纹理创建与帧
替换都只在主线程进行。

**无限循环限制**：glycin 不提供读取文件 loop 次数的 API，`next_frame()` 在
末帧后**自动回到首帧**，没有结束信号或结束错误。`FrameRequest` 的
`set_loop_animation(false)` 只对 `get_specific_frame()` 生效，且实测
`NO_MORE_FRAMES` 之后下一次调用会跳帧、也不支持预取，故不采用。ImageP 因此
按**无限循环**实现并忽略文件声明的 loop count；这是已知产品限制，不是缺陷。

**预取一帧**：显示当前帧时预取下一帧，把解码耗时从定时器间隔中移出；任意
时刻至多一个在途请求，驻留至多「当前帧纹理 + 预取帧」，不保留历史帧。
实测 4K GIF 声明 200 ms：预取时帧间隔 200.1 ms；不预取时 240–242 ms
（≈ delay + 解码），会持续漂移。4K AVIF 预取时帧间隔 200.2 ms，但 16-bit
纹理上传会让主循环出现约 136 ms 卡顿。播放侧对 `delay_us` 施加 20 ms 下限
（1 cs GIF 返回 10000 µs；4K 20 ms 动图实际约 66 ms/帧、约 15 fps，解码
本身跟不上，钳制只能防止计时漂移）。

**性能与内存证据**（数据来自 `/tmp/opencode/imagep-anim-lab/README.md`
§2–§3 与 `/tmp/opencode/animtest/`）：

- 帧获取：64×48 动图 44–228 µs；4K GIF 约 38–84 ms/帧，4K WebP 21–147 ms
  交替，4K AVIF 60–116 ms；纹理创建 0–20 µs。
- 内存：64×48 GIF 连播 600 帧父进程 RSS 32.9 → 34.8 MB 后持平；4K GIF GUI
  约 112 MB、4K AVIF GUI 约 128 MB 稳定。`/tmp/opencode/animtest/4k-mem.rss`
  连续采样约 179.4 MiB（含本机 `RssFile`）平坦。解码帧缓冲位于 glycin
  bwrap 子进程，其 RSS 会振荡（4K 播放约 106–198 MB），不计入 imagep 进程。
- 帧像素与 ImageMagick `-coalesce` 结果逐像素一致（GIF/WebP/AVIF，AE=0），
  说明 sub-frame 合成与 disposal 已由 glycin 正确处理。
- 动画路径未影响静态打开：`/tmp/opencode/animtest/p02-results.txt` 的 4K
  静态图打开为 201–215 ms（中位约 208 ms，P90 约 213.8 ms），与 §5.5 的
  优化后基线一致。

**结论**：glycin 帧 API 足以覆盖 GIF/WebP/AVIF/APNG 播放；保持「动画格式走
glycin、静态格式走 PixbufLoader」的分流，动画为编译期可选能力，符合轻量、
单二进制与 NFR-04 的单帧/至多一帧预取内存模型。

### 5.8 来源

- `mallopt(3)`（`M_MMAP_THRESHOLD`、`MALLOC_ARENA_MAX`）：<https://man7.org/linux/man-pages/man3/mallopt.3.html>
- GTK 运行环境与 `GSK_RENDERER`：<https://docs.gtk.org/gtk4/running.html>
- `gdkmemorytexture.c`（gtk-4-24，GBytes 生命周期）：<https://github.com/GNOME/gtk/blob/gtk-4-24/gdk/gdkmemorytexture.c>
- `Gdk.MemoryTexture` 文档：<https://docs.gtk.org/gdk4/class.MemoryTexture.html>
- gdk-pixbuf NEWS（loader 与弃用记录）：<https://gitlab.gnome.org/GNOME/gdk-pixbuf/-/blob/master/NEWS>
- glycin README（沙箱 loader）：<https://gitlab.gnome.org/GNOME/glycin>
- GNOME Loupe：<https://gitlab.gnome.org/GNOME/loupe>
- vipsdisp：<https://github.com/libvips/vipsdisp>
- GTK 新渲染器（Vulkan / NGL）：<https://blogs.gnome.org/gtk/2024/01/28/new-renderers-for-gtk/>

## 6. 风险与待验证项

| 项 | 风险 | 处置 |
| --- | --- | --- |
| 解码沙箱随发行版而异 | 非 Arch 系统可能仍走无沙箱的外部 loader，恶意图片可触发加载器漏洞 | 仅打开本地用户文件；Arch 上 glycin 已在内置路径中提供沙箱；其他发行版记录为已知风险，必要时以 scoped glycin 回退加固 |
| 超大图内存 | 单纹理可能超出内存预算 | NFR-04 允许失败并 toast；不引入分块 |
| 单线程串行解码 | 切换时新图需等待旧解码结束 | 取消结果丢弃；等待上限为一次解码；v0.1 接受 |
| Vala `async` + 手动线程 | 恢复上下文/取消标志易出错 | 以代号（generation）+ `Cancellable` 双检查；编写取消路径单元测试 |
| `Gdk.MemoryTexture` 主线程构造 | 单元测试可能触碰显示依赖 | 测试只覆盖 `ImageLoader` 的**错误路径**（不创建纹理），符合决策表 |
| 快捷键帮助控件 | libadwaita 版本差异可能导致 `Adw.ShortcutsDialog` 不可用 | 以行为验收（FR-14），实现可用任意应用内对话框 |
| 图标/metainfo 校验 | 打包元数据格式错误 | 使用 `appstreamcli validate` 与 desktop 文件校验作为发布前检查 |

以上待验证项不改变决策表，只影响实现手段；验证结果应回写到 `docs/DEVELOPMENT.md` 或 `docs/TESTING.md`（由独立文档维护）。
