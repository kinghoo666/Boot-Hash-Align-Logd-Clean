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

echo ""
echo "=== 2. Boot Hash Align ==="
if [ -z "$RESETPROP" ]; then
    echo "ERROR: resetprop not found"
    exit 1
fi

OUT="$(env -u LD_LIBRARY_PATH CLASSPATH="$DEX" /system/bin/app_process64 /system/bin BootHashReader 2>/dev/null)"
TARGET="$(echo "$OUT" | sed -n 's/^BOOT_HASH=//p' | tr -d ' 	
')"

case "$TARGET" in
    [0-9a-fA-F]*)
        [ ${#TARGET} -eq 64 ] || { echo "Invalid hash: $TARGET"; exit 1; }
        ;;
    *)
        echo "Attestation read failed: $OUT"
        exit 1
        ;;
esac

echo "Before: $(getprop "$PROP")"
if [ "$(getprop "$PROP")" != "$TARGET" ]; then
    $RESETPROP "$PROP" "$TARGET" 2>/dev/null
fi
echo "Live  : $TARGET"
echo "After : $(getprop "$PROP")"
