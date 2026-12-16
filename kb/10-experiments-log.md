# 10. Журнал экспериментов (что проверено на живой Palma)

1. turbo ↔ число кадров A2 (ПРОВЕРЕНО)
   Команда: `service call oec_service 42 i32 N i32 1`, затем `echo 1 > /sys/class/ebc/a2_mode_type`
   (это триггерит лог), читаем `dmesg`.
   turbo 0..6 → `ebc_ioctl(): a2_cut_frame_num set N` → `CMD_TCON_A2_FRAME_NUM data[0xN]`.
   turbo 7,8,10,16,32 → `error! a2_cut_frame_num[0, 6]`, в TCON уходит 6; фреймворк хранит 32 (readback 0x20).
   Вывод: «турбо» = обрезка кадров A2, потолок 6 зашит в ядре; 1 кадр = 1/85 с = 11.8 мс.

2. Логирование обновлений (ПРОВЕРЕНО)
   При `scheme=2` (UI) драйвер печатает КАЖДОЕ обновление: `[UI] update_marker[N] waveform[4] update_mode[0]`.
   При скролле интервал ~16.5 мс (это темп SurfaceFlinger; панель сливает апдейты).
   При `scheme=4` per-update логов нет.

3. Пиннинг схемы (ПРОВЕРЕНО, ловушка)
   `echo 2 > /sys/class/ebc/scheme` и удержание → для апдейтов, которые просят волну 4,
   драйвер печатает `onyx_tcon_parse_cmd(): ui mode dont support waveform_mode[4]` и уходит на фолбэк.
   Значит pin схемы не «бесплатен»: нужен per-app режим A2, чтобы запрашиваемая волна была допустима.

4. Поведение при скролле с текущим конфигом (ПРОВЕРЕНО)
   8 быстрых свайпов: 0 полных GC-репейнтов, 0 переключений схемы, 0 предупреждений.

5. Применённый конфиг (ПРОВЕРЕНО, персистится)
   mode=2 turbo=6 gc=20 af=10 anim=0 a2type=1, OEC 28 (GC после скролла) = 1, OEC 27 = 0.
   Записано в /data/adb/onyxepd.conf; в module/service.sh добавлена обработка `oec gcscroll`.
   Откат: `sh /data/adb/modules/onyxepd/ctl.sh restore`.

6. Ранее (прошлые сессии, для истории)
   - A2/turbo не ломают панель: 40 быстрых свайпов на extreme без ошибок и перезагрузок.
   - gcInterval/antiFlicker фреймворк не клампит (999 принимается).
   - OEC 6 (Regal-пакет) валит system_server — не повторять.
   - Регал не включился: waveform не выбирается (get_waveform_mode_index = -1 для 5..13).
   - Запись в rodata-таблицу wf_trans_info через set_memory_rw = паника (дважды).
   - fastboot flash boot/dtbo недоступен на этом загрузчике.
