#!/system/bin/sh
# Boot Hash Align & Logd Clean (Magisk / KernelSU / APatch)
# 1. Clear persist.logd.size* via native setprop (in-place, no prop_area holes)
# 2. Live-read RootOfTrust.verifiedBootHash via KeyStore attestation and align ro.boot.vbmeta.digest

MODDIR="${0%/*}"
DEX="$MODDIR/boothash.dex"
PROP="ro.boot.vbmeta.digest"

LOGD_KEYS="persist.logd.size persist.logd.size.main persist.logd.size.system persist.logd.size.crash persist.logd.size.kernel persist.logd.size.security"

RESETPROP=""
if [ -x /data/adb/ksu/bin/resetprop ]; then
    RESETPROP="/data/adb/ksu/bin/resetprop"
elif [ -x /data/adb/ksu/bin/busybox ] && /data/adb/ksu/bin/busybox --list 2>/dev/null | grep -qx resetprop; then
    RESETPROP="/data/adb/ksu/bin/busybox resetprop"
elif [ -x /data/adb/apd/resetprop ]; then
    RESETPROP="/data/adb/apd/resetprop"
elif [ -x /data/adb/magisk/resetprop ]; then
    RESETPROP="/data/adb/magisk/resetprop"
elif command -v resetprop >/dev/null 2>&1; then
    RESETPROP="resetprop"
fi

update_status() {
    PROP_FILE="$MODDIR/module.prop"
    TMP_FILE="$MODDIR/module.prop.tmp"
    {
        grep -v "^description=" "$PROP_FILE" 2>/dev/null
        printf "description=[%s] Align ro.boot.vbmeta.digest & clear persist.logd.size* without prop_area holes.\n" "$1"
    } > "$TMP_FILE" && mv -f "$TMP_FILE" "$PROP_FILE"
}

# Wait for boot completed (max 90s)
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 1
    i=$((i + 1))
done
sleep 3

# --- Task 1: Clear persist.logd.size* via native setprop (no holes) ---
CLEARED=0
for k in $LOGD_KEYS; do
    if [ -n "$(getprop "$k")" ]; then
        setprop "$k" "" 2>/dev/null
        CLEARED=$((CLEARED + 1))
    fi
done

REMAIN=0
for k in $LOGD_KEYS; do
    [ -n "$(getprop "$k")" ] && REMAIN=$((REMAIN + 1))
done

if [ "$REMAIN" -eq 0 ]; then
    LOGD_STATUS="Logd: Clean ✅"
else
    LOGD_STATUS="Logd: ${REMAIN} remain ⚠️"
fi

# --- Task 2: Align ro.boot.vbmeta.digest to live verifiedBootHash ---
if [ -z "$RESETPROP" ]; then
    update_status "BootHash: resetprop not found ❌ | $LOGD_STATUS"
    echo "env_align_clean: resetprop not found" >> /dev/kmsg
    exit 1
fi
if [ ! -f "$DEX" ]; then
    update_status "BootHash: boothash.dex missing ❌ | $LOGD_STATUS"
    echo "env_align_clean: boothash.dex missing" >> /dev/kmsg
    exit 1
fi

OUT="$(env -u LD_LIBRARY_PATH CLASSPATH="$DEX" /system/bin/app_process64 /system/bin BootHashReader 2>/dev/null)"
TARGET="$(echo "$OUT" | sed -n 's/^BOOT_HASH=//p' | tr -d ' 	
')"

case "$TARGET" in
    [0-9a-fA-F]*)
        if [ ${#TARGET} -ne 64 ]; then
            update_status "BootHash: bad hash ❌ | $LOGD_STATUS"
            exit 1
        fi
        ;;
    *)
        update_status "BootHash: read failed ❌ | $LOGD_STATUS"
        echo "env_align_clean: read failed: $OUT" >> /dev/kmsg
        exit 1
        ;;
esac

CUR="$(getprop "$PROP")"
if [ "$CUR" != "$TARGET" ]; then
    $RESETPROP "$PROP" "$TARGET" 2>/dev/null
    CUR="$(getprop "$PROP")"
fi

if [ "$CUR" = "$TARGET" ]; then
    update_status "BootHash: ✅ | $LOGD_STATUS"
    echo "env_align_clean: applied $TARGET (logd cleared=$CLEARED)" >> /dev/kmsg
else
    update_status "BootHash: mismatch ⚠️ | $LOGD_STATUS"
    echo "env_align_clean: readback mismatch got=$CUR want=$TARGET" >> /dev/kmsg
fi
exit 0
