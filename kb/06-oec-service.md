# 06. OEC service (android.onyx.optimization.IOECService)

ПРОВЕРЕНО: сервис доступен как `oec_service`, вызов `service call oec_service <code> [i32 N | s16 STR]...`,
геттеры отвечают `Result: Parcel(00000000 000000XX ...)`, значение = второе слово.

Полная таблица (ИЗ ОБРАЗА, framework.jar → jadx, класс IOECService$Stub, 66 транзакций):
   1 setEnable(bool)            34 getCFAColorBrightness      51 setBwMode
   2 setDebug(bool)             35 setCFAColorSaturation      52 getDitherThreshold
   3 setSystemCTPEnable(bool)   36 getCFAColorSaturation      53 setDitherThreshold
   4 addPreGrant(list)          37 setMonoLevel(int,bool)     54 setEnhance(bool)
   5 removePreGrant(list)       38 getMonoLevel               55 getEnhance
   6 addRegalPkg(list)  ← КРАШ 39 getDeviceConfig(list)       56 setUserMode(int)
   7 removeRegalPkg(list)       40 setDeviceConfigVersionCode 57 getUserMode
   8 isEnable                   41 getAppConfigBundle(pkg)    58 updateSystemConfigMap
   9 isSystemCTPEnable          42 setTurbo(int,bool)         59 setColorConfig
  10 addCustomOOMAdj(list)      43 getTurbo                   60 getColorConfig
  11 removeCustomOOMAdj(list)   44 setAnimationDuration       61 setColorMode
  12 applyAppConfig(list,Bundle)45 getAnimationDuration       62 getColorMode
  13 applyRefreshConfigToAll    46 setGcInterval              63 setColorParameter
  14 removeAppConfig(list)      47 getGcInterval              64 setRoleHolderAsUser
  15 removeAllAppConfig         48 setAntiFlicker             65 setOverlayServiceStatus
  16 getAppConfig(list)         49 getAntiFlicker             66 getOverlayServiceStatus
  17 getAutoFreezeApps          50 getBwMode
  18 getDisallowedAutoFreeze    19 getDisallowedEAC   20 getDisallowedAutoStart
  21 getSupportAdjustAutoStart  22 getFullPMAccessPkg 23 getDeviceExtraConfig
  24 getScrollingRefreshMode    25 setAppScopeRefreshMode(int,bool) 26 getAppScopeRefreshMode
  27 setDeviceDefaultScrollingRefreshMode 28 setIsGCAfterScrolling 29 setAccessibilityTouchEventDelay
  30 applyDefaultAppConfigToService 31 setGlobalContrast(int,bool) 32 getGlobalContrast 33 setCFAColorBrightness

Живые значения (ПРОВЕРЕНО, после нашей настройки):
  enable=1 SystemCTP=1 scrolling=0 (было 2) contrast=30 mono=10 bw=0 dither=128 enhance=1 user=0
  mode=2 turbo=6 gc=20 af=10 anim=0; OEC 28 (GC после скролла) = 1

Опасное: код 6/7 (Regal-пакеты) роняет system_server (баг MMKV). Не вызывать.

Capability-файлы в framework-res.apk/res/raw:
  palma_eac.json      ditherThreshold 128, enhanceDelta 90, enhanceThreshold 2, disableEnhanceThreshold 10,
                      allowUseRegalModePackage=[weread, kindlefc], списки freeze/OOM/пре-грантов
  palma_systemui.json SystemUI: mode 0/2 turbo 0..2, верхний пресет mode 3 (Regal), supportAntiFlicker
  palma_config.json   vcomPath=/sys/class/ebc/vcom_value, systemConfigPrefix=/onyxconfig/
  eac.json, eac_system.json — общие дефолты
