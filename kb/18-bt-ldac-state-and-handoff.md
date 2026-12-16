# Отчёт 18. Bluetooth-кодеки на BOOX Palma: состояние, тупики и передача эстафеты

Дата: 16.12.2026. Устройство: BOOX Palma, Android 11, Magisk 31.1, root, `ro.board.platform=bengal`,
BT-чип WCN3990 (в свойствах `persist.vendor.qcom.bluetooth.soc=cherokee`, SoC version `40070120`).
Все adb-команды только с `-s 2A7B00F3`.

---

## 1. Что работает сейчас (проверено на устройстве)

Bluetooth включён, гарнитура WF-1000XM6 (`58:18:62:63:DA:10`) подключена, кодеки:

    codecName: SBC  codecName: AAC  codecName: aptX  codecName: aptX TWS+
    Current Codec: SBC, Selectable: только SBC

Свойства:

    persist.bluetooth.a2dp_offload.disabled      = false   (offload включён)
    persist.vendor.qcom.bluetooth.a2dp_offload_cap = sbc-aptx-aptxtws-aptxhd-aac-ldac
    persist.vendor.qcom.bluetooth.soc            = cherokee
    persist.bluetooth.btsnooplogmode             = full

Модуль Magisk `/data/adb/modules/btldac2` содержит ровно два файла поверх системы:

    system/system_ext/lib64/libbluetooth_qti.so                              md5 af2ed7805d179691300105b2aadf3819  (стек, 10 правок)
    system/vendor/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so        md5 32b07ba56f9f367ab0cbe53934d4b7cb  (ОРИГИНАЛ, патч снят)

`btldac` (первый модуль) лежит отключённым.

---

## 2. Где именно стоит запрет: байт возможностей контроллера

Приложение Bluetooth (`/system/app/Bluetooth/Bluetooth.apk`) не создаёт объект кодека,
если соответствующий бит не выставлен в «возможностях» контроллера.

Разбор `AdapterProperties.updateSocFeatureSupport(byte[] val)` (`val` приходит из HAL как
`BT_PROPERTY_ADD_ON_FEATURES`, тип 5; лог `BT_PROPERTY_ADD_ON_FEATURES: update from BT controller`):

    val[0]: WiFiPowerFastboot=1, Scrambling=2, 44.1kHz=4, 48kHz=8, SingleVS=16, SBCEncoding=32
    val[1]: SBC=1, MP3=2, AAC=4, LDAC=8, aptX=16, aptX-HD=32, aptX-Adaptive=64, aptX-TWS+=128

У Palma `val[1] = 0x95` = SBC | AAC | aptX | aptX-TWS+. LDAC (0x08) и aptX HD (0x20) не выставлены.

Гейт в приложении (`AdapterService`):

    isSplitA2DPSourceLDAC() = (!isAddonFeaturesCmdSupported() && BT_SOC.equals("cherokee")) || isSplitA2DPSourceLDAC()

Команда add-on features поддерживается (лог `BT_PROPERTY_ADD_ON_FEATURES` есть), значит решает
второй член — то есть бит. При невыставленном бите приоритет LDAC/aptX HD/AD = −1, и объект кодека
не создаётся вовсе: в `dumpsys` нет секции `A2DP LDAC State`. У AAC объект есть (`Priority: 1001`,
`Local capability: Rate=44100 Bits=16 Mode=STEREO`), но `Selectable: Invalid` — вторая половина
пересечения пуста, потому что гарнитура на момент проверки не была подключена/не согласовала.

Доказано по HCI (перехват btsnoop, `/data/misc/bluetooth/logs/*.cfa` и файл
`btsnoop_hci.log`): в ответ на AVDTP Get All Capabilities (signal 0x0C) гарнитура присылает

    0100070600003fff0235                          SBC
    01000708000280018c84                          AAC
    0100070a00ff2d010000aa003c07040202000800      vendor 0x012D, codec 0x00AA = LDAC (Sony)

то есть LDAC заявляется самой гарнитурой, и стек это кэширует: в `/data/misc/bluedroid/bt_config.conf`
для `58:18:62:63:da:10` появляется `Codecs = SBC,AAC,LDAC`. Проблема строго на стороне читалки;
multipoint исключён (тест с полностью выключенным телефоном).

---

## 3. Что НЕ помогло (проверено, повторять не надо)

1. Свойства: `persist.vendor.qcom.bluetooth.a2dp_offload_cap` перебирал (`sbc-aac-ldac`,
   `sbc-aptx`, `sbc-aptxhd`, `sbc-ldac`). Токены разбираются, но LDAC и aptX HD не появляются;
   `sbc-aptxhd` даёт aptX, а не HD; `sbc-ldac` — пустой список.
2. `persist.bluetooth.a2dp_offload.disabled` true/false — на список не влияет.
3. `settings put global|secure a2dp_source_codec_priority_*`, `setprop` приоритетов — игнорируются.
4. Пять правок стека (10 точек, см. §5) — LDAC и aptX HD в `Selectable` не появились.
5. Подмена прошивки контроллера (`crbtfw21.tlv` на upstream из linux-firmware) — без эффекта.
6. Подмена `persist.vendor.qcom.bluetooth.soc` на `wcn3990` — чип мёртв, лечится возвратом `cherokee`
   и перезагрузкой.
7. `brk`-проба: `bta_av_co_check_and_add_soc_supported_codecs` (0x2292a8) вызывается при каждом
   подключении, но её обход (все шесть гейтов) список не меняет — не узкое место.
8. Принудительное «добавлять всегда» на входе 0x2292a8 — цикл падений процесса.

---

## 4. Патч HAL: сделано, проверено и ОТКАЧЕНО (важный отрицательный результат)

Идея: HAL `android.hardware.bluetooth@1.0-impl-qti.so` (540 760 б) в `UartController::Init`
копирует байты возможностей в свой объект: `0x45ea4 ldrh w8,[x23]`, `0x45eb0 strh w8,[x0],#5`,
источник — `PatchDLManager::GetAddOnFeatureList()`. Достаточно дописать биты.

Что было сделано:

    0x45eb0: strh w8,[x0],#5 (08 54 00 78)  ->  b 0x366e0 (0c c2 3f 14)   [delta -0xF7D0]
    код-кейв 0x366e0 (2336 байт нулей между функциями, релокаций в диапазоне нет):
        movz w9,#0x2800   (09 00 85 52)   LDAC + aptX HD
        orr  w8,w8,w9     (08 01 09 2a)
        strh w8,[x0],#5   (08 54 00 78)
        b    0x45eb4      (f2 3d 00 14)

Первая сборка содержала арифметическую ошибку: дельта −0xEFD0 вместо −0xF7D0, прыжок уходил
на 0x36EE0, где нули — HAL падал сразу. Исправлено, файл `hal_ldac2.so` (md5 1ff4aa9f).

Результат после исправления (проверено несколько раз, в том числе сборка «только LDAC», 0x0800):
**Bluetooth не включается вообще** — `enabled: false`, `state: BLE_TURNING_ON`, ядро при этом чип
поднимает (`dmesg`: `bt_vreg_enable ... ok`, `unified Current SOC Version : 40070120`).
Откат (снять bind, убить службу HAL, `svc bluetooth enable`) возвращает рабочее состояние
за считанные секунды, без перезагрузки.

Вывод: как только стек видит у чипа LDAC (даже одним битом, без aptX HD), инициализация адаптера
не завершается. Похоже, стек уходит на путь аппаратного offload LDAC и ждёт DSP, которого у WCN3990
нет. Значит через HAL идти нельзя: этот путь ломает включение Bluetooth.

Побочная находка: при `persist.bluetooth.a2dp_offload.disabled=true` (программный режим) в
сочетании с нашей правкой `A2DP_IsSourceCodecSupportedInOffload` (всегда «да») адаптер тоже
не поднимается. Рабочая конфигурация — offload включён (disabled=false).

---

## 5. Патчи стека, которые лежат в модуле (10 точек, md5 af2ed780…)

`/system_ext/lib64/libbluetooth_qti.so`, 4 222 440 б, ELF64 aarch64, stripped, VMA == файловый offset
во втором PT_LOAD.

    0x229378 / 2265976: 48 07 10 37 -> 3a 00 00 14   AAC
    0x229394 / 2266004: 28 07 20 37 -> 39 00 00 14   aptX
    0x2293b0 / 2266032: 08 07 28 37 -> 38 00 00 14   aptX HD
    0x2293cc / 2266060: e8 06 30 37 -> 37 00 00 14   aptX Adaptive
    0x2293e8 / 2266088: c8 06 f8 37 -> 36 00 00 14   aptX TWS+
    0x229404 / 2266116: 48 07 18 36 -> 38 00 00 14   LDAC
    0x267734 / 2520884: 60 01 00 36 -> 1f 20 03 d5   гейт offload-инициализации LDAC
    0x25ae90 / 2469520: 68 22 61 39 -> 28 00 80 52   mov w8,#1 (HW)
    0x25aebc / 2469564: 08 b1 60 39 -> 28 00 80 52   mov w8,#1 (SW)
    0x25ada4 / 2469284: 5e 86 00 f8 fd 7b be a9 -> 20 00 80 52 c0 03 5f d6   mov w0,#1; ret

Пролог `bta_av_co_check_and_add_soc_supported_codecs` (0x2292a8) возвращён в исходный вид
`ff 43 01 d1 5e 86 00 f8`. Эти правки безопасны (проверено многократно, Bluetooth работает),
но сами по себе LDAC не включают.

---

## 6. Куда идти дальше (два пути, оба без HAL)

Нужно менять только то, что видит Java-слой, не трогая инициализацию стека и HAL.

### Путь A — патч JNI (рекомендую)

`/system/lib64/libbluetooth_qti_jni.so` (491 280 б). Массив `values[][]` для
`adapterPropertyChangedCallback` собирается здесь, значит можно дописать бит 0x08 во второй байт
элемента типа 5 (SOC add-on features) ровно в момент передачи в Java. Стек и HAL остаются с
настоящей маской → инициализация не ломается.

Что уже найдено (адреса — в файле, база 0):

    строка "adapterPropertyChangedCallback"      файловый офсет 0x8680
    функция регистрации методов                  начинается 0x24110
        в ней кэшируется jmethodID колбэка: str x0,[x8,#0xc58] по 0x242a4 (слот 0x72c58)
    обёртка колбэка (берёт JNIEnv, вызывает метод)
                                                 начинается 0x26fdc, вызов по 0x271d4
    хелпер, который, судя по вызову, собирает массивы
                                                 0x28a54

Дальше: в обёртке/хелпере найти цикл заполнения `jbyteArray` и точку, где тип == 5, и вставить
`orr w?` для байта [1] (или заменить байт на `0x9D`/`0x9D|0x20`). Проверять байтами на устройстве.

### Путь B — патч APK (dex)

`Bluetooth.apk` (4 859 620 б). В `AdapterService` метод `isSplitA2DPSourceLDAC()` заменить телом
`const/4 v0,#1; return v0` (две инструкции dex, остаток кода — nop). Минус: системное приложение,
нужна переподпись APK и оверлей через модуль, риск выше.

### Полезные сведения для продолжающего

- `logcat` на устройстве мёртв (`adb logcat -d | wc -l` = 0, `-b all` тоже). Диагностика только
  `dumpsys bluetooth_manager`, `dmesg`, tombstone/dropbox, btsnoop.
- `cmd bluetooth_manager` → `No shell command implementation.`
- `setprop ctl.restart android.hardware.bluetooth@1.0-service-qti` запрещён SELinux;
  работает `kill -9 $(pidof android.hardware.bluetooth@1.0-service-qti)` — init поднимает службу заново.
- `svc bluetooth disable/enable` работает, но если адаптер уже залип на BLE_TURNING_ON, помогает
  только перезагрузка.
- Magisk-оверлей на `/vendor` делается путём `system/vendor/...` в модуле (путь `vendor/...` в корне
  модуля НЕ монтируется — проверено). Файл, уже смонтированный, меняется на лету только записью
  «поверх» того же inode (`dd conv=notrunc`), обычный `cp` создаёт новый inode и оверлей его не видит.
- Для быстрых экспериментов без перезагрузки: `mount -o bind новый.so /vendor/lib64/hw/...`,
  затем убить службу HAL, затем `svc bluetooth disable; svc bluetooth enable`. Откат —
  `umount -l` того же пути и снова убить службу.
- `/sys/class/ebc/*` в этой задаче не трогать (erase, verity_fw, vcom_value, force_update_fw, otp,
  aes_key, reset). `oec_service 6` роняет system_server. boot/dtbo не прошивать.

---

## 7. Артефакты

На Mac (`/tmp`, рабочая копия в `/Users/davnozdu/Downloads/Oasis`):

    hal.so                 оригинальный HAL (md5 32b07ba5…)
    hal.asm                его дизассемблер
    hal_ldac2.so           патч HAL, LDAC+aptX HD (md5 1ff4aa9f…) — НЕ РАБОТАЕТ, оставлен как памятка
    hal_ldac3.so           патч HAL, только LDAC — тоже не работает
    lbs.so / lbs.asm       оригинальный стек и дизассемблер
    lbs_v6.so              10 правок (md5 af2ed780…) — это и лежит в модуле
    jni.so / jni.asm       libbluetooth_qti_jni.so и дизассемблер (для пути A)
    btdec/                 декомпил Bluetooth.apk (jadx), ключевые файлы:
                             com/android/bluetooth/btservice/AdapterProperties.java (updateSocFeatureSupport:869)
                             com/android/bluetooth/btservice/AdapterService.java (isSplitA2DPSourceLDAC)
                             com/android/bluetooth/btservice/Vendor.java (adapterPropertyChangedCallback, типы 4/5)
                             com/android/bluetooth/Utils/AbstractionLayer.java:58-59 (HOST_ADD_ON_FEATURES=4, SOC_ADD_ON_FEATURES=5)
    snoop.bin, snoop2.bin  разобранные HCI-дампы
    bt_now.txt             свежий dumpsys

Скрипты в репозитории `scripts/`:

    btmem.sh        чтение байт /proc/<pid>/mem (диагностика)
    btbaseline.sh   вернуть рабочую базу: оригинальный HAL в модуль + offload включён (проверяет md5)
    fixhal.sh       положить hal_ldac2.so и в модуль, и в /vendor, перезапустить службу HAL

---

## 8. Быстрый откат «в заводское»

1. `rm -rf /data/adb/modules/btldac2` (или переименовать модуль в `btldac2.disable`).
2. `setprop persist.bluetooth.a2dp_offload.disabled false`.
3. Перезагрузка.

При этом исходные файлы не теряются: модуль только накладывает копии поверх /system_ext и /vendor.
