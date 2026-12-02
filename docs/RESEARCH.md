# ImageP 技术调研（RESEARCH）

- 文档版本：1.0（对应应用版本 0.1.0）
- 目的：记录 v0.1 技术选型所依据的同类项目、官方文档与编码规范，并给出可执行的结论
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
  - **不引入 glycin**：沙箱解码需要额外的守护进程、IPC、Rust 组件与打包依赖，与本项目"轻量、单二进制、仅本地文件"的定位不匹配。v0.1 直接使用 GTK 自带的 gdk-pixbuf，把复杂度留给未来的可选加载器后端（`ARCHITECTURE.md` 第 10 节）。
  - **不复制其功能广度**：Loupe 的打印、旋转、图像信息等能力不在 ImageP 范围内；ImageP 只保留查看、翻页、缩放、平移。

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
| 解码 | gdk-pixbuf | glycin、libvips | 随 GTK 提供、零额外依赖、同步 API 易于搬到工作线程；满足常规照片；沙箱与分块留作未来扩展 |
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

### 4.2 为何用 gdk-pixbuf，而不用 glycin / libvips

- **gdk-pixbuf 是 GTK 的既有依赖**：不新增运行时库；`Gdk.Pixbuf.get_formats()` 在运行时枚举系统实际可用的加载器，PNG/JPEG/GIF/BMP/WebP/TIFF/ICO 等格式的可用性随发行版加载器而定，行为可解释。
- **glycin 解决的是"不可信输入的沙箱解码"**：需要子进程、协议、Rust 组件与打包配合。ImageP 处理的是用户主动打开的本地文件，v0.1 接受与所有 GTK 图片应用同级的信任模型；未来可在不改变 `ImageLoader` 契约的前提下替换后端。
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

## 5. 风险与待验证项

| 项 | 风险 | 处置 |
| --- | --- | --- |
| gdk-pixbuf 无沙箱 | 恶意图片可能触发加载器漏洞 | 仅打开本地用户文件；记录为已知风险；未来以 glycin 后端替换 |
| 超大图内存 | 单纹理可能超出内存预算 | NFR-04 允许失败并 toast；不引入分块 |
| 单线程串行解码 | 切换时新图需等待旧解码结束 | 取消结果丢弃；等待上限为一次解码；v0.1 接受 |
| Vala `async` + 手动线程 | 恢复上下文/取消标志易出错 | 以代号（generation）+ `Cancellable` 双检查；编写取消路径单元测试 |
| `Gdk.MemoryTexture` 主线程构造 | 单元测试可能触碰显示依赖 | 测试只覆盖 `ImageLoader` 的**错误路径**（不创建纹理），符合决策表 |
| 快捷键帮助控件 | libadwaita 版本差异可能导致 `Adw.ShortcutsDialog` 不可用 | 以行为验收（FR-14），实现可用任意应用内对话框 |
| 图标/metainfo 校验 | 打包元数据格式错误 | 使用 `appstreamcli validate` 与 desktop 文件校验作为发布前检查 |

以上待验证项不改变决策表，只影响实现手段；验证结果应回写到 `docs/DEVELOPMENT.md` 或 `docs/TESTING.md`（由独立文档维护）。