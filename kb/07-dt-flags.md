# 07. Device tree: что включено, что выключено

ИЗ ОБРАЗА (dtbo_a, 2 FDT, парсились вручную; /proc/device-tree содержит только базовый dtb, узлов EPD там нет).

Узел EPD: `fragment@53/__overlay__/lfe5u_i2c@34` (`onyx,lfe5u_i2c`, reg 0x34), рядом `sepdc_mfd`, `onyx,tcon-mode-support`.

Булевы свойства, которые драйвер читает (по строкам ядра):
  epdc-a2-enhance-enable          — ЕСТЬ в dtbo (включено)
  epdc-gu-regal-enable            — отсутствует  → Regal выключен ("force use auto waveform mode, because reagl disabled")
  epdc-du-a2-clean-enable         — отсутствует  (чистка DU/A2 не работает)
  epdc-init-mode-force-disable    — отсутствует
  epdc-power-fail-dont-update     — отсутствует
  dither-set-disable              — отсутствует  (дизеринг включён)
  epdc-vcom-workaround-enable     — отсутствует

Прочее: cmdline `tcon_pmic:vcom=-2700000`; панель DSI `td4330_truly_v2_video`, framerate 60 (не влияет
на скорость обновлений), PHY timings (менять нельзя — разъедется битрейт DSI).

ПРОВЕРЕНО ранее: fastboot flash boot/dtbo на этом загрузчике не работает ("unknown command"),
поэтому DT-путь закрыт; флаги можно включать только правкой памяти драйвера (адреса неизвестны)
либо сборкой своего ядра.
