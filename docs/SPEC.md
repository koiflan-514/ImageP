# ImageP 需求规格说明书（SPEC）

- 文档版本：1.2（对应应用版本 0.2.0）
- 状态：基线（Baseline）
- 适用平台：Linux / Wayland
- 关联文档：[ARCHITECTURE.md](ARCHITECTURE.md)、[TESTING.md](TESTING.md)

本文档是 ImageP 0.2.0 的需求基线。所有"必须"（MUST）条款均为验收条件；带"应当"（SHOULD）的条款允许在实现中说明理由后偏离，但不得静默省略。需求编号一经发布不得复用或改号，变更只能追加或标记废弃。

## 1. 需求约定

- **可测试性**：每条功能需求至少包含一条可用"Given / When / Then"表述或以明确判据描述的验收标准（AC）。
- **优先级**：本版本全部 FR 均为必须实现；NFR 中标注"目标值"的条款按第 3 节的测量口径判定。
- **范围**：仅覆盖单窗口、单张图片（静态图或动图）查看。任何未在本文列出的行为均视为范围外，不得作为本版本验收依据。
- **UI 文案**：源语言为英语，界面文案经 `_()` 与 gettext 本地化；当前提供简体中文（`zh_CN`），启动时跟随系统 locale。文档、注释使用中文。
- **错误原则**：任何用户输入（含恶意/损坏文件）都不得导致进程崩溃或未捕获异常。

## 2. 功能需求（FR）

### 2.1 受支持格式与解码后端（横切说明）

本节适用于 FR-01、FR-02、FR-03、FR-04、FR-17：可打开与可枚举的格式集合**不是编译期常量**，而是由 `Gdk.Pixbuf.get_formats()` 在当前系统运行时枚举得到；构建启用 glycin 时，另叠加 glycin 的动画加载能力。

- 参考环境（CachyOS / Arch 系，gdk-pixbuf 2.44.8）实测枚举到 29 个 loader 条目、24 种格式，覆盖：
  - 基础格式：PNG、JPEG、GIF、BMP、WebP、TIFF、ICO；
  - 现代格式：AVIF、HEIC/HEIF、JPEG XL（JXL）、SVG/SVGZ、QOI、OpenEXR（EXR）、DDS；
  - 其他随加载器出现的格式（如 PNM、TGA、ICNS、XBM/XPM）。
- **运行时取决于系统 gdk-pixbuf 加载器**：Arch 上 `gdk-pixbuf2` 自 2.44 起依赖 glycin，并通过内置 glycin 后端提供上述现代格式，通常无需另装 `webp-pixbuf-loader` 等外部 pixbuf 插件；其他发行版是否可用，以其打包的加载器集合为准。
- **动图播放（0.2.0 新增）**：GIF、动画 WebP、动画 AVIF、APNG 等具备动画能力的格式，在构建启用 glycin 时走 `Gly.Loader` / `Gly.Image` / `Gly.Frame` 帧 API 播放（见 FR-17）；静态格式保持现有 `Gdk.PixbufLoader` 路径，性能不变。未启用 glycin 的构建中，动图降级为静态首帧，不崩溃、不影响其他功能。glycin 不暴露文件 loop 次数，`next_frame()` 末帧后自动回首帧，因此播放一律无限循环（见 FR-17）。
- **当前明确不支持**，原因如下：
  - RAW（CR2/NEF/DNG 等）：Arch 的 glycin TIFF 加载器按字母序优先于实验性 libopenraw 加载器，实测 CR2 解码失败、NEF 仅能取到缩略图，不能作为可靠支持；
  - JPEG 2000（JP2）：gdk-pixbuf 无内置加载器，AUR 的 `jp2-pixbuf-loader` 存在 `get_file_info` 缺陷，格式探测不可靠；
  - HDR：当前解码路径统一落到 8 位 SDR 纹理，无 HDR/色彩管理管线，不能正确呈现 HDR 图像。
- 桌面集成声明的 MIME 类型（见 NFR-11）是上述格式集合的**超集**：系统缺少某加载器时，文件仍可被打开尝试，失败时按 FR-10 报 `UNSUPPORTED_FORMAT` 或 `DECODE`。

### FR-01 命令行打开

**描述**：`imagep [FILE]` 启动后直接显示指定图片。

**规则**：

1. 接受 0 个或 1 个文件参数；多于 1 个时仅使用第一个，其余忽略（当前版本不支持批量）。
2. 参数为相对路径时按当前工作目录解析；支持 `~` 展开由 shell 负责，程序不额外处理。
3. 参数为目录时，视为错误输入，按 FR-10 呈现提示并进入空状态。
4. 无可加载内容时仍须成功启动窗口（不得因参数问题拒绝启动）。

**验收标准**：

- AC-01.1 Given 存在可解码的 `photo.jpg`，When 执行 `imagep photo.jpg`，Then 主窗口在 NFR-02 时限内显示该图片，状态条序号为 `i/N`。
- AC-01.2 Given 不存在的路径 `missing.png`，When 执行 `imagep missing.png`，Then 窗口正常出现、显示空状态并弹出错误 toast，进程退出码为 0（用户主动关闭前保持运行）。
- AC-01.3 Given 传入目录路径，When 启动，Then 不尝试把目录当作图片解码，按 FR-10 报错。
- AC-01.4 Given 无参数，When 执行 `imagep`，Then 显示空状态窗口，无错误 toast。

### FR-02 文件对话框打开

**描述**：通过 `Ctrl+O` 或 HeaderBar 打开按钮选择图片。

**规则**：

1. 使用 GTK4 原生文件对话框（`Gtk.FileDialog`），仅允许选择单个文件。
2. 过滤器覆盖运行时受支持格式（见 FR-04 第 3 条），默认展示"Images"过滤器，并提供"All files"以便诊断。
3. 取消对话框不改变当前图片、不产生错误提示。
4. 选定文件后，按 FR-04 重建同目录列表并加载。

**验收标准**：

- AC-02.1 Given 窗口已显示图片 A，When 按 `Ctrl+O` 并取消，Then 仍显示 A，状态条不变，无 toast。
- AC-02.2 Given 对话框打开，When 选择一个 `image/png` 文件，Then 该文件被加载且列表切换为其所在目录。
- AC-02.3 Given 对话框打开，When 选择一个不受支持的文件（如 `.txt`），Then 弹出"unsupported format"类 toast，当前图片保持不变。

### FR-03 拖放打开

**描述**：将文件从文件管理器拖入窗口即可打开。

**规则**：

1. 使用 `Gtk.DropTarget` 接收 `Gdk.FileList`；仅处理第一个文件，多文件拖放忽略其余。
2. 拖放目标覆盖整个窗口内容区（含空状态）。
3. 拖入非文件内容（文本、URI 列表以外的类型）时不产生动作，不报错。
4. 拖放成功后行为与 FR-02 第 4 条一致；失败按 FR-10 提示。

**验收标准**：

- AC-03.1 Given 窗口打开，When 拖入 `a.webp`，Then 图片被加载，状态条格式显示 `WEBP`。
- AC-03.2 Given 窗口打开，When 拖入一个 `.pdf`，Then 显示不支持提示，当前状态不变。
- AC-03.3 Given 空状态窗口，When 拖入有效图片，Then 从空状态切换为图片显示。

### FR-04 同目录导航

**描述**：以当前文件所在目录为集合，按 `←/→` 循环浏览。

**规则**：

1. 列表范围为当前文件的**直接父目录**中的普通文件，不递归。
2. 过滤规则：
   - 跳过以 `.` 开头的隐藏文件；
   - 跳过目录、符号链接指向的非普通文件；
   - 仅保留扩展名或 MIME 类型受当前构建支持的图片：`Gdk.Pixbuf.get_formats()` 的静态枚举，加上（启用 glycin 时）glycin 的动画能力（PNG/APNG/JPEG/GIF/BMP/WebP/TIFF/ICO，以及 AVIF/HEIC/HEIF/JXL/SVG/SVGZ/QOI/EXR/DDS 等；APNG 的 MIME 为 `image/png` / `image/apng`；实际集合取决于系统加载器，见 2.1 节）。
3. 排序规则：自然排序（数字段按数值比较），不区分大小写；比较结果相同时按原始文件名字节序稳定排序。
4. 导航默认**循环**：在最后一张按"下一张"回到第一张；在第一张按"上一张"到最末张。
5. 当前文件不在列表中（如过滤规则不一致）时，将其插入列表并定位，保证 `current_index` 有效。
6. 列表仅在打开文件时构建一次；当前版本不监控目录变化。
7. 目录不可读或无受支持图片时：若存在当前文件则仅显示该文件（`N = 1`），否则进入空状态。
8. `i` 从 1 开始计数，`N >= 1`。
9. **导航失败语义（与打开失败区分）**：`next()` / `previous()` 先把索引推进到新文件；若随后加载失败（`IO` / `UNSUPPORTED_FORMAT` / `DECODE`），索引保持在新位置（保证可继续导航，见 AC-04.7），状态条的文件名与 `i/N` 跟随新文件；画布纹理与状态条的像素尺寸、文件大小、格式保留上一次成功加载的图片；按 FR-10 显示一条 toast。`CANCELLED` 一律静默。

**验收标准**：

- AC-04.1 Given 目录含 `img2.png`、`img10.png`、`IMG1.png`，When 打开 `img2.png`，Then 顺序为 `IMG1.png, img2.png, img10.png`（不区分大小写、数字感知），状态显示 `2/3`。
- AC-04.2 Given 列表 `1/3`，When 按 `←`，Then 显示第 3 张，状态为 `3/3`。
- AC-04.3 Given 列表 `3/3`，When 按 `→`，Then 显示第 1 张，状态为 `1/3`。
- AC-04.4 Given 目录含 `a.png` 与 `b.txt`，When 打开 `a.png`，Then `N = 1`，`→` 后仍为 `a.png`。
- AC-04.5 Given 目录含隐藏文件 `.secret.png`，When 枚举，Then 该文件不出现在列表中。
- AC-04.6 Given 打开后在同一目录新增 `c.png`，When 按 `→`，Then 列表不包含 `c.png`（不实时监控）。
- AC-04.7 Given 损坏但受支持格式的文件，When 导航到它，Then 导航成功、按 FR-10 报错，且可继续导航到其他图片。
- AC-04.8 Given 目录含 `a.png`（有效）、`broken.png`（损坏）、`c.png`（有效），当前显示 `a.png`；When 按 `→` 导航到 `broken.png`；Then 出现报错 toast，状态条显示 `broken.png`、`2/3`，画布仍为 `a.png` 且像素尺寸/文件大小/格式仍为 `a.png` 的；When 再按 `→`；Then 正常显示 `c.png`，状态条为 `c.png`、`3/3`，元数据更新为 `c.png` 的。

### FR-05 缩放

**描述**：以多种输入方式连续缩放当前图片。

**规则**：

1. 缩放范围硬性限定为 `[0.05, 32.0]`；任何输入都不得越界，到达边界后继续输入无效果。
2. 滚轮：每格步进 `1.2` 倍（向上放大、向下缩小），以**光标位置为锚点**——在缩放后图像仍大于视口的轴上，缩放前后光标下的图像点保持不动（例外见第 8 条）。
3. 捏合手势（`Gtk.GestureZoom`）：连续缩放，锚点为手势中心。
4. 工具栏与快捷键：`+`/`=` 放大 1.2 倍，`-` 缩小 1.2 倍，锚点为视口中心。
5. 手动缩放后 `zoom-mode` 进入 `FREE`；在 `FIT` 模式下用户触发任意缩放即退出 `FIT`。
6. 每次缩放生效后发出 `zoom-changed(double zoom)` 信号；状态条或控件可据此刷新。
7. 缩放以图像中心为基准进行布局，必要时按 FR-06 钳制平移偏移。
8. **居中优先**：锚点不变式仅适用于缩放后图像仍大于视口的轴；若某一轴缩放后图像不大于视口，该轴按 FR-06 居中、偏移归零，不得为保持锚点而让图像偏离中心。

**验收标准**：

- AC-05.1 Given 图片在横纵两轴的渲染尺寸均大于视口、当前缩放为 `1.0`，When 在图片上滚轮向上 1 格，Then 缩放为 `1.2`，光标处图像内容仍在光标下（误差 ≤ 1 px）；若缩放后任一轴不大于视口，则该轴改按 AC-06.4 居中，锚点不变式不适用。
- AC-05.2 Given 缩放 `31.0`，When 连续滚轮向上，Then 最终值恰为 `32.0`，不出现 `inf`/`NaN`。
- AC-05.3 Given 缩放 `0.06`，When 滚轮向下，Then 缩放为 `0.05` 并停止。
- AC-05.4 Given `FIT` 模式，When 按 `+`，Then `zoom-mode` 变为 `FREE` 且发出 `zoom-changed`。
- AC-05.5 Given 任意状态，When 执行缩放，Then 窗口不因除零、负尺寸或溢出而崩溃。

### FR-06 平移

**描述**：拖动查看超出视口的图像区域。

**规则**：

1. 使用 `Gtk.GestureDrag` 进行平移；拖动方向与图像移动方向一致（内容跟随指针）。
2. 仅当图像渲染尺寸大于视口对应轴时才允许该轴平移。
3. 平移偏移钳制：图像边缘不得被拖离视口（任一边缘最多与视口边缘对齐）。
4. 图像在某一轴不大于视口时，该轴自动居中、偏移归零。**缩放后若该轴图像仍不大于视口，居中优先于 FR-05 的光标锚点**：该轴不要求锚点保持，偏移必须为 0。
5. 缩放、窗口尺寸变化、切换图片后重新计算钳制范围；切换图片时偏移重置为居中。
6. 平移不改变缩放值，不触发 `zoom-changed`。

**验收标准**：

- AC-06.1 Given 图片放大至超出视口，When 向右拖动 100 px，Then 图像内容右移，且左边缘不进入视口内部。
- AC-06.2 Given 图片完全适应窗口且小于视口，When 拖动，Then 图像位置不变（保持居中）。
- AC-06.3 Given 已平移，When 切换图片，Then 新图片居中显示、偏移为 0。
- AC-06.4 Given 200×100 图片、800×600 视口、当前缩放 `1.0`（图像小于视口），When 在偏离中心的位置滚轮向上 1 格（缩放至 `1.2`，图像仍不大于视口），Then 图像保持居中、偏移为 0；居中优先于光标锚点。

### FR-07 适应窗口与原始大小

**描述**：`FIT` 与 100% 两种预设视图，以及双击切换。

**规则**：

1. `FIT`：缩放使整张图片完整可见，取 `min(viewport_w / image_w, viewport_h / image_h)`，并限制在 `[0.05, 32.0]`。
2. 默认**不放大**：当上述比例 > 1.0 时，`FIT` 使用 `1.0`（图片小于窗口时按 100% 居中显示）。该行为由 `allow_upscale` 控制，默认 `false`。
3. `ORIGINAL`：缩放固定为 `1.0`（一个图像像素对应一个逻辑像素，不考虑 HiDPI 设备缩放系数以外的额外换算）。
4. `FIT` 模式下窗口尺寸变化（含进入/退出全屏）必须自动重算缩放。
5. 双击：当前为 `FIT` 时切到 `ORIGINAL`，否则切到 `FIT`；以双击位置为锚点。
6. 快捷键 `0`/`F` 进入 `FIT`，`1` 进入 `ORIGINAL`。

**验收标准**：

- AC-07.1 Given 800×600 图片、1600×1200 视口，When 按 `F`，Then 缩放为 `1.0` 而非 `2.0`。
- AC-07.2 Given 4000×3000 图片、1000×800 视口，When 按 `F`，Then 缩放为 `0.25`（`min(1000/4000, 800/3000)`）。
- AC-07.3 Given `FIT`，When 调整窗口大小，Then 缩放自动更新且图片仍完整可见。
- AC-07.4 Given `ORIGINAL`，When 双击，Then 进入 `FIT`；再次双击，Then 回到 `ORIGINAL`。
- AC-07.5 Given `allow_upscale = true` 且图片小于视口，When 按 `F`，Then 缩放可大于 1.0（上限 32.0）。

### FR-08 全屏

**描述**：无干扰地全屏查看。

**规则**：

1. `F11` 进入/退出全屏；`Esc` 在全屏时退出全屏，非全屏时不执行动作。
2. 全屏时隐藏 `Adw.HeaderBar` 与状态条，仅保留图像画布；`Adw.Toast` 仍可用。
3. 退出全屏恢复进入前的控件可见性与窗口尺寸。
4. 全屏切换触发 `FIT` 重算（若当前为 `FIT`）。

**验收标准**：

- AC-08.1 Given 普通窗口，When 按 `F11`，Then 窗口进入全屏且 HeaderBar、状态条不可见。
- AC-08.2 Given 全屏，When 按 `Esc`，Then 退出全屏并恢复控件。
- AC-08.3 Given 全屏且 `FIT`，When 进入全屏，Then 图片重新适配新的视口尺寸。
- AC-08.4 Given 非全屏，When 按 `Esc`，Then 不退出应用、不改变窗口状态。

### FR-09 状态信息

**描述**：状态条中，文件名与 `i/N` 反映列表当前项，像素元数据反映最后一次成功加载的图片；正常显示时二者指向同一文件。

**规则**：

1. 内容依次为：文件名（basename）、序号 `i/N`、像素尺寸 `W×H`、文件大小、格式名（大写，如 `JPEG`、`PNG`）。
2. 像素尺寸与格式取自解码器报告的原始尺寸与格式名，不得使用缩放后的显示尺寸。
3. 文件大小按 1024 进制、保留一位小数（如 `2.4 MB`）；不足 1 KB 显示字节数（如 `512 B`）。
4. 无图片（空状态）时显示 `No image`，不显示 `0/0`。
5. 加载中可保留上一张的像素元数据，但不得把新文件的尺寸/大小/格式当作已加载结果；新图片成功显示后更新像素元数据。导航失败时按 FR-04 第 9 条：文件名与 `i/N` 已跟随新文件，像素元数据保持上一次成功值。
6. 状态条在窗口变窄时允许省略文件名中部（ellipsize），其余字段优先保留。

**验收标准**：

- AC-09.1 Given 3.2 MB 的 3840×2160 JPEG，When 显示，Then 状态条包含 `3840×2160`、`3.2 MB`、`JPEG` 与正确的 `i/N`。
- AC-09.2 Given 图片缩放至 50%，When 查看状态条，Then 尺寸仍为原始 `W×H`。
- AC-09.3 Given 空状态，When 查看状态条，Then 显示 `No image`。
- AC-09.4 Given 窗口宽度不足以显示全部字段，When 缩窄，Then 文件名被 ellipsize，序号/尺寸仍可见。

### FR-10 错误呈现

**描述**：所有运行期错误以非阻塞方式提示，应用保持可用。

**规则**：

1. 使用 `Adw.Toast`（经 `Adw.ToastOverlay`）呈现，默认 3 秒，可被下一条替换；不使用模态错误对话框。
2. 错误分类与文案：
   - `IO`：文件不存在、无权限、读取失败 → `Cannot read file: <name>`
   - `UNSUPPORTED_FORMAT`：扩展名/MIME 不受支持 → `Unsupported image format: <name>`
   - `DECODE`：解码失败或文件损坏 → `Failed to decode image: <name>`
   - `CANCELLED`：用户切换导致取消 → **不提示**
3. **打开失败**（`open_files`）：临时列表仅在成功后才提交；已有图片则列表索引、画布纹理、状态条全部保持上一次成功状态；无图片则进入空状态。
4. **导航失败**（`next` / `previous` 触发的加载失败，`IO` / `UNSUPPORTED_FORMAT` / `DECODE`）：索引保留在新位置，状态条的文件名与 `i/N` 跟随新文件；画布纹理与状态条的像素尺寸、文件大小、格式保留上一次成功加载的图片；显示一条对应 toast。`CANCELLED` 不提示。详见 FR-04 第 9 条。
5. 一次失败不得影响后续打开、导航、缩放等操作。
6. 错误文案中的 `<name>` 为文件 basename，不展示完整路径。
7. Wayland 守卫失败属于启动期致命错误，按 FR-11 输出到 `stderr`，不走 toast。

**验收标准**：

- AC-10.1 Given 损坏的 `bad.jpg`，When 打开，Then 出现 `Failed to decode image: bad.jpg` toast，进程存活，可继续打开其他文件。
- AC-10.2 Given 无读取权限的文件，When 打开，Then 出现 `Cannot read file` toast。
- AC-10.3 Given 图片 A 正在显示，When 打开损坏文件 B，Then 仍显示 A，列表与序号不变。
- AC-10.4 Given 快速连续切换 10 张图片，When 前几张解码被取消，Then 不出现 `CANCELLED` toast 风暴。
- AC-10.5 Given 任意错误序列，When 操作，Then 进程不崩溃、无 GTK 临界警告导致的 abort。

### FR-11 Wayland 守卫

**描述**：程序只允许在 Wayland 后端运行。

**规则**：

1. 在**任何 GTK 初始化之前**执行 `GLib.Environment.set_variable("GDK_BACKEND", "wayland", true)`。
2. 在 GTK 初始化之前检查 `WAYLAND_DISPLAY`：为空时立即向 `stderr` 输出明确错误（须包含 `ImageP requires a Wayland session`，并提示检查 `WAYLAND_DISPLAY` 与 `XDG_RUNTIME_DIR`），以退出码 `1` 结束，不进入 GTK 初始化。此处不依赖 libwayland 的 `wayland-0` 隐式回退，以避免在非 Wayland 会话中产生歧义。
3. GTK 启动后检查 `Gdk.Display.get_default()` 是否为 Wayland 显示对象（Vala 绑定：`Gdk.Wayland.Display`；C：`GdkWaylandDisplay`）；为 `null` 或非 Wayland 时按第 2 条同样的方式报错并以退出码 `1` 结束。
4. 检查失败时不得创建主窗口、不得弹出 GUI 错误框。
5. 检查通过后不得再修改 `GDK_BACKEND`。

**验收标准**：

- AC-11.1 Given 在 Wayland 会话中，When 启动，Then `Gdk.Display.get_default()` 为 `Gdk.Wayland.Display`（C：`GdkWaylandDisplay`），窗口正常显示。
- AC-11.2 Given 在 X11 会话中启动，When 进程初始化，Then `stderr` 出现明确错误且退出码为 `1`，无窗口出现。
- AC-11.3 Given 以 `GDK_BACKEND=x11` 外部环境启动，When 进程读取环境，Then 仍被强制为 `wayland`（程序覆盖外部值）。
- AC-11.4 Given 守卫通过，When 运行，Then 进程内 `GDK_BACKEND` 保持 `wayland`。
- AC-11.5 Given `WAYLAND_DISPLAY` 为空字符串，When 启动，Then 不进入 GTK 初始化，`stderr` 包含 `ImageP requires a Wayland session`，退出码为 `1`。

### FR-12 快捷键

**描述**：全部常用操作可通过键盘完成，绑定固定如下。

| 快捷键 | 动作 | 备注 |
| --- | --- | --- |
| `Ctrl+O` | 打开文件 | `win.open` |
| `→` / `Page_Down` | 下一张 | `win.next`，循环 |
| `←` / `Page_Up` | 上一张 | `win.previous`，循环 |
| `+` / `=` | 放大 | `win.zoom-in`，1.2 倍 |
| `-` | 缩小 | `win.zoom-out`，1/1.2 倍 |
| `1` | 原始大小（100%） | `win.zoom-original` |
| `0` / `F` | 适应窗口 | `win.zoom-fit` |
| `F11` | 全屏 | `win.fullscreen` |
| `Esc` | 退出全屏 | `win.leave-fullscreen`，非全屏时无动作 |
| `F1` | 快捷键帮助 | `app.shortcuts` |
| `Ctrl+Q` | 退出 | `app.quit` |

> 注：**按住 `Ctrl` 暂停动图、松开恢复**。该行为由 `Gtk.EventControllerKey` 监听修饰键状态实现，不是 `GtkShortcut` 加速键，也不消费按键，`Ctrl+O` / `Ctrl+Q` 等组合键不受影响（详见 FR-17）。

**规则**：

1. 快捷键通过 GTK 应用加速器 / 应用 action 绑定（GTK 内部仍由
   `Gtk.ShortcutController` 分发），不得依赖物理键码。
2. 无图片时，导航与缩放类快捷键为空操作，不报错。
3. 当前版本无文本输入控件，因此不需要处理"输入框内不拦截按键"的焦点豁免。

**验收标准**：

- AC-12.1 Given 窗口聚焦，When 依次按下表中每个快捷键，Then 触发对应动作，无未处理警告。
- AC-12.2 Given 空状态，When 按 `→`、`+`、`1`，Then 无崩溃、无错误 toast。
- AC-12.3 Given 全屏，When 按 `F11`，Then 退出全屏；再按 `F11`，Then 进入全屏。

### FR-13 单窗口与单实例

**描述**：同一时刻只存在一个窗口；重复启动将文件转发到已运行实例。

**规则**：

1. `ImageP.Application` 使用 `Gio.ApplicationFlags.HANDLES_OPEN`，并保证单实例（`GApplication` 默认行为）。
2. 第二次启动 `imagep b.jpg` 时，不创建新进程窗口，而是在已有窗口打开 `b.jpg`。
3. 已有窗口时不得创建第二个 `Adw.ApplicationWindow`。
4. 关闭唯一窗口即退出应用（当前版本无后台驻留）。

**验收标准**：

- AC-13.1 Given 应用已运行并显示 A，When 再次执行 `imagep b.jpg`，Then 同一窗口显示 B，窗口数量仍为 1。
- AC-13.2 Given 无窗口但进程存活（理论边界），When 收到 open 请求，Then 创建一个窗口。
- AC-13.3 Given 唯一窗口，When 关闭，Then 进程退出。

### FR-14 关于与快捷键帮助

**描述**：提供应用信息与快捷键参考。

**规则**：

1. `app.about` 展示应用名 `ImageP`、版本 `0.2.0`、App ID、GPL-3.0-or-later 许可证、简短描述；来源为编译期常量或 metainfo，不联网。
2. `app.shortcuts`（`F1`）展示 FR-12 的完整快捷键表；实现形式为应用内对话框/窗口即可。
3. 两者均为非模态或可关闭，关闭后不影响主窗口状态。

**验收标准**：

- AC-14.1 Given 主窗口，When 触发 `app.about`，Then 显示的信息与 `0.2.0`、GPL-3.0-or-later、`io.github.imagep.ImageP` 一致。
- AC-14.2 Given 主窗口，When 按 `F1`，Then 显示包含全部 11 组快捷键的帮助界面。
- AC-14.3 Given 帮助界面打开，When 关闭，Then 当前图片、缩放、全屏状态不变。

### FR-15 空状态

**描述**：无图片时提供明确、可操作的占位界面。

**规则**：

1. 空状态显示提示文案（如 `Open an image`）与"打开"入口；拖放仍可用。
2. 空状态下 HeaderBar 的上一张/下一张/缩放控件为禁用态（insensitive）。
3. 空状态不显示伪造的尺寸、格式、序号信息。

**验收标准**：

- AC-15.1 Given 无参数启动，When 查看窗口，Then 显示空状态与可用打开入口，导航/缩放控件禁用。
- AC-15.2 Given 空状态，When 打开有效图片，Then 空状态消失，控件恢复可用。

### FR-16 双语界面（国际化）

**描述**：界面支持英语（源语言）与简体中文（`zh_CN`），默认跟随系统 locale。

**规则**：

1. `main()` 在 GTK/GDK 初始化前调用 `Intl.setlocale(LocaleCategory.ALL, "")`、`Intl.bindtextdomain("imagep", localedir)` 与 `Intl.textdomain("imagep")`；`localedir` 由构建系统按安装前缀生成。
2. 所有用户可见文案——HeaderBar 按钮 tooltip、主菜单、空状态、状态条 “No image”、错误 toast、文件对话框标题与过滤器名、About 窗口、快捷键窗口——必须经 `_()` 提取到 gettext。日志、debug 输出与面向开发者的错误细节不翻译。
3. 构建使用 Meson `i18n.gettext('imagep', preset: 'glib')`；`po/POTFILES.in` 列出含 UI 文案的源文件，`po/LINGUAS` 声明语言，编译后的 `.mo` 安装到 `<localedir>/<lang>/LC_MESSAGES/imagep.mo`。
4. 当前必须提供完整的 `po/zh_CN.po`：无 fuzzy、无未翻译条目，`%s` 等格式占位符与原文一致，PO 头含 `Language: zh_CN` 与完整 `Plural-Forms`。
5. locale 不可用或未安装对应 `.mo` 时回退到英文源字符串，不得崩溃或拒绝启动。

**验收标准**：

- AC-16.1 Given 系统存在 `zh_CN.UTF-8` locale 且已安装 `.mo`，When 以 `LANG=zh_CN.UTF-8` 启动，Then HeaderBar tooltip、主菜单、空状态、状态条 `无图片`、About 与快捷键窗口均为简体中文。
- AC-16.2 Given 以 `LANG=en_US.UTF-8`（或 `C.UTF-8`）启动，When 查看同一组界面，Then 全部文案为英文源字符串。
- AC-16.3 Given 中文 locale，When 分别打开不存在文件、不支持格式的文件与目录，Then toast 文案为「无法读取文件：%s」（不存在文件与目录）或「不支持的图片格式：%s」（不支持格式），进程不崩溃。
- AC-16.4 Given 任意 locale，When 执行 `msgfmt --check --check-format po/zh_CN.po`，Then 退出码为 0，且 `msgattrib --untranslated` 无输出、PO 中无 `fuzzy` 标记。

### FR-17 动图播放

**描述**：播放 GIF、动画 WebP、动画 AVIF、APNG 等动图；按住 `Ctrl` 暂停，松开恢复。

**规则**：

1. **后端**：动画播放使用 glycin 帧 API（`Gly.Loader` / `Gly.Image` / `Gly.Frame`，纹理经 `GlyGtk4.frame_get_texture` 零拷贝取得），构建依赖为 **`glycin-2` + `glycin-gtk4-2`** 两个 pkg-config 模块（后者 deps 不含前者），由 Meson auto 探测；**不使用**已弃用的 `GdkPixbufAnimation`。任一依赖缺失时动图降级为静态首帧（现有 `Gdk.PixbufLoader` 路径），构建与运行均不失败。
2. **路径分流**：具备动画能力的格式（gif/webp/avif/apng）走 glycin 单遍加载，一次获得首帧与动画句柄，避免探测/解码两遍；静态格式（png/jpeg/tiff 等）保持现有 `Gdk.PixbufLoader` 路径，行为与性能不变。无 glycin 构建中全部走静态路径。
3. **静态判定**：glycin 约定首帧 `delay_us == 0` 表示静态图，非零才是动图。`ImageLoader` 以首帧延迟判定：`delay_us == 0` → `is_animated = false`、`animation = null`，**绝不再请求下一帧**（单帧 GIF 的第二次 `next_frame()` 会报 `FAILED` 而非 `NO_MORE_FRAMES`）；`delay_us > 0` 才创建可播放的 `Animation`。
4. **播放与循环**：打开动图后自动播放。glycin **没有读取文件 loop 次数的 API**，`next_frame()` 在末帧后自动回到首帧，因此所有动图**一律无限循环**，忽略文件声明的 loop count（这是 glycin 的已知限制，不视为缺陷）。每帧显示时长取该帧 `delay_us`；glycin 不做下限钳制（1cs GIF 返回 10000µs），播放侧钳制**下限 20ms**（常量，防止 100fps 级动图解码跟不上造成持续漂移）。
5. **暂停**：按住 `Ctrl` 冻结当前帧，松开后从当前帧继续（按当前帧 `delay_us` 重新计时，不追赶错过的帧）。暂停只停止定时器并保留已预取的下一帧，**绝不取消 glycin 帧请求**（见第 7 条）。该行为由 `Gtk.EventControllerKey` 实现，不是应用加速键，**不消费按键**，因此 `Ctrl+O`、`Ctrl+Q` 等组合键仍照常工作。静态图无效果。
6. **预取与交互状态**：显示当前帧时允许预取**至多下一帧**（同一时刻一个在途帧请求），用于消除"定时 + 解码"造成的漂移；播放期间至多驻留当前帧纹理 + 该预取帧，禁止更多预取或历史帧缓存。帧替换只更新纹理，`zoom`、`pan`、`zoom_mode` 保持不变，旧帧纹理及时释放。播放期间缩放、平移、全屏均正常。
7. **生命周期与取消**：打开新图、导航或关闭窗口时停止帧调度并**丢弃迟到帧**，但**不取消**在途 glycin 帧请求——实测对 `next_frame_async()` 传入的 `GCancellable` 取消一次会使该 `Gly.Image` 永久报废（后续全部 `FAILED`），且同一 `Image` 并发帧请求会导致 glycin Rust 侧 panic/abort。`Gly.Loader` 只能使用一次，每次打开都新建，不复用。旧动画的迟到帧或错误不得覆盖新图。
8. **错误**：glycin 错误归一化为 `ImageP.LoaderError`：`FAILED` → `DECODE`、`UNKNOWN_IMAGE_FORMAT` → `UNSUPPORTED_FORMAT`、IO 类（如 `g-io-error-quark`）→ `IO`。帧解码失败按 FR-10 以 toast 呈现（`Failed to decode animation frame: <name>`，文案经 FR-16 的 `_()` 提取），停在上一有效帧，不崩溃；后续导航/打开不受影响。
9. **范围**：不提供按文件 loop 次数播放、动画编辑、逐帧步进、单帧导出、播放速度控制（见第 4 节）。

**验收标准**：

- AC-17.1 Given glycin 构建、2 帧 GIF（每帧 `delay_us = 100000`），When 打开，Then 图片自动在两帧间交替，约每 100ms 一帧，且到末帧后自动回到首帧持续循环。
- AC-17.2 Given 动图正在播放，When 按住 `Ctrl`，Then 画面冻结在当前帧且定时器停止（已有预取帧保留，帧请求不受影响）；When 松开 `Ctrl`，Then 从当前帧恢复播放。
- AC-17.3 Given 动图 A 正在播放，When 按 `→` 导航到静态图 B，Then A 的帧循环立即停止，B 正常显示，且无 A 的旧帧在 B 上闪现。
- AC-17.4 Given 动图正在播放，When 缩放到 200% 并拖动平移，Then 后续帧继续替换，缩放值与平移偏移保持不变。
- AC-17.5 Given 未启用 glycin 的构建，When 打开 GIF，Then 显示静态首帧，无崩溃、无 toast，导航与缩放正常。
- AC-17.6 Given 任意动图，When 播放到最后一帧，Then 自动回到首帧继续播放（无限循环；glycin 无 loop count API）。
- AC-17.7 Given 动图某帧数据损坏，When 播放到该帧，Then 出现帧解码失败 toast，画面停在上一有效帧，进程存活。
- AC-17.8 Given 单帧 GIF（首帧 `delay_us == 0`），When 打开，Then 按静态图显示首帧，`is_animated == false`，不再请求第二帧、无 toast。
- AC-17.9 Given 1cs GIF（`delay_us = 10000`），When 播放，Then 每帧实际间隔不小于 20ms（播放侧延迟钳制），不出现解码跟不上导致的持续漂移。

## 3. 非功能需求（NFR）

### NFR-01 启动性能

冷启动（进程创建到首帧可交互）**目标值 < 500 ms**。测量环境：CachyOS、SSD、niri Wayland、无调试器、Release 构建；取 10 次中位数。启动路径不得同步枚举目录、不得同步解码、不得阻塞等待网络。

### NFR-02 打开延迟

典型 4K JPEG（3840×2160，≤5 MB，本地 SSD）从触发打开到首帧绘制完成 **< 1 s**（P90）。解码必须在工作线程完成，主线程仅执行纹理上传与绘制。

### NFR-03 空闲开销

无用户操作、无加载任务且**未播放动图**时，CPU 占用 **≈ 0**：静态图不得有周期性定时器轮询、常驻动画或后台目录扫描。动图播放期间，CPU 仅用于帧解码/纹理上传、至多一帧的预取与按 `delay_us` 的定时调度，不得忙轮询。以 60 秒非动图空闲区间的平均 CPU < 1%（单核）判定。

### NFR-04 内存

1. 静态图任一时刻仅保留**当前一张**全分辨率 `Gdk.Texture`。动图播放期间至多保留**当前帧纹理 + 一个在途预取帧（下一帧）**；不保留历史帧，不进行超过一帧的预取。切换图片后当前纹理与预取帧必须释放（无历史缓存、无缩略图缓存）。
2. 稳态内存：静态图约为 `4 × W × H` 字节（纹理）加固定 UI 开销；动图播放峰值约为两帧像素加固定 UI 开销。内存不得随浏览张数或动画帧数线性增长。
3. 解码临时缓冲在纹理创建后释放；禁止超过一帧的预取以及任何历史帧纹理缓存。
4. 超大图（例如 > 200 MP）允许因内存不足而失败：必须按 FR-10 提示并保持进程存活，不得 OOM 崩溃。

### NFR-05 健壮性

1. 对任意文件内容（空文件、截断文件、伪造扩展名、超大尺寸头）均不得崩溃。
2. 图片加载/解码类错误映射到 `ImageP.LoaderError` 四类之一，并按 FR-10 呈现；目录枚举错误按 `ImageList` 的 `GLib.IOError` 契约降级处理。
3. 取消操作是常态路径：切换图片、关闭窗口必须取消在途静态解码；动图帧请求**不取消**，只停止调度并丢弃迟到帧（见 FR-17）。取消不得产生 use-after-free 或重复回调。

### NFR-06 响应性

主线程单次阻塞工作 **< 16 ms**；解码、目录 IO 不得在主线程执行。目录枚举使用 Gio 异步 API，回调中仅做过滤与排序（O(n log n)，n 为目录文件数）。

### NFR-07 可维护性

1. 模块边界与 [ARCHITECTURE.md](ARCHITECTURE.md) 的公开契约一致；跨模块只通过公开 API 交互。
2. 每个类单一职责；单文件原则上不超过 500 行。
3. 不使用 libgee（以 GLib 容器与 Vala 原生泛型替代）。
4. 项目自身代码通过 vala-lint 检查（规则见 `docs/CODING_STYLE.md`）。
5. 不引入 Blueprint / `.ui` 模板；UI 全部由 Vala 代码构建。

### NFR-08 平台约束

1. 仅支持 Linux + Wayland；X11、macOS、Windows 明确不支持。
2. 启动必须执行 FR-11 守卫；不得提供绕过守卫的编译选项或环境变量开关。
3. 不依赖 X11 专有 API、`XWayland` 或 GTK 的 X11 后端。

### NFR-09 构建与依赖

1. 依赖下限：glib/gio/gobject ≥ 2.76、gtk4 ≥ 4.12、libadwaita-1 ≥ 1.4、valac ≥ 0.56、meson ≥ 1.0；构建期另需 gettext（`xgettext`/`msgfmt`，由 Meson i18n 模块调用）。动图播放另需**可选**的 `glycin-2` 与 `glycin-gtk4-2`（两个 pkg-config 模块，后者 deps 不含前者），由 Meson auto 探测。
2. `meson setup build && ninja -C build` 在干净环境中一次成功，项目代码零编译警告；缺少任一 glycin 模块时必须仍能成功构建并降级为静态首帧。
3. 不引入除上述依赖外的库：gdk-pixbuf 随 GTK 提供；gettext 运行时由 libc 提供；启用 glycin 构建时，`glycin-2` / `glycin-gtk4-2` 为唯一新增的可选运行时依赖，不得成为构建或启动的硬依赖。

### NFR-10 可测试性

1. `meson test -C build` 在无显示服务器（无 `WAYLAND_DISPLAY`）环境可运行并通过。
2. `ImageList` 的排序/过滤/循环导航、`ImageLoader` 的错误路径必须有自动化单元测试覆盖。
3. 涉及渲染、手势、Wayland 守卫的行为采用人工检查清单（见 `docs/TESTING.md`）。

### NFR-11 安装与打包

1. 通过 meson 安装：可执行文件到 `bindir`、desktop 到 `datadir/applications`、metainfo 到 `datadir/metainfo`、SVG 到 `datadir/icons/hicolor/scalable/apps`、翻译到 `localedir/<lang>/LC_MESSAGES`。
2. desktop 文件声明 `image/png;image/apng;image/jpeg;image/gif;image/bmp;image/webp;image/tiff;image/x-icon;image/vnd.microsoft.icon;image/avif;image/heic;image/heif;image/jxl;image/svg+xml;image/svg+xml-compressed;image/x-qoi;image/qoi;image/x-exr;image/x-dds;` 等 MIME 关联，并以 `io.github.imagep.ImageP` 作为启动 ID。
3. metainfo 通过 `appstreamcli validate`（工具可用时）；图标文件名与 App ID 一致。

### NFR-12 可访问性

1. 所有功能均可用键盘完成（FR-12）。
2. 图标按钮提供 accessible label 与 tooltip；状态条文本可被屏幕阅读器读取。
3. 对比度遵循 libadwaita 默认主题，不自定义破坏可读性的颜色。

## 4. 范围外（Out of Scope）

以下条目在 0.2.0 明确不实现，且不因实现便利而顺带引入：

| 类别 | 条目 |
| --- | --- |
| 编辑 | 裁剪、旋转、翻转、调色、滤镜、标注、批处理、另存为 |
| 浏览 | 缩略图墙、网格视图、文件管理器、标签、收藏、最近文件 |
| 播放 | 幻灯片、幻灯片自动切换、过渡动画；按文件 loop 次数播放（glycin 无 API）、动画编辑、逐帧步进、单帧导出、播放速度控制 |
| 元数据 | EXIF 面板、GPS、直方图、ICC 色彩管理 |
| 格式 | RAW（CR2/NEF/DNG 等）、JPEG 2000（JP2）、HDR |
| 平台 | X11、Wayland 以外的后端、Windows、macOS、移动端 |
| 集成 | 打印、分享、上传、设为壁纸、外部编辑器调用 |
| 系统 | 目录实时监控（inotify）、多窗口、多显示器专属布局、会话恢复 |
| 其他 | 插件系统、脚本接口、图像比较 |

## 5. 术语表

| 术语 | 含义 |
| --- | --- |
| 纹理（Texture） | `Gdk.Texture`，GPU 可用的解码后图像数据；ImageP 每时刻仅持有当前一帧 |
| FIT | 适应窗口模式：完整显示整图，默认不放大超过 100% |
| ORIGINAL | 原始大小模式：缩放固定 1.0 |
| FREE | 自由缩放模式：由用户手势/快捷键决定的任意缩放值 |
| 锚点（anchor） | 缩放前后保持位置不变的图像坐标，通常为光标或手势中心 |
| 视口（viewport） | `ImageView` 可用于绘制图像的区域（扣除内边距） |
| 兄弟文件 | 与当前文件同处一个直接父目录的普通文件 |
| 自然排序 | 将文件名中的连续数字段按数值比较的排序方式 |
| 循环导航 | 末张的"下一张"回到首张、首张的"上一张"到末张 |
| toast | `Adw.Toast`，窗口底部短暂出现的非阻塞提示 |
| 受支持格式 | 静态格式取 `Gdk.Pixbuf.get_formats()` 的运行时枚举；启用 glycin 时再叠加 glycin 的动画格式能力（含 APNG），见 2.1 节 |
| 动图（animated image） | 含多帧与时间信息的图片（GIF、动画 WebP/AVIF、APNG 等）；启用 glycin 时由帧 API 播放 |
| 帧（Frame） | 动图的一次显示单元；`ImageP.Frame` 携带 `Gdk.Texture` 与 `delay_us` |
| 帧延迟（delay_us） | 当前帧应显示的微秒数，取自 glycin；播放时钳制下限 20ms，**0 表示静态图**（不创建 Animation） |
| glycin | 可选的图片加载/帧解码库（`glycin-2` + `glycin-gtk4-2`）；本项目仅用其动图帧流，静态图仍走 gdk-pixbuf |
| 活动窗口 | 当前唯一的主窗口；Application 的 action 均转发给它 |

## 6. 需求追溯

| FR | 主要模块 | 验证方式 |
| --- | --- | --- |
| FR-01 / FR-02 / FR-03 | `Application`、`Window`、`ImageList` | 人工 + 集成 |
| FR-04 | `ImageList` | 单元测试（排序/过滤/循环） |
| FR-05 / FR-06 / FR-07 / FR-08 | `ImageView`、`Window` | 人工检查清单 |
| FR-09 | `Window`、`ImageLoader` | 人工 + 单元（元数据） |
| FR-10 | `Window`、`ImageLoader` | 单元（错误域）+ 人工 |
| FR-11 | `main`、`Application` | 人工（Wayland/X11 会话对照） |
| FR-12 / FR-14 | `Window`、`Application` | 人工 |
| FR-13 | `Application` | 人工 |
| FR-15 | `Window`、`ImageView` | 人工 |
| FR-16 | `main`、`Application`、`Window`、`po/` | 人工（中英对照）+ `msgfmt` 校验 |
| FR-17 | `ImageLoader`、`Animation`、`ImageView`、`Window` | 人工（glycin / 无 glycin 两种构建；暂停、导航、缩放、无限循环）+ 可选单元（延迟钳制/串行帧请求） |
| NFR-01…04 | 全体 | 基准测量 |
| NFR-05…06 | `ImageLoader`、`ImageList` | 单元 + 人工压力 |
| NFR-07…12 | 构建与打包 | CI / vala-lint / appstreamcli |