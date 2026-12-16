# Palma: что можно выжать из ядра (аудит 2026-12-16)

Снято с живого устройства (root). Скрипты: `audit/probe_kernel.sh`, `probe_kernel2.sh`,
`audit/apply_kernel_levers.sh`. Сырые дампы: `/tmp/kern.txt`, `/tmp/kern2.txt`.

## 1. Идентификация

```
Linux 4.19.157-perf-g062d828d2705-dirty #74 SMP PREEMPT
clang 10.0.7 (Android NDK), 10 Feb 2025, onyx@onyxUbuntu
CONFIG_PREEMPT=y, PREEMPT_RCU=y
CONFIG_SCHED_WALT=y, CONFIG_SCHED_TUNE=y, CONFIG_SCHED_AUTOGROUP=y
CONFIG_HZ=100
/proc/config.gz доступен (34 462 байта) — полный конфиг снят
```

## 2. Планировщик и частоты

- Губернатор: `schedutil`, драйвер `qcom-cpufreq-hw`.
- Кластеры: CPU0-3 до 1 804 800 кГц, CPU4-7 до 2 016 000 кГц, минимум везде 300 000.
- Тюнинги schedutil (`up_rate_limit_us`, `hispeed_freq`, `target_loads`) **не экспонируются** — их нет в
  `policy0/policy4`, потому что частота считается в железе. Крутить нечего.
- `msm_performance`: `cpu_min_freq=300000` для всех ядер, `cpu_max_freq` не ограничен (0xFFFFFFFF).
  Потолка нет, зато низкий минимум — отсюда задержка раскрутки.
- **schedtune был полностью плоский**: `top-app/boost=0`, `foreground/boost=0`, `top-app/prefer_idle=0`,
  `sched_boost=0`. Штатные значения Android — 10–30 boost. Это чистый, безопасный рычаг отзывчивости UI.
- `sched_boost=0` — «полный газ» выключен; включать стоит только если появится заметный jank (цена — батарея).

## 3. Ввод-вывод

- Накопитель UFS (`sda`..`sdf`), активный планировщик — **cfq** (в списке только `noop cfq`);
  dm-разделы уже `none`.
- `read_ahead_kb=128`, `nr_requests=128`.
- Правка: `noop` + `read_ahead_kb=512` для sd* и dm-*. Для флеша это правильнее, чем cfq.

## 4. Память

- zram0: 3 221 225 472 байта, занято 461 620 КБ, **единственный алгоритм `lzo`**
  (lz4/zstd в `comp_algorithm` нет — только пересборкой ядра).
- `vm.swappiness=60` (ставит наш модуль), `min_free_kbytes=8673`, `extra_free_kbytes=16384`,
  `dirty_ratio=20`, `dirty_background_ratio=5`, `watermark_scale_factor=100` — значения дефолтные.

## 5. Прерывания (ключевое наблюдение)

| IRQ | Что | Куда шло |
|---|---|---|
| 145 kgsl_3d0_irq | GPU | **570 234 на CPU0** (малое ядро) |
| 276 fts_ts | тач | CPU0–3 |
| 146 msm_drm | DSI/дисплей | CPU1 |
| 25 4804000.ufshc | UFS | CPU3 |
| — | большой кластер CPU4–7 | только таймеры, кластер практически пустой |

У самого EPD-обновления **нет строки в `/proc/interrupts`** — оно идёт через DMA и рабочий поток,
а `msm_drm` — это DSI, а не панель. Пинить «прерывание EPD» нечего.

## 6. Графика, термал

- kgsl: `msm-adreno-tz`, `idle_timer=80` мс, `min_pwrlevel=6`, `force_clk_on=0`.
- Термал: 52 зоны; `hepta-cpu-max-step` = 75 000 (порог 120 000), `cpuss-0-step` = 71 300 (порог 110 000) —
  до троттлинга далеко, но запаса немного.

## 7. Ложный след

`rouleur_dlkm` / `rouleur_slave_dlkm` — это **аудиокодек WCD937x** (platform:rouleur_codec,
soundwire:rouleur-slave), а не ускоритель обновления экрана. Никакого отдельного BSR-чипа в ядре нет.

## 8. Замер: влияет ли это на скорость обновления панели

`audit/tools/cadence2.sh` (3 свайпа в Settings, парсинг `[UI] update_marker`):

| Состояние | n | median | p90 | min |
|---|---|---|---|---|
| до рычагов | 207 | 17 мс | 17 | 16 |
| после (schedtune 20/10, noop, read_ahead 512, аффинити) | 89 | 17 мс | 17 | 16 |

Вывод: каденцию задаёт приложение и его vsync (~59 Гц), а не планировщик. Ядром быстрее 17 мс не сделать.
Рычаги влияют на отзывчивость и jank под нагрузкой, не на скорость панели.

После правки аффинити (`msm_drm` → CPU6-7) устройство отвалилось от adb и ушло в перезагрузку;
причину подтвердить не удалось (pstore и last_kmsg пусты, паники не зафиксировано). Аффинити дисплея
в постоянную конфигурацию не закладываем.

## 9. Что имеет смысл зашить в модуль (безопасное)

```sh
# отзывчивость UI
echo 20 > /dev/stune/top-app/schedtune.boost
echo 10 > /dev/stune/foreground/schedtune.boost
echo 1  > /dev/stune/top-app/schedtune.prefer_idle
# флеш
for d in /sys/block/sd*/queue; do echo noop > $d/scheduler; echo 512 > $d/read_ahead_kb; done
for d in /sys/block/dm-*/queue; do echo 512 > $d/read_ahead_kb; done
# тач и UFS на большой кластер (дисплей не трогаем)
echo 4-5 > /proc/irq/$(grep -m1 ' fts_ts$' /proc/interrupts | cut -d: -f1)/smp_affinity_list
```

Всё это волатильное — после перезагрузки сбрасывается, поэтому место ему в `module/service.sh`.

## 10. Что без пересборки ядра недоступно

- `HZ=100` (тик 10 мс) — компромисс по латентности.
- Тюнинги schedutil — не экспонируются драйвером qcom-cpufreq-hw.
- Алгоритм zram — только lzo.
- Пороги термала и trip-точки — менять только в DT/ядре.
