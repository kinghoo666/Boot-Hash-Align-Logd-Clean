#!/system/bin/sh
# Manual trigger from KernelSU / APatch / Magisk Manager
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

echo "=== 1. Logd Buffer Props (no-hole setprop) ==="
CLEARED=0
for k in $LOGD_KEYS; do
    VAL="$(getprop "$k")"
    if [ -n "$VAL" ]; then
        echo "Clear $k (was: $VAL)"
        setprop "$k" "" 2>/dev/null
        CLEARED=$((CLEARED + 1))
    fi
done
[ "$CLEARED" -eq 0 ] && echo "Already clean."

REMAIN=0
for k in $LOGD_KEYS; do
    [ -n "$(getprop "$k")" ] && REMAIN=$((REMAIN + 1))
done
if [ "$REMAIN" -eq 0 ]; then
    LOGD_STATUS="Logd: Clean ✅"
else
    LOGD_STATUS="Logd: ${REMAIN} remain ⚠️"
fi

echo ""
echo "=== 2. Boot Hash Align ==="
if [ -z "$RESETPROP" ]; then
    echo "ERROR: resetprop not found"
    update_status "BootHash: resetprop not found ❌ | $LOGD_STATUS"
    exit 1
fi

OUT="$(env -u LD_LIBRARY_PATH CLASSPATH="$DEX" /system/bin/app_process64 /system/bin BootHashReader 2>/dev/null)"
TARGET="$(echo "$OUT" | sed -n 's/^BOOT_HASH=//p' | tr -d ' 	
')"

case "$TARGET" in
    [0-9a-fA-F]*)
        if [ ${#TARGET} -ne 64 ]; then
            echo "Invalid hash: $TARGET"
            update_status "BootHash: bad hash ❌ | $LOGD_STATUS"
            exit 1
        fi
        ;;
    *)
        echo "Attestation read failed: $OUT"
        update_status "BootHash: read failed ❌ | $LOGD_STATUS"
        exit 1
        ;;
esac

echo "Before: $(getprop "$PROP")"
if [ "$(getprop "$PROP")" != "$TARGET" ]; then
    $RESETPROP "$PROP" "$TARGET" 2>/dev/null
fi
AFTER="$(getprop "$PROP")"
echo "Live  : $TARGET"
echo "After : $AFTER"

if [ "$AFTER" = "$TARGET" ]; then
    update_status "BootHash: ✅ | $LOGD_STATUS"
else
    update_status "BootHash: mismatch ⚠️ | $LOGD_STATUS"
fi
