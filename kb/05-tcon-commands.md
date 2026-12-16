# 05. Команды TCON (LFE5U / lfcpnx100)

ПРОВЕРЕНО по загрузочному и рабочему логу — драйвер реально шлёт:
  0x1  CMD_TCON_GC_FULL_MODE        полный GC-репейнт (GC_FULL_MODE)
  0x2  CMD_TCON_AUTO_MODE_CTRL      data 0x3 (UI) / 0x4 (normal)
  0x4  CMD_TCON_A2_FRAME_NUM        число кадров A2 = значение turbo (0..6)
  0x6  CMD_TCON_DISPLAY_MODE        data 0/1 (UI/normal)
  0x7  CMD_TCON_UI_MODE_SET         слово режима + счётчик (0x510, 0x610, ...)
  0x8  CMD_TCON_VCOM                data 0xdc (при vcom 270)
  0x10 CMD_TCON_DEBOUNCE_PARM       data 0xa
  0x11 CMD_TCON_DEBOUNCE_THRESHOLD  data 0xff

Никогда не отправлялись (команды в драйвере есть):
  0x5  CMD_TCON_CONTRAST
  0xA  CMD_TCON_FILTER_P1
  0xB  CMD_TCON_FILTER_P2
  0xC  CMD_TCON_A2_THRESHOLD_WHITE   ← порог белого в A2 (призраки/тонкий текст)
  0xD  CMD_TCON_A2_THRESHOLD_BLACK   ← порог чёрного в A2
  0xE  CMD_TCON_DEBOUNCE_ENABLE
  0x20 CMD_TCON_PM_STATE, 0x21 CMD_TCON_WF_SEND_STATE, 0x22 CMD_TCON_FLG_STATE, 0x23 CMD_TCON_ERROR

ИСПРАВЛЕНО (2026-12-16, ПРОВЕРЕНО): `onyx_tcon_send_cmd` принимает указатель на структуру апдейта, а НЕ (cmd,data) —
вызывать его так нельзя. Команды шлёт `lfe5u_ctrl_send_cmd(ctrl, idx, data)` (kbase+0x56d3f0):
- ctrl = *(kbase+0x469dd30) (`g_lfe5u_ctrl`);
- idx — индекс в таблице на 19 записей (kbase+0x161bab4, 12 байт), НЕ номер регистра: 0x1→1, 0x2→2, 0x4→3, 0x5→4, 0x6→5,
  0x7→6, 0x8→7, 0xA→8, 0xB→9, 0xC→10, 0xD→11, 0xE→12, 0x10→13, 0x11→14, 0x20..0x23→15..18; idx0 → reg 0xE0.
- вызов через модуль: `echo "56d3f0 <ctrl_hex> <idx_hex> <data_hex>" > /sys/module/onyxepd/parameters/call`.
Дефолты (dump_reg): WHITE 0xFF, BLACK 0x00, FILTER_P1/P2 0x20, CONTRAST 0, A2_FRAME_NUM = текущее turbo.
Сон панели сбрасывает регистры к дефолтам → значения нужно применять заново после пробуждения (tcon.sh в модуле).

РЕЗУЛЬТАТ (глазами, читалка в руках): WHITE 0xE0/0x80 — разницы нет. BLACK: 0x80 тоньше, 0xC0 чётче шрифт и чистая статика,
0xE0/0xFF чётче в скролле, но на статике появляются артефакты. Итог: BLACK=0xC0 (192), включено в модуль (`ctl.sh tcon set black 192`).
FILTER_P1 0x40 — артефакты на статике не связаны с ним, не доведено (проверить отдельно P1/P2/CONTRAST).
