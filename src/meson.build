imagep_localedir = get_option('localedir')
if not imagep_localedir.startswith ('/')
    imagep_localedir = join_paths (get_option('prefix'), imagep_localedir)
endif

# bindtextdomain() 的目录来自安装前缀；生成 Vala 常量，避免在 C 侧手工传递宏。
imagep_config = configure_file(
    input: 'config.vala.in',
    output: 'config.vala',
    configuration: {
        'LOCALEDIR': imagep_localedir,
        'VERSION': meson.project_version(),
    },
)

imagep_sources = files(
    'main.vala',
    'allocator-tune.c',
    'accel-helper.c',
    'application.vala',
    'window.vala',
    'image-view.vala',
    'image-loader.vala',
    'animation.vala',
    'image-list.vala',
    'i18n.vala',
)
imagep_sources += imagep_config

executable('imagep',
           imagep_sources,
           dependencies: imagep_deps,
           vala_args: imagep_vala_args,
           c_args: imagep_c_args,
           install: true)