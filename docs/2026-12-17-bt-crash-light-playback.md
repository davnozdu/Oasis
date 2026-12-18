# 17.12.2026 — «сбой Bluetooth», подсветка, ночное воспроизведение

## 1. Сбой Bluetooth: причина не в Bluetooth

Симптом на устройстве: `enabled: false`, `state: BLE_TURNING_ON`, в `Enable log` каждые ~2 секунды
`Enabled due to RESTARTED by android` / `Disabled due to CRASH by android`. Тумбстоунов не пишется.

`logcat` на этой сборке работает (в отличие от старой заметки) и показывает настоящую причину:

```
E/AndroidRuntime: FATAL EXCEPTION: main
E/AndroidRuntime: Process: com.android.bluetooth
E/AndroidRuntime: java.lang.RuntimeException: Unable to start service ... A2dpService ...
E/AndroidRuntime: Caused by: java.lang.ArithmeticException: divide by zero
E/AndroidRuntime:   at com.android.bluetooth.avrcp.Avrcp_ext.<init>(Avrcp_ext.java:475)
E/AndroidRuntime:   at com.android.bluetooth.avrcp.Avrcp_ext.make(Avrcp_ext.java:606)
E/AndroidRuntime:   at com.android.bluetooth.a2dp.A2dpService.start(A2dpService.java:238)
```

Строка 475 в `Avrcp_ext` (jadx по стоковому `Bluetooth.apk`):

```java
int streamMaxVolume = audioManager.getStreamMaxVolume(3);   // STREAM_MUSIC
this.mVolumeStep = Math.max(1, 127 / streamMaxVolume);      // 127 / 0 -> ArithmeticException
```

`getStreamMaxVolume(3)` вернул **0**, потому что `/vendor/etc/audio_policy_volumes.xml` был невалиден
(`dumpsys audio` → `- STREAM_MUSIC: Max: 0`). Проверка файла локально: `mismatched tag: line 86`.

Откуда битый файл: `module/audioboost.sh` (кривая громкости наушников, уровень 2) собирался из
`/vendor/etc/audio_policy_volumes.xml`, а этот путь после установки модуля — **сам оверлей модуля**.
Второй и последующие запуски вставляли блок `<volume ... HEADSET>` в уже пропатченный файл: оставались
осиротевшие `<point>` и лишний `</volume>`, XML переставал разбираться.

Проверено, что библиотеки Bluetooth-стека тут не при чём: с обоими **стоковыми** файлами
(`libbluetooth_qti_jni.so` md5 `0e6e307f…`, `libbluetooth_qti.so` md5 `f8e6bd54…`) цикл падений
продолжался с той же частотой. Патченные версии возвращены на место.

Лечение: оверлей убран, `/vendor/etc/audio_policy_volumes.xml` восстановлен (md5 `cccb4ee0…`),
`setprop ctl.restart audioserver` перезапускает audioserver, но **не** AudioService — он держит
`Max: 0` в кэше до старта `system_server`, поэтому нужна перезагрузка.

## 2. Что исправлено в модуле

`module/audioboost.sh`
- сборка только из **нетронутой** копии: при первом успешном применении сохраняется
  `/data/adb/onyxepd.volumes.stock`; если копии нет, а живой файл уже пропатчен — сборка отказывает,
  а не портит его;
- результат проверяется до подмены: ровно один блок `AUDIO_STREAM_MUSIC / DEVICE_CATEGORY_HEADSET`,
  теги `<volume>`/`</volume>` сбалансированы (с учётом самозакрывающихся), `<point>` только внутри
  блока, число `<point>` = исходное + 4;
- CLI-часть выполняется только при прямом запуске: раньше `. audioboost.sh` из `customize.sh`
  попадал в ветку `usage` и делал `exit 1` посреди установки.

`module/customize.sh` — сборка кривой через `pristine()`, при отсутствии копии блок пропускается.

`module/service.sh` — страховка на каждой загрузке: если `dumpsys audio` показывает для `STREAM_MUSIC`
`Max: 0`, оверлей громкости переименовывается в `.broken` и в лог пишется причина. Следующая загрузка
пойдёт со стоковой кривой, Bluetooth не уйдёт в цикл.

Уровень громкости сохранён: `audioboost.sh set 2` пересобран из стокового файла (валидный XML,
`+300` в верхней точке), применяется после перезагрузки.

## 3. Подсветка: что «боролось»

Замер (`lightwatch`, 2 минуты, яркая комната): ALS ≈ 490–533 лк, датчик стабилен, внешних писателей в
`/sys/class/backlight/onyx_bl_br/brightness` нет — запись значени 20 держится 15 с и не откатывается.
Значит framework не воюет с демоном.

Две настоящие причины:

1. **Ступеньки кривой.** Старая таблица `bucket()`: до 500 лк → 8/28, от 500 лк → 4/28. Датчик в комнате
   стоит ровно на 490–503 лк, медиана гуляет через границу — яркость ходила 8 → 6 → 4 → 8 (видно в
   замере: `br` падал без изменения `lux`). Это и есть «они борются».
2. **Тёмная комната → 2/28.** При `lux < 3` кривая отдавала 2 из 28 — читать невозможно. Отсюда
   «слишком тускло».
3. Плюс камера: ниже ~30 лк тыловая камера видит собственную подсветку, а не комнату, и её «цвет»
   остужал свет сразу после того, как датчик сделал его тёплым.

Переделано в `module/autolight.sh`:
- вместо ступенек — линейная интерполяция по опорным точкам
  `0:8 5:7 30:7 100:9 300:10 600:8 1000:5 3000:2 10000:0` (люкс → яркость) и такая же для теплоты;
  на границе 500 лк больше нет обрыва 8 ↔ 4;
- «тёмный пол» — настраиваемый: `/data/adb/onyxepd.lightfloor`, по умолчанию 8/28,
  `sh ctl.sh light floor 10`;
- сглаживание цели 3/4 + прежняя медиана по 5 отсчётам и плавный ход: шум датчика больше не качает свет;
- камера не участвует ниже 30 лк (не сэмплируется и не влияет на теплоту);
- каждое изменение пишется в `/data/adb/onyxepd.log`:
  `light: lux=483 br 0->9 ct 0->7 (target 9/7 camk=0)`.

Проверено на устройстве: холодный старт 0 → 9/7 (скачок после старта), затем теплота 7 → 11 по камере,
дальше ровно 9/11 без качания.

## 4. Ночное воспроизведение YouTube

В журнале модуля за 16.12:

```
21:35:03 smart: video quality ... (com.google.android.youtube, audio playing)
21:35:18 smart: launcher quality ... (fr.neamar.kiss)
21:37:03 guard: com.google.android.youtube was frozen by the system, enabled again
```

Через 2 минуты после ухода с YouTube встроенная «заморозка приложений» BOOX
(`android.onyx.utils.ApplicationFreezeHelper` → `setApplicationEnabledSettingAsUser(..., 3)`)
выключила YouTube, хотя он играл звук. Заморозка — это не пауза, а убийство процесса: гард включает
пакет обратно, но воспроизведение уже мертво. Второй кандидат — таймер Onyx
`onyx.action.pm.set.lowwork.audio.timeout`: он живёт только в памяти (10 ч), после чего система снова
шлёт Pause на блокировку.

Сделано (`module/keepalive.sh`, стартует из `service.sh`, отключается
`touch /data/adb/onyxepd.nokeepalive`):
- раз в 10 минут повторно отправляет `onyx.action.pm.set.lowwork.audio.timeout` с окном 10 ч;
- раз в 30 секунд смотрит, что играет (`dumpsys media_session`, `state=3`), и если этот пакет
  оказался заморожен — включает его и пишет об этом в лог;
- пишет в лог переходы `playing: <pkg>` / `not playing`, чтобы следующая ночь оставила факты;
- в `service.sh` добавлено `settings put global freeze_inactive_detect_include_foreground_service 1`:
  приложение с foreground-сервисом (проигрыватель) не должно попадать в заморозку.

Это ещё не доказанное устранение: причина заморозки на 21:37 точно не определена (путь `init()` в
`ApplicationFreezeController` не проверяет foreground-сервис). Проверка — следующая ночь: в журнале
будет видно либо `keepalive: not playing` с временем, либо очередную заморозку.

## 6. Заморозка для избранных приложений (YouTube, аудиокниги) — штатно и проверено

Механизм: `android.onyx.utils.ApplicationFreezeHelper.disableAppsAsUser` выключает пакет через
`setApplicationEnabledSettingAsUser(pkg, DISABLED_USER)` (перед этим `removeTaskByPkgName` роняет задачу).
Раньше он проверяет три вещи: пакет не в `OnyxSystemConfig.KEY_APP_FREEZE_WHITE_LIST` (`appFreezeWhiteList`
в MMKV), пакет не «onyx/system» (`isOnyxOrSystemApp` → имя содержит `com.onyx` **или** флаг
`FLAG_SYSTEM`), и решает, попадает ли приложение в очередь — из per-app конфига EAC:
`eac_app_<pkg>` → `"autoFreezeConfig":{"autoFreeze":true|false}`.

`getAutoFreezeApps()` (OEC 17) на этой читалке отдавал 6 пакетов: YouTube, Moon+ Reader Pro, KISS,
Magisk, mmrl (WebUI X), verifier. `autoFreeze:true` у YouTube — причина ночной смерти звука.

Как снимается: экран BOOX «Настройки → Пристановка приложений»
(`am start -a onyx.settings.action.APP_FREEZE_MANAGEMENT`) — переключатель у приложения. Пишет только
вендор (MMKV, `/onyxconfig/mmkv/onyx_config`, 0777), руками MMKV не правим: у файла sidecar CRC и
mmap. Проверено на устройстве:

- переключатель YouTube → OFF;
- `service call oec_service 17` (`getAutoFreezeApps`) больше не содержит YouTube;
- на диске в MMKV у `eac_app_com.google.android.youtube` стало `"autoFreeze":false` (сначала читался
  старый кэш — MMKV сбрасывает файл не сразу, через несколько минут значение на диске обновилось);
- переключатель «Не пристанавливать приложения, работающие в фоновом режиме (аудио/метод ввода)» уже ON —
  это `Settings.Global.freeze_inactive_detect_include_foreground_service=1`, он защищает приложение,
  которое держит foreground-сервис.

Для повторения из консоли в модуле:

```sh
sh ctl.sh freeze ui      # открыть экран «Пристановка приложений»
sh ctl.sh freeze list    # кто сейчас помечен на заморозку (OEC 17, parcel разбирается в ctl.sh)
```

Ограничения, о которых надо знать: `init()` в `ApplicationFreezeController` (загрузка и перезагрузка
конфига EAC) вызывает `freezeAppsAsync` для всех autoFreeze-приложений **без** проверки
foreground-сервиса — поэтому приложение с `autoFreeze:true` может быть выключено даже во время
воспроизведения. Пока `autoFreeze:false`, оно не попадает ни в один путь.

## 5. Что осталось сделать

1. **Перезагрузка** — применяет валидный оверлей громкости, из-за которого Bluetooth сейчас в цикле
   падений (`AudioService` держит `Max: 0` до старта `system_server`).
2. После перезагрузки проверить: `dumpsys audio` → `STREAM_MUSIC: Max:` не 0, Bluetooth включается
   (`enabled: true`, `state: ON`), громкость 9/28 у подсветки соответствует текущей комнате.
3. Ночь с YouTube на динамике: утром в `/data/adb/onyxepd.log` смотреть строки `keepalive:`.
