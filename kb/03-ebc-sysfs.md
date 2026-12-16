# 03. /sys/class/ebc — интерфейс драйвера

ПРОВЕРЕНО (ls -l на устройстве):

  a2_mode_type   --w-------  вариант A2; принимает только 0 и 1 (>=2 → "invild parm", лог set a2_mode_new[N])
  scheme         --w-------  схема обновления; 0..5, 1 мапится в 2, >5 отвергается
  update         rw-r--r--  запись 1 → CMD_TCON_GC_FULL_MODE (полный GC-репейнт по требованию)
  vcom_value     rw-rw-rw-  VCOM панели в сырых единицах (на Palma 177, в логе vcom[270]→data[0xdc])
  power          rw-r--r--  питание панели
  sleep          rw-r--r--  сон панели
  chipid         r--r--r--  lfcpnx100-... (см. 01)
  version        r--r--r--  TCONB-0x6c989a09-encry
  dump_reg       r--r--r--  дамп регистров TCON (18 I2C-транзакций, ~140 мс; 0x95 = чтение не удалось)
  verity/verity_fw/verity_repeat  r--  проверка прошивки TCON; verity_fw после чтения вешал экран
  overlay, otp, aes_key, reset, force_update_fw, erase, extbuf_test  --w--  производственные:
      erase (права 0444!) стирает 48 блоков flash FPGA; reset/otp/aes_key/force_update_fw не трогать.

Правила: i2cget/i2cset по адресу TCON дают EBUSY (шину держит драйвер) — читать только dump_reg,
менять только через этот sysfs или через ioctl/ядро.
