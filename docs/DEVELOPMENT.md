# ImageP 开发指南

本文档描述 ImageP 的本地开发环境、构建、运行、调试、测试与安装流程。编码规则
见 [CODING_STYLE.md](CODING_STYLE.md)，测试细节见 [TESTING.md](TESTING.md)，
需求基线见 [SPEC.md](SPEC.md)。

---

## 1. 项目简介

ImageP 是一个轻量图片查看器：GTK4 + Vala，仅支持 Linux Wayland。
应用 ID 为 `io.github.imagep.ImageP`，可执行文件为 `imagep`，Vala 命名空间为
`ImageP`，版本 `0.2.0`，许可证 `GPL-3.0-or-later`。

---

## 2. 环境要求

| 组件 | 最低版本 | 说明 |
| --- | --- | --- |
| Linux | — | 仅 Wayland 会话；X11 不受支持 |
| valac | 0.56 | Vala 编译器 |
| meson | 1.0 | 构建系统 |
| ninja | — | 构建后端 |
| glib / gio / gobject | 2.76 | 基础库 |
| gtk4 | 4.12 | UI 工具包 |
| libadwaita-1 | 1.4 | GNOME 风格控件 |
| gdk-pixbuf | 随 GTK4 | 静态图片解码；格式取决于已安装 loader |
| glycin-2 / glycin-gtk4-2（可选） | 2.0 | 动图帧播放与 APNG；两者同时存在才启用，可降级 |
| gettext | — | 构建期 `xgettext` / `msgfmt`，用于生成 POT 与编译 `.mo` |
| pkg-config | — | 依赖探测 |

实测开发环境（基准环境）：

| 组件 | 版本 |
| --- | --- |
| 发行版 | CachyOS（Arch 系） |
| 会话 | niri（Wayland） |
| valac | 0.56.19 |
| GTK | 4.24.2 |
| libadwaita | 1.10.0 |
| glib | 2.90.2 |
| meson | 1.12.1 |
| ninja | 1.13.2 |

性能指标以该环境为准：冷启动 < 500 ms、4K JPEG 打开到显示 < 1 s、
空闲 CPU ≈ 0、仅当前图片纹理驻留内存。

---

## 3. 安装依赖

### Arch / CachyOS

```bash
sudo pacman -S --needed vala meson ninja gtk4 libadwaita gettext
```

### Debian / Ubuntu

```bash
sudo apt install valac meson ninja-build libgtk-4-dev libadwaita-1-dev gettext
```

注意：Debian 12（bookworm）的 GTK 4.8 与 libadwaita 1.2 低于本项目下限，
请使用 Debian 13（trixie）或更新版本，或启用满足版本要求的 backports。

### Fedora

```bash
sudo dnf install vala meson ninja-build gtk4-devel libadwaita-devel gettext
```

动图播放是可选功能：需要提供 `glycin-2.pc` 与 `glycin-gtk4-2.pc` 的
glycin 2.x 开发包（参考环境为 2.2.6）。缺失时默认 `-Dglycin=auto` 会自动
降级为静态首帧，构建不会失败。

安装后建议核对版本：

```bash
valac --version
meson --version
pkg-config --modversion gtk4
pkg-config --modversion libadwaita-1
pkg-config --modversion glib-2.0
```

`pkg-config` 必须能返回 `gtk4 >= 4.12` 与 `libadwaita-1 >= 1.4`，否则
`meson setup` 会直接失败。动图播放另需：

```bash
pkg-config --modversion glycin-2 glycin-gtk4-2
```

两者都必须存在；`glycin-gtk4-2` 的 `deps` 不包含 `glycin-2`，Meson/valac
需要同时拿到两个模块。

---

## 4. 获取源码与构建

```bash
git clone <仓库地址> ImageP
cd ImageP
```

首次配置并构建：

```bash
meson setup build
ninja -C build
```

`meson setup build` 默认使用 `debug` 构建类型，适合日常开发。构建产物为
`build/src/imagep`。

也可使用 Meson 的封装命令：

```bash
meson compile -C build
```

修改构建选项后重新配置：

```bash
meson configure build
meson setup --reconfigure build
```

彻底重建（会删除构建目录内容）：

```bash
meson setup --wipe build
```

### 4.1 glycin 动画后端与降级构建

`glycin` 是 Meson feature 选项（`meson_options.txt`），控制动图播放：

```bash
# 默认：探测 glycin-2 + glycin-gtk4-2，缺失时自动降级（静态首帧）
meson setup build

# 强制启用：依赖缺失时 configure 直接失败
meson setup build -Dglycin=enabled

# 完全禁用：不探测依赖，所有图片走静态 PixbufLoader
meson setup build -Dglycin=disabled
```

语义：

- 仅当两个 pkg-config 模块 `glycin-2` 与 `glycin-gtk4-2` **同时**存在时，
  `have_glycin` 为真；Vala 侧得到 `-D HAVE_GLYCIN`，启用
  `src/animation.vala` 的帧 API 与 `ImageLoader` 的动画分流。
- 启用后只有具备动画能力的格式（GIF / WebP / AVIF / JXL / APNG）走
  `Gly.Loader`，首帧 `delay_us == 0` 时仍按静态处理；PNG/JPEG 等静态格式
  保持 `Gdk.PixbufLoader` 路径，行为与性能不变。
- 禁用或依赖缺失时，动图显示静态首帧，`LoadResult.is_animated == false`、
  `animation == null`，不崩溃、不影响导航/缩放。
- 单元测试会跟随该选项变化：启用时 24 个用例（含 3 个动画用例与 1 个
  APNG 目录过滤用例），禁用时 20 个用例。

降级构建与测试（可放在仓库外目录，避免污染主构建）：

```bash
meson setup /tmp/imagep-noglycin -Dglycin=disabled
ninja -C /tmp/imagep-noglycin
meson test -C /tmp/imagep-noglycin
```

---

## 5. 运行

```bash
# 空状态启动
./build/src/imagep

# 打开指定图片
./build/src/imagep ~/Pictures/photo.jpg
```

说明：

- 接受 0 个或 1 个文件参数；多于 1 个时只用第一个（v0.2 不支持批量）。
- 相对路径按当前工作目录解析；`~` 由 shell 展开。
- 参数为目录、文件不存在或无法解码时，窗口仍会启动并按 SPEC FR-10 弹出
  Toast，不会以非零退出码拒绝启动。
- 应用为单实例：已运行时再次执行 `imagep <文件>` 会把文件转发给现有窗口。

---

## 6. 调试构建

显式使用 debug 构建：

```bash
meson setup build --buildtype=debug
# 或对已有构建目录：
meson configure build -Dbuildtype=debug
ninja -C build
```

输出 GLib 调试日志：

```bash
G_MESSAGES_DEBUG=all ./build/src/imagep photo.jpg
```

只关注项目日志时可使用项目日志域（若代码中设置了 `G_LOG_DOMAIN`）：

```bash
G_MESSAGES_DEBUG=ImageP ./build/src/imagep photo.jpg
```

让警告直接中止进程，便于定位 GTK 使用错误：

```bash
G_DEBUG=fatal-warnings ./build/src/imagep photo.jpg
```

使用 gdb：

```bash
gdb --args ./build/src/imagep photo.jpg
```

性能验收必须使用 **Release** 构建，不使用调试器：

```bash
meson setup build-release --buildtype=release
ninja -C build-release
./build-release/src/imagep photo.jpg
```

---

## 7. Wayland 要求与启动守卫

ImageP 仅支持 Wayland。启动流程固定为：

1. 在**任何 GTK 初始化之前**设置
   `GLib.Environment.set_variable ("GDK_BACKEND", "wayland", true)`。
2. GTK 初始化后检查 `Gdk.Display.get_default ()` 是否为 `Gdk.WaylandDisplay`
   实例。
3. 检查失败（display 为 `null` 或非 Wayland）时，向 `stderr` 输出包含
   `ImageP requires a Wayland session` 的错误，并以退出码 `1` 退出；不得创建
   窗口、不得弹出 GUI 错误框。
4. 不提供绕过守卫的编译选项或环境变量。外部设置的 `GDK_BACKEND=x11` 会被
   程序覆盖为 `wayland`。

确认当前会话：

```bash
echo "$XDG_SESSION_TYPE"   # 期望：wayland
echo "$WAYLAND_DISPLAY"    # 期望非空，例如 wayland-1
echo "$XDG_RUNTIME_DIR"    # 期望非空
```

在 X11 会话或没有 Wayland display 的环境中启动，进程应以退出码 1 结束，
且 stderr 有明确提示：

```bash
./build/src/imagep
echo $?   # 期望：1
```

这是**预期行为**，不是缺陷。开发与人工测试必须在真实 Wayland 会话（本项目
基准为 niri）中进行。

---

## 8. 运行测试

单元测试不需要显示服务器，可在无 `WAYLAND_DISPLAY` 的环境运行：

```bash
meson test -C build
```

常用选项：

```bash
# 显示每个用例的输出
meson test -C build --verbose

# 失败时打印完整日志
meson test -C build --print-errorlogs

# 只运行某个测试
meson test -C build test-image-list
meson test -C build test-image-loader
```

全部通过时命令退出码为 0。测试分层、用例清单与人工检查表见
[TESTING.md](TESTING.md)。

---

## 9. 安装与打包

安装到 Meson 配置的前缀（默认 `/usr/local`）：

```bash
sudo ninja -C build install
```

或：

```bash
sudo meson install -C build
```

打包或沙箱安装时使用 `DESTDIR`：

```bash
DESTDIR="$PWD/stage" ninja -C build install
```

发行版打包建议在配置时指定前缀：

```bash
meson setup build --prefix=/usr --buildtype=release
ninja -C build
DESTDIR="$PWD/pkgdir" ninja -C build install
```

安装内容（见 SPEC NFR-11）：

| 类型 | 目标目录 |
| --- | --- |
| 可执行文件 | `bindir`（`/usr/bin/imagep`） |
| desktop 文件 | `datadir/applications` |
| AppStream metainfo | `datadir/metainfo` |
| SVG 图标 | `datadir/icons/hicolor/scalable/apps` |

卸载：

```bash
sudo ninja -C build uninstall
```

若系统提供 `appstreamcli`，可校验 metainfo：

```bash
appstreamcli validate data/io.github.imagep.ImageP.metainfo.xml
```

（若文件为 `.in` 模板，请校验构建目录中生成后的文件。）

---

## 10. 常见问题

### 10.1 `Dependency "gtk4" not found` 或版本过低

```bash
pkg-config --modversion gtk4
```

必须 ≥ 4.12。版本不足时升级发行版或安装更新的 GTK4 开发包；不要通过修改
`meson.build` 降低下限来绕过。

### 10.2 `Dependency "libadwaita-1" not found`

确认安装的是开发包（Arch 的 `libadwaita`、Debian 的
`libadwaita-1-dev`、Fedora 的 `libadwaita-devel`），且版本 ≥ 1.4：

```bash
pkg-config --modversion libadwaita-1
```

### 10.3 找不到 `valac` 或 VAPI

```bash
which valac
valac --version
pkg-config --variable=vapidir
```

缺少 `glib-2.0.vapi`、`gtk4.vapi` 通常说明只装了运行库而未装开发包，请按
第 3 节安装对应开发包。

### 10.4 非 Wayland 会话下启动即退出（退出码 1）

这是 Wayland 守卫的预期行为。切换至 Wayland 会话，或检查
`WAYLAND_DISPLAY`、`XDG_RUNTIME_DIR` 是否设置。不要尝试用
`GDK_BACKEND=x11` 绕过。

### 10.5 某些图片提示不支持格式

ImageP 的格式集合来自 `Gdk.Pixbuf.get_formats ()` 的运行时枚举结果，而不是
`gdk-pixbuf-query-loaders` 的输出。**两者的口径不同**：

- `gdk-pixbuf-query-loaders` 只列出 `loaders.cache` 中的**外部模块**（`.so`）；
- Arch 的 gdk-pixbuf 2.44+ 经**内置 glycin 后端**提供 WebP/AVIF/HEIC/JXL/SVG/
  QOI/EXR/DDS 等格式，它们不出现在 `gdk-pixbuf-query-loaders` 输出里。
  参考环境上该命令只看到 `Digital camera RAW`，但 `Gdk.Pixbuf.get_formats ()`
  实际返回 29 个条目、24 种格式。

因此诊断时应直接枚举运行时格式。Python（PyGObject）探针：

```bash
python3 - <<'EOF'
import gi
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf

for fmt in GdkPixbuf.Pixbuf.get_formats():
    print(fmt.get_name(),
          ','.join(fmt.get_mime_types() or []),
          ','.join(fmt.get_extensions() or []))
EOF
```

Vala 探针（与项目同栈）：

```vala
void main () {
    foreach (var fmt in Gdk.Pixbuf.get_formats ()) {
        stdout.printf ("%s\t%s\n", fmt.get_name (),
                       string.joinv (",", fmt.get_mime_types ()));
    }
}
```

```bash
valac --pkg gdk-pixbuf-2.0 formats.vala -o formats && ./formats
```

期望能看到 `webp`、`avif`、`heic`、`jxl`、`svg`、`qoi`、`openexr`、`dds`
等条目。若某格式缺失：

- **AVIF/HEIC/HEIF**：确认 `libheif` 已安装（Arch：`pacman -Q libheif`）；
  glycin 的 HEIF 加载器依赖它。必要时重装 `gdk-pixbuf2` / `glycin`。
- **WebP/JXL/QOI/EXR/DDS/SVG**：确认 `gdk-pixbuf2` 版本 ≥ 2.44 且依赖了
  `glycin`（`pacman -Qi gdk-pixbuf2` 的“依赖于”字段应包含 glycin）。
- 只有外部模块缺失时才需要 `sudo gdk-pixbuf-query-loaders --update-cache`
  重建缓存；该命令对内置 glycin 格式无影响。

**不要安装 `webp-pixbuf-loader`**：Arch 的 glycin 后端已覆盖 WebP，额外安装
该外部模块是冗余的，而且它会向 WebP loader 注入 `audio/x-riff` MIME，污染
desktop 文件关联与文件管理器判断。若已安装，移除后重建 loader 缓存即可。

### 10.6 `meson` 找不到 `ninja`

安装 ninja（Arch：`ninja`；Debian/Ubuntu：`ninja-build`；Fedora：
`ninja-build`），确认 `ninja --version` 可执行。

### 10.7 构建目录状态异常

优先重新配置；仍失败时彻底重建：

```bash
meson setup --reconfigure build
meson setup --wipe build
ninja -C build
```

### 10.8 vala-lint 未安装

vala-lint 是可选检查工具；未安装不影响构建与测试。安装方式见
<https://github.com/vala-lang/vala-lint>。

---

## 11. 项目结构速览

```text
ImageP/
├── meson.build                     # 顶层构建定义
├── meson_options.txt               # 可选构建选项（如有）
├── README.md
├── src/
│   ├── meson.build
│   ├── main.vala                   # 入口、gettext 初始化、Wayland 守卫
│   ├── config.vala.in              # 生成 ImageP.LOCALEDIR
│   ├── i18n.vala                   # GETTEXT_PACKAGE 与 _()
│   ├── application.vala            # ImageP.Application : Adw.Application
│   ├── window.vala                 # ImageP.Window : Adw.ApplicationWindow
│   ├── image-view.vala             # ImageP.ImageView : Gtk.Widget（含帧循环）
│   ├── image-loader.vala           # ImageP.ImageLoader : GLib.Object
│   ├── animation.vala              # ImageP.Animation : glycin 帧流
│   └── image-list.vala             # ImageP.ImageList : GLib.Object
├── po/
│   ├── meson.build                 # i18n.gettext('imagep')
│   ├── POTFILES.in
│   ├── LINGUAS
│   ├── imagep.pot
│   └── zh_CN.po
├── tests/
│   ├── meson.build
│   ├── test-image-list.vala
│   └── test-image-loader.vala
├── data/
│   ├── meson.build
│   ├── io.github.imagep.ImageP.desktop.in
│   ├── io.github.imagep.ImageP.metainfo.xml.in
│   └── icons/hicolor/scalable/apps/io.github.imagep.ImageP.svg
├── docs/
│   ├── SPEC.md
│   ├── ARCHITECTURE.md
│   ├── CODING_STYLE.md
│   ├── DEVELOPMENT.md
│   └── TESTING.md
├── CONTRIBUTING.md
├── CHANGELOG.md
├── LICENSE
├── .editorconfig
└── .gitignore
```

模块职责：

| 类型 | 职责 |
| --- | --- |
| `ImageP.Application` | 应用生命周期、单实例、GActions、Wayland 检查、About/快捷键窗口 |
| `ImageP.Window` | 窗口布局、HeaderBar、状态条、Toast、快捷键与文件打开 |
| `ImageP.ImageView` | 自绘 `snapshot`、缩放/平移手势与锚点计算；动图帧定时与预取 |
| `ImageP.ImageLoader` | 工作线程解码 `Gdk.Pixbuf`（或 glycin 动画回顾），主线程生成 `Gdk.Texture`，`GCancellable` |
| `ImageP.Animation` | 封装 glycin `Image`/`Frame` 帧流，串行请求、错误归一化 |
| `ImageP.ImageList` | 同目录枚举、过滤（含 glycin 动画扩展名）、自然排序、循环导航 |

更详细的模块契约见 [ARCHITECTURE.md](ARCHITECTURE.md)。

---

## 12. 提交前的本地检查

```bash
ninja -C build
meson test -C build
# 可选（已安装 vala-lint 时）
vala-lint -d src
vala-lint -d tests
```

然后在真实 Wayland 会话中执行 [TESTING.md](TESTING.md) 里与改动相关的 L2
人工检查项。提交信息与 PR 流程见 [CONTRIBUTING.md](../CONTRIBUTING.md)。

---

## 13. 翻译工作流（i18n）

界面文案以英语为源语言，经 `src/i18n.vala` 的 `_()` 调用 gettext。仅**用户可见**
字符串使用 `_()`；日志、`debug()`、`warning()` 与面向开发者的错误细节保持英文，
不进入 POT。

### 13.1 更新消息模板

修改含 UI 文案的源文件后，重新提取 POT：

```bash
ninja -C build imagep-pot
```

产物为 `po/imagep.pot`。只有 `po/POTFILES.in` 中列出的文件会被扫描；新增含 UI
文案的源文件时必须同步加入该清单。

### 13.2 更新已有翻译

把新 msgid 合并进 `po/zh_CN.po`（保留已有译文，新条目标记为 fuzzy/空）：

```bash
ninja -C build imagep-update-po
# 或：msgmerge --update po/zh_CN.po po/imagep.pot
```

逐条翻译并删除 `fuzzy` 标记。规范术语：Zoom=缩放、Fit=适应窗口、
Original Size=原始大小、Fullscreen=全屏、Shortcuts=快捷键、About=关于、
Quit=退出、Open Image=打开图片、Previous/Next Image=上一张/下一张。
`%s`、`%d` 等占位符与原文必须一致；带 `_` 的 mnemonic 需保留。

### 13.3 校验

```bash
# 语法与格式占位符检查（退出码必须为 0）
msgfmt --check --check-format -o /dev/null po/zh_CN.po

# 必须无输出：无未翻译条目
msgattrib --untranslated --no-obsolete po/zh_CN.po

# 必须无输出：无 fuzzy 条目
grep -n 'fuzzy' po/zh_CN.po
```

`ninja -C build` 会把 `po/zh_CN.po` 编译为
`build/po/zh_CN/LC_MESSAGES/imagep.mo`；`ninja -C build install` 安装到
`<localedir>/zh_CN/LC_MESSAGES/imagep.mo`。

### 13.4 新增语言

1. 在 `po/LINGUAS` 中添加语言代码（每行一个，例如 `de`）。
2. 从模板初始化：

   ```bash
   msginit --locale=de --input=po/imagep.pot --output-file=po/de.po
   ```

3. 完成翻译并删除 fuzzy；按 13.3 节校验。
4. 重新运行 `meson setup --reconfigure build`（或直接 `ninja -C build`），
   确认 `.mo` 生成并在安装清单中。
5. 用对应 locale 实测：

   ```bash
   LANG=de_DE.UTF-8 ./build/src/imagep
   ```

注意：`build/` 使用 `--prefix` 指向的 `localedir`；从未安装的构建目录运行时，
若翻译未安装到该前缀，界面会回退英文。可用 `build-install` 或直接安装后验证。
