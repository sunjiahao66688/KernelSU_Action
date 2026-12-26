#!/system/bin/sh
# 卸载/禁用模块时回滚
DISP=/data/adb/tiffany-tune-disabled.txt
if [ -f "$DISP" ]; then
	while read -r p; do
		[ -n "$p" ] && pm enable --user 0 "$p" >/dev/null 2>&1
	done < "$DISP"
fi
# 解除 app 后台压制，恢复默认 appops / 桶
RES=/data/adb/tiffany-tune-restricted.txt
if [ -f "$RES" ]; then
	while read -r p; do
		[ -n "$p" ] || continue
		appops set "$p" RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1
		appops set "$p" RUN_IN_BACKGROUND allow >/dev/null 2>&1
		appops set "$p" WAKE_LOCK allow >/dev/null 2>&1
		appops set "$p" BOOT_COMPLETED allow >/dev/null 2>&1
		appops set "$p" START_FOREGROUND allow >/dev/null 2>&1
		am set-standby-bucket "$p" active >/dev/null 2>&1
	done < "$RES"
fi
rm -f "$RES"
for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
	[ -w "$c" ] && echo 2016000 >"$c" 2>/dev/null
done
settings put global window_animation_scale 1 2>/dev/null
settings put global transition_animation_scale 1 2>/dev/null
settings put global animator_duration_scale 1 2>/dev/null
settings put global low_power 0 2>/dev/null
PIDF=/data/local/tmp/tiffany-thermal.pid
[ -f "$PIDF" ] && kill "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null
rm -f "$DISP" "$PIDF"
exit 0
