project('imagep', 'vala', 'c',
        version: '0.1.0',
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