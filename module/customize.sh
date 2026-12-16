# Magisk module install script (sourced by install_module).
SKIPUNZIP=0
EXPECT_KERNEL="4.19.157-perf-g062d828d2705-dirty"

ui_print "- Oasis / onyxepd: E-Ink tuner for BOOX Palma"

# onyx_epd_api.ko and tcon.sh use fixed offsets of one kernel build; a wrong kernel can panic.
if [ "$(uname -r)" != "$EXPECT_KERNEL" ]; then
  ui_print "! Unsupported kernel: $(uname -r)"
  ui_print "! This build is for $EXPECT_KERNEL (BOOX Palma, vendor 4.0.2 build 2025-06-17) only."
  abort "! Aborting: nothing was installed."
fi
[ "$(getprop ro.product.model)" = "Palma" ] || ui_print "  note: ro.product.model='$(getprop ro.product.model)', expected 'Palma'"

# executable scripts, plain data files
set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in ctl.sh service.sh tcon.sh smartd.sh wake.sh autolight.sh boostd.sh cpud.sh pin.sh camcct.sh respawn.sh restart.sh btcodec.sh btpatch.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && set_perm "$MODPATH/$f" 0 0 0755
done
set_perm "$MODPATH/webroot/cgi-bin/api" 0 0 0755

# Bluetooth audio: AAC on the DSP (hardware) as the default codec. The stock QTI stack ranks SBC above everything (priority 7001),
# so SBC always won. We patch the user's OWN libbluetooth_qti_jni.so (nothing proprietary is shipped) and only after
# the expected bytes are verified; on any other firmware the patch is skipped and the module still installs.
. "$MODPATH/btpatch.sh"
BTSRC=/system/lib64/libbluetooth_qti_jni.so
mkdir -p "$MODPATH/system/lib64"
if [ -f "$BTSRC" ] && bt_build_jni "$BTSRC" "$MODPATH/system/lib64/libbluetooth_qti_jni.so"; then
  set_perm "$MODPATH/system/lib64/libbluetooth_qti_jni.so" 0 0 0644 u:object_r:system_lib_file:s0
  ui_print "- Bluetooth: AAC is now the default codec (runs on the DSP)"
else
  rm -rf "$MODPATH/system"
  ui_print "  Bluetooth codec patch skipped (different firmware); everything else is installed"
fi

# first install only: enable the two features that make the difference; never overwrite the user's own files.
[ -f /data/adb/onyxepd.tcon ] || { echo "black=192" > /data/adb/onyxepd.tcon; ui_print "- TCON A2 black threshold 0xC0 (crisper text) enabled"; }
[ -f /data/adb/onyxepd.smart.on ] || { date +%s > /data/adb/onyxepd.smart.on; ui_print "- adaptive refresh profile enabled"; }
[ -f /data/adb/onyxepd.wake ] || date +%s > /data/adb/onyxepd.wake

ui_print "- Done. Reboot to start. Control: sh /data/adb/modules/onyxepd/ctl.sh status"
ui_print "- WebUI: open the module in WebUI X / KernelSU / MMRL. The LAN web server stays OFF unless you start it."
