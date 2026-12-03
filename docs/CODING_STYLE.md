# ImageP 编码规范

本文档定义 ImageP 项目全部 Vala 源码、构建脚本与文档的**强制**规范。规范以
[Geary Vala Coding Conventions](https://wiki.gnome.org/Apps(2f)Geary(2f)CodingConventions.html)
与 [vala-lint](https://github.com/vala-lang/vala-lint) 为基础，并结合本项目的
技术约束：GTK4 + libadwaita、用 Vala 构建 UI（无 Blueprint）、Wayland-only、
不使用 libgee、UI 文案经 gettext 本地化。

> 关键词：**必须（MUST）** 表示不可违反；**应当（SHOULD）** 表示除非有明确
> 理由，否则必须遵守；**可以（MAY）** 表示可选。若本文与上游约定冲突，
> 以本文为准。

---

## 1. 适用范围与固定决策

- 适用于 `src/`、`tests/` 下的全部 `.vala` 文件，以及 `meson.build`、
  `data/` 模板与 Markdown 文档。
- 生成代码（如 Vala 编译器输出的 C 文件）不受本规范约束，也不得手工修改。
- 本项目固定决策如下，任何代码不得与之偏离：

| 项目 | 值 |
| --- | --- |
| 应用 ID | `io.github.imagep.ImageP` |
| 可执行文件 | `imagep` |
| Vala 命名空间 | `ImageP` |
| 版本 | `0.2.0`（SemVer） |
| 许可证 | GPL-3.0-or-later |
| 平台 | Linux + Wayland（不支持 X11） |
| UI 技术 | GTK4 + libadwaita，Vala 代码构建，无 Blueprint |
| 容器 | GLib 容器 / 原生数组，无 libgee |
| i18n | 启用；UI 文案经 `_()` + gettext，提供英语与 `zh_CN` |

依赖下限：glib/gio/gobject ≥ 2.76、gtk4 ≥ 4.12、libadwaita-1 ≥ 1.4、
valac ≥ 0.56、meson ≥ 1.0、ninja。动图播放可选依赖 glycin-2 与
glycin-gtk4-2 ≥ 2.0；除这一可降级的动画后端外，不得引入上述之外的运行时库。

---

## 2. 格式规则

### 2.1 缩进、行宽与换行

- **必须**使用 4 个空格作为一级缩进，**禁止**使用 Tab（包括用 Tab 对齐）。
- Vala 代码行宽**硬上限为 100 列**，**建议不超过 80 列**。超长表达式必须拆行，
  续行相对当前语句额外缩进 4 个空格。
- 每行**必须**至多一条语句，禁止用分号把多条语句写在一行。
- 文件**必须**为 UTF-8 编码、LF 换行，并以单个换行符结尾。
- **禁止**行尾空白；**禁止**连续出现两个以上空行。
- 顶层 `namespace` 的内容**不额外缩进**（Geary 风格）。类成员每级缩进 4 空格：

```vala
namespace ImageP {

public class ImageList : GLib.Object {
    public int count {
        get { return this.files.length; }
    }

    private GLib.GenericArray<GLib.File> files = new GLib.GenericArray<GLib.File> ();
}

}
```

- 方法与方法之间**必须**有 1 个空行；逻辑段落之间**应当**有 1 个空行。

### 2.2 大括号（K&R）

- 左大括号**必须**与声明/控制语句同行，不得单独占一行。
- `else`、`catch`、`finally` 以及 `do` 循环的 `while` **必须**与上一个右大括号
  同行。
- `if` / `else` / `for` / `while` / `do` **必须**始终带大括号，即使循环体只有
  一条语句。**禁止**省略大括号。

```vala
// 正确
if (this.is_ready ()) {
    this.open_next ();
} else {
    this.show_error ("No image to display");
}

for (var i = 0; i < this.files.length; i++) {
    this.process (this.files[i]);
}
```

```vala
// 错误：省略大括号、左大括号换行、else 单独起行
if (this.is_ready ())
    this.open_next ();
else
{
    this.show_error ("No image to display");
}
```

### 2.3 空格与标点

- 函数声明与调用：函数名与 `(` 之间**必须**有一个空格，例如
  `this.load_image (file);`、`public void set_zoom (double zoom)`。
- 控制关键字与 `(` 之间**必须**有一个空格：`if (`、`for (`、`while (`、
  `switch (`、`catch (`。
- 二元运算符两侧**必须**各有一个空格；一元运算符与操作数之间不加空格。
- 逗号后**必须**有一个空格；逗号前、分号前不得有空格。
- 泛型与数组类型不加空格：`string[]`、`GLib.GenericArray<string>`。
- 强制类型转换写作 `(int) value`，右括号后保留一个空格。
- 继承、类型标注的冒号两侧各一个空格：`public class ImageView : Gtk.Widget`。

---

## 3. 命名规则

| 元素 | 规则 | 示例 |
| --- | --- | --- |
| 命名空间 / 类 / 接口 / 结构体 / 枚举类型 | `CamelCase` | `ImageP.ImageView`、`LoaderError` |
| 方法 / 函数 / 局部变量 / 参数 / 字段 / 属性 | `lower_snake_case` | `load_image`、`current_index`、`cancellable` |
| 常量 / 枚举成员 | `UPPER_SNAKE_CASE` | `MIN_ZOOM`、`LoaderError.UNSUPPORTED_FORMAT` |
| 信号 | `lower_snake_case`，语义为“已发生变化” | `image_changed`、`zoom_changed` |
| 信号处理器 | `on_<信号名>` | `on_open_clicked`、`on_key_pressed` |
| 源文件 | `kebab-case.vala`，与主类一一对应 | `image-view.vala` ↔ `ImageP.ImageView` |
| 测试文件 | `test-<被测对象>.vala` | `test-image-list.vala` |

补充约束：

- 标识符**必须**使用英文，**禁止**拼音或无意义缩写；`data`、`info`、`tmp`
  仅在语义确实宽泛时使用。
- 缩写按单词处理：`ImageLoader`、`Gdk.Texture`；不得写成 `Imageloader`、
  `GDKTexture`。
- 布尔值**应当**以 `is_`、`has_`、`can_`、`should_` 开头。
- 文件名中的多个单词用连字符；类名中**禁止**下划线。
- 循环索引可以使用 `i`、`j`、`k`；其余单字母变量**禁止**。

```vala
// 正确
public class ImageLoader : GLib.Object {
    public const double MIN_ZOOM = 0.05;

    private GLib.Cancellable? cancellable = null;

    public signal void image_changed ();
}
```

```vala
// 错误：类名小写/下划线、方法大写、字段大小写混用
public class image_loader : GLib.Object {
    private int ZoomFactor = 1;

    public void LoadImage () {
    }
}
```

---

## 4. 文件结构与成员顺序

### 4.1 文件头

每个 `.vala` 文件**必须**以如下许可证头开始（版权行固定）：

```vala
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors
```

### 4.2 成员顺序

类/结构体内部**必须**按以下顺序声明；同一组内按
`public → protected → internal → private` 排列：

1. 常量
2. 枚举
3. 属性
4. 字段
5. 信号
6. 构造函数
7. 方法

- 字段**必须**为 `private`（或 `internal`，且需有理由）；**禁止** public 字段。
  对外状态**必须**通过属性暴露。
- 一个文件**应当**只包含一个主类型；允许在同一命名空间内附带仅供本文件使用的
  私有辅助类型。单文件原则上不超过 500 行。
- **禁止** `using Gtk;` 之类的 `using` 指令。所有类型**必须**写全限定名
  （`Gtk.Window`、`GLib.File`、`Adw.ApplicationWindow`），让依赖显式可见并
  避免命名冲突。
- 静态成员访问**必须**用类名限定：`ImageP.ImageList.is_supported_name (name)`，
  不得使用 `this.`。

---

## 5. 声明与表达式

### 5.1 类型与 `var`

- 公开 API 的参数、返回值、字段、信号参数**必须**显式写出类型。
- `var` **仅**允许在右侧类型可由**单步**推断时使用：`new` 表达式、字面量、
  显式类型转换，或签名明确的单次函数调用。
- **禁止**对链式调用、三元表达式、复杂算术或类型不直观的表达式使用 `var`。

```vala
// 正确
var window = new ImageP.Window (application);
var cancellable = new GLib.Cancellable ();
var name = "cover.png";
ImageP.LoadResult result = yield this.loader.load (file, cancellable);
```

```vala
// 错误：链式调用，右侧类型不直观
var info = directory.enumerate_children (attrs, 0, null).next_file (null);
```

### 5.2 `this.` 前缀

- 访问本类的实例字段、属性、方法与信号时，**必须**加 `this.` 前缀。
- 构造函数参数与字段同名时，赋值**必须**写作 `this.field = field;`。
- 静态成员**禁止**使用 `this.`，改用类名限定。

```vala
// 正确
public void set_zoom (double zoom) {
    this.zoom = zoom.clamp (ImageP.ImageView.MIN_ZOOM, ImageP.ImageView.MAX_ZOOM);
    this.queue_draw ();
    this.zoom_changed (this.zoom);
}
```

```vala
// 错误：隐式访问成员
public void set_zoom (double zoom) {
    zoom = zoom.clamp (MIN_ZOOM, MAX_ZOOM);
    queue_draw ();
    zoom_changed (zoom);
}
```

### 5.3 属性

- getter/setter **必须**保持简短，通常 1–3 行；复杂逻辑**必须**移入普通方法。
- 只读属性只提供 getter；getter 中**禁止**产生副作用或执行阻塞 IO。

```vala
public bool is_zoomed {
    get { return this.zoom > 1.0; }
}

public double zoom {
    get { return this.current_zoom; }
    set { this.current_zoom = value.clamp (MIN_ZOOM, MAX_ZOOM); }
}
```

### 5.4 可空性与所有权

- 可空引用**必须**显式标注 `?`，使用前**必须**判空。
- 非空断言 `!` **禁止**用于未经证明的不变量；确需使用时，必须在同一处写注释
  说明不变量。
- 借用引用**应当**使用 `unowned`，减少引用计数开销；`weak` 仅在确实需要打破
  循环引用时使用。
- **禁止** libgee：不得出现 `Gee.List`、`Gee.HashMap` 等类型。使用
  `GLib.GenericArray<T>`、`GLib.List<T>`、`string[]` 或原生数组。

---

## 6. 信号与回调

- 信号处理器**必须**命名为 `on_<信号名>`，例如 `on_open_clicked`、
  `on_next_clicked`、`on_key_pressed`、`on_drop`。
- 信号连接**应当**在构造函数或 `construct` 块中集中完成；**禁止**在多个位置
  重复连接同一信号。
- 处理器参数类型**必须**与信号签名一致；**禁止**用 `...` 变参接收信号。
- 发射本类信号**必须**使用 `this.`：`this.image_changed ();`。

```vala
private void connect_signals () {
    this.open_button.clicked.connect (this.on_open_clicked);
    this.shortcut_controller.add_shortcut (this.open_shortcut);
}

private void on_open_clicked () {
    this.open_file_dialog ();
}
```

```vala
// 错误：处理器命名不符合 on_xxx，且隐式访问成员
private void open_clicked () {
    open_file_dialog ();
}
```

---

## 7. Valadoc 文档注释

- **所有公开符号**（类、方法、属性、信号、常量、枚举）**必须**有 Valadoc。
- 注释**必须**以 `/**` 开始；首行是一句话摘要，使用简体中文完整句子并以
  句号结尾。
- 摘要之后空一行，再写细节；参数、返回值、异常分别使用 `@param`、
  `@return`、`@throws`。
- 私有成员**应当**在行为不直观时添加注释，但不强制 Valadoc。
- UI 文案以英文为源字符串，所有用户可见文案必须经 `_()` 包裹；代码标识符使用英文；注释与 Valadoc 使用中文。

```vala
/**
 * 在后台线程解码图片，并在主线程发布纹理。
 *
 * 若 @cancellable 在解码完成前被取消，方法抛出
 * %ImageP.LoaderError.CANCELLED，且不会发布任何纹理。
 *
 * @param file 待解码的图片文件
 * @param cancellable 请求的取消令牌
 * @return 解码纹理与原始元数据
 * @throws ImageP.LoaderError IO、格式、解码或取消失败
 */
public async ImageP.LoadResult load (GLib.File file,
                                     GLib.Cancellable? cancellable = null)
                                     throws ImageP.LoaderError {
    // ...
}
```

```vala
// 错误：缺少首行摘要与句号，也未说明参数和异常
/**
 * load image
 */
public async ImageP.LoadResult load (GLib.File file) throws ImageP.LoaderError {
    // ...
}
```

---

## 8. 错误处理

- **禁止空 `catch`**。捕获块**必须**至少执行以下之一：记录日志、向用户提示、
  转换为更合适的错误后重新抛出。
- **禁止**捕获 `GLib.Error` 后静默吞掉；**必须**捕获最具体的错误类型。
- 图片 IO 与解码错误**必须**转为用户可见的 Toast（经 `Adw.ToastOverlay`），
  并在日志中保留技术细节。取消（`CANCELLED`）属于正常控制流，**不得**弹
  Toast，可记录 `debug` 日志。
- 错误域固定为 `ImageP.LoaderError`，成员为 `IO`、`UNSUPPORTED_FORMAT`、
  `DECODE`、`CANCELLED`。`ImageLoader` 公开 API 只抛出 `ImageP.LoaderError`；
  底层 `GLib.Error` **必须**在加载器内部归一化为 `LoaderError`，任何 IO、格式
  或解码失败都**不得**以 `GLib.IOError` 等形式向上抛出。上层只处理
  `ImageP.LoaderError`，不得泄漏原始错误文本给用户。
- 不得用 `error ()` 处理可恢复的用户输入错误；`error ()` 仅用于不可恢复的
  程序缺陷。
- 打开失败时不得破坏已有图片与导航状态（见 SPEC FR-10）。

| 错误 | Toast 文案（英文 msgid，经 `_()`） | 日志级别 |
| --- | --- | --- |
| `IO` | `Cannot read file: <name>` | `warning` |
| `UNSUPPORTED_FORMAT` | `Unsupported image format: <name>` | `warning` |
| `DECODE` | `Failed to decode image: <name>` | `warning` |
| `CANCELLED` | 不提示 | `debug` |

```vala
// 正确
try {
    ImageP.LoadResult result = yield this.loader.load (file, this.cancellable);
    this.image_view.texture = result.texture;
    this.update_status (result);
} catch (ImageP.LoaderError e) {
    if (e is ImageP.LoaderError.CANCELLED) {
        debug ("Load cancelled for %s", file.get_parse_name ());
        return;
    }

    warning ("Failed to load “%s”: %s", file.get_parse_name (), e.message);
    if (e is ImageP.LoaderError.IO) {
        this.show_error ("Cannot read file: %s".printf (file.get_basename ()));
    } else if (e is ImageP.LoaderError.UNSUPPORTED_FORMAT) {
        this.show_error ("Unsupported image format: %s".printf (file.get_basename ()));
    } else {
        this.show_error ("Failed to decode image: %s".printf (file.get_basename ()));
    }
}
```

```vala
// 错误：空 catch，错误被完全吞掉
try {
    ImageP.LoadResult result = yield this.loader.load (file, this.cancellable);
} catch (GLib.Error e) {
}
```

---

## 9. 线程与异步规则

- **工作线程禁止触碰任何 GTK 对象**：不得创建/修改 `Gtk.Widget`、`Adw.*`、
  `Gdk.Texture`，不得读写 UI 状态。
- 允许在工作线程中使用 GIO 与 gdk-pixbuf：读取文件、解码 `Gdk.Pixbuf`、
  执行纯计算。
- `Gdk.Texture` **必须**在主线程创建：工作线程只产出 `Gdk.Pixbuf`，由主线程用
  `Gdk.MemoryTexture` 包装像素（`GLib.Bytes` + `rowstride` + `Gdk.MemoryFormat`），
  再交给 `ImageView`。`Gdk.Texture.for_pixbuf` 自 GTK 4.20 起弃用，禁止使用。
- 所有后台加载**必须**接受 `GLib.Cancellable`，并在每个可能阻塞的步骤后检查
  取消；切换图片或关闭窗口时**必须**取消在途请求。
- 主线程**禁止**执行阻塞文件 IO 或解码；单次阻塞必须 < 16 ms。
- 跨线程共享可变状态**必须**加锁或改为消息传递；优先使用 `GLib.Task` /
  异步回调，避免共享内存。

```vala
// 正确：工作线程只解码 Pixbuf
private Gdk.Pixbuf decode_sync (GLib.File file, GLib.Cancellable cancellable)
        throws ImageP.LoaderError {
    try {
        var stream = file.read (cancellable);
        return new Gdk.Pixbuf.from_stream_at_scale (stream, -1, -1, true, cancellable);
    } catch (GLib.Error e) {
        if (e is GLib.IOError.CANCELLED) {
            throw new ImageP.LoaderError.CANCELLED ("decode cancelled");
        }

        throw new ImageP.LoaderError.DECODE ("%s", e.message);
    }
}

// 主线程：用 MemoryTexture 包装像素并更新 UI
private void on_decoded (Gdk.Pixbuf pixbuf) {
    // GLib.Bytes 复制像素，Pixbuf 释放后纹理数据仍然有效
    var bytes = new GLib.Bytes (pixbuf.get_pixels ());
    var format = pixbuf.has_alpha
        ? Gdk.MemoryFormat.R8G8B8A8
        : Gdk.MemoryFormat.R8G8B8;
    var texture = new Gdk.MemoryTexture (pixbuf.width, pixbuf.height,
                                         format, bytes, pixbuf.rowstride);
    this.image_view.texture = texture;
}
```

```vala
// 错误：工作线程直接创建 GTK 控件与纹理
private void decode_in_worker () {
    var image = new Gtk.Image ();                    // 禁止
    var texture = make_memory_texture (pixbuf);      // 禁止：纹理只能在主线程创建
    this.image_view.texture = texture;               // 禁止
}
```

---

## 10. GTK / libadwaita 约定

- UI **必须**用 Vala 代码构建，**禁止**引入 Blueprint（`.blp`）或 `.ui` 模板。
- 应用与窗口分别继承 `Adw.Application` 与 `Adw.ApplicationWindow`；
  错误提示使用 `Adw.ToastOverlay` / `Adw.Toast`。
- 目标版本为 GTK ≥ 4.12、libadwaita ≥ 1.4；**禁止**使用已弃用 API。
- `ImageP.ImageView` **必须**继承 `Gtk.Widget` 并自行实现 `snapshot` 以支持
  缩放与平移；不得用 `Gtk.Picture` 代替核心渲染路径。
- 快捷键**必须**通过 `Gtk.ShortcutController` / GActions 实现，不得依赖物理
  键码。绑定固定为：

| 快捷键 | 动作 |
| --- | --- |
| `Ctrl+O` | 打开 |
| `→` / `Page_Down` | 下一张 |
| `←` / `Page_Up` | 上一张 |
| `+` / `=` | 放大 |
| `-` | 缩小 |
| `1` | 100%（ORIGINAL） |
| `0` / `F` | 适应窗口（FIT） |
| `F11` | 全屏 |
| `Esc` | 退出全屏 |
| `F1` | 快捷键帮助 |
| `Ctrl+Q` | 退出 |

- 缩放常量固定：范围 `[0.05, 32.0]`，滚轮步进 `1.2`，双击在 FIT 与 ORIGINAL
  之间切换；缩放模式术语使用 `FIT` / `ORIGINAL` / `FREE`。
- 样式优先使用 Adwaita 语义类名，**禁止**硬编码颜色值。
- **所有用户可见文案必须经 `_()`**：漏包会导致该条目无法翻译。日志、
  `debug()`、`warning()` 与面向开发者的错误细节保持英文，不得翻译。

---

## 11. 注释、TODO 与提交

- 注释解释**为什么**，而不是复述代码做了什么。
- **禁止**保留被注释掉的死代码；需要时从版本控制历史恢复。
- TODO 格式：`// TODO: <具体事项>`；若关联 issue，追加 `(#123)`。
- 提交信息**必须**遵循 Conventional Commits；类型限定为
  `feat`、`fix`、`docs`、`style`、`refactor`、`test`、`chore`。
- 不得手工修改生成文件；不得提交 `build/`、本地缓存或编辑器临时文件。

---

## 12. vala-lint（可用时必做）

项目以 vala-lint 作为格式与风格检查工具。项目目标是通过 vala-lint；若本机
未安装，则该工具为**可选**，不阻塞本地构建，但 CI 或维护者可能在 PR 中要求
修复。

```bash
# 安装方式参见 https://github.com/vala-lang/vala-lint
vala-lint -d src
vala-lint -d tests
```

要求：

- 行宽规则与本文一致，设为 100；缩进设为 4 空格。
- vala-lint 报告的错误**必须**修复；警告**应当**修复，确需保留时在 PR 中说明。
- vala-lint 不能替代人工审查，也不能覆盖本文的命名、错误处理与线程规则。

---

## 13. 正反例汇总

### 13.1 类骨架

```vala
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * 单个目录内图片的有序列表。
 *
 * 列表负责过滤非图片文件、自然排序，并提供循环导航；格式支持范围以
 * Gdk.Pixbuf.get_formats() 的运行时枚举结果为准。
 */
public class ImageList : GLib.Object {
    /** 列表条目上限，防止异常目录耗尽内存。 */
    public const int MAX_ENTRIES = 100000;

    /** 当前索引；空列表为 -1。 */
    public int current_index { get; private set; default = -1; }

    /** 列表长度；空列表为 0。 */
    public int count {
        get { return this.files.length; }
    }

    /** 当前文件；空列表为 null。 */
    public GLib.File? current_file { get; private set; default = null; }

    private GLib.GenericArray<GLib.File> files = new GLib.GenericArray<GLib.File> ();

    /** 当前图片索引变化时发出。 */
    public signal void current_changed (int index);

    /** 创建一个空列表。 */
    public ImageList () {
    }

    /**
     * 按索引取文件。
     *
     * @param index 从 0 开始的索引
     * @return 对应文件；越界时返回 null
     */
    public GLib.File? file_at (int index) {
        if (index < 0 || index >= this.files.length) {
            return null;
        }

        return this.files.get (index);
    }

    /**
     * 前进到下一张图片，末尾时回到第一张。
     *
     * @return 索引是否发生变化；空列表或单文件返回 false
     */
    public bool next () {
        if (this.files.length <= 1) {
            return false;
        }

        this.current_index = (this.current_index + 1) % this.files.length;
        this.current_file = this.file_at (this.current_index);
        this.current_changed (this.current_index);
        return true;
    }
}

}
```

### 13.2 命名与访问

```vala
// 正确
this.current_index = this.find_index (file);
this.image_changed ();
```

```vala
// 错误
CurrentIndex = FindIndex (file);
image_changed ();
```

### 13.3 显式命名空间

```vala
// 正确
var window = new Gtk.Window ();
var file = GLib.File.new_for_path (path);
```

```vala
// 错误
using Gtk;

var window = new Window ();
var file = File.new_for_path (path);
```

### 13.4 属性长度

```vala
// 正确：2 行
public bool is_at_fit {
    get { return this.zoom == this.fit_zoom; }
}
```

```vala
// 错误：getter 内含复杂逻辑与副作用
public bool is_at_fit {
    get {
        this.recompute_fit ();
        this.queue_draw ();
        foreach (var item in this.cache) {
            this.debug_dump (item);
        }
        return this.zoom == this.fit_zoom;
    }
}
```

### 13.5 取消处理

```vala
// 正确：取消不打扰用户
if (e is ImageP.LoaderError.CANCELLED) {
    debug ("Load cancelled for %s", file.get_parse_name ());
    return;
}
```

```vala
// 错误：把取消当成损坏文件提示
if (e is ImageP.LoaderError.CANCELLED) {
    this.show_error ("Failed to decode image: %s".printf (file.get_basename ()));
}
```
