# 01. Железо и панель

ПРОВЕРЕНО на устройстве:
- Модель: BOOX Palma (2A7B00F3), Android 11, userdebug, Magisk.
- Ядро: 4.19.157-perf-g062d828d2705-dirty #74 SMP PREEMPT, clang 10 (NDK), сборка 2025-02-10.
- Вендор: `ro.vendor.build.onyxid=2025-06-17_20-38_4.0.2-rel_0617_d4b9d37036`.
- Экран: 824x1648, 300 dpi, режим 60 fps в DisplayInfo, 16 градаций.
- Панель (по BOOX): 6.13" E Ink Carta 1200, 300 ppi.
- DSI-панель в DT: `qcom,mdss_dsi_td4330_truly_v2_video` ("td4330 v2 video mode dsi truly panel"),
  `qcom,mdss-dsi-panel-framerate` = 60, `video-mode`, есть `qcom,mdss-dsi-panel-phy-timings`.
  Кадровая из DT не управляет обновлениями: их темп задаёт waveform/TCON (85 Гц).
- TCON: Lattice `lfcpnx100`, NOR GD25LB128E, chipid `lfcpnx100-0x43400f01-GD25LB128E-0x1860c8TCONB-0x6c989a09-encry`.
  В ядро вкомпилированы образы `_fw_lfcpnx100_tcon_fw_{91,92,94,97,98,99,9b,9c,9d}` + `lfe5u85f` (другая ревизия).
- I2C: TCON на шине 1, addr 0x34 (шину держит драйвер: i2cget даёт EBUSY).
- Cmdline: `tcon_pmic:vcom=-2700000`, `androidboot.dtbo_idx=0`, `pcb_version=0`.
- Термозоны SoC: 36–38 °C в покое (важно для температурного индекса waveform).

ПРОВЕРЕНО (память): KASLR включён, `_text` (kbase) = 0xffffffaada280000 на текущей загрузке;
смещения от kbase совпадают с образом boot_a. Образ boot_a байт-в-байт совпадает с работающим ядром.

ИЗ ОБРАЗА: в даташите семейства ES103 (10.3", та же плёнка Carta): макс. 85 Гц, типовая скорость
обновления 450 мс, 16 градаций, рабочая температура 0..50 °C, контраст 12:1, VGH 28 В / VGL -20 В.
Вывод: 1.15–1.2 с на полный репейнт — не предел стекла, а выбор INIT-волны прошивкой.
