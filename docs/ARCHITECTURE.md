# ImageP 架构设计（ARCHITECTURE）

- 文档版本：1.0（对应应用版本 0.1.0）
- 状态：接口契约基线（Interface Contract Baseline）
- 关联文档：[SPEC.md](SPEC.md)、[RESEARCH.md](RESEARCH.md)

本文档定义 ImageP v0.1 的模块边界、公开 API 契约、数据流、线程模型与平台策略。**第 4 节的 Vala 签名是并行开发的接口契约**：各模块可以独立实现与联调，实现细节（私有字段、辅助方法、内部重构）可在不破坏契约的前提下调整；任何公开签名、信号语义、错误域或线程约定的变更，必须先修订本文档。

## 1. 设计原则

1. **窄范围**：只实现 `SPEC.md` 中的 FR；不为"将来可能"预留抽象层。
2. **单一数据源**：当前图片路径由 `ImageList` 持有，当前像素由 `ImageView` 持有，二者不重复缓存。
3. **主线程只做 UI**：解码在工作线程；主线程不做文件 IO 与像素运算。
4. **失败可恢复**：错误转为 `LoaderError` 或 toast，绝不 `assert` 用户输入。
5. **契约稳定**：跨模块只依赖第 4 节的公开 API，不访问对方私有成员。

## 2. 总览

```mermaid
flowchart TD
    main["main.vala<br/>Wayland 守卫 + 入口"]
    app["ImageP.Application<br/>Adw.Application"]
    win["ImageP.Window<br/>Adw.ApplicationWindow"]
    view["ImageP.ImageView<br/>Gtk.Widget"]
    list["ImageP.ImageList<br/>GLib.Object"]
    loader["ImageP.ImageLoader<br/>GLib.Object"]
    fs["文件系统"]
    gdk["Gdk.Pixbuf / Gdk.Texture"]

    main --> app
    app -->|"open(files) / actions"| win
    win -->|"持有并驱动"| list
    win -->|"请求解码"| loader
    win -->|"设置 texture / zoom"| view
    list -->|"异步枚举"| fs
    loader -->|"工作线程解码"| fs
    loader --> gdk
    view -->|"snapshot 绘制"| gdk
```

依赖方向严格单向：`main → Application → Window → {ImageList, ImageLoader, ImageView}`。`ImageList`、`ImageLoader`、`ImageView` 互不依赖，也不反向依赖 `Window` / `Application`。

## 3. 模块职责

| 文件 | 类型 | 职责 | 明确不负责 |
| --- | --- | --- | --- |
| `src/main.vala` | 入口 | 初始化 gettext/locale；设置 `GDK_BACKEND`；创建 `ImageP.Application`；`run(args)` | 任何 UI、文件解析 |
| `src/i18n.vala` | gettext 辅助 | 定义 `GETTEXT_PACKAGE` 与 `_()`（`GLib.dgettext`），供全部 UI 文案使用 | 翻译内容本身（位于 `po/`） |
| `src/application.vala` | `ImageP.Application : Adw.Application` | 单实例、单窗口；注册 `win.*` / `app.*` actions；`HANDLES_OPEN`；把 CLI/二次启动文件转给窗口 | 解码、导航算法、绘制 |
| `src/window.vala` | `ImageP.Window : Adw.ApplicationWindow` | 组装 HeaderBar/画布/状态条；协调 List→Loader→View；拖放、快捷键、全屏、toast | 像素解码、排序算法、缩放数学 |
| `src/image-view.vala` | `ImageP.ImageView : Gtk.Widget` | 纹理绘制、缩放/平移状态机、手势、`snapshot()` | 文件 IO、列表、错误文案 |
| `src/image-loader.vala` | `ImageP.ImageLoader : GLib.Object` | 异步解码、格式/尺寸/大小元数据、取消、`LoaderError` | 缓存策略、UI 提示 |
| `src/image-list.vala` | `ImageP.ImageList : GLib.Object` | 同目录枚举、过滤、自然排序、循环导航 | 解码、目录监控 |

### 3.1 窗口控件树

```text
Adw.ApplicationWindow (ImageP.Window)
└── Adw.ToastOverlay
    └── Adw.ToolbarView
        ├── [top]    Adw.HeaderBar
        │             ├── Gtk.Button 打开 (win.open)
        │             ├── Gtk.Button 上一张 (win.previous)
        │             ├── Gtk.Button 下一张 (win.next)
        │             ├── Gtk.Button 缩小 (win.zoom-out)
        │             ├── Gtk.Button 放大 (win.zoom-in)
        │             ├── Gtk.Button 适应窗口 (win.zoom-fit)
        │             ├── Gtk.Button 原始大小 (win.zoom-original)
        │             └── Gtk.MenuButton 主菜单
        │                   ├── 全屏 (win.fullscreen)
        │                   ├── 快捷键 (app.shortcuts)
        │                   ├── 关于 (app.about)
        │                   └── 退出 (app.quit)
        ├── [content] ImageP.ImageView
        └── [bottom]  状态条 Gtk.Box（文件名 / i/N / W×H / 大小 / 格式）
```

`Adw.ToastOverlay` 必须包裹 `Adw.ToolbarView` 整体，保证 toast 覆盖在画布与状态条之上；`Gtk.DropTarget` 挂在 `Adw.ToolbarView` 的 content 区域（窗口级亦可）。

### 3.2 Action 表

| Action | 处理者 | 触发源 |
| --- | --- | --- |
| `win.open` | Window | `Ctrl+O`、HeaderBar 打开按钮 |
| `win.next` | Window | `→`、`Page_Down`、HeaderBar |
| `win.previous` | Window | `←`、`Page_Up`、HeaderBar |
| `win.zoom-in` | Window → ImageView | `+` / `=`、HeaderBar |
| `win.zoom-out` | Window → ImageView | `-`、HeaderBar |
| `win.zoom-fit` | Window → ImageView | `0` / `F`、HeaderBar |
| `win.zoom-original` | Window → ImageView | `1`、HeaderBar |
| `win.fullscreen` | Window | `F11` |
| `win.leave-fullscreen` | Window | `Esc`（非全屏时为空操作） |
| `app.quit` | Application | `Ctrl+Q`、菜单 |
| `app.about` | Application | 菜单 |
| `app.shortcuts` | Application | `F1`、菜单 |

`Application` 不直接调用 `ImageView`；`win.*` action 一律由活动窗口实现并转发给子模块。

## 4. 公开 API 契约（Vala 签名草案）

> 约定：`ImageP` 命名空间；属性均为可读，除注明 `private set` 外可由所属对象内部写入；`async` 方法的回调均在主线程上下文恢复。**实现可在不破坏以下签名与语义的前提下微调。**
>
> 验证状态：第 4 节签名已用空实现骨架在 valac 0.56.19 + GTK 4.24.2 + libadwaita 1.10.0 上编译通过（2026-12），包括 `Gdk.Wayland.Display` 判定所需的 `--pkg=gtk4-wayland --pkg=wayland-client`。

### 4.1 `src/main.vala`

```vala
int main (string[] args);
```

职责：在任何 GTK 调用前设置 `GDK_BACKEND=wayland`，创建 `ImageP.Application`，返回 `app.run (args)` 的退出码。不得解析图片、不得创建窗口。

### 4.2 `src/application.vala`

```vala
namespace ImageP {

    public class Application : Adw.Application {

        public Application ();

        /* 当前唯一主窗口；不存在时为 null。 */
        public ImageP.Window? window { get; private set; }

        protected override void startup ();
        protected override void activate ();

        /* Gio.ApplicationFlags.HANDLES_OPEN：CLI 与二次启动的文件入口。 */
        protected override void open (GLib.File[] files, string hint);

        /* 确保窗口存在并返回；不存在则创建并 present。 */
        public ImageP.Window ensure_window ();

        /* 将文件转发给唯一窗口；空数组时仅确保窗口存在。 */
        public void open_files (GLib.File[] files);
    }
}
```

语义要求：

- `startup()` 先 `base.startup()`，随后执行 Wayland 显示类型校验（见第 7 节），再注册 `app.quit` / `app.about` / `app.shortcuts`。
- 全部 action 名称由 `Application` 的 action 表统一定义（3.2 节）。`app.*` 注册在 Application 上；`win.*` 在 `ensure_window()` 创建窗口后安装到窗口的 action map（前缀 `win.`），处理逻辑由 Window 提供。快捷键在 `startup()` 中通过 `Gtk.Application.set_accels_for_action()` 统一注册，由 GTK 随窗口生命周期管理其内部 shortcut controller；不得手工向 `GtkWindow` 添加快捷键控制器。
- `activate()` 只确保窗口存在；不重复创建。
- `open()` 忽略 `hint`，把 `files` 交给 `open_files()`；空数组等价于 `activate()`。
- 第二个进程启动时由 `GApplication` 单实例机制转发到主进程，`open()` 在已有窗口上调用 `Window.open_files()`。

### 4.3 `src/window.vala`

```vala
namespace ImageP {

    public class Window : Adw.ApplicationWindow {

        public Window (ImageP.Application app);

        public ImageP.ImageList image_list { get; }
        public ImageP.ImageLoader image_loader { get; }
        public ImageP.ImageView image_view { get; }

        /* 打开文件集合：取第一个文件，重建列表并加载。 */
        public void open_files (GLib.File[] files);

        /* 以 toast 呈现非致命错误；空字符串忽略。 */
        public void show_error (string message);

        /* 由 Application 转发或快捷键触发；无图片时为空操作。 */
        public void next_image ();
        public void previous_image ();
    }
}
```

语义要求：

- 构造时完成控件树（3.1）与 action 注册，但不加载任何图片。
- `open_files()` 取消上一次 `GCancellable`，调用 `ImageList.open()`，随后对 `current_file` 发起 `ImageLoader.load()`；只处理第一个文件。
- 每次加载使用**新的** `GLib.Cancellable`；旧结果即使到达也因取消被丢弃。
- 状态条更新必须来自 `LoadResult` 的原始宽高/格式/字节数，不得使用 `ImageView` 的缩放值。
- 加载失败按失败类型区分：**打开失败**（`open_files`）保留上一次成功的列表索引、纹理与状态条；**导航失败**（`next`/`previous`）保留索引前进与新文件名，仅纹理与像素元数据保留上一次成功值（`SPEC.md` FR-04 第 9 条、FR-10）。`CANCELLED` 静默。
- `next_image()` / `previous_image()` 调用 `ImageList.next()/previous()`，若返回 `true` 则加载新 `current_file`。

### 4.4 `src/image-view.vala`

```vala
namespace ImageP {

    public enum ZoomMode {
        FIT,        /* 适应窗口，默认不放大超过 100% */
        ORIGINAL,   /* 固定 1.0 */
        FREE        /* 用户自由缩放 */
    }

    public class ImageView : Gtk.Widget {

        public ImageView ();

        /* 缩放硬边界，与 SPEC FR-05 一致。 */
        public const double MIN_ZOOM = 0.05;
        public const double MAX_ZOOM = 32.0;

        /* 当前纹理；null 表示空状态。赋值不改变 zoom（同步阶段仅重置平移
         * 并 queue_resize()；FIT 重算发生在随后的 size_allocate()）。 */
        public Gdk.Texture? texture { get; set; }

        /* 有效范围 [0.05, 32.0]；setter 负责钳制。 */
        public double zoom { get; set; }

        /* setter：FIT 立即重算；ORIGINAL 置 1.0；FREE 保持当前值。 */
        public ImageP.ZoomMode zoom_mode { get; set; }

        /* FIT 时是否允许放大超过 1.0；默认 false。 */
        public bool allow_upscale { get; set; default = false; }

        /* 当前是否存在可绘制纹理。 */
        public bool has_image { get; }

        /* 缩放生效后发出；参数为钳制后的最终值。 */
        public signal void zoom_changed (double zoom);

        /* 相对当前值缩放：in ×1.2，out ÷1.2；锚点为视口中心。 */
        public void zoom_in ();
        public void zoom_out ();

        /* 切换到 FIT / ORIGINAL。 */
        public void zoom_fit ();
        public void zoom_original ();

        /* 以视口坐标 (x, y) 为锚点设置绝对缩放；用于滚轮/捏合。 */
        public void set_zoom_at (double zoom, double x, double y);

        /* 平移偏移（图像坐标到视口坐标的位移），供测试/调试读取。 */
        public double pan_x { get; }
        public double pan_y { get; }

        /* GTK 虚函数。 */
        public override void snapshot (Gtk.Snapshot snapshot);
        public override void measure (Gtk.Orientation orientation,
                                      int for_size,
                                      out int minimum,
                                      out int natural,
                                      out int minimum_baseline,
                                      out int natural_baseline);
        public override void size_allocate (int width, int height, int baseline);
    }
}
```

语义要求：

- `snapshot()` 使用 `Gsk.Transform`（平移 + 缩放）绘制 `Gdk.Texture`；纹理为 `null` 时不绘制图像（空状态由 `Window` 叠加提示或 `ImageView` 自绘占位，二者择一，不得同时绘制）。
- `texture` 赋值是同步操作：仅更新纹理、把平移偏移重置为居中并调用 `queue_resize()`；**不在该调用内改写 `zoom`**。若当前 `zoom_mode` 为 `FIT`，缩放重算发生在随后由重排触发的 `size_allocate()` 中，并在该次重算后发出 `zoom_changed`；因此在赋值与重排之间，`zoom` 仍是旧值。`zoom_mode` 本身不因赋值而改变。
- 缩放锚点数学：设锚点图像坐标 `p`，缩放前 `screen = p * z0 + pan`，缩放后要求 `screen` 不变，则 `pan' = screen - p * z1`。该不变式仅对缩放后仍大于视口的轴生效；不大于视口的轴按 FR-06 居中，见 `SPEC.md` FR-05 第 8 条。
- 平移钳制规则见 `SPEC.md` FR-06；`pan_x/pan_y` 仅暴露只读值，写入只能通过手势与内部重算。
- `zoom_mode` 与 `zoom` 的写入顺序必须保证 `zoom_changed` 只发出一次；`set_zoom_at()` 会隐式把模式置为 `FREE`（`zoom_fit()` / `zoom_original()` 除外）。
- 手势：`Gtk.GestureDrag`（平移）、`Gtk.GestureZoom`（捏合）、`Gtk.EventControllerScroll`（滚轮，1.2 倍步进）、双击（`Gtk.GestureClick`，FIT ↔ ORIGINAL）。
- 窗口尺寸变化：在 `size_allocate()` 后若模式为 `FIT`，重算缩放并钳制平移；不得在 `measure()` 中产生副作用。

### 4.5 `src/image-loader.vala`

```vala
namespace ImageP {

    public errordomain LoaderError {
        IO,                 /* 文件不存在、无权限、读取失败 */
        UNSUPPORTED_FORMAT, /* 扩展名/MIME 不在受支持集合 */
        DECODE,             /* 解码器拒绝或数据损坏 */
        CANCELLED           /* 调用方取消；不得向用户提示。受 Vala async/GTask
                             * 机制影响，也可能以 GLib.IOError.CANCELLED 到达 */
    }

    public class LoadResult : GLib.Object {
        public Gdk.Texture texture { get; }
        public int width { get; }        /* 原始像素宽 */
        public int height { get; }       /* 原始像素高 */
        public string format_name { get; } /* 如 "jpeg"、"png" */
        public int64 file_size { get; }  /* 文件字节数 */
    }

    public class ImageLoader : GLib.Object {

        public ImageLoader ();

        /* 异步解码。成功返回 LoadResult；除取消可能以 GLib.IOError.CANCELLED
         * 透传外，所有失败（含 IO）均归一化为 LoaderError。
         * 该方法从主线程调用，结果在主线程交付。 */
        public async ImageP.LoadResult load (GLib.File file,
                                             GLib.Cancellable? cancellable = null)
                                             throws ImageP.LoaderError;

        /* 取消当前在途请求；无在途请求时为空操作。 */
        public void cancel ();

        /* 运行时格式探测：委托 Gdk.Pixbuf.get_formats()。 */
        public static bool is_supported (GLib.File file);

        /* 受支持 MIME 列表，用于文件对话框过滤器与拖放校验。 */
        public static string[] supported_mime_types ();
    }
}
```

语义要求：

- `load()` 的同步段只做参数校验与请求入队；解码与元数据读取在工作线程完成。工作线程产出 `Gdk.Pixbuf` 后，由主线程用 `Gdk.MemoryTexture` 包装为 `Gdk.Texture`：像素字节 + `rowstride` + 格式（按通道数取 `Gdk.MemoryFormat.R8G8B8` 或 `R8G8B8A8`，alpha 为非预乘的直通值）。像素字节的生命周期由 `GLib.Bytes` 保证覆盖 `Gdk.Texture`：可复制为独立缓冲，也可用 `GLib.Bytes.new_with_owner` 通过 owner/free-func 持有 `Gdk.Pixbuf` 引用（GBytes 存活到 Texture 释放即可），**无需强制独立缓冲复制**。**禁用 `Gdk.Texture` 的旧 `Gdk.Pixbuf` 构造入口**（自 GTK 4.20 起弃用）；纹理只在主线程创建。
- 同一 `ImageLoader` 实例内部**串行**处理请求（最多一个解码线程、一个解码缓冲）。新请求到达时：取消旧 `Cancellable` → 标记旧请求代号失效 → 旧解码返回后丢弃结果 → 启动新请求。单次 `Gdk.Pixbuf.from_file` 或 `Gdk.PixbufLoader` 的 `write`/`close` 调用不可中断，因此取消的语义是"结果丢弃"，等待上限为一次解码耗时；UI 不阻塞。
- 格式/尺寸探测允许两条等价路径：`Gdk.Pixbuf.get_file_info()` + `Gdk.Pixbuf.from_file()` 的两遍路径；或 `Gdk.PixbufLoader` 流式 `write()` / `close()` 的单遍路径，同时完成探测与解码。两条路径产出的 `LoadResult` 语义相同；`UNSUPPORTED_FORMAT` / `DECODE` 归一化与取消语义不因路径而变。
- 文件字节数通过 `Gio.File.query_info("standard::size")` 获取；读取失败映射 `IO`。底层 `GError` 必须在加载器内部转换为 `LoaderError`，不向上抛 `GLib.IOError`。**取消是唯一例外**：受 Vala async/GTask 机制影响，取消可能以 `ImageP.LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED` 任一形式到达调用方；调用方必须把两者都按静默取消处理。加载器不得重置或修改调用方传入的 `Cancellable` 的状态；调用方应以 `GLib.Error` 兜底捕获，并区分上述两种取消形式。
- 取消检查点：入队前、解码前、解码后、交付前。任一点命中即抛 `LoaderError.CANCELLED`（或返回前静默丢弃，由调用方统一按取消处理）；若取消经 async/GTask 机制透传，则以 `GLib.IOError.CANCELLED` 到达。两种形式均不得触发 toast。
- 返回前不得**直接**持有 `Gdk.Pixbuf` 引用；`LoadResult` 只暴露 `Gdk.Texture` 与元数据（Texture 的 GBytes 可经 owner/free-func 间接持有 Pixbuf，见上）。

### 4.6 `src/image-list.vala`

```vala
namespace ImageP {

    public class ImageList : GLib.Object {

        public ImageList ();

        /* 当前索引；空列表为 -1，否则 [0, count-1]。 */
        public int current_index { get; private set; }

        /* 列表长度；空列表为 0。 */
        public int count { get; private set; }

        /* 当前文件；空列表为 null。 */
        public GLib.File? current_file { get; private set; }

        /* 按索引取文件；越界返回 null。 */
        public GLib.File? file_at (int index);

        /* 异步枚举 file 的父目录，过滤、排序并定位到 file。
         * 返回 true 表示列表非空；目录不可读时降级为单文件列表。
         * 取消时抛出 GLib.IOError.CANCELLED。 */
        public async bool open (GLib.File file,
                                GLib.Cancellable? cancellable = null)
                                throws GLib.Error;

        /* 循环导航；返回 true 表示 current_index 发生变化。 */
        public bool next ();
        public bool previous ();

        /* 列表内容（重新枚举）变化。 */
        public signal void changed ();

        /* 当前索引变化；参数为新索引（空列表为 -1）。 */
        public signal void current_changed (int index);

        /* 纯函数，供过滤与单元测试复用。 */
        public static bool is_supported_name (string filename);
        public static bool is_supported_file (GLib.File file);

        /* 自然排序比较器：a < b 返回负值，相等 0，a > b 正值。 */
        public static int compare_names (string a, string b);
    }
}
```

语义要求：

- 枚举使用 `Gio.File.enumerate_children_async()`（属性：`standard::name,standard::type,standard::size,standard::content-type`），回调中过滤与排序；不得阻塞主线程。
- 过滤顺序：普通文件 → 非隐藏（不以 `.` 开头）→ 扩展名或 MIME 受支持。`is_supported_name` 与 `is_supported_file` 共享同一判定逻辑。
- 排序：`compare_names()` 实现数字段数值比较、`g_utf8_casefold` 级别的不区分大小写；相等时按原始名称字节序稳定比较。
- `open()` 成功后：`count > 0`，`current_index` 指向 `file`；若 `file` 因过滤未入列，则将其插入并排序，保证可显示。
- `next()` / `previous()` 默认循环；`count <= 1` 时返回 `false`（索引不变）。
- `changed()` 在重新枚举完成后发出；`current_changed()` 在 `next/previous/open` 改变索引时发出且只发一次。
- 不做目录监控（`Gio.FileMonitor` 不在 v0.1）。

## 5. 数据流与时序

### 5.1 打开文件（CLI / 对话框 / 拖放汇合）

```mermaid
sequenceDiagram
    autonumber
    participant S as 启动源 CLI/对话框/拖放
    participant A as Application
    participant W as Window
    participant L as ImageList
    participant D as ImageLoader
    participant V as ImageView

    S->>A: open(files) / open_files(files)
    A->>W: ensure_window().open_files([f])
    W->>W: old_cancellable.cancel()
    W->>L: await open(f, c)
    L->>L: 异步枚举父目录 → 过滤 → 自然排序 → 定位
    L-->>W: current_file, current_index, count
    W->>W: 状态条更新 文件名 + i/N
    W->>D: await load(current_file, c)
    D->>D: 工作线程: PixbufLoader 单遍解码（或 get_file_info → from_file）
    D->>D: 主线程: Gdk.MemoryTexture 包装（R8G8B8/R8G8B8A8）
    D-->>W: LoadResult
    W->>V: texture = result.texture（同步：zoom/zoom_mode 不变，平移归零）
    V->>V: 下一次 size_allocate() → FIT 重算 / FREE 钳制
    V-->>W: zoom_changed(zoom)（仅当本次重算改变 zoom）
    W->>W: 状态条更新 W×H / 大小 / 格式
```

### 5.2 切换图片

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant W as Window
    participant L as ImageList
    participant D as ImageLoader
    participant V as ImageView

    U->>W: win.next (→ / Page_Down)
    W->>L: next()
    alt 列表张数不足 2
        L-->>W: false
        Note over W: 空操作
    else 索引变化
        L-->>W: true + current_changed(i)
        W->>W: 取消上一次 cancellable，新建 c
        W->>D: load(current_file, c)
        D-->>W: LoadResult
        W->>V: texture = result.texture（同步：zoom/zoom_mode 不变，平移归零）
        V->>V: 下一次 size_allocate() → FIT 重算 / FREE 钳制
        W->>W: 状态条更新 i/N 与元数据
    end
```

### 5.3 取消加载

```mermaid
sequenceDiagram
    autonumber
    participant W as Window
    participant D as ImageLoader
    participant T as 工作线程

    W->>D: load(A, c1)
    D->>T: 解码 A
    W->>W: 用户请求 B
    W->>D: c1.cancel(); load(B, c2)
    Note over D: 记录 c2 为最新请求；A 的结果代号失效
    T-->>D: A 解码完成
    D->>D: c1 已取消 / 代号过期 → 丢弃 A
    D-->>W: 不交付 A（LoaderError.CANCELLED 或 GLib.IOError.CANCELLED，均静默忽略）
    D->>T: 解码 B
    T-->>D: B 完成
    D-->>W: 交付 B 的 LoadResult
```

### 5.4 状态机

`ImageView.zoom_mode` 的合法迁移：

```text
FIT ──(用户缩放/滚轮/捏合/set_zoom_at)──▶ FREE
FIT ──(1 / zoom_original)──▶ ORIGINAL
FREE ──(0,F / zoom_fit)──▶ FIT
FREE ──(1 / zoom_original)──▶ ORIGINAL
ORIGINAL ──(0,F / zoom_fit)──▶ FIT
ORIGINAL ──(任意相对缩放)──▶ FREE
```

任意外部写入 `zoom` 不改变模式（属性契约），只有显式方法/手势改变模式。

## 6. 线程模型

| 工作 | 执行线程 | 约束 |
| --- | --- | --- |
| GTK 控件创建/更新、`Gdk.MemoryTexture` 构造、`snapshot` | 主线程 | 唯一允许触碰 GTK 的线程；所有 `Gdk.Texture` 只在此创建 |
| `Gdk.Pixbuf.from_file` 或 `Gdk.PixbufLoader` 流式解码（`write`/`close`，含格式/尺寸探测）、文件大小读取 | 工作线程 | 不得触碰任何 GTK/GObject UI 对象 |
| 目录枚举 | 主线程发起，Gio 内部线程完成 | 回调经主循环回到主线程 |
| 排序/过滤 | 主线程回调 | 仅内存操作，O(n log n) |

规则：

1. 工作线程只向主线程传递**不可变数据**（`Gdk.Pixbuf` 引用、像素字节、`rowstride`、字符串、整数）；`Gdk.Pixbuf` 在交给主线程后不再被工作线程访问。
2. 线程 → 主线程的交接使用 `GLib.Idle.add()`（或 Vala `async` 恢复机制，其底层等价）；禁止在工作线程直接调用除 `GLib.idle_add` 之外的 GTK API。**`Gdk.MemoryTexture` 及任何 `Gdk.Texture` 的构造只能在主线程执行**。
3. 每个 `ImageLoader` 实例内部串行化解码，最多一个解码线程；`Window` 每次加载创建新的 `GCancellable`，旧请求取消后其结果必须被丢弃。
4. 关闭窗口时取消在途请求；回调必须检查 `cancellable.is_cancelled()` 与对象存活状态（`Window` 关闭后不得再访问控件）。
5. 不使用 `GLib.ThreadPool` 做大图并行解码——并行只会放大内存峰值，违背 NFR-04。

## 7. Wayland-only 实现细节

### 7.1 启动顺序

```vala
int main (string[] args) {
    /* 必须在任何 GTK/GDK 调用之前；overwrite=true 覆盖外部值。 */
    GLib.Environment.set_variable ("GDK_BACKEND", "wayland", true);

    /* 先于 GTK 初始化给出可定位的错误，避免仅得到 GDK 的通用失败信息。 */
    var wayland_display = GLib.Environment.get_variable ("WAYLAND_DISPLAY");
    if (wayland_display == null || wayland_display == "") {
        stderr.printf ("ImageP requires a Wayland session: " +
                       "WAYLAND_DISPLAY is not set. " +
                       "Check WAYLAND_DISPLAY and XDG_RUNTIME_DIR.\n");
        return 1;
    }

    var app = new ImageP.Application ();
    return app.run (args);
}
```

```vala
protected override void startup () {
    base.startup ();

    var display = Gdk.Display.get_default ();
    /* Vala 绑定名为 Gdk.Wayland.Display；对应 C 的 GdkWaylandDisplay。 */
    if (!(display is Gdk.Wayland.Display)) {
        stderr.printf ("ImageP requires a Wayland session " +
                       "(GDK_BACKEND=wayland and a Gdk.WaylandDisplay). " +
                       "Check WAYLAND_DISPLAY and XDG_RUNTIME_DIR.\n");
        GLib.Process.exit (1);
    }

    /* 注册 actions ... */
}
```

### 7.2 约束与失败模式

- `GDK_BACKEND` 必须在 `Adw.Application` 触发 GTK 初始化之前设置；`startup()` 中不得再次修改。
- `main()` 在 GTK 初始化前检查 `WAYLAND_DISPLAY`，为空则打印明确错误并返回 `1`，不进入 GTK。
- `Gdk.Display.get_default()` 返回 `null` 或非 `Gdk.Wayland.Display`（C 名 `GdkWaylandDisplay`）→ 打印错误并 `GLib.Process.exit(1)`；不创建窗口、不弹 GUI 对话框。
- `WAYLAND_DISPLAY` 已设置但 socket 不可用时，GDK 可能在 `startup()` 之前失败并以非 0 退出；这属于会话配置错误，错误信息由 GDK 输出到 `stderr`。
- 不在代码中提供 `--x11`、`GDK_BACKEND` 覆盖开关或编译期绕过；NFR-08 要求守卫不可关闭。
- 只有 `Gdk.Wayland.Display`（C：`GdkWaylandDisplay`）才继续执行；`GdkX11Display`、Broadway 等一律拒绝。

### 7.3 与 Wayland 相关的交互注意

- 全屏使用 `Gtk.Window.fullscreen()` / `unfullscreen()`，不依赖合成器私有协议。
- 拖放使用 `Gtk.DropTarget` + `Gdk.FileList`，由 GTK 的 Wayland DnD 实现处理，不直接读 `wl_data_device`。
- 光标锚点缩放使用窗口内坐标（`Gtk.Widget` 的坐标换算结果），不假设全局坐标。

## 8. 错误处理策略

| 来源 | 类型 | 处理 |
| --- | --- | --- |
| 文件不存在/无权限/读取失败 | `LoaderError.IO` | toast `Cannot read file: <name>`；保留现有图片 |
| 扩展名/MIME 不支持 | `LoaderError.UNSUPPORTED_FORMAT` | toast `Unsupported image format: <name>` |
| 解码失败/损坏 | `LoaderError.DECODE` | toast `Failed to decode image: <name>`；打开失败保留三态，导航失败仅保留纹理与像素元数据（原则 3） |
| 切换导致取消 | `LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED` | 静默丢弃，不 toast；调用方两者都按取消处理，且不得重置或修改 `Cancellable` 状态 |
| 目录枚举失败 | `GLib.IOError` | 降级为单文件列表；若连当前文件也无法读取，由加载器报 `IO` |
| Wayland 守卫失败 | 启动期 | `stderr` + 退出码 1 |
| 编程错误（不变量破坏） | `GLib.assert` / 日志 | 仅开发期；Release 下不得因用户输入触发 |

原则：

1. **错误在边界转换**：除取消的 `GLib.IOError.CANCELLED` 外，`ImageLoader` 把底层 `GError` 归一化为 `LoaderError`；`Window` 只负责映射到文案与 toast，并把两种取消形式都按静默处理。
2. **不吞错、不重复报**：一个失败只产生一条 toast；取消永远不提示。
3. **状态一致（按失败类型区分）**：
   - **打开失败**（`open_files`）：临时列表仅在成功后才提交；`ImageList.current_index`、状态条、`ImageView.texture` 三者全部保持上一次成功状态。
   - **导航失败**（`next`/`previous` 后的加载失败）：允许"索引与文件名来自列表当前项、纹理与像素元数据来自最后一次成功加载"的混合状态——`current_index` 与新文件名前进，`ImageView.texture` 与状态条的 `W×H`/文件大小/格式保留；见 `SPEC.md` FR-04 第 9 条。
   - `CANCELLED`（`LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED`）静默，不产生 toast，也不提交被取消请求的结果；不得重置或修改 `Cancellable`。
4. **不崩溃**：任何 `Error` 都必须被捕获；`async` 方法调用处必须处理 `throws`。

## 9. 目录结构

```text
ImageP/
├── meson.build                 # 顶层：项目声明、子目录、依赖
├── meson_options.txt           # 构建选项（如 allow-upscale 默认值，若需要）
├── data/
│   ├── meson.build             # 安装 desktop / metainfo / icon
│   ├── io.github.imagep.ImageP.desktop.in
│   ├── io.github.imagep.ImageP.metainfo.xml.in
│   └── icons/hicolor/scalable/apps/io.github.imagep.ImageP.svg
├── src/
│   ├── meson.build             # 可执行文件 imagep 的源列表、依赖与 LOCALEDIR 生成
│   ├── main.vala               # gettext 初始化、Wayland 守卫、入口
│   ├── config.vala.in          # 生成 ImageP.LOCALEDIR 的模板
│   ├── i18n.vala               # GETTEXT_PACKAGE 与 _() 辅助
│   ├── application.vala
│   ├── window.vala
│   ├── image-view.vala
│   ├── image-loader.vala
│   └── image-list.vala
├── po/
│   ├── meson.build             # i18n.gettext('imagep')，安装 .mo
│   ├── POTFILES.in             # 含 UI 文案的源文件清单
│   ├── LINGUAS                 # 语言列表：zh_CN
│   ├── imagep.pot              # 由 xgettext 生成的消息模板
│   └── zh_CN.po                # 简体中文翻译
├── tests/
│   ├── meson.build             # 两个无头测试可执行文件
│   ├── test-image-list.vala
│   └── test-image-loader.vala
└── docs/
```

`src/meson.build` 建议声明顺序：`main.vala, application.vala, window.vala, image-view.vala, image-loader.vala, image-list.vala, i18n.vala`，并加入 configure 生成的 `config.vala`；依赖 `gtk4`、`libadwaita-1`、`glib-2.0`、`gio-2.0`、`gobject-2.0`。

Wayland 类型判定需要 `Gdk.Wayland.Display`，它位于 valac 发行包自带的 `gtk4-wayland.vapi`（依赖 `wayland-client.vapi`）。这两个 VAPI 没有 pkg-config 模块，须以编译参数加入：

```meson
vala_args: ['--pkg=gtk4-wayland', '--pkg=wayland-client']
```

它们只提供编译期绑定，不引入新的运行时库；不要把 `--pkg=gtk4-wayland` 误写成 `dependency('gtk4-wayland')`（后者会因缺少 `.pc` 失败）。

`tests/meson.build` 单独编译 `image-list.vala` / `image-loader.vala`（或链接为静态库），不链接 GTK 窗口代码，保证无头可跑。

## 10. 扩展点与已实现能力（不改变 v0.1 契约）

| 未来需求 | 预留方式 | v0.1 状态 |
| --- | --- | --- |
| i18n | **已实现**（双语：英语源语言 + `zh_CN`）。`main()` 在 GTK 前执行 `Intl.setlocale`、`Intl.bindtextdomain("imagep", localedir)`、`Intl.textdomain("imagep")`；`localedir` 由 Meson 按安装前缀生成到 `ImageP.LOCALEDIR`。UI 文案统一经 `src/i18n.vala` 的 `_()` 调用 `GLib.dgettext`，`.mo` 安装在 `<localedir>/<lang>/LC_MESSAGES/imagep.mo`；源字符串为英语，缺失翻译时回退英语 | 已实现，当前提供英语与简体中文 |
| 更多格式/沙箱解码 | 保持 `ImageLoader.load()` 契约，内部可替换为 glycin 或外部解码器；未来可对 APNG/JP2/HDR/动画等特定格式做 scoped `Gly.Loader` 回退 | gdk-pixbuf（Arch 上经 glycin 后端） |
| 超大图分块渲染 | `ImageView` 内部可实现瓦片后端，公开属性/信号不变 | 单纹理，超大图允许失败 |
| 允许 FIT 放大 | 已提供 `ImageView.allow_upscale` | 默认 `false` |
| 持久化窗口状态 | 在 `Window` 内接入 GSettings，不影响其他模块 | 不持久化 |
| 目录实时监控 | `ImageList` 内部增加 `Gio.FileMonitor`，复用 `changed()` 信号 | 不监控 |
| 解码与目录枚举并发 | 把打开流程重构为可并发的状态机，使解码与目录枚举重叠执行 | 本期不做：预计仅再省约 20–30ms，且需状态机重构与取消/错误顺序回归 |
| 相邻图预取 | 仅作可选开关、默认关闭；预取 Texture 违反 NFR-04，预取 Pixbuf 约 +24 MiB 仅省约 33ms；若启用须修订 NFR-04 | 不做（默认关） |

扩展的硬约束：不得改变 `ImageList` / `ImageLoader` / `ImageView` 的既有公开签名与信号语义；新增能力以新方法/新属性追加，或以内部实现替换。

## 11. 不变量清单（实现自检）

1. `ImageList.count == 0` ⇔ `current_index == -1` ⇔ `current_file == null`。
2. `ImageList.count > 0` ⇒ `0 <= current_index < count` 且 `file_at(current_index) == current_file`。
3. `ImageView.zoom` 始终在 `[0.05, 32.0]`，且为有限数（非 `NaN`/`inf`）。
4. `ImageView.texture == null` ⇒ 不绘制图像、导航/缩放 action 为空操作。
5. 任意时刻至多一个 `Window`；至多一个在途解码请求（逻辑上）。
6. 工作线程从不调用 GTK/GDK 绘制或控件 API。
7. 每次 `zoom` 实际变化恰好发出一次 `zoom_changed`。
8. 失败路径的状态语义按类型区分：打开失败不改变上一次成功的三元组（列表索引、纹理、状态条）；导航失败允许索引与状态条文件名前进，而纹理与像素元数据保持上一次成功值（第 8 节原则 3）。