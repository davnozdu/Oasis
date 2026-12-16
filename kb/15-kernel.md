# 15. Ядро: что подкрутить, что уже выжато

Полная версия: `docs/palma-kernel-tuning.md`.

## Идентификация
4.19.157-perf #74, PREEMPT=y, WALT + SCHED_TUNE, **HZ=100**, clang 10.0.7, Onyx. `/proc/config.gz` доступен.

## Рычаги, доступные из userspace
- **schedtune плоский**: top-app 0, foreground 0, prefer_idle 0 → ставить 20 / 10 / 1 (безопасно, отзывчивость).
- **I/O**: UFS на `cfq` (в списке только noop/cfq) + read_ahead 128 КБ → `noop` + 512 КБ.
- **Аффинити**: GPU-прерывание kgsl сидело на CPU0 (570 тыс. срабатываний), тач на CPU0-3, большой кластер почти пуст.
  Тач и UFS можно на 4-5; **дисплей (msm_drm) не трогать** — после перевода на 6-7 устройство ушло в ребут.
- `sched_boost=0` — включать только при заметном jank (цена — батарея).
- `msm_performance`: min 300 МГц, потолка нет.

## Недоступно без пересборки ядра
HZ=100; тюнинги schedutil (не экспонируются qcom-cpufreq-hw); алгоритм zram (только lzo); пороги термала.

## Замер
Каденция `[UI] update_marker`: до рычагов 17 мс (median/p90/min = 17/17/16, n=207), после — 17/17/16 (n=89).
Темп задаёт приложение и его vsync, а не планировщик. Ядро ускоряет отклик, но не панель.

## Ложный след
`rouleur_dlkm` — аудиокодек WCD937x, не ускоритель экрана. BSR-чипа в ядре нет.

## Что реально применено в модуле onyxepd (решение 2026-12-16)
Только `noop` + `read_ahead 512`, а также `sched_boost=0` (вендорный init.target.rc пишет туда 1 при загрузке и больше не
сбрасывает: большой кластер в простое стоял на 2.0 ГГц, после сброса — на 300 МГц). **schedtune boost и аффинити НЕ применены**:
они тратят батарею и не ускоряют панель; аффинити msm_drm вызвало перезагрузку. Блок ниже оставлен как справка.

## Справка: блок из аудита (не применять целиком)
```sh
echo 20 > /dev/stune/top-app/schedtune.boost
echo 10 > /dev/stune/foreground/schedtune.boost
echo 1  > /dev/stune/top-app/schedtune.prefer_idle
for d in /sys/block/sd*/queue; do echo noop > $d/scheduler; echo 512 > $d/read_ahead_kb; done
for d in /sys/block/dm-*/queue; do echo 512 > $d/read_ahead_kb; done
```
