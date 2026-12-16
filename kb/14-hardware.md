# 14. Железо: что есть, что работает, чего нет

Полная версия с таблицами и дампами: `docs/palma-hardware-inventory.md`.

## Датчики (все через Qualcomm SSC / sensorservice)
- STMicro **lsm6dso**: акселерометр + гироскоп (+ uncalibrated), 1–415.97 Гц, FIFO 10000.
  Активны: автоповорот, motion_detect, gravity/linear_accel/game_rotation (виртуальные), significant motion.
  **Простаивают:** гироскоп, step detector/counter (pedometer).
- Sensortek **stk3x3x**: ALS (автоподсветка — используется) + proximity (события идут, применения нет).
- Холл `onyx-hall` (input4) — активен (обложка). `onyx-misc` (input3) — активен. Тач — FocalTech `fts_ts`.

## Камера
`cam-sensor0`, sensor_id 0x3109, addr 0x20 на cci0; OPE/ISP/CSIPHY(3)/actuator/flash-dev подняты,
`CAM_START_DEV Success`. Узлы: video0 cam-req-mgr, video1 cam_sync, video2 sde_rotator,
video32/33 — Venus-декодер (HW-декод видео есть, но приложениями не факт что используется).

## Светодиоды (все пишутся, проверено записью)
`led:torch_0/1` max 500 — фонарик; `led:flash_0/1` max 1500 — вспышка; `leds/red|green|blue` max 255 —
RGB-индикатор (сейчас синий стоит в 255 с триггером timer, никакой логики за этим нет);
`leds/mmc0::` — активность microSD.
ВАЖНО (проверено визуально): RGB-индикатор **не распаян** — запись brightness проходит, DT полный
(`qcom,tri-led`, у синего `onyx,indicate-system-run`), но ни один цвет не светится. Вибромотор
(`qcom,vibrator@5700`) в DT есть, но `status=disabled` и `timed_output` пуст.

## Питание/АЦП/термо
power_supply: battery, bms, main, pc_port, usb (USB_PD). АЦП PMI632 (vbat 4420 мВ, bat_id, bat_therm)
и PM6125 (die 45.3, ufs 45.4, camera_flash 40.6, quiet 38.0, xo 43.0, chg 41.2, skin 43.3, conn 27.8).
52 thermal-зоны, включая mdm-0/mdm-1 (виртуальные зоны модема).

## Чего в DT есть, а железа нет (проверено)
- `chipsailing_fp`, `fortsense-fp.0` — дактилоскопии нет (ни dmesg, ни input, ни /dev).
- `pa_therm0` = **-40000**, `rf_pa1_therm` = **-40000** — терморезисторы RF-усилителей не распаяны.
  Это аппаратное подтверждение, что cellular RF-тракта нет.
- `/dev/at_mdm0` — запись `AT` даёт `Connection timed out`, glink-канал модема не поднимается.
- SIM/UIM: нет узлов в DT, нет UIM-пинмукса и драйвера; `baseband=apq`.

## Чего нет вообще
Магнитометр, барометр, NFC, ИК, пульсометр, дактилоскопия, сотовый модем с RF.
Слот в корпусе — microSD (mmc0), не SIM.

## USB-C
`typec/port0`: dual role, sink, data_role device/host, PD revision 0, accessory modes none.
DP-alt-mode не заявлен → видеовыхода нет. FSA4480 — аналоговый аудиоключ.

## Ограничение
`debugfs` не монтируется (mount блокируется), GPIO/pinmux напрямую не посмотреть.