# onyxepd — модуль (исходники)

Содержимое Magisk-модуля. Релизный zip собирает GitHub Actions (`tools/build_module_zip.sh`), описание проекта в корневом `README.md`.

Локальная сборка: положите `module/camprobe.jar` (его собирает CI из `module/camprobe/*.java`) и выполните `tools/build_module_zip.sh v1.1`.

Файлы: `service.sh` (загрузка), `ctl.sh` (управление), `tcon.sh` (регистры TCON), `smartd.sh` (умный профиль), `wake.sh`,
`autolight.sh`, `boostd.sh`, `cpud.sh`, `pin.sh`, `webroot/` (WebUI + CGI), `onyx_epd_api.ko` (ядерный помощник, исходники в `onyxepd_src/`).

Внимание: `ctl.sh web start` открывает порт 8420 без авторизации (CGI от root); по умолчанию выключено.
