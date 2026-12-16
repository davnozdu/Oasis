# 13. Модем / GSM (ПРОВЕРЕНО на устройстве 2026-12-16)

- SoC bengal (SM6115). subsys3 `modem`: ONLINE, crash_count 0, прошивка /vendor/firmware_mnt/image/modem.*.
- qrtr-lookup: модем отвечает (Location, Time, Thermal, Subsys control, WLAN fw 69, RFS 14), НО нет телефонных QMI:
  WDS(1) DMS(2) NAS(3) Voice(9) WMS(10) UIM(11). => радиоконфигурация выключена, SIM-слот не читается.
- Userspace: нет rild/qcrild/radio HAL, `ro.radio.noril=yes`, нет фичи telephony, нет iphonesubinfo. Работают ipacm, pd_mapper, ims*.
- IMEI: через Android недоступен; modemst1/2 — зашифрованный EFS (384/512 блоков заняты); fsg/fsc пустые.
- Бэкап: audit/modem_backup_20261216/ (SHA256SUMS). Без него не трогать modemst/fsg/fsc/mcfg.
- ИТОГ (после инвентаризации железа, docs/palma-hardware-inventory.md): сотового RF-тракта на плате НЕТ — терморезисторы
  pa_therm0/rf_pa1_therm = -40000 (не распаяны), нет UIM/слота SIM, baseband=apq, at_mdm0 не отвечает. Модемный DSP жив
  только ради Wi-Fi-прошивки (QMI 69). Включить GSM нельзя: гипотеза «радио выключено конфигом» ОПРОВЕРГНУТА.
- Телефонные демоны (ims*, ipacm, port-bridge) на этой плате бесполезны; модуль onyxepd их останавливает. cnss-daemon и dpmd
  нужны Wi-Fi — не трогать.
- Бэкап NV (modemst1/2, fsg, fsc) лежит локально в audit/ и в git не входит.

## Проверка бэкапа и живой системы (Hermes, 2026-12-16)

Бэкап: `audit/modem_backup_20261216/` (не `modem_backup`), 6.1 МБ.
SHA256 всех четырёх образов пересчитаны локально и совпали с SHA256SUMS в папке:
  modemst1 4808611c..., modemst2 a5f27691..., fsg 5647f05e..., fsc fa43239b...
README в папке корректен: modemst1/2 = EFS (IMGEFS1), fsg/fsc = нули. Это единственная копия NV — не терять.

Живая система (ПРОВЕРЕНО):
- `/sys/bus/msm_subsys/devices/subsys3`: name=modem, state=ONLINE, crash_count=0.
  Остальные: adsp/cdsp/venus/a610_zap ONLINE, ipa_fws OFFLINING.
- Транспорт до модема поднят: `/dev/smd7`, `/dev/smd8`, `/dev/smd11`, `/dev/smdcntl8`, `/dev/rmnet_ctrl`.
- `qrtr-lookup` (все узлы): сервисы PDS/Location(16), Time(22), Thermal sensors(23), Thermal mitigation(24),
  Subsystem control(43), CoreSight(51), SLIMbus(769), Test(15), Service registry(66), ATH10k WLAN fw(69).
  Телефонных QMI-сервисов НЕТ: WDS(1), DMS(2), NAS(3), WMS(5), Voice(9), UIM(11) отсутствуют во всех узлах.
- Userspace: в `/vendor/bin` и `/system/bin` нет `rild`/`qcrild` (есть только qrtr-cfg/lookup/ns);
  в properties `ro.radio.noril=yes` и `ro.vendor.radio.noril=yes`.
  При этом libqmi* в `/vendor/lib64` есть, а в framework живут IMms и ITelephonyRegistry — то есть
  фреймворк телефонный, а демон радио вырезан.
- Сетевых интерфейсов модема нет: `ip link` — только lo/wlan0/p2p0/wifi-aware0/bond0/dummy0.
- DT: узлы `qcom,smp2p-modem`, `qcom,glink/modem`, `qmi-tmd-devices/modem`, `modem_etm0`, `modem_rfxe`,
  `qcom,ipa@.../qcom,modem-cfg-emb-pipe-flt`. Узлов SIM/UIM (qcom,sim / uim) НЕТ, в dmesg детекта SIM нет.
- Разделы: modem_a/modem_b (прошивка MPSS), modemst1=sdf2, modemst2=sdf3, fsg=sdf4, fsc=sdf5.

## Вывод по GSM

Аппаратно: модем SM6115 (bengal) физически есть и даже загружен, но у Palma нет SIM-ридера и нет
cellular RF-тракта (антенн/PA) — в спецификации BOOX связь только Wi-Fi/BT. То есть даже при
полностью поднятом стеке звонить/выходить в сеть нечем.
Программно: нет rild/radio HAL, стоит noril=yes, нет MBN/NV-профиля (fsg и fsc — нули), EFS зашифрован,
телефонные QMI-сервисы модем не поднимает.
Что потребовалось бы, чтобы «активировать»: прошить golden NV/MBN от другого bengal-образа,
положить rild+qcrild+radio HAL и снять noril. Результат в лучшем случае — живой QMI-стек и, возможно,
чтение IMEI; сети не будет из-за отсутствия RF и SIM.
Риск: правка fsg/modemst/mcfg без бэкапа убивает калибровку модема (и, потенциально, аудио-цепочку через
общий IPA/ADSP), а модем в crash-loop тянет за собой загрузку. Считать это «нецелесообразно»: полезного
выигрыша нет, риск — есть.

## Инвентаризация «чтобы запустить» (Hermes, 2026-12-16)

Что ЕСТЬ:
- Прошивка MPSS: /vendor/firmware_mnt/image/modem.mdt + 22 части modem.b00..b23 (~7.5 МБ),
  сборка `MPSS.HA.1.0-00607-KAMORTA_GEN_PACK-1` (generic pack, без операторских MBN).
  Общий билд платформы: `Kamorta.LA.1.0.1-00065-STD.PROD-1`, LA.UM.9.15.r1-02200-KAMORTA, Android 11 QSSI.
- PIL/подсистема: subsys3 modem ONLINE, crash_count 0, firmware_name=modem.
- Транспорт QMI: /dev/smd7, smd8, smd11, smdcntl8, rmnet_ctrl; qrtr-lookup/ns/cfg.
- Библиотеки: libqmi*, libqmiservices, libril.so, librilutils.so, vendor.qti.hardware.radio.ims@1.x,
  libqcrildatactl.so.
- Каталог /data/vendor/modem_config (в нём только ver_info.txt со списком образов).

Чего НЕТ (именно это нужно «собрать», чтобы поднять радио):
1. `ro.boot.baseband=apq` и `ro.baseband=apq` в cmdline → загрузчик объявляет платформу БЕЗ модема.
   Это signed-часть (xbl/aboot), менять нечем; именно из-за этого MPSS стартует в урезанном режиме
   и не публикует DMS/NAS/WDS/UIM/Voice (видно по qrtr-lookup).
2. `qcrild` (radio HAL daemon) — в /vendor/bin отсутствует; `android.hardware.radio@1.x` HAL-бинарей нет,
   `libril-qc-hal-qmi.so` (на него указывает `rild.libpath`) отсутствует; в init.qcom.rc службы rild/qcrild нет.
3. MCFG/MBN: нет раздела `mcfg`, нет `mcfg_sw.mbn`, /data/vendor/modem_config пуст; fsg (golden NV) и fsc — нули.
   Значит операторский профиль радио не провижен, NV 550 (IMEI) тоже вне доступа.
4. Телефонная фича в framework: `pm list features` не содержит telephony/gsm; `ro.radio.noril=yes`
   и `ro.vendor.radio.noril=yes` (снимается только resetprop, но без п.1-3 бесполезно).
5. Аппаратно: SIM-ридер и cellular RF (антенны/PA) на Palma не разведены — по спецификации BOOX связь Wi-Fi/BT.

Откуда брать недостающее (если всё же собирать):
- qcrild + libril-qc-hal-qmi.so + HAL .rc + libril-qcril-hal: из любого vendor-образа SM6115/SM6125
  на LA.UM.9.15.r1 Android 11 (Kamorta/bengal, QSSI) — файлы должны быть той же ветки, иначе ABI QMI разъедется.
- MBN/MCFG: `mcfg_sw.mbn` из того же образа + запись в /data/vendor/modem_config (не в fsg!),
  но выбор профиля идёт по NV-идентификатору в modemst, а он зашифрован.
- Снять noril: `resetprop ro.vendor.radio.noril 0` (и `ro.radio.noril 0`) — на лету, без перезагрузки HAL не поднимется.

Итог: собрать userspace-часть можно, и это безопасно (не трогает разделы). Но даже с ней радио не поднимется:
устройство объявлено APQ на уровне загрузчика, а SIM/RF физически нет. Ожидаемый максимум — ответы модема
на служебные QMI (Time/Thermal/PDS) и, возможно, чтение версии; телефонных сервисов не будет.

## Как реально «завести связь» — разбор путей (Hermes, 2026-12-16)

Путь 0. Внутренний модем SM6115 — НЕЛЬЗЯ. Причины по порядку:
  1) `ro.boot.baseband=apq` / `ro.baseband=apq` — так объявляет загрузчик (xbl/aboot, подписано).
     Для apq стандартный init-скрипт делает `setprop ro.vendor.radio.noril yes` и `stop vendor.qcrild`
     (это видно в исходниках LineageOS/Moto/Samsung: case "apq"|"sda"|"qcs" → noril).
  2) Нет MCFG/NV: раздел mcfg отсутствует, mcfg_sw.mbn нет, /data/vendor/modem_config пуст,
     fsg (golden NV) и fsc — нули, modemst зашифрован. Операторский профиль провиже не подлежит офлайн.
  3) Нет userspace: qcrild отсутствует, libril-qc-hal-qmi.so (на него указывает rild.libpath) отсутствует,
     HAL-бинарей android.hardware.radio нет, службы в init.qcom.rc нет.
  4) Нет телефонии в framework: `pm list features` без telephony/gsm; noril=yes.
  5) Нет железа: SIM-ридер и cellular RF (антенны/PA) на Palma не разведены.
  Даже если закрыть 1–4, пункт 5 оставляет без сети: звонить нечем.

Путь 1. Wi-Fi-тетеринг с телефона — работает штатно, ничего не требуется.

Путь 2. Bluetooth PAN — РАБОТАЕТ и уже в системе (проверено):
  `dumpsys bluetooth_manager` → Profile: PanService, mPanIfName: bt-pan, mMaxPanDevices: 5.
  Сопряжение с телефоном → «Интернет-доступ» → Palma получает сеть как обычный клиент.

Путь 3. USB LTE-донгл — ядро готово, framework нет (проверено):
  Ядро: CONFIG_USB_USBNET=y, CONFIG_USB_NET_CDCETHER=y, CONFIG_USB_NET_CDC_NCM=y, CONFIG_USB_XHCI_HCD=y,
  dwc3 + extcon роль-свитч (USB-HOST возможен), cdc_ncm загружен.
  НЕ поддерживается: CONFIG_USB_NET_CDC_MBIM=n, RNDIS_HOST=n, QMI_WWAN=n, USB_SERIAL_OPTION=n
  → донглы в MBIM/QMI/AT-режиме не поднимутся; RNDIS-тетеринг с Android-телефона тоже не заведётся.
  Рабочий класс устройств: те, что представляются как CDC-ECM/NCM (Huawei E3372h в HiLink,
  Quectel EC25 с ECM-прошивкой, часть Sierra).
  Ограничение: в системе нет ethernet HAL/сервиса и фичи `android.hardware.ethernet`, поэтому
  ConnectivityService интерфейс не подхватит — сеть будет видна только из root-шелла (ip/curl).
  Чтобы приложения ходили через донгл, нужен либо Ethernet-сервис, либо локальный прокси/VPN,
  либо тетеринг в обратную сторону.

Путь 4. Внешний модем (Quectel и т.п.) со своим RIL — так сделано в Razer Nicole 5G (baseband=apq +
  внешний Quectel). Для Palma это означало бы: собрать/принести radio HAL, поднять QMI, снять noril.
  Data-only донгл проще и дешевле, чем этот путь; голос по USB-донглам почти не встречается.

Вывод: GSM/звонки на Palma не активируются никаким способом (нет SIM и RF, apq в загрузчике).
Связь как таковая достижима: Wi-Fi-тетеринг (сейчас), Bluetooth PAN (сейчас, интерфейс bt-pan готов),
USB LTE-донгл класса CDC-ECM/NCM (kernel готов, framework — нет, только root/shell или через прокси).

## Замер QMI своими руками (Hermes, 2026-12-16)

Собран статический ARM64-клиент QMI-over-QRTR (zig cc -target aarch64-linux-musl),
исходник: audit/qmiprobe.c, бинарь на устройстве: /data/local/tmp/qmiprobe.
Локальный QRTR-узел устройства = **1** (bind на другие узлы даёт EINVAL).
Метод: bind(AF_QIPCRTR=42, node=1, port=0), затем CTL GET_VERSION_INFO (msg 0x0021)
на все пары node 0..12 / port 0..48.

Результат: **ни одного ответа от телефонных сервисов**. Единственный отклик —
node 5 port 15 (type 0x12, len 0), это не модемный QMI-сервис. Модем (ни один узел)
не публикует ни CTL, ни DMS/NAS/WDS/UIM.
Вывод: MPSS загружен (subsys3 ONLINE, crash 0), но радиостек в этой конфигурации
не поднимается вообще — это не «нет rild», это состояние самого модема.

## Почему «залить готовый модуль» не поможет

1. Прошивка модема уже рабочая: modem.mdt + 22 части грузятся, подсистема ONLINE, crash_count 0.
   Проблема не в образе.
2. Нет калибровки RF. fsg и fsc — целиком нули, mcfg-раздела нет, /data/vendor/modem_config пуст.
   Калибровка (NV) уникальна для конкретного экземпляра и пишется на заводе; её нельзя
   «приложить» из другого устройства. Без калибровки модем не имеет права передавать.
3. Нет SIM-ридера и нет RF-тракта (антенны/PA) — даже идеально работающий стек некуда подключить.
4. Образы modem.* аутентифицируются TZ/PIL: чужой или модифицированный образ не загрузится
   (загрузчик unlocked=orange, но secure boot/подпись образов — отдельный механизм).
5. Загрузчик объявляет платформу как APQ (`ro.boot.baseband=apq`) — для apq штатный init
   сам ставит noril=yes и не поднимает qcrild.

Что дало бы хоть какой-то сдвиг (диагностика, не связь): положить generic mcfg_sw.mbn от другого
bengal-образа + qcrild + снять noril, затем повторить замер. Ожидаемо: появятся DMS/NAS, но
регистрации в сети не будет (нет SIM и калибровки). Риск: crash-loop модема, побочные эффекты IPA.

## Попытка поднять radio HAL донорскими файлами (Hermes, 2026-12-16)

Донор: GitHub `DroidDumps/redmi_lime_dump`, ветка `qssi-user-11-RKQ1.201004.002-21.1.21-release-keys`
(Redmi 9T/9 Power/Poco M3, SM6115 bengal, Android 11 QSSI — та же платформа, что Palma).
Скачаны raw-файлами:
  vendor/bin/hw/qcrild                     (16 КБ)
  vendor/lib64/libril-qc-hal-qmi.so        (17.4 МБ)
  vendor/lib64/libqcrilFramework.so        (470 КБ)
  vendor/lib64/libril-qc-logger.so         (47 КБ)
  vendor/lib64/librilqmiservices.so        (17 КБ)
  vendor/lib64/qcrild_librilutils.so, qtimutex.so, qtibus.so
  vendor/etc/init/qcrild.rc, vendor/radio/qcril_database/qcril.db

Развёртывание без записи в разделы: всё в /data/local/tmp/radio, запуск
  LD_LIBRARY_PATH=/data/local/tmp/radio:/apex/com.android.vndk.v30/lib64:/vendor/lib64:/system/lib64
  /data/local/tmp/radio/qcrild
Важно: android.hardware.radio.config@1.1/1.2 лежат в APEX vndk v30
(/apex/com.android.vndk.v30/lib64), их нельзя подменять копией config@1.0 — линкер падает на символе
IRadioConfig::interfaceChain.

Результат (ПРОВЕРЕНО):
- qcrild линкуется и стартует, 36 потоков, открывает /dev/diag, hwbinder, vndbinder, /data/vendor/radio/qcril.db.
- `lshal`: зарегистрированы android.hardware.radio@1.0/1.1/1.2/1.3/1.4::IRadio/slot1, ISap/slot1,
  radio.config@1.0/1.1 — то есть HAL-часть на Palma теперь живая.
- НО все сервисные потоки (VoiceModemEndPoint, NasModemEndPoint, WDSModemEndPoint, DSDModemEndPoint,
  SmsModemEndPoint, AuthModemEndPoint, Imsa/Imss/Pbm) висят в futex_wait — ждут QMI-эндпоинты,
  которых модем не публикует.
- Повторный qmiprobe после запуска HAL: по-прежнему единственный ответ node 5 port 15 (не телефонный
  сервис). Телефонных QMI (CTL/DMS/NAS/WDS/UIM/Voice/PDC) нет ни на одном узле.
- `service list` в Android не содержит radio; фичи telephony нет, поэтому HAL никто не потребляет.
- Управлять питанием подсистемы через sysfs нельзя: /sys/bus/msm_subsys/devices/subsys3/power — каталог,
  запись в него невозможна.

Вывод: userspace-часть поднята до максимума (донорские файлы полностью совместимы), но цепочка
рвётся на модеме — он не публикует ни одного телефонного QMI-сервиса, то есть не входит в радио-режим.
Причины те же: объявление APQ загрузчиком, отсутствие MCFG/NV-калибровки, отсутствие SIM и RF.
Дальнейшие шаги (PDC load mcfg_sw.mbn, NV write) требуют, чтобы модем хотя бы отдал CTL/PDC, чего нет.

Откат: `pkill -f /data/local/tmp/radio/qcrild` (процесс остановлен, lshal снова пуст по IRadio),
файлы лежат в /data/local/tmp/radio, разделы не тронуты.

## Есть ли шансы поднять модем (итоговая оценка, 2026-12-16)

Анатомия прошивки модема на Palma:
- Раздел `modem_a` = /dev/block/sde4, 188 743 680 байт, файловая система **vfat (FAT)**, смонтирован ro
  в `/vendor/firmware_mnt`. То есть заменить файлы технически просто (remount rw + копирование),
  и это НЕ ломает Android AVB — раздел не входит в цепочку vbmeta, устройство загрузится даже с битым
  образом модема.
- Но загрузку образа проверяет PIL/TZ: образ подписан ключом производителя, хеш зашит в QFPROM.
  Чужой образ (lime/Redmi) подписан другим ключом → аутентификация не пройдёт, модем не загрузится.
  Свой образ Onyx подписать нечем (ключа нет), а другого устройства Onyx с модемом не существует.
- Плюс к этому: нет `mba.mbn` в firmware_mnt (в списке только modem.mdt + b00..b23); подсистема при этом
  ONLINE, значит boot-путь идёт иначе, но это ещё один признак урезанной конфигурации.

Три независимых блокера, каждого достаточно:
1. Подпись/PIL: чужой modem-образ не примет TZ (проверяемо тестом, но ожидаемо).
2. Калибровка RF: fsg и fsc — нули, mcfg-раздела нет, modemst зашифрован. Без заводской калибровки
   передача запрещена на уровне самого модема.
3. Железо: нет SIM-ридера и нет cellular RF-тракта (антенны/PA). Даже идеальный стек некуда подключить.

Вердикт: шансы поднять GSM ≈ 0. Шанс заставить модем опубликовать телефонные QMI-сервисы (диагностический,
а не практический результат) — низкий, и достигается только своей подписанной прошивкой модема, которой
у нас нет. Донорские userspace-файлы (qcrild + HAL) уже проверены: они работают, но говорить им не с кем.

## Слот в корпусе — это microSD, а не SIM (проверено, 2026-12-16)

Устройство: `ro.product.model=Palma`, `ro.build.fingerprint=ONYX/BOOX/BOOX:11/RKQ1.210614.002/200:userdebug/release-keys`,
`ro.board.platform=bengal`, экран Carta 1200 6.13" 824x1648 — это **оригинальная Palma** (Android 11), а не Palma 2 Pro.

Внешние источники:
- Onyx официально: Palma не поддерживает SIM и не имеет eSIM (FAQ, TechRadar 14.07.2023).
- Notebookcheck (обзор Palma): «The card slot does not accept SIM cards, only a microSD card».
- Гибридный SIM-слот + 5G есть только у **Palma 2 Pro** (Android 15, Kaleido 3) — это другое устройство.

Почему слот выглядит как SIM-слот: Onyx кладёт в комплект «Card Tray Eject Tool» и лоток по форме
как телефонный; фактически он под microSD.

Локальные признаки (с устройства):
- `/sys/class/mmc_host/mmc0` — контроллер SD, карта не вставлена (нет `mmc0:xxxx`), второго MMC-хоста нет.
  Накопитель — UFS (`ufshcd`), значит mmc0 = именно слот памяти.
- В DT нет ни одного узла с `uim`/`sim`, нет UIM-пинмукса, нет UIM-драйвера, в dmesg ни одного упоминания SIM.
- На i2c/SPMI нет ни одного RF-компонента (нет WTR/QPA/тюнеров/PA); в DT нет rf/antenna/tuner-узлов.
- Загрузчик объявляет `ro.boot.baseband=apq` — профиль «без модема».

Проверка на месте за 10 секунд: вставить любую microSD — если Palma увидит карту (появится
`/sys/class/mmc_host/mmc0/mmc0:xxxx`), это слот памяти; SIM в него физически не встанет (другой контакт).
