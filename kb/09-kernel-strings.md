# 09. Печатки драйвера как карта возможностей

ИЗ ОБРАЗА (строки из boot_a Image). Полезное, с расшифровкой:

Фичи/флаги:
  "force use auto waveform mode, because reagl disabled!"      — Regal-путь есть, гейтится DT
  "du_a2_clean_enable[%s] gu_regal_enable[%s]."                 — обе чистки гейтятся DT
  "cfa_mode[%d] a2_enhance[%d] gu_regal[%d] vcom_workaround[%d]." — четыре флага, печатаются при probe
  "ui mode dont support waveform_mode[%d]"                     — какие волны недопустимы в UI-схеме
  "Unsupport Waveform Type in mode_version[0x%X], default to original mode" — парсер wbf знает не все версии
  "waveform_file_format not support" / "Can't find any waveform file!"      — фолбэки загрузки wbf

«Турбо» и A2:
  "a2_cut_frame_num set %d." / "error! a2_cut_frame_num[%d, %d]" — установка и валидация (лимит 6)
  "regal upd check timeout", "skip -- regal_upd_cnt[%d]", "submit -- regal_upd_cnt[%d]"

Заглушки и тайминги:
  "SET_EBC_FORCE_WAVEFORM not achieve!"                        — ioctl 0x9007 ничего не делает
  "SET_EBC_SEND_UPDATE cost [%ld.%ld ms] tt1[%ld us] tt2[%ld us] point tt3[%ld us]" — стоимость апдейта
  "frame_rate=%dHZ, waveform_lookup_table_fmt = %d, waveform_mode_table_address=0x%x, mode_num=%d, temp_num=%d, gray_num=%d"
  "get_eink_screen_timing fail form dts! use default eink timing!"  — тайминги берутся дефолтные
  "ebc_set_timing_buf err! panel_width %d not support!"

Экран/буферы:
  "SET_EBC_LUT_ENABLE -- enable = %d", "SET_EBC_CAPTURE_START/STOP", "capture from epd_buffer"
  "onyx_tcon_display_extbuf_backup_from_fb", "ext_buf_sync_with_fb"

Неиспользуемые (по kallsyms) функции — см. 08-symbols.md:
  onyx_epdc_set_wait_interval, onyx_epdc_draw_mode0, onyx_epdc_set_pwrdown_delay,
  onyx_waveform_mode_customize/_transform/_transform_init, onyx_waveform_info_dump, onyx_get_waveform_part(_all),
  onyx_tcon_set_upd_scheme_ext/_ui, onyx_tcon_set_display_mode, onyx_tcon_cmd_queue/_desc_malloc/_triger,
  onyx_dithering_processing, onyx_do_aa_processing_v1/v2/v3 (+day_night), onyx_gamma_correction,
  onyx_rgb888_to_4bit*, onyx_epdc_LCDIF_*, onyx_android_refreash_enable, onyx_a2_last_submit_work_func,
  onyx_tcon_save_extbuf_to_disk, epdc_null_frame_fb_id.
