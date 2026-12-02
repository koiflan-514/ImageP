datadir = get_option('datadir')

desktop_file = configure_file(
    input: 'io.github.imagep.ImageP.desktop.in',
    output: 'io.github.imagep.ImageP.desktop',
    copy: true,
    install: true,
    install_dir: datadir / 'applications',
)

metainfo_file = configure_file(
    input: 'io.github.imagep.ImageP.metainfo.xml.in',
    output: 'io.github.imagep.ImageP.metainfo.xml',
    configuration: {'VERSION': meson.project_version()},
    install: true,
    install_dir: datadir / 'metainfo',
)

install_data(
    'icons/hicolor/scalable/apps/io.github.imagep.ImageP.svg',
    install_dir: datadir / 'icons/hicolor/scalable/apps',
)

desktop_file_path = join_paths(meson.current_build_dir(),
                               'io.github.imagep.ImageP.desktop')
metainfo_file_path = join_paths(meson.current_build_dir(),
                                'io.github.imagep.ImageP.metainfo.xml')

desktop_file_validate = find_program('desktop-file-validate', required: false)
if desktop_file_validate.found()
    test('desktop-file-validate',
         desktop_file_validate,
         args: [desktop_file_path])
endif

appstreamcli = find_program('appstreamcli', required: false)
if appstreamcli.found()
    test('appstreamcli-validate',
         appstreamcli,
         args: ['validate', '--no-net', metainfo_file_path])
endif