# 16. Итоговая настройка матрицы (ПРОВЕРЕНО глазами, 2026-12-16)

TCON (регистры через lfe5u_ctrl_send_cmd, см. 05):
- A2_THRESHOLD_BLACK (0xD) = 0xC0 — чёткие шрифты, чистая статика; 0xE0+ даёт артефакты на статике. Применяется модулем
  при загрузке и после каждого пробуждения (сон сбрасывает регистры): module/tcon.sh, `ctl.sh tcon ...`.
- WHITE, FILTER_P1/P2: разницы не видно → дефолты (0xFF, 0x20, 0x20). CONTRAST не пробовали.

Число кадров A2 (turbo = CMD_TCON_A2_FRAME_NUM): меньше = меньше фантомов, но медленнее. 0 слишком медленно; 3–4 хороший баланс.

Умный профиль (module/smartd.sh, `ctl.sh smart on|off|once|list|auto|add|del|prof|hold|release`):
- без опроса: блокирующий getevent; по вводу (не чаще раза в 3 с + перепроверка через 4 с) смотрит приложение (dumpsys activity)
  и «играет ли звук» (dumpsys audio state:started) и ставит turbo+gcInterval группы через OEC (в конфиг не пишет).
- группы в /data/adb/onyxepd.smart: reader 1/30, news 3/60, social 4/120, video 6/999, default 3/120.
  Telegram = social, при звуке = video. Статья в Telegram неотличима от чата → `ctl.sh smart hold reader`.
- Проверено на живых касаниях: Telegram→social, лаунчер→default, Moon+ Reader→reader, видео со звуком→video.
- Не работает: счётчик update_marker (kbase+0x448b200) растёт ~61/с всегда (кадры SurfaceFlinger) — для активности непригоден.
- fb-путь onyx_epdc_fb (температура, wbf) на этой плате не активен (p_onyx_par=NULL): рабочий путь DRM→TCON.
