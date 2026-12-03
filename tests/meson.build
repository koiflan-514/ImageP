test_deps = [
    glib_dep,
    gio_dep,
    gobject_dep,
]

# ImageLoader 的公开类型引用 Gdk.Texture，因此其测试需要 GTK4 头文件；
# 但仍不初始化 GTK，可在无显示服务器的环境中运行。
test_loader_deps = test_deps + [gtk_dep] + imagep_glycin_deps

# ImageList 的格式探测委托 Gdk.Pixbuf.get_formats()，同样只需要 GTK4 头文件，
# 不需要初始化 GTK 或显示服务器。启用 glycin 时，测试也需要同样的预处理
# 定义，才能覆盖 APNG 等 gdk-pixbuf 未枚举的动画扩展名。
test_list_deps = test_deps + [gtk_dep] + imagep_glycin_deps

# Meson 的 Vala 后端无法直接把上级目录的 .vala 源文件映射为生成 C 的目标路径，
# 因此先把被测模块复制到构建目录再参与测试编译。configure_file 会跟踪源文件
# 变化并在源文件更新时自动重新复制。
image_list_source = configure_file(
    input: '../src/image-list.vala',
    output: 'image-list.vala',
    copy: true,
)

image_loader_source = configure_file(
    input: '../src/image-loader.vala',
    output: 'image-loader.vala',
    copy: true,
)

animation_source = configure_file(
    input: '../src/animation.vala',
    output: 'animation.vala',
    copy: true,
)

test_image_list = executable('test-image-list',
                             ['test-image-list.vala', image_list_source],
                             dependencies: test_list_deps,
                             vala_args: imagep_vala_args,
                             c_args: imagep_c_args,
                             install: false)

test('test-image-list', test_image_list)

test_image_loader = executable('test-image-loader',
                               ['test-image-loader.vala',
                                image_loader_source,
                                animation_source],
                               dependencies: test_loader_deps,
                               vala_args: imagep_vala_args,
                               c_args: imagep_c_args,
                               install: false)

test('test-image-loader', test_image_loader)