# 17. BT-кодеки: что реально можно включить на Palma (WCN3990)

## Итог по факту

| Кодек | В системе | В рантайме | Как работает |
|---|---|---|---|
| SBC | да | да, выбирается | стек, CPU |
| AAC | да | да | стек, CPU |
| aptX | да | да (priority 4001) | offload в контроллере |
| aptX TWS+ | да | да (priority 5001, config Invalid) | offload |
| aptX HD | код есть | **нет** | HD-кодеки отсекаются по типу SoC |
| LDAC | код + libldacBT_enc/abr + LdacModule.so.1 | **нет** | то же |

Ключевой вывод: библиотеки LDAC на месте, но стек Qualcomm не добавляет LDAC/aptX HD
в список локальных возможностей, потому что в нём есть проверка «HD codecs are not
supported for this SOC type» для нашего типа чипа (cherokee = WCN3990, BT 5.0).

## Что проверено и не дало результата

- libldacBT_enc.so / libldacBT_abr.so в /vendor/lib64 и /system_ext/lib64 — без эффекта.
- `Codecs = SBC,AAC,aptX,aptX-HD,LDAC` в /data/misc/bluedroid/bt_config.conf — игнорируется
  (это список для sink/парсинга, а не источник source-списка).
- offload off (persist.bluetooth.a2dp_offload.disabled=true) и on — одинаково.
- `persist.vendor.bt.a2dp.ldac_96k_support` true/false — без эффекта (это 96 кГц, не наличие).
- Донорский стек (libbluetooth_qti.so + jni из дампа lime, Android 11 QSSI) — Bluetooth
  не поднимается.
- Донорский Bluetooth.apk (MIUI-сборка) — system_server не стартует, RescueParty,
  падение в recovery. Вывод: приложение и стек — пара; в одиночку не меняются.

## Что известно про сам стек (libbluetooth_qti.so, /system_ext/lib64, 4 222 440 б)

- Строки-якоря: «LDAC enabled in HW mode», «LDAC enabled in SW mode»,
  «LDAC disabled in both SW and HW mode», «cannot open LDAC encoder library %s»,
  «HD codecs are not supported for this SOC type», «Both SoC and remote supports <codec>,
  append to supported_codecs conf», «bta_av_co_check_and_add_soc_supported_codecs».
- Названия SoC («cherokee») в бинаре отсутствуют — тип приходит числом, имя нигде
  не сопоставляется, поэтому подменить SoC пропсом нельзя.
- Единственный LDAC-проп в стеке — persist.vendor.bt.a2dp.ldac_96k_support.

## Сделанный патч (не помог, но задокументирован)

Найдена ветка, которая при «SoC не поддерживает HD» отбрасывает кодеки с именем
`aptX-HD` (строка @0x2b30d) и `LDAC` (@0x5acb5): лог @0x27378c, затем безусловный
переход на «следующий кодек».

- Файл: /system_ext/lib64/libbluetooth_qti.so, VMA == файловый offset (второй PT_LOAD).
- Правка: 0x273794, было `b 0x2739fc` (пропуск), стало `b 0x2737c8` (обычная обработка).
  Байты: `9a 00 00 14` → `0d 00 00 14`.
- Результат: Bluetooth стартует, но список кодеков не меняется → это путь парсинга
  конфигурации, а не источник списка для приложения.
- Модуль: /data/adb/modules/btldac (полезная нагрузка system/system_ext/lib64/).
  Отключён файлом `disable`. Локальная копия: ~/Downloads/Oasis/btldac/,
  патченный .so: /tmp/lbs_patched.so (пересобирается из стока правкой 4 байт).

## Куда копать дальше

1. Найти в бинаре таблицу возможностей SoC (`bta_av_co_soc_cfg`) — статический массив
   {soc_type, маска кодеков}. Наш набор (SBC|AAC|aptX|aptX-TWS+) — это маска без HD-битов;
   правка маски должна дать LDAC/aptX HD в списке.
2. После появления кодека в списке проверить, реально ли идёт звук: в SW-режиме стек
   использует libldacBT_enc.so (файл на месте), в HW — offload в контроллере.
3. Учесть: aptX HD и LDAC в HW-режиме упираются в контроллер; WCN3990 официально
   заявляет aptX/aptX HD, LDAC у Qualcomm исторически SW-путём.

## Откат и восстановление

- Отключить патч: `touch /data/adb/modules/btldac/disable` и перезагрузка.
- Полностью убрать: `rm -rf /data/adb/modules/btldac`.
- Если после правок стека/приложения система ушла в recovery (RescueParty):
  загрузка в safe mode Magisk — держать «Громкость вниз» с момента появления логотипа;
  в safe mode модули отключены, затем удалить каталог модуля и перезагрузиться.
- После safe mode Magisk ставит `disable` во ВСЕ модули и выключает Zygisk:
  вернуть — `rm -f /data/adb/modules/*/disable` и
  `magisk --sqlite "UPDATE settings SET value=1 WHERE key='zygisk'"`.

## Побочное: «Приложение System не отвечает» на загрузке

- В /data/anr только «Waiting Channels» без Java-стеков; ro.boot.bootreason =
  reboot,userrequested (то есть падений нет).
- Появляется на каждой загрузке, требует нажатия «Ждать».
- Первый подозреваемый — модули, поднимающиеся одновременно (Vector/Zygisk, Frosty,
  onyxepd) + подгрузка BT-стека. Диагностика: отключать по одному и смотреть, уходит ли.

## Проверено позже (без результата)

### Приоритеты кодеков
SBC 7001 > aptX TWS+ 5001 > aptX 4001 > AAC 1001. Задаются в приложении Bluetooth
(строки `a2dp_source_codec_priority_sbc|aac|aptx|aptx_hd|aptx_tws|ldac|aptx_adaptive` в dex),
не из конфигов. Проверено: `settings put global|secure <ключ>` и `setprop <ключ>` —
приоритеты не меняются, значения жёстко зашиты. Переставить SBC вниз можно только
патчем APK (не делали).

### Offload-свойства и свойства SoC
- `persist.bluetooth.a2dp_offload.cap` = `sbc-aac-ldac` (aptx/aptxhd убраны) — aptX из списка
  не исчезает, то есть приложение/стек берут возможности не из этого свойства.
- `persist.vendor.btstack.enable.twsplus=0` — без изменений.
- `persist.vendor.qcom.bluetooth.soc` = `rome` → BT включается, но список кодеков пуст;
  = `wcn3990` → Bluetooth виснет в `BLE_TURNING_ON`, и после этого чип остаётся
  неинициализированным до полной перезагрузки (список A2DP пуст, кнопка «Подключить
  устройство» неактивна). Вывод: свойство трогать нельзя, только cherokee.

### Прошивка контроллера (BTFM)
BT-HAL (`/vendor/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so`) отправляет
`HCI_VS_GET_ADDON_FEATURES_SUPPORT` — набор возможностей запрашивается у самого чипа;
там же версии `CHEROKEE_VER_2_0 … 3_2_UMC`. Стек логирует `features mask: %x`
(`btif_vendor_update_add_on_features`), маска — байтовый блоб переменной длины.

Подмена на upstream-прошивки из linux-firmware (qca/crbtfw21.tlv 177 060 и crnv21.bin 4 587
вместо родных 229 860 и 4 710) через `mount -o rw,remount /vendor/bt_firmware` (vfat, sde5):
Bluetooth стартует, но список кодеков тот же (SBC, AAC, aptX, aptX TWS+). Родные файлы
возвращены; бэкап — /data/local/tmp/btfm_backup/ и /tmp/orig_*.{tlv,bin} на маке.

### Что это значит
Ни прошивка, ни свойства, ни конфиг, ни библиотеки список не меняют. Остаётся фильтр
внутри стека/приложения: список локальных возможностей — это SBC, AAC, aptX, aptX TWS+,
то есть маска SoC без HD-битов, и найти её статически пока не удалось (таблицы-массива
в .rodata/.data нет; приоритеты и `Codecs = SBC,AAC` пишутся приложением).

Сопутствующий факт: приложение пишет в bt_config.conf `Codecs = SBC,AAC` — это ровно то,
что отдаёт стек, значит источник — стек, а не приложение.

## Настоящий гейт найден: байт возможностей чипа (features[1])

Цепочка целиком:

1. HAL `/vendor/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so` в
   `UartController::Init` берёт список возможностей из `PatchDLManager::GetAddOnFeatureList()`
   и копирует 4 байта в объект по смещению +0x304 (features[0..3]), длину — в +0x308.
   Копирование: `0x45ea4 ldrh w8,[x23]`, `0x45eb0 strh w8,[x0],#5`.
2. Приложение получает этот массив в `AdapterProperties.updateSocFeatureSupport(byte[] val)`:
   `val[1]` — биты кодеков источника: SBC=1, MP3=2, AAC=4, LDAC=8, aptX=16, aptX-HD=32,
   aptX-Adaptive=64, aptX-TWS+=128. У нас `val[1] = 0x95` (SBC|AAC|aptX|TWS+).
3. `AdapterService.isSplitA2DPSourceLDAC()`:
   `(!isAddonFeaturesCmdSupported() && BT_SOC.equals("cherokee")) || mSplitA2DPSourceLDAC`
   — команда add-on features поддерживается, значит решает бит: 0x08 не выставлен → приоритет
   LDAC = -1 → кодек вообще не создаётся (в дампе нет секции `A2DP LDAC State`).
   То же для aptX HD (бит 0x20) и aptX Adaptive (0x40).

Итог: наушники предлагают SBC+AAC+LDAC (подтверждено разбором btsnoop на читалке:
ответы AVDTP Get All Capabilities — SBC, AAC, Sony vendor 0x012D codec 0x00AA), стек это
кэширует (`Codecs = SBC,AAC,LDAC` в bt_config.conf), а приложение выкидывает LDAC и aptX HD
из-за бита в возможностях чипа.

## Патч HAL: подмена features[1]

В `hal.so` (`android.hardware.bluetooth@1.0-impl-qti.so`, 540 760 б) сделано:

- `0x45eb0`: `strh w8,[x0],#5` (`08 54 00 78`) → `b 0x366e0` (`0c c4 3f 14`)
- код-кейв `0x366e0` (2336 байт нулей между функциями):
  `movz w9,#0x2800` (`09 00 85 52`), `orr w8,w8,w9` (`08 01 09 2a`),
  `strh w8,[x0],#5` (`08 54 00 78`), `b 0x45eb4` (`f2 3d 00 14`)

0x2800 = биты 0x08 (LDAC) и 0x20 (aptX HD) в байте 1. Патч кладётся в модуль как
`/data/adb/modules/btldac2/vendor/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so`
(Magisk overlay на /vendor, требует перезагрузки).

## Что проверено и НЕ помогло (фон)

`persist.vendor.qcom.bluetooth.a2dp_offload_cap` — реальный источник вендорских кодеков.
Проверено: значение `sbc-aac-ldac` → в списке остаются только SBC и AAC, aptX и aptX TWS+
исчезают. Обратная замена на `sbc-aptx-aptxtws-aptxhd-aac-ldac` возвращает их.

При этом токены `ldac` и `aptxhd` в строке есть, но в список не попадают → после разбора
строки стоит дополнительный фильтр по маске возможностей SoC/чипа (биты байта: 0 SBC,
2 AAC, 3 LDAC, 4 aptX, 5 aptX HD, 7 aptX TWS+). У нашего чипа биты 3 и 5 не выставлены.

Разбор строки (имя → тип кодека) найден в стеке по адресу 0x113980: SBC→0, AAC→2, aptX→8,
aptX-HD→9, LDAC→4 (через cset/lsl). Второй такой же разбор — 0x113d14.

## Проба «вызывается ли инициализация LDAC»

В начало функции инициализации конфига LDAC (0x267718) вставлен `brk #0` (байты
`00 00 20 d4`). Результат: процесс com.android.bluetooth падал и перезапускался
(в dumpsys pid менялся, состояние висело на BLE_TURNING_ON, пользователь видел
«ошибка Bluetooth»), системных tombstone не создавалось. Вывод: функция **вызывается**
при старте стека. Значит узкое место — не вызов инициализации, а сборка итогового списка
(отсев по маске чипа). Проба снята, вместо неё в модуле лежит непадающий вариант.

## Где ещё смотреть

- Функция `bta_av_co_check_and_add_soc_supported_codecs`: 0x2292a8, вызывается из 0x2286b8.
  В ней проверяются биты 0/2/3/4/5/6/31 байта `[entry+1]`; ветка LDAC (`tbz w8,#3`) уже
  заменена на NOP — эффекта нет, потому что до неё кодек не доходит (маска проверяется
  раньше/в другом месте).
- Диспетчер по типам кодеков 2..6: 0x260d40 (ветки 0x260d64…0x260d90), LDAC → 0x267718.
- Фабрика объектов кодеков: 0x25568c (8 ветвей), LDAC-конструктор 0x267794.
- `A2DP_IsSourceCodecSupportedInOffload`: 0x25ada4; таблицы переходов 0x1b5fc (offload вкл)
  и 0x1b603 (offload выкл); флаги LDAC — байты 0x40d848 (HW) и 0x40d82c (SW).
