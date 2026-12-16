# onyxepd — модуль (исходники)

Содержимое Magisk-модуля. Описание проекта, возможности и установка: корневой `README.md`. Релизный zip собирает GitHub Actions (`tools/build_module_zip.sh`).

Локальная сборка: положите `module/camprobe.jar` (его собирает CI из `module/camprobe/*.java`) и выполните `tools/build_module_zip.sh v1.6`.

Файлы: `service.sh` (загрузка), `ctl.sh` (управление), `tcon.sh` (регистры TCON), `smartd.sh` (умный режим), `wake.sh` (очистка при пробуждении),
`autolight.sh` (подсветка), `boostd.sh` и `cpud.sh` (процессор), `pin.sh`, `camcct.sh` (цвет по камере), `respawn.sh`, `restart.sh`,
`webroot/` (WebUI), `onyx_epd_api.ko` (ядерный помощник, исходники в `onyxepd_src/`).
