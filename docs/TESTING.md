# ImageP 测试规范

本文档定义 ImageP 的测试分层、用例、通过标准与记录模板。测试分为三层：

| 层级 | 类型 | 运行环境 | 目的 |
| --- | --- | --- | --- |
| L1 | 单元测试 | 无头，无显示服务器 | 验证 `ImageList` 与 `ImageLoader` 的纯逻辑 |
| L2 | 集成 / 人工检查 | 真实 Wayland 会话 | 验证打开、导航、缩放、全屏、快捷键与错误呈现 |
| L3 | 性能验收 | Release 构建、基准环境 | 验证启动、解码、空闲 CPU 与内存指标 |

权威需求与验收标准见 [SPEC.md](SPEC.md)，编码规则见
[CODING_STYLE.md](CODING_STYLE.md)，构建方式见 [DEVELOPMENT.md](DEVELOPMENT.md)。

---

## 1. L1 单元测试

### 1.1 运行方式

单元测试**不得**初始化 GTK，也不得依赖 `WAYLAND_DISPLAY`，必须能在无显示
服务器的环境运行：

```bash
meson test -C build
```

常用选项：

```bash
meson test -C build --verbose        # 显示每个用例输出
meson test -C build --print-errorlogs # 失败时打印日志
meson test -C build test-image-list
meson test -C build test-image-loader
```

测试文件为 `tests/test-image-list.vala` 与 `tests/test-image-loader.vala`，
使用 GLib 测试框架。测试临时目录必须通过 `GLib.DirUtils.make_tmp ()` 创建，并在
用例结束时递归删除；不得依赖仓库内的固定图片。

### 1.2 `ImageList` 用例

| 用例 ID | 场景 | 输入 / 步骤 | 期望结果 |
| --- | --- | --- | --- |
| L1-LIST-01 | 自然排序 | 目录含 `img2.png`、`img10.png`、`IMG1.png`，打开 `img2.png` | 顺序为 `IMG1.png`、`img2.png`、`img10.png`；`img2` 在 `img10` 之前 |
| L1-LIST-02 | 大小写不敏感 | 目录含 `IMG1.PNG`、`img2.png`、`Img10.PNG` | 排序与全部小写时一致；不因大小写产生分组 |
| L1-LIST-03 | 稳定排序 | 构造仅大小写不同的同名文件（如 `A.png`、`a.png`） | 比较结果相同时按原始文件名字节序稳定排列 |
| L1-LIST-04 | 过滤非图片 | 目录含 `a.png`、`b.txt`、`c.pdf` | 列表只含 `a.png` |
| L1-LIST-05 | 过滤隐藏文件 | 目录含 `a.png`、`.secret.png` | `.secret.png` 不在列表中 |
| L1-LIST-06 | 过滤非普通文件 | 目录含 `a.png` 与子目录 `sub/` | 子目录不进入列表 |
| L1-LIST-07 | 空目录 | 以空目录本身作为参数调用 `ImageList.open ()` | `count == 0`，`current_index == -1`，`current_file == null`；不崩溃 |
| L1-LIST-08 | 单文件 | 目录仅含 `only.png` | `count == 1`；上一张/下一张均停留在索引 0 |
| L1-LIST-09 | 循环：末张前进 | 3 张图，定位最后一张后调用 `next ()` | 返回 true，回到索引 0 |
| L1-LIST-10 | 循环：首张后退 | 3 张图，定位第一张后调用 `previous ()` | 返回 true，到索引 2 |
| L1-LIST-11 | 当前文件不在列表 | 目录过滤后不含当前文件 | 当前文件被插入列表且索引有效（SPEC FR-04 第 5 条） |
| L1-LIST-12 | 不实时监控 | 枚举完成后向目录新增 `c.png` | 列表不包含 `c.png` |
| L1-LIST-13 | APNG 目录过滤（glycin 门控） | glycin 构建中，目录含 `a.png` 与 `b.APNG` | `.apng`/`.APNG` 被接受并进入列表；无 glycin 构建不注册该用例 |

说明：受支持格式由 `Gdk.Pixbuf.get_formats ()` 在运行时决定；启用 glycin 时
另叠加其动画扩展名（`gif/webp/avif/jxl/apng`），因此 `.apng` 只在 glycin
构建中进入目录列表。L1-LIST-13 用 Vala 预处理 `#if HAVE_GLYCIN` 门控。测试应优先使用
当前环境必然支持的 PNG，并以不可识别的 `.txt`、`.pdf` 作为过滤输入。

`ImageList.open ()` 的参数是文件。L1-LIST-07 通过直接打开空目录本身验证：
目录不是普通文件，因此不会触发“当前文件不在列表则插入”的逻辑，结果应为
`count == 0`。

`ImageList.open ()` 是异步方法（`async bool open (...)`）。测试可以用
`GLib.MainLoop` 驱动，不初始化 GTK；自然排序与过滤也可直接通过纯函数
`compare_names ()`、`is_supported_name ()` 覆盖。`next ()` / `previous ()`
返回 true 表示 `current_index` 发生变化。

### 1.3 `ImageLoader` 用例

| 用例 ID | 场景 | 输入 / 步骤 | 期望结果 |
| --- | --- | --- | --- |
| L1-LOAD-01 | 文件不存在 | 加载不存在的路径 | 抛出 `ImageP.LoaderError.IO` |
| L1-LOAD-02 | 不受支持的扩展名 | 加载 `note.txt`（内容任意） | 抛出 `ImageP.LoaderError.UNSUPPORTED_FORMAT` |
| L1-LOAD-03 | 伪造扩展名的损坏数据 | 将随机字节写入 `broken.png` 并加载 | 抛出 `ImageP.LoaderError.DECODE`，进程不崩溃 |
| L1-LOAD-04 | 空文件 | 加载 0 字节的 `empty.png` | 抛出 `ImageP.LoaderError.DECODE`，进程不崩溃 |
| L1-LOAD-05 | 取消 | 在加载前取消 `GLib.Cancellable`，再调用加载 | 抛出 `ImageP.LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED`；不发布纹理；调用方 `cancellable.is_cancelled ()` 仍为 true |
| L1-LOAD-06 | 正常解码尺寸 | 程序生成 64×48 临时 PNG（`Gdk.Pixbuf` 保存），加载 | 返回 `ImageP.LoadResult`；`texture` 非空，`width == 64`，`height == 48` |
| L1-LOAD-07 | 取消不误报 | 取消请求后捕获错误，并检查调用方令牌 | 错误为取消（`ImageP.LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED`），不得映射为 `DECODE` 或 `UNSUPPORTED_FORMAT`；`cancellable.is_cancelled ()` 仍为 true |
| L1-LOAD-08 | 重复加载 | 连续加载同一有效文件两次 | 两次均成功，无共享状态导致的崩溃或重复回调 |
| L1-ANIM-01 | 双帧 GIF（glycin 门控） | 加载 2 帧/4×4/每帧 100ms 的内嵌 GIF | `is_animated == true`、`animation != null`；`next_frame()` 返回非空纹理且 `delay_us > 0` |
| L1-ANIM-02 | 单帧 GIF（glycin 门控） | 加载单帧 GIF | `is_animated == false`、`animation == null`；不再请求第二帧 |
| L1-ANIM-03 | 损坏 GIF（glycin 门控） | 加载截断的 GIF | 归一化为 `ImageP.LoaderError.DECODE`，不崩溃 |

说明：L1-ANIM-01..03 只在 glycin 构建中编译并注册；运行前用
`Gly.Loader.get_mime_types ()` 确认当前 glycin 支持 `image/gif`，不支持时
跳过动画用例。启用 glycin 的构建共 24 个用例（13 list + 11 loader），
`-Dglycin=disabled` 构建共 20 个（12 list + 8 loader）。

`ImageLoader.load ()` 的公开契约声明抛出 `ImageP.LoaderError`。除取消外，所有失败
（IO、格式、解码）都必须归一化为 `ImageP.LoaderError`，不得抛出 `GLib.IOError`。
取消是唯一例外：受 Vala async/GTask 机制影响，错误可能以
`ImageP.LoaderError.CANCELLED` 或 `GLib.IOError.CANCELLED` 任一形式到达调用方，
测试断言二者之一即可。所有错误都应按错误域与错误码断言，不得只检查错误文本。
取消测试还必须断言调用方 `cancellable.is_cancelled ()` 仍为 true；加载器不得
重置或替换调用方的取消令牌。

生成临时 PNG 的示例（测试代码，不初始化 GTK）：

```vala
var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, true, 8, 64, 48);
pixbuf.save (path, "png");
```

### 1.4 L1 通过标准

- `meson test -C build` 退出码为 0，所有必测用例 PASS。
- 在无 `WAYLAND_DISPLAY`、无 X11 `DISPLAY` 的环境中同样通过。
- 输出中不出现未预期的 `CRITICAL` / `WARNING`；若出现，必须修复或在测试中
  明确断言其为预期行为。
- 测试可重复执行，结果稳定；不得依赖系统时区、目录枚举顺序或固定绝对路径。
- 单个测试二进制运行时间应短于 5 秒（不含构建时间）。

### 1.5 L1 记录模板

| 日期 | 提交 | valac | 命令 | 结果 | 备注 |
| --- | --- | --- | --- | --- | --- |
|  |  |  | `meson test -C build` |  |  |

| 用例 ID | 结果（PASS/FAIL） | 实际输出 / 失败原因 |
| --- | --- | --- |
| L1-LIST-01 |  |  |
| L1-LIST-02 |  |  |
| L1-LIST-03 |  |  |
| L1-LIST-04 |  |  |
| L1-LIST-05 |  |  |
| L1-LIST-06 |  |  |
| L1-LIST-07 |  |  |
| L1-LIST-08 |  |  |
| L1-LIST-09 |  |  |
| L1-LIST-10 |  |  |
| L1-LIST-11 |  |  |
| L1-LIST-12 |  |  |
| L1-LIST-13（glycin） |  |  |
| L1-LOAD-01 |  |  |
| L1-LOAD-02 |  |  |
| L1-LOAD-03 |  |  |
| L1-LOAD-04 |  |  |
| L1-LOAD-05 |  |  |
| L1-LOAD-06 |  |  |
| L1-LOAD-07 |  |  |
| L1-LOAD-08 |  |  |
| L1-ANIM-01（glycin） |  |  |
| L1-ANIM-02（glycin） |  |  |
| L1-ANIM-03（glycin） |  |  |

---

## 2. L2 集成 / 人工检查

L2 必须在**真实 Wayland 会话**（基准为 niri）中执行。X11 或 XWayland 下的
结果不作为通过依据，唯一例外是 M-32 的“拒绝启动”检查。

### 2.1 环境记录

| 日期 | 提交 | 发行版 | 会话（niri 等） | GTK | libadwaita | 测试人 |
| --- | --- | --- | --- | --- | --- | --- |
|  |  |  |  |  |  |  |

准备素材：

- 至少 3 张有效图片（PNG/JPEG），文件名包含数字以便验证自然排序。
- 1 张 4K JPEG（3840×2160，≤ 5 MB）。
- 1 个损坏的 `.jpg`、1 个 `.txt`、1 个 `.pdf`、1 个空 `.png`。
- 1 个包含非图片文件与隐藏文件的目录。
- 动图专项：多帧 GIF（≥3 帧）、动画 WebP、动画 AVIF、APNG、单帧 GIF
  （首帧 `delay_us == 0`）、包含损坏帧的 GIF；另备同一动图的静态 PNG
  作为导航目标。
- 动图播放需在启用 glycin 的构建中测试；另用 `-Dglycin=disabled` 构建
  验证降级首帧行为。

### 2.2 检查清单

| 用例 ID | 检查项 | 操作 / 输入 | 期望结果 | 结果 |
| --- | --- | --- | --- | --- |
| M-01 | CLI 打开 | `./build/src/imagep photo.jpg` | 窗口显示图片；状态条含文件名、`i/N`、`W×H`、大小、格式 | ☐ |
| M-02 | CLI 不存在文件 | `./build/src/imagep missing.png` | 窗口启动为空状态并弹 `Cannot read file` Toast；进程不崩溃 | ☐ |
| M-03 | CLI 目录参数 | `./build/src/imagep ~/Pictures` | 不尝试解码目录；弹出错误 Toast；窗口可用 | ☐ |
| M-04 | 无参数空状态 | `./build/src/imagep` | 显示 `Open an image` 提示；导航/缩放控件禁用；状态为 `No image` | ☐ |
| M-05 | 对话框打开 | 按 `Ctrl+O`，选择有效图片 | 图片加载；列表切换到该文件所在目录 | ☐ |
| M-06 | 对话框取消 | 按 `Ctrl+O` 后取消 | 当前图片、状态条、列表均不变；无 Toast | ☐ |
| M-07 | 对话框不支持文件 | 选择 `.txt` / `.pdf` | 弹出不支持格式 Toast；当前图片保持 | ☐ |
| M-08 | 拖放打开 | 从文件管理器拖入有效图片 | 图片加载；列表切换；光标/窗口不异常 | ☐ |
| M-09 | 拖放非图片 | 拖入 `.pdf` | 提示不支持；当前状态不变 | ☐ |
| M-10 | 空状态拖放 | 空状态窗口拖入有效图片 | 空状态消失，图片显示，控件恢复可用 | ☐ |
| M-11 | 循环导航（键盘） | 3 张图，按 `→` / `Page_Down` 至末张再按；按 `←` / `Page_Up` 至首张再按 | 末张前进回到首张；首张后退回到末张；`i/N` 正确 | ☐ |
| M-12 | 导航不实时刷新 | 打开后向同目录新增图片，再按 `→` | 新文件不在本轮列表中（SPEC FR-04 第 6 条） | ☐ |
| M-13 | 滚轮缩放锚定 | 光标停在图片特征点，滚轮向上 1 格 | 缩放变为 1.2 倍；光标下图像点位移 ≤ 1 px | ☐ |
| M-14 | 滚轮缩放边界 | 连续放大至上限；连续缩小至下限 | 上限恰为 32.0，下限恰为 0.05；无 `inf`/`NaN`/崩溃 | ☐ |
| M-15 | 捏合缩放 | 触摸板捏合放大/缩小 | 连续缩放；锚点为手势中心；不跳变 | ☐ |
| M-16 | 双击切换 | 在图片上双击；再次双击 | FIT → 100%（ORIGINAL）；再次双击回到 FIT；锚点为双击位置 | ☐ |
| M-17 | 快捷键缩放 | `+` / `=`、`-`、`1`、`0` / `F` | 分别放大 1.2、缩小 1/1.2、100%、适应窗口；FIT 下缩放后进入 FREE | ☐ |
| M-18 | FIT 不放大 | 800×600 图片置于更大视口，按 `F` | 缩放为 1.0 而不是放大到视口比例 | ☐ |
| M-19 | 平移 | 放大超出视口后拖动；缩小到小于视口后拖动 | 内容跟随指针；边缘不脱离视口；小于视口时居中不动 | ☐ |
| M-20 | 切换图片重置 | 平移后按 `→` 切换 | 新图片居中，平移偏移为 0 | ☐ |
| M-21 | 窗口缩放重算 FIT | FIT 模式下拖动窗口边缘改变尺寸；再次调整 | 缩放实时重算，整图始终完整可见 | ☐ |
| M-22 | 全屏 | 按 `F11`；再按 `F11` | 进入全屏，HeaderBar 与状态条隐藏；再按退出并恢复 | ☐ |
| M-23 | Esc 退出全屏 | 全屏时按 `Esc`；非全屏时按 `Esc` | 全屏时退出全屏；非全屏时无动作、不退出应用 | ☐ |
| M-24 | 全屏 FIT 重算 | FIT 模式下进入/退出全屏 | 图片按新视口重新适配 | ☐ |
| M-25 | 快捷键全表 | 见 2.3，逐项执行 | 每个快捷键均触发对应动作，无未处理警告 | ☐ |
| M-26 | 损坏文件 | 导航/打开 `bad.jpg` | 弹 `Failed to decode image: bad.jpg` Toast；进程存活；可继续导航 | ☐ |
| M-27 | 无权限文件 | 打开不可读文件 | 弹 `Cannot read file` Toast；不崩溃 | ☐ |
| M-28 | 快速连续切换 | 1 秒内连续按 `→` 切换 10 张 | 不出现 `CANCELLED` Toast 风暴；最终显示正确图片 | ☐ |
| M-29 | 单实例 | 应用已显示 A，再执行 `imagep b.jpg` | 同一窗口显示 B；窗口数量仍为 1 | ☐ |
| M-30 | 状态条信息 | 打开 3840×2160 JPEG | 显示 `3840×2160`、文件大小、`JPEG`、正确 `i/N`；缩放后尺寸不变 | ☐ |
| M-31 | 状态条省略 | 缩窄窗口至无法容纳全部字段 | 文件名被省略（ellipsize），序号/尺寸仍可见 | ☐ |
| M-32 | X11/无 Wayland 拒绝启动 | 在 X11 会话，或以 `env -u WAYLAND_DISPLAY GDK_BACKEND=x11` 启动 | stderr 含 `ImageP requires a Wayland session`；退出码 1；无窗口 | ☐ |
| M-33 | F1 帮助 | 按 `F1` | 显示完整 11 组快捷键；关闭后图片/缩放/全屏状态不变 | ☐ |
| M-34 | Ctrl+Q | 按 `Ctrl+Q` | 应用退出；再次启动正常 | ☐ |
| M-35 | 键盘可完成全部操作 | 全程不使用鼠标，完成打开、导航、缩放、全屏、退出 | 所有功能可访问；焦点/快捷键无冲突 | ☐ |
| M-36 | 动图循环播放 | 打开多帧 GIF / 动画 WebP / 动画 AVIF / APNG | 自动逐帧播放；到末帧后回到首帧持续循环；状态条格式与尺寸正确 | ☐ |
| M-37 | Ctrl 按住冻结/松开恢复 | 动图播放中按住 `Ctrl`，观察若干秒；松开 `Ctrl` | 按住期间画面冻结且无帧切换；松开后从当前帧继续计时播放，不追赶错过的帧 | ☐ |
| M-38 | 播放中缩放平移 | 动图播放中缩放到 200% 并拖动平移，继续观察 | 后续帧继续替换；`zoom` 与 `pan` 保持不变，无跳变 | ☐ |
| M-39 | 导航停止旧动画 | 动图 A 播放中按 `→` 到静态图 B | A 的帧循环立即停止；B 正常显示；B 上无 A 的迟到帧闪现 | ☐ |
| M-40 | 损坏帧 toast | 播放含损坏帧的动图，直到该帧 | 弹 `Failed to decode animation frame: <name>` Toast；画面停在上一有效帧；进程存活、可继续导航 | ☐ |
| M-41 | 单帧 GIF 静态 | 打开单帧 GIF | 按静态图显示首帧；无循环、无 toast；缩放/导航正常 | ☐ |
| M-42 | 无 glycin 降级 | `-Dglycin=disabled` 构建打开多帧 GIF | 显示静态首帧；无 toast、无帧循环；缩放、导航与退出正常 | ☐ |

### 2.3 快捷键逐项检查（M-25）

| 快捷键 | 动作 | 预期 | 结果 |
| --- | --- | --- | --- |
| `Ctrl+O` | 打开 | 弹出文件对话框 | ☐ |
| `→` | 下一张 | 循环前进 | ☐ |
| `Page_Down` | 下一张 | 循环前进 | ☐ |
| `←` | 上一张 | 循环后退 | ☐ |
| `Page_Up` | 上一张 | 循环后退 | ☐ |
| `+` | 放大 | ×1.2，上限 32.0 | ☐ |
| `=` | 放大 | 与 `+` 相同 | ☐ |
| `-` | 缩小 | ÷1.2，下限 0.05 | ☐ |
| `1` | 100% | 进入 ORIGINAL | ☐ |
| `0` | 适应窗口 | 进入 FIT | ☐ |
| `F` | 适应窗口 | 与 `0` 相同 | ☐ |
| `F11` | 全屏 | 进入/退出全屏 | ☐ |
| `Esc` | 退出全屏 | 仅全屏时生效 | ☐ |
| `F1` | 帮助 | 显示快捷键帮助 | ☐ |
| `Ctrl+Q` | 退出 | 关闭应用 | ☐ |

### 2.4 L2 通过标准

- 必测项全部 PASS；任一 FAIL 阻塞合并/发布。
- 全程无崩溃、无 GTK `CRITICAL`、无未捕获异常导致的中止。
- 错误提示为非阻塞 Toast，且一次失败不影响后续打开/导航/缩放。
- 所有检查在真实 Wayland 会话完成；M-32 需在 X11 会话或无 Wayland display
  的环境中单独验证。
- 失败项必须附日志与截图/录屏；修复后重新执行相关项及受影响的相邻项。

### 2.5 L2 记录模板

逐项结果填写在 2.2 与 2.3 的“结果”列；汇总记录如下：

| 层级 | 必测项 | 通过 | 失败 | 是否阻塞发布 | 测试人 |
| --- | --- | --- | --- | --- | --- |
| L2 | M-01 … M-42 |  |  |  |  |

失败项记录：

| 用例 ID | 现象 | 日志 / 截图路径 | 修复提交 | 复测结果 |
| --- | --- | --- | --- | --- |
|  |  |  |  |  |

---

## 3. L3 性能验收

### 3.1 环境与前提

- 必须使用 **Release** 构建：`meson setup build-release --buildtype=release`。
- 基准环境：CachyOS、SSD、niri Wayland、无调试器、无其他重负载进程。
- 关闭不必要的后台程序；测量前等待系统稳定。
- 每项至少运行 10 次（NFR-01/02 取中位数或 P90），记录原始值。
- 测量脚本依赖应用输出的 debug 标记。应用提供：
  - `startup: first frame`：窗口首帧绘制完成后输出（P-01 正式口径）；
  - `image painted`：图片首帧完成绘制后输出（`FrameClock.after_paint` 一次性
    回调，受 `G_MESSAGES_DEBUG` 门控；P-02 正式口径）；
  - `image ready`：图片解码完成、进入绘制前输出（仅作参考，不是 P-02 验收
    口径）。
  若当前实现没有上述标记，应在测量记录中注明替代方法（录屏逐帧/秒表），
  或先补充日志（属于可测试性改进）。

### 3.2 测量脚本

启动等待脚本（保存为 `/tmp/imagep-wait-log.sh` 并 `chmod +x`）：

```bash
#!/usr/bin/env bash
# 用法：imagep-wait-log.sh <marker> <binary> [args...]
set -euo pipefail

marker="$1"
bin="$2"
shift 2

log="$(mktemp)"
G_MESSAGES_DEBUG=all "$bin" "$@" >/dev/null 2>"$log" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -f "$log"' EXIT

deadline=$((SECONDS + 10))
until grep -q "$marker" "$log"; do
    if (( SECONDS >= deadline )); then
        echo "timeout waiting for: $marker" >&2
        exit 1
    fi
    sleep 0.01
done
```

#### P-01 冷启动

```bash
hyperfine --warmup 1 --runs 10 --export-json /tmp/imagep-p01.json \
    '/tmp/imagep-wait-log.sh "startup: first frame" ./build-release/src/imagep'
# 中位数（10 次排序后第 5、6 个值的平均）
jq -r '.results[0].times | sort | (.[4] + .[5]) / 2' /tmp/imagep-p01.json
```

- 通过标准：10 次中位数 **< 500 ms**。
- “冷启动”指进程创建到首帧可交互；测量时系统文件缓存已热（常规桌面场景）。
  如需真冷启动参考值，可在每次运行前清理缓存（需要 root），但不作为默认判定。

无 hyperfine 时的替代：

```bash
for i in $(seq 1 10); do
    /usr/bin/time -f '%e' \
        /tmp/imagep-wait-log.sh "startup: first frame" \
        ./build-release/src/imagep
done 2>&1 | sort -n
```

取第 5、6 个值的平均作为中位数。

#### P-02 4K JPEG 打开到显示

P-02 的**正式口径为 after-paint**：等待 `image painted` 标记。该标记由
`FrameClock.after_paint` 一次性回调产生，位于实际绘制之后。此前的
`image ready` 基于 `add_tick_callback`，发生在绘制前，4K JPEG 会少计约
21 ms，不得用作验收口径。

准备 `4k.jpg`（3840×2160，≤ 5 MB，本地 SSD）：

```bash
hyperfine --warmup 1 --runs 10 --export-json /tmp/imagep-p02.json \
    '/tmp/imagep-wait-log.sh "image painted" ./build-release/src/imagep 4k.jpg'
# P90：10 次排序后的第 9 个值（0 基下标 8）
jq -r '.results[0].times | sort | .[8]' /tmp/imagep-p02.json
```

参考测量（旧 tick 口径，**不计入验收**）：

```bash
hyperfine --warmup 1 --runs 10 --export-json /tmp/imagep-p02-tick.json \
    '/tmp/imagep-wait-log.sh "image ready" ./build-release/src/imagep 4k.jpg'
```

- 通过标准：P90 **< 1 s**（10 次测量中第 9 个值），口径为 `image painted`。
- 旧基线（以 4K JPEG 247 ms 为代表）为 tick 口径，不可与 after-paint 直接
  比较。after-paint 修正基线（2026-12 调研实测）与本期优化后实测（2026-12-03，
  Release 构建，`image painted` 口径，N=10 + 1 次预热）如下：

| 场景 | 旧 tick 口径 | after-paint 修正基线 | 优化后实测（中位数 / P90） |
| --- | --- | --- | --- |
| 4K JPEG | 247 ms | 约 263 ms | **214.9 ms / 218.8 ms** |
| 4K PNG | — | 约 336 ms | **255.4 ms / 262.2 ms** |
| 4K 16bit PNG | — | 约 423 ms | **294.2 ms / 309.0 ms** |

- 导航（21 张 4K JPEG 连览，`image painted` 口径，N=20 次切换）：中位数
  **60.0 ms**、P90 **65.9 ms**（优化前基线约 76 ms）。
- 复测命令与原始数据：见 `/tmp/opencode/perf/afterpaint_open.py`、
  `/tmp/opencode/perf/afterpaint_nav.py`；本轮脚本以进程启动到 stderr 出现
  `image painted` 行计时，导航通过 GApplication D-Bus `next` action 触发。

- 记录解码线程与主线程行为：切换图片时旧请求应被取消，不出现重复纹理。

#### P-03 空闲 CPU

打开一张图片后静置，确保无加载任务：

```bash
pid="$(pgrep -n imagep)"
pidstat -p "$pid" 1 60 |
    awk '/^[0-9]/ {sum += $7; n++} END {if (n > 0) printf "avg CPU: %.2f%%\n", sum / n}'
```

备选：

```bash
pid="$(pgrep -n imagep)"
top -b -d 1 -n 60 -p "$pid" | awk '/imagep/ {sum += $9; n++} END {print sum / n}'
```

- 通过标准：60 秒平均 CPU **< 1%**（单核），目标 ≈ 0。
- 同时确认无周期性定时器、无后台目录扫描、无常驻动画。

#### P-04 内存与纹理驻留

峰值内存（GUI 进程不会自行退出，使用轮询采样）：

```bash
./build-release/src/imagep 4k.jpg &
pid=$!
peak=0
for _ in $(seq 1 50); do
    rss=$(ps -o rss= -p "$pid" 2>/dev/null || echo 0)
    if [ "$rss" -gt "$peak" ]; then
        peak="$rss"
    fi
    sleep 0.1
done
echo "peak RSS: ${peak} KiB"
kill "$pid"
```

也可在应用会自行退出的场景使用 `/usr/bin/time -v <命令>` 读取
`Maximum resident set size`；注意部分 coreutils 版本不统计孙进程，GUI 场景
以 `ps` 轮询为准。

稳态与浏览增长（手动或脚本采样）：

```bash
pid="$(pgrep -n imagep)"
ps -o rss= -p "$pid"   # 单位 KiB
```

步骤：

1. 打开 4K 图片 A，记录 RSS。
2. 在同目录连续按 `→` 浏览 21 张图片，每次切换后记录 RSS。
3. 回到 A，再记录 RSS。
4. 观察 RSS 是否随浏览张数线性增长。

通过标准：

- 仅当前一张全分辨率纹理驻留；切换后旧纹理释放，无历史缓存。
- 落地 `mallopt (M_MMAP_THRESHOLD, 4 MiB)` 后，21 张 4K 连览的 RSS 应保持
  平坦；旧基线 218–242 MiB 主要是 glibc 堆保留，不代表活跃占用。本期实测
  （2026-12-03，Release，21 张 4K JPEG）：`RssAnon` 由 42.6 MiB 稳定在
  43.0 MiB，`VmRSS` 由 158.3 MiB 稳定在 158.7 MiB，全程无随张数增长的
  抬升。`VmRSS` 中约 112.8 MiB 为本机 `RssFile`（映射的库与驱动，随机器
  而变）；跨机器比较应优先看 `RssAnon`。
- 浏览 21 张后 RSS 不呈线性增长；返回 A 后 RSS 回落到接近首次打开 A 的水平
  （允许分配器保留带来的小幅波动）。
- MemoryTexture 的 CPU 后端驻留（4K RGB 约 23.7 MiB）属于 GTK 设计，计入
  imagep 稳态 RSS。
- 稳态 RSS 包含 MemoryTexture CPU 后端驻留、固定 UI 与堆开销；GPU/合成器侧
  纹理占用不在 imagep RSS 内。
- glycin loader 子进程（约 12 MiB）不计入 imagep 进程 RSS；如需系统总占用，
  应另行测量并注明。
- 超大图（> 200 MP）内存不足时按 SPEC FR-10 提示并保持进程存活。
- 注意：RSS 不包含全部 GPU 纹理占用；必要时结合 `valgrind --tool=massif`
  （仅 debug 构建）检查 CPU 侧泄漏，GPU 侧以代码审查与 RSS 趋势综合判断。

#### P-05 动图播放内存平坦性

在 glycin 构建、Release 模式下播放一段足够长的动图（建议 4K GIF ≥ 300 帧
或循环播放 60 秒），采样 `RssAnon` / `VmRSS`：

```bash
pid="$(pgrep -n imagep)"
for i in $(seq 1 60); do
    ps -o rss= -p "$pid"
    sleep 1
done
```

通过标准：

- 播放期间内存保持平坦，不随帧数线性增长；允许首帧与预取帧建立时的
  一次性抬升。
- 稳态至多驻留「当前帧纹理 + 一个在途预取帧」，不保留历史帧；切换图片或
  关闭窗口后动画相关内存释放。
- 参考实测（2026-12-03，glycin 2.2.6）：64×48 GIF 连播 600 帧父进程 RSS
  32.9 → 34.8 MB 后持平；4K GIF GUI 约 112 MB、4K AVIF GUI 约 128 MB
  稳定。`/tmp/opencode/animtest/4k-mem.rss` 连续采样约 179.4 MiB
  （含 `RssFile`）平坦；详细数据见 `/tmp/opencode/imagep-anim-lab/README.md`
  §2–§3。
- 帧缓冲位于 glycin 沙箱子进程（bwrap），其 RSS 在 4K 播放时可能振荡
  （约 106–198 MB），**不计入 imagep 父进程**；系统总占用需另行记录。

### 3.3 L3 通过标准

- 所有指标达到阈值；任一不达标阻塞发布，除非在 CHANGELOG/发布说明中明确
  记录豁免理由并获得维护者同意。
- 测量必须使用 Release 构建与基准环境；记录构建选项、系统负载与原始数据。
- 性能不得因新功能回退；若回退，需在 PR 中说明原因与补救计划。

### 3.4 L3 记录模板

| 指标 | 阈值 | 原始测量值（10 次） | 中位数 / P90 | 结论 |
| --- | --- | --- | --- | --- |
| P-01 冷启动 | < 500 ms（中位数） |  |  |  |
| P-02 4K 打开到显示（after-paint） | < 1 s（P90） |  |  |  |
| P-03 空闲 CPU | < 1%（60 s 平均） |  |  |  |
| P-04 内存 / 纹理驻留 | 21 张 4K plateau 约 145 MiB 且平坦；不随张数线性增长 |  |  |  |
| P-05 动图播放内存 | 平坦、不随帧数增长；至多当前帧 + 一个预取帧 |  |  |  |

P-02 记录必须注明使用 `image painted`（after-paint）口径；`image ready`（tick）
仅作参考，不得作为验收数据。P-04/P-05 若包含优化前后对照，应分别记录 glibc
`M_MMAP_THRESHOLD` 设置及 glycin 子进程是否计入系统总占用。

环境记录：

| 项目 | 值 |
| --- | --- |
| 日期 |  |
| 提交 |  |
| 构建命令 |  |
| 发行版 / 内核 |  |
| 会话 / 合成器 |  |
| CPU / 内存 |  |
| 图片样本 |  |

---

## 4. 发布前最小测试集合

发布 `0.2.0` 前至少完成：

1. `meson test -C build` 全绿（glycin 构建 24 个 L1 用例）；
   `-Dglycin=disabled` 构建的 20 个用例同样全绿。
2. L2 全部 M-01 至 M-42 通过，其中 M-25 的快捷键逐项表全部勾选，
   M-36 至 M-42 的动图项在 glycin 与无 glycin 两种构建中分别确认。
3. L3 P-01 至 P-05 达标并记录原始数据。
4. 在 X11 会话或移除 `WAYLAND_DISPLAY` 的环境中确认 M-32。
5. 记录测试环境、提交哈希与测试人，归档到发布说明或仓库 issue。
