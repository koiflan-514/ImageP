imagep_sources = files(
    'main.vala',
    'allocator-tune.c',
    'accel-helper.c',
    'application.vala',
    'window.vala',
    'image-view.vala',
    'image-loader.vala',
    'image-list.vala',
)

executable('imagep',
           imagep_sources,
           dependencies: imagep_deps,
           vala_args: imagep_vala_args,
           install: true)