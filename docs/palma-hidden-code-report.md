# Palma: что ещё есть в прошивке для скорости и качества (отчёт, только чтение + безопасная настройка)

Дата: 2026-12-16. Устройство: BOOX Palma (<serial>), Android 11, ядро 4.19.157-perf-g062d828d2705-dirty #74 (сборка 2025-02-10),
вендор-сборка `2025-06-17_20-38_4.0.2-rel_0617_d4b9d37036`, Magisk, модуль `onyxepd`.

---

## 1. Панель и её паспортные возможности (проверено)

Identity TCON (`/sys/class/ebc/chipid`):
`lfcpnx100-0x43400f01-GD25LB128E-0x1860c8TCONB-0x6c989a09-encry`
то есть Lattice lfcpnx100, NOR флеш GD25LB128E, прошивка TCON с шифрованием.
В ядро вкомпилированы образы TCON 9 вариантов (`_fw_lfcpnx100_tcon_fw_{91,92,94,97,98,99,9b,9c,9d}.bin`, плюс lfe5u85f — для другой ревизии платы).

Waveform `/waveform/eink_waveform.wbf`, 282231 байт:
- версия формата (mode version) 0x19, кадровая **85 Гц**, 5 bpp,
- панель: `320_R137_AFDE01_ES103TD1C1_TC`,
- температурных диапазонов **14** (0,3,6,9,12,15,18,21,24,27,30,33,38,43,48,71 C),
- **8 форм волны** (mode_num=8) — производитель в прошивке использует только часть.

Размеры декодированных LUT (байт) при комнатной температуре (слоты 0..7):

| слот | t=24C | t=30C | если 256 Б/фазу |
|---|---|---|---|
| 0 | 1 | 1 | вырожденный (пустой) |
| 1 | 1717 | 1001 | 6.7 / 3.9 фазы (~78 / 46 мс) |
| 2 | 48325 | 36461 | 188 / 142 фазы (~2.2 / 1.7 с) |
| 3,4,5 | 58005 | 44474 | 226 / 173 фазы (~2.7 / 2.0 с) |
| 6 | 73 | 73 | 0.29 фазы — самый «дешёвый» |
| 7 | 13362 | 11530 | 52 / 45 фаз (~0.6 / 0.53 с) |

Кросс-проверка: ранее измеренные 1.15–1.20 с на полный репейнт = 97–102 фазы при 85 Гц, что совпадает
со слотами 2/3 при 256 Б/фазу. Значит постоянная «256 байт на фазу» верна, а измеренные 66–117 мс
частичных обновлений = 5.6–10 фаз = слот 1 либо слот 6 с обрезкой.

Вывод по панели: **стекло умеет больше, чем включено**. В одном файле лежат:
- быстрый LUT на ~0.3–4 фазы (слоты 6 и 1),
- средний ~45–52 фазы (слот 7, это уровень GC16 ≈ 0.5 с),
- тяжёлые 140–226 фаз (слоты 2–5) — именно они уходят на полный репейнт (1.2–1.5 с).

Драйверная таблица `UpdateMode -> waveform` (`wf_trans_info` по адресу modedb+8, читается через модуль)
содержит только `0,1,2,3,4`, остальные 10 слотов = `-1`. Второй таблицы — 19 записей по 72 байта
(`ui0..ui14` → номер формы волны) — на устройстве **не используется**: глобальный селектор
`waveform_info_index` (`kbase+0x4489240`) читается как `0xffffffff`. Похоже, код, который выбирал
запись под конкретную панель/профиль, в этой сборке не вызывается. То есть 19 профилей
(в них есть слоты 5, 6, 7 — те самые быстрые формы) лежат мёртвым грузом.

## 2. Что подтверждено про «турбо» и число A2-кадров (новое, проверено на устройстве)

`OEC.setTurbo(N)` (transaction 42) транслируется **1:1** в число кадров A2 в драйвере:

    turbo=0 -> ebc_ioctl(): a2_cut_frame_num set 0 -> CMD_TCON_A2_FRAME_NUM data[0x0]
    turbo=1 -> ... set 1 -> data[0x1]
    turbo=2 -> ... set 2 -> data[0x2]
    turbo=4 -> ... set 4 -> data[0x4]
    turbo=6 -> ... set 6 -> data[0x6]
    turbo=7..32 -> ebc_ioctl(): error! a2_cut_frame_num[0, 6]  (запрос отклонён, остаётся 6)

То есть:
- потолок «турбо» = 6 задан **в ядре**, а не в UI; значения >6 фреймворк принимает и хранит
  (readback 0x20 = 32), но драйвер их отбрасывает;
- это единственный механизм «турбо» в системе: слова `turbo` в ядре нет вообще;
- `a2_mode_type` (0/1) — отдельный переключатель варианта A2, тоже уходит в TCON.

Практический смысл: 1 кадр A2 = 1/85 с = 11.8 мс. При `cut=6` из A2-волны вычитается 6 кадров;
это и есть «максимальная скорость» из UI BOOX, и она уже выбрана.

Дополнительно проверено: в режиме UI (`scheme=2`) драйвер логирует **каждое** обновление
(`[UI] update_marker[N] waveform[4] update_mode[0]`), интервал при скролле ровно ~16.5 мс
(это темп SurfaceFlinger, панель их сливает). В обычном режиме (`scheme=4`) на обновление
приходится ~1.15 с INIT-волны.

## 3. Фреймворк: полная таблица OEC (было известно частично)

`android.onyx.optimization.IOECService` — 66 транзакций (framework.jar). Мы используем 25/26, 42/43,
44/45, 46/47, 48/49, 13. **Не используются** и доступны root-шеллу:

| код | метод | что даёт |
|---|---|---|
| 1 / 8 | setEnable / isEnable | глобальный выключатель EAC (сейчас 1) |
| 3 / 9 | setSystemCTPEnable / isSystemCTPEnable | системный CTP (сейчас 1) |
| 4 / 5 | add/removePreGrantPermissionPackage | выдача пре-грантов пакетам |
| 10 / 11 | add/removeCustomOOMAdjPackage | OOM-adj для пакетов |
| 23 | getDeviceExtraConfig | JSON доп. конфига устройства |
| 24 / 27 | get/setScrollingRefreshMode | режим скролла (сейчас 0 после нашего set 27=0) |
| 28 | setIsGCAfterScrolling | чистка GC после окончания скролла |
| 29 | setAccessibilityTouchEventDelay | задержка тач-событий для accessibility |
| 30 | applyDefaultAppConfigToService | дефолтный конфиг приложений |
| 31 / 32 | set/getGlobalContrast | контраст (сейчас 30) |
| 33–36 | CFA brightness/saturation | для цветных панелей, здесь бесполезно |
| 37 / 38 | set/getMonoLevel | «моно-уровень» текста (сейчас 10) |
| 39 | getDeviceConfig(list) | JSON конфига по пакетам |
| 40 | setDeviceConfigVersionCode | версия конфига |
| 41 | getAppConfigBundle(pkg) | Bundle конфига приложения |
| 50 / 51 | get/setBwMode | BW-режим (сейчас 0) |
| 52 / 53 | get/setDitherThreshold | порог дизеринга (сейчас 128, до наших правок было 255) |
| 54 / 55 | set/getEnhance | «усиление» картинки (сейчас 1) |
| 56 / 57 | set/getUserMode | пользовательский режим (0) |
| 58 | updateSystemConfigMap | подмена системного конфига |
| 59–63 | color config/mode/parameter | цвет, для ч/б панели не нужно |
| 64 | setRoleHolderAsUser | роли |
| 65 / 66 | set/getOverlayServiceStatus | overlay-сервис |

Capability-файлы в framework-res: `palma_eac.json` (dither 128, enhanceDelta 90/threshold 2,
`allowUseRegalModePackage` = weread + kindlefc), `palma_systemui.json` (SystemUI гоняет
mode 2 turbo 0..2, верхний пресет mode 3 = Regal), `palma_config.json` (vcomPath), `eac.json`,
`eac_system.json`.

## 4. Ядро: какие ещё рычаги есть (из строк и таблицы символов образа)

Образ `boot_a` **байт-в-байт совпадает** с работающим ядром (проверено чтением памяти через модуль
по смещениям `epdc_ioctl`/`ebc_ioctl`), символы совпадают с `/proc/kallsyms`, KASLR-база
`0xffffffaada280000`.

Неиспользуемые функции драйвера (есть в ядре, никем не вызываются):
- `onyx_epdc_set_wait_interval`, `onyx_epdc_draw_mode0`, `onyx_epdc_set_pwrdown_delay`;
- `onyx_waveform_mode_customize` / `_transform` / `_transform_init`, `onyx_waveform_info_dump`,
  `onyx_get_waveform_part(_all)`, `onyx_waveform_parse_pvi/_imx`;
- `onyx_tcon_set_upd_scheme_ext`, `_ui`, `onyx_tcon_set_display_mode`, `onyx_tcon_cmd_queue`,
  `onyx_tcon_cmd_desc_malloc/triger`;
- `onyx_dithering_processing`, `onyx_do_aa_processing_v1/v2/v3` (+ day/night), `onyx_gamma_correction`,
  `onyx_ggg888_to_4bit`, `onyx_rgb888_to_4bit_handwrite_neon`;
- `onyx_android_refreash_enable` (глобальный флаг «Android refresh»), `onyx_a2_last_submit_work_func`;
- `onyx_epdc_LCDIF_*` (альтернативный путь вывода через LCDIF), `epdc_null_frame_fb_id`,
  `onyx_tcon_save_extbuf_to_disk`, `onyx_tcon_display_extbuf_*`.

TCON-команды, для которых в прошивке **нет** интерфейса из userspace:
`CONTRAST`(0x5), `FILTER_P1/P2`(0xa/0xb), `A2_THRESHOLD_WHITE/BLACK`(0xc/0xd), `AUTO_MODE_CTRL`(0x2),
`DISPLAY_MODE`(0x6), `DEBOUNCE_ENABLE`(0xe), `PM_STATE`(0x20), `WF_SEND_STATE`(0x21), `FLG_STATE`(0x22).
Вызов возможен только из ядра (`onyx_tcon_send_cmd`/`lfe5u_ctrl_send_cmd`), т.е. через наш модуль
с подтверждённой сигнатурой.

Флаги DT, которые драйвер читает, и их состояние на Palma (по образу dtbo):
| флаг | на Palma |
|---|---|
| `epdc-a2-enhance-enable` | **есть** (включён) |
| `epdc-gu-regal-enable` | отсутствует (Regal выключен) |
| `epdc-du-a2-clean-enable` | отсутствует |
| `epdc-init-mode-force-disable` | отсутствует |
| `epdc-power-fail-dont-update` | отсутствует |
| `dither-set-disable` | отсутствует (дизеринг включён) |
| `epdc-vcom-workaround-enable` | отсутствует |

Прочие свойства узла: `onyx,lfe5u_i2c` (`lfe5u_i2c@34`), `onyx,tcon-mode-support`, `onyx,sepdc_mfd`.
Cmdline: `tcon_pmic:vcom=-2700000`, `msm_drm.dsi_display0=qcom,mdss_dsi_td4330_truly_v2_video`.
DT панели: `qcom,mdss-dsi-panel-framerate` = 60 (на реальную скорость не влияет — панель идёт от 85 Гц
вейвформы), разрешение 824x1648, `qcom,mdss-dsi-panel-phy-timings` — таблица DSI (менять нельзя:
не совпадёт битрейт линии).

Отдельно: `SET_EBC_FORCE_WAVEFORM` в этой сборке — заглушка (`not achieve!`), Regal-путь в коде есть
(`regal_upd_cnt`, `force use auto waveform mode, because reagl disabled`), но выключен DT.
`addAllowUseRegalModePackage` (OEC 6) **роняет system_server** — не вызывать (ошибка прошивки
`UnsupportedOperationException` в `BaseMMKV.addToStringSet`).

## 5. Что уже используется модулем и что осталось за кадром

Используется: OEC 13/25/42/44/46/48, `ebc` scheme/a2_mode_type/update/vcom_value, пин схемы,
чистка по включению экрана, CPU-floor, ALS-подсветка, веб-UI.

Не используется (по убыванию пользы для «читать комфортно и быстро»):
1. **OEC 28 (GC после скролла)** — чистка призраков сразу после окончания прокрутки, не мешая скроллу.
2. **OEC 31/37/50/53/54** — контраст, моно-уровень, BW, порог дизеринга, enhance: качество текста,
   т.е. «меньше артефактов» без потери скорости.
3. **OEC 12 + Bundle / 30 / 41** — per-app конфиг (разные настройки для kreader и для Telegram),
   вместо одного глобального пресета.
4. **OEC 27/24** — режим прокрутки (после нашего set 27=0 readback 0).
5. **modedb (19 профилей) и `waveform_info_index`** — потенциально самый большой выигрыш
   (переключение на профиль с более дешёвой волной для полного репейнта), но селектор мёртв;
   запись в него модулем (`poke 0x4489240`) — эксперимент с риском, требует отдельного согласия.
6. **Прямой вызов `onyx_tcon_send_cmd(0x4, N)`** — обход ядерного лимита 6 кадров A2.
   Сигнатуру нужно подтвердить по дизассемблеру; без этого — не вызывать (паника при неверных аргументах).

## 6. Что применено сейчас (обратимо, `ctl.sh restore`)

    mode=2 turbo=6 gc=15 af=10 anim=0 a2_type=1
    OEC 28 (setIsGCAfterScrolling) = 1     -- чистка после скролла
    OEC 27 (scrolling refresh mode) = 0
    contrast=30 mono=10 bw=0 dither=128 enhance=1 user=0
    pin схемы: см. `ctl.sh pin on|off`; wake-GC включён

Логика: скорость уже на максимуме (turbo 6 = максимум обрезки A2, 6 из 6); дальше выигрыш даёт
не «ещё быстрее», а **снижение числа тяжёлых полных перерисовок** (gcInterval 15 вместо 120,
GC после скролла, чистка на включении) — это и есть «меньше артефактов при той же скорости».

## 7. Что осталось непроверенным (честно)

- Направление «cut» (что именно вычитается — фазы или кадры) инструментально не измерено:
  софт не даёт времени одного обновления панели, нужен внешний замер или субъективная оценка.
- Точная привязка `waveform[N]` из лога к слоту wbf не доказана (по двум замерам похоже на N-1).
- Статический xref-анализ строк образа (adrp+add) не сошёлся по адресам для части rodata,
  поэтому выводы по `a2_cut_frame_num` опираются на строки + живые логи, а не на дизассемблер.
- 19 профилей modedb: какой из них «правильный» для Palma и что делает селектор — неизвестно.
