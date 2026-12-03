project('imagep', 'vala', 'c',
        version: '0.2.0',
        license: 'GPL-3.0-or-later',
        meson_version: '>=1.0',
        default_options: [
            'warning_level=2',
        ])

glib_dep = dependency('glib-2.0', version: '>=2.76')
gio_dep = dependency('gio-2.0', version: '>=2.76')
gobject_dep = dependency('gobject-2.0', version: '>=2.76')
gtk_dep = dependency('gtk4', version: '>=4.12')
adwaita_dep = dependency('libadwaita-1', version: '>=1.4')

# glycin 是可选依赖：glycin-2 提供帧解码 API，glycin-gtk4-2 提供 GdkTexture
# 适配层。两者必须同时存在才启用动画；任一缺失时动图降级为静态首帧。
# 注意 glycin-gtk4-2.deps 不含 glycin-2，valac 需要同时拿到两个 --pkg。
glycin_feature = get_option('glycin')
glycin_dep = dependency('glycin-2', version: '>=2.0', required: glycin_feature)
glycin_gtk4_dep = dependency('glycin-gtk4-2', version: '>=2.0',
                             required: glycin_feature)
have_glycin = glycin_dep.found() and glycin_gtk4_dep.found()

imagep_deps = [
    glib_dep,
    gio_dep,
    gobject_dep,
    gtk_dep,
    adwaita_dep,
]

# Gdk.Wayland.Display 的类型判定需要 gtk4-wayland.vapi 与 wayland-client.vapi。
# 两者没有 pkg-config 模块，只能通过 valac 的 --pkg 参数引入。
imagep_vala_args = [
    '--pkg=gtk4-wayland',
    '--pkg=wayland-client',
]

imagep_glycin_deps = []
imagep_c_args = []
if have_glycin
    imagep_deps += [glycin_dep, glycin_gtk4_dep]
    imagep_glycin_deps = [glycin_dep, glycin_gtk4_dep]
    # Vala 预处理器（valac -D），不是 C 的 -D；-D 与符号必须分开传。
    imagep_vala_args += ['-D', 'HAVE_GLYCIN']
    imagep_c_args += ['-DHAVE_GLYCIN']
endif

summary({
    'glycin': have_glycin,
}, section: 'Optional dependencies')

# Vala 生成的 C 代码带有未使用的 GObject 样板参数与属性表变量；这些不是项目
# 手写代码的警告，统一关闭以保证构建输出干净。
add_project_arguments([
    '-Wno-unused-parameter',
    '-Wno-unused-variable',
    '-Wno-unused-but-set-variable',
    # Vala 的 Intl 绑定包含 glib/gi18n-lib.h；该头要求构建期定义域名。
    '-DGETTEXT_PACKAGE="imagep"',
], language: 'c')

subdir('src')
subdir('data')
subdir('po')
subdir('tests')